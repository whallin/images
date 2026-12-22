# syntax=docker/dockerfile:1
# Immich's database image (ghcr.io/immich-app/postgres: PostgreSQL + VectorChord + pgvector) for
# PostgreSQL 19 on a pruned Debian trixie root. Trixie, like upstream's pgvector base image and the
# postgres19 image: a PostgreSQL 19 cluster is created by a dump/restore, so the glibc of the
# 18 image's bookworm root (2.36) does not have to be kept.
# PostgreSQL, pgvector and the libraries come from the PostgreSQL project's apt repository, VectorChord
# from the pgsty/vchord release .deb (checksummed). Not in the image: gosu, JIT (postgresql-<major>-jit,
# LLVM), perl, python, postgresql-common, systemd, apt/dpkg tools, docs, and locales other than C.utf8 and
# en_US.utf8. A shell stays: the entrypoint is bash. The packages are unpacked with dpkg instead of
# apt, so postgresql-common's perl/systemd/locales dependencies never come in, and
# /var/lib/dpkg/status still lists everything for scanners. The final stage is one copy of the
# finished root filesystem.

# The repository's signing key, fetched on its own so gnupg stays out of the package build.
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS key
RUN --mount=type=cache,target=/var/cache/apt,id=immich-postgres-apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt,id=immich-postgres-lists,sharing=locked <<'EOT'
#!/usr/bin/env bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
rm -f /etc/apt/apt.conf.d/docker-clean
apt-get update -qq
apt-get install -qq -y --no-install-recommends ca-certificates dirmngr gnupg > /dev/null
# PostgreSQL Debian Repository signing key (apt.postgresql.org), pinned by fingerprint.
export GNUPGHOME=/tmp/gnupg
mkdir -m 700 "$GNUPGHOME"
gpg --batch --keyserver hkps://keyserver.ubuntu.com --recv-keys B97B0AFCAA1A47F044F244A07FCC7D46ACCC4CF8
gpg --batch --export B97B0AFCAA1A47F044F244A07FCC7D46ACCC4CF8 > /pgdg.gpg
EOT

# VectorChord's release package for this PostgreSQL major.
FROM scratch AS vchord
ARG PG_MAJOR
ARG VECTORCHORD_VERSION
ARG VECTORCHORD_SHA256
ADD --checksum=sha256:${VECTORCHORD_SHA256} \
  https://github.com/pgsty/vchord/releases/download/${VECTORCHORD_VERSION}/postgresql-${PG_MAJOR}-vchord_${VECTORCHORD_VERSION}-1_amd64.deb \
  /vchord.deb

FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS debs
ARG PG_MAJOR
ARG PGVECTOR_VERSION
COPY --from=key /pgdg.gpg /etc/apt/keyrings/pgdg.gpg
RUN --mount=type=cache,target=/var/cache/apt,id=immich-postgres-apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt,id=immich-postgres-lists,sharing=locked <<'EOT'
#!/usr/bin/env bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
rm -f /etc/apt/apt.conf.d/docker-clean
apt-get update -qq
# Security updates newer than the pinned base image, applied by unpacking them over it below.
mkdir -p /dl-up/partial
apt-get dist-upgrade -qq -y --no-install-recommends --download-only -o Dir::Cache::archives=/dl-up
# http: the index is signed, and ca-certificates would hide libssl3t64 from the download below.
echo 'deb [signed-by=/etc/apt/keyrings/pgdg.gpg] http://apt.postgresql.org/pub/repos/apt trixie-pgdg main' \
  > /etc/apt/sources.list.d/pgdg.list
apt-get update -qq
# Into its own directory: the shared cache mount may hold packages of other builds.
mkdir -p /dl/partial
apt-get install -qq -y --no-install-recommends --download-only -o Dir::Cache::archives=/dl \
  "postgresql-$PG_MAJOR" "postgresql-client-$PG_MAJOR" "postgresql-$PG_MAJOR-pgvector=$PGVECTOR_VERSION-*"
