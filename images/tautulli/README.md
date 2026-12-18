# tautulli

[Tautulli](https://github.com/Tautulli/Tautulli) 2.19.2 (GPL-3.0), built from the release tarball onto `gcr.io/distroless/python3-debian13` (Python 3.13) and published as `ghcr.io/whallin/tautulli`. Upstream: `ghcr.io/tautulli/tautulli:v2.19.2` (alpine + Python).

## Differences from upstream

- **No venv, no pip.** Tautulli vendors its dependencies in `lib/` and puts it first on `sys.path`; `requirements.txt` only documents them. The image uses that tree as shipped, so the pinned versions are upstream's. It drops tests, the macOS/Windows-only modules (`rumps`, `osxnotify`, `infi`), `.dist-info` and caches.
- **Bytecode built in** (`unchecked-hash` `.pyc`, same Python minor as the distroless interpreter), so a read-only root works and startup does no compiling.
- **No shell, no `start.sh`/gosu.** `PUID`/`PGID` are not supported: the container runs as the numeric user `1000:1000` (what upstream's `PUID`/`PGID` default to, but upstream starts as root and chowns `/config`). Set `user:` instead and chown the volume yourself.
- **Same runtime layout:** `TAUTULLI_DOCKER=True`, `/config/DOCKER` marker, `branch.txt` (`master`) and `version.txt` (release commit) written at build time, port `8181`, data dir `/config` (`config.ini`, `tautulli.db`, `logs`, `cache`, `backups`, ...). Adds `--nolaunch`.
- **Read-only ready.** Nothing is written next to the code; the only writable paths are `/config` and (optionally) `/tmp`.
- **No `HEALTHCHECK`** (upstream's needs `curl`); probe `GET /status` externally.
- In-app updates are unavailable (as in upstream's Docker image); upgrade by changing the image tag.

## Left out

`package/`, `snap/`, `contrib/`, `init-scripts/`, `tests/`, `website/`, docs and changelog.

## Measurements

From CI (PR #2), against `ghcr.io/tautulli/tautulli:v2.19.2`:

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 111.1 | 1.11 | 59.7 |
| upstream | 199.0 | 1.99 | 78.7 |

## Gate

`enforce`; better on all three metrics.

## Running it

```yaml
services:
  tautulli:
    image: ghcr.io/whallin/tautulli:2.19.2-r1
    read_only: true
    cap_drop: [ALL]
    user: "1000:1000"        # upstream: starts as root, drops to PUID/PGID (default 1000)
    tmpfs: [/tmp]
    volumes:
      - ./config:/config     # chown -R 1000:1000 ./config (upstream also uses /config)
    ports: ["8181:8181"]
    environment:
      TZ: Europe/Stockholm
```

Existing upstream `/config` volumes work unchanged once owned by the chosen UID. No `cap_add` is needed. `PUID`/`PGID` are ignored.
