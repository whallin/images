# syntax=docker/dockerfile:1
# solidtime (Laravel + Octane on FrankenPHP time tracker) repacked from upstream's image. Upstream runs as
# uid 1000 but ships a toolchain (gcc, make, -dev packages, composer, git, vim, curl, wget, install-php-extensions)
# and starts everything under supervisord, with supercronic for the scheduler. Here the app, PHP and FrankenPHP
# are kept from upstream's filesystem, and:
#   - what is only needed to build or administer is removed through dpkg and the result flattened onto scratch;
#   - supervisord and supercronic are replaced by entrypoint.sh: one image, one role per container
#     (http, scheduler, queue), so each is a plain foreground process that Docker restarts;
#   - the frankenphp binary loses its file capability (cap_net_bind_service), which makes it fail to start under
#     --cap-drop=ALL, and nothing here binds a port below 1024;
#   - runtime state (XDG dirs, opcache file cache, bootstrap caches) lives under /tmp, so the root can be read-only.
# The shell stays on purpose: entrypoint.sh is a shell script and Octane starts FrankenPHP through Symfony Process.
FROM solidtime/solidtime:0.25.0@sha256:0d88211a0ca44ace202127e6dc603fdba3a175a1f314771fe10e28608e06242f AS upstream

# ---- prune: upgrade, drop build and admin tooling, set up an unprivileged user ----
FROM upstream AS prune
USER root
COPY --chmod=755 entrypoint.sh /usr/local/bin/solidtime-entrypoint
RUN <<'PRUNE'
#!/bin/bash
set -euxo pipefail
export DEBIAN_FRONTEND=noninteractive
du -sk / --exclude=/proc --exclude=/sys 2> /dev/null | sed 's/^/rootfs before (KiB): /' || :

# Debian security updates first (upstream's image is rebuilt on its own schedule).
apt-get update -qq
apt-get upgrade -y -qq --no-install-recommends

# Remove build and admin packages through dpkg so the package database (which Trivy reads) matches the files.
# gcc-*-base and friends stay: libgcc-s1 and libstdc++6 depend on them. curl and wget are binaries only; libcurl stays.
{ dpkg-query -W -f='${Package}\n' '*-dev' 'gcc*' 'g++*' 'cpp*' 'binutils*' 'libbinutils' 'libctf*' 'libgprofng0' \
    make autoconf automake m4 re2c 'pkgconf*' file dpkg-dev libdpkg-perl patch \
    supervisor vim 'vim-*' git git-man ncdu unzip wget curl procps apt-utils \
    perl 'perl-modules-*' 'libperl*' 'python3*' 'libpython3*' || :; } \
  | grep -Ev -- '-base$' | sort -u | tee /tmp/purge.list | xargs -r dpkg --purge --force-depends || :
# PHP's CGI and debugger SAPIs: Octane runs the embedded SAPI inside frankenphp and artisan uses the CLI.
rm -f /usr/local/bin/php-cgi /usr/local/bin/phpdbg
# Sanitizer runtimes (only gcc and -dev packages link them) and perl-base, whose /usr/bin/perl nothing here runs.
dpkg --purge --force-depends --force-remove-essential perl-base libasan8 libtsan2 libhwasan0 liblsan0 libubsan1 || :
wc -l < /tmp/purge.list
for b in gcc make git supervisord vim curl perl php-cgi phpdbg; do if command -v "$b"; then exit 1; fi; done

# Nothing the purges and removals above left behind may dangle.
find /usr /etc /var/lib/dpkg -xdev -xtype l -print -delete

# FrankenPHP without file capabilities (a copy through cat drops them).
cat /usr/local/bin/frankenphp > /tmp/frankenphp
chmod 755 /tmp/frankenphp
mv /tmp/frankenphp /usr/local/bin/frankenphp

