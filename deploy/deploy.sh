#!/usr/bin/env bash
# deploy.sh – nasadí Tabletop na k3s cluster přes kubectl (namespace dnd).
# Předpoklad: kubectl na Macu je nastavený na cluster; image s tagem existují (deploy/build_images.sh).
# Použití: deploy/deploy.sh [--tag=<verze>]   (výchozí tag z build/IMAGE_TAG)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
TAG="$(cat build/IMAGE_TAG 2>/dev/null || true)"
for a in "$@"; do
  case "$a" in
    --tag=*) TAG="${a#--tag=}" ;;
    *) echo "Neznámý argument: $a"; exit 1 ;;
  esac
done
[[ -n "$TAG" ]] || { echo "Chybí tag image – spusť deploy/build_images.sh nebo zadej --tag=<verze>."; exit 1; }
command -v kubectl >/dev/null || { echo "Chybí kubectl – viz DEPLOY.md (alternativa přes ~/pi-cluster)."; exit 1; }
kubectl version --request-timeout=5s >/dev/null 2>&1 || { echo "kubectl se nepřipojí ke clusteru (Tailscale? kubeconfig?)."; exit 1; }

# Ochrana: server na clusteru nikdy s --dev
if grep -qE -- '^[^#]*--dev' deploy/k8s/deployment.yaml; then
  echo "STOP: deployment.yaml obsahuje --dev. To se na cluster nesmí."; exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cp deploy/k8s/*.yaml "$TMP/"
sed -i.bak "s/IMAGE_TAG/$TAG/g" "$TMP/deployment.yaml" && rm -f "$TMP"/*.bak

kubectl apply -f "$TMP/namespace.yaml"
kubectl apply -f "$TMP/"
kubectl -n dnd rollout status deploy/dnd --timeout=300s
kubectl -n dnd get pods -o wide
HOST="$(kubectl -n dnd get ingress dnd -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
echo
echo "Nasazeno (tag $TAG)."
if [[ -n "$HOST" ]]; then echo "URL: https://$HOST"; else echo "URL: https://dnd.<tvůj-tailnet>.ts.net (ingress se ještě může připravovat)"; fi
