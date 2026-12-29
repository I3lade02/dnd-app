#!/usr/bin/env bash
# deploy.sh – nasadí Tabletop na k3s cluster přes kubectl (namespace dnd).
# Předpoklad: kubectl na Macu je nastavený na cluster; image jsou na uzlu (deploy/build_images.sh, pak deploy/nahraj.sh).
# Nejdřív ověří, že image na uzlu opravdu jsou. Nasazení totiž starou verzi vypne dřív, než spustí novou.
# Použití: deploy/deploy.sh [--tag=<verze>] [--bez-kontroly]   (výchozí tag z build/IMAGE_TAG)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
TAG="$(cat build/IMAGE_TAG 2>/dev/null || true)"
KONTROLA=1
for a in "$@"; do
  case "$a" in
    --tag=*) TAG="${a#--tag=}" ;;
    --bez-kontroly) KONTROLA=0 ;;
    *) echo "Neznámý argument: $a"; exit 1 ;;
  esac
done
[[ "$TAG" =~ ^[A-Za-z0-9_.-]+$ ]] || { echo "Chybí tag image – spusť deploy/build_images.sh nebo zadej --tag=<verze>."; exit 1; }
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
UZEL="$(sed -n 's/^ *kubernetes.io\/hostname: *//p' deploy/k8s/deployment.yaml | head -1)"

duvody() {   # proč kontejnery čekají (ErrImageNeverPull, CrashLoopBackOff…), každý důvod na řádek
  kubectl -n dnd get pods "$@" -o jsonpath='{range .items[*].status.containerStatuses[*]}{.state.waiting.reason}{"\n"}{end}' 2>/dev/null || true
}

chybi_image() {
  echo
  echo "Na uzlu $UZEL chybí image s tagem $TAG. Nahraj ji a zkus to znovu:"
  echo "  deploy/nahraj.sh --tag=$TAG"
  echo "  deploy/deploy.sh --tag=$TAG"
}

kubectl apply -f "$TMP/namespace.yaml"

if [[ "$KONTROLA" == 1 ]]; then
  # Zkušební pod na stejném uzlu se stejnými image jen spustí „true“. Běžící verze se nedotkne.
  echo "== Kontrola, že image $TAG jsou na uzlu $UZEL"
  cat > "$TMP/kontrola.pod" <<YAML
apiVersion: v1
kind: Pod
metadata:
  name: dnd-kontrola-image
  namespace: dnd
  labels: { app: dnd-kontrola }
spec:
  restartPolicy: Never
  automountServiceAccountToken: false
  terminationGracePeriodSeconds: 0
  nodeSelector: { kubernetes.io/hostname: $UZEL }
  containers:
    - { name: web, image: "ghcr.io/i3lade02/dnd-web:$TAG", imagePullPolicy: Never, command: ["true"] }
    - { name: server, image: "ghcr.io/i3lade02/dnd-server:$TAG", imagePullPolicy: Never, command: ["true"] }
YAML
  kubectl -n dnd delete pod dnd-kontrola-image --ignore-not-found --wait=true >/dev/null
  kubectl apply -f "$TMP/kontrola.pod" >/dev/null
  VYSLEDEK="nevím"
  for _ in $(seq 45); do
    FAZE="$(kubectl -n dnd get pod dnd-kontrola-image -o jsonpath='{.status.phase}' 2>/dev/null || true)"
    if [[ "$FAZE" == "Succeeded" ]]; then VYSLEDEK="ok"; break; fi
    if duvody -l app=dnd-kontrola | grep -q "ErrImageNeverPull"; then VYSLEDEK="chybí"; break; fi
    if [[ "$FAZE" == "Failed" ]]; then break; fi
    sleep 1
  done
  kubectl -n dnd delete pod dnd-kontrola-image --ignore-not-found --wait=false >/dev/null
  case "$VYSLEDEK" in
    ok) echo "   v pořádku" ;;
    chybí) chybi_image; echo "Běžící verze zůstala beze změny."; exit 2 ;;
    *) echo "Kontrola nedoběhla (uzel $UZEL nejede?). Běžící verze zůstala beze změny."
       echo "Podívej se: kubectl get nodes   Nasadit i tak: deploy/deploy.sh --tag=$TAG --bez-kontroly"; exit 2 ;;
  esac
fi

kubectl apply -f "$TMP/"

for _ in $(seq 60); do
  if kubectl -n dnd rollout status deploy/dnd --timeout=5s 2>/dev/null; then HOTOVO=1; break; fi
  D="$(duvody -l app=dnd)"
  if grep -qE "ErrImageNeverPull|ErrImagePull|ImagePullBackOff|InvalidImageName" <<<"$D"; then chybi_image; exit 2; fi
  if grep -q "CreateContainerConfigError" <<<"$D"; then
    echo "Kontejner nejde vytvořit – nejspíš chybí Secret dnd-vstup (viz DEPLOY.md)."; kubectl -n dnd describe pod -l app=dnd | tail -12; exit 2
  fi
  if grep -q "CrashLoopBackOff" <<<"$D"; then
    echo "Nová verze padá při startu. Poslední řádky logu serveru:"; kubectl -n dnd logs deploy/dnd -c server --tail=30 || true
    echo "Zpátky na předchozí verzi: kubectl -n dnd rollout undo deploy/dnd"; exit 2
  fi
  echo "   čekám na start…"
done
if [[ -z "${HOTOVO:-}" ]]; then
  echo "Nová verze do 5 minut nenaběhla. Podrobnosti: kubectl -n dnd describe pod -l app=dnd"; exit 2
fi
kubectl -n dnd get pods -o wide
HOST="$(kubectl -n dnd get ingress dnd -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
echo
echo "Nasazeno (tag $TAG)."
if [[ -n "$HOST" ]]; then echo "URL: https://$HOST"; else echo "URL: https://dnd.<tvůj-tailnet>.ts.net (ingress se ještě může připravovat)"; fi
