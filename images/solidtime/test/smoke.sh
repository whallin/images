#!/usr/bin/env bash
# solidtime smoke test (IMAGE_REF), run hardened (--read-only, --cap-drop ALL, uid 10001, tmpfs /tmp and
# bootstrap/cache, a named volume for storage) against PostgreSQL 18 and Valkey, with cache, queue and
# sessions on redis, one container per role:
#   1. http: migrations run, /health-check/up and the login page answer, FrankenPHP and Octane run as 10001
#   2. scheduler and queue run from the same image (`schedule:work`, `queue:work`); no supervisord or cron
#   3. the redis drivers are in use and Valkey holds keys written by the app
#   4. a job dispatched to the redis queue is run by the queue container
#   5. a user can be created from the command line
#   6. Passport keys can be generated, the PDF (Gotenberg) client and its assets, the mailer and TLS roots exist
#   7. a missing APP_KEY stops the container with a message; `docker stop` ends it promptly (SIGTERM)
set -euo pipefail

cd "${0%/*}"
# shellcheck disable=SC1091
source ./helpers.sh
ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-solidtime-$$"
vol="smoke-solidtime-storage-$$"
env_args=()
trap 'docker rm -f "$name" "$name-scheduler" "$name-queue" "$name-nokey" &> /dev/null || :; docker volume rm "$vol" &> /dev/null || :; smoke_down' EXIT
fail() { docker logs "$name" >&2 || :; docker logs "$name-queue" >&2 || :; docker logs "$name-scheduler" >&2 || :; echo "$1" >&2; exit 1; }

smoke_up
common=(--network "$SMOKE_NETWORK" --read-only --cap-drop ALL --security-opt no-new-privileges
  --tmpfs /tmp:uid=10001,gid=10001 --tmpfs /var/www/html/bootstrap/cache:uid=10001,gid=10001
  -v "$vol:/var/www/html/storage" "${env_args[@]}"
  -e APP_KEY=base64:MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY= -e APP_URL=http://localhost:8000
  -e CACHE_DRIVER=redis -e QUEUE_CONNECTION=redis -e SESSION_DRIVER=redis -e REDIS_HOST=redis -e REDIS_PASSWORD=smoke
  -e MAIL_MAILER=smtp -e MAIL_HOST=smtp.invalid -e MAIL_PORT=587 -e GOTENBERG_URL=http://gotenberg:3000
  -e APP_ENABLE_REGISTRATION=off -e AUTO_DB_MIGRATE=true -e TRUSTED_PROXIES='*')

docker run -d --name "$name" "${common[@]}" -p 127.0.0.1::8000 "$ref" > /dev/null
hp="$(docker port "$name" 8000/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"
for _ in $(seq 1 360); do
  curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$hp/health-check/up" 2> /dev/null && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "solidtime stopped before it was ready"
  sleep 0.5
done
curl -fsS -o /dev/null --max-time 5 "http://127.0.0.1:$hp/health-check/up" || fail "/health-check/up is not served"
login="$(curl -sS -L -H 'Host: localhost' --max-time 15 -w '\nHTTP %{http_code}' "http://127.0.0.1:$hp/login")"
grep -q 'HTTP 200$' <<< "$login" || { echo "${login: -300}" >&2; fail "login page is not HTTP 200"; }
grep -qi 'id="app"' <<< "$login" || fail "login page is not the app shell"

# Roles run next to the web container, from the same image and storage.
docker run -d --name "$name-scheduler" "${common[@]}" "$ref" scheduler > /dev/null
docker run -d --name "$name-queue" "${common[@]}" "$ref" queue > /dev/null
sleep 5
for c in "$name" "$name-scheduler" "$name-queue"; do
  [[ "$(docker inspect -f '{{.State.Running}}' "$c")" == true ]] || fail "$c is not running"
  [[ "$(docker exec "$c" id -u)" == 10001 ]] || fail "$c is not running as 10001"
