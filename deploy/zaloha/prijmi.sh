#!/bin/sh
# prijmi.sh – příjemce záloh (běží v Podu dnd-zalohy na jiném uzlu než data). Spouští ho `nc -ll -e` pro každé
# spojení: ze stdin uloží archiv, ověří ho, uklidí staré a na stdout odpoví OK / CHYBA.
# Zůstává DENNICH posledních záloh a k tomu TYDENNICH pondělních.
DIR="${ZALOHY_DIR:-/zalohy}"
DENNICH="${DENNICH:-14}"
TYDENNICH="${TYDENNICH:-8}"
cd "$DIR" || { echo "CHYBA: složka $DIR"; exit 1; }
tmp=".prijem-$$"
trap 'rm -f "$tmp"' EXIT
cat > "$tmp"
if ! gzip -t "$tmp" 2>/dev/null || ! tar -tzf "$tmp" 2>/dev/null | grep -q '^\./users\.json$'; then
  echo "CHYBA: neúplný nebo cizí archiv"
  exit 1
fi
cil="dnd-$(date +%Y-%m-%d_%H%M%S).tar.gz"
mv "$tmp" "$cil"
i=0
t=0
for f in $(ls -1r dnd-*.tar.gz); do
  i=$((i + 1))
  [ "$i" -le "$DENNICH" ] && continue
  den="${f#dnd-}"
  den="${den%%_*}"
  if [ "$(date -d "$den" +%u 2>/dev/null)" = "1" ] && [ "$t" -lt "$TYDENNICH" ]; then
    t=$((t + 1))
    continue
  fi
  rm -f "$f"
done
echo "OK $cil $(wc -c < "$cil") B, celkem $(ls -1 dnd-*.tar.gz | wc -l)"
