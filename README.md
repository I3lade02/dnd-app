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
Pro hru v jednom okně vyber na úvodní obrazovce **Hrát na tomto počítači**.

Podrobnosti: [PROGRESS.md](PROGRESS.md) (stav), [DECISIONS.md](DECISIONS.md) (rozhodnutí),
[DEPLOY.md](DEPLOY.md) (nasazení), [LICENSE-SRD.md](LICENSE-SRD.md) (licence obsahu).

## Výprava na jeden večer

Jako DM otevři **Výpravy → Nová výprava**. Vyber, kdo přijde hrát, případně téma, místo, délku a obtížnost, a appka poskládá zápletku,
namaluje mapu a rozmístí nepřátele. Příběh, mapu i souboje můžeš přehodit zvlášť a všechny texty přepsat. Po uložení najdeš výpravu
v sekci **Výpravy** (scénář, „Začít průzkum“), její souboje jdou spustit rovnou z průzkumu.

## Kořist a obchody

Sekce **Obchody a kořist**. Po souboji klikni na **Vygenerovat kořist**: appka navrhne mince, zbraně a drobnosti podle toho, kdo padl. Uprav ji
a zveřejni, hráči si věci rozeberou sami a peníze se rozdělí rovným dílem. Odměnu výpravy pošleš stejnou cestou z jejího scénáře.

**Nový obchod**: vyber druh (kovář, kupec, alchymista, magie, chrám) a velikost místa, zboží a ceny se doplní podle SRD. Dokud ho neotevřeš,
hráči o něm nevědí. V otevřeném nakupují i prodávají za svoje postavy sami.

## Úrovně a monstra

Postavy jdou od 1. do 10. úrovně, kouzla do 5. kruhu, monstra do CR 17. Na další úroveň postoupí hráč sám, jakmile má dost XP
(DM je rozdává na záložce Postavy), nebo ji DM přidá kdykoli. Draci, upír, aboleth a jednorožec mají **legendární akce**: po tahu někoho jiného vyskočí DM okno
s nabídkou, „Ne“ si akci nechá na později.

## Monstra na autopilota

V souboji má DM dole **Zahraj za mě**: appka dohraje tah monstra, které je na tahu. V nabídce **Autopilot** zapneš, která monstra hraje sama
pořád, u jednotlivého tvora jde vybrat i taktika. Převzít tah můžeš kdykoli, stačí udělat vlastní akci. Bez autopilota se nic nemění.

## Cestování a herní čas

V sekci **Svět** postav družinu na mapu (**Postavit družinu**), vyber cíl a klikni na **Vyrazit**. Appka spočítá trasu podle terénu, posune čas,
hodí na orientaci, sběr jídla a setkání a ohlídá zásoby (Rations v inventáři). **Utábořit se** je dlouhý odpočinek s noční hlídkou. Setkání
s nepřáteli proměníš tlačítkem **Připravit souboj** v hotovou mapu.

Kouzla a kletby delší než souboj najdeš na kartě postavy v oddílu **Trvající účinky**. S herním časem samy skončí. Vlastní kletbu nebo nemoc
tam přidá DM.

## Jak připravit mapu

Jako DM otevři **Mapy → Nová mapa → Podklad → Nahrát obrázek nebo UVTT…**.

- **Universal VTT** je nejrychlejší cesta. V Dungeondraftu nebo Dungeon Alchemistu vyexportuj mapu
  jako `.dd2vtt` nebo `.uvtt`. Otevři soubor v editoru, zkontroluj mřížku a klikni na **Použít obrázek**.
  Zdi, dveře a světla se přenesou ze souboru.
- **Obrázek** z Inkarnate, Meshy nebo vlastní mapu načti jako PNG, JPEG či WebP. V nástroji **Mřížka**
  přetáhni obdélník přes 3 × 3 vytištěná políčka. U obrázku bez mřížky zadej počet sloupců a řádků
  a klikni na **Rozpočítat**. Potvrď **Použít obrázek**, obkresli **Zdi** a kliknutím na zeď přidej **Dveře**.
  S Altem můžeš kreslit i mimo průsečíky mřížky.

Nástroj **Světla** nastaví okolní světlo (jasno, šero, tma) a zdroje na mapě. Ve tmě hráči vidí jen to,
co je osvětlené, co mají v dosahu darkvision nebo kam dosvítí jejich pochodeň. Za hry osvětlení mění DM
tlačítkem **Světlo** (souboj) nebo **Osvětlení…** (průzkum), hráč si rozsvítí u své postavy.

Doplň **Spawny** pro družinu. V nástroji **Výhled** vyzkoušej testovací oko u zavřených dveří.
Klikni na **Uložit** a v seznamu map na **Začít průzkum**. Pro přenos obrázku se zdmi použij
**Export .zip** a **Import .zip**. Samotný JSON obrázek neobsahuje.

U stažených map zkontroluj licenci. Mapy určené jen pro soukromé hraní nedávej do veřejného repozitáře.
Do podkladu nepiš tajné poznámky. Hráč si může v mezipaměti otevřít celý obrázek i pod mlhou.

**Ukázka** „Goblinní doupě“ se vytvoří s novou demo kampaní. Pokud už máš rozehráno, spusť
`DEV_DATA_DIR="$HOME/dnd-app-data-maps-v2" scripts/run_local.sh` pro samostatné demo bez smazání uložené hry.

### Vlastní mapa světa

V záložce **Svět** vyber **Nahrát obrázek…**, zvol PNG, JPEG nebo WebP a klikni na **Uložit**.
Piny se přenesou i při výměně obrázku. Hráčům se zobrazí okolí míst označených **Hráči ho znají**.
Po odkrytí prvního pinu se jim do mezipaměti stáhne celý obrázek. Tlačítko **Vrátit terén**
znovu zobrazí původní terén včetně ručních úprav.

## Testy

```
scripts/test.sh                  # všechny testy
scripts/test.sh --no-integration # jen jednotkové
```

UI testy s okny a screenshoty: `tools/ui_shots.gd` (lokální režim), `tools/ui_bot.gd` (DM/hráč přes server),
`tools/ui_classes.gd` (povolání), `tools/ui_high_levels.gd` (úrovně 6–10, draci), `tools/ui_light.gd` (osvětlení), `tools/ui_zones.gd` (oblasti kouzel), `tools/ui_handout.gd` (handouty), `tools/ui_items.gd` (vybavení), `tools/web_check.py` (webový build v headless Chrome). Viz PROGRESS.md.

## Struktura

- `rules/` – čisté jádro pravidel (bez UI a sítě), deterministické
- `data/srd/` – obsah SRD 5.2.1 (JSON), `data/demo/` – demo kampaň
- `server/` – server (auth, kampaně, příkazy, viditelnost)
- `net/` – protokol a transport
- `client/` – UI kreslené kódem
- `tests/` – testy (`test_*.gd`, `integration/`)
- `scripts/` – spouštění, export, nasazení
- `deploy/` – Dockerfile, nginx, k8s manifesty
- `tools/` – kontrola skriptů, validátor obsahu, UI testy, zátěžové testy soubojů a serveru (`fuzz_combat.gd`, `fuzz_server.gd`)
