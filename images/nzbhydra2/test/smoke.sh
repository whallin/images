#!/usr/bin/env bash
# NZBHydra2 smoke test (IMAGE_REF): starts the image under --read-only, --cap-drop ALL and a tmpfs /tmp and checks
#   1. as the image's uid 1000:1000 with /config on a named volume (chowned from the image): the UI answers on 5076
#   2. as 99:100 (Unraid's usual owner of LinuxServer volumes) with /config a host directory owned by 99:100:
#      the UI answers and the settings file is written to it
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-nzbhydra2-$$" vol="smoke-nzbhydra2-cfg-$$" dir="$(mktemp -d)"
trap 'docker rm -f "$name" &> /dev/null || :; docker volume rm "$vol" &> /dev/null || :; sudo rm -rf "$dir"' EXIT
fail() {
  docker logs "$name" >&2 || :
  docker inspect -f 'exit={{.State.ExitCode}} oom={{.State.OOMKilled}} err={{.State.Error}}' "$name" >&2 || :
  echo "$1" >&2
  exit 1
}

# serve <uid:gid> <config mount>: starts the image and waits for the UI
serve() {
  local user="$1" mount="$2" ip code=000
  docker rm -f "$name" &> /dev/null || :
  docker run -d --name "$name" --user "$user" --read-only --cap-drop ALL --security-opt no-new-privileges \
    --tmpfs "/tmp:uid=${user%%:*},gid=${user##*:}" -v "$mount:/config" "$ref" > /dev/null
  for _ in $(seq 1 120); do
    [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "container exited as $user"
    ip="$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$name")"
    code="$(curl -s -o /dev/null -w '%{http_code}' "http://$ip:5076/" || :)"
    [[ "$code" =~ ^[23] ]] && return 0
    sleep 1
  done
  fail "UI did not answer as $user (last HTTP $code)"
}

docker volume create "$vol" > /dev/null
serve 1000:1000 "$vol"

sudo chown 99:100 "$dir" && sudo chmod 755 "$dir"
serve 99:100 "$dir"
[[ -f "$dir/nzbhydra.yml" ]] || { sudo ls -la "$dir" >&2; fail "no nzbhydra.yml written to /config as 99:100"; }
# The native image has to trust the system CAs: the startup update check goes to github.com over HTTPS.
sleep 10
if docker logs "$name" 2>&1 | grep -E 'PKIX|SSLHandshake|unable to find valid certification'; then fail "TLS trust failure"; fi
docker logs "$name" 2>&1 | grep -iE 'update|github' | head -5 || :
echo "nzbhydra2 smoke test passed"
