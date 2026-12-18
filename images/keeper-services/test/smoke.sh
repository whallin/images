#!/usr/bin/env bash
# keeper-services smoke test (IMAGE_REF), under --read-only, --cap-drop ALL, uid 65532, a tmpfs /tmp,
# against PostgreSQL and Valkey from test/helpers.sh:
#   1. the migration runs, the web (:3000) serves HTML and the api (:3001) answers /api/health
#   2. the schema exists in PostgreSQL (migrations applied by the supervisor)
#   3. `docker stop` ends the container promptly (SIGTERM reaches the supervisor and its services)
set -euo pipefail

cd "${0%/*}"
# shellcheck disable=SC1091
source ./helpers.sh
ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-keeper-$$"
env_args=()
trap 'docker rm -f "$name" &> /dev/null || :; smoke_down' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

smoke_up
docker run -d --name "$name" --network "$SMOKE_NETWORK" --read-only --cap-drop ALL \
  --security-opt no-new-privileges --tmpfs /tmp:uid=65532,gid=65532 "${env_args[@]}" \
  -e BETTER_AUTH_SECRET=smoke-test-secret-0123456789abcdef0123456789 -e BETTER_AUTH_URL=http://localhost:3000 \
  -p 127.0.0.1::3000 -p 127.0.0.1::3001 "$ref" > /dev/null
web="$(docker port "$name" 3000/tcp)"; web="${web%%$'\n'*}"; web="${web##*:}"
api="$(docker port "$name" 3001/tcp)"; api="${api%%$'\n'*}"; api="${api##*:}"

for _ in $(seq 1 150); do
  curl -fsS -o /dev/null --max-time 2 -H 'Accept: text/html' "http://127.0.0.1:$web/" 2> /dev/null && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "keeper stopped before it was ready"
  sleep 0.5
done
page="$(curl -sS -L --max-time 10 -H 'Accept: text/html' -w '\nHTTP %{http_code} %{content_type} %{url_effective}' "http://127.0.0.1:$web/")"
grep -qi '<html' <<< "$page" || { echo "${page:0:600}" >&2; fail "web did not serve HTML"; }
for _ in $(seq 1 60); do
  curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$api/api/health" 2> /dev/null && break
  sleep 0.5
done
[[ "$(curl -fsS --max-time 5 "http://127.0.0.1:$api/api/health")" == *'"status":"ok"'* ]] || fail "api health is not ok"

tables="$(docker exec "smoke-keeper-db-$$" psql -qtA -U keeper -d keeper \
  -c "select count(*) from information_schema.tables where table_schema in ('public','drizzle')")"
(( tables > 5 )) || fail "migrations did not create the schema ($tables tables)"

s0=$SECONDS
docker stop "$name" > /dev/null
(( SECONDS - s0 < 9 )) || fail "docker stop took $((SECONDS - s0))s: SIGTERM not handled"
echo "keeper-services smoke test passed"
