# syntax=docker/dockerfile:1
# changedetection.io from the PyPI release wheel, in a venv on distroless python3 (the same Debian 13 Python 3.13
# as the build stage, so the venv's python symlink resolves to the base's /usr/bin/python3). Dependencies are
# binary wheels only, the newest versions the release's pins allow. Left out: Playwright and any browser (use a
# separate browser container such as sockpuppetbrowser over PLAYWRIGHT_DRIVER_URL; the Selenium fetcher, WEBDRIVER_URL,
# goes with selenium and trio), litellm and the LLM stack (openai, tiktoken, tokenizers, huggingface-hub, hf-xet: the
# AI features report litellm as not installed; the imports are lazy), OpenCV (the
# app falls back to pixelmatch for image comparison), poppler's pdftohtml (PDF to text), generated glibc locales
# (LC_ALL=C.UTF-8, so numbers in the price overview have no thousands separators), docker-entrypoint.sh
# (EXTRA_PACKAGES pip-installs at start; there is no pip or shell here), pytest and its plugins, the app's tests.
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS build
ARG VERSION
ARG SOURCE_DATE_EPOCH
ENV PYTHONDONTWRITEBYTECODE=1 PIP_DISABLE_PIP_VERSION_CHECK=1 PIP_NO_CACHE_DIR=1 PIP_ONLY_BINARY=:all:
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && apt-get update \
 && apt-get install -y --no-install-recommends python3 python3-venv
# PyPI's wheel URL carries a content hash: update it with the checksum on a version bump.
ADD --checksum=sha256:1663274104476ba45a75e79d6d5b9cc70226a879b8a3ba06033735afb47543b5 \
    https://files.pythonhosted.org/packages/14/a8/c1500ae24f2c24f88d812dee875760cf4a7cfbebd5a2dc636c22d10fbcc5/changedetection_io-${VERSION}-py3-none-any.whl \
    /changedetection_io-${VERSION}-py3-none-any.whl
RUN python3 -m venv /opt/venv \
 # feedgen is the one pure-Python sdist-only dependency.
 && /opt/venv/bin/pip install -q --no-binary feedgen /changedetection_io-${VERSION}-py3-none-any.whl \
 && /opt/venv/bin/pip uninstall -q -y pytest pytest-flask pytest-mock pytest-xdist iniconfig execnet \
 # The LLM stack and the Selenium fetcher go, with what only they pulled in. changedetection.io's metadata lists
 # litellm, selenium and pytest as hard requirements and its lazy imports guard their absence, so drop those lines
 # for pip check to pass.
 && /opt/venv/bin/pip uninstall -q -y litellm openai tiktoken tokenizers hf-xet huggingface-hub selenium trio trio-websocket \
      sortedcontainers websocket-client aiohttp boto3 cachetools fastuuid filelock fsspec h2 httpx httpx2 importlib_metadata jiter sniffio \
 && sed -i '/^Requires-Dist: \(litellm\|selenium\|pytest\)/d' /opt/venv/lib/python3*/site-packages/changedetection_io-*.dist-info/METADATA \
 && /opt/venv/bin/pip check \
 # pip itself goes too: its vendored metadata lists packages Trivy would report, and nothing installs at runtime.
 && /opt/venv/bin/pip uninstall -q -y pip \
 && cd /opt/venv/lib/python3*/site-packages \
 && find . -type d \( -name tests -o -name test -o -name sboms \) -prune -exec rm -rf {} + \
 && /opt/venv/bin/python3 -m compileall -q -j0 --invalidation-mode unchecked-hash /opt/venv/lib \
 && mkdir -p /out/datastore \
 && find /opt/venv /out -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +

FROM gcr.io/distroless/python3-debian13@sha256:ea9e345788506e3b546f48ac256f461ab4c98bd08360878ae27fb1ec500304f0
LABEL org.opencontainers.image.licenses="Apache-2.0"
COPY --from=build /opt/venv /opt/venv
# Debian's openssl.cnf with SECLEVEL=1, as upstream's image (re #80: sites with weak or old cipher suites).
COPY openssl.cnf /etc/ssl/changedetection-openssl.cnf
COPY --from=build --chown=1000:1000 /out/datastore /datastore
ENV PATH=/opt/venv/bin:$PATH VIRTUAL_ENV=/opt/venv HOME=/tmp OPENSSL_CONF=/etc/ssl/changedetection-openssl.cnf LC_ALL=C.UTF-8 PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1
USER 1000:1000
WORKDIR /datastore
VOLUME /datastore
EXPOSE 5000
ENTRYPOINT ["/opt/venv/bin/changedetection.io"]
CMD ["-d", "/datastore"]
