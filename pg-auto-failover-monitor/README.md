# pg_auto_failover monitor (Home Assistant add-on)

Runs the `pg_auto_failover` monitor for two PostgreSQL nodes (issue #10, Authentik HA).

## Setup

1. Set the option `monitor_password` (16 or more characters: letters, digits and `. _ @ % + = -`) before the first start.
2. Start the add-on. The first start creates the monitor in `/data/pgaf` with `scram-sha-256` for data nodes and sets the `autoctl_node` password from the option. Every start re-applies the password from the option.
3. Port `5432/tcp` on the host.

## Notes

- The monitor data folder carries a marker file. Data created by an older version without SCRAM is refused. To reinstall, uninstall the add-on (this removes its data) and install it again. This is safe only while no node has joined.
- Local connections inside the container stay `trust`. Remote connections need the password.
- TLS is self-signed (`--ssl-self-signed`). It protects the traffic on the LAN but does not prevent a man-in-the-middle.
- Not production: the monitor has no failback logic. The failback controller is a separate step.
- The monitor is built from a pinned upstream commit (`PGAF_REF` in the Dockerfile), the commit used in the PoC runs.
