#!/bin/sh
set -eu
umask 077
options=/data/options.json
option() { jq -er --arg k "$1" '.[$k] | select(type == "string" and length > 0)' "$options" || { echo "Set the option: $1" >&2; exit 1; }; }

name=$(option name)
address=$(option address)
cluster=$(option cluster)
token=$(option cluster_token)
state=$(option cluster_state)

# The marker is part of a backup and the etcd data is not. A restored member
# would have forgotten what it already confirmed, so it must join again.
if [ -e /data/joined ] && [ ! -d /data/etcd/member ] && [ "$state" != existing ]; then
    echo "The etcd data is missing. Remove this member from the cluster, add it again and set cluster_state to existing." >&2
    exit 1
fi

install -d -m 0700 -o etcd -g etcd /data/etcd /run/tls
for file in ca_crt etcd_crt etcd_key; do
    option "$file" | base64 -d >"/run/tls/$file"
done
chown etcd:etcd /run/tls/*
touch /data/joined

exec setpriv --reuid etcd --regid etcd --clear-groups --inh-caps=-all --no-new-privs \
    /usr/local/bin/etcd --name "$name" --data-dir /data/etcd \
    --listen-peer-urls https://0.0.0.0:2380 \
    --initial-advertise-peer-urls "https://$address:2380" \
    --listen-client-urls http://127.0.0.1:2379 \
    --advertise-client-urls http://127.0.0.1:2379 \
    --initial-cluster "$cluster" --initial-cluster-token "$token" \
    --initial-cluster-state "$state" \
    --heartbeat-interval 300 --election-timeout 3000 \
    --peer-client-cert-auth --peer-trusted-ca-file /run/tls/ca_crt \
    --peer-cert-file /run/tls/etcd_crt --peer-key-file /run/tls/etcd_key \
    --auto-compaction-mode revision --auto-compaction-retention 1000 \
    --log-level warn
