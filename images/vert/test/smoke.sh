#!/usr/bin/env bash
# VERT smoke test (IMAGE_REF), under the hardened runtime (--read-only, --cap-drop ALL, uid 65532):
#   1. / serves the app shell, with upstream's security headers
#   2. an unknown route falls back to index.html with 200 (SPA, as nginx try_files)
#   3. a hashed /_app/immutable asset is served with the right type and immutable caching
#   4. a bundled .wasm file is served as application/wasm
#   5. a non-GET method is refused and the process runs as the non-root uid
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-vert-$$"
trap 'docker rm -f "$name" &> /dev/null || :' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

docker run -d --name "$name" --read-only --cap-drop ALL --security-opt no-new-privileges \
  --user 65532:65532 -p 127.0.0.1::8080 "$ref" > /dev/null
hp="$(docker port "$name" 8080/tcp)"; hp="${hp%%$'\n'*}"; url="http://127.0.0.1:${hp##*:}"
for _ in $(seq 1 50); do curl -fs -o /dev/null "$url/" && break; sleep 0.2; done

hdr="$(curl -fsS -D - -o /tmp/vert-smoke-$$.html "$url/")"
trap 'rm -f /tmp/vert-smoke-$$.html; docker rm -f "$name" &> /dev/null || :' EXIT
grep -qi '^content-type: text/html' <<< "$hdr" || fail "/ is not text/html: $hdr"
grep -qi '^x-content-type-options: nosniff' <<< "$hdr" || fail "missing security headers"
grep -qi '^x-frame-options: SAMEORIGIN' <<< "$hdr" || fail "missing X-Frame-Options"
grep -q '/_app/' /tmp/vert-smoke-$$.html || fail "index.html does not reference /_app/ assets"

code="$(curl -s -o /dev/null -w '%{http_code}' "$url/convert/some/spa/route")"
[[ $code == 200 ]] || fail "SPA fallback returned $code"

asset="$(grep -oE '/_app/immutable/[A-Za-z0-9_./-]+\.js' /tmp/vert-smoke-$$.html | head -1)"
[[ -n $asset ]] || fail "no /_app/immutable js asset referenced"
hdr="$(curl -fsS -D - -o /dev/null "$url$asset")"
grep -qi '^content-type: text/javascript' <<< "$hdr" || fail "$asset has wrong type: $hdr"
grep -qi '^cache-control: .*immutable' <<< "$hdr" || fail "$asset is not immutable-cached"

# Any .wasm in the build; the converters ship several. Find one through the container's own files.
wasm="$(docker export "$name" | tar -t 2> /dev/null | grep -m1 '^srv/www/.*\.wasm$' || :)"
[[ -n $wasm ]] || fail "no .wasm file in the image"
hdr="$(curl -fsS -D - -o /dev/null "$url/${wasm#srv/www/}")"
grep -qi '^content-type: application/wasm' <<< "$hdr" || fail "$wasm has wrong type: $hdr"

code="$(curl -s -o /dev/null -w '%{http_code}' -X POST "$url/")"
[[ $code == 405 ]] || fail "POST returned $code"
echo "vert smoke test passed"
