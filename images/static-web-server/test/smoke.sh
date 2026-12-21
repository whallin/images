#!/usr/bin/env bash
# static-web-server smoke test (IMAGE_REF), under the hardened runtime (--read-only, --cap-drop ALL, UID 65532),
# serving a read-only /public:
#   1. assets are 200 with the right Content-Type, the week-long Cache-Control, CORS * and nosniff, uncompressed
#   2. a missing file, a directory, a dotfile and a missing path are 404, a symlink 403, with `no-cache` and without a listing
#   3. POST is 405
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
dir="$(mktemp -d)"; name="smoke-sws-test"
trap 'docker rm -f "$name" &> /dev/null || :; rm -rf "$dir"' EXIT
mkdir -p "$dir/brand" "$dir/fonts"
echo '<svg xmlns="http://www.w3.org/2000/svg"/>' > "$dir/brand/a.svg"
echo 'body{margin:0}' > "$dir/brand/s.css"
printf 'wOF2' > "$dir/fonts/f.woff2"
printf '\x89PNG' > "$dir/brand/p.png"
echo secret > "$dir/.hidden"
ln -s brand/a.svg "$dir/link.svg"
chmod -R a+rX "$dir"

docker run -d --name "$name" --read-only --cap-drop ALL --security-opt no-new-privileges --user 65532:65532 \
  -v "$dir:/public:ro" -p 127.0.0.1::8080 "$ref" > /dev/null
hp="$(docker port "$name" 8080/tcp | head -n1)"
for _ in $(seq 1 50); do curl -fs "http://$hp/health" > /dev/null && break; sleep 0.2; done

fail() { echo "$*" >&2; docker logs "$name" >&2 || :; exit 1; }
# check <path> <status> [header-regex ...]: every regex must match the (lowercased) response headers.
check() {
  local path="$1" want="$2" hdrs; shift 2
  hdrs="$(curl -si -H 'Accept-Encoding: gzip, br' "http://$hp$path" | tr -d '\r' | tr 'A-Z' 'a-z')"
  [[ "$(head -n1 <<< "$hdrs")" == *" $want "* ]] || fail "$path: want $want, got $(head -n1 <<< "$hdrs")"
  local re; for re in "$@"; do grep -Eq "$re" <<< "$hdrs" || fail "$path: header /$re/ missing in: $hdrs"; done
  if grep -q '^content-encoding:' <<< "$hdrs"; then fail "$path: compressed"; fi
}
cache='^cache-control: public, max-age=604800, stale-while-revalidate=86400$'
cors='^access-control-allow-origin: \*$' nosniff='^x-content-type-options: nosniff$'

check /brand/a.svg 200 '^content-type: image/svg\+xml$' "$cache" "$cors" "$nosniff"
check /fonts/f.woff2 200 '^content-type: font/woff2$' "$cache" "$cors" "$nosniff"
check /brand/p.png 200 '^content-type: image/png$' "$cache" "$cors" "$nosniff"
check /brand/s.css 200 '^content-type: text/css; charset=utf-8$' "$cache" "$cors" "$nosniff"
for p in /brand/missing.svg /brand/ /.hidden /; do
  check "$p" 404 '^cache-control: no-cache$' "$nosniff"
done
check /link.svg 403 "^cache-control: no-cache$"
[[ "$(curl -s "http://$hp/brand/")" != *a.svg* ]] || fail "directory listing served"
[[ "$(curl -s -o /dev/null -w '%{http_code}' -X POST "http://$hp/brand/a.svg")" == 405 ]] || fail "POST not 405"
echo "static-web-server smoke ok"
