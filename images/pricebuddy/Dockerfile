# syntax=docker/dockerfile:1
# PriceBuddy (Laravel + Filament price tracker) repacked from upstream's image. Upstream builds the app on
# php:8.5-apache-bookworm plus PHP extensions, composer, cron, supervisor and a compiler toolchain, runs as
# root, and starts Apache, cron and a queue worker under supervisord. Here the app files, Apache and PHP
# (built from source by the php image) are kept from upstream's filesystem, and:
#   - what is only needed to build or administer (compilers, -dev packages, perl, python, cron, supervisor,
#     mysql client, nano, composer, PHP build tools, apt) is removed and the result flattened onto scratch;
#   - Apache runs as uid 10001 on :8080 and logs through cat, and a small static Go supervisor (supervisor/)
#     replaces start-app.sh, supervisord and cron;
#   - the phpredis extension is added, which upstream does not ship, so that Valkey/Redis can hold cache,
#     queue and sessions (Laravel's redis drivers need it; PriceBuddy has no predis package).
# The shell stays on purpose: Apache's piped logger and the app's queue check (`pgrep -af queue:work`, run
# through Symfony Process) use /bin/sh, and apache2-foreground is a shell script.
ARG GO=golang:1.27.5-alpine3.25@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa

FROM jez500/pricebuddy:v1.1.7@sha256:cb11e9a24136863c5bef883adba3288ff03f024208a2c63217ec8d677c83ad3b AS upstream

# ---- phpredis, compiled against upstream's PHP (the toolchain is in upstream's image) ----
FROM upstream AS redis
# renovate: datasource=github-releases depName=phpredis/phpredis
ARG PHPREDIS_VERSION=6.3.0
ADD --checksum=sha256:cb8f81df1a275599e4f8ddcfec7e1f65ed1953e6f5673649149fd680ebff4cad \
    https://github.com/phpredis/phpredis/archive/refs/tags/${PHPREDIS_VERSION}.tar.gz /phpredis.tar.gz
RUN set -eux; \
    mkdir /src /out; \
    tar -xzf /phpredis.tar.gz -C /src --strip-components=1; \
    cd /src; \
    phpize; \
    ./configure --enable-redis; \
    make -j"$(nproc)"; \
    cp modules/redis.so /out/redis.so; \
    strip --strip-debug /out/redis.so; \
    echo 'extension=redis.so' > /out/docker-php-ext-redis.ini

# ---- supervisor: static Go binary ----
FROM --platform=$BUILDPLATFORM ${GO} AS supervisor
ARG TARGETARCH
# x86-64-v3 (AVX2): this image only runs on a CPU that has it.
ENV CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GOAMD64=v3 GOTOOLCHAIN=local GOFLAGS=-mod=readonly
WORKDIR /src
COPY supervisor/ ./
RUN --mount=type=cache,target=/root/.cache/go-build \
    go vet ./... \
 && go build -trimpath -buildvcs=false -ldflags '-w -buildid=' -o /out/pricebuddy-supervisor .

# ---- prune: upgrade, drop build and admin tooling, configure Apache for a non-root user ----
FROM upstream AS prune
COPY --from=redis /out/redis.so /tmp/redis.so
COPY --from=redis /out/docker-php-ext-redis.ini /tmp/docker-php-ext-redis.ini
COPY apache/pricebuddy.conf /etc/apache2/conf-available/pricebuddy.conf
COPY apache/pricebuddy-site.conf /etc/apache2/sites-available/pricebuddy.conf
RUN <<'PRUNE'
#!/bin/bash
set -euxo pipefail
export DEBIAN_FRONTEND=noninteractive
du -sk / --exclude=/proc --exclude=/sys 2> /dev/null | sed 's/^/rootfs before (KiB): /' || :

# Debian security updates first (upstream's image is rebuilt on its own schedule); procps for `pgrep`,
# which the app runs to show whether the queue worker is up.
apt-get update -qq
apt-get upgrade -y -qq --no-install-recommends
apt-get install -y -qq --no-install-recommends procps
command -v pgrep

# Remove build and admin packages through dpkg so the package database (which Trivy reads) matches the files.
# gcc-*-base and friends stay: libgcc-s1 and libstdc++6 depend on them.
{ dpkg-query -W -f='${Package}\n' '*-dev' 'gcc*' 'g++*' 'cpp*' 'binutils*' 'libbinutils' 'libctf*' 'libgprofng0' \
    libasan8 libtsan2 libubsan1 liblsan0 libhwasan0 libitm1 libcc1-0 \
    make autoconf automake m4 re2c 'pkgconf*' file dpkg-dev libdpkg-perl patch \
    cron supervisor nano less netcat-traditional 'mariadb-*' 'default-mysql-*' zip unzip \
    perl 'perl-modules-*' 'libperl*' 'python3*' 'libpython3*' || :; } \
  | grep -Ev -- '-base$' | sort -u | tee /tmp/purge.list | xargs -r dpkg --purge --force-depends || :