mkdir /debs
shopt -s extglob nullglob
cp /dl-up/*.deb /debs/
cd /dl
for f in *.deb; do
  # Already fetched as an update.
  compgen -G "/dl-up/${f%%_*}_*" > /dev/null && continue
  case $f in
    # Pulled in by postgresql-common and systemd, or already in the base image.
    @(perl|perl-modules-5.40|libperl5.40|libjson-perl|libgdbm6t64|libgdbm-compat4t64|libtext-charwidth-perl|libtext-wrapi18n-perl|netbase|systemd|libsystemd-shared|libapparmor1|procps|libproc2-0|postgresql-common|postgresql-client-common|ssl-cert|sensible-utils|ucf|locales|libc-l10n|libc6|libc-bin)_*) ;;
    *) cp "$f" /debs/ ;;
  esac
done
# Only after the downloads, so what it pulls in does not hide a missing dependency from them.
# locales is only here for the en_US sources localedef compiles.
apt-get install -qq -y --no-install-recommends locales > /dev/null
# Only the locale a data directory could name besides C.utf8 (in glibc): en_US.utf8, which is what
# the official image's initdb picked from LANG.
localedef --no-archive -i en_US -c -f UTF-8 en_US.UTF-8
EOT

# The root filesystem: the slim base, the packages, and nothing that is not needed to run.
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS rootfs
ARG PG_MAJOR
COPY --from=debs /usr/lib/locale/en_US.utf8 /usr/lib/locale/en_US.utf8
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
COPY postgresql.ssd.conf postgresql.hdd.conf /usr/share/immich-postgres/
RUN --mount=type=bind,from=debs,source=/debs,target=/debs \
    --mount=type=bind,from=vchord,source=/vchord.deb,target=/vchord.deb <<'EOT'
#!/usr/bin/env bash
set -euo pipefail
# The postgresql postinst only calls postgresql-common (cluster creation, wrappers, users), which
# is not installed: unpack, drop it, then configure.
dpkg --unpack --force-depends /debs/*.deb /vchord.deb
rm -f /var/lib/dpkg/info/postgresql-*.postinst
dpkg --configure --pending --force-depends

# Listen on every address, as the official image does (access is pg_hba.conf's job).
sed -ri "s!^#?(listen_addresses)\s*=\s*\S+.*!\1 = '*'!" /usr/share/postgresql/"$PG_MAJOR"/postgresql.conf.sample
ln -s "/usr/lib/postgresql/$PG_MAJOR/bin/"* /usr/local/bin/

# postgres: uid/gid 999 like the official image. The directories are owned by it so a fresh named
# volume on /var/lib/postgresql inherits that.
echo 'postgres:x:999:' >> /etc/group
echo 'postgres:x:999:999::/var/lib/postgresql:/bin/bash' >> /etc/passwd
install -d -o 999 -g 999 -m 1777 /var/lib/postgresql
install -d -o 999 -g 999 -m 3777 /var/run/postgresql
# The active config is generated at start into the (tmpfs-able) socket directory.
install -d /etc/postgresql
ln -s /var/run/postgresql/postgresql.conf /etc/postgresql/postgresql.conf

# No package manager, perl or setuid files. dpkg's status database stays for scanners.
rm -rf /usr/bin/apt* /usr/lib/apt /etc/apt /usr/bin/dpkg* /usr/bin/perl* /usr/sbin/dpkg* \
  /usr/share/doc /usr/share/man /usr/share/info /usr/share/lintian /usr/share/bug \
  /usr/share/bash-completion /usr/share/perl5 /usr/share/locale /usr/share/postgresql/"$PG_MAJOR"/man \
  /usr/lib/postgresql/"$PG_MAJOR"/lib/bitcode \
  /var/cache/* /var/log/* /var/lib/apt /tmp/*
find / -xdev -type f -perm /6000 -exec chmod a-s {} +
EOT

FROM scratch
COPY --from=rootfs / /
ARG PG_MAJOR
ENV LANG=en_US.utf8 PG_MAJOR=${PG_MAJOR} PGDATA=/var/lib/postgresql/${PG_MAJOR}/docker \
    PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/lib/postgresql/${PG_MAJOR}/bin \
    DB_STORAGE_TYPE=SSD
# Fast shutdown on docker stop, as the official image does.
STOPSIGNAL SIGINT
EXPOSE 5432
VOLUME /var/lib/postgresql
USER 999:999
ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["postgres", "-c", "config_file=/etc/postgresql/postgresql.conf"]
