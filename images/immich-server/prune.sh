#!/usr/bin/env bash
# Runs inside the upstream image (a throwaway stage): removes everything the server does not execute
# or read, checks the shared-library closure, then removes the shell tooling itself.
set -euo pipefail

doomed=()
keep() { # keep <dir> <name>...: queue everything in <dir> except the named entries for deletion
  local dir=$1 f n k
  shift
  for f in "$dir"/* "$dir"/.[!.]*; do
    [[ -e $f || -L $f ]] || continue
    n=${f##*/}
    for k in "$@"; do [[ $n == "$k" ]] && continue 2; done
    doomed+=("$f")
  done
}

# Build metadata that upstream sets with ENV; the launcher reads it.
env | grep '^IMMICH_' > /etc/immich-build.env

rm -rf /usr/lib/postgresql/*/lib/bitcode

# Docs, locales, headers, static libraries, package-manager state, dev tooling.
rm -rf /usr/share/{doc,man,info,locale,lintian,bash-completion,common-licenses,doc-base,menu,apport} \
  /usr/share/perl/*/pod \
  /usr/include /usr/local/include /usr/local/share /usr/local/lib/node_modules /usr/local/lib/python3* \
  /opt /var/cache /var/log /var/lib/apt /var/lib/dpkg/info /var/lib/dpkg/alternatives \
  /var/lib/dpkg/*-old /var/lib/dpkg/lock* /var/lib/dpkg/triggers /var/lib/dpkg/updates \
  /etc/apt /usr/lib/apt /usr/lib/dpkg /etc/dpkg /etc/cron* /etc/init.d /etc/logrotate.d /etc/alternatives \
  /root /home /srv /mnt /media /boot
find /usr /build /etc -xdev \( -name '*.a' -o -name '*.la' -o -name '*.pc' -o -name '*.pod' -o -name '*.h' \) -delete
rm -rf /usr/local/lib/pkgconfig /usr/lib/x86_64-linux-gnu/pkgconfig /usr/lib/pkgconfig

# JS: no source maps, type declarations, docs or native build sources.
find /usr/src/app /build -type f \( -name '*.map' -o -name '*.d.ts' -o -name '*.d.mts' -o -name '*.d.cts' \
  -o -iname '*.md' -o -iname 'CHANGELOG*' -o -name '*.markdown' \) -delete
rm -rf /usr/src/app/server/node_modules/.pnpm/better-sqlite3@*/node_modules/better-sqlite3/{deps,src} \
  /usr/src/app/server/pnpm-lock.yaml /usr/src/app/server/pnpm-workspace.yaml
find /usr/src/app -type d -empty -delete

# Launcher scripts replace the bash ones.
cd /usr/src/app/server/bin
rm -f start.sh get-cpus.sh immich-dev immich-healthcheck immich-admin
ln -s start.mjs immich-admin
ln -s healthcheck.mjs immich-healthcheck

# Every kept binary and library must resolve (ldd needs the shell, so this runs before it is removed).
missing=$(
  find /usr/local/bin /usr/bin /usr/lib/jellyfin-ffmpeg /usr/lib/postgresql /usr/local/lib /usr/lib/x86_64-linux-gnu \
    /usr/src/app -type f \( -perm -u+x -o -name '*.so*' -o -name '*.node' \) -print0 \
    | xargs -0 -r -n 50 ldd 2> /dev/null | awk '/^\/.*:$/ {f=$0} /not found/ {print f, $0}' | sort -u || true
)
if [[ -n $missing ]]; then
  echo "unresolved libraries (file: library; dlopen candidates, check each):" >&2
  echo "$missing" >&2
fi

# Data directory for the non-root user.
mkdir -p /data /tmp
chown 1000:1000 /data
chmod 1777 /tmp

# Executables (last: the script itself needs the shell). Kept: ffmpeg/ffprobe/tini/pigz/gzip/perl (exiftool) and node, restic. No shell, apt or coreutils.
keep /usr/bin tini ffmpeg ffprobe pigz unpigz gzip perl perl5.40.1 env
keep /usr/sbin
keep /usr/local/bin node restic restic-proxy
for v in /usr/lib/postgresql/*; do keep "$v/bin" pg_dump pg_dumpall psql; done

# One last rm: it deletes the shell tooling (and this script) while it runs.
rm -rf -- "${doomed[@]}" /prune.sh
