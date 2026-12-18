# PROGRESS.md – stav projektu Tabletop

Poslední aktualizace: 2026-12-18

## Hotovo

- **M0 – Setup**: projekt Godot 4.7.2 (`project.godot`, `main.tscn`, `main.gd` přepíná `--server` / klient),
  testovací runner (`tests/run_tests.gd`, `scripts/test.sh`), kontrola kompilace všech skriptů
  (`tools/check_scripts.gd`).
- **M1 – Jádro pravidel** (`rules/`): kostky, vlastnosti, stavy (všech 15), tvor, mřížka (pohyb, výhled, krytí,
  oblasti), stav souboje, události + EventApplier, krokový resolver s pauzou pro reakce a fyzické kostky,
  akce (útok včetně grapple/shove a 8 mastery, pohyb s příležitostnými útoky, malé akce, kouzla 6.7),
  koncentrace, záchrany proti smrti, replay, undo, tvorba postav, matematika encounterů.
  Testy: 126 jednotkových testů, všechny procházejí.

## Rozpracováno / zbývá

- M2 – data a demo obsah (mapa „Goblinní doupě“, encounter „Hlídka goblinů“, validace obsahu, tabulky jmen)
- M3 – UI souboje (hot-seat)
- M4 – síť (server, auth, kampaně, viditelnost, reconnect)
- M5 – nástroje DM
- M6 – tvorba postavy v UI
- M7 – příprava nasazení

## Známé chyby

- zatím žádné známé

## Jak spustit testy

```
scripts/test.sh                 # všechny testy (i integrační)
scripts/test.sh --no-integration
scripts/test.sh --filter=mastery
```

## Otevřené otázky – rozhodne uživatel (kap. 15)

- Grafický styl (teď placeholdery kreslené kódem).
- Finální název aplikace (pracovně „Tabletop“).
- Hra naživo u stolu vs. online (aplikace umí obojí).
- Cíl nasazení (připraveno pro k8s na pi-cluster, viz DEPLOY.md).
- Výchozí režim kostek (teď digitální; fyzické si zapne hráč).
- AI pomocník později (v1 bez AI).
