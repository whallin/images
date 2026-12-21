FROM ghcr.io/immich-app/immich-server:v4.0.0@sha256:88829492f94adbfd74200408039fb0be870ebeff1c374976a55a8bfdc7f90ed0 AS upstream

# The upstream image is the only stage that has a shell, so it is also where the pruning runs. The result is
# flattened into one layer: deletions in a later layer would not shrink the image.
FROM scratch AS npm-patches
ADD --checksum=sha256:b6a535ae5fa87f6cffc90fb213b43c2ea34fdc21dc7ccad3f25caaf009d7fcaa https://registry.npmjs.org/multer/-/multer-2.5.0.tgz /multer.tgz
ADD --checksum=sha256:a765b5e63ab5c6b1b91a59072c88f7857b36f47b09c376762241d177279cdefd https://registry.npmjs.org/undici/-/undici-8.12.2.tgz /undici.tgz
ADD --checksum=sha256:b8bd105a274ae9ca114f8c6ce4d9dbb0c764fe5118ba633c557e1703e297c587 https://registry.npmjs.org/ws/-/ws-8.23.0.tgz /ws.tgz
ADD --checksum=sha256:50a920b701ec25e2e829a3dab064d3b9e15b88566681e4f1da1139854d527629 https://registry.npmjs.org/engine.io/-/engine.io-6.6.13.tgz /engine.io.tgz
ADD --checksum=sha256:313c77944b719f68012fa3f114544bb0ca4e75b3107ce1954b8cbc6519b241ec https://registry.npmjs.org/systeminformation/-/systeminformation-5.33.16.tgz /systeminformation.tgz
ADD --checksum=sha256:4f5a67f7b61110aae7b3ad38e806627f5712f4c150bd38eb804a562e69a9ee5e https://registry.npmjs.org/fast-uri/-/fast-uri-3.1.9.tgz /fast-uri.tgz

FROM upstream AS prune
COPY --from=npm-patches / /npm-patches/
COPY prune.sh /prune.sh
COPY --chmod=0755 start.mjs healthcheck.mjs /usr/src/app/server/bin/
RUN /prune.sh

FROM scratch
COPY --from=prune / /

ENV PATH=/usr/local/bin:/usr/bin:/usr/src/app/server/bin \
    NODE_ENV=production \
    NVIDIA_DRIVER_CAPABILITIES=all \
    NVIDIA_VISIBLE_DEVICES=all \
    LD_LIBRARY_PATH=/usr/lib/wsl/lib \
    XDG_DATA_DIRS=/usr/lib/jellyfin-ffmpeg/share:/usr/local/share:/usr/share \
    MAGICK_CONFIGURE_PATH=/etc/ImageMagick

USER 1000:1000
WORKDIR /usr/src/app
VOLUME /data
EXPOSE 2283
ENTRYPOINT ["tini", "--", "start.mjs"]
