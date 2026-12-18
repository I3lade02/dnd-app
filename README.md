# Tabletop – virtuální stůl pro hry kompatibilní s 5E (SRD 5.2.1)

**Rychlý start:**
1. Nainstaluj Godot 4.7.2 (stačí rozbalit do `~/Downloads` nebo `/Applications`).
2. `scripts/run_local.sh` – spustí server (`--dev`) a tři okna: DM, hrac1, hrac2 (všichni rovnou v „Demo kampani“).
3. Hráči: záložka Postavy → „Vzít si“ (nebo „+ Vytvořit postavu“ – DM ji schválí).
4. DM: záložka Souboje → „Hlídka goblinů“ → „Spustit souboj“ – hraje se.
5. Prohlížeč: `scripts/export_web.sh`, `scripts/run_local.sh` a `scripts/serve_web.sh` → http://localhost:8060/?dev=hrac1

---

Aplikace pro vypravěče (DM) a hráče: kampaně, mapy, postavy a tahový souboj na mřížce podle pravidel 2024
(SRD 5.2.1). Jeden projekt Godot 4.7.2 (GDScript) běží ve dvou rolích: autoritativní headless server
(`--server`) a klient (desktop + web). Komunikace přes WebSocket a JSON zprávy.

V horní liště souboje, průzkumu i režimu stolu přepneš **Animace** mezi 1×, 2× a vypnuto.
**Zvuk** ovládáš zvlášť. Při prvním spuštění dema se třemi okny má zvuk zapnutý jen DM.
Pro hru v jednom okně vyber na úvodní obrazovce **Hrát lokálně bez serveru**.

Podrobnosti: [PROGRESS.md](PROGRESS.md) (stav), [DECISIONS.md](DECISIONS.md) (rozhodnutí),
[DEPLOY.md](DEPLOY.md) (nasazení), [LICENSE-SRD.md](LICENSE-SRD.md) (licence obsahu).

## Testy

```
scripts/test.sh                  # všechny testy
scripts/test.sh --no-integration # jen jednotkové
```

UI testy s okny a screenshoty: `tools/ui_shots.gd` (lokální režim), `tools/ui_bot.gd` (DM/hráč přes server),
`tools/web_check.py` (webový build v headless Chrome). Viz PROGRESS.md.

## Struktura

- `rules/` – čisté jádro pravidel (bez UI a sítě), deterministické
- `data/srd/` – obsah SRD 5.2.1 (JSON), `data/demo/` – demo kampaň
- `server/` – server (auth, kampaně, příkazy, viditelnost)
- `net/` – protokol a transport
- `client/` – UI kreslené kódem
- `tests/` – testy (`test_*.gd`, `integration/`)
- `scripts/` – spouštění, export, nasazení
- `deploy/` – Dockerfile, nginx, k8s manifesty
- `tools/` – kontrola skriptů, validátor obsahu, UI testy
