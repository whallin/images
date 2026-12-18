#!/usr/bin/env bash
# Smoke test and measurement gate for a built image.
#   smoke.sh <name> <image-ref>
# 1. Runs images/<name>/test/smoke.sh with IMAGE_REF set when it exists. Then, unless the test is all
#    there is (no smoke.port, smoke.settle or smoke.oneshot), starts the image with image.yml's
#    `smoke` settings and waits for HTTP 2xx/3xx on smoke.path (without smoke.port: the container must
#    keep running smoke.settle seconds, or exit 0 with smoke.oneshot).
#    An image that needs helper containers (a database, a cache) adds images/<name>/test/helpers.sh with
#    smoke_up (starts them on a Docker network and sets SMOKE_NETWORK, and may append to env_args) and
#    smoke_down (removes them). The image and the compare image each run against fresh helpers.
# 2. Measures size, seconds to ready and idle memory, for the image and for image.yml's `compare`
#    image started the same way, into the job summary. Fails when the image is better on none of
#    the three, unless `gate: report`. `compare-port: none` starts the compare image without an HTTP
#    probe (it must keep running smoke.settle seconds) and leaves out its ready time.
#    Every docker call is bounded by `timeout`, so a hung daemon call fails the step instead of
#    holding the job until the runner is cancelled.
set -euo pipefail
cd "${0%/*}/.."

name="${1:?image name}" ref="${2:?image reference}"
vars=$(yq -o=shell '{"img": .}' "images/$name/image.yml") # an assignment, so a parse error stops the script
eval "$vars"

# A hung daemon call must fail, not block: every docker call below gets DOCKER_TIMEOUT seconds
# (the pull and `docker wait` are given longer explicitly).
DOCKER_TIMEOUT="${DOCKER_TIMEOUT:-120}"
docker() { timeout "$DOCKER_TIMEOUT" docker "$@"; }

summary="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
compare="${img_compare:-}"; compare="${compare//\{version\}/${img_version:-}}"
port="${img_smoke_port:-}" path="${img_smoke_path:-/}"
timeout="${img_smoke_timeout:-90}" settle="${img_smoke_settle:-10}" oneshot="${img_smoke_oneshot:-false}"

env_args=()
for v in ${!img_smoke_env_*}; do env_args+=(-e "${v#img_smoke_env_}=${!v}"); done
run_args=()
for v in ${!img_smoke_args_*}; do run_args+=("${!v}"); done

# The summary is not readable through the API, so the measurements are echoed into the job log too.
mark=0; [[ -f $summary ]] && mark="$(stat -c %s "$summary")"
helpers="images/$name/test/helpers.sh" net=()
if [[ -f $helpers ]]; then
  # shellcheck disable=SC1090
  source "$helpers"
  declare -F smoke_up > /dev/null && declare -F smoke_down > /dev/null || { echo "$helpers needs smoke_up and smoke_down" >&2; exit 1; }
fi
helpers_up() { [[ -f $helpers ]] && { smoke_up; net=(--network "$SMOKE_NETWORK"); } || :; }
helpers_down() { [[ -f $helpers ]] && smoke_down || :; }
cleanup() {
  helpers_down &> /dev/null || :
  docker rm -f "smoke-$name" "smoke-$name-up" &> /dev/null || :
  [[ -f $summary ]] && { echo "::group::measurements $name"; tail -c +$((mark + 1)) "$summary"; echo "::endgroup::"; }
  return 0
}
trap cleanup EXIT

# Microseconds since the epoch, without a fork.
now() { local t="${EPOCHREALTIME/[.,]/}"; echo "$t"; }
secs() { printf '%d.%02d' $(($1 / 1000000)) $(($1 % 1000000 / 10000)); }   # µs → s.cc

