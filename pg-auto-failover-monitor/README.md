# pg_auto_failover monitor (Home Assistant add-on)

Runs the `pg_auto_failover` monitor for two PostgreSQL nodes (issue #10, Authentik HA).

- Port `5432/tcp` on the host. Data in the add-on `/data` folder (monitor state and pg_autoctl config).
- Authentication is `trust` and TLS is self-signed. This matches the isolated PoC and is **not production**. Switch to SCRAM before any real node joins.
- Built from a pinned upstream commit (`PGAF_REF` in the Dockerfile). The monitor has no failback logic; the failback controller is a separate step.
