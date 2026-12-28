#!/usr/bin/env bash
# zaloha.sh – noční zálohy Tabletopu na jiný uzel clusteru (viz deploy/zaloha/zaloha.yaml).
# Použití:
#   deploy/zaloha.sh nasad              nasadí příjemce (node5) a noční CronJob (node4)
#   deploy/zaloha.sh ted                spustí zálohu hned a počká na výsledek
#   deploy/zaloha.sh seznam             vypíše uložené zálohy
#   deploy/zaloha.sh stahni [soubor]    stáhne zálohu na Mac do ~/dnd-zalohy (bez jména nejnovější)
#   deploy/zaloha.sh obnov <archiv>     obnoví data ze staženého archivu (server mezitím stojí; ptá se)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
NS="dnd"
K="kubectl -n $NS"
CIL="${ZALOHY_MAC:-$HOME/dnd-zalohy}"

pripojeni() {
  command -v kubectl >/dev/null || { echo "Chybí kubectl."; exit 1; }
  kubectl version --request-timeout=5s >/dev/null 2>&1 || { echo "kubectl se nepřipojí ke clusteru (Tailscale? kubeconfig?)."; exit 1; }
}

seznam() { $K exec deploy/dnd-zalohy -- sh -c 'cd /zalohy && ls -1 dnd-*.tar.gz 2>/dev/null' ; }

case "${1:-}" in
  nasad)
    pripojeni
    $K create configmap dnd-zaloha-skripty --from-file=deploy/zaloha/prijmi.sh --from-file=deploy/zaloha/posli.sh \
      --dry-run=client -o yaml | kubectl apply -f -
    kubectl apply -f deploy/zaloha/zaloha.yaml
    $K rollout restart deploy/dnd-zalohy
    $K rollout status deploy/dnd-zalohy --timeout=180s
    echo "Hotovo. Zálohuje se každý den ve 4:23. Vyzkoušej: deploy/zaloha.sh ted"
    ;;
  ted)
    pripojeni
    JOB="dnd-zaloha-rucne-$(date +%H%M%S)"
    $K create job "$JOB" --from=cronjob/dnd-zaloha
    $K wait --for=condition=complete "job/$JOB" --timeout=300s || { $K logs "job/$JOB" || true; echo "Záloha se nepovedla."; exit 1; }
    $K logs "job/$JOB"
    ;;
  seznam)
    pripojeni
    $K exec deploy/dnd-zalohy -- sh -c 'cd /zalohy && ls -lh dnd-*.tar.gz && df -h /zalohy | tail -1'
    ;;
  stahni)
    pripojeni
    F="${2:-$(seznam | tail -1)}"
    [[ "$F" =~ ^dnd-[0-9_-]+\.tar\.gz$ ]] || { echo "Neplatné jméno zálohy: $F"; exit 1; }
    mkdir -p "$CIL"
    $K exec deploy/dnd-zalohy -- cat "/zalohy/$F" > "$CIL/$F"
    gzip -t "$CIL/$F"
    echo "Staženo: $CIL/$F ($(du -h "$CIL/$F" | cut -f1))"
    ;;
  obnov)
    F="${2:-}"
    [[ -f "$F" ]] || { echo "Zadej stažený archiv: deploy/zaloha.sh obnov ~/dnd-zalohy/dnd-….tar.gz"; exit 1; }
    gzip -t "$F" && tar -tzf "$F" | grep -q '^\./users\.json$' || { echo "Tohle není záloha Tabletopu."; exit 1; }
    pripojeni
    echo "Obnova z $F: server se zastaví, současná data se přesunou do /data/pred-obnovou-… a nahradí zálohou."
    read -r -p "Napiš ANO pro pokračování: " ODP
    [[ "$ODP" == "ANO" ]] || { echo "Zrušeno."; exit 1; }
    zpet() { $K delete pod dnd-obnova --ignore-not-found --wait=false >/dev/null 2>&1 || true; $K scale deploy/dnd --replicas=1; }
    trap zpet EXIT
    $K scale deploy/dnd --replicas=0
    $K wait --for=delete pod -l app=dnd --timeout=120s || true
    kubectl apply -f deploy/zaloha/obnova-pod.yaml
    $K wait --for=condition=Ready pod/dnd-obnova --timeout=120s
    $K exec -i dnd-obnova -- sh -c 'set -e; cd /data; cat > .obnova.tgz; gzip -t .obnova.tgz
      stare="pred-obnovou-$(date +%Y%m%d-%H%M%S)"; mkdir "$stare"
      for x in *; do case "$x" in pred-obnovou-*) ;; *) mv "$x" "$stare/";; esac; done
      tar -xzf .obnova.tgz; rm -f .obnova.tgz; ls -la' < "$F"
    echo "Data obnovena. Server se spouští; všichni se znovu přihlásí heslem."
    echo "Až ověříš, že je vše v pořádku, můžeš smazat složku /data/pred-obnovou-…"
    ;;
  *)
    sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
    ;;
esac
