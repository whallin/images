# syntax=docker/dockerfile:1
# Miniflux from the release source tarball on distroless static, built as upstream's `make miniflux` does
# (go build with the version in internal/version) but with CGO off, so the binary is static and needs no glibc.
# Left out: upstream's distroless base-debian13 (glibc, never loaded by a CGO-free binary) and the pie build.
# The base has the CA bundle and zone data. Symbol table kept (-w only, no -s) for eBPF profiling; Go keeps
# frame pointers. LISTEN_ADDR is upstream's image default.
FROM --platform=$BUILDPLATFORM golang:1.27.5-trixie@sha256:0927a69e8e51ee2a7c8a9eebd81faf0dc9b363f3192a7e84f8c9b41635565f3c AS build
ARG VERSION
ARG TARGETARCH
# The commit tag ${VERSION} points at (the tarball has no .git, so the binary cannot read it itself).
ARG MINIFLUX_COMMIT=a5ff7e7430ac37b1586fc1497ce640cf74ac258c
# golang.org/x/net v0.63.0 (upstream's pin) has HIGH CVEs fixed in 0.64.0. Bumped here; drop it once upstream's
# go.mod is past this.
# renovate: datasource=go depName=golang.org/x/net
ARG XNET_VERSION=v0.64.0
ENV CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GOAMD64=v1 GOTOOLCHAIN=local
ADD --checksum=sha256:b1d3d1d800402cfe2d9d2d20a037d6c7ff16301f747c0a117f3f12008d71eefc https://github.com/miniflux/v2/archive/refs/tags/${VERSION}.tar.gz /src.tgz
WORKDIR /src
RUN tar xzf /src.tgz --strip-components=1
RUN --mount=type=cache,target=/go/pkg/mod go get golang.org/x/net@${XNET_VERSION} && go mod tidy && go mod download
RUN --mount=type=cache,target=/root/.cache/go-build --mount=type=cache,target=/go/pkg/mod \
    P=miniflux.app/v2/internal/version \
 && go build -mod=readonly -trimpath -buildvcs=false \
      -ldflags "-w -buildid= -X '$P.Version=${VERSION}' -X '$P.Commit=${MINIFLUX_COMMIT}'" \
      -o /out/miniflux .

FROM gcr.io/distroless/static-debian13@sha256:4c2cd1dee442c9a99924a378c7c126fac8fef14771579ef567c3f2bdd7a5122a
LABEL org.opencontainers.image.licenses="Apache-2.0"
COPY --from=build /out/miniflux /usr/bin/miniflux
ENV LISTEN_ADDR=0.0.0.0:8080
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/usr/bin/miniflux"]
