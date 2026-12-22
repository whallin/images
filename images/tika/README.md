# tika

[Apache Tika](https://github.com/apache/tika) server 4.3.0 (standard flavor, without Tesseract or GDAL) on a trimmed Temurin 25 JRE. Compared against `apache/tika:4.3.0`.

## Differences from upstream

- **Verified binary, no OCR.** Built from the official Apache `tika-server-standard` archive verified against Apache GPG keys. Omits OCR (handle OCR externally if needed); the build verifies `.docx` and `.pdf` text extraction.
- **Custom `jlink` JRE on distroless.** Bundles only the JVM modules required by Tika (plus `charsets`, `crypto.ec`, `unsupported`, and `management`) onto `gcr.io/distroless/cc-debian13`. No JDK, shell, package manager, `curl`, or setuid files.
- **Non-root and read-only friendly.** Runs as UID/GID `65532` and writes only to `/tmp`, supporting a read-only root filesystem and `--cap-drop ALL`.
- **Startup and memory tuning.** Generates AppCDS archives at build time for both the server and forked parser JVM, and configures `SerialGC`, `-Xss512k`, `-Xms16m`, C1-only tiered compilation, tight heap free ratios, and a container-aware heap cap (`-XX:MaxRAMPercentage=50` via `JAVA_TOOL_OPTIONS`, replaced if you set your own).
- **Single parser JVM.** Sets `pipes.numClients: 1` in `/opt/tika/tika-config.json` instead of pre-starting four parser JVMs.
- **No baked-in XML entity limits.** Does not carry over upstream's `JAVA_TOOL_OPTIONS` XML entity limits; pass them via `JAVA_TOOL_OPTIONS` if required.
- **Listening address.** Listens on `0.0.0.0:9998` with `-c /opt/tika/tika-config.json`.

## Measured (CI, vs `apache/tika:4.3.0`, the `latest` tag)

| | size (MB) | ready (s) | idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 263.9 | 1.72 | 214.5 |
| upstream | 416.3 | 3.28 | 328.5 |

Gate: `enforce`; wins on all three. `apache/tika:latest` is the minimal variant (no Tesseract), which is what this
image replaces; the `-full` variant with OCR is not replicated.

## Running it

```yaml
services:
  tika:
    image: ghcr.io/whallin/tika:4.3.0-r1
    read_only: true
    tmpfs: [/tmp]
    cap_drop: [ALL]
    user: "65532:65532"   # the default; upstream runs as 35002:35002
    ports: ["9998:9998"]
```

- The server is stateless: no volumes, so nothing to chown when migrating from `apache/tika` (UID/GID `35002`, which has no data either).
- Upstream's entrypoint is `sh -c "exec java ... TikaServerCli -h 0.0.0.0 $@"`; ours is `java -jar tika-server.jar -c /opt/tika/tika-config.json -h 0.0.0.0` with no shell. Extra server flags are appended as arguments to the entrypoint (as `command:`) and do not go through a shell.
- Upstream's `/tika-extras/*` classpath directory for extra parsers does not exist here; mount extras by building on this image instead.
- To use your own config, bind-mount it over `/opt/tika/tika-config.json`; the shipped one sets `pipes.numClients: 1` and the forked JVM flags (including the AppCDS archive), so keep those if you want the measured memory.

## Usage

- Exposes port `9998`; readiness endpoint is `GET /tika`.
- **Health check:** Probe `GET /tika` externally; no `HEALTHCHECK` or `curl` is included.
- Customize JVM flags via `JAVA_TOOL_OPTIONS` (for example, `-XX:MaxRAMPercentage=40`).

## Security exceptions

None (no `.trivyignore`).
