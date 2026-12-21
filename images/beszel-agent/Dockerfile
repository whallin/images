# syntax=docker/dockerfile:1
# Beszel agent from the release source tarball on distroless static, built as upstream's agent image does
# (CGO off, no glibc/NVML build tag) with a trimmed, reproducible binary. Left out: upstream's scratch base (no
# /tmp, no non-root user) and the AMD GPU name table (read only when an AMD GPU is monitored). No smartctl: SMART
# data needs upstream's `-alpine` agent image (smartmontools) or a host install. Symbol table kept (-w only, no -s)
# for eBPF profiling. Runs as 65532 (upstream runs as root); reading the Docker socket needs its group added
# (`--group-add`), see README.md.
ARG GOLANG=golang:1.27.5-trixie@sha256:0927a69e8e51ee2a7c8a9eebd81faf0dc9b363f3192a7e84f8c9b41635565f3c
ARG VERSION
# golang.org/x/net v0.62.0 (upstream's pin) has HIGH CVEs fixed in 0.64.0. Bumped here; drop it once upstream's
# go.mod is past this.
# renovate: datasource=go depName=golang.org/x/net
ARG XNET_VERSION=v0.64.0
ARG SRC_SHA256=8613c593fd447b4602644a73f1ec26d5d8233fa91109192c05a2406e22316c34

FROM --platform=$BUILDPLATFORM ${GOLANG} AS build
ARG VERSION
ARG SRC_SHA256
ARG TARGETARCH
ARG XNET_VERSION
ENV CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GOAMD64=v1 GOTOOLCHAIN=local
ADD --checksum=sha256:${SRC_SHA256} https://github.com/henrygd/beszel/archive/refs/tags/v${VERSION}.tar.gz /src.tgz
WORKDIR /src
RUN tar xzf /src.tgz --strip-components=1
RUN --mount=type=cache,target=/go/pkg/mod go get golang.org/x/net@${XNET_VERSION} && go mod tidy && go mod download
RUN --mount=type=cache,target=/root/.cache/go-build --mount=type=cache,target=/go/pkg/mod \
    go build -trimpath -buildvcs=false -ldflags "-w -buildid=" -o /out/agent ./internal/cmd/agent \
 && install -d -m 0750 /out/state

FROM gcr.io/distroless/static-debian13@sha256:4c2cd1dee442c9a99924a378c7c126fac8fef14771579ef567c3f2bdd7a5122a
LABEL org.opencontainers.image.licenses="MIT"
COPY --from=build /out/agent /agent
# The agent's data dir (fingerprint file).
COPY --from=build --chown=65532:65532 /out/state /var/lib/beszel-agent
USER 65532:65532
VOLUME /var/lib/beszel-agent
ENTRYPOINT ["/agent"]
