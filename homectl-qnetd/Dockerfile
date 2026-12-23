FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends corosync-qnetd libnss3-tools util-linux \
    && rm -rf /var/lib/apt/lists/* /etc/corosync/qnetd/nssdb \
    && ln -s /data/nssdb /etc/corosync/qnetd/nssdb
COPY start.sh /start.sh
RUN sed -i 's/\r$//' /start.sh
ENTRYPOINT ["/bin/sh", "/start.sh"]
