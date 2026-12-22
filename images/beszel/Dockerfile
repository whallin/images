# syntax=docker/dockerfile:1
# Beszel hub (PocketBase app with the monitoring web UI embedded) from the release source tarball on distroless
# static, built as upstream's `make build-hub` does (web UI with npm, then go build with the dist embedded) but with
# CGO off, as upstream's hub image, and a trimmed, reproducible binary. Left out: upstream's scratch base (no
# /tmp, no non-root user). The base has the CA bundle and zone data. Symbol table kept (-w only, no -s) for eBPF
# profiling; Go keeps frame pointers. Runs as 65532 (upstream runs as root); /beszel_data is owned by it.
ARG NODE=node:24.22.1-trixie-slim@sha256:89c5244bc22a9bc3287d89ebc7e49b9cb5bb84cd40e6175ac3421d5a9f68b95a
ARG GOLANG=golang:1.27.5-trixie@sha256:0927a69e8e51ee2a7c8a9eebd81faf0dc9b363f3192a7e84f8c9b41635565f3c
ARG VERSION
# golang.org/x/net v0.62.0 (upstream's pin) has HIGH CVEs fixed in 0.64.0. Bumped here; drop it once upstream's
# go.mod is past this.
# renovate: datasource=go depName=golang.org/x/net
ARG XNET_VERSION=v0.64.0
ARG SRC_SHA256=8613c593fd447b4602644a73f1ec26d5d8233fa91109192c05a2406e22316c34

# ---- web: the UI bundle, identical for every architecture ----
FROM --platform=$BUILDPLATFORM ${NODE} AS web
ARG VERSION
ARG SRC_SHA256
ADD --checksum=sha256:${SRC_SHA256} https://github.com/henrygd/beszel/archive/refs/tags/v${VERSION}.tar.gz /src.tgz
WORKDIR /src
RUN tar xzf /src.tgz --strip-components=1
WORKDIR /src/internal/site
RUN --mount=type=cache,target=/root/.npm npm ci --no-audit --no-fund \
 && npm run build \
 && rm -rf node_modules

# ---- build: the hub binary with the UI embedded ----
FROM --platform=$BUILDPLATFORM ${GOLANG} AS build
ARG TARGETARCH
ARG XNET_VERSION
ENV CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GOAMD64=v3 GOTOOLCHAIN=local
COPY --from=web /src /src
WORKDIR /src
RUN --mount=type=cache,target=/go/pkg/mod go get golang.org/x/net@${XNET_VERSION} && go mod tidy && go mod download
RUN --mount=type=cache,target=/root/.cache/go-build --mount=type=cache,target=/go/pkg/mod \
    go build -trimpath -buildvcs=false -ldflags "-w -buildid=" -o /out/beszel ./internal/cmd/hub \
 && install -d -m 0750 /out/beszel_data

FROM gcr.io/distroless/static-debian13@sha256:4c2cd1dee442c9a99924a378c7c126fac8fef14771579ef567c3f2bdd7a5122a
LABEL org.opencontainers.image.licenses="MIT"
COPY --from=build /out/beszel /beszel
COPY --from=build --chown=65532:65532 /out/beszel_data /beszel_data
# PocketBase's default data dir is ./beszel_data.
WORKDIR /
USER 65532:65532
VOLUME /beszel_data
EXPOSE 8090
ENTRYPOINT ["/beszel"]
CMD ["serve", "--http=0.0.0.0:8090"]
