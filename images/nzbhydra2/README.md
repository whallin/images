# nzbhydra2

[NZBHydra2](https://github.com/theotherp/nzbhydra2) (Usenet indexer meta search) from the upstream Linux amd64
release on `gcr.io/distroless/base-debian13`, running as a numeric non-root user with no wrapper, JRE, s6-overlay,
shell or package manager.

## Changes from upstream (`linuxserver/nzbhydra2`)

- **No JRE.** The release's `core` is a GraalVM native image that links only glibc, which the distroless base
  carries. It is UPX-packed upstream. The packed binary exits 127 without output in this image, so it is unpacked
  at build time (`upx -d`).
- **No Python wrapper, no s6.** `core` is the entrypoint and gets the arguments the wrapper would pass:
  `-Xmx256M -DfromWrapper=true -Dfile.encoding=UTF8 --nobrowser --datafolder /config`.
- **No PUID/PGID/umask handling.** The image runs as `1000:1000` (set `user:` to run as anyone else).
- Release zip contents kept: `core`, `readme.md`, `changelog.md`, `LICENSE`. Left out: the wrapper scripts,
  `systemd`/`sysv`/`upstart`/`rc.d` samples, LinuxServer's `/defaults/nzbhydra.yml` copy (the app writes its own
  default config on first start; LinuxServer only flips `mapIpToHost` to false in it), `libfreetype6`.

### What no longer works without the wrapper

The wrapper supervised the native process and reacted to its exit code. Without it:

- **In-app updates and restore from backup** (exit codes 11 and 33) do nothing useful. Update by pulling a new image.
- **"Restart" in the UI** (exit code 22) stops the process; run the container with `restart: unless-stopped`
  (not `on-failure`) so it comes back. The same goes for the crash restart the wrapper did.
- **The `xmx` setting in the UI** was read from `nzbhydra.yml` by the wrapper only. Change the heap cap with the
  command (below). `customVmOptions` and `logGc` are wrapper-read too.
- `--repairdb` and the wrapper's `--version`: run `core` with the app's own flags instead.

## Measured (CI, amd64, vs `linuxserver/nzbhydra2:9.5.0`)

| | Size (MiB) | Ready (s) | Idle memory (MiB) |
| --- | ---: | ---: | ---: |
| ours | 261.4 | 1.46 | 100.5 |
| `linuxserver/nzbhydra2:9.5.0` | 264.5 | 2.53 | 352.1 |

Gate: `enforce`, better on all three. The size win is small (the 110 MB release zip unpacks to a ~300 MB `core`);
the memory and start time wins come from dropping Python, s6 and the wrapper process.

## Running it

Image: `ghcr.io/whallin/nzbhydra2:9.5.0-r1`. Port 5076, data in `/config`.

```yaml
services:
  nzbhydra2:
    image: ghcr.io/whallin/nzbhydra2:9.5.0-r1
    user: "99:100"            # Unraid's nobody:users, what PUID=99 PGID=100 gave; omit to use 1000:1000
    read_only: true
    tmpfs:
      - /tmp:uid=99,gid=100   # match user:
    cap_drop: [ALL]
    security_opt: [no-new-privileges:true]
    restart: unless-stopped
    ports:
      - "5076:5076"
    volumes:
      - /mnt/user/appdata/nzbhydra2:/config
    # Optional: another heap cap. A command replaces the whole default, so repeat the rest.
    # command: ["-Xmx512M", "-DfromWrapper=true", "-Dfile.encoding=UTF8", "--nobrowser", "--datafolder", "/config"]
```

### Migrating from LinuxServer

LinuxServer's image starts as root, then drops to `PUID:PGID` (default 911:911; Unraid templates usually set
99:100). Its paths: app in `/app/nzbhydra2`, data in `/config`, port 5076. An existing `/config` is therefore
already owned by whatever PUID:PGID was set, commonly 99:100 on Unraid. Run this image with the same numbers as
`user: "99:100"` and no chown is needed. If the volume is owned by something else, either set `user:` to that
owner or chown the directory to the user you pick (the image cannot chown for you: there is no root, no shell).
`PUID`, `PGID`, `UMASK`, `TZ` (the app uses its own setting) are not read. The config (`nzbhydra.yml`) and the H2
database in `/config/data` are used as they are. Take a backup before the first start.

With the default `1000:1000` and a named volume, Docker copies `/config`'s ownership from the image.

## Unverified

- HTTPS trust: the native image's trust store handling (indexer and update-check TLS) was not exercised by the
  smoke test beyond checking the log for TLS errors; LinuxServer's image has the same lack of a JRE trust store.
  Check an indexer's "test connection" after switching.
- Anything that needs `libfreetype6` (LinuxServer installs it; nothing in the UI that uses it was found).
