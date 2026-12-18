#!/usr/bin/env bash
ref="${IMAGE_REF:?IMAGE_REF}"
p() { echo "=== $1"; shift; timeout 8 docker run --rm "$@" "$ref" 2>&1 | head -4 | cut -c1-200; }
p base --read-only --tmpfs /tmp
p nocap --read-only --tmpfs /tmp --cap-drop ALL
p rw-nocap --cap-drop ALL
p rw
p tmpfs1777 --read-only --tmpfs /tmp:rw,mode=1777
p tmpdir --read-only --tmpfs /tmp -e DOTNET_TieredCompilation=1 -e TMPDIR=/tmp
p root --read-only --tmpfs /tmp --user 0
p tmpfsexec --read-only --tmpfs /tmp:rw,exec,mode=1777
exit 1
