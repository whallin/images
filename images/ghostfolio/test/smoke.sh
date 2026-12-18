#!/usr/bin/env bash
# Ghostfolio smoke test (IMAGE_REF), under --read-only, --cap-drop ALL, uid 65532, a tmpfs /tmp, against
# PostgreSQL and Valkey from test/helpers.sh:
#   1. migrations and the seed run (Prisma schema engine works), /api/v1/health is OK
#   2. the Angular client is served at / and the database holds the schema and the seeded tags
#   3. `docker stop` ends the container promptly (SIGTERM)
set -euo pipefail

cd "${0%/*}"
# shellcheck disable=SC1091
source ./helpers.sh
ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-ghostfolio-$$"
env_args=()
trap 'docker rm -f "$name" &> /dev/null || :; smoke_down' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

smoke_up
docker run -d --name "$name" --network "$SMOKE_NETWORK" --read-only --cap-drop ALL \
  --security-opt no-new-privileges --tmpfs /tmp:uid=65532,gid=65532 "${env_args[@]}" \
  -e ACCESS_TOKEN_SALT=smoke-test-salt-0123456789abcdef \
  -e JWT_SECRET_KEY=smoke-test-jwt-0123456789abcdef0123456789 \
  -p 127.0.0.1::3333 "$ref" > /dev/null
hp="$(docker port "$name" 3333/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"

for _ in $(seq 1 240); do
  curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$hp/api/v1/health" 2> /dev/null && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "ghostfolio stopped before it was ready"
  sleep 0.5
done
[[ "$(curl -fsS --max-time 5 "http://127.0.0.1:$hp/api/v1/health")" == *'"status":"OK"'* ]] || fail "health is not OK"
page="$(curl -sS -L --max-time 10 -H 'Accept: text/html' -w '\nHTTP %{http_code} %{content_type} %{url_effective}' "http://127.0.0.1:$hp/")"
grep -qi '<html' <<< "$page" || { echo "${page:0:600}" >&2; fail "client not served"; }

tags="$(docker exec "smoke-ghostfolio-db-$$" psql -qtA -U ghostfolio -d ghostfolio -c 'select count(*) from "Tag"')"
(( tags >= 3 )) || fail "migrations or seed did not run ($tags tags)"

s0=$SECONDS
docker stop "$name" > /dev/null
(( SECONDS - s0 < 9 )) || fail "docker stop took $((SECONDS - s0))s: SIGTERM not handled"
echo "ghostfolio smoke test passed"
