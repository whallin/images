#!/usr/bin/env bash
# Sock Puppet Browser smoke test (IMAGE_REF). Starts the proxy twice (headless, then headful under Xvfb), each
# with --cap-drop ALL, a read-only root filesystem and tmpfs /tmp, /var/tmp (Xvfb framebuffer), /dev/shm and the chrome user's home, and for each:
#   1. /stats answers and reports the Chrome version it probed at start
#   2. a websocket client (run with the image's own python venv) connects to the proxy on :3000, which launches
#      a fresh Chrome, and over CDP: Browser.getVersion, loads a data: page with Latin, CJK and emoji text,
#      reads document.title back and takes a PNG screenshot
set -euo pipefail

ref="${IMAGE_REF:?IMAGE_REF}"
name="smoke-sockpuppet-$$"
trap 'docker rm -f "$name" &> /dev/null || :' EXIT
fail() { docker logs --tail 80 "$name" >&2 || :; echo "$1" >&2; exit 1; }

client='
import asyncio, base64, json, websockets

async def main():
    async with websockets.connect("ws://127.0.0.1:3000/", max_size=None, open_timeout=60) as ws:
        n = 0
        async def call(method, params=None, sid=None):
            nonlocal n
            n += 1
            msg = {"id": n, "method": method, "params": params or {}}
            if sid:
                msg["sessionId"] = sid
            await ws.send(json.dumps(msg))
            while True:
                r = json.loads(await asyncio.wait_for(ws.recv(), 60))
                if r.get("id") == n:
                    assert "error" not in r, r
                    return r["result"]
        v = await call("Browser.getVersion")
        assert "Chrome/" in v["product"], v
        t = await call("Target.createTarget", {"url": "about:blank"})
        s = (await call("Target.attachToTarget", {"targetId": t["targetId"], "flatten": True}))["sessionId"]
        await call("Page.enable", sid=s)
        page = "data:text/html,<title>sockpuppet-ok</title><h1>Hello %E6%97%A5%E6%9C%AC%E8%AA%9E %F0%9F%98%80</h1>"
        await call("Page.navigate", {"url": page}, s)
        await asyncio.sleep(1)
        title = (await call("Runtime.evaluate", {"expression": "document.title"}, s))["result"]["value"]
        assert title == "sockpuppet-ok", title
        shot = await call("Page.captureScreenshot", {"format": "png"}, s)
        png = base64.b64decode(shot["data"])
        assert png[:8] == b"\x89PNG\r\n\x1a\n" and len(png) > 500, len(png)
        print("ok", v["product"], len(png))
asyncio.run(main())
'

uid="$(docker run --rm --entrypoint id "$ref" -u)"; gid="$(docker run --rm --entrypoint id "$ref" -g)"
echo "image user: $uid:$gid"

for mode in headless headful; do
  env=()
  [[ $mode == headful ]] && env=(-e CHROME_HEADFUL=true)
  docker rm -f "$name" &> /dev/null || :
  docker run -d --name "$name" --read-only --cap-drop ALL --security-opt no-new-privileges \
    --tmpfs /tmp --tmpfs /var/tmp --tmpfs "/home/chrome:uid=$uid,gid=$gid" --tmpfs /dev/shm:size=256m -p 127.0.0.1::8080 "${env[@]}" "$ref" > /dev/null
  hp="$(docker port "$name" 8080/tcp)"; hp="${hp%%$'\n'*}"; url="http://127.0.0.1:${hp##*:}"
  for _ in $(seq 1 100); do curl -fs -o /dev/null "$url/stats" && break; sleep 0.3; done
  stats="$(curl -fsS "$url/stats")" || fail "$mode: /stats not answering"
  [[ $stats == *'"chrome_version"'* && $stats != *'"chrome_version": "unknown"'* ]] || fail "$mode: no chrome version in /stats: $stats"
  docker exec "$name" /usr/src/app/bin/python3 -c "$client" || fail "$mode: CDP session failed"
done
echo "sockpuppetbrowser smoke test passed"
