# homectl quorum witness

This add-on provides one Corosync QNetd vote. It has no broker or vault
credentials. The port is disabled by default and boot is manual. Keep
the service on a trusted network restricted to the two enrolled nodes.
The daemon requires client certificates. The private CA in /data must
be protected in backups. A missing database after initialization blocks
startup. Do not initialize a replacement CA to work around that failure.

## Local validation

From this directory on a Docker host with Bash run

```sh
docker build -t homectl-qnetd:local-test .
docker build -t homectl-qdevice:lab lab
bash lab/test.sh
```

The test creates an internal network and three disposable containers.
It enrolls two synthetic nodes with a shared cluster certificate, checks
three votes, stops the witness, checks two votes, restarts the witness,
stops one node and verifies quorum, then stops the witness and verifies
loss of quorum. The test removes the containers and network on exit.
No production credentials, host devices or published ports are used.

This proves voting only. Keep the witness disconnected from production
until independent fencing, DRBD freshness and application recovery have
been tested. Never treat a quorum vote as permission to start a second
writer. Removing a live witness reduces failure tolerance. Reconfigure
the cluster before disabling it.
