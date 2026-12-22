# syntax=docker/dockerfile:1
# Gotenberg 8 with Chromium and LibreOffice (writer, calc, impress), the full variant. Debian
# trixie slim, never musl: Chromium and LibreOffice are glibc builds. Upstream's image also ships
# draw, math, 50 hyphenation packs, CJK and every Noto script, plus apt state in the layers.
# Gotenberg 8 drives LibreOffice through unoconverter (python3-uno) and keeps the four PDF engines
# (qpdf, pdfcpu, pdftk, exiftool); all of them stay, so every /forms/pdfengines route works.

# The Go binaries, built on the build host. Static, so no libc matters here.
FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine3.25@sha256:373193bcdbf03ded14f4fce730caddd5fd877bebf719d7829c50a75589e45c8d AS go
ARG VERSION TARGETARCH
# renovate: datasource=github-releases depName=pdfcpu/pdfcpu
ARG PDFCPU_VERSION=v0.16.3
# golang.org/x/net v0.62.0 (upstream's pin) has HIGH CVEs fixed in 0.64.0. Bumped here; drop it once upstream's
# go.mod is past this.
# renovate: datasource=go depName=golang.org/x/net
ARG XNET_VERSION=v0.64.0
ENV CGO_ENABLED=0 GOARCH=$TARGETARCH GOAMD64=v3
ADD --checksum=sha256:0b231f8faea9f8dbf7616237ab6f359045950f30a2add7d11de05ecbbb33bfa4 https://github.com/gotenberg/gotenberg/archive/refs/tags/v${VERSION}.tar.gz /src.tgz
ADD --checksum=sha256:4864561bb99633c06f917eae780eccbc98b3ede259b4a774e699a893eff2a56e https://github.com/pdfcpu/pdfcpu/archive/refs/tags/${PDFCPU_VERSION}.tar.gz /pdfcpu.tgz
WORKDIR /src
RUN --mount=type=cache,target=/root/.cache/go-build --mount=type=cache,target=/go/pkg/mod \
    mkdir /pdfcpu && tar xzf /pdfcpu.tgz -C /pdfcpu --strip-components=1 \
 && tar xzf /src.tgz --strip-components=1 \
 && go get golang.org/x/net@${XNET_VERSION} \
 && go build -trimpath -buildvcs=false \
      -ldflags "-s -w -buildid= -X 'github.com/gotenberg/gotenberg/v8/cmd.Version=${VERSION}'" \
      -o /out/gotenberg cmd/gotenberg/main.go \
 && cd /pdfcpu && go build -trimpath -buildvcs=false \
      -ldflags "-s -w -buildid= -X 'main.version=${PDFCPU_VERSION}' -X 'github.com/pdfcpu/pdfcpu/pkg/pdfcpu/model.VersionStr=${PDFCPU_VERSION}' -X main.builtBy=gotenberg" \
      -o /out/pdfcpu ./cmd/pdfcpu \
 && cd /src && cp -r build/chromium-hyphen-data build/chromium-policies build/fonts.conf build/capture-version.sh /out/

# pdftk-java needs a JRE; the modules are the ones upstream's jlink runtime carries for it.
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS jre
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && apt-get update -qq && apt-get upgrade -yqq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends default-jdk-headless binutils \
 && jlink --add-modules java.base,java.desktop,java.naming,java.sql --strip-debug --no-man-pages \
      --no-header-files --compress=zip-6 --output /opt/java \
# Debian's OpenJDK still trusts the eMudhra roots that Debian's ca-certificates and Chromium's policy
# distrust (as upstream does); the loop skips an alias once a newer OpenJDK drops it.
 && for alias in "emsigneccrootcag3 [jdk]" "comodoaaaca [jdk]"; do \
      if keytool -list -keystore /opt/java/lib/security/cacerts -storepass changeit -alias "$alias" > /dev/null 2>&1; then \
        keytool -delete -keystore /opt/java/lib/security/cacerts -storepass changeit -alias "$alias"; \
      fi; \
    done

ADD --checksum=sha256:a694d49bd03e1edd4c23b3ba808bc221eb8a8ccfe7bfd2a0a884b2b2fb425188 https://gitlab.com/api/v4/projects/5024297/packages/generic/pdftk-java/v3.3.3/pdftk-all.jar /pdftk-all.jar
ADD --checksum=sha256:e9b41e9b64849a2b0c20913635a879c530757472a5111896bcb33edefdd12b0b --chmod=755 https://raw.githubusercontent.com/gotenberg/unoconverter/v0.5.0/unoconv /unoconverter

FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0
# tini reaps the processes Chromium and LibreOffice leave behind. curl and /bin/sh stay because
# container health checks call `curl /health` through sh.
# Fonts: metric-compatible Carlito and Caladea plus Liberation for Office documents, DejaVu as the
# fallback, Noto Color Emoji for e-mail. No CJK and no other Noto scripts (Swedish and English).
# LibreOffice comes from trixie-backports, as upstream's does; python3 and python3-uno run unoconverter.
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && printf 'Types: deb\nURIs: http://deb.debian.org/debian\nSuites: trixie-backports\nComponents: main\nSigned-By: /usr/share/keyrings/debian-archive-keyring.pgp\n' \
      > /etc/apt/sources.list.d/backports.sources \
 && apt-get update -qq \
 && apt-get upgrade -yqq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      ca-certificates tini curl chromium qpdf exiftool python3 \
      hyphen-en-gb hyphen-en-us hyphen-sv \
      fonts-crosextra-carlito fonts-crosextra-caladea fonts-liberation fonts-dejavu-core fonts-noto-color-emoji \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends -t trixie-backports \
      libreoffice-writer libreoffice-calc libreoffice-impress python3-uno \
 && ln -s python3 /usr/bin/python \
 && groupadd --gid 1001 gotenberg \
 && useradd --uid 1001 --gid gotenberg --groups root --home-dir /home/gotenberg --no-create-home --shell /usr/sbin/nologin gotenberg \
 && install -d -o 1001 -g 0 -m 775 /home/gotenberg \
# Prune what neither Chromium nor LibreOffice reads headless: docs, locales, Mesa's LLVM software
# rasterizer (Chromium brings SwiftShader and runs with the GPU off), LibreOffice's gallery,
# templates and wizards, and Chromium's UI translations other than English and Swedish.
 && rm -rf /usr/share/doc /usr/share/man /usr/share/info /usr/share/lintian /usr/share/locale \
      /usr/lib/*-linux-gnu/libLLVM* /usr/lib/*-linux-gnu/libgallium* /usr/lib/*-linux-gnu/libz3* \
      /usr/lib/*-linux-gnu/dri /usr/lib/libreoffice/share/gallery /usr/lib/libreoffice/share/template \
      /usr/lib/libreoffice/share/wizards /usr/lib/libreoffice/CREDITS.fodt \
      /usr/share/libreoffice/share/config/images_colibre_dark*.zip /usr/share/icons /usr/lib/chromium/libVkLayer_* \
 && find /usr/lib/*-linux-gnu/gconv -name '*.so' ! -name 'ISO8859-1.so' ! -name 'ISO8859-15.so' \
      ! -name 'UTF-16.so' ! -name 'UTF-32.so' ! -name 'UNICODE.so' ! -name 'CP1252.so' ! -name 'UCS-*' -delete \
 && find /usr/lib/chromium/locales -name '*.pak' ! -name en-US.pak ! -name sv.pak -delete \
 && find / -xdev -type f -perm /6000 -exec chmod a-s {} + \
 && rm -f /usr/bin/apt /usr/bin/apt-get /usr/bin/apt-cache /usr/bin/apt-config /usr/bin/apt-key /usr/bin/apt-mark

COPY --from=jre /opt/java /opt/java
COPY --from=jre /pdftk-all.jar /usr/bin/pdftk-all.jar
COPY --from=jre /unoconverter /usr/bin/unoconverter
COPY --from=go /out/gotenberg /out/pdfcpu /usr/bin/
COPY --from=go --chown=1001:0 /out/chromium-hyphen-data /opt/gotenberg/chromium-hyphen-data
COPY --from=go /out/chromium-policies /etc/chromium/policies/managed
COPY --from=go /out/fonts.conf /etc/fonts/conf.d/100-gotenberg.conf
COPY --from=go /out/capture-version.sh /opt/gotenberg/capture-version.sh

ENV LANG=C.UTF-8 LC_ALL=C.UTF-8 TZ=UTC PATH=/opt/java/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    CHROMIUM_BIN_PATH=/usr/bin/chromium CHROMIUM_HYPHEN_DATA_DIR_PATH=/opt/gotenberg/chromium-hyphen-data \
    LIBREOFFICE_BIN_PATH=/usr/lib/libreoffice/program/soffice.bin UNOCONVERTER_BIN_PATH=/usr/bin/unoconverter \
    PDFTK_BIN_PATH=/usr/bin/pdftk QPDF_BIN_PATH=/usr/bin/qpdf EXIFTOOL_BIN_PATH=/usr/bin/exiftool PDFCPU_BIN_PATH=/usr/bin/pdfcpu \
    GOTENBERG_VERSIONS_DIR_PATH=/opt/gotenberg/versions \
    OTEL_TRACES_EXPORTER=none OTEL_METRICS_EXPORTER=none OTEL_LOGS_EXPORTER=none
# pdftk wrapper (as upstream's), and the versions written at build time so the process need not spawn
# the binaries to report them.
RUN printf '#!/bin/bash\n\nexec java -jar /usr/bin/pdftk-all.jar "$@"' > /usr/bin/pdftk \
 && chmod +x /usr/bin/pdftk \
 && v() { bash /opt/gotenberg/capture-version.sh "$GOTENBERG_VERSIONS_DIR_PATH" "$@"; } \
 && v qpdf "$QPDF_BIN_PATH" --version && v exiftool "$EXIFTOOL_BIN_PATH" -ver \
 && v pdftk "$PDFTK_BIN_PATH" --version && v pdfcpu "$PDFCPU_BIN_PATH" version \
 && v chromium "$CHROMIUM_BIN_PATH" --version && v libreoffice-api "$LIBREOFFICE_BIN_PATH" --version

USER 1001:1001
WORKDIR /home/gotenberg
EXPOSE 3000
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["gotenberg"]
