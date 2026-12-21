#!/bin/sh
# solidtime entrypoint. One image, three roles, one container each (no supervisor, no cron):
#   http       (default) migrates when AUTO_DB_MIGRATE=true, builds the framework caches, runs Octane on FrankenPHP :8000
#   scheduler  php artisan schedule:work
#   queue      php artisan queue:work (extra arguments replace the defaults)
# The role is the first argument or CONTAINER_MODE. Anything else is run as given, e.g. `php artisan about`.
set -eu

role="${1:-${CONTAINER_MODE:-http}}"
[ "$#" -eq 0 ] || shift

case "$role" in
http | scheduler | queue) ;;
*) exec "$role" "$@" ;;
esac

if [ -z "${APP_KEY:-}" ]; then
  echo "APP_KEY is not set: generate one with 'php artisan key:generate --show' and pass it in the environment" >&2
  exit 1
fi

cd "${ROOT:-/var/www/html}"

# A bind mount over storage hides the skeleton the image ships.
mkdir -p storage/app/public storage/app/private storage/framework/cache/data storage/framework/sessions \
  storage/framework/views storage/framework/testing storage/logs bootstrap/cache

case "$role" in
http)
  if [ "${AUTO_DB_MIGRATE:-false}" = true ]; then
    php artisan migrate --isolated --force
  fi
  php artisan optimize
  exec php artisan octane:frankenphp --host=0.0.0.0 --port=8000 --admin-host=127.0.0.1 --admin-port=2019 \
    --workers="${OCTANE_WORKERS:-2}" --max-requests="${OCTANE_MAX_REQUESTS:-500}" --log-level=WARN \
    --caddyfile="$PWD/docker/prod/deployment/octane/FrankenPHP/Caddyfile"
  ;;
scheduler)
  php artisan schedule:clear-cache || :
  exec php artisan schedule:work
  ;;
queue)
  [ "$#" -gt 0 ] || set -- --tries=3 --sleep=3 --max-time=3600
  exec php artisan queue:work "$@"
  ;;
esac
