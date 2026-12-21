# syntax=docker/dockerfile:1
# Ollama from the tagged source, CPU backends only, on distroless cc (glibc). The upstream image bundles the
# CUDA, ROCm, MLX and Vulkan runtimes (several GB) that a CPU-only host never loads.
# Layout as upstream expects: /usr/bin/ollama with the llama-server runner and ggml backends in /usr/lib/ollama.
# GGML_CPU_ALL_VARIANTS builds one ggml-cpu library per x86-64 feature level; the runner picks the best one
# at load time, so the image is not tied to the build host's CPU.
# Left out: GPU runtimes, the install script, root, the shell-less image has no curl: check health with
# `ollama list` (docker exec) or GET / on :11434.
FROM golang:1.26.12-trixie@sha256:b2c8c53becd3d01a624909c470eb30447fd04bbdd6785b24dfc6ec9842f73045 AS build
ARG VERSION
ARG SOURCE_DATE_EPOCH=0
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean \
 && apt-get update \
 && apt-get install -y --no-install-recommends cmake ninja-build g++ git ca-certificates
ADD --checksum=sha256:33e9393f443f0fc3c0ce10441a4fe9b5988d61647266755dad2ff5abe6553e6d \
    https://github.com/ollama/ollama/archive/refs/tags/v${VERSION}.tar.gz /src.tgz
WORKDIR /src
ENV CMAKE_GENERATOR=Ninja CGO_ENABLED=1
# The llama.cpp commit is pinned by LLAMA_CPP_VERSION in the Ollama source; cmake fetches that commit.
RUN --mount=type=cache,target=/root/.cache/go-build --mount=type=cache,target=/go/pkg/mod \
    tar xzf /src.tgz --strip-components=1 \
 && go build -trimpath -buildmode=pie -buildvcs=false \
      -ldflags "-w -buildid= -X github.com/ollama/ollama/version.Version=${VERSION}" \
      -o /out/usr/bin/ollama . \
 && cmake -S llama/server --preset cpu \
 && cmake --build build/llama-server-cpu -- -l "$(nproc)" \
 && cmake --install build/llama-server-cpu --component llama-server --strip \
 && mkdir -p /out/usr/lib /out/data \
 && cp -a dist/lib/ollama /out/usr/lib/ollama \
 && find /out -exec touch -h -d "@${SOURCE_DATE_EPOCH}" {} +

FROM gcr.io/distroless/cc-debian13@sha256:d3060f1f46d2e4b2e11b5dfc1244df4402ec9f3e3cc2ecca5eae6bd1ee76890a
COPY --from=build /out/usr/bin/ollama /usr/bin/ollama
COPY --from=build /out/usr/lib/ollama /usr/lib/ollama
COPY --from=build --chown=65532:65532 /out/data /data
# State (identity key, models) lives on the /data volume; the root can stay read-only.
ENV HOME=/data OLLAMA_MODELS=/data/models OLLAMA_HOST=0.0.0.0:11434
USER 65532:65532
WORKDIR /data
VOLUME /data
EXPOSE 11434
ENTRYPOINT ["/usr/bin/ollama"]
CMD ["serve"]
