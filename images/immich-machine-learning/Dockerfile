# syntax=docker/dockerfile:1
# Immich machine learning, CPU only (onnxruntime), on distroless Python. The venv comes from upstream's uv.lock
# (`uv sync --frozen --extra cpu`, no dev groups), tests, stubs, headers and unused onnxruntime tooling are dropped,
# bytecode is built here, and start.py (no tini, no shell) execs the same gunicorn command as immich_ml/__main__.py.
# Left out: watchfiles (dev reload), hf_xet (huggingface_hub downloads over plain HTTP), the openvino/cuda/armnn/rknn/rocm device images, HEALTHCHECK, the i915 OpenVINO workaround.

# The builder's Python minor must match the distroless one (3.13).
FROM python:3.13-slim-trixie@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7 AS build
ARG VERSION
ARG SOURCE_DATE_EPOCH=0
# renovate: datasource=docker depName=ghcr.io/astral-sh/uv
COPY --from=ghcr.io/astral-sh/uv:0.8.15@sha256:a5727064a0de127bdb7c9d3c1383f3a9ac307d9f2d8a391edc7896c54289ced0 /uv /usr/local/bin/uv
ENV UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=never UV_PYTHON=/usr/local/bin/python3 UV_PROJECT_ENVIRONMENT=/opt/venv \
    PYTHONDONTWRITEBYTECODE=1 SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH}

# git: uv fetches the immich-model dependency (pinned by commit in uv.lock) from GitHub. libgomp1 and libmimalloc3
# are copied into the final image (onnxruntime needs OpenMP; mimalloc is upstream's allocator for the CPU image).
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean && apt-get update -q \
 && apt-get install -qy --no-install-recommends git ca-certificates libgomp1 libmimalloc3

ARG SRC_SHA256=c4a3cf158fda10a795b495bc42cae4eff57119fce2b1502c079570bed0a7333c
ADD --checksum=sha256:${SRC_SHA256} https://github.com/immich-app/immich/archive/refs/tags/v${VERSION}.tar.gz /src.tgz
WORKDIR /src
RUN tar xzf /src.tgz --strip-components=2 "immich-${VERSION}/machine-learning" \
 && test "$(sed -n 's/^version = "\(.*\)"/\1/p' pyproject.toml | head -1)" = "${VERSION}"

# watchfiles (uvicorn --reload only) is skipped: the lock pins 0.21.0, which has no cp313 wheel and would need a Rust
# toolchain to build.
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --frozen --extra cpu --no-dev --no-editable --no-install-project --no-install-package watchfiles --no-progress \
 # The lock predates fixes for HIGH/CRITICAL CVEs in these (anyio 4.2.0, starlette 0.50.0, urllib3 2.6.2, protobuf 6.33.2,
 # fsspec 2023.12.2); the newest releases replace them, and pip check proves the rest of the tree still accepts them.
 && uv pip install --python /opt/venv/bin/python --no-progress --upgrade anyio starlette urllib3 protobuf fsspec \
 && uv pip check --python /opt/venv/bin/python

# Tests, stubs, headers, f2py and onnxruntime's training/quantization/transformers tooling are not imported by the
# service. hf_xet (Rust download accelerator) goes too: huggingface_hub falls back to plain HTTP without it, and the import
# check below runs after it is gone. Bytecode is rebuilt unchecked-hash so the timestamps normalized below do not invalidate it.
RUN cd /opt/venv/lib/python3.13/site-packages \
 && find . -type d \( -name tests -o -name test -o -name __pycache__ -o -name include -o -name f2py \) -prune -exec rm -rf {} + \
 && find . \( -name '*.pyi' -o -name 'py.typed' -o -name '*.a' \) -delete \
 && rm -rf onnxruntime/tools onnxruntime/quantization onnxruntime/transformers onnxruntime/datasets hf_xet hf_xet-*.dist-info \
 && PYTHONPATH=/opt/venv/lib/python3.13/site-packages:/src python -c \
      "import gunicorn, uvicorn, cv2, onnx, onnxruntime, PIL, numpy, orjson, rapidocr, tokenizers, huggingface_hub, pydantic_settings, rich, multipart" \
 && python -m compileall -q -j0 --invalidation-mode unchecked-hash /opt/venv/lib /src/immich_ml \
 && mkdir -p /out/lib /out/cache && cd /usr/lib/x86_64-linux-gnu \
 && cp -L libgomp.so.1 libstdc++.so.6 libgcc_s.so.1 /out/lib/ && cp -L libmimalloc.so.3 /out/lib/libmimalloc.so \
 && chown 1000:1000 /out/cache \
 && find /opt/venv /src/immich_ml /out -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +

FROM gcr.io/distroless/python3-debian13@sha256:d8a7b1a5a8bacc87574b8e37fafaa834f87acfca20ee2cbeddda6f4c8fa4764d
LABEL org.opencontainers.image.licenses="AGPL-3.0-only"
# glibc C++/OpenMP/allocator libraries the wheels link against (found through LD_LIBRARY_PATH).
COPY --from=build /out/lib/ /usr/local/lib/
COPY --from=build --chown=1000:1000 /out/cache /cache
COPY --from=build /opt/venv/lib/python3.13/site-packages /opt/site-packages
COPY --from=build /src/immich_ml /usr/src/immich_ml
COPY --chmod=644 start.py /opt/start.py

# Writes go to /cache (models) and /tmp (HOME); the root filesystem can be read-only. Upstream's CPU image preloads
# mimalloc through /etc/ld.so.preload; here LD_PRELOAD does it.
ENV PYTHONPATH=/opt/site-packages:/usr/src PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 HOME=/tmp \
    LD_LIBRARY_PATH=/usr/local/lib LD_PRELOAD=/usr/local/lib/libmimalloc.so MACHINE_LEARNING_MODEL_ARENA=false \
    DEVICE=cpu HF_HUB_DISABLE_XET=1 TRANSFORMERS_CACHE=/cache MACHINE_LEARNING_CACHE_FOLDER=/cache HF_HOME=/cache/hf-cache
WORKDIR /usr/src
USER 1000:1000
VOLUME ["/cache"]
EXPOSE 3003
ENTRYPOINT ["/usr/bin/python3", "/opt/start.py"]
