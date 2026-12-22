# syntax=docker/dockerfile:1
# AdGuard Home from source (static Go binary, CGO off) on distroless static, with the release's prebuilt
# frontend. Built here instead of repacking the release binary because that binary carries Go 1.27.4 and
# golang.org/x/net v0.63.0, which have fixable HIGH CVEs; this uses Go 1.27.5 and a newer x/net.
# Left out: Alpine, the shell entrypoint and the Alpine packages (the base has the CA bundle; tzdata is
# embedded in the binary).
# Port 53 as non-root: AdGuard Home's first-run check wants an ambient CAP_NET_BIND_SERVICE (a file
# capability on its own binary is not enough), so the entrypoint is a tiny static launcher (launcher/main.go)
# that carries the file capability (setcap in the caps stage; the xattr survives the stage-to-stage COPY),
# raises it as ambient and execs AdGuard Home. A host must cap_add NET_BIND_SERVICE and must not set
# no-new-privileges (both stop the kernel from applying file capabilities).
FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine3.25@sha256:373193bcdbf03ded14f4fce730caddd5fd877bebf719d7829c50a75589e45c8d AS build
ARG VERSION SOURCE_DATE_EPOCH=0
# The commit v${VERSION} points at: the checkout fails if the tag moves. Bump it with the version in image.yml.
ARG AGH_COMMIT=f22b1d1a1418189d6d2b07742f25df6fc3c4b32b
# golang.org/x/net v0.63.0 (upstream's pin) has HIGH CVEs fixed in 0.64.0. Bumped here; drop it once upstream's
# go.mod is past this.
# renovate: datasource=go depName=golang.org/x/net
ARG XNET_VERSION=v0.64.0
# x86-64-v2, not v3: this image runs on a Celeron J4125 (Synology DS920+), which has no AVX2.
ENV CGO_ENABLED=0 GOOS=linux GOARCH=amd64 GOAMD64=v2
ADD --checksum=$AGH_COMMIT https://github.com/AdguardTeam/AdGuardHome.git#v${VERSION} /src
# The web UI is the release's prebuilt frontend (the build/ directory main.go embeds); checksum from checksums.txt.
ADD --checksum=sha256:aac615d53d86b821038937614b1746193fb1e7a92eb1a11943580476d9a16c92 \
    https://github.com/AdguardTeam/AdGuardHome/releases/download/v${VERSION}/AdGuardHome_frontend.tar.gz /frontend.tgz
COPY launcher/main.go /launcher/main.go
WORKDIR /src
# Flags as upstream's scripts/make/go-build.sh, except the symbol table is kept (-w only) for the eBPF profiler.
RUN --mount=type=cache,target=/root/.cache/go-build --mount=type=cache,target=/go/pkg/mod \
    tar xzf /frontend.tgz \
 && go get golang.org/x/net@${XNET_VERSION} \
 && go mod tidy \
 && P=github.com/AdguardTeam/AdGuardHome/internal/version \
 && go build -trimpath -buildvcs=false \
      -ldflags "-w -buildid= -X $P.version=v${VERSION} -X $P.channel=release -X $P.committime=${SOURCE_DATE_EPOCH}" \
      -o /out/AdGuardHome . \
 && go build -trimpath -buildvcs=false -ldflags "-s -w -buildid=" -o /out/cap-launch /launcher/main.go \
 && mkdir -p /out/opt/adguardhome/work /out/opt/adguardhome/conf

FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS caps
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && apt-get update \
 && apt-get install -y --no-install-recommends libcap2-bin
COPY --from=build /out/cap-launch /out/cap-launch
RUN setcap cap_net_bind_service=+eip /out/cap-launch \
 && getcap /out/cap-launch

FROM gcr.io/distroless/static-debian13@sha256:4c2cd1dee442c9a99924a378c7c126fac8fef14771579ef567c3f2bdd7a5122a
COPY --from=build /out/AdGuardHome /opt/adguardhome/AdGuardHome
# No --chown on the launcher: chown would clear its file capability. The data dirs are owned by 65532 below.
COPY --from=caps /out/cap-launch /usr/local/bin/cap-launch
COPY --from=build --chown=65532:65532 /out/opt/adguardhome/work /opt/adguardhome/work
COPY --from=build --chown=65532:65532 /out/opt/adguardhome/conf /opt/adguardhome/conf
USER 65532:65532
WORKDIR /opt/adguardhome/work
EXPOSE 53/tcp 53/udp 67/udp 68/udp 80/tcp 443/tcp 443/udp 853/tcp 853/udp 3000/tcp 5443/tcp 5443/udp 6060/tcp
VOLUME ["/opt/adguardhome/conf", "/opt/adguardhome/work"]
ENTRYPOINT ["/usr/local/bin/cap-launch", "/opt/adguardhome/AdGuardHome"]
CMD ["--no-check-update", "-c", "/opt/adguardhome/conf/AdGuardHome.yaml", "-w", "/opt/adguardhome/work"]
