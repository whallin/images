#!/usr/bin/env bash
ref="${IMAGE_REF:?IMAGE_REF}"
p() { echo "=== $1"; shift; timeout 8 docker run --rm "$@" "$ref" 2>&1 | head -6 | cut -c1-200; }
p rw --cap-drop ALL
p tmpfs-only --read-only --tmpfs /tmp --cap-drop ALL
p tmpfs-dotnet --read-only --tmpfs /tmp --tmpfs /tmp/.dotnet:rw,mode=1777 --cap-drop ALL
p ro-no-tmpfs --read-only --cap-drop ALL
p ro-dotnet-only --read-only --tmpfs /tmp/.dotnet:rw,mode=1777 --cap-drop ALL
exit 1
