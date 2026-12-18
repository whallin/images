#!/usr/bin/env bash
# ArchiSteamFarm smoke test (IMAGE_REF), under --read-only, --cap-drop ALL, uid 1000, /tmp/.dotnet as a mode=1777 tmpfs:
#   1. with IPC.config binding 0.0.0.0:1242 and an IPCPassword, GET /Api/ASF answers with the version
#   2. the web UI (www/) is served, and a wrong password is refused
#   3. the process stays up (no bots configured, no Steam login) and `docker stop` ends it promptly
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-asf-$$" dir="$(mktemp -d)"
trap 'docker rm -f "$name" &> /dev/null || :; rm -rf "$dir"' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

# World-writable so uid 1000 in the container can write next to the files (ASF.db, bot databases).
chmod 0777 "$dir"
cat > "$dir/ASF.json" <<'JSON'
{ "IPCPassword": "smoke-test-password", "UpdatePeriod": 0, "Headless": true }
JSON
cat > "$dir/IPC.config" <<'JSON'
{ "Kestrel": { "Endpoints": { "HTTP": { "Url": "http://*:1242" } } } }
JSON
chmod 0644 "$dir"/*

docker run -d --name "$name" --read-only --tmpfs /tmp/.dotnet:rw,mode=1777 --cap-drop ALL --security-opt no-new-privileges \
  -v "$dir:/app/config" -p 127.0.0.1::1242 "$ref" > /dev/null
hp="$(docker port "$name" 1242/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"
api="http://127.0.0.1:$hp"
out=""
for _ in $(seq 1 150); do
  out="$(curl -sS --max-time 2 -H 'Authentication: smoke-test-password' "$api/Api/ASF" 2> /dev/null)" && [[ $out == *'"Success":true'* ]] && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "asf exited before IPC came up"
  out=""; sleep 0.3
done
[[ -n $out ]] || fail "IPC did not answer on /Api/ASF"
[[ $out == *'"Version"'* ]] || fail "unexpected /Api/ASF response: $out"
curl -fsS "$api/" | grep -qi '<html' || fail "web UI not served"
code="$(curl -s -o /dev/null -w '%{http_code}' -H 'Authentication: wrong' "$api/Api/ASF")"
[[ $code == 401 || $code == 403 ]] || fail "wrong IPC password answered $code"

s0=$SECONDS
docker stop "$name" > /dev/null
(( SECONDS - s0 < 8 )) || fail "docker stop took $((SECONDS - s0))s: SIGTERM not handled"
echo "archisteamfarm smoke test passed"
