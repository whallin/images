# syntax=docker/dockerfile:1
# AdGuard Home from the official release tarball (static Go binary, CGO off) on distroless static.
# Left out: Alpine, the shell entrypoint and the Alpine packages (the base already has the CA bundle
# and tzdata).
# Port 53 as non-root: cap_net_bind_service is set as a file capability on the binary (setcap in the
# build stage); the xattr survives the stage-to-stage COPY. A host must cap_add NET_BIND_SERVICE and
# must not set no-new-privileges (both stop the kernel from applying file capabilities).
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS build
ARG VERSION
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && apt-get update \
 && apt-get install -y --no-install-recommends libcap2-bin
# The checksum is the one published in checksums.txt of the release.
ADD --checksum=sha256:65272303eebdbf85f12a752e3c6e779c2761aa77f98ee03f9ff20134314fec2c \
    https://github.com/AdguardTeam/AdGuardHome/releases/download/v${VERSION}/AdGuardHome_linux_amd64.tar.gz /agh.tgz
RUN mkdir -p /out/opt/adguardhome/work /out/opt/adguardhome/conf \
 && tar xzf /agh.tgz -C /tmp ./AdGuardHome/AdGuardHome \
 && install -m 0755 /tmp/AdGuardHome/AdGuardHome /out/AdGuardHome \
 && setcap cap_net_bind_service=+ep /out/AdGuardHome \
 && getcap /out/AdGuardHome

FROM gcr.io/distroless/static-debian13@sha256:4c2cd1dee442c9a99924a378c7c126fac8fef14771579ef567c3f2bdd7a5122a
# No --chown here: chown would clear the file capability. The data dirs are owned by 65532 below.
COPY --from=build /out/AdGuardHome /opt/adguardhome/AdGuardHome
COPY --from=build --chown=65532:65532 /out/opt/adguardhome/work /opt/adguardhome/work
COPY --from=build --chown=65532:65532 /out/opt/adguardhome/conf /opt/adguardhome/conf
USER 65532:65532
WORKDIR /opt/adguardhome/work
EXPOSE 53/tcp 53/udp 67/udp 68/udp 80/tcp 443/tcp 443/udp 853/tcp 853/udp 3000/tcp 5443/tcp 5443/udp 6060/tcp
VOLUME ["/opt/adguardhome/conf", "/opt/adguardhome/work"]
ENTRYPOINT ["/opt/adguardhome/AdGuardHome"]
CMD ["--no-check-update", "-c", "/opt/adguardhome/conf/AdGuardHome.yaml", "-w", "/opt/adguardhome/work", "-h", "0.0.0.0"]
