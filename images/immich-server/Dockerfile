FROM ghcr.io/immich-app/immich-server:v3.4.3@sha256:28d427a66d98fd2812211fb596639eab213d3450472b458601cf8de8d2e81440 AS upstream

# The upstream image is the only stage that has a shell, so it is also where the pruning runs. The result is
# flattened into one layer: deletions in a later layer would not shrink the image.
FROM upstream AS prune
COPY prune.sh /prune.sh
COPY --chmod=0755 start.mjs healthcheck.mjs /usr/src/app/server/bin/
RUN /prune.sh && rm /prune.sh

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
