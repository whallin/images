#!/usr/bin/env bash
# AIOMetadata smoke test (IMAGE_REF), under --read-only, --cap-drop ALL, uid 65532, addon/data on a tmpfs,
# against a Valkey helper (test/helpers.sh):
#   1. /health/ready reaches 200 (SQLite opens, Redis accepts HSETEX/HTTL, settings load)
#   2. / and /configure serve the client build and /favicon.png the public/ dir
#   3. the image runs as uid 65532 and no native addon (sharp, better-sqlite3, bcrypt, lz4) failed to load
#   4. `docker stop` ends it promptly (SIGTERM handled by the app)
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-aiometadata-t-$$"
env_args=()
# shellcheck source=helpers.sh
source "${0%/*}/helpers.sh"
trap 'docker rm -f "$name" &> /dev/null || :; smoke_down' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

smoke_up
docker run -d --name "$name" --network "$SMOKE_NETWORK" "${env_args[@]}" -e HOST_NAME=http://localhost:3232 -e DATABASE_URI=sqlite://addon/data/db.sqlite --read-only --cap-drop ALL \
  --security-opt no-new-privileges --tmpfs /app/addon/data:uid=65532,gid=65532 -p 127.0.0.1::3232 "$ref" > /dev/null
hp="$(docker port "$name" 3232/tcp)"; hp="${hp%%$'\n'*}"; url="http://127.0.0.1:${hp##*:}"
for _ in $(seq 1 300); do
  curl -fsS -o /dev/null --max-time 3 "$url/health/ready" 2> /dev/null && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "aiometadata stopped before it was ready"
  sleep 0.5
done
curl -fsS "$url/health/ready" | grep -q '"status":"ready"' || fail "/health/ready is not ready"

curl -fsSL "$url/" | grep -qi '<html' || fail "configure UI not served"
curl -fsSL "$url/configure" | grep -qi '<html' || fail "/configure not served"
curl -fsS -D - -o /dev/null "$url/favicon.png" | grep -qi '^content-type: image/png' || fail "public/ not served"
[[ "$(docker inspect -f '{{.Config.User}}' "$name")" == 65532:65532 ]] || fail "image user is not 65532:65532"
docker logs "$name" 2>&1 | grep -qiE "cannot find module|ERR_DLOPEN|invalid ELF" && fail "a native module failed to load"

s0=$SECONDS
docker stop "$name" > /dev/null
(( SECONDS - s0 < 8 )) || fail "docker stop took $((SECONDS - s0))s: SIGTERM not handled"
echo "aiometadata smoke test passed"
