# solidtime

[solidtime](https://github.com/solidtime-io/solidtime) (Laravel time tracker, served by Octane on FrankenPHP). This image is
a **repack of upstream's image** (`solidtime/solidtime:0.25.0`, pinned by digest, Renovate bumps tag and digest together): the
app, PHP 8.3 and FrankenPHP are upstream's. The process model around them is replaced.

## Changes vs upstream

| | upstream | here |
| --- | --- | --- |
| user | uid 1000 (`laravel`) | uid/gid 10001, no setuid files, runs with a read-only root and `--cap-drop=ALL` |
| processes | supervisord per container mode, supercronic for the scheduler | none: `entrypoint.sh` execs one foreground process per role |
| roles | `CONTAINER_MODE` http / scheduler / worker (`WORKER_COMMAND`) / horizon / reverb / ssr | first argument or `CONTAINER_MODE`: `http` (default), `scheduler`, `queue` |
| start-up | `migrate` if `AUTO_DB_MIGRATE=true`, `storage:link`, `optimize:clear`, `optimize` | same migrate condition (`--isolated`), `optimize`; `storage:link` and Octane's worker script are done at build time; no `optimize:clear` (it flushes the cache store) |
| toolchain | gcc, make, `-dev` packages, composer, git, vim, curl, wget, supervisor, install-php-extensions, PHP build tools | removed through dpkg (package database stays accurate); apt binaries removed |
| `frankenphp` | `cap_net_bind_service` file capability | capability removed (it stops the binary starting under `--cap-drop=ALL`); the port is 8000 |
| logging | `LOG_CHANNEL=stack` to `storage/logs`, level debug | `LOG_CHANNEL=stderr`, `LOG_LEVEL=warning`; override with the environment |
| workers | `auto` (2 x cores) | `OCTANE_WORKERS` (default 2), `OCTANE_MAX_REQUESTS` (default 500) |
| PHP extensions | upstream's list (phpredis, pdo_pgsql, gd, intl, ldap, ...) | unchanged |

The shell stays: the entrypoint is a `sh` script and Octane starts FrankenPHP through Symfony Process. `APP_KEY` is required;
the http, scheduler and queue roles exit 1 with a message when it is missing. Any other first argument runs as a command, so
`docker exec` or `docker run <image> php artisan admin:user:create ...` works.

## Running it

One image, three containers sharing the environment (database, cache, mail, keys) and the storage volume:

```yaml
x-env: &env
  APP_KEY: base64:...             # secret; php artisan key:generate --show
  APP_URL: https://time.example.com
  TRUSTED_PROXIES: "*"            # behind a reverse proxy
  APP_ENABLE_REGISTRATION: "off"  # on | invite-only | off; "on" only until the first user exists
  DB_CONNECTION: pgsql
  DB_HOST: postgres
  DB_DATABASE: solidtime
  DB_USERNAME: solidtime
  DB_PASSWORD: ...                # secret
  CACHE_DRIVER: redis
  QUEUE_CONNECTION: redis
  SESSION_DRIVER: redis
  REDIS_HOST: valkey
  REDIS_PASSWORD: ...             # secret
  PASSPORT_PRIVATE_KEY: ...       # secret; docker run --rm <image> php artisan self-host:generate-keys
  PASSPORT_PUBLIC_KEY: ...
  GOTENBERG_URL: http://gotenberg:3000   # PDF reports; without it PDF export is unavailable
  MAIL_MAILER: smtp
  MAIL_HOST: smtp.example.com
  MAIL_PORT: "587"
  MAIL_FROM_ADDRESS: time@example.com
  MAIL_FROM_NAME: Time
x-solidtime: &solidtime
  image: ghcr.io/whallin/solidtime:0.25.0-r1
  user: "10001:10001"               # on Unraid with appdata owned by nobody:users use "99:100"
  read_only: true
  tmpfs: ["/tmp", "/var/www/html/bootstrap/cache"]   # both must be writable by the user
  volumes: ["./storage:/var/www/html/storage"]
  environment: *env
services:
  solidtime:
    <<: *solidtime
    ports: ["8000:8000"]
    environment: {<<: *env, AUTO_DB_MIGRATE: "true"}
  solidtime-scheduler:
    <<: *solidtime
    command: scheduler
  solidtime-queue:
    <<: *solidtime
    command: queue                  # default arguments: --tries=3 --sleep=3 --max-time=3600
```

- **Persistent:** `/var/www/html/storage` (exports, imports, generated reports). Everything else is in PostgreSQL. With
  `FILESYSTEM_DISK`/`PUBLIC_FILESYSTEM_DISK` left at their defaults, files live on this volume; set the `S3_*` variables to use object storage.
- **Writable paths** (needed with `read_only: true`): `/tmp` (opcache file cache, Caddy state, framework caches),
  `/var/www/html/bootstrap/cache`, and the storage volume.
- **Health:** `GET /health-check/up` returns 200 JSON without touching the database; `/health-check/debug` also checks the database and cache. No `HEALTHCHECK`.
- **Queue:** mail (invitations, reminders), imports and exports are queued; with `QUEUE_CONNECTION=sync` no queue container is needed.
- **Scheduler:** `schedule:work` runs the same tasks upstream's cron entry does (reminder mails, pruning imports and exports). The update check
  and telemetry tasks are on by default upstream; turn them off with `SCHEDULING_TASK_SELF_HOSTING_CHECK_FOR_UPDATE=false` and
  `SCHEDULING_TASK_SELF_HOSTING_TELEMETRY=false`.
- **First user:** register at `/register` while `APP_ENABLE_REGISTRATION=on`, then set it to `off` and recreate the container; or run
  `php artisan admin:user:create <name> <email> --verify-email --ask-for-password` in the container.
- **Authentication:** local accounts and API tokens only; this version has no OIDC/SSO.
