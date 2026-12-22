# sockpuppetbrowser

Sock Puppet Browser (https://github.com/dgtlmoon/sockpuppetbrowser): a Python websocket proxy (the browser back end for
changedetection.io) that launches a fresh Google Chrome per connection and relays CDP to it. This image is a **repack-and-prune of
upstream's image**, not a rebuild: upstream installs Google's proprietary Chrome from the moving "current" `.deb` (no pinnable
checksum, no source build), on `debian:bookworm-slim` with a shell, `tini`, Xvfb/openbox, Python venv and Noto fonts.
Upstream: `dgtlmoon/sockpuppetbrowser:0.0.5` (the deployed `latest` is a rebuild of the same source); user `chrome` (UID/GID 1000),
`WORKDIR /usr/src/app`, `CMD ["/usr/local/bin/entrypoint.sh"]`, ports 3000 (CDP websocket) and 8080 (`/stats`).

## Changes vs upstream

- `FROM dgtlmoon/sockpuppetbrowser:0.0.5@sha256:...` pinned by digest (Renovate updates tag and digest together), pruned in a
  build stage and flattened with `COPY --from=prune / /` onto `scratch` so the deletions actually shrink the image.
  ENV, user, workdir, ports and command are the same as upstream's.
- `apt-get upgrade` runs first (nothing new installed): upstream's image is a month old and has fixable HIGH Debian findings that
  fail the Trivy gate. Chrome's postinst adds Google's apt repo, so if that is still configured in the upstream image the upgrade also moves Chrome to
  the current stable; not checked either way (`/stats` reports the version installed; 159.0.8154.112 in CI). Builds are therefore not
  bit-for-bit reproducible.
- Removed: `/usr/share/{doc,man,info,lintian,locale}`, apt/dpkg caches and logs, the `apt*` tools, Chrome's UI translations except
  en-US and sv (Chrome falls back to en-US), Mesa's LLVM rasterizer, `libgallium` and DRI drivers (the proxy always starts Chrome
  with `--disable-gpu`, so SwiftShader is used; verified headless and headful), pip/setuptools in the venv, setuid bits (except
  Chrome's `chrome-sandbox`).
- Also removed: Widevine, the Noto CJK opentype fonts (no non-Latin pages), and the Ghostscript, HEIF and x265 libraries (only
  openbox's imlib2 `ps`/`heif` loaders dlopen them; those two loaders go too).
- **Kept on purpose**, so behavior does not change: the other Noto fonts and emoji, the shell and `tini` (entrypoint, `xvfb-run` and orphan reaping need them), Xvfb/openbox (headful mode), the
  `--no-sandbox` launch flags. This image is not distroless and has a shell; it cannot be, with Chrome and `xvfb-run`.
- Not done: replacing Google Chrome with Debian's Chromium (a different browser build, which matters to scraping fingerprints),
  arm64.

## Results

From CI. Gate: enforce, better on size; ready time within noise; idle memory equal (the proxy and Chrome-on-demand are unchanged).

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 910.6 | 0.34 | 28.5 |
| `dgtlmoon/sockpuppetbrowser:latest` | 1136.7 | 0.35 | 28.5 |

The custom smoke test runs the image hardened (`--read-only`, `--cap-drop ALL`, tmpfs) in headless and headful mode: `/stats`,
then a CDP session through the proxy that launches Chrome, loads a page with Latin and emoji text, reads the title and takes a
screenshot. **Not verified:** a real changedetection.io / Playwright workload, Chrome behavior with upstream's `seccomp` profile
instead of `--no-sandbox` plus `SYS_ADMIN`, and emoji glyph rendering by eye.

## Running it

```yaml
services:
  sockpuppetbrowser:
    image: ghcr.io/whallin/sockpuppetbrowser:0.0.5-r1
    init: true
    ports:
      - "127.0.0.1:3000:3000"   # CDP websocket: never expose it openly
      - "127.0.0.1:8080:8080"   # /stats
    read_only: true
    tmpfs:
      - /tmp
      - /var/tmp               # Xvfb framebuffer (headful mode)
      - /home/chrome:uid=1000,gid=1000
      - /dev/shm:size=1g
    cap_drop: [ALL]
    cap_add: [SYS_ADMIN]       # as upstream's compose, for Chrome's namespace sandbox; drop it if your seccomp profile allows userns
    security_opt:
      - seccomp:./chrome.json  # upstream's profile, https://github.com/dgtlmoon/sockpuppetbrowser/blob/master/chrome.json
    user: "1000:1000"
    restart: unless-stopped
```

Same user (UID/GID 1000), paths, ports, environment variables (`CHROME_HEADFUL`, `MAX_CONCURRENT_CHROME_PROCESSES`, ...) and
entrypoint as upstream, so migration is an image swap; the proxy keeps no state. The root filesystem can be read-only as long as
`/tmp`, `/var/tmp`, `/dev/shm` and `/home/chrome` are writable (Chrome and `xvfb-run` write there); without `read_only` no tmpfs is needed.
