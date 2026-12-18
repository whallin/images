# changedetection

[changedetection.io](https://github.com/dgtlmoon/changedetection.io) (web page change monitor and notifier) from
the PyPI release wheel, in a virtualenv on `gcr.io/distroless/python3-debian13`, running as a numeric non-root user
with no shell, pip or package manager.

## Changes from upstream (`ghcr.io/dgtlmoon/changedetection.io`)

- Distroless Python 3.13 (Debian 13) instead of `python:3.13-slim-trixie`; the venv is built on Debian 13's own
  Python 3.13 so its interpreter link resolves to the base's `/usr/bin/python3`.
- Installed from the release wheel (checksum-pinned) with binary wheels only (plus `feedgen`, a pure-Python
  sdist). Dependencies resolve to the newest versions the release's pins allow, at build time.
- Bytecode precompiled; tests, pytest and its plugins and pip removed.
- `openssl.cnf` with `CipherString = DEFAULT@SECLEVEL=1` (and `MinProtocol = TLSv1.2`) via `OPENSSL_CONF`, the same
  effect as upstream's `sed` on Debian's config (allows sites with weak or old cipher suites).
- Entrypoint is the venv's `changedetection.io -d /datastore`; no `docker-entrypoint.sh`.

### What was left out

- **No browser and no Playwright package.** Use a separate browser container (for example sockpuppetbrowser) and
  point the app at it with `PLAYWRIGHT_DRIVER_URL` (or `WEBDRIVER_URL` for Selenium). `selenium` and `pyppeteer` stay.
- **OpenCV** (`opencv-python-headless`): upstream installs it for fast image comparison; the app falls back to
  pixelmatch without it, which is slower on large screenshots.
- **poppler-utils (`pdftohtml`)**: PDF monitoring (PDF to text) does not work.
- **`EXTRA_PACKAGES`**: upstream pip-installs these at start. There is no pip here; a plugin needs a rebuilt image.
- **Generated glibc locales**: `LC_ALL=C.UTF-8`, so the price/restock overview shows numbers without thousands
  separators. Setting `LC_ALL` to another locale has no effect (none installed).
- `file` and `libxslt`/`libglib` system libraries (lxml ships its own; `file` is replaced by `puremagic`).

## Measured (CI, amd64, vs `ghcr.io/dgtlmoon/changedetection.io:0.71.4`)

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 657.0 | 1.42 | 102.5 |
| upstream | 1183.7 | 1.56 | 103.2 |

Gate: `enforce`, better on all three (size by 45%, start time slightly, memory within noise). Most of the 657 MiB (not itemised)
is Python dependencies; the AI summary feature's `litellm` and its transitive packages are a likely large part and are kept
because the feature is part of the app.

## Running it

Image: `ghcr.io/whallin/changedetection:0.71.4-r1`. Port 5000, data in `/datastore`.

```yaml
services:
  changedetection:
    image: ghcr.io/whallin/changedetection:0.71.4-r1
    user: "99:100"            # whatever owns the existing /datastore; default is 1000:1000
    read_only: true
    tmpfs:
      - /tmp:uid=99,gid=100   # match user:
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    restart: unless-stopped
    ports:
      - "5000:5000"
    volumes:
      - /mnt/user/appdata/changedetection:/datastore
    environment:
      # Only with a separate browser container:
      # PLAYWRIGHT_DRIVER_URL: ws://sockpuppetbrowser:3000
      BASE_URL: https://changes.example.com
```

### Migrating from upstream

Upstream's image has no `USER`: it runs as **root (0:0)**, app in `/app`, data in `/datastore`, port 5000, command
`python ./changedetection.py -d /datastore`. An existing `/datastore` is therefore usually owned by root (or by
whatever the host's share uses on Unraid, often 99:100). Pick one:

- run this image with `user: "0:0"` (works with `cap_drop: [ALL]`, since root owns the files), no chown; or
- chown the directory to the user you choose (`chown -R 1000:1000 /mnt/user/appdata/changedetection`, or `99:100`
  with `user: "99:100"`). The image cannot do it for you: there is no root user, shell or entrypoint script.

`url-watches.json`, snapshots and the other datastore files are used as they are. Take a backup before the first
start. Environment variables of the app (`BASE_URL`, `PORT`, `LISTEN_HOST`, `HIDE_REFERER`, `LOGGER_LEVEL` ...) are
unchanged; `PUID`/`PGID` were never used by this image.

## Unverified

- CI exercises the UI, the settings page and datastore writes; fetching a live page, notifications (apprise),
  the AI features and a remote browser were not tested here.
- Whether any restock/price or PDF feature depends on a library that exists only in upstream's Debian image beyond
  those listed above.
