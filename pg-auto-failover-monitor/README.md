# pg_auto_failover monitor (Home Assistant add-on)

Runs the `pg_auto_failover` monitor for two PostgreSQL nodes (issue #10, Authentik HA).

## Setup

1. Set the option `monitor_password` (16 or more characters: letters, digits and `. _ @ % + = -`) before the first start.
2. Start the add-on. The first start creates the monitor in `/data/pgaf` with `scram-sha-256` for data nodes and sets the `autoctl_node` password from the option. Every start re-applies the password from the option.
3. `allowed_networks` lists the networks allowed to log in as data nodes, one IPv4 CIDR per entry (prefix `/16` to `/32`). The default is `192.168.0.0/16`, the whole home LAN; narrow it to one `/32` per node if you prefer. Each entry becomes a `hostssl pg_auto_failover autoctl_node <cidr> scram-sha-256` line in a managed block of `pg_hba.conf`, rewritten on every start, so every remote login still needs TLS and the password. With an empty list no LAN node can connect.
4. Port `5432/tcp` on the host.

## Notes

- The monitor data folder carries a marker file. Data created by an older version without SCRAM is refused. To reinstall, uninstall the add-on (this removes its data) and install it again. This is safe only while no node has joined.
- Local connections inside the container stay `trust`. Remote connections need the password.
- TLS is self-signed (`--ssl-self-signed`). It protects the traffic on the LAN but does not prevent a man-in-the-middle.
- The optional failback observer reads the monitor and reports when the database pair has met its stability window. The application handoff and VIP checks have their own acceptance gates.

## Observe failback eligibility

Set `failback_observe: true` together with the monitor's formation name, preferred node name, and peer node name. For the isolated Authentik setup the values are `authentik-ha-test`, `ct105-test`, and `ugreen-test` respectively.

Automatic promotion also requires `failback_apply: true`; it is disabled by default. Once the five-minute window passes, one request targets the preferred node by name. That statement rechecks the same episode, matching WAL positions and fresh node reports before invoking the monitor. An uncertain result is logged without retrying the same episode. The host controllers reconcile the application and VIP against the database roles. Validate that entire handoff in isolation before enabling automatic promotion on a production formation.

The observer queries the local monitor in read-only mode every five seconds. It requires exactly the configured pair in group 0, with the peer as primary and the preferred node as secondary. Both reported and assigned roles must agree. Both nodes must be healthy and reporting recently, the preferred node must be eligible for promotion, and the two nodes must report the same timeline and WAL position. The observer also checks that the preferred PostgreSQL listener responds.

The five-minute timer restarts after a monitor or listener failure, a change in the pair or monitor events, a gap in sampling, or a process restart. The only output is a log line. The observer never requests promotion or routes application traffic.
- The monitor is built from a pinned upstream commit (`PGAF_REF` in the Dockerfile), the commit used in the PoC runs.
