"""PID 1 without tini or a shell: becomes gunicorn, as immich_ml/__main__.py would start it.

Upstream's __main__ runs gunicorn as a child under tini. Here the process execs gunicorn itself, so
SIGTERM/SIGINT reach its arbiter directly (it handles them and reaps its workers) and no extra Python
interpreter stays resident. The bind address, worker count, timeouts and keep-alive come from the same
variables upstream reads (IMMICH_HOST, IMMICH_PORT, MACHINE_LEARNING_WORKERS, ..._WORKER_TIMEOUT,
..._HTTP_KEEPALIVE_TIMEOUT_S).
"""
import os
import sys
from ipaddress import ip_address

env = os.environ


def setting(name, default):
    for key in (name, name.lower()):
        if env.get(key):
            return env[key]
    return default


host = setting("IMMICH_HOST", "[::]")
try:
    if ip_address(host).version == 6:
        host = f"[{host}]"
except ValueError:
    pass

args = [
    sys.executable, "-m", "gunicorn", "immich_ml.main:app",
    "-k", "immich_ml.config.CustomUvicornWorker",
    "-c", "/usr/src/immich_ml/gunicorn_conf.py",
    "-b", f"{host}:{setting('IMMICH_PORT', '3003')}",
    "-w", setting("MACHINE_LEARNING_WORKERS", "1"),
    "-t", setting("MACHINE_LEARNING_WORKER_TIMEOUT", "300"),
    "--keep-alive", setting("MACHINE_LEARNING_HTTP_KEEPALIVE_TIMEOUT_S", "2"),
    "--graceful-timeout", "10",
    "--no-control-socket",
]
os.execv(sys.executable, args)
