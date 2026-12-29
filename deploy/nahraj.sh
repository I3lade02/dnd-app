#!/usr/bin/env bash
# nahraj.sh – dostane image z Dockeru na Macu přímo do k3s na uzlu, kde appka běží (deployment má imagePullPolicy: Never,
# takže si ji uzel odnikud nestáhne). Heslo pro sudo zadáš sám, skript ho nikam neukládá.
# Pořadí: deploy/build_images.sh → deploy/nahraj.sh → deploy/deploy.sh
# Použití: deploy/nahraj.sh [--uzel=uzivatel@node4] [--tag=<verze>]
#   Uzel stačí zadat jednou, zapamatuje se v build/UZEL (mimo git). Výchozí je node4, tag z build/IMAGE_TAG.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
TAG="$(cat build/IMAGE_TAG 2>/dev/null || true)"
UZEL="$(cat build/UZEL 2>/dev/null || true)"
for a in "$@"; do
  case "$a" in
    --tag=*) TAG="${a#--tag=}" ;;
    --uzel=*) UZEL="${a#--uzel=}" ;;
    *) echo "Neznámý argument: $a"; exit 1 ;;
  esac
done
UZEL="${UZEL:-node4}"
[[ "$TAG" =~ ^[A-Za-z0-9_.-]+$ ]] || { echo "Chybí tag image – spusť deploy/build_images.sh nebo zadej --tag=<verze>."; exit 1; }
[[ "$UZEL" =~ ^[A-Za-z0-9_.@-]+$ && "$UZEL" != -* ]] || { echo "Divné jméno uzlu: $UZEL"; exit 1; }
REG="ghcr.io/i3lade02"
WEB="$REG/dnd-web:$TAG"
SRV="$REG/dnd-server:$TAG"

command -v docker >/dev/null || { echo "Chybí docker (Docker Desktop / colima)."; exit 1; }
for i in "$WEB" "$SRV"; do
  docker image inspect "$i" >/dev/null 2>&1 || { echo "V Dockeru není $i – nejdřív deploy/build_images.sh."; exit 1; }
done

SOUBOR="dnd-$TAG.tar"
mkdir -p build/images
echo "== Balím $TAG → build/images/$SOUBOR"
docker save --platform linux/arm64 "$WEB" "$SRV" -o "build/images/$SOUBOR" 2>/dev/null || docker save "$WEB" "$SRV" -o "build/images/$SOUBOR"

echo "== Kopíruju na $UZEL"
scp "build/images/$SOUBOR" "$UZEL:$SOUBOR"

echo "== Import do k3s (heslo pro sudo na uzlu zadej sám)"
# Všechno v jednom přihlášení, ať se sudo ptá jen jednou. Na konci zkontroluje, že jsou tam obě image.
ssh -t "$UZEL" "sudo k3s ctr images import \"\$HOME/$SOUBOR\" && rm -f \"\$HOME/$SOUBOR\" && test \"\$(sudo k3s ctr images ls -q | grep -c '/dnd-.*:$TAG\$')\" -ge 2" \
  || { echo "Import se nepovedl. Soubor zůstal v build/images/$SOUBOR, příkaz můžeš spustit znovu."; exit 1; }

echo "$UZEL" > build/UZEL
echo "Hotovo, $TAG je na $UZEL. Teď: deploy/deploy.sh"
