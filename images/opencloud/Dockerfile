# syntax=docker/dockerfile:1
# OpenCloud from the release source tarball on distroless static: the web UI is the release's prebuilt
# web.tar.gz (opencloud-eu/web, the version services/web/Makefile pins), the built-in IdP UI is built with
# pnpm as upstream's `make node-generate-prod` does, and the binary is built as `make -C opencloud
# release-linux-docker-amd64` does (CGO off, netgo, disable_crypt, upstream's ldflags and /etc/opencloud and
# /var/lib/opencloud as default config and data paths). Built here instead of repacking the release binary
# because that binary carries Go 1.26.9 and old golang.org/x/net and klauspost/compress, which have fixable
# HIGH CVEs. Left out: Alpine, bash, curl, imagemagick, inotify-tools, patch, tree, attr and libc6-compat
# (the static binary needs none of them; Go's built-in MIME table stands in for mailcap), -buildmode=pie, and
# stripping (-w only, symbol table kept for eBPF profiling).
FROM --platform=$BUILDPLATFORM node:24-alpine@sha256:deb5d6677935319519001805859a80efb24b45a7e9e291f574809f3b938eba6f AS idp
ARG VERSION
ADD --checksum=sha256:c36f93446c1f3dad71d1f743296061c1a502bfecc139bf96b9dda8eeb6aa50fc https://github.com/opencloud-eu/opencloud/archive/refs/tags/v${VERSION}.tar.gz /src.tgz
WORKDIR /src
RUN tar xzf /src.tgz --strip-components=1 "opencloud-${VERSION}/services/idp"
WORKDIR /src/services/idp
# The pnpm version is the one package.json pins (packageManager).
RUN --mount=type=cache,target=/root/.local/share/pnpm/store \
    npm install -g pnpm@11.1.3 \
 && pnpm install --frozen-lockfile \
 && pnpm build \
 && cp src/images/favicon.svg assets/identifier/static/favicon.svg \
 && rm assets/identifier/static/favicon.ico \
 && cp src/images/icon-lilac.svg assets/identifier/static/icon-lilac.svg

FROM --platform=$BUILDPLATFORM golang:1.27.5-trixie@sha256:0927a69e8e51ee2a7c8a9eebd81faf0dc9b363f3192a7e84f8c9b41635565f3c AS build
ARG VERSION
ARG TARGETARCH
# golang.org/x/net v0.62.0 and klauspost/compress v1.20.1 (upstream's pins) have HIGH CVEs fixed in the versions
# below. Bumped here; drop each once upstream's go.mod is past it.
# renovate: datasource=go depName=golang.org/x/net
ARG XNET_VERSION=v0.65.0
# renovate: datasource=go depName=github.com/klauspost/compress
ARG COMPRESS_VERSION=v1.21.0
ENV CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GOAMD64=v3 GOTOOLCHAIN=local
ADD --checksum=sha256:c36f93446c1f3dad71d1f743296061c1a502bfecc139bf96b9dda8eeb6aa50fc https://github.com/opencloud-eu/opencloud/archive/refs/tags/v${VERSION}.tar.gz /src.tgz
# Web UI release assets: upstream's WEB_ASSETS_VERSION (services/web/Makefile) for this version.
ADD --checksum=sha256:d89751305cb9703c158f4fc30a00fb8e0a71872768039e2339cf8ce82211b334 https://github.com/opencloud-eu/web/releases/download/v9.0.0/web.tar.gz /web.tgz
WORKDIR /src
RUN tar xzf /src.tgz --strip-components=1 \
 && tar xzf /web.tgz -C services/web/assets/core
COPY --from=idp /src/services/idp/assets/identifier services/idp/assets/identifier
RUN --mount=type=cache,target=/go/pkg/mod \
    go get golang.org/x/net@${XNET_VERSION} github.com/klauspost/compress@${COMPRESS_VERSION} \
 && go mod tidy && go mod download
RUN --mount=type=cache,target=/root/.cache/go-build --mount=type=cache,target=/go/pkg/mod \
    P=github.com/opencloud-eu/opencloud/pkg \
 && go build -mod=readonly -trimpath -buildvcs=false -tags netgo,disable_crypt \
      -ldflags "-w -buildid= \
        -X google.golang.org/protobuf/reflect/protoregistry.conflictPolicy=warn \
        -X '$P/version.Edition=rolling' -X '$P/version.String=${VERSION}' -X '$P/version.Tag=${VERSION}' \
        -X '$P/config/defaults.BaseDataPathType=path' -X '$P/config/defaults.BaseDataPathValue=/var/lib/opencloud' \
        -X '$P/config/defaults.BaseConfigPathType=path' -X '$P/config/defaults.BaseConfigPathValue=/etc/opencloud'" \
      -o /out/opencloud ./opencloud/cmd/opencloud \
 && install -d -o 65532 -g 65532 -m 0750 /out/data /out/config

FROM gcr.io/distroless/static-debian13@sha256:4c2cd1dee442c9a99924a378c7c126fac8fef14771579ef567c3f2bdd7a5122a
LABEL org.opencontainers.image.licenses="Apache-2.0"
COPY --from=build /out/opencloud /usr/bin/opencloud
COPY --from=build --chown=65532:65532 /out/data /var/lib/opencloud
COPY --from=build --chown=65532:65532 /out/config /etc/opencloud
# PROXY_TLS=false: plain HTTP on 9200 for a TLS-terminating reverse proxy in front.
ENV PROXY_TLS=false
WORKDIR /var/lib/opencloud
USER 65532:65532
VOLUME ["/var/lib/opencloud", "/etc/opencloud"]
EXPOSE 9200
ENTRYPOINT ["/usr/bin/opencloud"]
CMD ["server"]
