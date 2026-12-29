# PROGRESS.md – stav projektu Tabletop

Poslední aktualizace: 2026-12-29

## Hotovo

- **M0 – Setup**: projekt Godot 4.7.2 (`project.godot`, `main.tscn`, `main.gd` přepíná `--server` / klient),
  testovací runner (`tests/run_tests.gd`, `scripts/test.sh`), kontrola kompilace všech skriptů
  (`tools/check_scripts.gd`).
- **M1 – Jádro pravidel** (`rules/`): kostky, vlastnosti, stavy (všech 15), tvor, mřížka (pohyb, výhled, krytí,
  oblasti), stav souboje, události + EventApplier, krokový resolver s pauzou pro reakce a fyzické kostky,
  akce (útok včetně grapple/shove a 8 mastery, pohyb s příležitostnými útoky, malé akce, kouzla 6.7),
  koncentrace, záchrany proti smrti, replay, undo, tvorba postav, matematika encounterů.
  Testy jednotkové + integrační, všechny procházejí (viz níže).

- **M2 – Data**: validátor obsahu (`tools/validate_content.gd`, 0 chyb), demo mapa „Goblinní doupě“ (24×16,
  mlha, dveře, skrytá past, oblasti s textem), encounter „Hlídka goblinů“ (4 goblini – jeden skrytý – a vlk),
  demo kampaň s wiki, 4 předpřipravené postavy (Thorin, Pip, Mara, Elarin), tabulky jmen.
- **M3 – UI souboje**: mapa s obrázkem nebo čistou mřížkou, dveře, mlha a skryté pasti pro DM, tokeny (barva strany, iniciály, kroužek HP / stav u monster, stavy, aktivní, mrtví šedí),
  overlaye (dosah pohybu, cesta s cenou a varováním před příležitostným útokem, dosah útoku, cíle, náhled oblasti
  kouzla), kostka d20 s animací (zlatá 20, červená 1), přehrávač událostí (pohyb po polích, bliknutí, čísla
  zranění, „Vedle!“, otřes kamery při kritickém zásahu, rychlost 1×/2×/vyp), panel akcí s lokální validací,
  dialog reakcí s odpočtem a zadání fyzické kostky, log s filtrem a chat. Hot-seat: „Hrát na tomto počítači“ (dříve „Hrát lokálně bez serveru“).
- **M4 – Síť**: headless server (WebSocket), účty (hash hesla se solí, tokeny 30 dní, rate limit), kampaně a zvací
  kódy, append-only log událostí se snapshoty, filtr viditelnosti, reconnect s dohráním událostí, integrační test se
  třemi WebSocket boty.
- **M5 – Nástroje DM**: skrytý hod, žádost o hod (skryté DC), úprava HP / dočasných HP, stavy, přesun tokenu,
  skrýt/odkrýt, inspirace, spuštění Ready, přidání monstra kliknutím, odebrání, vrácení akce (undo), úprava
  posledního hodu, ukončení tahu / souboje (XP), dveře, mlha (odkrytí oblastí), nastavení (veřejné hody monster,
  timeout reakcí, vynucení digitálních kostek), pořadí iniciativy, odpočinky, XP, předměty, wiki, pozvánky.
- **M6 – Postavy**: průvodce tvorbou (druh, povolání, původ, standard array / point buy / hod 4d6 na serveru,
  bonus z původu, dovednosti, expertise, featy, fighting style, mastery, kouzla, Magic Initiate) s živou validací a
  náhledem, odeslání DM ke schválení (schválit / vrátit s poznámkou), karta postavy s poznámkami, předpřipravené
  postavy „Vzít si“.
- **M7 – Nasazení (připraveno, nic nenasazeno)**: `export_presets.cfg` (Web bez vláken, Linux Server arm64,
  macOS), skripty `run_local.sh`, `run_server.sh`, `export_web.sh`, `export_server.sh`, `export_mac.sh`,
  `serve_web.sh`, `deploy/` (Dockerfile.server, Dockerfile.web, nginx.conf, k8s manifesty, build_images.sh,
  deploy.sh), [DEPLOY.md](DEPLOY.md).
  **Ověřeno lokálně:** export webu, serveru (ELF arm64) i macOS aplikace; `run_local.sh` (server + 3 okna);
  webový klient v prohlížeči (headless Chrome) – přihlášení, kampaň i živý souboj přes `ws://…:9080`.
  **Neověřeno (nesmělo se):** build Docker image, nginx v kontejneru, nasazení na k3s.

