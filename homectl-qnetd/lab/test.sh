#!/usr/bin/env bash
set -euo pipefail
export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")"
id="hctl-$(date +%s)-$$"
a=$id-alpha
b=$id-beta
w=$id-witness
cleanup() {
  docker rm -f "$a" "$b" "$w" >/dev/null 2>&1 || :
  docker network rm "$id" >/dev/null
}
docker network create --internal "$id" >/dev/null
trap cleanup EXIT
docker run -d --name "$w" --network "$id" --network-alias witness --entrypoint sh homectl-qnetd:local-test -ec 'mkdir -p /data; exec sh /start.sh' >/dev/null
for name in alpha beta; do
  docker run -d --name "$id-$name" --hostname "$name" --network "$id" --network-alias "$name" homectl-qdevice:lab sleep 600 >/dev/null
  docker cp corosync.conf "$id-$name:/etc/corosync/corosync.conf"
  docker exec "$id-$name" sed -i 's/\r$//' /etc/corosync/corosync.conf
done
transfer() {
  docker cp "$1:$2" - | docker cp - "$3:/tmp/"
}
ca=/etc/corosync/qnetd/nssdb
client=/etc/corosync/qdevice/net/nssdb
docker exec "$w" corosync-qnetd-tool -s || { docker logs "$w"; exit 1; }
docker exec "$a" corosync-keygen
transfer "$a" /etc/corosync/authkey "$b"
docker exec "$b" mv /tmp/authkey /etc/corosync/
for node in "$a" "$b"; do
  transfer "$w" "$ca/qnetd-cacert.crt" "$node"
  docker exec "$node" corosync-qdevice-net-certutil -i -c /tmp/qnetd-cacert.crt
done
docker exec "$a" corosync-qdevice-net-certutil -r -n homectllab
transfer "$a" "$client/qdevice-net-node.crq" "$w"
docker exec "$w" corosync-qnetd-certutil -s -c /tmp/qdevice-net-node.crq -n homectllab
transfer "$w" "$ca/cluster-homectllab.crt" "$a"
docker exec "$a" corosync-qdevice-net-certutil -M -c /tmp/cluster-homectllab.crt
transfer "$a" "$client/qdevice-net-node.p12" "$b"
docker exec "$b" corosync-qdevice-net-certutil -m -c /tmp/qdevice-net-node.p12
for node in "$a" "$b"; do
  docker exec -d "$node" sh -ec 'exec corosync -f >/tmp/coro.log 2>&1'
done
sleep 3
for node in "$a" "$b"; do
  docker exec -d "$node" sh -c 'corosync-qdevice -f >/tmp/qd.log 2>&1'
done
check() {
  for i in {1..15}; do
    status=$(docker exec "$1" corosync-quorumtool -s 2>&1 || :)
    if grep -Eq "^Total votes: +$2$" <<<"$status" && grep -Eq "^Quorate: +$3$" <<<"$status"; then
      echo "$1 votes=$2 quorate=$3"
      return
    fi
    sleep 2
  done
  echo "$status"
  docker exec "$1" cat /tmp/coro.log /tmp/qd.log
  exit 1
}
check "$a" 3 Yes
check "$b" 3 Yes
docker stop -t 3 "$w"
check "$a" 2 Yes
check "$b" 2 Yes
docker start "$w"
check "$b" 3 Yes
docker stop -t 1 "$a"
check "$b" 2 Yes
docker stop -t 3 "$w"
check "$b" 1 No
