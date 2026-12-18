#!/usr/bin/env bash
# Checks the pieces the repack could have broken without stopping the server from answering a ping:
# ffmpeg codecs, pg client tools for every shipped major, sharp/libvips formats, exiftool (perl), the
# non-root user and the absence of a shell. IMAGE_REF is set by scripts/smoke.sh.
set -euo pipefail
trap 'echo "smoke check failed at line $LINENO: $BASH_COMMAND" >&2' ERR
ref="${IMAGE_REF:?}"
run() { docker run --rm --entrypoint "$@"; }

# Captured, not piped: grep -q closing early would fail the pipeline (pipefail) with a SIGPIPE.
ff() { out="$(run ffmpeg "$ref" -hide_banner "$1" 2>&1)" || { echo "ffmpeg $1 failed: ${out:0:600}" >&2; exit 1; }; }
ff -encoders
grep -q libx264 <<< "$out" || { echo "no libx264: ${out:0:600}" >&2; exit 1; }
grep -q libsvtav1 <<< "$out" || { echo "no libsvtav1" >&2; exit 1; }
ff -hwaccels
grep -q vaapi <<< "$out" || { echo "no vaapi: $out" >&2; exit 1; }
run ffprobe "$ref" -version > /dev/null
for v in 14 15 16 17 18; do
  for b in pg_dump pg_dumpall psql; do
    run "/usr/lib/postgresql/$v/bin/$b" "$ref" --version > /dev/null
  done
done
run pigz "$ref" --version > /dev/null
run restic "$ref" version > /dev/null

[[ "$(docker run --rm --entrypoint node "$ref" -p 'process.getuid()')" == 1000 ]]
if docker run --rm --entrypoint /bin/sh "$ref" -c true &> /dev/null; then echo "image has a shell" >&2; exit 1; fi

docker run --rm --entrypoint node "$ref" -e '
const sharp = require("/usr/src/app/server/node_modules/sharp");
const { exiftool } = require("/usr/src/app/server/node_modules/exiftool-vendored");
(async () => {
  for (const f of ["jpeg", "webp", "png", "heif", "jxl"]) {
    if (!sharp.format[f]?.output.buffer) throw new Error("sharp cannot write " + f);
  }
  const base = sharp({ create: { width: 64, height: 64, channels: 3, background: "#c33" } });
  const jpeg = await base.clone().jpeg().toBuffer();
  await sharp(jpeg).resize(16).webp().toBuffer();
  await sharp(jpeg).heif({ compression: "av1" }).toBuffer();
  console.log("sharp ok, libvips", sharp.versions.vips, "exiftool", await exiftool.version());
  await exiftool.end();
})().catch((e) => { console.error(e); process.exit(1); });
'

echo "custom smoke checks passed"
