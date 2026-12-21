# pricebuddy

[PriceBuddy](https://github.com/jez500/pricebuddy) (Laravel + Filament price tracker). This image is a **repack of
upstream's image** (`jez500/pricebuddy:v1.1.7`, pinned by digest, Renovate bumps tag and digest together): the app
files, PHP 8.5 and Apache are upstream's. The runtime around them is replaced. Pair it with
[`pricebuddy-scraper`](../pricebuddy-scraper) for sites that need a browser.

## Changes vs upstream

| | upstream | here |
| --- | --- | --- |
| user | root | uid/gid 10001, no setuid files |
| port | 80 | 8080 |
| processes | supervisord: Apache, cron (`schedule:run` every minute), `queue:work` | static Go supervisor (`supervisor/main.go`): Apache, `queue:work`, `schedule:work` |
| start-up | `start-app.sh` (bash) | same steps, same order, in the supervisor (see below) |
| toolchain | gcc, make, `-dev` packages, perl, python, composer, PHP build tools, cron, supervisor, mysql client, nano, less, apt | removed through dpkg (package database stays accurate); apt binaries removed |
| Apache | 5 idle workers, up to 150 | 2 idle workers, up to 25 (`apache/pricebuddy.conf`); logs through `cat` (see below) |
| PHP extensions | upstream's list | same, plus **phpredis 6.3.0** |
| `/app` | full source tree | without tests, docs sources, node tooling, `.git` |

The shell and `pgrep` stay: the app's "queue worker is running" check runs `pgrep -af 'queue:work'` through a shell,
and Apache's piped loggers and `apache2-foreground` are shell commands.

### Start-up (replaces `start-app.sh`)

`config:clear`, wait for `DB_HOST:DB_PORT` (default port 5432 for `pgsql`, else 3306), `optimize:clear`,
`buddy:init-db` (migrations; on an empty database also the stores and the admin user), `cache:clear`, `optimize`,
`icons:cache`, `config:cache`, `route:cache`, `event:cache`, `buddy:regenerate-price-cache`, then Apache, the queue
worker and the scheduler. A service that exits is restarted after one second. Differences, all deliberate:

- **`APP_KEY` is required** (or a mounted `/app/.env` holding one). Upstream generates a key into `/app/.env` when none exists,
  which is lost with the container unless that file is mounted; a new key per start would invalidate sessions and anything
  the app encrypted. The container exits 1 with a message instead.
- `buddy:init-db` failing (wrong credentials, schema error) stops the container; upstream keeps serving a broken app.
- `printenv` is not run (it printed every secret into the log), `chmod -R 777 storage` is not needed (the user owns it),
  `storage:link` is done at build time, and `.env.example` is not copied.
- The scheduler is `schedule:work` instead of cron running `schedule:run` each minute. Same scheduler, same daily price
  refresh as upstream's default.

### Valkey / Redis

Upstream's image has neither phpredis nor `predis/predis`, so `CACHE_STORE=redis` or `QUEUE_CONNECTION=redis` cannot work
there even though `config/cache.php` and `config/queue.php` support them. This image adds phpredis (compiled against
upstream's PHP from a checksummed release tarball). Use `CACHE_STORE=redis`, `QUEUE_CONNECTION=redis`, `SESSION_DRIVER=redis`
and `REDIS_HOST`, `REDIS_PORT`, `REDIS_PASSWORD`. Keep `REDIS_CACHE_DB` (default 1) different from `REDIS_DB` (default 0),
because the start-up `cache:clear` flushes the cache database. The default drivers (`database`) work as upstream does.

## Running it

```yaml
services:
  pricebuddy:
    image: ghcr.io/whallin/pricebuddy:1.1.7-r1
    user: "10001:10001"             # on Unraid with appdata owned by nobody:users use "99:100" (any uid works; the supervisor resolves it)
    ports: ["8080:8080"]
    volumes:
      - ./storage:/app/storage      # must be writable by the user
    environment:
      APP_KEY: base64:...           # secret; php artisan key:generate --show
      APP_URL: https://prices.example.com
      DB_CONNECTION: pgsql
      DB_HOST: postgres
      DB_PORT: "5432"
      DB_DATABASE: pricebuddy
      DB_USERNAME: pricebuddy
      DB_PASSWORD: ...              # secret
      APP_USER_EMAIL: admin@example.com   # first start only
      APP_USER_PASSWORD: ...        # secret, first start only; random and printed once in the log when unset
      SCRAPER_BASE_URL: http://pricebuddy-scraper:3000
      CACHE_STORE: redis
      QUEUE_CONNECTION: redis
      SESSION_DRIVER: redis
      REDIS_HOST: valkey
      REDIS_PASSWORD: ...           # secret
      MAIL_MAILER: smtp
      MAIL_HOST: smtp.example.com
      MAIL_PORT: "587"
      MAIL_USERNAME: ...
      MAIL_PASSWORD: ...            # secret
      MAIL_FROM_ADDRESS: prices@example.com
      PUSHOVER_APP_TOKEN: ...       # secret; each user's Pushover user key is set in their profile
    # read-only root: add tmpfs /tmp and /app/bootstrap/cache (both owned by the user)
```

- **Persistent:** `/app/storage` (logs, uploaded and cached images, `storage/app/public`). Everything else is in PostgreSQL.
- **Writable paths** (needed with `read_only: true`): `/tmp` (Apache pid, locks, uploads), `/app/bootstrap/cache` (config, route
  and event caches, rebuilt at each start), `/app/storage`.
- **Health:** `GET /` redirects to the login. There is no `HEALTHCHECK`; probe `:8080/` from outside.
- **First run:** nothing manual. `buddy:init-db` migrates, seeds the stores (`DEFAULT_STORES_COUNTRY`, default `all`)
  and creates the admin user from `APP_USER_EMAIL`/`APP_USER_PASSWORD`. Later starts apply new migrations. SMTP settings can also be
  set per user and in the app settings page; Pushover needs the app token above and the user key in the profile.
- Same environment variables as upstream; only the port (8080), the user, `APP_KEY` and the additions above differ.

## Results

From CI (amd64, gate enforce).

| | Image | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | --- | ---: | ---: | ---: |
| ours | `pricebuddy:1.1.7-r1` | 344.1 | 4.75 | 178.1 |
| upstream | `jez500/pricebuddy:v1.1.7` | 838.0 | 6.61 | 138.2 |

Better on size and time to ready. Idle memory is about 40 MiB higher than upstream; not investigated (candidates: the Go supervisor, one more PHP
process for `schedule:work` instead of a per-minute cron, phpredis). The custom smoke test (hardened run, Valkey drivers, a job through the redis
queue, notification prerequisites, missing `APP_KEY`, SIGTERM) passed.

Not verified: the SMTP and Pushover paths end to end (the smoke test checks the mailer and channel classes, the TLS roots and
the curl/openssl extensions, not a delivery), scraping through `pricebuddy-scraper`, Unraid's `99:100` ownership of a bind-mounted
storage directory, and a long-running scheduler tick across the daily refresh.
