// Preloaded by node: as PID 1 node ignores SIGTERM/SIGINT without a handler, so `docker stop` would wait for the
// kill timeout. State is in PostgreSQL (transactions), so exiting here loses nothing.
for (const sig of ['SIGTERM', 'SIGINT']) process.on(sig, () => process.exit(0));
