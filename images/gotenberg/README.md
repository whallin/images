# gotenberg

[Gotenberg](https://github.com/gotenberg/gotenberg) 8.40.0 with Chromium and LibreOffice (Writer, Calc, Impress) on Debian 13 slim (glibc). Compared against `gotenberg/gotenberg:8.40.0` (the `:8` tag).

## Differences from upstream

- **Built from source, checksummed.** The full `gotenberg` binary and `pdfcpu` are compiled (`-trimpath`, stripped) from checksum-verified tarballs; the Chromium-only and LibreOffice-only binaries are not built. `golang.org/x/net` is bumped to v0.64.0 because upstream's pin (v0.62.0) has fixable HIGH CVEs; drop `XNET_VERSION` once upstream catches up.
- **All PDF engines kept.** qpdf, pdfcpu, exiftool and pdftk-java (on a small jlink'd JRE, `java.base,java.desktop,java.naming,java.sql`), so every `/forms/pdfengines/*` route and engine fallback behaves as upstream. LibreOffice is driven through `unoconverter` (v0.5.0, checksummed) and `python3-uno`, as in upstream 8.x.
- **Scoped LibreOffice.** Writer, Calc and Impress from `trixie-backports`, as upstream. Left out: Draw (`.odg`, `.vsd`, ...), Math (`.odf` formulas) and all hyphenation packs except English (GB, US) and Swedish.
- **Scoped fonts and locales.** Carlito, Caladea, Liberation, DejaVu core and Noto Color Emoji; Chromium locales only `en-US` and `sv`. Left out: `fonts-liberation2`, Noto CJK and the other Noto scripts, so CJK and other scripts will not render.
- **Pruned runtime.** No docs, man pages, locales, Mesa LLVM rasterizer and `z3` (Chromium uses SwiftShader, GPU off), LibreOffice galleries, templates, wizards and dark icon themes, the Vulkan validation layer, most `gconv` modules or icon themes. No `apt` binaries and no setuid files.
- **Build-time version files** in `/opt/gotenberg/versions` (upstream's `capture-version.sh`), no `lok` (that is Gotenberg 9).
- **Unchanged:** UID/GID `1001`, `tini` entrypoint, `CMD ["gotenberg"]`, port `3000`, `/home/gotenberg`, OpenTelemetry exporters `none`. `curl` and `/bin/sh` stay for `curl /health` health checks. A shell and `apt`-less Debian remain because Chromium, LibreOffice and unoconverter need them; this image is not distroless.

## Measured (CI, vs `gotenberg/gotenberg:8.40.0`)

| | size (MB) | ready (s) | idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 1179.6 | 0.14 | 7.0 |
| upstream | 1590.1 | 0.14 | 7.2 |

Gate: `enforce`; wins on size (-26%) and idle memory (marginally); ready time is a tie. Chromium and LibreOffice start lazily, so idle memory is not what separates the images; size is. The smoke test converts HTML (Chromium), `.fodt` (LibreOffice), merges the PDFs (qpdf) and reads metadata (exiftool).

## Running it

```yaml
services:
  gotenberg:
    image: ghcr.io/whallin/gotenberg:8.40.0-r1
    read_only: true
    tmpfs: [/tmp, /home/gotenberg]
    cap_drop: [ALL]
    user: "1001:1001"      # the default; same as upstream
    ports: ["3000:3000"]
```

- Stateless, no volumes: nothing to chown when migrating from `gotenberg/gotenberg:8` (UID/GID `1001`, home `/home/gotenberg`, `tini` as PID 1, same env vars and flags).
- `/home/gotenberg` (Chromium and LibreOffice profiles) and `/tmp` must be writable: use `tmpfs` as above (read-only operation is not exercised by CI). Chromium needs no extra capabilities with Gotenberg's default `--no-sandbox` flags.
- All Gotenberg flags and `*_` environment variables work as upstream. Engine binary paths (`CHROMIUM_BIN_PATH`, `LIBREOFFICE_BIN_PATH`, `UNOCONVERTER_BIN_PATH`, `QPDF_BIN_PATH`, `PDFCPU_BIN_PATH`, `PDFTK_BIN_PATH`, `EXIFTOOL_BIN_PATH`) are preset.

## Security exceptions

None (no `.trivyignore`).
