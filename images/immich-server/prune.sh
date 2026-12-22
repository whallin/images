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

# Security updates for the shared libraries Trivy flags (apt is still here, and removed below).
want=(libopenexr-3-1-30 libgssapi-krb5-2 libk5crypto3 libkrb5-3 libkrb5support0 libssl3t64 openssl-provider-legacy libc6 libc-bin libzstd1 zlib1g login.defs
  postgresql-client-14 postgresql-client-15 postgresql-client-16 postgresql-client-17 postgresql-client-18)
dpkg-query -W "${want[@]}" >&2
# ca-certificates is gone from the base, so use plain http (apt verifies the signatures itself).
sed -i 's#https://#http://#' /etc/apt/sources.list /etc/apt/sources.list.d/* 2> /dev/null || true
apt-get update -qq
apt-get install -y -qq --no-install-recommends --only-upgrade "${want[@]}"
dpkg-query -W "${want[@]}" >&2

# Drop-in fixes for npm packages with HIGH advisories, same major and dependencies (pinned
# tarballs in the npm-patches stage). Skipped once the upstream image ships other versions.
patch_npm() { # patch_npm <name> <old version> <tarball>
  local dir found=0
  while read -r dir; do
    [[ $(node -p "require('$dir/package.json').version") == "$2" ]] || continue
    rm -rf "${dir:?}"/*
    tar -xzf "$3" -C "$dir" --strip-components=1
    found=1
    echo "patched $dir" >&2
  done < <(find /usr/src/app -type d -path "*/node_modules/$1" -not -path "*/node_modules/$1/*")
  [[ $found == 1 ]] || echo "npm patch for $1 $2 not needed" >&2
}
patch_npm multer 2.4.0 /npm-patches/multer.tgz
patch_npm undici 8.11.2 /npm-patches/undici.tgz
patch_npm ws 8.21.3 /npm-patches/ws.tgz
patch_npm engine.io 6.6.11 /npm-patches/engine.io.tgz
patch_npm systeminformation 5.33.15 /npm-patches/systeminformation.tgz
patch_npm fast-uri 3.1.4 /npm-patches/fast-uri.tgz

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

# Prebuilt addons for musl never load on this glibc image.
find /usr/src/app -type f -name '*musl*.node' -delete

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

# Legacy Intel compute stack (pre-Gen12 OpenCL: IGC 1.x, opencl-clang 14, compute-runtime legacy1), the i965 and
# radeonsi VA-API drivers and the Mesa Intel/Radeon Vulkan drivers with their ICD manifests. Kept: the current
# libigdrcl/IGC 2 (OpenCL tonemapping) and iHD (QSV/VA-API).
rm -rf /etc/OpenCL/vendors/intel_legacy1.icd /usr/lib/x86_64-linux-gnu/intel-opencl/libigdrcl_legacy1.so \
  /usr/lib/x86_64-linux-gnu/libocloc_legacy1.so /usr/local/lib/igc \
  /usr/local/lib/libiga64.so /usr/local/lib/libiga64.so.1* /usr/local/lib/libigc.so /usr/local/lib/libigc.so.1* \
  /usr/local/lib/libigdfcl.so /usr/local/lib/libigdfcl.so.1* /usr/local/lib/libopencl-clang.so /usr/local/lib/libopencl-clang.so.14 \
  /usr/lib/jellyfin-ffmpeg/lib/dri/{i965,radeonsi}_drv_video.so \
  /usr/lib/jellyfin-ffmpeg/lib/libvulkan_{intel,radeon}.so /usr/lib/jellyfin-ffmpeg/share/vulkan
ldconfig

# The kept OpenCL stack must still resolve without them.
for f in /usr/lib/x86_64-linux-gnu/intel-opencl/libigdrcl.so /usr/local/lib/libigc.so.2 /usr/local/lib/libigdfcl.so.2 \
  /usr/local/lib/libopencl-clang2.so.22.1 /usr/lib/jellyfin-ffmpeg/lib/dri/iHD_drv_video.so; do
  [[ -e $f ]] || { echo "missing $f" >&2; exit 1; }
  if ldd "$f" | grep 'not found' >&2; then echo "unresolved libraries in $f" >&2; exit 1; fi
done

# Every kept binary and library must resolve (ldd needs the shell, so this runs before it is removed).
missing=""
while IFS= read -r -d '' f; do
  out=$(ldd "$f" 2> /dev/null | grep 'not found') && missing+="$f:${out//$'\n'/;}"$'\n'
done < <(find /usr/local/bin /usr/bin /usr/lib/jellyfin-ffmpeg /usr/lib/postgresql /usr/local/lib /usr/lib/x86_64-linux-gnu \
  /usr/src/app -type f \( -perm -u+x -o -name '*.so*' -o -name '*.node' \) -print0)
if [[ -n $missing ]]; then
  echo "unresolved libraries (file: library; dlopen candidates, check each):" >&2
  echo "$missing" >&2
fi

# Data directory for the non-root user.
mkdir -p /data /tmp
chown 1000:1000 /data
chmod 1777 /tmp

# dpkg metadata (kept so scanners can read it) lists no package whose files are all gone.
gone='^(apt|libapt-pkg7.0|bash|dash|coreutils|debianutils|diffutils|findutils|grep|sed|tar|wget|util-linux|login|passwd|mount|dpkg|bsdutils|hostname|ncurses-bin|sysvinit-utils|init-system-helpers|intel-igc-core|intel-igc-opencl|intel-opencl-icd-legacy1)$'
node -e '
const fs = require("fs");
const gone = new RegExp(process.argv[1]);
const kept = fs.readFileSync("/var/lib/dpkg/status", "utf8").split(/\n\n+/)
  .filter((p) => p && !gone.test(p.match(/^Package: (.*)$/m)?.[1] ?? ""));
fs.writeFileSync("/var/lib/dpkg/status.new", kept.join("\n\n") + "\n\n");
' "$gone"
mv /var/lib/dpkg/status.new /var/lib/dpkg/status

# Executables (last: the script itself needs the shell). Kept: ffmpeg/ffprobe/tini/pigz/gzip/perl (exiftool) and node, restic. No shell, apt or coreutils.
keep /usr/bin tini ffmpeg ffprobe pigz unpigz gzip perl perl5.40.1 env
keep /usr/sbin
keep /usr/local/bin node restic restic-proxy
for v in /usr/lib/postgresql/*; do keep "$v/bin" pg_dump pg_dumpall psql; done

# One last rm: it deletes the shell tooling (and this script) while it runs.
rm -rf -- "${doomed[@]}" /prune.sh /npm-patches
