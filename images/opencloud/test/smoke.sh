#!/usr/bin/env bash
# OpenCloud smoke test (IMAGE_REF), under --read-only, --cap-drop ALL and uid 65532 with fresh volumes:
#   1. `init` writes the config non-interactively with the given admin password
#   2. `server` answers /status.php and publishes its OIDC discovery document for OC_URL
#   3. the web UI is served
#   4. `docker stop` ends the container promptly (SIGTERM)
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-oc-$$" cfg="smoke-oc-cfg-$$" data="smoke-oc-data-$$"
trap 'docker rm -f "$name" &> /dev/null || :; docker volume rm "$cfg" "$data" &> /dev/null || :' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }
hard=(--read-only --cap-drop ALL --security-opt no-new-privileges --user 65532:65532 --tmpfs /tmp)

docker volume create "$cfg" > /dev/null
docker volume create "$data" > /dev/null
docker run --rm "${hard[@]}" -v "$cfg:/etc/opencloud" -v "$data:/var/lib/opencloud" \
  "$ref" init --insecure no --admin-password smoke-test-password-1 > /dev/null

docker run -d --name "$name" "${hard[@]}" -v "$cfg:/etc/opencloud" -v "$data:/var/lib/opencloud" \
  -e OC_URL=https://cloud.example.test -p 127.0.0.1::9200 "$ref" > /dev/null
hp="$(docker port "$name" 9200/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"

for _ in $(seq 1 240); do
  curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$hp/status.php" 2> /dev/null && break
  [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "opencloud stopped before it was ready"
  sleep 0.5
done
status="$(curl -fsS --max-time 5 "http://127.0.0.1:$hp/status.php")"
[[ $status == *'"installed": true'* && $status == *'"productversion"'* ]] || fail "status.php unexpected: $status"
oidc="$(curl -fsS --max-time 5 "http://127.0.0.1:$hp/.well-known/openid-configuration")"
[[ $oidc == *'"issuer": "https://cloud.example.test"'* ]] || fail "OIDC issuer does not follow OC_URL"
page="$(curl -fsS --max-time 5 "http://127.0.0.1:$hp/")"
[[ ${page,,} == *'<html'* ]] || fail "web UI not served"

s0=$SECONDS
docker stop "$name" > /dev/null
(( SECONDS - s0 < 20 )) || fail "docker stop took $((SECONDS - s0))s: SIGTERM not handled"
echo "opencloud smoke test passed"