size_kb() { local b; b="$(docker image inspect "$1" --format '{{.Size}}')"; echo $((b / 1024)); }
mem_kb() {   # "12.5MiB / 15.6GiB" → KiB
  local u n i f
  u="$(docker stats --no-stream --format '{{.MemUsage}}' "$1")"; u="${u%% *}"
  n="${u%%[A-Za-z]*}"; i="${n%%.*}"; f="${n#"$i"}"; f="${f#.}000"; f="${f:0:3}"
  case "${u#"$n"}" in
    GiB) echo $(((10#$i * 1000 + 10#$f) * 1048576 / 1000)) ;;
    MiB) echo $(((10#$i * 1000 + 10#$f) * 1024 / 1000)) ;;
    KiB) echo $((10#$i)) ;;
    *) echo 0 ;;
  esac
}
kb() { printf '%d.%d' $(($1 / 1024)) $(($1 % 1024 * 10 / 1024)); }   # KiB → MiB.d

# start <container> <image> [port]: starts it, waits until ready, sets $ready (µs). An empty port
# (as opposed to none given) skips the probe: the container must keep running smoke.settle seconds.
start() {
  local c="$1" img="$2" p="${3-$port}" t0 hp
  local args=(-d --name "$c" "${net[@]}" "${env_args[@]}")
  [[ -n $p ]] && args+=(-p "127.0.0.1::$p")
  t0="$(now)"
  docker run "${args[@]}" "$img" "${run_args[@]}" > /dev/null
  if [[ $oneshot == true ]]; then
    [[ "$(timeout $((timeout + 30)) docker wait "$c")" == 0 ]] || { docker logs "$c" >&2; echo "$img exited non-zero" >&2; return 1; }
  elif [[ -n $p ]]; then
    hp="$(docker port "$c" "$p/tcp")"; hp="${hp%%$'\n'*}"; hp="${hp##*:}"
    until curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$hp$path" 2> /dev/null; do
      if [[ "$(docker inspect -f '{{.State.Running}}' "$c")" != true ]]; then
        docker logs "$c" >&2; echo "$img stopped before it was ready" >&2; return 1
      fi
      if (( $(now) - t0 > timeout * 1000000 )); then
        docker logs "$c" >&2; echo "$img not ready on :$p$path after ${timeout}s" >&2; return 1
      fi
      sleep 0.1
    done
  else
    sleep "$settle"
    [[ "$(docker inspect -f '{{.State.Running}}' "$c")" == true ]] || {
      docker logs "$c" >&2; echo "$img stopped within ${settle}s" >&2; return 1; }
  fi
  ready=$(( $(now) - t0 ))
}

# A custom test runs first. The generic start, measurement and gate follow when image.yml says how
# to start the image on its own (smoke.port, smoke.settle or smoke.oneshot); images that need helper
# containers leave those out and are checked by their test alone.
if [[ -x images/$name/test/smoke.sh ]]; then
  IMAGE_REF="$ref" "images/$name/test/smoke.sh"
  echo "### $name: custom smoke test passed" >> "$summary"
  [[ -n $port || -n ${img_smoke_settle:-} || $oneshot == true ]] || exit 0
fi

helpers_up
start "smoke-$name" "$ref"; our_ready=$ready
our_mem=""; [[ $oneshot == true ]] || { sleep 5; our_mem="$(mem_kb "smoke-$name")"; }
our_size="$(size_kb "$ref")"

row() { echo "| $1 | \`$2\` | $(kb "$3") | ${4:+$(secs "$4")} | ${5:+$(kb "$5")} |"; }
{
  echo "### $name"
  echo
  echo "| | Image | Size (MiB) | Ready (s) | Idle memory (MiB) |"
  echo "| --- | --- | ---: | ---: | ---: |"
  row ours "$ref" "$our_size" "$our_ready" "$our_mem"
} >> "$summary"

if [[ -z $compare ]]; then
  printf '\nNo upstream image to compare with.\n' >> "$summary"
  exit 0
fi

timeout 600 docker pull -q "$compare" > /dev/null
if [[ -f $helpers ]]; then docker rm -f "smoke-$name" > /dev/null; helpers_down; helpers_up; fi
up_ready="" up_mem="" cport="${img_compare_port:-$port}"
[[ $cport == none ]] && cport=""
if start "smoke-$name-up" "$compare" "$cport"; then
  # Without a probe the settle time is not a ready time.
  if [[ -n $cport || $oneshot == true ]]; then up_ready=$ready; fi
  [[ $oneshot == true ]] || { sleep 5; up_mem="$(mem_kb "smoke-$name-up")"; }
fi
up_size="$(size_kb "$compare")"
row upstream "$compare" "$up_size" "$up_ready" "$up_mem" >> "$summary"

better=0
lt() { [[ -n $1 && -n $2 ]] && (( $1 < $2 )); }
lt "$our_size" "$up_size" && ((++better))
lt "$our_ready" "$up_ready" && ((++better))
lt "$our_mem" "$up_mem" && ((++better))

if (( better )); then
  printf '\nGate: better on %d of 3.\n' "$better" >> "$summary"
elif [[ ${img_gate:-enforce} == report ]]; then
  printf '\nGate: better on none of 3 (report only).\n' >> "$summary"
else
  printf '\nGate: better on none of 3: size, startup or idle memory must improve.\n' >> "$summary"
  echo "$name is not smaller, faster to start or lighter than $compare" >&2
  exit 1
fi
