# archisteamfarm

ArchiSteamFarm (Apache-2.0) from the upstream `ASF-linux-x64.zip` release (checksummed) on `gcr.io/distroless/cc-debian13`.

## Changed vs upstream

- Upstream (`ghcr.io/justarchinet/archisteamfarm`) is the framework-dependent build on an Ubuntu 26.04 rock with the ASP.NET runtime, ICU, bash and a launcher script. The `linux-x64` release is a self-contained single-file build, so no runtime image is needed: the binary, `www/` (web UI) and `plugins/` (the three official plugins) sit on distroless cc (glibc, libstdc++, libssl).
- No shell, package manager or curl. Runs as UID/GID 1000 (upstream's documented `ASF_UID`).
- `DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1`: ICU is not shipped, so culture data is invariant and ASF's messages fall back to English.
- `HOME` and `DOTNET_BUNDLE_EXTRACT_BASE_DIR` are `/tmp`, so the root filesystem can be read-only.

Left out: the launcher script `ArchiSteamFarm-Service.sh` (so `ASF_UID` privilege drop and `ASF_ARGS` are not honoured; use `user:` and `command:`), systemd/desktop files, HTML shortcuts, ICU, `HEALTHCHECK` (probe the IPC port from outside).

Behaviour differences to know:

- The release is the `linux-x64` variant, not upstream's `docker` variant. Upstream's Docker build never self-updates; this one can. Set `"UpdatePeriod": 0` in `config/ASF.json` (the root filesystem is read-only, so an update would fail anyway, but it is logged on every period). Updating means a new image tag.
- Without ICU, culture-specific formatting is invariant. Nothing in the smoke test depends on it; it is the main unverified area for real accounts.

## Measured (CI, amd64 runner)

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 71.3 | n/a | 48.5 |
| `ghcr.io/justarchinet/archisteamfarm:7.0.0.12` | 304.4 | n/a | 46.3 |

ASF has no HTTP endpoint without a config, so the generic gate waits a fixed 15 s (`smoke.settle`) and ready time is not measured; the custom smoke test starts ASF with an `IPC.config` and checks `/Api/ASF`, the web UI, password refusal and a prompt `docker stop`.

Gate: `enforce`, better on size (4.3x smaller). Idle memory is on par (about 5% higher, within run-to-run noise).

## Running it

```yaml
services:
  asf:
    image: ghcr.io/whallin/archisteamfarm:7.0.0.12-r1
    read_only: true
    tmpfs: ["/tmp/.dotnet:mode=1777"]
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    user: "1000:1000"
    ports: ["127.0.0.1:1242:1242"]
    volumes:
      - ./asf/config:/app/config   # chown -R 1000:1000 ./asf/config first
      - ./asf/logs:/app/logs       # chown -R 1000:1000 ./asf/logs first
```

- Upstream keeps config in `/app/config` and logs in `/app/logs` (both volumes), listens on 1242, entrypoint `ArchiSteamFarm --no-restart`; same paths and entrypoint here, so an existing config volume migrates by owning it as 1000 (or set `user:` to whatever owns it). Upstream's image sets no `USER` and drops to `ASF_UID` (1000) in its launcher; files written by it are normally owned by 1000 already.
- Like upstream, ASF listens on 127.0.0.1 inside the container unless `config/IPC.config` binds it: `{ "Kestrel": { "Endpoints": { "HTTP": { "Url": "http://*:1242" } } } }`. Set `IPCPassword` in `ASF.json` when publishing the port.
- `ASF_PATH`, `ASF_UID` and `ASF_ARGS` are not read (no launcher). The working directory is `/app`.
