# syntax=docker/dockerfile:1
# NZBHydra2 from the upstream Linux amd64 release on distroless base. The release's `core` is a GraalVM native
# image (statically linked), so no JRE is needed and the Python wrapper (nzbhydra2wrapperPy3.py) is not shipped:
# core starts directly with the arguments the wrapper would pass. Left out: the wrapper, the init-system samples
# (systemd, sysv, upstart, rc.d), LinuxServer's s6-overlay, PUID/PGID handling and the Ubuntu base.
# Consequences of no wrapper: in-app update and restore (exit codes 11 and 33) need a new image and a manual
# restore; "restart" exits the process, so run with a restart policy. See README.md.
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS build
ARG VERSION
ARG SOURCE_DATE_EPOCH
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && apt-get update \
 && apt-get install -y --no-install-recommends unzip upx-ucl
ADD --checksum=sha256:2c8af0d759feb6eb2cd70ed7ce2e6fc8313fc83c8384502b10136fbaf838257f \
    https://github.com/theotherp/nzbhydra2/releases/download/v${VERSION}/nzbhydra2-${VERSION}-amd64-linux.zip /nzbhydra2.zip
RUN mkdir -p /out/app/nzbhydra2 /out/config /out/tmp \
 && unzip -q /nzbhydra2.zip core readme.md changelog.md LICENSE -d /out/app/nzbhydra2 \
 && upx -d -q /out/app/nzbhydra2/core && chmod 755 /out/app/nzbhydra2/core && chmod 1777 /out/tmp \
 && ldd /out/app/nzbhydra2/core | sed 's/^/LDD: /' && (grep -aoE '[A-Za-z0-9_./-]*(cacerts|trustStore|ca-certificates|ssl/certs)[A-Za-z0-9_./-]*' /out/app/nzbhydra2/core | sort -u | head -30 | sed 's/^/CERT: /' || true) \
 && find /out -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +

FROM gcr.io/distroless/base-debian13@sha256:90ec1ffea069bc956aefca8e868eaf22db7126950e25fc63913c07a5c518ec75
LABEL org.opencontainers.image.licenses="GPL-3.0-only"
COPY --from=build /out/app/nzbhydra2 /app/nzbhydra2
COPY --from=build --chown=1000:1000 /out/config /config
# Native image: java.io.tmpdir is /tmp; the root filesystem can be read-only with a tmpfs there.
ENV HOME=/tmp
USER 1000:1000
WORKDIR /app/nzbhydra2
VOLUME /config
EXPOSE 5076
ENTRYPOINT ["/app/nzbhydra2/core"]
# The wrapper's own defaults: heap cap 256 MB (its nzbhydra.yml `xmx` setting is read by the wrapper only, so
# change it here), no browser, data in /config. Replace the whole command to change any of it.
CMD ["-Xmx256M", "-DfromWrapper=true", "-Dfile.encoding=UTF8", "--nobrowser", "--datafolder", "/config"]
