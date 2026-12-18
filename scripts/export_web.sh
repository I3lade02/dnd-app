#!/usr/bin/env bash
# export_web.sh – export webového klienta do build/web (preset „Web“, bez vláken → funguje bez COOP/COEP hlaviček).
set -euo pipefail
source "$(dirname "$0")/godot_path.sh"
OUT="$PROJECT_ROOT/build/web"
mkdir -p "$OUT"
"$GODOT" --headless --path "$PROJECT_ROOT" --import >/dev/null 2>&1 || true
"$GODOT" --headless --path "$PROJECT_ROOT" --export-release "Web" "$OUT/index.html"
ls -la "$OUT"
echo "Hotovo: $OUT (spusť scripts/serve_web.sh)"
