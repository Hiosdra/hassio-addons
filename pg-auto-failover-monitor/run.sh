#!/bin/bash
# Entry point of the pg_auto_failover monitor add-on.
# First start: create the monitor in /data/pgaf. Later starts: run it.
# pg_autoctl keeps its configuration under HOME/XDG_*, which is set to /data so it survives add-on updates.
set -eu

PGDATA=/data/pgaf
export HOME=/data/home
export XDG_CONFIG_HOME=/data/config
export XDG_DATA_HOME=/data/share

mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$PGDATA"
if [ "$(stat -c %U /data)" != "pgaf" ]; then
  chown -R pgaf:pgaf /data
fi

# A killed container leaves its socket lock behind; remove it when no postmaster is running.
if [ ! -f "$PGDATA/postmaster.pid" ]; then
  rm -f /var/run/postgresql/.s.PGSQL.5432.lock
fi

AS_PGAF="setpriv --reuid=pgaf --regid=pgaf --init-groups"

if [ ! -f "$PGDATA/PG_VERSION" ]; then
  echo "pg_auto_failover monitor: creating monitor in $PGDATA"
  $AS_PGAF pg_autoctl create monitor --pgdata "$PGDATA" --pgport 5432 --auth trust --ssl-self-signed
fi

echo "pg_auto_failover monitor: starting"
exec $AS_PGAF pg_autoctl run --pgdata "$PGDATA"
