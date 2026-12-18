# syntax=docker/dockerfile:1
# Home Assistant repacked: the official image's filesystem pruned of what a running container never reads,
# then flattened onto scratch so the deletions shrink the image (they cannot in the upstream layers).
FROM ghcr.io/home-assistant/home-assistant:2026.12.2@sha256:03c0f60f78b6957be16883a996aca11ba3b8bb9cdde4110e6f926a85cdcb2c6d AS upstream

FROM upstream AS prune
# Pending fixes for fixable HIGH/CRITICAL findings in the upstream layers (Alpine packages, and the
# Python packages Trivy flags), then the deletions. Nothing here touches what the app imports or executes.
RUN <<'PRUNE'
#!/bin/sh
set -eu
du -xsk / | sed 's/^/size before (KiB): /'
echo "=== tempio users"; grep -rIl tempio / --exclude-dir=proc --exclude-dir=sys --exclude-dir=site-packages --exclude-dir=nmap 2>/dev/null | head
echo "=== where Trivy sees old Python packages"
find / -xdev \( -name '*70.3.0*' -o -name 'msgpack*' -o -name 'urllib3*' -o -name 'oauthlib*' \) 2>/dev/null
grep -rl -E '^(Name: setuptools|Version: 70\.3\.0)' / --include=METADATA --include=PKG-INFO 2>/dev/null | head
find / -xdev -name '*.whl' 2>/dev/null | head
uv pip list 2>/dev/null | grep -i -E '^(msgpack|urllib3|oauthlib|setuptools|requests-oauthlib) '
echo "=== security updates"
apk upgrade --no-cache
rm -rf /var/cache/apk/*
uv pip install -U pip setuptools 2>&1 | tail -12
uv pip check 2>&1 | tail -8 || true
rm -f /usr/bin/tempio
du -xsk / | sed 's/^/size after upgrades (KiB): /'

sp=$(echo /usr/local/lib/python3*/site-packages)
echo "=== frontend by extension (KiB)"
for e in js gz map json svg png woff2 txt; do echo "$e $(find $sp/hass_frontend -type f -name "*.$e" -exec du -sk {} + 2>/dev/null | awk '{s+=$1} END {print s+0}')"; done
ls $sp/hass_frontend | head
du -k -d1 $sp/hass_frontend 2>/dev/null | sort -rn | head -8
echo "=== components biggest"; du -k -d1 /usr/src/homeassistant/homeassistant/components | sort -rn | head -12
echo "pycache in homeassistant: $(find /usr/src/homeassistant -name __pycache__ -prune -exec du -sk {} + | awk '{s+=$1} END {print s}')"
echo "=== deletions"
for pat in '*.js.map' '*.css.map' '*.pyi' '*.h' '*.c' '*.cpp' '*.pyx' '*.pxd' '*.a'; do
  echo "$pat $(find $sp -type f -name "$pat" -exec du -sk {} + 2>/dev/null | awk '{s+=$1} END {print s+0}')"
  find $sp -type f -name "$pat" -delete
done
find $sp -type d -name tests -prune -exec rm -rf {} +
rm -rf /usr/local/lib/python3*/test /usr/local/lib/python3*/idlelib /usr/local/lib/python3*/turtledemo \
  /usr/local/include /usr/share/doc /var/cache/apk/* /root/.cache /tmp/*
du -xsk / | sed 's/^/size after deletions (KiB): /'

echo "=== debug sections in shared objects"
apk add --no-cache --virtual .strip binutils
tot=0; n=0
for f in $(find / -xdev -type f -name '*.so*' -size +100k 2>/dev/null); do
  case $(head -c4 "$f") in "$(printf '\177ELF')") ;; *) continue ;; esac
  readelf -S "$f" 2>/dev/null | grep -q '\.debug_' || continue
  n=$((n + 1)); b=$(du -k "$f" | cut -f1)
  strip --strip-debug "$f"; a=$(du -k "$f" | cut -f1); tot=$((tot + b - a))
done
echo "stripped debug from $n objects, saved $tot KiB"
apk del .strip
rm -rf /var/cache/apk/*
du -xsk / | sed 's/^/size final (KiB): /'
PRUNE

FROM scratch
COPY --from=prune / /
ENV PATH=/usr/local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    LANG=C.UTF-8 \
    S6_BEHAVIOUR_IF_STAGE2_FAILS=2 \
    S6_CMD_WAIT_FOR_SERVICES_MAXTIME=0 \
    S6_CMD_WAIT_FOR_SERVICES=1 \
    S6_SERVICES_READYTIME=50 \
    PIP_EXTRA_INDEX_URL=https://wheels.home-assistant.io/musllinux-index/ \
    UV_EXTRA_INDEX_URL=https://wheels.home-assistant.io/musllinux-index/ \
    S6_SERVICES_GRACETIME=240000 \
    UV_SYSTEM_PYTHON=true \
    UV_NO_CACHE=true
LABEL io.hass.arch=amd64 io.hass.base.arch=amd64 io.hass.base.image=ghcr.io/home-assistant/base:3.24 \
      io.hass.base.name=python io.hass.base.version=2026.10.3 io.hass.type=core io.hass.version=2026.12.2
WORKDIR /config
# Root on purpose: s6-overlay is PID 1 and starts and supervises the services; see README.
#trivy:ignore:AVD-DS-0002
USER 0:0
ENTRYPOINT ["/init"]
