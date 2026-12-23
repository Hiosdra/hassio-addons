FROM gcr.io/etcd-development/etcd:v3.6.18@sha256:476376559da943bafe3b507f7066837a7d8e056bac011e81ccea36b1629055e3 AS etcd

FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends jq util-linux \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin etcd
COPY --from=etcd /usr/local/bin/etcd /usr/local/bin/etcd
COPY run.sh /run.sh
RUN sed -i 's/\r$//' /run.sh
ENTRYPOINT ["/bin/sh", "/run.sh"]
