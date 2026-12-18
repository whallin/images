# syntax=docker/dockerfile:1
# ArchiSteamFarm from the upstream linux-x64 release (a self-contained single-file build, .NET runtime
# included) on distroless cc. Upstream ships the framework-dependent build on an Ubuntu 26.04 rock with the
# ASP.NET runtime, ICU, bash and a launcher script (ArchiSteamFarm-Service.sh); here the binary starts directly.
# Left out: the launcher script (so ASF_UID privilege drop and ASF_ARGS are not honoured), systemd/desktop
# files, the HTML shortcuts, ICU (globalization is invariant), the shell, the HEALTHCHECK (probe IPC from outside).
# The release is built for the "linux-x64" variant, not "docker": it can self-update. See README.md.
#   /app/ArchiSteamFarm --no-restart   (cwd /app: config/, logs/, plugins/ and www/ are resolved from it)
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0 AS build
ARG VERSION
ARG SOURCE_DATE_EPOCH
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && apt-get update \
 && apt-get install -y --no-install-recommends unzip
ADD --checksum=sha256:40e8d47c684058fef302971c084b33c041698069772001f14682fe8acddc4e32 \
    https://github.com/JustArchiNET/ArchiSteamFarm/releases/download/${VERSION}/ASF-linux-x64.zip /asf.zip
RUN mkdir -p /out/app /out/config /out/logs /out/dotnet \
 && chmod 1777 /out/dotnet \
 && unzip -q /asf.zip -d /out/app \
 && cd /out/app \
 && rm -rf ArchiSteamFarm-Service.sh ArchiSteamFarm.desktop ArchiSteamFarm@.service ArchiSteamFarm.ico \
      Changelog.html ConfigGenerator.html Manual.html UI.html config logs \
 && chmod 755 ArchiSteamFarm \
 && find /out -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +

FROM gcr.io/distroless/cc-debian13@sha256:d3060f1f46d2e4b2e11b5dfc1244df4402ec9f3e3cc2ecca5eae6bd1ee76890a
LABEL org.opencontainers.image.licenses="Apache-2.0"
COPY --from=build /out/app /app
COPY --from=build --chown=1000:1000 /out/config /app/config
COPY --from=build --chown=1000:1000 /out/logs /app/logs
# .NET's shared-memory directory ($HOME/.dotnet, for the named mutex ASF takes on start) must exist with
# mode 1777 or ASF aborts at startup; a tmpfs over it needs mode=1777 too (see README.md).
COPY --chmod=1777 --from=build /out/dotnet /tmp/.dotnet
# No ICU in the image: culture data is invariant (ASF falls back to English text).
ENV HOME=/tmp \
    DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1 \
    DOTNET_CLI_TELEMETRY_OPTOUT=true \
    DOTNET_EnableDiagnostics=0 \
    DOTNET_NOLOGO=true
USER 1000:1000
WORKDIR /app
VOLUME ["/app/config", "/app/logs"]
EXPOSE 1242
ENTRYPOINT ["/app/ArchiSteamFarm", "--no-restart"]
