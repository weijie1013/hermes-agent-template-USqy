#!/bin/bash
set -e

# Mirror dashboard-ref-only's startup: create every directory hermes expects
# and seed a default config.yaml if the volume is empty. Without these,
# `hermes dashboard` endpoints that hit logs/, sessions/, cron/, etc. can fail
# with opaque errors even though no auth is actually involved.
mkdir -p /data/.hermes/cron /data/.hermes/sessions /data/.hermes/logs \
         /data/.hermes/memories /data/.hermes/skills /data/.hermes/pairing \
         /data/.hermes/hooks /data/.hermes/image_cache /data/.hermes/audio_cache \
         /data/.hermes/workspace

if [ ! -f /data/.hermes/config.yaml ] && [ -f /opt/hermes-agent/cli-config.yaml.example ]; then
  cp /opt/hermes-agent/cli-config.yaml.example /data/.hermes/config.yaml
fi

[ ! -f /data/.hermes/.env ] && touch /data/.hermes/.env

# Clear any stale gateway PID file left over from the previous container.
# `hermes gateway` writes /data/.hermes/gateway.pid on start but does not
# remove it on SIGTERM. Since /data is a persistent volume, the file
# survives container restarts and causes every subsequent boot to exit with
# "ERROR gateway.run: PID file race lost to another gateway instance".
# No hermes process can be running at this point (we're pre-exec in a fresh
# container), so removing the file unconditionally is safe.
rm -f /data/.hermes/gateway.pid

# ── Start gbrain MCP server on 127.0.0.1:8787 ────────────────────────────────
# server.py reverse-proxies /mcp to this. Without it, the public /mcp returns
# 503 instead of serving the gbrain knowledge graph.
# Requires: bun + gbrain installed under /data/.bun (volume setup, persists)
#           /data/.env.gbrain with GBRAIN_DATABASE_URL + provider API keys.
if [ -x /data/.bun/bin/bun ] && [ -f /data/.bun/install/global/node_modules/gbrain/src/cli.ts ]; then
  mkdir -p /data/.gbrain
  if [ -f /data/.env.gbrain ]; then
    set -a
    . /data/.env.gbrain
    set +a
  fi
  export PATH="/data/.bun/bin:$PATH"
  nohup /data/.bun/bin/bun /data/.bun/install/global/node_modules/gbrain/src/cli.ts \
    serve --http --port 8787 \
    > /data/.gbrain/mcp-server.log 2>&1 &
  echo "[start.sh] gbrain MCP server launched on 127.0.0.1:8787 (pid $!)"
else
  echo "[start.sh] gbrain CLI not found at /data/.bun — skipping MCP server."
fi

exec python /app/server.py