- **M8 – Průzkum**: režim průzkumu (DM: Mapy » „Začít průzkum“) s volným pohybem tokenů, náhledem cesty,
  dveřmi, zámkem pohybu hráčů, štětcem mlhy (1 / 3×3 / 5×5), odkrýváním oblastí, panelem oblasti (text
  k přečtení „Poslat hráčům“, poznámka DM), NPC tokeny (i skryté) a generátorem rychlých NPC z tabulek;
  handouty všem / jednomu hráči (okno u hráče, seznam ve Wiki); žádost o hod; souboj spuštěný z průzkumu
  zachová pozice a po souboji se do průzkumu vrátí. **Editor map** (Mapy → Upravit / Nová mapa)
  používá formát v2, viz MAP-4. **Režim stolu** (`?view=table`, `--view=table`, `run_local.sh --table`).
- **M9 – Kampaň**: **postup na úroveň 2–3** (karta postavy » „Postoupit na úroveň“ při 300 / 900 XP, DM kdykoli;
  dialog ukáže HP, schopnosti, sloty a nové volby – Scholar, kniha kouzel, připravená kouzla – s kontrolou
  pravidel). Schopnosti úrovní 2–3: Action Surge, Tactical Mind (ručně), Champion (Improved Critical,
  Remarkable Athlete), Cunning Action, Steady Aim, Thief (Fast Hands), Channel Divinity (Divine Spark, Turn
  Undead), Life Domain (Disciple of Life, Preserve Life, kouzla domény), Scholar, Evoker (Evocation Savant,
  Potent Cantrip). Kouzla 2. kruhu: Scorching Ray, Shatter, Hold Person (opakovaná záchrana), Misty Step
  (cílení na pole), Aid, Lesser Restoration. **Encounter builder** (Souboje » + Nový encounter / Upravit):
  13 SRD monster s filtrem CR a hledáním, rozmístění klikem a tažením, pole družiny, živá obtížnost s pruhem
  rozpočtu, poznámky. **Sezení** (záložka Deník): zahájení s cílem, automatické shrnutí z logu (souboje,
  poražení, zranění, léčení, předměty, zlato, XP, kouzla, zdroje, postupy, mapy, handouty), recap DM pro všechny.
  **XP po souboji** rovným dílem. **Wiki** s druhy, odkazy a zpětnými odkazy, štítky, poznámkou DM, statblokem
  NPC, hledáním, mazáním; hráč vidí jen co postavy znají. Odpočinky obnovují nové zdroje dle SRD.
- **M10 – West Marches**: záložka **Termíny** (kalendář na 5 týdnů, klik přepíná „můžu / možná / nevím“,
  zvýraznění dnů, kdy může DM + aspoň N hráčů – N nastaví DM, výchozí 2; DM termín potvrdí s časem a poznámkou →
  oznámení v logu a v Deníku). **Nástěnka**: pověsti od DM (skryté / zveřejněné, odměna, poznámka DM), návrhy
  výprav od hráčů s přihlašováním „Chci jít“ a uzavřením, **downtime** (hráč pošle žádost za svou postavu – nákup,
  výroba, trénink, dopis NPC, pátrání; DM odpoví a může přidat/ubrat zlato, XP a předmět; žádost vidí jen autor
  a DM). **Svět**: mapa světa (obrázek nebo generátor terénu, štětec terénu 1/3×3/5×5, piny osada / tábor /
  doupě / ruina / místo / nebezpečí, odkaz do wiki, bezpečné místo, poznámka DM, odkrytí hráčům); hráč vidí jen
  odkryté piny a terén kolem nich. **Návrat do bezpečí**: při „Ukončit sezení…“ DM odškrtne, kdo zůstal venku
  a kde; postava je označená na kartě (DM ji může vrátit) a zmínka je ve shrnutí sezení. **Deník** ukazuje příští
  termín a „Co družina ví“ (známé záznamy wiki, úkoly první, klik otevře wiki).
- **M11 – Homebrew editor** (záložka **Homebrew**, jen DM): monstra, zbraně, zbroje, předměty, kouzla a podtřídy.
  Formulář nad JSON formátem z kap. 4 (monstrum: základ, vlastnosti, záchrany a dovednosti textem, odolnosti,
  schopnosti jako text, útoky se zraněním a zraněním navíc; kouzlo: cílení, oblast, účinek útok / záchrana se
  zraněním a stavem / léčení, zesílení vyšším slotem; podtřída: schopnosti po úrovních jako text a ruční zdroje
  s obnovou po krátkém / dlouhém odpočinku), přepínač na **JSON** pro cokoli dalšího, **kopie ze SRD**, živá
  kontrola stejnými pravidly jako server. Homebrew je ve stavu kampaně (ne v SRD datech) a engine kampaně ho vidí:
  monstra v encounter builderu a v souboji, zbraně a zbroje na kartě postavy, kouzla v seznamech povolání,
  **podtřída se volí při postupu na úroveň 3**. Karta postavy má **klikací počitadla zdrojů** (–/+, i během
  souboje). Dialog „Dát předmět“ nabízí výběr z obsahu. Použitou položku nelze smazat.
