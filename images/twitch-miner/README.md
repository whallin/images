# twitch-miner

[Twitch Channel Points Miner v2](https://github.com/rdavydov/Twitch-Channel-Points-Miner-v2) 2.0.7 (GPL-3.0), on `gcr.io/distroless/python3-debian13` (Python 3.13), published as `ghcr.io/whallin/twitch-miner`. The upstream Docker Hub image is `rdavidoff/twitch-channel-points-miner-v2` (note the spelling: the GitHub owner is `rdavydov`) and only has a `latest` tag, so the version here is the GitHub release the image is built from.

## Differences from upstream

- **Distroless, wheels only.** Dependencies are installed from binary wheels into one site-packages directory. Upstream builds on `python:3.10-bullseye` with gcc, rustc, cmake, a second Python and the apt lists left in place.
- **Non-root.** Runs as UID/GID 1000; upstream runs as root (UID 0) with `/usr/src/app` as the working directory.
- **Analytics assets baked in.** The analytics server downloads `charts.html`, `script.js`, the CSS and the banner from GitHub at first start; here they ship in `/usr/src/app/assets`, so the root filesystem can be read-only and nothing is fetched.
- **Placeholder `run.py`.** Upstream's image has no `run.py` and exits when none is mounted. This one ships a stub that prints a hint and idles; mount your own over it, exactly as before.
- Same entrypoint (`python run.py`), same working directory and same `analytics`, `cookies` and `logs` directories.

## Left out

- `pre-commit` (upstream lists it as a runtime requirement; nothing imports it), compilers, `pip`, apt, a shell.
- `linux/arm64` and `linux/arm/v7` builds (amd64 only here).
- The `BUILDX_QEMU_ENV` cryptography workaround.
- `HEALTHCHECK`: when the analytics server is enabled, probe `GET /` on port 5000 externally.

## Measurements (CI, uncompressed image size)

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours (placeholder `run.py`, idle) | 198.0 | 10.09 (settle time) | 8.3 |
| `rdavidoff/twitch-channel-points-miner-v2:latest` | 1436.3 | n/a | n/a |

Gate: `enforce`, better on size (7x smaller). Upstream's image has no `run.py` and exits at once, so it has no ready time or memory to compare; ours measures the settle time, not a real startup. Idle memory with a real miner session was not measured. pandas and numpy dominate the remaining size.

## Running it

The upstream image runs as root and writes to `/usr/src/app/{analytics,cookies,logs}`. Those host directories must be owned by UID 1000 (`chown -R 1000:1000 analytics cookies logs`); keep `cookies` (it holds the login session). `run.py` stays a read-only bind mount.

```yaml
services:
  twitch-miner:
    image: ghcr.io/whallin/twitch-miner:2.0.7-r1
    user: "1000:1000"
    read_only: true
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
    tmpfs:
      - /tmp:uid=1000,gid=1000
    volumes:
      - ./analytics:/usr/src/app/analytics
      - ./cookies:/usr/src/app/cookies
      - ./logs:/usr/src/app/logs
      - ./run.py:/usr/src/app/run.py:ro
    ports:
      - "5000:5000"   # only when run.py calls twitch_miner.analytics(host="0.0.0.0", port=5000, ...)
```

No environment variables are read by the image itself. Upstream's `TZ`/`PUID` style variables do not exist in either image; set the time zone through `LoggerSettings(time_zone=...)` in `run.py`.
