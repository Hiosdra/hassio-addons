#!/bin/sh
set -eu
umask 077
if [ ! -e /data/nssdb ]; then
    test ! -e /data/initialized || exit 1
    mkdir /data/nssdb
    corosync-qnetd-certutil -i
    touch /data/initialized
fi
test -f /data/initialized
test -s /data/nssdb/qnetd-cacert.crt
chown root:coroqnetd /data
chmod 0710 /data
chown -R root:coroqnetd /data/nssdb
chmod 0750 /data/nssdb
chmod 0640 /data/nssdb/*
install -d -o coroqnetd -g coroqnetd /run/corosync-qnetd
exec setpriv --reuid=coroqnetd --regid=coroqnetd --clear-groups --no-new-privs corosync-qnetd -4 -f -s req -c on -m 2
