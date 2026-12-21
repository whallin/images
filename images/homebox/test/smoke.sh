#!/usr/bin/env bash
# Homebox smoke test (IMAGE_REF): starts the image under --read-only, --cap-drop ALL and a fresh named volume
# (owned from the image) on /data, with a tmpfs /tmp, then checks
#   1. /api/v1/status answers, the web UI is served, and a user can register and log in
#   2. HBOX_OPTIONS_ALLOW_REGISTRATION=false refuses a new registration but keeps the existing user's login
#   3. the account and database survive a restart on the same volume
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-homebox-$$" vol="smoke-homebox-data-$$"
trap 'docker rm -f "$name" &> /dev/null || :; docker volume rm "$vol" &> /dev/null || :' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

docker volume create "$vol" > /dev/null
up() {
  docker rm -f "$name" &> /dev/null || :
  docker run -d --name "$name" --read-only --cap-drop ALL --security-opt no-new-privileges \
    --tmpfs /tmp -e HBOX_AUTH_API_KEY_PEPPER=smoke-test-api-key-pepper-0123456789abcdef "$@" -v "$vol:/data" -p 127.0.0.1::7745 "$ref" > /dev/null
  hp="$(docker port "$name" 7745/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"
  for _ in $(seq 1 200); do
    curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$hp/api/v1/status" 2> /dev/null && return 0
    [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "homebox exited before it was ready"
    sleep 0.3
  done
  fail "homebox did not become ready"
}
post() { curl -s -o /dev/null -w '%{http_code}' --max-time 5 -H 'Content-Type: application/json' -d "$2" "http://127.0.0.1:$hp$1"; }
user='{"name":"smoke","email":"smoke@example.com","password":"smoke-test-password-1"}'
login='{"username":"smoke@example.com","password":"smoke-test-password-1"}'

up
page="$(curl -fsSL --max-time 5 "http://127.0.0.1:$hp/")"
[[ ${page,,} == *'<html'* ]] || fail "web UI not served"
[[ "$(post /api/v1/users/register "$user")" == 204 ]] || fail "registration failed"
[[ "$(post /api/v1/users/login "$login")" == 200 ]] || fail "login failed"

up -e HBOX_OPTIONS_ALLOW_REGISTRATION=false
[[ "$(post /api/v1/users/register '{"name":"two","email":"two@example.com","password":"smoke-test-password-2"}')" == 403 ]] ||
  fail "registration is not refused"
[[ "$(post /api/v1/users/login "$login")" == 200 ]] || fail "login failed after restart"
echo "homebox smoke ok"
