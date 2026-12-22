#!/usr/bin/env bash
# Checks the pieces the repack could have broken without stopping the server from answering a ping:
# ffmpeg codecs, pg client tools for every shipped major, native-core (libvips), exiftool (perl), the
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
for v in 14 15 16 17 18 19; do
  for b in pg_dump pg_dumpall psql; do
    run "/usr/lib/postgresql/$v/bin/$b" "$ref" --version > /dev/null
  done
done
run pigz "$ref" --version > /dev/null
run restic "$ref" version > /dev/null

[[ "$(docker run --rm --entrypoint node "$ref" -p 'process.getuid()')" == 1000 ]]
if docker run --rm --entrypoint /bin/sh "$ref" -c true &> /dev/null; then echo "image has a shell" >&2; exit 1; fi

docker run --rm --entrypoint node "$ref" -e '
const { exiftool } = require("/usr/src/app/server/node_modules/exiftool-vendored");
(async () => {
  const core = await import("/usr/src/app/server/node_modules/@immich/native-core/dist/index.js");
  for (const f of ["decodeImage", "imageDimensions", "version", "vipsVersion"]) {
    if (!(f in core)) throw new Error("native-core lacks " + f);
  }
  console.log("native-core", core.version(), "libvips", core.vipsVersion(), "exiftool", await exiftool.version());
  await exiftool.end();
})().catch((e) => { console.error(e); process.exit(1); });
'

# The legacy Intel OpenCL/IGC stack, i965/radeonsi VA-API and Mesa Intel/Radeon Vulkan are pruned; the current
# OpenCL stack (ICD, IGC 2, opencl-clang 2) and iHD stay, and no ICD manifest may point at a pruned library.
docker run --rm --entrypoint node "$ref" -e '
const fs = require("fs");
const jf = "/usr/lib/jellyfin-ffmpeg", gone = [
  "/etc/OpenCL/vendors/intel_legacy1.icd", "/usr/lib/x86_64-linux-gnu/intel-opencl/libigdrcl_legacy1.so",
  "/usr/local/lib/libigc.so.1", "/usr/local/lib/libigdfcl.so.1", "/usr/local/lib/libopencl-clang.so.14",
  jf + "/lib/dri/i965_drv_video.so", jf + "/lib/dri/radeonsi_drv_video.so",
  jf + "/lib/libvulkan_intel.so", jf + "/lib/libvulkan_radeon.so", jf + "/share/vulkan/icd.d",
];
const kept = [
  "/etc/OpenCL/vendors/intel.icd", "/usr/lib/x86_64-linux-gnu/intel-opencl/libigdrcl.so", "/usr/local/lib/libigc.so.2",
  "/usr/local/lib/libigdfcl.so.2", "/usr/local/lib/libopencl-clang2.so.22.1", jf + "/lib/dri/iHD_drv_video.so",
];
for (const f of gone) if (fs.existsSync(f)) throw new Error("not pruned: " + f);
for (const f of kept) if (!fs.existsSync(f)) throw new Error("missing: " + f);
for (const f of fs.readdirSync("/etc/OpenCL/vendors")) {
  const lib = fs.readFileSync("/etc/OpenCL/vendors/" + f, "utf8").trim();
  if (!fs.existsSync(lib)) throw new Error(f + " points at missing " + lib);
}
'

echo "custom smoke checks passed"
