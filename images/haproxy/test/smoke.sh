#!/usr/bin/env bash
# HAProxy smoke test (IMAGE_REF): starts the image as uid 99 with --read-only and --cap-drop ALL and checks
#   1. build features: `haproxy -vv` reports OpenSSL, PCRE2 JIT and the Prometheus exporter
#   2. the bundled config answers on :8080 and a mounted config (stats-less, with the Prometheus exporter)
#      replaces it
#   3. a config change is picked up by SIGUSR2 to the -W master (`docker kill -s USR2`, no restart: same
#      container, same start time), and an invalid config on reload keeps the old workers serving
#   4. SIGUSR1 (STOPSIGNAL) stops it gracefully with exit code 0
#   5. as in production (unprivileged ports restricted as on the host network, --cap-drop ALL --cap-add NET_BIND_SERVICE, no-new-privileges, uid 99),
#      haproxy-bind serves TLS on :443 from a mounted cert directory; plain haproxy cannot bind it
set -euo pipefail

docker() { timeout 60 docker "$@"; }   # a hung daemon call fails the test instead of the job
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

echo "== 1. bundled" >&2
# 1. bundled config, hardened runtime
docker run -d --name "$name" --user 99:99 --read-only --cap-drop ALL --security-opt no-new-privileges \
  -p 127.0.0.1::8080 "$ref" > /dev/null
hp="$(docker port "$name" 8080/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"
wait_for / ok
docker rm -f "$name" > /dev/null

echo "== 2. mounted" >&2
# 2. mounted config
cfg one
docker run -d --name "$name" --user 99:99 --read-only --cap-drop ALL --security-opt no-new-privileges \
  -v "$dir/haproxy.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro" -p 127.0.0.1::8080 "$ref" > /dev/null
hp="$(docker port "$name" 8080/tcp)"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"
wait_for / one
[[ "$(get /metrics)" == *haproxy_process_start_time_seconds* ]] || fail "no Prometheus metrics"
started="$(docker inspect -f '{{.State.StartedAt}}' "$name")"

echo "== 3. reload" >&2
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

echo "== 4. graceful" >&2
# 4. graceful stop through STOPSIGNAL
docker stop -t 20 "$name" > /dev/null
[[ "$(docker inspect -f '{{.State.ExitCode}}' "$name")" == 0 ]] || fail "unclean exit on stop"
d() { timeout 40 docker "$@"; }   # a hung daemon call fails the test instead of the job
echo "== 5. privileged" >&2
# 5. privileged port as uid 99 with unprivileged ports restricted (the host-network default), certificates from a directory (crt <dir>)
mkdir "$dir/certs"
timeout 60 openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=smoke.test -addext subjectAltName=DNS:smoke.test \
  -keyout "$dir/certs/smoke.pem" -out "$dir/cert.crt" 2> /dev/null
cat "$dir/cert.crt" >> "$dir/certs/smoke.pem"
chmod 755 "$dir/certs"; chmod 644 "$dir/certs/smoke.pem"
cat > "$dir/haproxy.cfg" << EOF
global
    log stdout format raw local0
defaults
    mode http
    timeout connect 5s
    timeout client 30s
    timeout server 30s
frontend tls
    bind :443 ssl crt /usr/local/etc/haproxy/certs/ strict-sni
    http-request return status 200 content-type text/plain string secure
EOF
chmod 644 "$dir/haproxy.cfg"
run443() {   # run443 <entrypoint>
  d run -d --name "$name" --sysctl net.ipv4.ip_unprivileged_port_start=1024 -p 127.0.0.1::443 --user 99:99 --read-only --cap-drop ALL --cap-add NET_BIND_SERVICE \
    --security-opt no-new-privileges --entrypoint "$1" -v "$dir/haproxy.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro" \
    -v "$dir/certs:/usr/local/etc/haproxy/certs:ro" "$ref" -W -db -f /usr/local/etc/haproxy/haproxy.cfg > /dev/null
}
tls() {
  local p; p="$(d port "$name" 443/tcp 2> /dev/null)" || return 0; p="${p%%$'\n'*}"; p="${p##*:}"
  timeout 10 curl -fsS --max-time 2 --cacert "$dir/cert.crt" --resolve "smoke.test:$p:127.0.0.1" "https://smoke.test:$p/" 2> /dev/null || :
}
d rm -f "$name" > /dev/null
run443 /usr/local/sbin/haproxy-bind
for _ in $(seq 1 100); do [[ "$(tls)" == secure ]] && break; sleep 0.2; done
[[ "$(tls)" == secure ]] || fail "haproxy-bind did not serve TLS on :443 as uid 99"
d rm -f "$name" > /dev/null
echo "== plain haproxy on :443" >&2
run443 /usr/local/sbin/haproxy
sleep 2
[[ "$(d inspect -f '{{.State.Running}}' "$name")" == false ]] || fail "plain haproxy bound :443 without the file capability"
echo "haproxy smoke test passed"
