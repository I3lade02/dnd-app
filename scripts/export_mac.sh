#!/usr/bin/env bash
# export_mac.sh – export desktopového klienta pro macOS do build/mac/Tabletop.zip (nepodepsáno;
# první spuštění: pravé tlačítko → Otevřít).
set -euo pipefail
source "$(dirname "$0")/godot_path.sh"
OUT="$PROJECT_ROOT/build/mac"
mkdir -p "$OUT"
"$GODOT" --headless --path "$PROJECT_ROOT" --import >/dev/null 2>&1 || true
"$GODOT" --headless --path "$PROJECT_ROOT" --export-release "macOS" "$OUT/Tabletop.zip"
ls -la "$OUT"
