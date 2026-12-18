#!/usr/bin/env bash
# vertd smoke test (IMAGE_REF), under the hardened runtime (--read-only with a tmpfs /app, --cap-drop ALL, uid 65532):
#   1. /api/version answers and the log shows the bundled ffmpeg and ffprobe found
#   2. ffmpeg lists the encoders vertd's CPU path needs (libx264, libx265, libvpx-vp9, libopus, aac) and the
#      VA-API ones (h264_vaapi), and the iHD driver and libva load (ffmpeg's `-init_hw_device vaapi` fails on the missing
#      /dev/dri device, not on a missing library)
#   3. a real CPU conversion works: a generated 1 s test clip is transcoded to webm and mp4 through ffmpeg
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-vertd-$$"
trap 'docker rm -f "$name" &> /dev/null || :' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }
ff() { docker run --rm --read-only --cap-drop ALL --security-opt no-new-privileges --user 65532:65532 --tmpfs /tmp:uid=65532,gid=65532 --entrypoint "$1" "$ref" "${@:2}"; }

docker run -d --name "$name" --read-only --cap-drop ALL --security-opt no-new-privileges --user 65532:65532 \
  --tmpfs /app:uid=65532,gid=65532 -e VERTD_FORCE_GPU=cpu -p 127.0.0.1::24153 "$ref" > /dev/null
hp="$(docker port "$name" 24153/tcp)"; hp="${hp%%$'\n'*}"; url="http://127.0.0.1:${hp##*:}"
for _ in $(seq 1 100); do curl -fs -o /dev/null "$url/api/version" && break; sleep 0.2; done
curl -fsS "$url/api/version" > /dev/null || fail "/api/version not answering"
docker logs "$name" 2>&1 | grep -q 'working w/ ffmpeg' || fail "vertd did not find ffmpeg/ffprobe"

enc="$(ff ffmpeg -hide_banner -encoders)"
for e in libx264 libx265 libvpx-vp9 libopus aac h264_vaapi; do
  grep -qE " $e " <<< "$enc" || fail "encoder $e missing"
done

out="$(ff ffmpeg -hide_banner -init_hw_device vaapi=va:/dev/dri/renderD128 -f lavfi -i nullsrc -frames:v 1 -f null - 2>&1 || :)"
if grep -qiE 'error while loading shared libraries|cannot open shared object' <<< "$out"; then fail "library missing: $out"; fi
out="$(docker run --rm --read-only --entrypoint ffmpeg "$ref" -hide_banner -version)"
grep -q 'enable-vaapi' <<< "$out" || fail "ffmpeg built without vaapi"

for spec in "libvpx-vp9 webm" "libx264 mp4"; do
  set -- $spec
  ff ffmpeg -hide_banner -loglevel error -f lavfi -i testsrc=duration=1:size=320x240:rate=15 -f lavfi -i sine=duration=1 \
    -c:v "$1" -c:a "$([[ $2 == webm ]] && echo libopus || echo aac)" -f "$2" /tmp/o."$2" || fail "$1 conversion failed"
done
echo "vertd smoke test passed"
