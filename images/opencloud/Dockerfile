# syntax=docker/dockerfile:1
# OpenCloud: the upstream release binary (static PIE, web UI and built-in IdP embedded) on distroless static.
# Repacked rather than built from source because the web UI and the IdP are node builds fetched at release time;
# upstream's Docker image is the same binary on Alpine. Left out: Alpine, bash, curl, imagemagick, inotify-tools,
# patch, tree, attr and libc6-compat (none are needed by the static binary; mailcap's MIME map is replaced by
# Go's built-in table). Config and data paths are upstream's image defaults (/etc/opencloud, /var/lib/opencloud),
# set through OC_CONFIG_DIR and OC_BASE_DATA_PATH since the release binary is not built with them.
FROM alpine:3.25@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e AS build
ARG VERSION
ADD --checksum=sha256:b481d520b383e8fe2c1cac2cd0e2b08c65a1dddd1be857f89d33b75c70c7897c \
    https://github.com/opencloud-eu/opencloud/releases/download/v${VERSION}/opencloud-${VERSION}-linux-amd64 /out/opencloud
RUN chmod 0755 /out/opencloud \
 && install -d -o 65532 -g 65532 -m 0750 /out/data /out/config

FROM gcr.io/distroless/static-debian13@sha256:4c2cd1dee442c9a99924a378c7c126fac8fef14771579ef567c3f2bdd7a5122a
LABEL org.opencontainers.image.licenses="Apache-2.0"
COPY --from=build /out/opencloud /usr/bin/opencloud
COPY --from=build --chown=65532:65532 /out/data /var/lib/opencloud
COPY --from=build --chown=65532:65532 /out/config /etc/opencloud
# PROXY_TLS=false: plain HTTP on 9200 for a TLS-terminating reverse proxy in front.
ENV OC_CONFIG_DIR=/etc/opencloud OC_BASE_DATA_PATH=/var/lib/opencloud PROXY_TLS=false
WORKDIR /var/lib/opencloud
USER 65532:65532
VOLUME ["/var/lib/opencloud", "/etc/opencloud"]
EXPOSE 9200
ENTRYPOINT ["/usr/bin/opencloud"]
CMD ["server"]
