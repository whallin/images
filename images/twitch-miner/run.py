"""Placeholder for the run.py that upstream's image expects to be mounted at /usr/src/app/run.py.

Upstream's image has no run.py either and exits with "can't open file". This one says what is missing and then
idles, so an unconfigured container stays up (and is measurable) instead of crash-looping.
"""
import signal
import sys

print("No run.py mounted: bind your miner script to /usr/src/app/run.py (read-only is fine).", file=sys.stderr, flush=True)
signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
while True:
    signal.pause()