- **M12 – Kostky, animace a zvuky.** Hod s výhodou či nevýhodou ukazuje obě d20 a přeškrtne nepoužitou.
  Přirozená 20 svítí zlatě, jednička červeně. U zranění a léčení se zobrazují jednotlivé kostky a součet.
  Mapa přehrává kroky, výpady, úhyby, střely, plošná kouzla, zásahy, léčení a smrt. Zvuky vznikají přímo
  v klientovi. Horní lišta souboje, průzkumu i stolu má přepínače **Animace** (1×, 2×, vypnuto) a **Zvuk**.
  Nastavení se ukládá lokálně. Vypnutí animací, vrácení akce a nový snímek stavu ukončí rozehrané efekty.
  Při obnovení spojení se doplní log a režim stolu zachová pohled hráčů. DC u žádosti o hod vidí jen DM.

- **Portréty (po M12).** 83 portrétů z Meshy (monstra, postavy podle druhu/povolání/pohlaví, NPC podle povolání).
  Jsou na žetonech na mapě, v liště iniciativy, v panelu vybraného tvora, na kartách postav, v hlavičce karty
  postavy (kliknutím změna) a při tvorbě postavy. Rychlé NPC i homebrew monstrum si portrét vyberou.
  Testy `test_portraits.gd`.

- **Nové UI „Stůl“ (po M12).** Celá aplikace dostala jednotný vzhled: teplé tmavé dřevo, kožené panely,
  pergamenové hlavní tlačítko a jantarová barva jen pro výběr a „teď“. Kampaň má **boční navigaci**
  ve skupinách (Hra / Příběh / Mezi sezeními / Kampaň) místo řady záložek. Probíhající souboj nebo průzkum
  ukazuje panel s tlačítkem „Vrátit se“. Log a chat jsou v pravém panelu, který jde skrýt. Každá stránka má nadpis,
  jednu větu, co se na ní dělá, a jedno hlavní tlačítko. Prázdné sekce říkají, co udělat. Postavy jsou karty
  s velkým portrétem, životy a popisem. Přihlášení má vějíř portrétů, který se rozloží při otevření (jediná
  úvodní animace, s vypnutými animacemi stojí). Nadpisy už nejsou velkými písmeny. Na úzké obrazovce
  (telefon na výšku) se boční navigace změní na výběr sekce nahoře. Souboj, průzkum a tvorba postavy dají mapu
  nebo formulář nahoru a ovládání pod něj, chat se přepíná tlačítkem. Prohlídka všech obrazovek:
  `tools/ui_tour.gd` (snímky přihlášení, seznamu, každé sekce kampaně, tvorby, karty, editorů, průzkumu a souboje).

## Mapy v2 (větev `maps-v2`, zadání `dnd-mapy.txt`)

- **MAP-0 hotovo.** Větev `maps-v2`, oprava pojistky `--dev` v `deploy/deploy.sh`, `claude-session.md` v `.gitignore`.
- **MAP-1 hotovo.** Formát mapy v2 (`rules/map_data.gd`), TacticalGrid nad úsečkami (pohyb, výhled, krytí,
  plošná kouzla, dveře, okna, závěsy, bariéry, nepřístupná pole, velcí tvorové, nucený pohyb), převod v1 → v2
  (`rules/map_migration.gd`) všude, kde se mapa načítá, demo mapa v datech ve v2, validátor map v2, filtr pro
  hráče (tajné dveře = zeď, bez nebezpečí, mlha jako bitové masky). Nové testy `test_walls_movement`,
  `test_walls_los_cover`, `test_area_walls`, `test_map_migration` (srovnání se starou mřížkou na demo mapě).
- **MAP-2 hotovo.** Assety (obrázky map) na serveru podle sha256 (`server/asset_store.gd`), nahrávání po
  kouscích jen pro DM, stahování po kouscích s průběhem a pokračováním po výpadku, práva (DM vždy, hráč jen
  aktivní nebo viděné mapy), klientská cache `user://assets` s kontrolou sha256 (`client/asset_cache.gd`),
  lokální hra čte přímo z úložiště serveru. Test `test_assets` pokrývá také přenos mezi DM a hráčem.
