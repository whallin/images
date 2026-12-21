# opencloud

[OpenCloud](https://github.com/opencloud-eu/opencloud) 9.3.0 (Apache-2.0), built from the release source tarball and published as `ghcr.io/whallin/opencloud`. Replaces `opencloudeu/opencloud-rolling:9.3.0`; no source patches.

## Differences from upstream

- **Static binary on `gcr.io/distroless/static-debian13`** (CGO off) instead of Alpine with bash, curl, imagemagick, inotify-tools and friends. The web UI is the release's prebuilt `web.tar.gz` and the built-in IdP UI is built with pnpm, as upstream does; both are embedded. No shell, package manager or `curl`.
- **Newer Go and dependencies than the release binary** (Go 1.27.5, `golang.org/x/net`, `klauspost/compress`) to clear fixable HIGH CVEs in the upstream binary. Not a PIE build; symbols kept.
- **Non-root UID/GID 65532** (upstream: 1000). `/etc/opencloud` and `/var/lib/opencloud` (the default config and data paths, as upstream's image) are owned by it; mount your own volumes there and chown them.
- **`PROXY_TLS=false`** by default (plain HTTP on 9200 for a TLS-terminating reverse proxy). Upstream defaults to a self-signed certificate.
- `linux/amd64` only. The smoke test needs `init` first, so there is no generic start or size comparison against upstream.

## First run

The config is not generated at start. Run `init` once against the config volume (it prints the admin password if `--admin-password` is not given):

```sh
docker run --rm --user 65532:65532 -v /srv/oc/config:/etc/opencloud ghcr.io/whallin/opencloud:9.3.0-r1 \
  init --insecure no --admin-password '<password>'
```

Then run the default command (`server`). Set `OC_URL` to the public HTTPS URL; it is also the OIDC issuer. The admin password lives in `opencloud.yaml` (`idm`) and is not read from the environment afterwards.

## Running it

```yaml
services:
  opencloud:
    image: ghcr.io/whallin/opencloud:9.3.0-r1
    user: "65532:65532"
    read_only: true
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    tmpfs: [/tmp]
    ports: ["9200:9200"]
    environment:
      OC_URL: https://cloud.example.com
    volumes:
      - /srv/oc/config:/etc/opencloud
      - /srv/oc/data:/var/lib/opencloud
```
