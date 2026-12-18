#!/usr/bin/env bash
# godot_path.sh – najde binárku Godot 4.7.2 a exportuje ji jako $GODOT.
# Použití: source scripts/godot_path.sh   (nebo nastav GODOT=/cesta/k/Godot ručně)
if [ -z "${GODOT:-}" ]; then
  for c in \
    "/Applications/Godot.app/Contents/MacOS/Godot" \
    "$HOME/Downloads/Godot.app/Contents/MacOS/Godot" \
    "$HOME/Applications/Godot.app/Contents/MacOS/Godot" \
    "$(command -v godot 2>/dev/null)"; do
    if [ -n "$c" ] && [ -x "$c" ]; then GODOT="$c"; break; fi
  done
fi
if [ -z "${GODOT:-}" ]; then
  echo "CHYBA: Godot 4.7.2 nenalezen. Nastav proměnnou GODOT=/cesta/ke/Godot" >&2
  return 1 2>/dev/null || exit 1
fi
export GODOT
# Kořen projektu (složka nad scripts/)
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PROJECT_ROOT