- **MAP-3 hotovo.** Klient kreslí mapy v2: obrázek zarovnaný k mřížce (jen pod mřížkou), prázdná mapa barvou,
  terén, mřížka s přepínačem, zdi pro DM barevně (přepínač „Zdi“), na prázdné mapě pro všechny, ikony dveří
  s kliknutím (DM nabídka, hráč přepne), mlha jako textura s měkkými okraji (hráč i DM, „Pohled hráčů“).
  Průzkum, souboj, akční panel, náhled encounteru i přehled map čtou formát v2. Dlaždice a jejich nástroje
  jsou pryč. Snímky: `tools/ui_maps.gd` → `build/preview/maps-v2/`.
- **MAP-4 hotovo.** Nový editor map: podklad (obrázek, Universal VTT, prázdná mapa, výměna obrázku), zarovnání
  mřížky (tah přes N × M, šipky, počet políček), zdi (lomená čára, místnost, úpravy bodů, rozdělení, druh),
  dveře na zeď jedním klikem, terén štětcem 1 / 3×3 / 5×5, oblasti, pasti, spawny, výhled s testovacím okem,
  zpět / znovu, export a import .zip. Import UVTT a zmenšení obrázku do WebP (`client/map_import.gd`).
- **MAP-5 hotovo.** Dynamický výhled (`rules/vision.gd`): polygon viditelnosti z tokenů družiny, společný
  výhled (nastavení kampaně „Každý vidí jen očima svých postav“), prozkoumaná políčka událostí `fog_revealed`,
  cizí tvory a NPC hráč dostane jen ve výhledu. Výkon 60×60 / 372 zdí / 6 tokenů: 10,5 ms, z cache 0,23 ms.
- **MAP-6 hotovo.** Import Universal VTT (`.dd2vtt`, `.uvtt`, `.df2vtt`), nový podklad jeskyně z Meshy,
  37 úseček zdí, dveře do strážnice, pět oblastí s textem a upravená Hlídka goblinů. Návod je v README,
  záloha obrázků v DEPLOY. Nové demo vznikne v prázdném datovém adresáři, uložené kampaně se nepřepisují.
- **MAP-7 hotovo.** Ve Světě může DM nahrát, vyměnit nebo odebrat obrázek. Piny i ručně upravený terén zůstávají.
  Hráč smí stáhnout podklad po odkrytí prvního pinu. Rozložení editorů, mapy světa a lišty souboje se
  na úzkých displejích přizpůsobí dostupné šířce.

### Omezení map

- Hráč stahuje celý obrázek. Mlha zakrývá neznámou část na obrazovce, v cache je celý podklad dostupný.
  Poznámky DM, skryté pasti a neviditelné tvory filtruje server. Maskování obrázku na serveru zbývá do budoucna.
- Výhled zatím nepočítá světlo, tmu ani vidění ve tmě. Import UVTT vynechá `lights` a `environment`.
- Nepoužívané obrázky zůstávají na serveru. Automatické čištění zatím chybí.

## Jak ověřeno

- `scripts/test.sh` – 246 testů, všechny procházejí. Síťové testy zahrnují souboj tří klientů a obnovení
  spojení stolu přihlášeného přes účet DM. Ověřen je i přenos obrázku ve více zprávách přes WebSocket,
  průzkum s mlhou a přechod do souboje se zachováním pozice. `scripts/test.sh --filter=playback` ověřuje přehrávání událostí,
  kostky, rychlost, zvuky, vrácení akce a doplnění logu po výpadku.
- Godot 4.7.2 načetl všech 137 skriptů kontrolovaných přes `tools/check_scripts.gd`.
  `tools/validate_content.gd` hlásí 0 chyb. Lokální exporty M12 pro web, macOS a linuxový server arm64 prošly.
- `tools/ui_shots.gd` – UI test s oknem (lokální režim): kampaň, tvorba postavy, karta, souboj, pohyb, útoky,
  kouzla, reakce, zásahy DM. Snímky `05_roll_adv` a `05_roll_dis` mají předem dané výsledky 20 a 1.
  Lokální nástroje pro snímky vytvářejí vlastní demo ve výstupní složce. Uložená hra zůstane zachovaná.
- `tools/ui_explore.gd` – UI test s okny pro M8: průzkum, mlha, NPC, handout, souboj z průzkumu, editor map,
  režim stolu (screenshoty).
- `tools/ui_campaign.gd` – UI test s okny pro M9: encounter builder, wiki, sezení se shrnutím a recapem,
  postup na úroveň (dialogy, karta), Channel Divinity v akčním panelu (screenshoty).
- `tools/ui_marches.gd` – UI test s okny pro M10: mapa světa (DM editor i pohled hráče), plánovač se třemi
  hráči, nástěnka a downtime, konec sezení s návratem do bezpečí, Deník (screenshoty).
