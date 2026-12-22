# syntax=docker/dockerfile:1
# cloudflared from the release source tarball on scratch, built as upstream's `make cloudflared` does in its
# container build (CGO off, main.Version/BuildTime, metrics.Runtime=virtual so the metrics server binds
# 0.0.0.0, GOFIPS140=off), plus upstream's Go TLS patch for 1.27.5 (issue 1827). Left out: upstream's Debian
# base-debian13 (glibc, which a CGO-free static binary never loads) and the pie default. Symbol table
# kept (-w only, no -s) for eBPF profiling; Go keeps frame pointers. NO_AUTOUPDATE=true and the entrypoint
# are upstream's. Zone data is the Go toolchain's zoneinfo.zip, CA certificates are the builder's.
FROM --platform=$BUILDPLATFORM golang:1.27.5-trixie@sha256:0927a69e8e51ee2a7c8a9eebd81faf0dc9b363f3192a7e84f8c9b41635565f3c AS build
ARG VERSION
ARG TARGETARCH
# x86-64-v2, not v3: it also runs on a Celeron J4125 without AVX2. Its TLS and QUIC crypto picks AES-NI and AVX2
# at run time either way, so v3 bought next to nothing.
ENV CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH GOAMD64=v2 GOFIPS140=off GOTOOLCHAIN=local
ADD --checksum=sha256:e3d378cd68010c3f911b9ca33b3b3ea434de21ad5b0863ed5ceecaa311247a4a https://github.com/cloudflare/cloudflared/archive/refs/tags/${VERSION}.tar.gz /src.tgz
WORKDIR /src
RUN tar xzf /src.tgz --strip-components=1 \
 && cd "$(go env GOROOT)" && git apply /src/.ci/patches/go-1.27.5-tls-no-sig-algs-cert.patch
RUN --mount=type=cache,target=/go/pkg/mod go mod download
RUN --mount=type=cache,target=/root/.cache/go-build --mount=type=cache,target=/go/pkg/mod \
    go build -mod=readonly -trimpath -buildvcs=false \
      -ldflags "-w -buildid= -X main.Version=${VERSION} -X \"main.BuildTime=$(date -u -r RELEASE_NOTES '+%Y-%m-%d-%H:%M UTC')\" -X github.com/cloudflare/cloudflared/metrics.Runtime=virtual" \
      -o /out/cloudflared ./cmd/cloudflared \
 && cp "$(go env GOROOT)/lib/time/zoneinfo.zip" /out/zoneinfo.zip

FROM scratch
COPY --from=build /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
COPY --from=build /out/zoneinfo.zip /usr/share/zoneinfo.zip
COPY --from=build /out/cloudflared /usr/local/bin/cloudflared
COPY <<EOF2 /etc/passwd
nonroot:x:65532:65532:nonroot:/home/nonroot:/sbin/nologin
EOF2
COPY <<EOF2 /etc/group
nonroot:x:65532:
EOF2
ENV SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt ZONEINFO=/usr/share/zoneinfo.zip NO_AUTOUPDATE=true
USER 65532:65532
ENTRYPOINT ["cloudflared"]
CMD ["version"]
