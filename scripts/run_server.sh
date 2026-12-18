#!/usr/bin/env bash
# run_server.sh – spustí headless server Tabletop (kap. 13.1).
# Použití: scripts/run_server.sh [--dev] [další argumenty]
#   PORT (výchozí 9080), DATA_DIR (výchozí ~/dnd-app-data)
# Pozor: --dev vytvoří uživatele bez hesel – NIKDY ne v produkci.
set -euo pipefail
source "$(dirname "$0")/godot_path.sh"
PORT="${PORT:-9080}"
DATA_DIR="${DATA_DIR:-$HOME/dnd-app-data}"
mkdir -p "$DATA_DIR"
echo "Server: ws://0.0.0.0:$PORT  data: $DATA_DIR"
exec "$GODOT" --headless --path "$PROJECT_ROOT" -- --server --port="$PORT" --data-dir="$DATA_DIR" "$@"
