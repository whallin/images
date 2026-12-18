FROM ghcr.io/immich-app/immich-server:v3.4.3@sha256:28d427a66d98fd2812211fb596639eab213d3450472b458601cf8de8d2e81440 AS upstream

FROM upstream AS report
RUN set -x; du -xsm /* 2>/dev/null | sort -rn | head -20; \
  du -xm --max-depth=3 /usr /opt /build /etc /var 2>/dev/null | sort -rn | head -70; \
  find / -xdev -type f -size +8M -printf '%s %p\n' 2>/dev/null | sort -rn | head -50; \
  dpkg-query -W -f='${Installed-Size} ${Package}\n' | sort -rn | head -60; \
  dpkg-query -W | wc -l; \
  ls -la /usr/src/app/server /usr/src/app/server/bin /usr/local/bin /usr/local/lib /build; \
  for f in /usr/src/app/server/bin/*; do echo "== $f"; head -c 600 $f; done; \
  which -a get-cpus.sh immich-healthcheck tini ffmpeg ffprobe; \
  node -v; node -e 'console.log(typeof process.execve, Object.keys(process.versions).join())'; \
  ls /usr/src/app/server/node_modules /usr/src/app/server/node_modules/.pnpm | head -100; \
  du -sm /usr/src/app/server/node_modules/.pnpm/* | sort -rn | head -30; \
  ls /usr/lib/x86_64-linux-gnu | grep -E 'mimalloc|vips|heif|raw|jxl|magick'; \
  ls /usr/lib/jellyfin-ffmpeg /usr/lib/jellyfin-ffmpeg/lib | head -80; \
  id; grep -c . /etc/passwd; env | sort

FROM scratch
COPY --from=report /etc/hostname /etc/hostname
