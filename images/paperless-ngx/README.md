# paperless-ngx

[paperless-ngx](https://github.com/paperless-ngx/paperless-ngx) (Django + Angular, celery, granian) on distroless
cc, built for a deployment with external PostgreSQL and Redis (Valkey works), OCR in English and Swedish, Tika and
Gotenberg over HTTP, IMAP mail ingestion, the local classifier, and the AI features against an Ollama server only (no torch, no OpenAI-compatible backend). Port 8000.

## What is different from upstream

A repack of `ghcr.io/paperless-ngx/paperless-ngx:<version>` (pinned by digest, Renovate bumps tag and digest
together): the application, the compiled frontend and the Python 3.14 environment are upstream's, minus the packages
listed below.

| | upstream | here |
| --- | --- | --- |
| base | `debian:trixie-slim` (uv image) + apt + s6-overlay | `gcr.io/distroless/cc-debian13` |
| init | s6-overlay + bash run scripts | static Go supervisor (`supervisor/main.go`) |
| user | root, services drop to uid 1000 (`USERMAP_UID/GID`) | fixed 99:100 (Unraid's `nobody:users`), no setuid |
| shell, curl, apt, gosu | yes | no |
| `HEALTHCHECK` | `curl localhost:8000` | none (check `GET /` or `/accounts/login/` from outside) |
| OCR data | eng, deu, fra, ita, spa (+ `PAPERLESS_OCR_LANGUAGES` installed with apt at start) | eng, swe and osd, baked in |
| Python packages | everything in `uv.lock` | without torch, sentence-transformers, transformers, llama-index-embeddings-huggingface/-openai*, llama-index-llms-openai*, openai, pillow-heif, zxing-cpp, flower, mysqlclient and the packages only they need |
| web UI languages | 38 full Angular builds (8 MiB each, twice) | `en-US`, `en-GB`, `sv-SE` (`UI_LOCALES` build arg); other languages are not selectable |
| bytecode | compiled at container start | compiled at build (hash-checked), nothing to write at start |

Binaries kept with their shared-library closure: Ghostscript, Tesseract, qpdf, unpaper, pngquant, jbig2enc, poppler's
`pdftoppm` and `pdfinfo`, libmagic, the Liberation fonts, the tz database and `mime.types`.

The supervisor does what the s6 tree does, in the same order: `PAPERLESS_*_FILE` secrets into the variables,
folders, wait for PostgreSQL and Redis (TCP, up to 60 s), compatibility check, `migrate`, `manage_superuser` when
`PAPERLESS_ADMIN_USER` is set, system checks, `document_index reindex --if-needed`; then it runs the celery worker,
celery beat, the consumer (unless `PAPERLESS_CONSUMER_DISABLE` is set) and granian with upstream's arguments and
`GRANIAN_*`/`PAPERLESS_BIND_ADDR`/`PAPERLESS_PORT`/`PAPERLESS_WEBSERVER_WORKERS` translation. It restarts a service one
second after it exits and, on SIGTERM/SIGINT, stops them all (SIGKILL after 8 s; `PAPERLESS_STOP_TIMEOUT=30s` raises
that, together with docker's `stop_grace_period`).

### Pruned, and why that is safe

- **AI/LLM** (`PAPERLESS_AI_ENABLED`, the LLM index, chat, AI suggestions): works with `PAPERLESS_AI_LLM_BACKEND=ollama`
  (LLM and embeddings via `PAPERLESS_AI_LLM_EMBEDDING_BACKEND=ollama`); llama-index-core, the Ollama integrations, `ollama`
  and `sqlite-vec` are kept, and the build imports them with `paperless_ai`. The `openai-like` backends (`openai`,
  llama-index OpenAI integrations) and the `huggingface` embedding backend (torch, sentence-transformers) are pruned and
  **fail with `ModuleNotFoundError`** when selected.
- **Barcodes** (`PAPERLESS_CONSUMER_ENABLE_BARCODES`, ASN barcodes, barcode zones in zone OCR): `zxingcpp` is
  imported inside the reading function only. Off by default, **fails when enabled**.
- **HEIC/HEIF images**: `pillow-heif` (with libheif, libde265 and x265) is gone. OCRmyPDF imports it in a
  `try/except`, so everything else works; HEIC files are not consumed.
- **flower** (`PAPERLESS_ENABLE_FLOWER`) is not started, and its package is gone. **MariaDB** (`PAPERLESS_DBENGINE=mariadb`)
  is refused at start: use PostgreSQL or SQLite.
- The remote OCR parser (Azure AI) and everything else in the lock file stays.

### Behavior that changed

- **User.** Runs as 99:100. `USERMAP_UID`/`USERMAP_GID` are ignored: set `user:` (compose) or `--user` instead, and
  the folders must be writable for that user. The image has no root step to `chown` them (the supervisor only warns).
  Unraid shares are `nobody:users` (99:100), so the default fits.
- **`PAPERLESS_OCR_LANGUAGES`** (apt install at start) does nothing: there is no apt. Only `eng`, `swe` and `osd` exist;
  set `PAPERLESS_OCR_LANGUAGE=swe+eng` (or `eng+swe`) as usual. Another language needs a derived image that adds its
  `<lang>.traineddata` to `/usr/share/tesseract-ocr/5/tessdata`.
- **`/custom-cont-init.d`**, `/custom-services.d`, `S6_*`, `PAPERLESS_ENABLE_GPG_DECRYPTOR` (no `gpg`) and the helper
  scripts in `/usr/local/bin` (`document_exporter`, `createsuperuser`, ...) are gone. Run management commands as
  `docker exec <container> python3 manage.py document_exporter ../export` (working directory is `src`).
- **Read-only root.** Everything the app writes is under `/usr/src/paperless/{data,media,consume,export}` and the
  scratch directory `/tmp/paperless`: mount `/tmp` as tmpfs (owned by 99:100) with `--read-only`.
- `PAPERLESS_BIND_ADDR` still defaults to `::` as upstream does; set `0.0.0.0` where IPv6 is off.

Tika (`PAPERLESS_TIKA_*`) and Gotenberg are plain HTTP clients (`gotenberg-client`, `tika-client`), unchanged from
upstream: Gotenberg 8.x works as with upstream's image. The image contains an empty `/checked` marker, left by a build
stage that imports the Python environment on the distroless base.

Not done: arm64; the Trivy scan sees the distroless packages and the Python environment, but not the Debian shared
libraries copied from upstream (they carry no dpkg metadata): `rebuild.yml` and Renovate pick up new upstream
digests, which carry their updates.

## Measured (CI, amd64)

| | image | size (MiB) | ready (s) | idle memory (MiB) |
| --- | --- | ---: | ---: | ---: |
| ours | `paperless-ngx:3.6.3-r2` | 1043.7 | 14.27 | 472.3 |
| upstream | `ghcr.io/paperless-ngx/paperless-ngx:3.6.3` | 2738.3 | 27.25 | 578.1 |

Gate `enforce`: better on size, time to ready and idle memory. The smoke test (read-only root, `--cap-drop ALL`, 99:100,
PostgreSQL + Valkey) starts the image, consumes a scanned PDF through the consumer and celery worker with
`eng+swe` OCR, and fetches its thumbnail and archive PDF.

## Running it

```yaml
services:
  paperless:
    image: ghcr.io/whallin/paperless-ngx:3.6.3-r2   # was ghcr.io/paperless-ngx/paperless-ngx:3.6.3
    read_only: true
    user: "99:100"
    tmpfs: ["/tmp:uid=99,gid=100"]
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
    ports: ["8000:8000"]
    volumes:
      - /mnt/user/appdata/paperless/data:/usr/src/paperless/data
      - /mnt/user/appdata/paperless/media:/usr/src/paperless/media
      - /mnt/user/paperless/consume:/usr/src/paperless/consume
      - /mnt/user/paperless/export:/usr/src/paperless/export
    environment:
      PAPERLESS_DBHOST: postgres
      PAPERLESS_REDIS: redis://valkey:6379
      PAPERLESS_OCR_LANGUAGE: swe+eng
      PAPERLESS_TIKA_ENABLED: "1"
      PAPERLESS_TIKA_ENDPOINT: http://tika:9998
      PAPERLESS_TIKA_GOTENBERG_ENDPOINT: http://gotenberg:3000
      PAPERLESS_CONSUMER_POLLING_INTERVAL: "10"   # network shares
```
