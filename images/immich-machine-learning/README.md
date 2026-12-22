# immich-machine-learning

[Immich](https://github.com/immich-app/immich) machine learning 4.0.1 (AGPL-3.0), CPU only (onnxruntime), built from upstream's `machine-learning/uv.lock` onto `gcr.io/distroless/python3-debian13` (Python 3.13) and published as `ghcr.io/whallin/immich-machine-learning`.

## Differences from upstream

- **Distroless, no shell, no tini.** `start.py` execs the same gunicorn command as `immich_ml/__main__.py` (same bind address, workers, timeouts and keep-alive variables), so signals reach gunicorn directly. No `HEALTHCHECK` (probe `GET /ping` externally; upstream's check needs `requests` and a shell-less image has no `curl`).
- **Non-root.** Runs as UID/GID 1000; upstream runs as root.
- **Pruned venv.** `uv sync --frozen --extra cpu --no-dev`, then tests, stubs, headers, `f2py` and onnxruntime's `tools`, `quantization`, `transformers` and `datasets` directories are removed, and bytecode is precompiled.
- **Patched dependencies.** The upstream lock pins `anyio` 4.2.0 (CRITICAL), `starlette` 0.50.0, `urllib3` 2.6.2, `protobuf` 6.33.2 and `fsspec` 2023.12.2 (HIGH), which Trivy fails on. They are upgraded to the newest releases after the sync, and `uv pip check` passes.
- **Same runtime settings as upstream's CPU image:** mimalloc (via `LD_PRELOAD` instead of `/etc/ld.so.preload`), `MACHINE_LEARNING_MODEL_ARENA=false`, `MACHINE_LEARNING_CACHE_FOLDER=/cache`, `TRANSFORMERS_CACHE=/cache`, `HF_HOME=/cache/hf-cache`, port 3003.

## Left out

- OpenVINO, CUDA, ArmNN, RKNN and ROCm variants, and the OpenVINO i915 workaround in `__main__.py`.
- `hf_xet`, huggingface_hub's optional Rust download accelerator: downloads fall back to plain HTTP (`HF_HUB_DISABLE_XET=1` silences the warning).
- `watchfiles` (only used by uvicorn's `--reload`): the lock pins 0.21.0, which has no cp313 wheel and would need a Rust toolchain.
- The `IMMICH_BUILD*` informational variables.
- Models are not bundled; they download into `/cache` on first use, as upstream.

## Measurements (CI, uncompressed image size)

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 575.0 | 1.41 | 95.5 |
| `ghcr.io/immich-app/immich-machine-learning:v3.4.3` | 699.9 | 2.30 | 156.1 |

Gate: `enforce`, better on all three. The size win is modest: the onnxruntime, numpy, opencv and onnx wheels dominate.

## Running it

```yaml
services:
  immich-machine-learning:
    image: ghcr.io/whallin/immich-machine-learning:4.0.1-r1
    user: "1000:1000"
    read_only: true
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
    tmpfs:
      - /tmp:uid=1000,gid=1000
    volumes:
      - model-cache:/cache
```

- `/cache` must be writable by UID 1000. A fresh named volume inherits that from the image; an existing volume or bind mount written by the upstream image (root) needs `chown -R 1000:1000` on it. Upstream's paths are the same (`/cache`, models under `/cache` and `/cache/hf-cache`), so the existing cache is reusable after the chown.
- No capabilities are needed. Environment variables are the same as upstream (`MACHINE_LEARNING_*`, `IMMICH_HOST`, `IMMICH_PORT`, `IMMICH_LOG_LEVEL`).
- Upstream's entrypoint is `tini -- python -m immich_ml`; here it is `/usr/bin/python3 /opt/start.py`. Overriding `command:` is not supported.
- Not verified: inference with real models (CLIP, face, OCR), since CI downloads none.
