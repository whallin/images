#!/usr/bin/env bash
# cloudflared smoke test (IMAGE_REF), all under the hardened runtime (--read-only, --cap-drop ALL, UID 65532):
#   1. `version` prints the build version and exits 0
#   2. `tunnel --help` lists the tunnel commands
#   3. `tunnel run` with a malformed token exits non-zero with a message and no Go panic or goroutine dump
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
run() { docker run --rm --read-only --cap-drop ALL --security-opt no-new-privileges --user 65532:65532 "$@"; }

out="$(run "$ref" version)"
[[ $out == *cloudflared* ]] || { echo "version output unexpected: $out" >&2; exit 1; }

out="$(run "$ref" tunnel --help)"
[[ $out == *"cloudflared tunnel"* && $out == *run* ]] || { echo "tunnel --help output unexpected" >&2; exit 1; }

rc=0
out="$(run -e TUNNEL_TOKEN=not-a-valid-token "$ref" tunnel --no-autoupdate run 2>&1)" || rc=$?
[[ $rc -ne 0 ]] || { echo "bad token run exited 0" >&2; exit 1; }
[[ $out != *panic:* && $out != *"goroutine "* ]] || { echo "$out" >&2; echo "bad token run crashed" >&2; exit 1; }
[[ -n $out ]] || { echo "bad token run printed no error" >&2; exit 1; }
echo "cloudflared smoke ok (bad token exit $rc)"
