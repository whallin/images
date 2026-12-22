# vertd

vertd (https://github.com/VERT-sh/vertd) is the server side of VERT: a Rust (actix-web) daemon that accepts uploads over
HTTP/WebSocket and converts video by running the `ffmpeg` and `ffprobe` CLIs, optionally on a GPU. Built from source with cargo
on distroless `cc-debian13`, with Debian's ffmpeg and the Intel VA-API driver. Upstream: `ghcr.io/vert-sh/vertd:latest`
(`debian:forky` with ffmpeg, Mesa VA-API/GL/Vulkan libraries, `intel-media-va-driver`, libglvnd and curl; runs as root,
`WORKDIR /app`, binary `/app/vertd`, port 24153, `HEALTHCHECK` with curl).

## Changes vs upstream

- vertd publishes no tags or releases, so the source is pinned by commit (`build-args.COMMIT` in `image.yml`, fetched with
  `ADD git#<sha>`) and `version` is that commit's date (`2026.10.19`). Bump both together.
- Built with `cargo build --release --locked`, LTO and one codegen unit, `strip = debuginfo`, frame pointers kept for eBPF profiling, `target-cpu=x86-64-v3` (needs AVX2).
- Runtime is `distroless/cc-debian13` (non-root UID 65532, no shell, no curl, no apt). ffmpeg and ffprobe are Debian trixie's
  (7.1.x, the same full-codec build apt gives upstream) copied with their shared-library closure (`ldd`, about 200 libraries)
  minus what the base already has (glibc, libssl3, libstdc++). The iHD VA-API driver (`intel-media-va-driver`) and its
  `libigdgmm` come the same way, in the same directory, so libva finds them. Package metadata for every copied file is written to
  `/var/lib/dpkg/status.d/` so Trivy and SBOMs see the libraries.
- **GPU detection differs.** Upstream's image ships Mesa so vertd's wgpu probe (Vulkan/GL) can identify the GPU. Mesa pulls in LLVM
  and is most of upstream's size, and is not shipped here. Without an adapter vertd logs `failed to get GPU vendor` and uses the CPU.
  For an Intel iGPU set **`VERTD_FORCE_GPU=intel`** (vertd's own switch) and pass `/dev/dri`: encoding then goes through
  `*_vaapi` encoders exactly as upstream does for Intel (vertd probes each codec at start and falls back per codec).
- Left out: Mesa (GL, Vulkan, VA-API drivers for AMD/Nouveau), `libvulkan1`, libglvnd, `curl` and the `HEALTHCHECK` (probe
  `GET /api/version` externally), NVIDIA support files (the NVIDIA container toolkit injects its driver libraries as with upstream,
  but this was not tested), the legacy `i965` driver (Intel before Broadwell), `ffplay`, arm64.
- The `ffmpeg` here is 7.1.x; upstream's forky image carries a newer one. Not tested against VERT's full format matrix.

## Results

From CI (CPU path; the runner has no GPU). Gate: enforce, better on size and memory.

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 260.3 | 0.26 | 4.1 |
| `ghcr.io/vert-sh/vertd:latest` | 630.3 | 0.26 | 24.9 |

The custom smoke test also transcodes a generated clip to WebM (VP9/Opus) and MP4 (x264/AAC), checks the encoders vertd needs
(libx264, libx265, libvpx-vp9, libopus, aac, h264_vaapi) and that the driver and libva libraries load.

**Not verified:** actual VA-API encoding on an Intel iGPU (no GPU on the CI runners; it needs a test on the real host),
uploads through the VERT frontend, the Discord webhook (`WEBHOOK_URL`, TLS comes from the base's libssl3/ca-certificates), and
NVIDIA/AMD GPUs.

## Running it

```yaml
services:
  vertd:
    image: ghcr.io/whallin/vertd:2026.10.19-r1
    ports:
      - "24153:24153"
    environment:
      VERTD_FORCE_GPU: intel            # needed: no Mesa in the image for auto-detection; use "cpu" without a GPU
      # VERTD_VAAPI_DEVICE_PATH: /dev/dri/renderD128   # default
      # ALLOW_CPU_FALLBACK, MAX_UPLOAD_BYTES, CORS_ORIGINS, ADMIN_PASSWORD, PUBLIC_URL, WEBHOOK_URL, PORT as upstream
    devices:
      - /dev/dri:/dev/dri
    group_add:
      - "${RENDER_GID}"                 # numeric GID owning /dev/dri/renderD128: stat -c %g /dev/dri/renderD128
    read_only: true
    tmpfs:
      - /app:uid=65532,gid=65532       # vertd's input/, output/ and permanent/ live in the working directory
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    user: "65532:65532"
    restart: unless-stopped
```

The runtime user is 65532, not root as upstream, so it needs access to the render node: `group_add` with the host's render GID
(on Unraid typically the `video`/`render` group of `/dev/dri`). Files in `/app` are lost on restart with a tmpfs; to keep
`permanent/` (the "keep file" feature) mount a volume at `/app` instead and `chown 65532:65532` it on the host. Upstream's binary
is `/app/vertd` as root; here it is `/usr/bin/vertd` and `/app` is only the working directory, so a volume over `/app` is safe.
