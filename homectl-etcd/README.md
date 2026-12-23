# homectl etcd witness

The third etcd member for an active-passive [homectl](https://github.com/Hiosdra/homectl) pair. It votes and keeps a copy of data that the brokers encrypted before sending. It has no vault key, no access to managed hosts and no Home Assistant permissions.

The add-on does not start by itself after installation and publishes no port. Set the options, map 2380/tcp to 2380 and enable start on boot.

- `address`: LAN address of this machine.
- `cluster`: `name=https://ip:2380` of all three members, separated by commas.
- `cluster_token`: the same random text on all members.
- `ca_crt`, `etcd_crt`, `etcd_key`: PEM files in base64, one line each.

All traffic on 2380 requires a certificate from the private CA.

Home Assistant backups contain the options, including the member key, but not the etcd data. After a restore, or a restore of the whole machine, remove this member from the cluster, add it again and set `cluster_state` to `existing`.
