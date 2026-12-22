# syntax=docker/dockerfile:1
# SeleniumBase scraper API for PriceBuddy (Flask API driving headless Google Chrome through SeleniumBase's
# undetected-chromedriver mode): a repack of jez500's image, pruned, run as a non-root user and flattened to
# one layer. Chrome is Google's proprietary build installed from a moving "current" deb, and the matching
# chromedriver is downloaded at upstream's build time, so neither can be pinned by checksum or rebuilt; this
# keeps upstream's exact filesystem and removes what the API and Chrome never read.
# Kept as upstream ships it (so scraping behaviour is unchanged): Ubuntu 22.04, Python 3.10 and its
# packages, Chrome and chromedriver as built (held back from the apt upgrade so they stay a matching pair),
# the bash entrypoint and tini, the fonts, the API code, `--no-sandbox` (SeleniumBase passes it on Linux).
FROM jez500/seleniumbase-scrapper:v1.0.1@sha256:e3030d4545a66b40ad0e77b046a2e794efdc6c5274bbb5c80e35a61841fb8bbc AS upstream

FROM upstream AS prune
USER root
# Ubuntu security updates for everything except Chrome, and current releases of the Python packages Trivy flags. Removed: curl, wget, nano, unzip and the -dev
# packages (nothing at run time uses them; the API never shells out to curl), docs, man pages, locale
# translations (the generated en_US locale stays), apt and its lists, setuid bits. Chrome's UI translations
# other than en-US are dropped (Chrome falls back to en-US). The user owns the places SeleniumBase writes
# at run time: its working directory (logs, downloads), the API cache and screenshots, and the driver
# directory (the undetected-chromedriver mode copies and patches the driver there, and a download of a
# matching driver happens there if Chrome and the driver ever disagree). Also removed, none of it read at run
# time: the gcc/g++/cpp 11 toolchain with binutils, make, the sanitizer runtimes and dpkg-dev (SeleniumBase
# installs nothing that compiles), perl (perl-base stays, dpkg needs it), Mesa's LLVM software rasterizer
# and DRI drivers (Chrome renders with its bundled SwiftShader), Widevine, the icon themes (headless Chrome
# draws no UI), the locale source tables (the generated en_US archive stays) and udev's hwdb.
RUN <<'PRUNE'
#!/bin/bash
set -euxo pipefail
export DEBIAN_FRONTEND=noninteractive
du -sk / --exclude=/proc --exclude=/sys 2> /dev/null | sed 's/^/rootfs before (KiB): /' || :
if dpkg -s google-chrome-stable &> /dev/null; then apt-mark hold google-chrome-stable; fi
apt-get update -qq
apt-get upgrade -y -qq --no-install-recommends
# Trivy fails on HIGH/CRITICAL findings in upstream's pinned Python packages: move them to current releases
# within what SeleniumBase and the API require (pip resolves against their constraints).
python3 -m pip install --no-cache-dir --upgrade pip setuptools wheel urllib3 certifi msgpack filelock
# Pillow's fixed release needs Python 3.11, and nothing on the API's path imports it (SeleniumBase and pyscreeze
# load it only for GUI automation and image drawing, which the API never calls), so it is removed instead.
python3 -m pip uninstall -y pillow
# soupsieve backs BeautifulSoup's CSS selectors, which SeleniumBase's frame helpers call. waitress replaces Flask's
# development server, which warns against production use.
python3 -m pip install --no-cache-dir --upgrade soupsieve waitress
sed -i 's/^    app.run(host=API_HOST, port=API_PORT, debug=False)$/    from waitress import serve; serve(app, host=API_HOST, port=API_PORT, threads=4)/' /SeleniumBase/api/server.py
grep -q 'serve(app, host=API_HOST' /SeleniumBase/api/server.py
python3 -c 'import filelock, seleniumbase, bs4, soupsieve, waitress; bs4.BeautifulSoup("<li class=a>", "html.parser").select("li[class]"); print("imports ok")'
python3 -m pip check || :
# pip goes last: Trivy reads the SBOM in its vendored libraries (pip/_vendor/bom.cdx.json lists setuptools 70.3.0, vendored
# for pkg_resources) and nothing installs packages at run time (SeleniumBase only pip-installs pyautogui for GUI helpers the API never uses).
python3 -m pip uninstall -y pip
test ! -e /usr/local/lib/python3.10/dist-packages/pip
{ dpkg-query -W -f='${Package}\n' curl wget nano unzip '*-dev' || :; } | sort -u | xargs -r dpkg --purge --force-depends || :
# Purged by name (--force-depends: nothing Chrome, python or the API load comes from these) so the dpkg
# database stops listing them for scanners; dpkg-query skips names that are not installed.
{ dpkg-query -W -f='${Package}\n' gcc gcc-11 g++ g++-11 cpp cpp-11 binutils binutils-common binutils-x86-64-linux-gnu \
    libasan6 libtsan0 libubsan1 liblsan0 libcc1-0 make dpkg-dev libc-dev-bin libc-devtools manpages manpages-dev \
    perl libperl5.34 perl-modules-5.34 libgl1-mesa-dri libllvm15 adwaita-icon-theme humanity-icon-theme \
    ubuntu-mono hicolor-icon-theme udev || :; } | sort -u | xargs -r dpkg --purge --force-depends || :
rm -rf /usr/lib/gcc /usr/lib/*-linux-gnu/libLLVM* /usr/lib/*-linux-gnu/libgallium* /usr/lib/*-linux-gnu/libz3* \
  /usr/lib/*-linux-gnu/dri /opt/google/chrome/WidevineCdm /usr/share/icons /usr/share/i18n /usr/lib/udev/hwdb.bin /usr/lib/udev/hwdb.d
test ! -e /usr/bin/gcc -a ! -e /usr/bin/cc -a ! -e /usr/bin/make
/opt/google/chrome/chrome --version
rm -rf /usr/share/doc /usr/share/man /usr/share/info /usr/share/lintian /usr/share/locale \
  /var/lib/apt/lists /var/cache/apt /var/cache/debconf /var/log/apt /var/log/dpkg.log /var/log/alternatives.log \
  /root/.cache /root/.cache/pip /tmp/* /var/tmp/*
rm -f /usr/bin/apt /usr/bin/apt-get /usr/bin/apt-cache /usr/bin/apt-config /usr/bin/apt-key /usr/bin/apt-mark
find /opt/google/chrome/locales -name '*.pak' ! -name en-US.pak -delete
groupadd -g 10001 scraper
useradd -u 10001 -g 10001 -m -d /home/scraper -s /usr/sbin/nologin scraper
drivers="$(python3 -c 'import os, seleniumbase.drivers as d; print(os.path.dirname(os.path.realpath(d.__file__)))')"
test -x "$drivers/chromedriver"
chown -R 10001:10001 /SeleniumBase "$drivers"
find / -xdev -type f -perm /6000 -exec chmod a-s {} +
du -sk / --exclude=/proc --exclude=/sys 2> /dev/null | sed 's/^/rootfs after (KiB): /' || :
PRUNE

FROM scratch
COPY --from=prune / /
ENV PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    PYTHONUNBUFFERED=1 PYTHONIOENCODING=UTF-8 API_VERSION=v1.0.1 TZ=America/New_York \
    LANG=en_US.UTF-8 LANGUAGE=en_US:en LC_ALL=en_US.UTF-8 HOME=/home/scraper
USER 10001:10001
WORKDIR /SeleniumBase
EXPOSE 3000
ENTRYPOINT ["/usr/bin/tini", "--", "/docker-entrypoint-api.sh"]
CMD ["/bin/bash"]
