#!/usr/bin/env bash
# build_images.sh – export webu a serveru + build arm64 image pro k3s cluster (Raspberry Pi 4).
# Volba A (výchozí): push do GHCR – ghcr.io/i3lade02/dnd-web:<tag> a dnd-server:<tag>
#   Předpoklad: jsi přihlášený `docker login ghcr.io` (token zadáváš sám, skript ho nikam neukládá).
# Volba B: --save → build/images/dnd-web-<tag>.tar a dnd-server-<tag>.tar pro import bez registru
#   (zkopírovat na uzly a `sudo k3s ctr images import <soubor>`).
# Použití: deploy/build_images.sh [--save] [--tag=<verze>]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
MODE="push"
TAG="$(git rev-parse --short HEAD 2>/dev/null || date +%Y%m%d%H%M)"
for a in "$@"; do
  case "$a" in
    --save) MODE="save" ;;
    --tag=*) TAG="${a#--tag=}" ;;
    *) echo "Neznámý argument: $a"; exit 1 ;;
  esac
done
REG="ghcr.io/i3lade02"
WEB="$REG/dnd-web:$TAG"
SRV="$REG/dnd-server:$TAG"

command -v docker >/dev/null || { echo "Chybí docker (Docker Desktop / colima)."; exit 1; }
docker info >/dev/null 2>&1 || { echo "Docker neběží – spusť Docker Desktop a zkus to znovu."; exit 1; }

echo "== Export webu a serveru"
scripts/export_web.sh
scripts/export_server.sh

if [[ "$MODE" == "push" ]]; then
  if ! grep -q "ghcr.io" "$HOME/.docker/config.json" 2>/dev/null; then
    echo "Nejsi přihlášený do ghcr.io. Přihlas se sám (token se zadá interaktivně, nikam ho neukládej do repa):"
    echo "  docker login ghcr.io -u i3lade02"
    echo "Nebo použij variantu bez registru: deploy/build_images.sh --save"
    exit 1
  fi
  echo "== Build + push $WEB a $SRV (linux/arm64)"
  docker buildx build --platform linux/arm64 -f deploy/Dockerfile.web -t "$WEB" --push .
  docker buildx build --platform linux/arm64 -f deploy/Dockerfile.server -t "$SRV" --push .
else
  mkdir -p build/images
  echo "== Build $WEB a $SRV (linux/arm64) → build/images/*.tar"
  docker buildx build --platform linux/arm64 -f deploy/Dockerfile.web -t "$WEB" --load .
  docker buildx build --platform linux/arm64 -f deploy/Dockerfile.server -t "$SRV" --load .
  docker save "$WEB" -o "build/images/dnd-web-$TAG.tar"
  docker save "$SRV" -o "build/images/dnd-server-$TAG.tar"
  ls -la build/images
fi
echo "$TAG" > build/IMAGE_TAG
echo "Hotovo. Tag: $TAG"
echo "Dál: deploy/nahraj.sh (dostane image na uzel) a pak deploy/deploy.sh"
