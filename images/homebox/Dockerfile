# syntax=docker/dockerfile:1
# Homebox (sysadminsmedia fork) from the checksummed release source tarball, built like upstream's Dockerfile
# (Nuxt `generate` for the frontend, embedded in the Go binary) but on distroless static instead of alpine as
# root. Static binary (CGO off, `-tags nodynamic`: the AVIF/WebP/HEIF decoders use their built-in WASM
# fallback instead of probing for shared libraries), non-root 65532, SQLite or PostgreSQL. See README.md.
#   /app/api /data/config.yml   (cwd /app, port 7745, data in /data)
ARG NODE=node:22-trixie-slim@sha256:45721e27b64d8e502e2f73c1662ecc4ec1e21da6c750402cbff7b508b4e42298
ARG GO=golang:1.27.5-trixie@sha256:0927a69e8e51ee2a7c8a9eebd81faf0dc9b363f3192a7e84f8c9b41635565f3c
ARG BASE=gcr.io/distroless/static-debian13@sha256:4c2cd1dee442c9a99924a378c7c126fac8fef14771579ef567c3f2bdd7a5122a
ARG VERSION
ARG SRC_SHA256=db2e13136dd046d644ee173924a4bfd596f6954598eb064acc4b3153b3993c17

FROM --platform=$BUILDPLATFORM ${NODE} AS src
ARG VERSION
ARG SRC_SHA256
ADD --checksum=sha256:${SRC_SHA256} https://github.com/sysadminsmedia/homebox/archive/refs/tags/v${VERSION}.tar.gz /src.tgz
WORKDIR /src
RUN tar -xzf /src.tgz --strip-components=1

FROM --platform=$BUILDPLATFORM ${NODE} AS frontend
ENV CI=true COREPACK_ENABLE_DOWNLOAD_PROMPT=0 npm_config_store_dir=/pnpm-store
RUN corepack enable
WORKDIR /src/frontend
COPY --from=src /src/frontend ./
RUN --mount=type=cache,target=/pnpm-store --mount=type=cache,target=/root/.cache/node/corepack \
    pnpm install --frozen-lockfile \
 && pnpm build \
 && find .output/public -type f -name '*.map' -delete

FROM --platform=$BUILDPLATFORM ${GO} AS build
ARG VERSION
ARG TARGETARCH
ARG SOURCE_DATE_EPOCH
# The commit tag v${VERSION} points at (the tarball has no .git, so the binary cannot read it itself).
ARG HOMEBOX_COMMIT=1fd28822634a3d5935c002d569559ef46530d4a0
# Upstream's go.mod pins go-jose v4.1.5 and golang.org/x/net v0.61.0, which have HIGH CVEs fixed in the versions
# below. Bumped here; drop each once upstream's go.mod is past it.
# renovate: datasource=go depName=github.com/go-jose/go-jose/v4
ARG GOJOSE_VERSION=v4.1.9
# renovate: datasource=go depName=golang.org/x/net
ARG XNET_VERSION=v0.65.0
ENV CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GOAMD64=v3 GOTOOLCHAIN=local
WORKDIR /src/backend
COPY --from=src /src/backend ./
RUN --mount=type=cache,target=/go/pkg/mod \
    go get github.com/go-jose/go-jose/v4@${GOJOSE_VERSION} golang.org/x/net@${XNET_VERSION} \
 && go mod tidy && go mod download
RUN rm -rf app/api/public
COPY --from=frontend /src/frontend/.output/public app/api/static/public
# Symbol table kept (-w only, no -s) for eBPF profiling; Go keeps frame pointers.
RUN --mount=type=cache,target=/root/.cache/go-build --mount=type=cache,target=/go/pkg/mod \
    go build -mod=readonly -trimpath -buildvcs=false -tags nodynamic \
      -ldflags "-w -buildid= -X main.version=v${VERSION} -X main.commit=${HOMEBOX_COMMIT} -X main.buildTime=${SOURCE_DATE_EPOCH}" \
      -o /out/app/api ./app/api \
 && mkdir -p /out/data \
 && chown 65532:65532 /out/data \
 && find /out -exec touch -h -d "@${SOURCE_DATE_EPOCH}" {} +

FROM ${BASE}
LABEL org.opencontainers.image.licenses="AGPL-3.0-only"
COPY --from=build /out/app /app
COPY --from=build --chown=65532:65532 /out/data /data
# Upstream's image defaults. The storage connection string and SQLite path write under /data.
ENV HBOX_MODE=production \
    HBOX_STORAGE_CONN_STRING=file:///?no_tmp_dir=true \
    HBOX_STORAGE_PREFIX_PATH=data \
    HBOX_DATABASE_SQLITE_PATH=/data/homebox.db?_pragma=busy_timeout=2000&_pragma=journal_mode=WAL&_fk=1&_time_format=sqlite
WORKDIR /app
USER 65532:65532
VOLUME /data
EXPOSE 7745
ENTRYPOINT ["/app/api"]
CMD ["/data/config.yml"]
