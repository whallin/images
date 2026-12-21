# keeper-services

[keeper.sh](https://github.com/ridafkih/keeper.sh) calendar sync, the all-in-one `keeper-services` image: web
(`:3000`), api (`:3001`), cron and worker in one container. Needs PostgreSQL and Redis (Valkey works).

## What is different from upstream

Upstream's web build bakes in content from a private submodule (`keeperdotsh/seo`), so the image cannot be rebuilt
from source here. This is a repack: the app files are taken from `ghcr.io/ridafkih/keeper-services:<version>`
(pinned by digest, Renovate bumps tag and digest together) and the runtime around them is replaced.

| | upstream | here |
| --- | --- | --- |
| base | `debian:bookworm-slim` + apt (`curl`, `xz-utils`, `ca-certificates`) | `gcr.io/distroless/cc-debian13` |
| init | s6-overlay + bash run scripts | 2 MiB static Go supervisor (`supervisor/main.go`) |
| user | root, services drop to uid 10001 | uid/gid 65532, no setuid |
| shell, curl, apt | yes | no |
| `HEALTHCHECK` | `curl localhost:3000` | none (check `http://:3000/` from outside) |
| `/app` | 630 MB | 252 MB: in `node_modules` the bundlers (esbuild, rolldown, vite, lightningcss), `drizzle-kit`, `tsx`, `bun-types`, postcss/browserslist, `.d.ts`, maps and markdown are removed |
| flagged leaf packages | seroval 1.5.0, image-size 2.0.2, picomatch 4.0.3, defu 6.1.4, fast-xml-parser 5.4.2, fast-xml-builder 1.0.0 | patch/minor releases (checksummed registry tarballs), plus `path-expression-matcher` which the fast-xml releases need |

The supervisor does what the s6 tree does: runs the migration (`packages/database/scripts/migrate.ts`) to
completion, then starts api, cron, worker and web (same `DATABASE_POOL_MAX` defaults unless you set them),
restarts a service one second after it exits, and on SIGTERM/SIGINT stops them all (SIGKILL after 8 s).
`COMMIT_SHA`, which the services refuse to start without, is upstream's baked-in ENV; it is kept in `/commit-sha`
and exported unless you set it. Left out: arm64, s6 itself and its `S6_*` variables.

## Patch: `OIDC_ASSUME_EMAIL_VERIFIED`

Opt-in, default off. better-auth only links an SSO login to an existing account when the provider reports
`email_verified=true`, and Keeper maps that only with `OIDC_TRUST_EMAIL_VERIFIED=true` and an `email_verified: true`
claim. Providers that verify emails themselves but omit the claim (Cloudflare Access SaaS OIDC) fail with
`unable_to_link_account`. Setting `OIDC_ASSUME_EMAIL_VERIFIED=true` marks every OIDC email as verified (`@local`
placeholder emails excluded), so both linking from settings and linking at sign-in work. Only enable it when the
provider restricts who can sign in. The build `sed`-patches `isOidcEmailVerified` in the api bundle and fails if
upstream's code changes.

Not done: the removed packages are not imported by the shipped bundles (the smoke test starts all four
services, applies every migration, and fetches the web page), but a code path that only runs on some
feature (OAuth providers, MCP, billing) is not exercised there. If one of them breaks, tell me which and the
package goes back.

## Measured (CI, amd64)

| | image | size (MiB) | ready (s) | idle memory (MiB) |
| --- | --- | ---: | ---: | ---: |
| ours | `keeper-services:2.34.15-r1` | 289.0 | 2.80 | 432.7 |
| upstream | `ghcr.io/ridafkih/keeper-services:2.34.15` | 631.6 | 2.73 | 432.3 |

Gate `enforce`: better on size. Ready time and idle memory are the same within noise: the memory is four Bun
processes, which are the same bytes in both images.

## Running it

```yaml
services:
  keeper:
    image: ghcr.io/whallin/keeper-services:2.34.16-r2   # was ghcr.io/ridafkih/keeper-services:2
    read_only: true
    tmpfs:
      - /tmp:uid=65532,gid=65532     # cron and worker write heartbeat files here
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
    ports: ["3000:3000", "3001:3001"]
    environment:                      # unchanged from the upstream image
      DATABASE_URL: postgres://...
      REDIS_URL: redis://...
      BETTER_AUTH_SECRET: ...
      BETTER_AUTH_URL: https://...
```

- No volumes: all state is in PostgreSQL and Redis, so nothing needs a chown. Upstream's image has no `VOLUME`
  either (it ran as root, services as uid 10001; that user does not exist here, which does not matter without files).
- Environment variables are the same ones upstream reads. Healthcheck from the orchestrator:
  `GET http://<host>:3000/` with `Accept: text/html` (as upstream's `HEALTHCHECK` does), or
  `GET :3001/api/health`.
- The entrypoint is `/usr/local/bin/keeper-supervisor`; upstream's was `/init`. Do not override it.
