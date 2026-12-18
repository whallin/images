# syntax=docker/dockerfile:1
# Tautulli from the release tarball on distroless Python. Upstream vendors its dependencies in lib/ (requirements.txt only
# documents them), so there is no venv: lib/ is copied as is, minus tests, macOS/Windows-only modules and caches. Bytecode
# is built here, there is no shell (upstream's start.sh/gosu/PUID/PGID are not needed), and writes go only to /config.

# The builder's Python minor must match the distroless one (3.13) so the bytecode loads.
FROM python:3.13-slim-trixie@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7 AS build
ARG VERSION SOURCE_DATE_EPOCH=0
# COMMIT is the commit the release tag points at (upstream's image writes it to version.txt); both it and the checksum
# change with every VERSION bump:
#   gh api repos/Tautulli/Tautulli/git/ref/tags/v$VERSION --jq .object.sha
#   curl -sL https://github.com/Tautulli/Tautulli/archive/refs/tags/v$VERSION.tar.gz | sha256sum
ARG COMMIT=1034216173d973d1a5e7afc251097037479eef3a
ARG TARBALL_SHA256=68088f1ea912c4c4b05cf3ef9ad5ecdc22934b8ca8d341bda0d0e132fc1cdb59
ADD --checksum=sha256:${TARBALL_SHA256} https://github.com/Tautulli/Tautulli/archive/refs/tags/v${VERSION}.tar.gz /tautulli.tar.gz
ENV PYTHONDONTWRITEBYTECODE=1
RUN mkdir /app /config && tar -xzf /tautulli.tar.gz -C /app --strip-components=1 \
      "Tautulli-${VERSION}/Tautulli.py" "Tautulli-${VERSION}/plexpy" "Tautulli-${VERSION}/lib" \
      "Tautulli-${VERSION}/data" "Tautulli-${VERSION}/LICENSE" \
 && cd /app \
 && echo master > branch.txt && echo "${COMMIT}" > version.txt \
 # Plugs into Tautulli's "Docker volume mounted" check (it warns when /config/DOCKER is missing).
 && touch /config/DOCKER \
 # Tests, macOS (rumps, osxnotify) and Windows (infi) only modules, py2 shims and packaging metadata.
 && rm -rf lib/rumps lib/osxnotify lib/infi \
 && find lib plexpy -type d \( -name tests -o -name test -o -name __pycache__ -o -name '*.dist-info' \) -prune -exec rm -rf {} + \
 # lib/ also holds Python 2 shims that do not compile on 3; the failures are irrelevant, they are never imported.
 && { python -m compileall -q -j0 --invalidation-mode unchecked-hash Tautulli.py plexpy lib >/dev/null || true; } \
 && chown -R 1000:1000 /config \
 && find /app /config -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +

FROM gcr.io/distroless/python3-debian13@sha256:d8a7b1a5a8bacc87574b8e37fafaa834f87acfca20ee2cbeddda6f4c8fa4764d
LABEL org.opencontainers.image.licenses="GPL-3.0-only"
ENV TAUTULLI_DOCKER=True TZ=UTC PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
COPY --from=build /app /app
COPY --from=build --chown=1000:1000 /config /config
WORKDIR /app
# 1000 is the user upstream's image runs Tautulli as by default (PUID/PGID), so existing /config volumes stay readable.
USER 1000:1000
VOLUME /config
EXPOSE 8181
ENTRYPOINT ["/usr/bin/python3", "/app/Tautulli.py", "--datadir", "/config", "--nolaunch"]
