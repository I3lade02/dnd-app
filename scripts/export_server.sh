#!/usr/bin/env bash
# export_server.sh – export dedikovaného serveru pro Linux arm64 (Raspberry Pi cluster) do build/server.
# Server se spouští: ./tabletop-server.arm64 --headless -- --server --port=9080 --data-dir=/data
set -euo pipefail
source "$(dirname "$0")/godot_path.sh"
OUT="$PROJECT_ROOT/build/server"
mkdir -p "$OUT"
"$GODOT" --headless --path "$PROJECT_ROOT" --import >/dev/null 2>&1 || true
"$GODOT" --headless --path "$PROJECT_ROOT" --export-release "Linux Server" "$OUT/tabletop-server.arm64"
ls -la "$OUT"
