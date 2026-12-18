#!/usr/bin/env bash
# BentoPDF smoke test (IMAGE_REF), under --read-only, --cap-drop ALL and uid 65532. Checks what upstream's
# nginx.conf provides: the cross-origin isolation headers the WASM tools need, the docs CSP, redirects,
# try_files, 404 handling, gzip, ranges, and ROBOTS_NOINDEX.
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-bentopdf-$$"
trap 'docker rm -f "$name" "$name-ni" &> /dev/null || :' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }
run() {   # run <container> [env...]
  local c="$1"; shift
  docker run -d --name "$c" --read-only --cap-drop ALL --security-opt no-new-privileges -p 127.0.0.1::8080 "$@" "$ref" > /dev/null
  hp="$(docker port "$c" 8080/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"
  for _ in $(seq 1 100); do
    curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$hp/" 2> /dev/null && return 0
    sleep 0.3
  done
  fail "bentopdf did not become ready"
}
b() { echo "http://127.0.0.1:$hp$1"; }
hdr() { curl -sS -o /dev/null -D - "$@"; }
need() { grep -qi "$1" <<< "$2" || fail "$3: missing '$1' in: $2"; }

run "$name"
r="$(hdr "$(b /)")"
need '^HTTP/1.1 200' "$r" "GET /"
need '^cross-origin-opener-policy: same-origin' "$r" "COOP"
need '^cross-origin-embedder-policy: credentialless' "$r" "COEP"
need "^content-security-policy: default-src 'self'" "$r" "CSP"
need '^content-type: text/html' "$r" "type"
r="$(hdr -H 'Accept-Encoding: gzip' "$(b /)")"
need '^content-encoding: gzip' "$r" "gzip"
curl -fsS --compressed "$(b /)" | grep -qi '<html' || fail "gzip body"

r="$(hdr "$(b /index.html)")"; need '^HTTP/1.1 301' "$r" "/index.html"; need '^location: /' "$r" "/index.html target"
r="$(hdr "$(b /en/)")"; need '^HTTP/1.1 301' "$r" "/en/"
r="$(hdr "$(b /tools/merge-pdf)")"; need '^location: /merge-pdf' "$r" "/tools/ redirect"
r="$(hdr "$(b /docs/index.html)")"; need '^HTTP/1.1 301' "$r" "docs index"
r="$(hdr "$(b /nothing-here-xyz)")"; need '^HTTP/1.1 404' "$r" "404"
r="$(hdr "$(b /src/pages/x.html)")"; need '^HTTP/1.1 301' "$r" "src/pages redirect"
r="$(hdr "$(b /x/src/pages/y)")"; need '^HTTP/1.1 404' "$r" "src/pages 404"
[[ "$(curl -s "$(b /nothing-here-xyz)")" == *'<html'* ]] || fail "404 page body"
r="$(hdr "$(b /../../etc/passwd)")"; need '^HTTP/1.1 \(404\|400\|301\)' "$r" "traversal"
r="$(hdr -X POST "$(b /)")"; need '^HTTP/1.1 405' "$r" "POST"

# the docs have their own CSP and fall back to the docs index
r="$(hdr "$(b /docs/)")"; need '^HTTP/1.1 301' "$r" "/docs/ slash"
r="$(hdr "$(b /docs)")"; need '^HTTP/1.1 200' "$r" "/docs"; need "script-src 'self' 'sha256-" "$r" "docs CSP"
r="$(hdr "$(b /docs/no-such-page)")"; need '^HTTP/1.1 200' "$r" "docs fallback"

# a JS asset from the page: long cache, cross-origin isolation headers, and a byte range
asset="$(curl -fsS "$(b /)" | grep -o 'src="/assets/[^"]*\.js"' | head -1 | sed 's/^src="//;s/"$//')"
[[ -n $asset ]] || asset="$(curl -fsS "$(b /)" | grep -o '/assets/[^"]*\.js' | head -1)"
[[ -n $asset ]] || fail "no /assets js found in the index page"
r="$(hdr "$(b "$asset")")"; need '^cache-control: max-age=31536000' "$r" "asset cache"; need '^cross-origin-opener-policy' "$r" "asset COOP"
need '^content-type: \(application\|text\)/javascript' "$r" "js type"
[[ "$(curl -s -r 0-9 "$(b "$asset")" | wc -c)" == 10 ]] || fail "range request"
r="$(hdr -H 'Accept-Encoding: gzip' "$(b "$asset")")"; need '^content-encoding: gzip' "$r" "js gzip"
etag="$(grep -i '^etag:' <<< "$r" | cut -d' ' -f2- | tr -d '\r')"
r="$(hdr -H "If-None-Match: $etag" -H 'Accept-Encoding: gzip' "$(b "$asset")")"; need '^HTTP/1.1 304' "$r" "conditional"
r="$(hdr "$(b /sw.js)")"; if grep -q '^HTTP/1.1 200' <<< "$r"; then need '^cache-control: no-cache' "$r" "sw.js epoch"; fi

# robots: not set by default, set with ROBOTS_NOINDEX=true
r="$(hdr "$(b /)")"; ! grep -qi '^x-robots-tag' <<< "$r" || fail "x-robots-tag set by default"
run "$name-ni" -e ROBOTS_NOINDEX=true
r="$(hdr "$(b /)")"; need '^x-robots-tag: noindex' "$r" "ROBOTS_NOINDEX"

echo "bentopdf smoke test passed"
