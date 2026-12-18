FROM ghcr.io/immich-app/immich-server:v3.4.3@sha256:28d427a66d98fd2812211fb596639eab213d3450472b458601cf8de8d2e81440 AS upstream

# The upstream image is the only stage that has a shell, so it is also where the pruning runs. The result is
# flattened into one layer: deletions in a later layer would not shrink the image.
FROM scratch AS npm-patches
ADD --checksum=sha256:b6a535ae5fa87f6cffc90fb213b43c2ea34fdc21dc7ccad3f25caaf009d7fcaa https://registry.npmjs.org/multer/-/multer-2.5.0.tgz /multer.tgz
ADD --checksum=sha256:a765b5e63ab5c6b1b91a59072c88f7857b36f47b09c376762241d177279cdefd https://registry.npmjs.org/undici/-/undici-8.12.2.tgz /undici.tgz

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
