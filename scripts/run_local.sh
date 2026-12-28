#!/usr/bin/env bash
# run_local.sh – ranní test: spustí vývojový server (--dev, demo kampaň, uživatelé bez hesel) a tři okna
# klienta: DM (vlevo), hrac1 a hrac2 (vpravo nad sebou). Ctrl+C vše ukončí.
# Použití: scripts/run_local.sh [--fresh] [--table]
#   --fresh smaže vývojová data a začne znovu, --table otevře navíc okno „režim stolu“ (mapa pro TV)
#   PORT (výchozí 9080), DEV_DATA_DIR (výchozí ~/dnd-app-data-dev – odděleně od ostrých dat)
set -euo pipefail
source "$(dirname "$0")/godot_path.sh"
PORT="${PORT:-9080}"
DEV_DATA_DIR="${DEV_DATA_DIR:-$HOME/dnd-app-data-dev}"
FRESH=0
TABLE=0
for a in "$@"; do
  case "$a" in
    --fresh) FRESH=1 ;;
    --table) TABLE=1 ;;
    *) sed -n '2,6p' "$0"; exit 2 ;;      # neznámý přepínač (i --help) nesmí nic spustit
  esac
done
if [[ $FRESH == 1 ]]; then
  echo "Mažu vývojová data v $DEV_DATA_DIR"
  rm -rf "$DEV_DATA_DIR"
fi
mkdir -p "$DEV_DATA_DIR"

# Import projektu (první spuštění / nové skripty)
"$GODOT" --headless --path "$PROJECT_ROOT" --import >/dev/null 2>&1 || true

PIDS=()
cleanup() {
  echo; echo "Ukončuji…"
  for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done
  wait 2>/dev/null || true
}
trap cleanup EXIT INT TERM

"$GODOT" --headless --path "$PROJECT_ROOT" -- --server --dev --port="$PORT" --data-dir="$DEV_DATA_DIR" &
PIDS+=($!)

# Počkej, až server poslouchá
for i in $(seq 1 60); do
  if python3 -c "import socket,sys; s=socket.socket(); s.settimeout(0.3); sys.exit(0 if s.connect_ex(('127.0.0.1',$PORT))==0 else 1)"; then
    break
  fi
  sleep 0.5
done

URL="ws://127.0.0.1:$PORT"
i=0
for user in dm hrac1 hrac2; do
  "$GODOT" --path "$PROJECT_ROOT" -- --server-url="$URL" --dev-user="$user" --tile="$i/3" &
  PIDS+=($!)
  i=$((i+1))
  sleep 0.7
done

if [[ $TABLE == 1 ]]; then
  "$GODOT" --path "$PROJECT_ROOT" -- --server-url="$URL" --dev-user=dm --view=table &
  PIDS+=($!)
fi

echo "Běží: server ($URL) + okna dm, hrac1, hrac2. Ctrl+C ukončí vše."
echo "Další hráč: \"$GODOT\" --path \"$PROJECT_ROOT\" -- --server-url=$URL --dev-user=hrac3"
wait "${PIDS[0]}"