wc -l < /tmp/purge.list
if ls /usr/lib/gcc/*/*/lib*san.so* /usr/lib/*-linux-gnu/lib*san.so* 2> /dev/null | grep .; then exit 1; fi
for b in gcc make cron supervisord; do if command -v "$b"; then exit 1; fi; done

# PHP extension: phpredis, built above against this PHP.
mv /tmp/redis.so "$(php -n -r 'echo ini_get("extension_dir");')/redis.so"
mv /tmp/docker-php-ext-redis.ini /usr/local/etc/php/conf.d/docker-php-ext-redis.ini
php -m | grep -x redis

# Opcache for Apache's PHP only (CLI keeps it off): the app files never change at run time, so skip stat calls.
# No JIT: little gain for Laravel and one more thing to crash.
cat > /usr/local/etc/php/conf.d/zz-pricebuddy-opcache.ini <<'OPCACHE'
opcache.enable=1
opcache.validate_timestamps=0
opcache.memory_consumption=192
opcache.interned_strings_buffer=16
opcache.max_accelerated_files=20000
OPCACHE

# Apache: :8080, one logger per stream, no default site, runtime state under /tmp, run as the container's uid.
sed -i 's/^Listen 80$/Listen 8080/' /etc/apache2/ports.conf
grep -qx 'Listen 8080' /etc/apache2/ports.conf
rm -f /etc/apache2/sites-enabled/000-default.conf /etc/apache2/conf-enabled/other-vhosts-access-log.conf \
  /etc/apache2/conf-enabled/serve-cgi-bin.conf
ln -s ../conf-available/pricebuddy.conf /etc/apache2/conf-enabled/pricebuddy.conf
ln -s ../sites-available/pricebuddy.conf /etc/apache2/sites-enabled/pricebuddy.conf
cat >> /etc/apache2/envvars <<'ENVVARS'

# pricebuddy: no root, no writable /var; apache2-foreground sources this file.
export APACHE_RUN_USER="#$(id -u)" APACHE_RUN_GROUP="#$(id -g)"
export APACHE_RUN_DIR=/tmp/apache2 APACHE_PID_FILE=/tmp/apache2/apache2.pid
export APACHE_LOCK_DIR=/tmp/apache2/lock APACHE_LOG_DIR=/tmp/apache2/log
mkdir -p "$APACHE_RUN_DIR" "$APACHE_LOCK_DIR" "$APACHE_LOG_DIR"
ENVVARS
. /etc/apache2/envvars
# Apache refuses to run as root; the test only parses the configuration.
APACHE_RUN_USER=www-data APACHE_RUN_GROUP=www-data apache2 -t
rm -rf /tmp/apache2

# The app: drop what only builds, tests or documents it. public/docs (the built user guide) stays.
cd /app
rm -rf tests docs docker node_modules .git .github .gitignore .gitattributes .editorconfig .env.ci .env.example-dev \
  package.json package-lock.json vite.config.js phpunit.xml pun.toml boost.json DESIGN.md PRODUCT.md
# Same as `php artisan storage:link`, which needs a writable /app/public at run time.
ln -sfn /app/storage/app/public /app/public/storage
mkdir -p storage/framework/sessions storage/framework/views storage/framework/testing storage/framework/cache/data \
  storage/logs storage/app/public bootstrap/cache

# Unprivileged user. The app is read-only for it except the storage volume and the cache directory.
groupadd -g 10001 pricebuddy
useradd -u 10001 -g 10001 -M -d /nonexistent -s /usr/sbin/nologin pricebuddy
chown -R 10001:10001 /app/storage /app/bootstrap/cache

# PHP build tools and sources, composer, apt, docs and caches. docker-php-ext-* and pecl are not needed at run time.
rm -rf /usr/src/php* /usr/local/include/php /usr/local/lib/php/build /usr/local/php /usr/bin/composer \
  /usr/local/bin/phpize /usr/local/bin/php-config /usr/local/bin/pecl /usr/local/bin/pear /usr/local/bin/peardev \
  /usr/local/bin/peclcmd /usr/local/bin/docker-php-* /start-app.sh /start-cron.sh /etc/cron.d /etc/supervisor \
  /usr/share/doc /usr/share/man /usr/share/info /usr/share/lintian /usr/share/locale \
  /var/lib/apt/lists /var/cache/apt /var/cache/debconf /var/log/apt /var/log/dpkg.log /var/log/alternatives.log \
  /var/log/cron.log /var/log/apache2/* /root/.composer /root/.cache /tmp/* /var/tmp/*
rm -f /usr/bin/apt /usr/bin/apt-get /usr/bin/apt-cache /usr/bin/apt-config /usr/bin/apt-key /usr/bin/apt-mark
# No setuid or setgid files: nothing here needs them for uid 10001.
find / -xdev -type f -perm /6000 -exec chmod a-s {} +
du -sk / --exclude=/proc --exclude=/sys 2> /dev/null | sed 's/^/rootfs after (KiB): /' || :
PRUNE

# ---- final ----
FROM scratch
COPY --from=prune / /
COPY --from=supervisor /out/pricebuddy-supervisor /usr/local/bin/pricebuddy-supervisor
ARG VERSION
ENV PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    PHP_INI_DIR=/usr/local/etc/php APACHE_CONFDIR=/etc/apache2 APACHE_ENVVARS=/etc/apache2/envvars \
    HOME=/tmp APP_VERSION=v${VERSION}
USER 10001:10001
WORKDIR /app
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/pricebuddy-supervisor"]