done
docker top "$name" | grep -q 'frankenphp' || fail "FrankenPHP is not running"
docker top "$name" | grep -q 'octane:frankenphp' || fail "Octane is not running"
docker top "$name-scheduler" | grep -q 'schedule:work' || fail "scheduler is not running"
docker top "$name-queue" | grep -q 'queue:work' || fail "queue worker is not running"
for b in supervisord supercronic composer git curl gcc make; do
  ! docker exec "$name" sh -c "command -v $b" > /dev/null 2>&1 || fail "$b is in the image"
done

psql() { docker exec "smoke-solidtime-db-$$" psql -qtA -U solidtime -d solidtime -c "$1"; }
(( $(psql "select count(*) from migrations") > 0 )) || fail "migrations did not run"

docker exec "$name" php -m | grep -qx redis || fail "phpredis is not loaded"
drivers="$(docker exec "$name" php artisan about --only=drivers)"
grep -Eq 'Cache.*redis' <<< "$drivers" && grep -Eq 'Queue.*redis' <<< "$drivers" && grep -Eq 'Session.*redis' <<< "$drivers" ||
  { echo "$drivers" >&2; fail "redis drivers not in use"; }
docker exec "smoke-solidtime-redis-$$" valkey-cli -a smoke --no-auth-warning info keyspace | grep -q 'keys=' ||
  fail "valkey holds no keys"

# A queued closure is run by the queue container (through redis), which writes a file in storage.
docker exec -i "$name" sh -c 'cat > /tmp/dispatch.php' << 'PHP'
<?php
require '/var/www/html/vendor/autoload.php';
$app = require '/var/www/html/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
dispatch(function () {
    file_put_contents('/var/www/html/storage/smoke-job', 'ok');
});
PHP
docker exec "$name" php /tmp/dispatch.php || fail "could not dispatch a job"
for _ in $(seq 1 30); do
  [[ "$(docker exec "$name" cat /var/www/html/storage/smoke-job 2> /dev/null || :)" == ok ]] && break
  sleep 1
done
[[ "$(docker exec "$name" cat /var/www/html/storage/smoke-job 2> /dev/null || :)" == ok ]] || fail "queued job was not run by the queue container"

# A first user can be created from the command line.
docker exec "$name" php artisan admin:user:create Smoke smoke@example.com --verify-email > /dev/null || fail "user not created"
[[ "$(psql "select count(*) from users where email = 'smoke@example.com'")" == 1 ]] || fail "user is not in the database"

# Passport keys, PDF reports through Gotenberg, mail, TLS roots.
keys="$(docker exec "$name" php artisan self-host:generate-keys --length=2048 --format=env)"
grep -q '^PASSPORT_PRIVATE_KEY=' <<< "$keys" && grep -q '^PASSPORT_PUBLIC_KEY=' <<< "$keys" || fail "key generation failed"
docker exec "$name" php -r '
require "/var/www/html/vendor/autoload.php";
function bad($m) { echo $m, "\n"; exit(1); }
foreach (["Gotenberg\Gotenberg", "Symfony\Component\Mailer\Transport\Smtp\EsmtpTransport"] as $c) {
    class_exists($c) || bad("missing $c");
}
foreach (["resources/pdf/echarts.min.js", "resources/pdf/Outfit-VariableFont_wght.ttf"] as $f) {
    is_readable("/var/www/html/$f") || bad("missing $f");
}
foreach (["curl", "openssl", "mbstring", "intl", "pdo_pgsql", "gd", "zip", "bcmath", "sodium"] as $e) {
    extension_loaded($e) || bad("missing extension $e");
}
is_readable("/etc/ssl/certs/ca-certificates.crt") || bad("no CA bundle");
' || fail "runtime prerequisites missing"

# Without a key the container stops with a message.
docker run -d --name "$name-nokey" --network "$SMOKE_NETWORK" "$ref" > /dev/null
[[ "$(timeout 30 docker wait "$name-nokey")" == 1 ]] || fail "container without APP_KEY did not exit 1"
docker logs "$name-nokey" 2>&1 | grep -q 'APP_KEY is not set' || fail "no APP_KEY message"

s0=$SECONDS
docker stop "$name" "$name-scheduler" "$name-queue" > /dev/null
(( SECONDS - s0 < 20 )) || fail "docker stop took $((SECONDS - s0))s: SIGTERM not handled"
echo "solidtime smoke test passed"
