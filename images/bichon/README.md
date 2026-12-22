# bichon

[Bichon](https://github.com/rustmailer/bichon) 2.4.10 Community edition (AGPL-3.0-only), built from the release source tarball and published as `ghcr.io/whallin/bichon`. Replaces `rustmailer/bichon:2.4.10`; no source patches.

## Differences from upstream

- **Static musl binaries on `gcr.io/distroless/static-debian13`** instead of Ubuntu 24.04. No shell, package manager, `curl` or `tini`; `bichon-cli` and `bichon-admin` are in `/usr/bin` and run with `docker exec <container> bichon-admin ...`.
- **Non-root.** UID/GID 65532, `BICHON_ROOT_DIR=/data` (upstream's example passes `--user 1000:1000`). `/data` is owned by it.
- **Release build as upstream** (embedded WebUI, jemalloc, fat LTO) but with symbol tables and frame pointers kept for profiling. Built with `target-cpu=x86-64-v3` (needs AVX2). `linux/amd64` only.
- **Licence notices** in `/usr/share/licenses/bichon`.

## Left out

Upstream's `HEALTHCHECK` (probe `GET /healthz` for liveness, `GET /api/status` for readiness from outside).

## Running it

```yaml
services:
  bichon:
    image: ghcr.io/whallin/bichon:2.4.10-r1
    user: "65532:65532"
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    ports: ["15630:15630"]
    environment:
      BICHON_PUBLIC_URL: https://mail-archive.example.com
      BICHON_ENCRYPT_PASSWORD_FILE: /run/secrets/bichon_encrypt_password
    volumes:
      - /mnt/user/appdata/bichon:/data
```

- Keep the encryption password: it protects the stored IMAP credentials and changing it makes them unreadable.
- `BICHON_INDEX_DIR` and `BICHON_DATA_DIR` can place the search index and the mail blobs on different disks.
- Chown existing data once if it was written by another user: `chown -R 65532:65532 /mnt/user/appdata/bichon`.
- Default login is `admin` / `admin@bichon`; the WebUI forces a new password on first sign-in.

## Security exceptions

None (no `.trivyignore`).
