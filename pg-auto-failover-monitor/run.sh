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

# LAN access for data nodes: a managed block in pg_hba.conf, rewritten on every start from the option
# allowed_networks (IPv4 CIDR list, e.g. one /32 per node). pg_autoctl itself only allows the container network.
HBA="$PGDATA/pg_hba.conf"
BEGIN_MARK="# BEGIN pgaf_monitor allowed_networks (managed by the add-on)"
END_MARK="# END pgaf_monitor allowed_networks"
sed -i "/^$BEGIN_MARK\$/,/^$END_MARK\$/d" "$HBA"
count=0
{
  echo "$BEGIN_MARK"
  while IFS= read -r n; do
    [ -n "$n" ] || continue
    if [[ "$n" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})/([0-9]{1,2})$ ]] \
       && (( BASH_REMATCH[1] <= 255 && BASH_REMATCH[2] <= 255 && BASH_REMATCH[3] <= 255 && BASH_REMATCH[4] <= 255 )) \
       && (( BASH_REMATCH[5] >= 16 && BASH_REMATCH[5] <= 32 )); then
      echo "hostssl pg_auto_failover autoctl_node $n scram-sha-256"
      count=$((count + 1))
    else
      echo "pg_auto_failover monitor: ignoring invalid allowed_networks entry '$n' (IPv4 CIDR, prefix /16 to /32)" >&2
    fi
  done < <(jq -r '(.allowed_networks // [])[]' "$OPTIONS" 2>/dev/null || true)
  echo "$END_MARK"
} >> "$HBA"
chown pgaf:pgaf "$HBA"
if [ "$count" -eq 0 ]; then
  echo "pg_auto_failover monitor: allowed_networks is empty; data nodes on the LAN cannot connect yet" >&2
else
  echo "pg_auto_failover monitor: LAN access for autoctl_node from $count network(s) (hostssl, scram-sha-256)"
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
  # Make sure the managed pg_hba.conf block is active.
  $AS_PGAF psql -h /var/run/postgresql -p 5432 -d pg_auto_failover -Atqc "select pg_reload_conf()" >/dev/null 2>&1 \
    || echo "pg_auto_failover monitor: could not reload pg_hba.conf" >&2
) &

if jq -e '.failback_observe == true' "$OPTIONS" >/dev/null 2>&1; then
  formation=$(jq -r '.failback_formation // ""' "$OPTIONS")
  preferred=$(jq -r '.failback_preferred_node // ""' "$OPTIONS")
  peer=$(jq -r '.failback_peer_node // ""' "$OPTIONS")
  failback_args=(--formation "$formation" --preferred "$preferred" --peer "$peer")
  if jq -e '.failback_apply == true' "$OPTIONS" >/dev/null 2>&1; then
    failback_args+=(--apply)
  fi
  $AS_PGAF python3 /usr/local/lib/pgaf/failback-observer.py "${failback_args[@]}" &
fi

echo "pg_auto_failover monitor: starting"
exec $AS_PGAF pg_autoctl run --pgdata "$PGDATA"
