# pricebuddy-scraper

The scraper service for [PriceBuddy](https://github.com/jez500/pricebuddy):
[`jez500/seleniumbase-scrapper`](https://github.com/jez500/seleniumbase-scrapper), a Flask API that loads a page in
headless Google Chrome (SeleniumBase undetected-chromedriver mode) and returns its HTML. This image is a
**repack-and-prune of upstream's image** (`jez500/seleniumbase-scrapper:v1.0.1`, pinned by digest), not a rebuild: Chrome is
Google's proprietary build from a moving "current" deb and the chromedriver was fetched at upstream's build time, so neither can be
pinned or rebuilt. The API, Python packages, Chrome, chromedriver, fonts, locale, `tini` and the bash entrypoint are upstream's, so
scraping behaves the same. Upstream publishes no licence file; `licence` is `NOASSERTION`.

## Changes vs upstream

- Runs as uid/gid 10001 (upstream: root). The user owns `/SeleniumBase` (SeleniumBase's logs and downloads, the API cache and
  screenshots) and SeleniumBase's driver directory (uc mode copies and patches the driver there). `HOME=/home/scraper`.
- Removed: `curl`, `wget`, `nano`, `unzip` and the `-dev` packages (through dpkg), docs, man pages, locale translations
  (the generated `en_US` locale stays), apt and its lists, Chrome's UI translations except en-US, and every setuid bit.
- `apt-get upgrade` runs first with `google-chrome-stable` held, so Chrome and chromedriver stay the pair upstream built. Builds are not
  bit-for-bit reproducible. A base-image rebuild picks up Ubuntu fixes; a new Chrome comes with a new upstream release.
- Python packages Trivy flags are upgraded with pip to current releases (urllib3 2.8 although SeleniumBase pins `<2.6`; `pip check` reports that,
  the smoke test exercises Selenium end to end). **Pillow, soupsieve and pip are removed** (pip's vendored libraries carry an SBOM that lists a setuptools 70.3.0 Trivy flags; nothing installs packages at run time): its fixed release needs Python 3.11 and only SeleniumBase's
  GUI-automation helpers import it, which the API never calls. soupsieve (only used by BeautifulSoup's CSS `select`, which the API does not call) likewise has its fix only for Python 3.11. filelock stays at 4.1.0, the newest for 3.10; its one finding, CVE-2026-112940, is in `.trivyignore` with the reason.
- Flattened onto `scratch` so the deletions shrink the image; ENV, entrypoint, command, workdir and port are upstream's.
- **Kept on purpose:** the shell and `tini` (the entrypoint), `--no-sandbox` (SeleniumBase passes it on Linux, so Chrome needs no
  user namespace or `SYS_ADMIN`), all fonts. Not done: arm64 (upstream uses Chromium there), a distroless base (Chrome and bash).
- The API's environment variables (`API_HOST`, `API_PORT`, `API_TOKEN`, `DEFAULT_*`) work unchanged.

## Results

From CI (amd64, gate enforce).

| | Image | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | --- | ---: | ---: | ---: |
| ours | `pricebuddy-scraper:1.0.1-r1` | 1188.6 | 0.65 | 46.5 |
| upstream | `jez500/seleniumbase-scrapper:v1.0.1` | 1400.2 | 0.50 | 46.6 |

Better on size and idle memory (equal within noise); ready time is within noise of upstream.

The custom smoke test runs the image as deployed (uid 10001, `--cap-drop ALL`, `no-new-privileges`, `API_TOKEN` set): `/health` is
open, `/api/article` returns 401 without the token, and with it a `data:` page is loaded in headless Chrome and its HTML is returned.
**Not verified:** scraping real sites (anti-bot behaviour is Chrome's and SeleniumBase's, unchanged in principle), and a Chrome/driver
mismatch triggering a runtime driver download (the directory is writable for that).

## Running it

```yaml
services:
  pricebuddy-scraper:
    image: ghcr.io/whallin/pricebuddy-scraper:1.0.1-r1
    shm_size: 1g                 # Chrome; upstream's compose sets none, SeleniumBase passes --disable-dev-shm-usage
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
    environment:
      # API_TOKEN: ...          # optional bearer token for every endpoint but /health; PriceBuddy's built-in scraper sends none, so leave it unset
    expose: ["3000"]             # keep it on the internal network; PriceBuddy uses SCRAPER_BASE_URL=http://pricebuddy-scraper:3000
```

Port 3000. No persistent state (the cache and screenshots under `/SeleniumBase/api` are disposable). PriceBuddy's built-in `api` scraper service (`SCRAPER_BASE_URL`) does
not send a token (checked in `ScrapeUrl.php`), so keep the port on the internal network instead of setting `API_TOKEN`.
