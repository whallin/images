# syntax=docker/dockerfile:1
# Home Assistant repacked: the official image's filesystem pruned of what a running container never reads,
# then flattened onto scratch so the deletions shrink the image (they cannot in the upstream layers).
FROM ghcr.io/home-assistant/home-assistant:2026.12.2@sha256:03c0f60f78b6957be16883a996aca11ba3b8bb9cdde4110e6f926a85cdcb2c6d AS upstream

FROM upstream AS prune
# Evidence for the deletions: where the bytes are.
RUN <<'REPORT'
#!/bin/sh
echo "=== top-level sizes"; du -xsk /* 2>/dev/null | sort -rn | head -30
echo "=== biggest dirs"; du -xk -d4 / 2>/dev/null | sort -rn | head -70
echo "=== site-packages biggest"; du -xk -d1 /usr/local/lib/python3*/site-packages 2>/dev/null | sort -rn | head -50
echo "=== setuid/setgid"; find / -xdev -perm /6000 -type f
echo "=== by kind (KiB)"
for p in '*.a' '*.pyi' '*.h' '*.md' '*.txt' '*.c' '*.cpp' '*.pxd' '*.pyx' '*.map' '*.po' '*.mo' '*.pyc' '*.so*'; do
  echo "$p $(find / -xdev -name "$p" -type f -exec du -sk {} + 2>/dev/null | awk '{s+=$1} END {print s+0}')"
done
echo "tests/test dirs $(find / -xdev -type d \( -name tests -o -name test \) -prune -exec du -sk {} + 2>/dev/null | awk '{s+=$1} END {print s+0}')"
echo "=== misc"; du -sk /var/cache/apk /root/.cache /usr/share/doc /usr/share/man /usr/share/info /usr/share/locale /usr/include /usr/share/zoneinfo /usr/lib/python3* /usr/local/include 2>&1
echo "=== apk"; apk info -v 2>/dev/null | head -0; du -sk /usr/lib /usr/local/lib /usr/local/bin /usr/bin /usr/share /usr/src /lib 2>/dev/null
exit 0
REPORT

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
WORKDIR /config
ENTRYPOINT ["/init"]
