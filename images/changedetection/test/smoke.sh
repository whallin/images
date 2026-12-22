#!/usr/bin/env bash
# changedetection.io smoke test (IMAGE_REF): starts the image under --read-only, --cap-drop ALL and a tmpfs /tmp
# and checks
#   1. as the image's uid 1000:1000 with /datastore on a named volume: the UI answers on 5000 and /settings renders
#   2. as 99:100 (Unraid's usual owner) with /datastore a host directory owned by 99:100: the UI answers and
#      the datastore is written (url-watches.json)
#   3. litellm, openai, selenium, trio and the rest of the trim are absent, and the app and requests fetcher import
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-changedetection-$$" vol="smoke-changedetection-ds-$$" dir="$(mktemp -d)"
trap 'docker rm -f "$name" &> /dev/null || :; docker volume rm "$vol" &> /dev/null || :; sudo rm -rf "$dir"' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

# serve <uid:gid> <datastore mount>: starts the image and waits for the UI; sets $ip
serve() {
  local user="$1" mount="$2" code=000
  docker rm -f "$name" &> /dev/null || :
  docker run -d --name "$name" --user "$user" --read-only --cap-drop ALL --security-opt no-new-privileges \
    --tmpfs "/tmp:uid=${user%%:*},gid=${user##*:}" -v "$mount:/datastore" "$ref" > /dev/null
  for _ in $(seq 1 90); do
    [[ "$(docker inspect -f '{{.State.Running}}' "$name")" == true ]] || fail "container exited as $user"
    ip="$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$name")"
    code="$(curl -s -o /dev/null -w '%{http_code}' "http://$ip:5000/" || :)"
    [[ "$code" =~ ^[23] ]] && return 0
    sleep 1
  done
  fail "UI did not answer as $user (last HTTP $code)"
}

ip=
docker volume create "$vol" > /dev/null
serve 1000:1000 "$vol"
[[ "$(curl -s -o /dev/null -w '%{http_code}' "http://$ip:5000/settings")" =~ ^[23] ]] || fail "settings page failed"

sudo chown 99:100 "$dir" && sudo chmod 755 "$dir"
serve 99:100 "$dir"
sleep 3
[[ -n "$(sudo ls -A "$dir")" ]] || { sudo ls -la "$dir" >&2; fail "nothing written to /datastore as 99:100"; }

docker run --rm --entrypoint /opt/venv/bin/python3 "$ref" -c '
import importlib.util as u
gone = [m for m in ("litellm", "openai", "tiktoken", "tokenizers", "huggingface_hub", "hf_xet", "selenium", "trio") if u.find_spec(m)]
assert not gone, gone
import changedetectionio.flask_app, changedetectionio.content_fetchers.requests' || fail "trimmed packages present or app import failed"
echo "changedetection smoke test passed"
