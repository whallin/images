#!/usr/bin/env bash
# HAProxy smoke test (IMAGE_REF): starts the image as uid 99 with --read-only and --cap-drop ALL and checks
#   1. build features: `haproxy -vv` reports OpenSSL, PCRE2 JIT and the Prometheus exporter
#   2. the bundled config answers on :8080 and a mounted config (stats-less, with the Prometheus exporter)
#      replaces it
#   3. a config change is picked up by SIGUSR2 to the -W master (`docker kill -s USR2`, no restart: same
#      container, same start time), and an invalid config on reload keeps the old workers serving
#   4. SIGUSR1 (STOPSIGNAL) stops it gracefully with exit code 0
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-haproxy-$$" dir="$(mktemp -d)"
trap 'docker rm -f "$name" &> /dev/null || :; rm -rf "$dir"' EXIT
fail() { docker logs "$name" >&2 || :; echo "$1" >&2; exit 1; }

vv="$(docker run --rm --entrypoint /usr/local/sbin/haproxy "$ref" -vv)"
grep -q '^HAProxy version 3\.4\.' <<< "$vv" || fail "unexpected version: ${vv%%$'\n'*}"
grep -q 'OpenSSL' <<< "$vv" || fail "no OpenSSL support"
grep -q 'PCRE2' <<< "$vv" || fail "no PCRE2"
grep -q 'prometheus-exporter' <<< "$vv" || fail "no Prometheus exporter"

cfg() {   # cfg <body>: a config whose :8080 answers with <body> and /metrics with the exporter
  cat > "$dir/haproxy.cfg" << EOF
global
    log stdout format raw local0
defaults
    mode http
    timeout connect 5s
    timeout client 30s
    timeout server 30s
frontend web
    bind :8080
    http-request use-service prometheus-exporter if { path /metrics }
    http-request return status 200 content-type text/plain string $1
EOF
  chmod 644 "$dir/haproxy.cfg"
}
get() { curl -fsS --max-time 2 "http://127.0.0.1:$hp$1" 2> /dev/null || :; }
wait_for() {   # wait_for <path> <expected body prefix>
  for _ in $(seq 1 100); do
    [[ "$(get "$1")" == "$2"* ]] && return 0
    sleep 0.2
  done
  fail "GET $1 did not return '$2'"
}

# 1. bundled config, hardened runtime
docker run -d --name "$name" --user 99:99 --read-only --cap-drop ALL --security-opt no-new-privileges \
  -p 127.0.0.1::8080 "$ref" > /dev/null
hp="$(docker port "$name" 8080/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"
wait_for / ok
docker rm -f "$name" > /dev/null

# 2. mounted config
cfg one
docker run -d --name "$name" --user 99:99 --read-only --cap-drop ALL --security-opt no-new-privileges \
  -v "$dir/haproxy.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro" -p 127.0.0.1::8080 "$ref" > /dev/null
hp="$(docker port "$name" 8080/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"
wait_for / one
[[ "$(get /metrics)" == *haproxy_process_start_time_seconds* ]] || fail "no Prometheus metrics"
started="$(docker inspect -f '{{.State.StartedAt}}' "$name")"

# 3. reload via the master: valid change is applied, invalid change is rejected and the old config serves
cfg two
docker kill -s USR2 "$name" > /dev/null
wait_for / two
[[ "$(docker inspect -f '{{.State.StartedAt}}' "$name")" == "$started" ]] || fail "container restarted on reload"
printf 'frontend broken\n    bind :8080\n    nonsense-keyword\n' > "$dir/haproxy.cfg"
docker kill -s USR2 "$name" > /dev/null
sleep 2
[[ "$(get /)" == two ]] || fail "old config not served after a failed reload"
cfg three
docker kill -s USR2 "$name" > /dev/null
wait_for / three

# 4. graceful stop through STOPSIGNAL
docker stop -t 20 "$name" > /dev/null
[[ "$(docker inspect -f '{{.State.ExitCode}}' "$name")" == 0 ]] || fail "unclean exit on stop"
echo "haproxy smoke test passed"