- `tools/ui_homebrew.gd` – UI test s okny pro M11: formuláře monstra, zbraně (kopie ze SRD), kouzla, podtřídy,
  JSON režim, homebrew monstrum v encounteru a v souboji, postup na úroveň 3 s homebrew podtřídou, počitadla.
- `tools/ui_bot.gd` – end-to-end test přes skutečný server: DM a hráč v samostatných oknech (žádost o hod,
  tvorba a schválení postavy, celý souboj z pohledu hráče s mlhou a skrytým goblinem).
- `tools/ui_maps.gd` – snímky map v2 (průzkum a souboj na prázdné mapě i na mapě s obrázkem, pohled DM se zdmi
  i bez nich, pohled hráče s mlhou, editor, import, podklad světa a návrat k terénu) do `build/preview/maps-v2/`.
  Ve stejné složce vzniká `goblinni-doupe.zip`. Nástroj ho načte jako novou mapu a ověří rozměry a zdi.
- `tools/ui_tour.gd` – prohlídka nového UI: `--resolution 1600x900` (desktop) i `--resolution 430x900` (telefon);
  všechny obrazovky bez chyb skriptů. Webový export s novým UI v headless Chrome jako DM (sekce Postavy) bez chyb.
- `tools/web_check.py` – export map v2 v headless Chrome. Hráč otevřel souboj s mlhou a po obnovení
  stránky znovu viděl stejnou jeskyni bez dalšího stažení. Konzole bez chyb skriptů. Volba `--check-map-cache`
  za počtem sekund ověří přenos při prvním načtení i opakované připojení bez něj.

## Možná další rozšíření po M12

- Homebrew: druhy, backgroundy a featy jen přes JSON v datech (editor je nemá); bonusové akce a reakce monster
  jen v JSON režimu; schopnosti homebrew podtříd engine nevyhodnocuje (text, řeší DM).
- West Marches: plánovač jen po dnech (ne po hodinách); pozice družiny na mapě světa a cestování (dny, setkání)
  nejsou – mapa světa je přehled míst.
- Handouty s obrázkem (spec: „později“).
- Úrovně nad 5, jiné featy než zvýšení vlastností.

## Obsah do 5. úrovně, světlo, zálohy (28. 12. 2026) – větev `obsah-uroven-5`, nenasazeno

- [x] 57 nových monster ze SRD (celkem 70, do CR 5), Multiattack, dech a další akce s obnovou, Parry, regenerace.
- [x] Všech 12 povolání s podtřídou a 9 druhů s liniemi, úrovně 1–5, 150 nových kouzel (všechna SRD do 3. kruhu).
- [x] Akce povolání, volby „při zásahu“, Metamagic, výběr slotu, opakování běžících kouzel, míření kuželů.
- [x] Tvorba postavy a postup na úroveň s volbami z dat (invokace, metamagie, zvýšení vlastností…).
- [x] Světlo a tma: editor, import z UVTT, darkvision, pochodně, útoky a skrývání ve tmě.
- [x] Oblasti kouzel na mapě: Darkness, Fog Cloud, Web, Entangle, Grease, Sleet Storm, Stinking Cloud, Spike Growth,
  Moonbeam, Silence.
- [x] Hody z chatu (`/r 2d6+3`, `/rs` jen pro DM, `/s` šepot) a tlačítko „Kostky“.
- [x] Změna přípravy po dlouhém odpočinku (kouzla, Weapon Mastery, krajina druida) – tlačítko na kartě postavy.
- [x] Handouty s obrázkem (mapa k pokladu, dopis, podoba NPC), i v režimu stolu.
- [x] Zvířata: 46 nových statbloků (CR 0–2) pro setkání i Wild Shape, rozběh, hejna.
- [x] Zátěžový test náhodných soubojů (`tools/fuzz_combat.gd`) a opravy toho, co našel.
- [x] Odolnost serveru proti rozbitým zprávám (očista typů, zátěžový test `tools/fuzz_server.gd`).
- [x] Vybavení: nasazování a ladění na kartě postavy, 10 kouzelných úprav zbraní a zbrojí, přes 50 předmětů a lektvarů ze SRD,
  svitky všech kouzel do 3. kruhu, předávání mezi postavami, opisování svitků do knihy.
- [x] Telefon: karta postavy, tvorba postavy, postup na úroveň, příprava kouzel a handouty se vejdou na úzkou obrazovku.
- [x] Dotykové ovládání mapy: posun prstem, přiblížení dvěma, potvrzení tahu a míření kouzel tlačítky, „Konec tahu“ nahoře,
  mapa startuje zblízka u vlastní postavy (test `tools/ui_phone.gd`).
