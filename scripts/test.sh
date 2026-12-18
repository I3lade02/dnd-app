#!/usr/bin/env bash
# test.sh – spustí všechny testy headless (unit + integrační). Exit code 1 při selhání.
# Použití: scripts/test.sh [--filter=attack] [--no-integration]
set -euo pipefail
source "$(dirname "$0")/godot_path.sh"
cd "$PROJECT_ROOT"
# Import obnoví cache tříd (class_name) v .godot/ – nutné po čerstvém klonu.
"$GODOT" --headless --path "$PROJECT_ROOT" --import >/dev/null 2>&1 || true
EXTRA=("--integration")
FILTER=()
for a in "$@"; do
  case "$a" in
    --no-integration) EXTRA=() ;;
    *) FILTER+=("$a") ;;
  esac
done
"$GODOT" --headless --path "$PROJECT_ROOT" --script res://tests/run_tests.gd -- ${EXTRA[@]+"${EXTRA[@]}"} ${FILTER[@]+"${FILTER[@]}"}
