#!/usr/bin/env bash
set -euo pipefail

INTERVAL="${WATCHER_INTERVAL:-30}"

echo "watcher starting (interval=${INTERVAL}s, uid=$(id -u), host=$(hostname))"
while true; do
    echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) status=ok"
    sleep "$INTERVAL"
done
