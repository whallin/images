# syntax=docker/dockerfile:1
# Sock Puppet Browser (Python websocket proxy that launches Google Chrome per connection): a repack of
# upstream's image, pruned and flattened to one layer. Chrome is Google's proprietary build, installed by
# upstream from Google's moving "current" deb, which cannot be pinned by checksum or rebuilt from source,
# so this keeps upstream's exact filesystem and removes what Chrome and the proxy never read.
# Kept as upstream ships it (so behavior is unchanged): Debian bookworm, a shell and tini (the entrypoint,
# xvfb-run and the orphan handling need them), Xvfb/openbox for headful mode, python venv, the Noto
# Latin/other-script and emoji fonts, Chrome's setuid sandbox helper, `--no-sandbox` launch flags.
FROM dgtlmoon/sockpuppetbrowser:0.0.5@sha256:71fed9b1de8de865a8f30c61e6d8d129de183bf34f8cc545dc7ae499198ec935 AS upstream

FROM upstream AS prune
USER root
# Upstream's image is a month old and Trivy fails on fixable bookworm HIGH findings in it, so the stage first
# applies Debian's security updates (apt-get upgrade, nothing new installed), as the gotenberg recipe does.
# Removed: docs, man pages, locale data, apt/dpkg caches and the apt tools, Chrome's UI translations other
# than en-US and sv (Chrome falls back to en-US), Mesa's LLVM software rasterizer and DRI drivers (the proxy
# always starts Chrome with --disable-gpu, which uses Chrome's bundled SwiftShader), and pip/setuptools
# inside the venv (the proxy's own bytecode caches stay), Widevine (DRM playback, unused by a scraping proxy),
# the Noto CJK opentype fonts (no non-Latin pages; Latin, other-script Noto and emoji fonts stay), and the
# Ghostscript/HEIF/x265 libraries, which only openbox's imlib2 ps/heif icon loaders dlopen (Chrome never links
# them), together with those two loaders so nothing is left with a dangling library. setuid bits are cleared
# except Chrome's sandbox helper.
RUN set -eux; \
    apt-get update -qq; \
    DEBIAN_FRONTEND=noninteractive apt-get upgrade -y -qq --no-install-recommends; \
    rm -rf /usr/share/doc /usr/share/man /usr/share/info /usr/share/lintian /usr/share/locale \
      /var/lib/apt/lists /var/cache/apt /var/cache/debconf /var/log/apt /var/log/dpkg.log /var/log/alternatives.log \
      /usr/lib/*-linux-gnu/libLLVM* /usr/lib/*-linux-gnu/libgallium* /usr/lib/*-linux-gnu/libz3* /usr/lib/*-linux-gnu/dri \
      /opt/google/chrome/WidevineCdm /usr/share/fonts/opentype/noto /etc/fonts/conf.d/70-fonts-noto-cjk.conf \
      /usr/share/fontconfig/conf.avail/70-fonts-noto-cjk.conf \
      /usr/lib/*-linux-gnu/libgs.so* /usr/lib/*-linux-gnu/libx265.so* /usr/lib/*-linux-gnu/libheif.so* /usr/lib/*-linux-gnu/libheif \
      /usr/lib/*-linux-gnu/libspectre.so* /usr/lib/*-linux-gnu/imlib2/loaders/heif.so /usr/lib/*-linux-gnu/imlib2/loaders/ps.so \
      /usr/share/ghostscript /etc/ghostscript /var/lib/ghostscript /usr/share/color/icc/ghostscript \
      /usr/src/app/lib/python3*/site-packages/pip /usr/src/app/lib/python3*/site-packages/pip-* \
      /usr/src/app/lib/python3*/site-packages/setuptools* /usr/src/app/lib/python3*/site-packages/_distutils_hack /usr/src/app/lib/python3*/site-packages/distutils-precedence.pth \
      /usr/src/app/bin/pip /usr/src/app/bin/pip3*; \
    rm -f /usr/bin/apt /usr/bin/apt-get /usr/bin/apt-cache /usr/bin/apt-config /usr/bin/apt-key /usr/bin/apt-mark; \
    find /opt/google/chrome/locales -name '*.pak' ! -name en-US.pak ! -name sv.pak -delete; \
    find / -xdev -type f -perm /6000 ! -name chrome-sandbox -exec chmod a-s {} +

FROM scratch
COPY --from=prune / /
ENV PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    PYTHONUNBUFFERED=1 LOG_LEVEL=DEBUG CHROME_BIN=/usr/bin/google-chrome-stable CHROME_PATH=/opt/google/chrome/ \
    CHROME_VERSION=current
USER chrome
WORKDIR /usr/src/app
EXPOSE 3000 8080
CMD ["/usr/local/bin/entrypoint.sh"]
