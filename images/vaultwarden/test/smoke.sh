#!/usr/bin/env bash
# Vaultwarden smoke test (IMAGE_REF): starts the image as uid 1000 with --read-only, --cap-drop ALL
# and a fresh named volume (chowned from the image) on /data, then checks
#   1. /alive answers and /api/config reports the web vault is served
#   2. the container comes back after a restart on the same volume
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-vw-$$" vol="smoke-vw-data-$$"
trap 'docker rm -f "$name" &> /dev/null || :; docker volume rm "$vol" &> /dev/null || :' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

docker volume create "$vol" > /dev/null
run() {
  docker run -d --name "$name" --user 1000:1000 --read-only --cap-drop ALL \
    --security-opt no-new-privileges -v "$vol:/data" "$ref" > /dev/null
}
# The image has no curl or shell: probe the container's bridge address from the runner.
get() { curl -fsS --max-time 3 "http://$(docker inspect -f '{{.NetworkSettings.IPAddress}}' "$name"):8080$1"; }
wait_alive() {
  for _ in $(seq 1 150); do
    get /alive &> /dev/null && return 0
    sleep 0.2
  done
  fail "vaultwarden did not answer /alive"
}

run
wait_alive
# Into variables: grep -q closing the pipe early would fail curl under pipefail.
cfg="$(get /api/config)"
[[ $cfg == *'"version"'* ]] || fail "/api/config has no version"
page="$(get /)"
[[ ${page,,} == *'<html'* ]] || fail "web vault not served"
docker restart "$name" > /dev/null
wait_alive
echo "vaultwarden smoke ok"
