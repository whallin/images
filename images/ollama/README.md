# ollama

Ollama built from the tagged source with the CPU backends only, on `gcr.io/distroless/cc-debian13`. Compared against `ollama/ollama:<version>`.

## Changed vs upstream

- CPU only: no CUDA, ROCm, MLX or Vulkan runtimes. The llama.cpp runner is built with `GGML_CPU_ALL_VARIANTS`, so one `ggml-cpu` library per x86-64 feature level is shipped and the best one is picked at load time.
- Base: distroless cc instead of Ubuntu. No shell, no package manager, no `curl`. Health: `docker exec <c> ollama list`, or GET `/` on 11434.
- Runs as `65532:65532` (upstream runs as root). State lives under `/data` (`HOME=/data`, `OLLAMA_MODELS=/data/models`), so the root filesystem can be read-only; mount a volume at `/data` owned by the runtime user.
- Listens on `0.0.0.0:11434` (`OLLAMA_HOST`), as upstream's image.
- Nothing in Ollama is patched.

## Running it

```yaml
services:
  ollama:
    image: ghcr.io/whallin/ollama:0.40.25-r1
    read_only: true
    user: "65532:65532"
    cap_drop: [ALL]
    tmpfs: ["/tmp:uid=65532,gid=65532"]
    environment:
      OLLAMA_KEEP_ALIVE: 5m
      OLLAMA_NUM_PARALLEL: "1"
    volumes:
      - ./data:/data   # chown 65532:65532; models are re-downloadable
```

Pull models with `docker exec ollama ollama pull <model>`.