# Unprivileged user. The app is read-only for it except storage and the bootstrap cache.
groupadd -g 10001 solidtime
useradd -u 10001 -g 10001 -M -d /nonexistent -s /usr/sbin/nologin solidtime
userdel --remove --force laravel || :
cd "$ROOT"
# Same as `php artisan storage:link`, which needs a writable public/ at run time.
ln -sfn "$ROOT/storage/app/public" public/storage
# Octane copies its worker script into public/ at start when it is missing, which a read-only root forbids.
cp vendor/laravel/octane/src/Commands/stubs/frankenphp-worker.php public/frankenphp-worker.php
mkdir -p storage/app/public storage/app/private storage/framework/cache/data storage/framework/sessions \
  storage/framework/views storage/framework/testing storage/logs bootstrap/cache
rm -rf storage/logs/* storage/framework/views/* .config .data
chown -R 0:0 "$ROOT"
chown -R 10001:10001 "$ROOT/storage" "$ROOT/bootstrap/cache"

# The app: drop what only builds, documents or tests it. docker/prod/deployment/octane stays (the Caddyfile).
rm -rf .oss-scanner .github .dockerignore .editorconfig .gitattributes .gitignore .npmrc .prettierignore \
  .prettierrc.json CODE_OF_CONDUCT.md CONTRIBUTING.md SECURITY.md components.json package.json package-lock.json \
  vite.config.js vite-module-loader.js
mv docker/prod/deployment/octane/FrankenPHP/Caddyfile /tmp/Caddyfile
rm -rf docker
mkdir -p docker/prod/deployment/octane/FrankenPHP
mv /tmp/Caddyfile docker/prod/deployment/octane/FrankenPHP/Caddyfile
test -f docker/prod/deployment/octane/FrankenPHP/Caddyfile

# Process managers, PHP build tools and sources, composer, apt, docs and caches.
rm -rf /usr/src/php* /usr/local/include/php /usr/local/lib/php/build /usr/bin/composer /usr/bin/supercronic \
  /usr/local/bin/phpize /usr/local/bin/php-config /usr/local/bin/pecl /usr/local/bin/pear /usr/local/bin/peardev \
  /usr/local/bin/peclcmd /usr/local/bin/docker-php-* /usr/local/bin/install-php-extensions \
  /usr/local/bin/start-container /usr/local/bin/healthcheck /etc/supervisor /etc/supervisord.conf /etc/supercronic \
  /etc/caddy /config /data /home/laravel /usr/share/doc /usr/share/man /usr/share/info /usr/share/lintian \
  /usr/share/locale /var/lib/apt/lists /var/cache/apt /var/cache/debconf /var/log/apt /var/log/dpkg.log \
  /var/log/alternatives.log /root/.composer /root/.cache /tmp/* /var/tmp/*
rm -f /usr/bin/apt /usr/bin/apt-get /usr/bin/apt-cache /usr/bin/apt-config /usr/bin/apt-key /usr/bin/apt-mark
# No setuid or setgid files: nothing here needs them for uid 10001.
find / -xdev -type f -perm /6000 -exec chmod a-s {} +
php -m | grep -x redis
php -m | grep -x pdo_pgsql
du -sk / --exclude=/proc --exclude=/sys 2> /dev/null | sed 's/^/rootfs after (KiB): /' || :
PRUNE

# ---- final ----
FROM scratch
COPY --from=prune / /
ENV PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    PHP_INI_DIR=/usr/local/etc/php LANG=C.UTF-8 TZ=UTC ROOT=/var/www/html \
    APP_ENV=production OCTANE_SERVER=frankenphp GODEBUG=cgocheck=0 \
    HOME=/tmp XDG_CONFIG_HOME=/tmp/.config XDG_DATA_HOME=/tmp/.data \
    LOG_CHANNEL=stderr LOG_LEVEL=warning
USER 10001:10001
WORKDIR /var/www/html
EXPOSE 8000
ENTRYPOINT ["/usr/local/bin/solidtime-entrypoint"]