- [x] Společníci: familiár (11 podob a další zvířata CR 0, Pact of the Chain), oř z Find Steed, spojenci od DM; vlastní tah
  v souboji, token v průzkumu, HP na kartě. DM může předat ovládání kteréhokoli tvora hráči („Ovládá…“). 18 nových statbloků.
- [x] Counterspell jako reakce s výzvou (záchrana CON, sesilatel přijde o akci, ne o slot).
- [x] Noční zálohy na jiný uzel: skripty a manifesty (nenasazené), obnova; bezpečnější zápis souborů.

## Slunce a jízda (28. 12. 2026) – větev `slunce-a-jizda`

- [x] Sluneční světlo (`Slunce` v osvětlení mapy, kouzlo Daylight): nevýhoda pro kobolda, spektru, wighta, wraitha a stín.
  Daylight rozptýlí magickou tmu do 3. kruhu.
- [x] Jízda: nasednutí, oř v jezdcově tahu, pády ze sedla, vypůjčený kůň od DM, ovládání i na telefonu.

## Méně práce pro DM (28. 12. 2026) – větev `slunce-a-jizda`

- [x] Kouzla, která dřív počítal DM: Sanctuary, Warding Bond, Remove Curse, únava po konci Haste.
- [x] Vlastnosti ze statblocků: smrad (Ghast), Rampage (gnoll, hyena), aura a hoření (Fire Elemental, i Alchemist's Fire), vysátá Síla
  a Shadow Stealth (Shadow), kletba mumie, Redirect Attack (Goblin Boss), Gore (Minotaur), kousnutí po sražení (Allosaurus),
  Charge (Troll), rozběh kozy, zobák Blood Hawka, Life Bond přivolaného oře.
- [x] Kouzla s volbou při seslání: Guidance se konečně ptá na dovednost (do té doby platila jen na Perception), Resistance na typ zranění,
  Enhance Ability na vlastnost, Enlarge/Reduce na směr. K tomu Suggestion, Fly, Gust of Wind a Plant Growth; Potion of Growth.
- [ ] Dál řeší DM: spolknutí (obří žába a ropucha), Blink, Ink Cloud, vysátá Síla a kletba mumie mezi boji.

## Kouzla mimo souboj (28. 12. 2026) – větev `slunce-a-jizda`

- [x] Tlačítko „Seslat mimo souboj…“ na kartě postavy: léčení, Aid, Mage Armor, Lesser Restoration, Prayer of Healing, Goodberry (bobule
  do inventáře) a Lay On Hands appka spočítá, slot nebo volné použití odečte. Rituály jsou bez slotu, kouzelník i z knihy.
- [x] U ostatních kouzel se odečte slot a účinek popíše DM. Revivify potvrzuje DM (sešle ho ze své obrazovky).

- [x] Portréty pro všech 135 monster a všech 9 druhů postav (druhá dávka z Meshy, 154 obrázků).

## Schopnosti hráčů bez dopočítávání (29. 12. 2026) – větev `mene-pro-dm`

- [x] Hex a Bestow Curse s volbou při seslání (vlastnost, nebo druh kletby), přeskok Chromatic Orb při stejných číslech.
- [x] Neúspěšné ověření zachrání Bardic Inspiration a Tactical Mind; Primal Knowledge hází v Rage Silou.
- [x] Deflect Attacks vrátí zranění sražené na nulu, Cutting Words umí ubrat i ze zranění, které by spoluhráče srazilo.
- [x] Antitoxin, Memorize Spell (jedno kouzlo po krátkém odpočinku).
- [x] Proměny Impa a Quasita (hráč vidí jen novou podobu), Specter a Wraith procházejí zdmi a tvory.
- [x] Změna rychlosti uprostřed vlastního tahu (Haste, Fly, Wild Shape, Longstrider…) hned změní i zbývající pohyb.
- [x] Metamagie celá: Subtle, Transmuted (volba typu zranění), Extended, Empowered (nízké kostky se přehodí samy, jde i k jiné metamagii)
  a Seeking (nabídne se při minutí). Zapnutá metamagie platí jen na jedno kouzlo.
- [x] Pass without Trace (+10 ke Stealth do 30 stop) a Calm Emotions (volba: zahnat strach, nebo utišit nepřátele).
- [x] „Upravit hod“ u DM přehrává akci podle záznamu všech kostek, takže sedí i po reakcích s vlastní kostkou.
- [x] Oprava: monstrum přidané do boje s vyšší iniciativou už nesebere rozehraný tah. Výzvy se na úzkém telefonu vejdou celé.

## Etapa 0 – nasazení (29. 12. 2026) – větev `etapa-0-nasazeni`

- [x] `deploy/nahraj.sh` (image na uzel a import do k3s), `deploy.sh` pozná chybějící image dřív, než vypne běžící verzi, opravený DEPLOY.md.

## Etapa 1 – výprava na jeden večer (29. 12. 2026) – větev `etapa-1-vypravy`

- [x] Generátor map (`rules/map_gen.gd`): jeskyně, kobka, les, ruiny ve třech velikostech. Zdi, dveře, tajné komory, voda, suť, světla.
- [x] Malíř map (`client/map_painter.gd`): obrázek vznikne shaderem a kreslením na grafické kartě za čtvrt sekundy, bez assetů.
- [x] Generátor výprav (`client/adventure_gen.gd`, texty `data/adventures/themes.json`): 9 témat, zápletka, zvrat, stopy, pasti, souboje podle
  rozpočtu XP a odměna. Příběh, mapu i souboje jde přehodit zvlášť, všechny texty přepsat před uložením.
- [x] Sekce **Výpravy** (jen DM): seznam, scénář po místnostech s „Poslat hráčům“, začátek průzkumu, úklid i s mapou a souboji. Mapy jde mazat.

## Etapa 2 – kořist a obchod (29. 12. 2026) – větev `etapa-2-obchod`

- Ceny: 78 kusů běžné výbavy (41 nově), kouzelné předměty podle vzácnosti, svitky. Peníze i na stříbrňáky a měďáky (`rules/money.gd`).
- Sekce **Obchody a kořist** (`client/widgets/trade_view.gd`): kořist ze souboje, z odměny výpravy nebo ručně; hráči si berou věci sami,
  peníze se dělí rovným dílem. Obchody s vygenerovaným sortimentem, vlastními cenami, přirážkou a výkupem.
- Server: `server/trade_commands.gd` (loot.take, loot.split, shop.buy, shop.sell, dm.save_loot, dm.save_shop…). Hráči vidí jen zveřejněné.
- Výběr předmětu má hledání a cenu (`client/widgets/item_picker.gd`), používá ho i „Dát předmět“.
- Ověřeno: `tests/test_trade.gd`, zátěžový test serveru 4 × 4000 zpráv, obrazovky na počítači i v rozměru telefonu.

## Etapa 3 – monstra na autopilota (29. 12. 2026) – větev `etapa-3-autopilot`

- **Zahraj za mě** (lišta DM v souboji): appka dohraje tah tvora, který je na tahu. **Autopilot**: všechna monstra (nastavení kampaně), nebo jen
  vybraná, s taktikou podle povahy / nejbližší / nejslabší cíl / drží pozici. Kdykoli jde tah převzít tlačítkem nebo prostě vlastní akcí.
- `rules/autopilot.gd` vybírá pohyb, útoky, dech a zvláštní akce, kouzla, léčení, Dash, dveře i únik ze sevření podle očekávaného zranění.
  `server/auto_driver.gd` drží tempo (další krok až po přehrání animace) a odpovídá za monstra na příležitostné útoky a Parry.
- Ověřeno: `tests/test_autopilot.gd`, 600 náhodných soubojů (přes 9 000 rozhodnutí, nejdelší 0,1 s), zátěžový test serveru, obrazovky.

## Etapa 4 – cestování a herní čas (29. 12. 2026) – větev `etapa-4-cestovani`

- **Herní čas** (den a hodina v postranní liště): posouvá ho odpočinek, cesta, rituály a DM tlačítkem „Posunout čas…“.
- **Účinky delší než souboj** (`rules/lasting.gd`): kouzla od 10 minut (Longstrider, Invisibility, Darkvision, Enhance Ability, Barkskin…) seslaná
  v souboji i mimo něj platí dál, v dalším souboji se vrátí na tvora a s časem samy skončí. Drží se i soustředění. Kletba mumie neléčí
  a denně bere z maxima HP, oslabení od Shadow a Life Drain trvá do dlouhého odpočinku. DM může přidat vlastní kletbu nebo nemoc i se stavem.
- **Cestování** (sekce Svět, `rules/travel.gd`): družina na mapě světa, trasa podle terénu, tempo, etapy po hodinách, bloudění, shánění jídla,
  zásoby, dlouhý pochod, počasí podle podnebí a období, setkání (texty i nepřátelé) ve dne i v noci u tábora.
- Setkání s nepřáteli jde jedním tlačítkem proměnit v namalovanou mapu a připravený souboj (`client/ambush_gen.gd`).
- Ověřeno: `tests/test_travel.gd`, zátěžové testy soubojů i serveru, obrazovky na počítači i v rozměru telefonu.

## Etapa 5 – úrovně 6–10 a silnější monstra (29. 12. 2026) – větev `etapa-5-urovne`

- **Všech 12 povolání do 10. úrovně** včetně podtříd: opakované zvýšení vlastností, Magical Secrets a Magical Discoveries, aury paladina,
  Brutal Strike, Tactical Master, Indomitable, Evasion, Countercharm, Reliable Talent, Sorcery Incarnate, Divine Intervention a další.
  Dialog postupu nabízí všechny nové volby.
- **Všech 72 kouzel 4. a 5. kruhu** ze SRD a doplněný Acid Arrow (2. kruh, chyběl): přivolaní tvorové, Polymorph, Dominate, Banishment,
  kouzelné zdi, opožděné zranění, Death Ward… Co nejde odehrát na mapě, má popis pro DM.
- **Heroic Inspiration** jde konečně použít: nabídne se po minutém útoku a po nepovedené záchraně.
- **85 monster CR 4–17** (`data/srd/monsters.json`): draci mladí i dospělí, obři, démoni a ďáblové, golemové, upír, medúza, hydra, aboleth…
  Hlídá se zkamenění, svázaná sevření (Constrict, Engulf), kousnutí upíra, hlavy hydry, vstřebávání živlů, kouzla na vyšším kruhu.
- **Legendární akce** (`rules/actions/legendary.gd`): po tahu jiného tvora se appka DM zeptá, co drak udělá; s autopilotem odpoví sama.
  Legendary Resistance se nabídne po nepovedené záchraně.
- Výpravy, setkání na cestách i kořist počítají s úrovněmi do 10; „Přidat monstrum“ v souboji má hledání.
- Portréty nových monster jsou odvozené z těch hotových (`tools/derive_portraits.py`); deset jich zatím má jen iniciály.
- Ověřeno: `tests/test_levels_6_10.gd`, `test_spells_4_5.gd`, `test_strong_monsters.gd`, zátěžové testy soubojů i serveru,
  obrazovky `tools/ui_high_levels.gd` na počítači i v rozměru telefonu.

## Známé chyby a omezení

- Okna `run_local.sh` se rozmisťují podle obrazovky, na které se otevřou; na hodně malém displeji bude písmo menší
  (měřítko UI min. 0,6).
- Plošná kouzla se dají seslat i do prázdné oblasti (hodí se zranění bez cílů) – neškodné.
- Hody s více než 24 kostkami se zapisují do logu bez animace jednotlivých kostek.

## Jak spustit

- **Ranní test:** `scripts/run_local.sh` (server `--dev` + okna DM, hrac1, hrac2; `--fresh` = čistá data).
  DM je rovnou v „Demo kampani“: záložka *Postavy* (schvalování, žádost o hod), *Souboje* → „Hlídka goblinů“ →
  **Spustit souboj**. Hráči: *Postavy* → „Vzít si“ u předpřipravené postavy, nebo „+ Vytvořit postavu“.
- **Prohlížeč:** `scripts/export_web.sh`, server (`scripts/run_server.sh`, nebo `run_local.sh`), `scripts/serve_web.sh`
  → <http://localhost:8060> (v síti `http://<IP Macu>:8060`). Proti `--dev` serveru jde rychlé přihlášení
  `http://localhost:8060/?dev=hrac1`.
- **Režim stolu (TV):** `scripts/run_local.sh --table` nebo v prohlížeči `http://localhost:8060/?dev=dm&view=table`.
- **Jedno okno bez serveru:** spusť klienta (`"$GODOT" --path .`) → „Hrát na tomto počítači“ (DM ovládá vše).
- **Ovládání mapy:** pravé tlačítko táhnout / WASD / šipky = posun, kolečko = zoom; klik na pole = náhled cesty,
  druhý klik = pohyb; Esc nebo pravý klik = zrušit výběr cíle.
- **Na telefonu:** prst posouvá mapu, dva prsty přibližují, klepnutí vybírá; potvrzení a zrušení je v pruhu dole na mapě.
- Nasazení: [DEPLOY.md](DEPLOY.md).

## Jak spustit testy

```
scripts/test.sh                 # všechny testy (i integrační)
scripts/test.sh --no-integration
scripts/test.sh --filter=mastery
"$GODOT" --path . --resolution 1600x900 --script res://tools/ui_shots.gd -- --out=/tmp/shots   # UI test s okny
```

## Otevřené otázky – rozhodne uživatel (kap. 15)

- Grafický styl (mapa a portréty z Meshy, ovládací prvky kreslené kódem).
- Finální název aplikace (pracovně „Tabletop“).
- Hra naživo u stolu vs. online (aplikace umí obojí).
- Cíl nasazení (připraveno pro k8s na pi-cluster, viz DEPLOY.md).
- Výchozí režim kostek (teď digitální; fyzické si zapne hráč).
- AI pomocník později (v1 bez AI).
