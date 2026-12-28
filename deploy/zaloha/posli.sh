#!/bin/sh
# posli.sh – odesílatel (CronJob dnd-zaloha na uzlu s daty): sbalí /data (jen pro čtení) a pošle příjemci.
# Přihlašovací tokeny (tokens.json) do zálohy nepatří – po obnově se lidé znovu přihlásí heslem.
# Adresu bere z proměnných služby, takže nepotřebuje DNS ani výjimku v síťové politice pro něj.
DATA="${DATA_DIR:-/data}"
HOST="${DND_ZALOHY_SERVICE_HOST:?chybí adresa služby dnd-zalohy}"
PORT="${DND_ZALOHY_SERVICE_PORT:-9000}"
cd "$DATA" || exit 1
pokus=1
while [ "$pokus" -le 6 ]; do
  # Seznam přes find: --exclude nemá každý busybox. Jména souborů na serveru mezery neobsahují.
  # shellcheck disable=SC2046
  odp="$(tar -czf - $(find . -type f ! -path './pred-obnovou-*' ! -name tokens.json ! -name '*.tmp' ! -name '*.part') | nc -w 20 "$HOST" "$PORT")"
  echo "pokus $pokus: $odp"
  case "$odp" in OK*) exit 0 ;; esac
  pokus=$((pokus + 1))
  sleep "${CEKEJ:-10}"
done
exit 1
