# home-assistant

[Home Assistant Core](https://github.com/home-assistant/core) 2026.12.2 (Apache-2.0), repacked from `ghcr.io/home-assistant/home-assistant`: the same Alpine, s6-overlay, Python, ffmpeg and preinstalled integration requirements, pruned of what a running container never reads, brought up to date for fixable CVEs, and flattened onto `scratch`. Published as `ghcr.io/whallin/home-assistant`.

## Differences from upstream

- **Flattened.** `FROM scratch` + one `COPY` of the pruned filesystem. Deletions in upstream's 22 layers would not shrink anything; the flat copy does. ENV, ENTRYPOINT (`/init`, s6-overlay as PID 1), WORKDIR (`/config`) and the `io.hass.*` labels are restored as upstream has them. There is no `CMD`, `USER`, `EXPOSE` or `VOLUME` upstream either.
- **Removed from site-packages and the rest of the filesystem:** JavaScript source maps (`*.js.map`, 137 MiB, nearly all in `hass_frontend`), `tests/` directories, Python's own `test`, `idlelib` and `turtledemo`, `*.pyi` stubs, C/C++/Cython sources and headers (`*.c`, `*.cpp`, `*.h`, `*.pyx`, `*.pxd`), static libraries, `/usr/local/include`, the apk cache and `/usr/share/doc`. `.py` and `__pycache__/*.pyc` are kept, so startup is not slower.
- **Debug sections stripped** (`strip --strip-debug`, 253 shared objects, 87 MiB). Symbol tables stay.
- **Security updates applied in the build:** `apk upgrade` (upstream's Alpine 3.24.3 packages had fixable HIGH/CRITICAL findings in `ffmpeg`, `openssh`, `mbedtls`, `openssl`, `libexpat`, `krb5`, `git`, `sqlite`, `libxml2`), `setuptools` and `pip` upgraded in place. The Go helper `/usr/bin/tempio` (a Supervisor add-on templating tool; nothing in the image references it) is deleted, which also drops 28 findings.
- **Kept on purpose:** `sh`/busybox, `apk`, `uv`, `pip`, `setuptools`, `git`, `ffmpeg`, `nmap`, `openssh-client`, `iperf3`, `socat`, `bluez` and the other upstream packages. Home Assistant installs integration requirements at runtime with `uv`/`pip` into `/config/deps` and runs ffmpeg, nmap, git and others as subprocesses, and s6-overlay's init scripts need a shell. The `home-assistant` Python packages (including the ~2 GiB of preinstalled integration requirements) are untouched: removing any of them would break an integration for someone.
- **Root, with a shell and a package manager:** documented exception to the repository standards. s6-overlay runs as PID 1 as root and drops privileges per service; upstream does the same and a non-root variant is not realistic without replacing s6. Not attempted.

## Measured (CI, same smoke settings as upstream, `/` on port 8123)

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| upstream 2026.12.2 | 2366.4 | 4.87 | 392.0 |
| this image | 2066.1 | 4.58 | 379.7 |

Size is 12.7% smaller (300 MiB). Ready time and idle memory are within run-to-run noise (an earlier run read 4.96 s / 384.6 MiB against 4.95 s / 389.3 MiB), so only the size win is claimed. Size on the wire is a different number: compressed layers shrink less than the uncompressed size.

Where it came from (KiB on the build filesystem, 2886068 before, 2557704 after): source maps 140816, other sources/stubs/tests/headers about 90000, debug sections 89212, the rest is cache and include dirs. Biggest remaining items: `hass_frontend` 295 MB (it carries both `frontend_es5` and `frontend_latest`, plus precompressed `.gz`/`.br` duplicates), `/usr/src/homeassistant` 549 MB, scipy, PyAV's bundled ffmpeg libs, and the apk ffmpeg.

## Gate

`enforce`: smaller on all measured metrics in the last CI run (size is the reliable one).

## Not done

- Deleting `hass_frontend`'s `frontend_es5` bundle or the `.gz`/`.br` copies: the frontend serves precompressed files and older browsers fall back to es5; risk to function outweighs roughly 100 MB.
- Removing integrations, scipy or other preinstalled requirements.
- Rebuilding go2rtc: its Go stdlib findings stay (see `.trivyignore`).
- Verified only for what the smoke test covers (core starts, API answers 401, `/` answers, s6 is PID 1, `uv pip install --target /config/deps` and import work). File capabilities and xattrs across the flatten `COPY` are not verified; the image has two setuid helpers (`dbus-daemon-launch-helper`, `s6-overlay-suexec`) and the mode bits are copied as is. Integrations were not exercised individually.

## Running it

```yaml
services:
  home-assistant:
    image: ghcr.io/whallin/home-assistant:2026.12.2-r1
    network_mode: host          # discovery (mDNS, SSDP) and most LAN integrations need it
    restart: unless-stopped
    environment:
      TZ: Europe/Stockholm
    volumes:
      - ./config:/config        # same path and ownership as the upstream image (root)
      - /etc/localtime:/etc/localtime:ro
      - /run/dbus:/run/dbus:ro  # Bluetooth via BlueZ
    # cap_add / devices as the integrations you use need, for example:
    # cap_add: [NET_ADMIN, NET_RAW]   # DHCP discovery, some network integrations
    # devices: ["/dev/ttyUSB0:/dev/ttyUSB0"]   # Zigbee / Z-Wave sticks
```

- `read_only: true` and `cap_drop: [ALL]` are not applied: s6-overlay writes under `/run` and `/var` and needs root, `SETUID`/`SETGID`/`CHOWN`/`DAC_OVERRIDE` capabilities at least. If you try `read_only: true`, mount `tmpfs` on `/run`, `/tmp` and `/var`, and set `S6_READ_ONLY_ROOT=1`; this is untested here.
- User: root (UID 0), identical to upstream. `/config` keeps its upstream path and ownership, so an existing config directory migrates without a chown.
- The environment (`S6_*`, `PIP_EXTRA_INDEX_URL`, `UV_*`, `LANG`) and the `/init` entrypoint are the same as upstream.
- First start installs integration requirements into `/config/deps` with `uv`; needs outbound access to PyPI and `wheels.home-assistant.io`.
