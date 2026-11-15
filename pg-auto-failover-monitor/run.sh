#!/bin/bash
# Entry point of the pg_auto_failover monitor add-on.
# The monitor password comes from the add-on option monitor_password (Home Assistant writes it to
# /data/options.json). It is never written to the repository, the logs or the command line.
# First start: create the monitor in /data/pgaf with SCRAM-SHA-256 for data nodes. Every start: set the
# autoctl_node password from the option. pg_autoctl keeps its configuration under /data.
set -eu

OPTIONS=/data/options.json
PGDATA=/data/pgaf
export HOME=/data/home
export XDG_CONFIG_HOME=/data/config
export XDG_DATA_HOME=/data/share
AS_PGAF="setpriv --reuid=pgaf --regid=pgaf --init-groups"

PW=$(jq -r '.monitor_password // ""' "$OPTIONS" 2>/dev/null || true)
if ! [[ "$PW" =~ ^[A-Za-z0-9._@%+=-]{16,}$ ]]; then
  echo "pg_auto_failover monitor: set monitor_password in the add-on options (16 or more characters: letters, digits and . _ @ % + = -) and start again." >&2
  exit 1
fi

for d in "$PGDATA" "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"; do
  mkdir -p "$d"
  chown -R pgaf:pgaf "$d"
done
chown pgaf:pgaf /data

# A killed container leaves its socket lock behind; remove it when no postmaster is running.
if [ ! -f "$PGDATA/postmaster.pid" ]; then
  rm -f /var/run/postgresql/.s.PGSQL.5432.lock
fi

# Data created by an older (trust) version must not be reused: refuse and ask for a reinstall.
if [ -f "$PGDATA/PG_VERSION" ] && [ ! -f "$PGDATA/.scram-sha-256" ]; then
  echo "pg_auto_failover monitor: the data in /data/pgaf was created without SCRAM by an older version. Uninstall the add-on (this removes its data), then install it again." >&2
  exit 1
fi

if [ ! -f "$PGDATA/PG_VERSION" ]; then
  echo "pg_auto_failover monitor: creating monitor in $PGDATA (scram-sha-256)"
  $AS_PGAF pg_autoctl create monitor --pgdata "$PGDATA" --pgport 5432 --auth scram-sha-256 --ssl-self-signed
  touch "$PGDATA/.scram-sha-256"
  chown pgaf:pgaf "$PGDATA/.scram-sha-256"
fi

# Set the node role password once PostgreSQL is up. The statement is fed on stdin, not as an argument.
(
  for _ in $(seq 1 120); do
    $AS_PGAF psql -h /var/run/postgresql -p 5432 -d pg_auto_failover -Atc "select 1" >/dev/null 2>&1 && break
    sleep 2
  done
  printf "ALTER ROLE autoctl_node PASSWORD '%s';\n" "$PW" \
    | $AS_PGAF psql -h /var/run/postgresql -p 5432 -d pg_auto_failover -v ON_ERROR_STOP=1 -q >/dev/null 2>&1 \
    && echo "pg_auto_failover monitor: autoctl_node password set" \
    || echo "pg_auto_failover monitor: could not set autoctl_node password" >&2
) &

echo "pg_auto_failover monitor: starting"
exec $AS_PGAF pg_autoctl run --pgdata "$PGDATA"
