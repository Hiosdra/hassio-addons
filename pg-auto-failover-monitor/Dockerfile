# pg_auto_failover monitor for a Home Assistant add-on (issue #10).
# Same toolchain as the local PoC image: Debian bookworm, PostgreSQL 17 from PGDG,
# pg_auto_failover built from a pinned upstream commit (the commit used in the PoC runs).
FROM debian:bookworm-slim

ARG PGVERSION=17
ARG PGAF_REF=7701bc9

ENV DEBIAN_FRONTEND=noninteractive \
    PATH=/usr/lib/postgresql/17/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl gnupg git make gcc build-essential bison flex \
      zlib1g-dev libssl-dev libreadline-dev libedit-dev libkrb5-dev libncurses-dev \
      libpam0g-dev libselinux1-dev libicu-dev libzstd-dev liblz4-dev libxslt1-dev \
      libxml2-dev libcurl4-gnutls-dev uuid-dev postgresql-common libpq-dev util-linux jq python3 \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc | gpg --dearmor -o /usr/share/keyrings/pgdg.gpg \
 && echo "deb [signed-by=/usr/share/keyrings/pgdg.gpg] http://apt.postgresql.org/pub/repos/apt bookworm-pgdg main ${PGVERSION}" > /etc/apt/sources.list.d/pgdg.list \
 && echo 'create_main_cluster = false' >> /etc/postgresql-common/createcluster.conf \
 && apt-get update && apt-get install -y --no-install-recommends \
      postgresql-${PGVERSION} postgresql-server-dev-${PGVERSION} \
 && rm -rf /var/lib/apt/lists/*

RUN git clone https://github.com/hapostgres/pg_auto_failover.git /usr/src/pg_auto_failover \
 && cd /usr/src/pg_auto_failover && git checkout ${PGAF_REF} \
 && make -s clean && make -s install -j4 \
 && cp /usr/lib/postgresql/${PGVERSION}/bin/pg_autoctl /usr/local/bin/pg_autoctl \
 && pg_autoctl version

RUN useradd --uid 1000 --create-home pgaf && install -d -o pgaf -g pgaf -m 2775 /var/run/postgresql
COPY run.sh /run.sh
COPY failback-observer.py failback-sample.sql /usr/local/lib/pgaf/
RUN chmod 0755 /run.sh

EXPOSE 5432
CMD ["/run.sh"]
