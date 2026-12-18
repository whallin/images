#!/usr/bin/env bash
# Actual Budget smoke test (IMAGE_REF), under --read-only, --cap-drop ALL, uid 65532, /data on a named
# volume (chowned from the image):
#   1. GET /health is UP and / serves the web client
#   2. POST /account/bootstrap sets a password (argon2 and better-sqlite3 load and write /data)
#   3. after a restart the server is still bootstrapped, and `docker stop` ends it promptly (SIGTERM)
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-actual-$$" vol="smoke-actual-data-$$"
trap 'docker rm -f "$name" &> /dev/null || :; docker volume rm "$vol" &> /dev/null || :' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }
up() {
  docker run -d --name "$name" --read-only --cap-drop ALL --security-opt no-new-privileges \
    -v "$vol:/data" -p 127.0.0.1::5006 "$ref" > /dev/null
  hp="$(docker port "$name" 5006/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"
  for _ in $(seq 1 100); do
    curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$hp/health" 2> /dev/null && return 0
    sleep 0.3
  done
  fail "actual did not become healthy"
}

up
[[ "$(curl -fsS "http://127.0.0.1:$hp/health")" == *'"UP"'* ]] || fail "health is not UP"
curl -fsS "http://127.0.0.1:$hp/" | grep -qi '<html' || fail "web client not served"
[[ "$(curl -fsS "http://127.0.0.1:$hp/account/needs-bootstrap")" == *'"bootstrapped":false'* ]] || fail "unexpectedly bootstrapped"
curl -fsS -X POST -H 'Content-Type: application/json' -d '{"password":"smoke-test-password"}' \
  "http://127.0.0.1:$hp/account/bootstrap" | grep -q '"status":"ok"' || fail "bootstrap failed"

s0=$SECONDS
docker stop "$name" > /dev/null
(( SECONDS - s0 < 8 )) || fail "docker stop took ${SECONDS}s: SIGTERM not handled"
docker rm "$name" > /dev/null
up
[[ "$(curl -fsS "http://127.0.0.1:$hp/account/needs-bootstrap")" == *'"bootstrapped":true'* ]] || fail "bootstrap did not persist in /data"
echo "actual smoke test passed"
