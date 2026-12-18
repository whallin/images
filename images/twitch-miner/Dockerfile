# syntax=docker/dockerfile:1
# Twitch Channel Points Miner v2 on distroless Python. Dependencies are wheels only (no compilers, no apt), installed
# into one site-packages directory; the analytics assets are baked in instead of downloaded from GitHub at start.
# Left out: pre-commit (a dev tool that upstream lists as a runtime requirement; nothing imports it), the Dockerfile's
# compiler toolchain, python 3.9/3.10 and the BUILDX_QEMU_ENV workaround.

# The builder's Python minor must match the distroless one (3.13).
FROM python:3.13-slim-trixie@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7 AS build
ARG VERSION
ARG SOURCE_DATE_EPOCH=0
ENV PYTHONDONTWRITEBYTECODE=1 PIP_DISABLE_PIP_VERSION_CHECK=1 SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH}

ADD https://github.com/rdavydov/Twitch-Channel-Points-Miner-v2.git#${VERSION} /src
WORKDIR /src
# Upstream pins nothing: the newest releases are installed. Compiled packages (pillow, pandas) must come as wheels;
# the pure-Python ones (millify, irc, ...) may build from sdist, which needs no compiler.
RUN --mount=type=cache,target=/root/.cache/pip \
    pip install --only-binary=pillow,pandas --target /opt/site-packages \
      requests websocket-client pillow python-dateutil emoji millify colorama flask irc pandas pytz validators

# Tests and type stubs are not imported by the miner. Bytecode is rebuilt unchecked-hash so the timestamps normalized
# below do not invalidate it.
RUN mkdir -p /out/app && cp -r TwitchChannelPointsMiner /out/app/ \
 && mkdir /out/app/assets && cd assets && cp banner.png charts.html script.js style.css dark-theme.css /out/app/assets/ \
 && cd /opt/site-packages \
 && find . -type d \( -name tests -o -name test -o -name __pycache__ -o -name sboms \) -prune -exec rm -rf {} + \
 && find . \( -name '*.pyi' -o -name 'py.typed' \) -delete \
 && rm -rf pip* bin \
 && PYTHONPATH=/opt/site-packages:/out/app python -c \
      "import TwitchChannelPointsMiner, requests, websocket, PIL, dateutil, emoji, millify, colorama, flask, irc, pandas, pytz, validators" \
 && python -m compileall -q -j0 --invalidation-mode unchecked-hash /opt/site-packages /out/app \
 && mkdir -p /out/app/analytics /out/app/cookies /out/app/logs \
 && chown 1000:1000 /out/app/analytics /out/app/cookies /out/app/logs \
 && find /opt/site-packages /out -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +

FROM gcr.io/distroless/python3-debian13@sha256:d8a7b1a5a8bacc87574b8e37fafaa834f87acfca20ee2cbeddda6f4c8fa4764d
LABEL org.opencontainers.image.licenses="GPL-3.0-only"
COPY --from=build /opt/site-packages /opt/site-packages
COPY --from=build /out/app /usr/src/app
COPY --chmod=644 run.py /usr/src/app/run.py

# Writes go to analytics, cookies and logs under /usr/src/app (volumes) and /tmp (HOME); the root filesystem can be
# read-only. Mount your own run.py over /usr/src/app/run.py, as with upstream's image.
ENV PYTHONPATH=/opt/site-packages PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 HOME=/tmp
WORKDIR /usr/src/app
USER 1000:1000
VOLUME ["/usr/src/app/analytics", "/usr/src/app/cookies", "/usr/src/app/logs"]
EXPOSE 5000
ENTRYPOINT ["/usr/bin/python3", "run.py"]
