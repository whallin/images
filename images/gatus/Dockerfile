# syntax=docker/dockerfile:1
# Gatus from the release source tarball on distroless static, built as upstream's Dockerfile does (go build, CGO
# off; the sqlite driver is modernc, pure Go) but with a trimmed, reproducible binary. Left out: upstream's scratch
# base (no /tmp, zone data or non-root user) and its example config, replaced by a minimal self-check. The base
# has the CA bundle and zone data. Symbol table kept (-w only, no -s) for eBPF profiling; Go keeps frame
# pointers. No ICMP (needs raw sockets), so no extra capabilities.
FROM --platform=$BUILDPLATFORM golang:1.27.5-trixie@sha256:0927a69e8e51ee2a7c8a9eebd81faf0dc9b363f3192a7e84f8c9b41635565f3c AS build
ARG VERSION
ARG TARGETARCH
# go-jose v4.1.4, klauspost/compress v1.18.6, x/image v0.40.0 and x/net v0.58.0 (upstream's pins) have HIGH CVEs
# fixed in the versions below. Bumped here; drop each once upstream's go.mod is past it.
# renovate: datasource=go depName=github.com/go-jose/go-jose/v4
ARG JOSE_VERSION=v4.1.9
# renovate: datasource=go depName=github.com/klauspost/compress
ARG COMPRESS_VERSION=v1.21.0
# renovate: datasource=go depName=golang.org/x/image
ARG XIMAGE_VERSION=v0.49.0
# renovate: datasource=go depName=golang.org/x/net
ARG XNET_VERSION=v0.65.0
ENV CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GOAMD64=v3 GOTOOLCHAIN=local
ADD --checksum=sha256:31f14f397188e3d1ffcc8917f0d249572ae5fffb99fe7121d122a90adfb65931 https://github.com/TwiN/gatus/archive/refs/tags/v${VERSION}.tar.gz /src.tgz
WORKDIR /src
RUN tar xzf /src.tgz --strip-components=1
RUN --mount=type=cache,target=/go/pkg/mod \
    go get github.com/go-jose/go-jose/v4@${JOSE_VERSION} github.com/klauspost/compress@${COMPRESS_VERSION} \
      golang.org/x/image@${XIMAGE_VERSION} golang.org/x/net@${XNET_VERSION} && go mod tidy && go mod download
RUN --mount=type=cache,target=/root/.cache/go-build --mount=type=cache,target=/go/pkg/mod \
    go build -trimpath -buildvcs=false -ldflags "-w -buildid=" -o /out/gatus . \
 && install -d -m 0750 /out/config

FROM gcr.io/distroless/static-debian13@sha256:4c2cd1dee442c9a99924a378c7c126fac8fef14771579ef567c3f2bdd7a5122a
LABEL org.opencontainers.image.licenses="Apache-2.0"
COPY --from=build /out/gatus /gatus
COPY --from=build --chown=65532:65532 /out/config /config
COPY --chown=65532:65532 config.yaml /config/config.yaml
# Upstream's image default (its working dir is /); mount config.yaml (or a directory of them) here.
ENV GATUS_CONFIG_PATH=/config/config.yaml
WORKDIR /
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/gatus"]
