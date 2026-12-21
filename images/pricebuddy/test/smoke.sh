#!/usr/bin/env bash
# PriceBuddy smoke test (IMAGE_REF), run hardened (--read-only, --cap-drop ALL, uid 10001, tmpfs /tmp and
# bootstrap/cache, a named volume for storage) against PostgreSQL 18 and Valkey, with cache, queue and
# sessions on redis (the generic run after this one uses the database drivers, which is also what upstream does):
#   1. migrations, stores and the admin user are created; / redirects and the login page renders
#   2. Apache, the queue worker and the scheduler run; `pgrep -af queue:work` finds the worker (the app's own check)
#   3. the redis drivers are in use, the extension is loaded, and Valkey holds keys written by the app
#   4. a job dispatched to the redis queue is run by the worker
#   5. SMTP and Pushover prerequisites are present (mailer, channel class, TLS roots, curl and openssl extensions)
#   6. a missing APP_KEY stops the container with a message; `docker stop` ends it promptly (SIGTERM)
set -euo pipefail

cd "${0%/*}"
# shellcheck disable=SC1091
source ./helpers.sh
ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-pricebuddy-$$"
vol="smoke-pricebuddy-storage-$$"
env_args=()
trap 'docker rm -f "$name" "$name-nokey" &> /dev/null || :; docker volume rm "$vol" &> /dev/null || :; smoke_down' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

smoke_up
docker run -d --name "$name" --network "$SMOKE_NETWORK" --read-only --cap-drop ALL \
  --security-opt no-new-privileges --tmpfs /tmp:uid=10001,gid=10001 \
  --tmpfs /app/bootstrap/cache:uid=10001,gid=10001 -v "$vol:/app/storage" "${env_args[@]}" \
  -e APP_KEY=base64:MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY= \
  -e APP_USER_EMAIL=admin@example.com -e APP_USER_PASSWORD=smoke-test-password \
  -e SCRAPER_BASE_URL=http://scraper:3000 -e CACHE_STORE=redis -e QUEUE_CONNECTION=redis \
  -e SESSION_DRIVER=redis -e REDIS_HOST=redis -e REDIS_PASSWORD=smoke \
  -e MAIL_MAILER=smtp -e MAIL_HOST=smtp.invalid -e MAIL_PORT=587 \
  -p 127.0.0.1::8080 "$ref" > /dev/null
hp="$(docker port "$name" 8080/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"

for _ in $(seq 1 360); do
  curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$hp/" 2> /dev/null && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "pricebuddy stopped before it was ready"
  sleep 0.5
done
curl -fsS -o /dev/null --max-time 5 "http://127.0.0.1:$hp/" || fail "/ is not served"
login="$(curl -sS -L --max-time 15 -w '\nHTTP %{http_code}' "http://127.0.0.1:$hp/admin/login")"
grep -q 'HTTP 200$' <<< "$login" || { echo "${login: -300}" >&2; fail "login page is not HTTP 200"; }
grep -qi '<form' <<< "$login" || fail "login form not rendered"

psql() { docker exec "smoke-pricebuddy-db-$$" psql -qtA -U pricebuddy -d pricebuddy -c "$1"; }
[[ "$(psql "select count(*) from users where email = 'admin@example.com'")" == 1 ]] || fail "admin user was not created"
(( $(psql 'select count(*) from stores') > 0 )) || fail "stores were not seeded"

docker exec "$name" pgrep -af 'queue:work' > /dev/null || fail "queue worker is not running"
docker exec "$name" pgrep -af 'schedule:work' > /dev/null || fail "scheduler is not running"
docker exec "$name" pgrep -x apache2 > /dev/null || fail "apache is not running"
[[ "$(docker exec "$name" id -u)" == 10001 ]] || fail "not running as 10001"
docker exec "$name" php -m | grep -qx redis || fail "phpredis is not loaded"
drivers="$(docker exec "$name" php artisan about --only=drivers)"
grep -Eq 'Cache.*redis' <<< "$drivers" && grep -Eq 'Queue.*redis' <<< "$drivers" && grep -Eq 'Session.*redis' <<< "$drivers" ||
  { echo "$drivers" >&2; fail "redis drivers not in use"; }
docker exec "smoke-pricebuddy-redis-$$" valkey-cli -a smoke --no-auth-warning info keyspace | grep -q 'keys=' ||
  fail "valkey holds no keys"

# A queued closure is run by the worker (through redis), which writes a file in storage.
docker exec -i "$name" sh -c 'cat > /tmp/dispatch.php' << 'PHP'
<?php
require '/app/vendor/autoload.php';
$app = require '/app/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
dispatch(function () {
    file_put_contents('/app/storage/smoke-job', 'ok');
});
PHP
docker exec "$name" php /tmp/dispatch.php || fail "could not dispatch a job"
for _ in $(seq 1 30); do
  [[ "$(docker exec "$name" cat /app/storage/smoke-job 2> /dev/null || :)" == ok ]] && break
  sleep 1
done
[[ "$(docker exec "$name" cat /app/storage/smoke-job 2> /dev/null || :)" == ok ]] || fail "queued job was not run by the worker"

# Email (SMTP) and Pushover notifications: the transport, the channel, TLS roots and the extensions they use.
docker exec "$name" php -r '
require "/app/vendor/autoload.php";
function bad($m) { echo $m, "\n"; exit(1); }
foreach (["Symfony\Component\Mailer\Transport\Smtp\EsmtpTransport", "NotificationChannels\Pushover\PushoverChannel"] as $c) {
    class_exists($c) || bad("missing $c");
}
foreach (["curl", "openssl", "mbstring", "intl", "pdo_pgsql"] as $e) {
    extension_loaded($e) || bad("missing extension $e");
}
is_readable("/etc/ssl/certs/ca-certificates.crt") || bad("no CA bundle");
' || fail "notification prerequisites missing"

# Without a key the container stops with a message instead of generating one that would not survive.
docker run -d --name "$name-nokey" --network "$SMOKE_NETWORK" "$ref" > /dev/null
[[ "$(timeout 30 docker wait "$name-nokey")" == 1 ]] || fail "container without APP_KEY did not exit 1"
docker logs "$name-nokey" 2>&1 | grep -q 'APP_KEY is not set' || fail "no APP_KEY message"

s0=$SECONDS
docker stop "$name" > /dev/null
(( SECONDS - s0 < 9 )) || fail "docker stop took $((SECONDS - s0))s: SIGTERM not handled"
echo "pricebuddy smoke test passed"
