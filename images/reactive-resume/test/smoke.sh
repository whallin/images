#!/usr/bin/env bash
# Reactive Resume smoke test (IMAGE_REF), under --read-only, --cap-drop ALL, uid 65532, /app/data on a
# named volume (chowned from the image) and /tmp on a tmpfs, against a PostgreSQL helper (test/helpers.sh):
#   1. /api/health is healthy (migrations ran from /app/migrations, database and local storage reachable)
#   2. / serves the web app and an unknown path falls back to it
#   3. sign-up and sign-in over /api/auth work (better-auth, bcrypt, drizzle/pg writes)
#   4. a PDF export of a sample resume (signed-in session, /api/openapi/resumes/{id}/pdf) renders in-process
#   5. the image runs as uid 65532 and `docker stop` ends it promptly (SIGTERM)
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-rr-t-$$" vol="smoke-rr-data-$$"
env_args=()
# shellcheck source=helpers.sh
source "${0%/*}/helpers.sh"
trap 'docker rm -f "$name" &> /dev/null || :; docker volume rm "$vol" &> /dev/null || :; smoke_down' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

smoke_up
docker run -d --name "$name" --network "$SMOKE_NETWORK" "${env_args[@]}" \
  -e APP_URL=http://localhost:3000 -e AUTH_SECRET=smoke-test-secret-0123456789abcdef-0123456789 \
  --read-only --cap-drop ALL --security-opt no-new-privileges --tmpfs /tmp \
  -v "$vol:/app/data" -p 127.0.0.1::3000 "$ref" > /dev/null
hp="$(docker port "$name" 3000/tcp)"; hp="${hp%%$'\n'*}"; url="http://127.0.0.1:${hp##*:}"
for _ in $(seq 1 300); do
  curl -fsS -o /dev/null --max-time 3 "$url/api/health" 2> /dev/null && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "reactive-resume stopped before it was healthy"
  sleep 0.5
done
health="$(curl -fsS "$url/api/health")"
grep -q '"healthy"' <<< "$health" || fail "/api/health is not healthy"
grep -Eq '"version": ?"6\.' <<< "$health" || fail "/api/health does not report v6"

# Captured first: grep -q closing the pipe early makes curl fail (23) under pipefail on the larger v6 pages.
page="$(curl -fsS "$url/")"
grep -qi '<html' <<< "$page" || fail "web app not served"
page="$(curl -fsS "$url/auth/login")"
grep -qi '<html' <<< "$page" || fail "SPA fallback not served"

auth() { curl -sS -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' -H 'Origin: http://localhost:3000' \
  -d "$2" "$url/api/auth/$1"; }
code="$(auth sign-up/email '{"name":"Smoke Test","email":"smoke@example.com","username":"smoke","displayUsername":"smoke","password":"smoke-password-1"}')"
[[ $code == 200 ]] || fail "sign-up returned $code"
code="$(auth sign-in/email '{"email":"smoke@example.com","password":"smoke-password-1"}')"
[[ $code == 200 ]] || fail "sign-in returned $code"
code="$(auth sign-in/email '{"email":"smoke@example.com","password":"wrong-password-1"}')"
[[ $code == 401 ]] || fail "wrong password returned $code, expected 401"

# PDF export renders in-process (react-pdf, harfbuzz, @napi-rs/canvas), which exercises the pruned node_modules.
jar="$(mktemp)"
trap 'rm -f "$jar"; docker rm -f "$name" &> /dev/null || :; docker volume rm "$vol" &> /dev/null || :; smoke_down' EXIT
code="$(curl -sS -o /dev/null -w '%{http_code}' -c "$jar" -H 'Content-Type: application/json' -H 'Origin: http://localhost:3000' \
  -d '{"email":"smoke@example.com","password":"smoke-password-1"}' "$url/api/auth/sign-in/email")"
[[ $code == 200 ]] || fail "cookie sign-in returned $code"
api() { curl -sS -b "$jar" -H 'Origin: http://localhost:3000' "$@"; }
id="$(api -H 'Content-Type: application/json' -d '{"name":"Smoke Resume","tags":[],"withSampleData":true}' "$url/api/openapi/resumes" | tr -d '"')"
[[ $id =~ ^[A-Za-z0-9_-]+$ ]] || fail "resume create returned: $id"
api -o "$jar.pdf" -w '%{http_code}' "$url/api/openapi/resumes/$id/pdf" > "$jar.code" || fail "PDF export request failed"
[[ "$(< "$jar.code")" == 200 ]] || fail "PDF export returned $(< "$jar.code")"
[[ "$(head -c 5 "$jar.pdf")" == %PDF- ]] || fail "PDF export is not a PDF"
(( $(wc -c < "$jar.pdf") > 5000 )) || fail "PDF export is implausibly small"
rm -f "$jar" "$jar.pdf" "$jar.code"

[[ "$(docker inspect -f '{{.Config.User}}' "$name")" == 65532:65532 ]] || fail "image user is not 65532:65532"
s0=$SECONDS
docker stop "$name" > /dev/null
(( SECONDS - s0 < 8 )) || fail "docker stop took $((SECONDS - s0))s: SIGTERM not handled"
echo "reactive-resume smoke test passed"
