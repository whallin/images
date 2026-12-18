# aiometadata

AIOMetadata (https://github.com/cedya77/aiometadata), a Stremio metadata addon (AGPL-3.0-or-later with FSL-1.1-ALv2 parts), built from the release tag on `gcr.io/distroless/nodejs24-debian13:nonroot`.
Upstream: `ghcr.io/cedya77/aiometadata:4.3.2` (`node:24-alpine`, runs as root, `HEALTHCHECK` with wget, port 3232).

## Changed vs upstream

- Same two builds as upstream's Dockerfile (`vite build` for the client, `tsc` for the server) on Debian, then one production `npm ci --omit=dev` (upstream does a second full `npm ci` on Alpine). The glibc prebuilds of `better-sqlite3`, `bcrypt`, `sharp` and `lz4-napi` are used; the build checks they load.
- Pruned from `node_modules`: sourcemaps, typings, markdown, test/docs directories, the SQLite C sources shipped inside `better-sqlite3`, and bcrypt's other-platform and musl prebuilds.
- Only what the server reads at run time is copied: `dist/` (compiled server and client), `public/`, `package.json` (the app checks it exists), the licence files it serves, and an empty `addon/data`. The `addon/` TypeScript sources are not copied (`dist/server` is compiled from them).
- Runs as UID/GID 65532; `addon/data` is owned by it in the image. No shell, npm, corepack, wget, apk or `entrypoint.sh` (`node dist/server/server.js` directly). `UV_THREADPOOL_SIZE=16` and `DOTENV_CONFIG_QUIET=true` are kept, `NODE_ENV=production` is added.
- Left out: `HEALTHCHECK` (probe `GET /health/live` or `/health/ready` from outside).

## Measured (CI, amd64 runner, Valkey 9 helper, SQLite)

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 329.1 | 0.97 | 439.6 |
| `ghcr.io/cedya77/aiometadata:4.3.2` | 433.1 | 1.03 | 634.6 |

Gate: `enforce`, better on all three. "Ready" is `/health/live`. The memory figure is sampled 5 s after ready while the startup initialisers (anime mappings, IMDb ratings, ...) are still loading, so it varies between runs; the difference to upstream was not investigated (no tuning of ours; the base differs: glibc instead of musl).
The custom smoke test (`test/smoke.sh`) runs under `--read-only --cap-drop ALL`, checks `/health/ready` is 200, serves `/`, `/configure` and `/favicon.png`, and that `docker stop` ends it promptly.

Not verified: PostgreSQL as `DATABASE_URI` (CI uses SQLite), real metadata requests (no TMDB/TVDB keys in CI), poster cache (sharp image resizing) and the Jellyfin websocket features. Only the module loading of `sharp` was checked.

## Running it

```yaml
services:
  aiometadata:
    image: ghcr.io/whallin/aiometadata:4.3.2-r1
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    user: "65532:65532"
    tmpfs:
      - /tmp
    ports: ["3232:3232"]
    environment:
      HOST_NAME: https://your-domain.example
      REDIS_URL: redis://redis:6379          # Redis 8+ or Valkey 9+ (HSETEX/HTTL); older servers abort the boot
      DATABASE_URI: sqlite://addon/data/db.sqlite   # or postgresql://user:pass@host:5432/aiometadata
      # TMDB_API_KEY, TVDB_API_KEY, ... as before
    volumes:
      - ./aiometadata-data:/app/addon/data   # chown -R 65532:65532 ./aiometadata-data first
```

- Same paths and variables as upstream: data lives in `/app/addon/data` (SQLite file, poster cache, anime/IMDb caches, diagnostics), the port is 3232, configuration is the same environment variables (`.env.example` upstream). `HOST_NAME` and `DATABASE_URI` are required (the server aborts without them); Redis is required.
- Upstream's image runs as root, so an existing `/app/addon/data` volume is root-owned: `chown -R 65532:65532` it, or keep ownership and set `user: "0:0"`, or any UID that owns the volume via `user:`. With PostgreSQL and the poster cache disabled nothing is written there.
- The container ends on `SIGTERM` through the app's own shutdown sequence (flushes metrics, closes the database and Redis).
