# opencloud

[OpenCloud](https://github.com/opencloud-eu/opencloud) 9.3.0 (Apache-2.0), the upstream release binary on `gcr.io/distroless/static-debian13`, published as `ghcr.io/whallin/opencloud`. Replaces `opencloudeu/opencloud-rolling:9.3.0`; no patches.

## Differences from upstream

- **Release binary on distroless static** instead of Alpine with bash, curl, imagemagick, inotify-tools and friends. The binary is static and embeds the web UI and the built-in IdP; checksum pinned. No shell, package manager or `curl`.
- **Non-root UID/GID 65532** (upstream: 1000). `/etc/opencloud` and `/var/lib/opencloud` are owned by it; mount your own volumes there and chown them.
- **`PROXY_TLS=false`** by default (plain HTTP on 9200 for a TLS-terminating reverse proxy). Upstream defaults to a self-signed certificate.
- `linux/amd64` only. `gate: report`: the smoke test needs `init` first, so the generic start and comparison do not apply.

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
