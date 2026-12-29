# DECISIONS.md – rozhodnutí přijatá při vývoji

Formát: **datum – rozhodnutí** · proč · jak to případně změnit.

## Architektura

- **2026-12-18 – Klienti neaplikují události sami.** Server posílá filtrovanou událost (pro log a animace) a hned za ní
  filtrovaný snapshot stavu (případně jen změněné části). · Jednodušší a bezpečnější (viditelnost se řeší na jednom místě,
  klient nemůže „uniknout“ ze synchronizace). · Změna: implementovat EventApplier na klientu a posílat jen události.
- **2026-12-18 – Vlastní Dijkstra místo AStarGrid2D.** · Pravidla 2024 potřebují: průchod spojenci (za cenu obtížného
  terénu), zákaz končit v obsazeném poli, diagonály neřežou rohy zdí (ale tvorové rohy neblokují), tvory velikosti 2×2+,
  plazení. AStarGrid2D to neumí čistě. · Změna: `rules/grid.gd::reachable`.
- **2026-12-18 – Malé akce (Dash, Disengage, Dodge, Help, Hide, Search, Study, Utilize, Influence, Ready, dveře…)
  jsou společně v `rules/actions/standard.gd`.** · Méně souborů, sdílená validace. · Změna: rozdělit na soubory.
- **2026-12-18 – Hot-seat = server v témže procesu.** Klient mluví se ServerCore přes „loopback“ transport místo
  WebSocketu. · Jedna cesta kódu pro obě varianty.
- **2026-12-18 – Události nesou absolutní hodnoty** (např. `hp_after`), hody jsou uložené v událostech `roll`.
  Replay tedy nikdy nehází znovu a je deterministický. Undo = událost `undo` + přehrání logu bez vrácené skupiny.
- **2026-12-18 – Krokový resolver s explicitní frontou** (`ResolutionContext`). Kroky, které čekají na reakci nebo
  fyzickou kostku, vrátí PAUSE; kontext se dá serializovat. Hody se ukládají do kroku (`roll_cached`), takže se po
  obnovení neopakují.
- **2026-12-18 – `.gitignore` neignoruje `data/`,** protože `data/srd` a `data/demo` jsou zdrojový obsah. Běhová data
  serveru jsou v `server_data/` a `data-local/` (ignorované). · Spec říká „data/“, ale tam je náš obsah.

## Pravidla (ověřeno proti SRD 5.2.1)

- **2026-12-18 – Fighting Style „Dueling“ vynechán** – není v SRD 5.2.1. SRD obsahuje Archery, Defense,
  Great Weapon Fighting a Two-Weapon Fighting (jako featy kategorie Fighting Style).
- **2026-12-18 – Jeden slot kouzla za tah** (pravidlo 2024) místo starého pravidla o bonusových kouzlech.
  Platí i pro reakci Shield ve vlastním tahu. Cantripy a volná seslání z Magic Initiate slot nestojí.
- **2026-12-18 – Demo encounter „Hlídka goblinů“ (4× Goblin Warrior + Wolf = 250 XP) je pro 4 postavy 1. úrovně
  „Moderate“, ne „High“.** Rozpočty SRD 5.2.1 (Low/Moderate/High na postavu): L1 50/75/100, L2 100/150/200,
  L3 150/225/400, L4 250/375/500, L5 500/750/1100. Encounter spadá do nejnižší kategorie, jejíž rozpočet nepřekročí.
- **2026-12-18 – Zombie Slam = 1d8+1** (SRD), Undead Fortitude: Con záchrana DC 5 + zranění, ne proti radiant
  ani kritickému zásahu.
- **2026-12-18 – Všechny nesené zbraně jsou použitelné** (bez tasení/schovávání), versatile zbraň se bere obouručně,
  pokud postava nemá štít. Munice se nepočítá. · Zjednodušení pro v1. · Změna: `CharacterBuilder.weapon_attacks`.
- **2026-12-18 – Efekty kouzel končí s koncem souboje** kromě dlouhodobých (Mage Armor – 8 h).
- **2026-12-18 – Hráč může vlastnit víc postav** (v kampani vybírá aktivní).
- **2026-12-18 – Fyzické kostky = nastavení uživatele;** DM může u kohokoli vynutit digitální hod. Nesmyslné
  hodnoty z fyzických kostek se ořízní do rozsahu kostky.
- **2026-12-18 – Příležitostné útoky: preference hráče** „ptát se / nikdy / vždy“ (výchozí: ptát se, timeout 30 s → ne).
- **2026-12-18 – Shocking Grasp (2024)**: zasažený nemůže dělat příležitostné útoky do začátku svého tahu
  (ne „ztratí reakci“ jako v 2014).
- **2026-12-18 – Kouzla se záchranou na jeden cíl**: nejdřív záchrana, pak hod na zranění. Plošná kouzla hází
  zranění jednou pro všechny cíle (pravidla 2024), pak každý cíl hází záchranu.
- **2026-12-18 – Magic Missile**: každá šipka se hází zvlášť (1d4+1). Shield šipky pohltí.
- **2026-12-18 – Kniha kouzel wizarda**: 6 kouzel na 1. úrovni podle SRD, ale v naší databázi je jen 5 kouzel
  1. kruhu pro wizarda → kniha obsahuje min(6, dostupná). Po doplnění kouzel se limit uplatní automaticky.
- **2026-12-18 – Mastery jen pro postavy;** nestvůry mají své útoky ze statbloku (např. Wolf: Prone při zásahu,
  jen do velikosti Medium).
- **2026-12-18 – Kužel** začíná na hraně buňky sesilatele ve směru míření, šířka v dané vzdálenosti = vzdálenost
  (pravidlo 2024). Buňka patří do oblasti, pokud v ní leží její střed. Oblast neprochází zdmi (kontrola výhledu ze zdroje).
- **2026-12-18 – Krytí**: nejlepší roh útočníka → 4 rohy cílové buňky; 1–2 blokované linie = ½, 3 = ¾, 4 = úplné.
  Tvor na spojnici středů dává ½. Úsečka vedoucí po hraně mezi dvěma zdmi nebo vrcholem mezi diagonálními zdmi je
  blokovaná.
- **2026-12-18 – Human Versatile feat** v předpřipravené postavě Mara = Skilled (SRD origin feat).

## Obsah

- **2026-12-18 – Kouzla nad rámec 6.7**: doplněny SRD cantripy Chill Touch, Poison Spray a utilitní cantripy
  (Light, Mending, Thaumaturgy, Resistance, Mage Hand, Message, Minor Illusion), aby šly vybrat při tvorbě postav
  (Magic Initiate, High Elf). Utilitní cantripy v souboji jen zapíší seslání do logu.

## Server a síť (M4–M5)

- **2026-12-18 – Správa relací je součástí `ServerCore`** (žádný samostatný session_manager). · Méně vrstev.
- **2026-12-18 – Po každé změně server pošle `events` a hned `state.patch`** (jen `combat`, když jsou všechny
  události souboje, jinak celý pohled). Klient formátuje log až po patchi (jména nově odhalených tvorů).
- **2026-12-18 – Server po připojení pošle `hello {name, version, dev}`**, aby klient věděl, zda nabídnout
  vývojové přihlášení. · Jen informační; `auth.dev` server stejně odmítne mimo `--dev`.
- **2026-12-18 – Start souboje: skrytá monstra z encounteru zůstanou skrytá** (volba „Skrytá monstra začínají
  skrytá“, výchozí zapnuto). Skrytý útočník/kouzelník se při akci automaticky odhalí.
- **2026-12-18 – Krátký odpočinek utratí kostky životů automaticky** (dokud postava nemá plné HP nebo kostky).
  · Rychlejší u stolu. · Změna: `CommandRouter.rest_result`.
- **2026-12-18 – „Upravit hod“ (dm.edit_roll)** vrátí celou poslední akci a přehraje ji znovu se stejnými hody kromě
  upraveného. Jen pro poslední skupinu.
- **2026-12-18 – Žádost o hod (`dm.request_roll`).** Žádost ve stavu kampaně (`roll_requests`) přežije výpadek.
  Výsledek (`roll_request_result`) vidí DM a daný hráč. Podle kap. 3.6 zná DC pouze DM i po vyhodnocení hodu.
  Volba „Ukázat hráči úspěch při žádosti o hod“ (`publish_dc_results`, výchozí zapnuto) řídí zveřejnění úspěchu.
  Za volné postavy hází server hned.

## Klient (M3, M5, M6)

- **2026-12-18 – Měřítko UI podle velikosti okna** (`project.godot`: stretch disabled, `content_scale_factor`
  = min(šířka/1600, výška/900), omezeno 0,6–2,5). · Layout se přizpůsobí oknu, text zůstane čitelný i v menších
  oknech. · Změna: `ClientMain._update_scale`.
- **2026-12-18 – `run_local.sh` rozmístí okna: DM vlevo (polovina obrazovky), hrac1 a hrac2 vpravo nad sebou**
  (`--tile=i/3`). · Tři úzké sloupce by byly nečitelné. · Změna: `ClientMain._apply_tile`.
- **2026-12-18 – Symboly v UI jen ze znaků výchozího fontu Godotu** (•, ·, «, », †, ×, √…). Na webu nejsou systémové
  záložní fonty, takže emoji a šipky (▶, ⚔, 🎲) by byly čtverečky. Fonty se nestahují (kap. 0).
- **2026-12-18 – Vývojové přihlášení na webu: `?dev=dm`** (obdoba `--dev-user`), funguje jen proti serveru s `--dev`.
- **2026-12-18 – Tvorba postavy: vybavení vždy balíček A** povolání + původu (spec: „ve v1 bez nakupování“).
  Volba velikosti jen u druhů, které ji v SRD mají (Human).
- **2026-12-18 – Předpřipravené postavy bez hráče ovládá DM;** DM je může zařadit do souboje (zaškrtnutím v záložce
  Souboje). Hráč si postavu vezme tlačítkem „Vzít si“ (bez schvalování – už je schválená).
- **2026-12-18 – Útok na spojence je povolený** (pravidla to dovolují), ale v UI jsou nepřátelé zvýrazněni červeně
  a spojenci žlutě a nepřátelé jsou v seznamu cílů první.
- **2026-12-18 – Token hráče během animace pohybu ukazuje animovanou pozici;** stav (pozice ze serveru) se použije
  hned po doběhnutí animace. Animace lze zrychlit (2×) nebo vypnout.

## Nasazení (M7)

- **2026-12-18 – Server se exportuje s odděleným `.pck`** (`build/server/dnd_server.arm64` + `dnd_server.pck`)
  podle kap. 13.3; export „Linux Server“ vyžaduje zapnutý alespoň jeden formát textur (ETC2/ASTC), i když server
  nic nekreslí.
- **2026-12-18 – Vývojová data `run_local.sh` jsou v `~/dnd-app-data-dev`**, odděleně od ostrých dat
  `~/dnd-app-data` (`run_server.sh`). `run_local.sh --fresh` je smaže.
- **2026-12-18 – Ingress pro Tailscale používá `defaultBackend`** (doporučený tvar pro Tailscale operator); Funnel
  je zakomentovaný s varováním.

## Průzkum, mapy, stůl (M8)

- **2026-12-18 – Průzkum = stav kampaně `explore {map_id, tokens}`** (události `explore_*`), ne souboj. Pohyb je
  volný bez tahů a bez limitu vzdálenosti; hráč smí jen přes odkryté, průchozí buňky a ne přes zavřené dveře
  (BFS, diagonála neřeže roh zdi). DM smí kamkoli průchozí. · Mlha tak drží tajemství a DM má kontrolu.
  · Změna: `Exploration.find_path`.
- **2026-12-18 – Hráč otevře / zavře nezamčené dveře, u kterých stojí** (vzdálenost 1 pole); zamčené a skryté
  jen DM.
- **2026-12-18 – Souboj spuštěný na mapě průzkumu bere pozice postav z průzkumu** a po skončení souboje se pozice
  vrátí do průzkumu. · Plynulý přechod průzkum ↔ souboj.
- **2026-12-18 – Když nikdo nemá postavu (hra jen s DM / lokálně), na mapu průzkumu jdou všechny schválené
  postavy.** Jinak jen postavy s hráčem (jako u souboje).
- **2026-12-18 – Režim stolu (`?view=table`, `--view=table`) je pohled serveru pod zvláštním id `__table__`:**
  vidí přesně to, co hráč bez postav (žádné skryté tokeny, pasti, DC, cizí šeptání). Přihlásit se musí člen
  kampaně (typicky DM na druhém zařízení / TV). Texty k přečtení se zobrazí velkým písmem.
- **2026-12-18 – Handouty jsou ve stavu kampaně** (`handouts`); šeptaný handout dostane jen adresát a DM.
  „Poslat hráčům“ u oblasti mapy = handout typu „text k přečtení“.
- **2026-12-18 – Dekorace na mapě (stůl, truhla, sud, sloup, socha, oheň, schody, postel, kosti) neblokují pohyb
  ani výhled** – jsou jen vizuální. Skrytou dekoraci vidí jen DM.
- **2026-12-18 – Editor map: nová mapa 20×14 s okrajem ze skály, max. velikost 120×120;** zvětšení doplní skálu
  (zeď). Undo/redo v editoru drží 60 kroků (kopie mapy). Export/import JSON přes schránku (na webu nelze
  bezpečně číst soubory bez dalších knihoven).
- **2026-12-18 – Rychlé NPC se generuje v klientovi z `data/tables/*.json`** (jméno, povolání, povaha, touha);
  „Uložit do wiki“ vytvoří tajný záznam NPC.

## Kampaň: úrovně 2–3, encountery, sezení, wiki (M9)

- **2026-12-18 – Postup na úroveň je příkaz `char.level_up`:** hráč smí, když má XP na další úroveň (300 / 900),
  DM kdykoli (milníky). Nejvyšší úroveň ve v1 je 3 (`CharacterBuilder.MAX_LEVEL`). Během souboje, ve kterém postava
  je, se postoupit nedá. HP max roste o pevný průměr kostky + Con (jako při tvorbě); aktuální HP o stejný přírůstek;
  nové zdroje a sloty přibudou k aktuálnímu stavu (nečeká se na odpočinek). · Změna: `CommandRouter._char_level_up`.
- **2026-12-18 – Podtřídy jsou pevně dané SRD (Champion, Thief, Life Domain, Evoker)** – SRD 5.2.1 má pro každé
  povolání jen jednu. Volba podtřídy proto v dialogu není.
- **2026-12-18 – Channel Divinity, Divine Spark, Turn Undead a Preserve Life jsou v datech jako „kouzla“
  s `resource_cost`** (`data/srd/spells.json`, `feature: true`): engine je sesílá stejnou cestou jako kouzla
  (cíle, záchrany, oblasti), jen místo slotu utratí zdroj. Divine Spark je rozdělený na dvě tlačítka (léčení /
  zranění); zranění je vždy zářivé (SRD dovoluje i nekrotické). Turn Undead zasáhne všechny nemrtvé do 30 ft
  (SRD: „podle tvé volby“) a skončí zraněním (štítek `turned`). Preserve Life rozdělí HP automaticky: nejdřív
  nejvíc zraněným spojencům (podle podílu HP), každého jen do poloviny maxima.
- **2026-12-18 – Hold Person: opakovaná záchrana na konci každého tahu cíle je obecný mechanismus
  `repeat_save` u stavu;** konec koncentrace sesílajícího stav sundá. Typ tvora (`creature_type`) mají monstra
  z prvního slova typu (fey (goblinoid) → fey), postavy jsou humanoid.
- **2026-12-18 – Aid (SRD: 8 hodin) platí ve v1 do konce souboje:** zvýšení maxima HP se eviduje zvlášť
  (`hp_max_bonus`) a po souboji se na kartu vrací základní maximum (aktuální HP se k němu případně sníží).
  · Zjednodušení – v1 nemá herní čas. Změna: `CharacterBuilder.sync_from_creature`.
- **2026-12-18 – Evocation Savant = kniha kouzel o 2 větší;** že jde o evokační kouzla, se nekontroluje (hráč
  i DM to vidí v dialogu). Bonus „+1 evokační kouzlo za nový kruh slotů“ začíná až na úrovni 5 (mimo v1).
- **2026-12-18 – Ručně (řeší DM, aplikace jen připomene v popisu):** Tactical Mind, pohyb po kritickém zásahu
  u Remarkable Athlete, Second-Story Work, Sleight of Hand u Fast Hands (Utilize bonusovou akcí je
  automaticky), Arcane Recovery, Steady Aim je automaticky.
- **2026-12-18 – Monstra navíc ze SRD 5.2.1** (pro encounter builder): Guard, Cultist, Giant Rat, Hobgoblin
  Warrior, Tough, Bugbear Warrior, Dire Wolf, Ogre. Čísla převzata ze SRD. Monstra s Multiattack zatím nejsou
  (engine je neumí); „Melee or Ranged“ útoky jsou dvě akce (např. Spear / Spear (hod)). Bugbear: výhoda Light
  Hammer proti chycenému cíli řeší DM.
- **2026-12-18 – Encounter builder ukládá encounter přes `dm.save_encounter`; server kontroluje celý footprint
  monster** (Large 2×2…): mapa, zdi, překryv. Obtížnost se počítá pro postavy vybrané v builderu (výchozí:
  schválené); bez postav ručně „N postav úrovně L“.
- **2026-12-18 – Sezení:** `dm.session_start` / `dm.session_end` / `dm.session_recap`. Během sezení server ke
  každé události připíše malý záznam (`SessionLog.track`), shrnutí se skládá z něj (nečte se soubor logu, takže
  funguje i bez disku) a vrácené skupiny (undo) se nepočítají. Záznam je jen na serveru; DM vidí průběžné
  shrnutí, hráči shrnutí a recap ukončených sezení v záložce Deník. Šeptané handouty se do shrnutí nedostanou.
  Když žádná postava nemá hráče, do sezení jdou všechny schválené.
- **2026-12-18 – XP po souboji:** tlačítko „XP za poslední souboj“ předvyplní XP za poražená monstra a účastníky,
  dělí rovným dílem (zaokrouhleno dolů); DM může částku i výběr změnit.
- **2026-12-18 – Wiki: druhy npc / location / faction / quest / secret / item / lore / note, odkazy (`links`)
  a zpětné odkazy, štítky, poznámka jen pro DM (`dm_note`) a statblok NPC.** Hráč dostane jen záznamy
  „hráči znají“, bez poznámky DM a statbloku, a odkazy jen na záznamy, které zná.
- **2026-12-18 – Řádky logu se formátují jednou, při příchodu** (klient si pamatuje jména tvorů ze všech soubojů);
  dřív se po přestavbě obrazovky jména z minulého souboje ukazovala jako „?“.

## West Marches (M10)

- **2026-12-18 – Příkazy `wm.*` v samostatném modulu** (`server/west_marches.gd` – stav, události, viditelnost;
  `server/west_marches_commands.gd` – oprávnění a validace). Vše jsou události kampaně v logu (lze přehrát).
  Starší kampaně dostanou chybějící klíče (`schedule`, `board`, `downtime`, `world`) při první události.
- **2026-12-18 – Plánovač po dnech, ne po hodinách:** dostupnost „můžu / možná“ pro datum. Vhodný termín = DM
  „můžu“ a aspoň N hráčů „můžu“ (N nastaví DM, výchozí 2); „možná“ se jen ukazuje. Datum je místní datum
  zařízení (RRRR-MM-DD), bez časové zóny. Potvrzený termín = oznámení v logu a nahoře v Deníku. Změna: přidat
  „večer / odpoledne“ jako druhý klíč (datum + část dne) v `WestMarches.AVAIL_SET`.
- **2026-12-18 – Nástěnka:** pověsti píše jen DM a může je nechat skryté (zveřejní je třeba jako odměnu);
  hráči skrytou pověst nedostanou ani v událostech. Návrhy výprav píše kdokoli, autor se automaticky přihlásí,
  ostatní „Chci jít“; autor nebo DM návrh uzavře / smaže.
- **2026-12-18 – Downtime:** žádost za vlastní postavu (DM za kteroukoli), viditelnost „DM + autor“. DM ji vyřídí
  textem a změnou zlata / XP / předmětu (předmět jako id ze SRD nebo volný název; záporné množství ubírá), nebo
  zamítne. Změna se aplikuje deterministicky v události (`wm_downtime_resolved`). Herní čas downtime (dny) se
  nesleduje.
- **2026-12-18 – Mapa světa = mřížka terénu (písmena p/f/h/m/w/s/r) + piny.** Terén generuje vestavěný
  FastNoiseLite (žádné assety), DM ho přemaluje štětcem. Mapa se ukládá celá tlačítkem Uložit (`wm.world_save`,
  max 120×120, 300 pinů); odkrytí pinu jde hned (`wm.pin_reveal`). Hráč dostane jen odkryté piny (bez poznámky
  DM, odkaz do wiki jen na záznam, který zná) a terén do vzdálenosti ~2 polí od nich, zbytek je „?“.
  Nová kampaň mapu světa nemá, DM ji vytvoří tlačítkem.
- **2026-12-18 – Návrat do bezpečí:** při ukončení sezení jsou výchozí všichni v bezpečí; DM odškrtne, kdo
  zůstal venku a kde. Postava mimo bezpečí má na kartě červenou značku (vidí ji všichni) a DM ji tlačítkem
  „Vrátit do bezpečí“ vrátí; co se s ní mezitím stane, rozhoduje DM (aplikace nic automaticky nedělá).
  Událost jde před konec sezení, takže je i v jeho shrnutí.
- **2026-12-18 – Rozepsaný text v záložkách (Nástěnka, Deník, Wiki) se nepřepíše příchozí změnou:** přestavba
  panelu se odloží, dokud uživatel píše nebo drží tlačítko myši (`UITheme.can_rebuild_now`).

## Homebrew (M11)

- **2026-12-18 – Homebrew ve stavu kampaně (`state.homebrew[druh][id]`), změny jako události `homebrew_saved` /
  `homebrew_deleted`.** Engine kampaně dostane po každé změně nový `ContentDB` = SRD + homebrew; klient si svůj
  obsah přestaví na místě (`ContentDB.rebase`). Druhy: monsters, weapons, armor, gear, spells, subclasses.
- **2026-12-18 – Id homebrew vždy začíná `hb_`** (z názvu, česká diakritika se přepíše: „Mlžný vlk“ →
  `hb_mlzny_vlk`). SRD položku tedy homebrew nepřepíše – „upravit SRD“ = kopie ze SRD s vlastním id.
- **2026-12-18 – Server doplňuje odvozené hodnoty:** XP a zdatnostní bonus monstra z CR (tabulka XP doplněna
  do CR 30 podle SRD 5.2.1), iniciativa z Obratnosti, pasivní vnímání, prázdné seznamy. Kontrola = stejná pravidla
  jako pro SRD data (`ContentValidator`) + kostky (`Dice.is_valid`), CR, povolání u kouzel a podtříd.
- **2026-12-18 – Homebrew monstra vidí jen DM** (stav i události); ostatní druhy vidí i hráči (potřebují je na
  kartě postavy). Použitou položku (monstrum v encounteru nebo souboji, předmět v inventáři, kouzlo nebo
  podtřída u postavy) nelze smazat – server řekne kde.
- **2026-12-18 – Podtřída (v1): text + ruční zdroje.** Postava si ji vybere při postupu na úroveň 3 (SRD nebo
  homebrew podtřída stejného povolání; uloží se `character.subclass`). Homebrew podtřída nahradí SRD podtřídu
  (její schopnosti se nezískají). Schopnosti homebrew podtřídy engine nevyhodnocuje – jsou na kartě jako text.
  Zdroje (počet nebo zdatnostní bonus, obnova krátký / dlouhý odpočinek) jsou počitadla na kartě.
- **2026-12-18 – Ruční počitadla zdrojů (`char.resource`, vlastník nebo DM)** u všech zdrojů na kartě. Mimo souboj
  mění kartu, v souboji tvora postavy (událost `resource_spent` / `resource_restored` s příznakem `manual`, po
  souboji se přenese na kartu).
- **2026-12-18 – Formulář pokrývá běžné tvary, zbytek JSON:** účinek kouzla formulář umí jako útok kouzlem, záchranu
  (zranění, polovina při úspěchu, stav) nebo léčení; složitější účinky, bonusové akce a reakce monster a efekty
  při zásahu se upravují v JSON režimu (stejný formát jako SRD data, kap. 4).

## Kostky, animace a zvuk (M12)

- **2026-12-18 – Přehrávání na klientovi.** `EventPlayer` řadí živé události a každá může spustit jeden
  přerušitelný `Tween`. Pohyb, efekty mapy a kostky používají stejnou rychlost. Čas na reakci běží nezávisle.
  Při vypnutí animací, vrácení akce nebo obnovení spojení má přednost aktuální stav ze serveru. Staré události
  se při připojení doplní jen do logu, aby hráč nečekal na přehrání minulých tahů.
- **2026-12-18 – Vzhled kostek určuje výsledek serveru.** Pro d20 rozhoduje ponechaná hodnota včetně přehozu.
  Bonusy Bless a Guidance jsou ve výpočtu pod kostkou. U zranění se berou už vybrané části hodu.
  Magic Missile posílá i seznam stěn kostek, protože zápis s násobením není běžný součet kostek.
  Kvůli čitelnosti má animovaný hod nejvýš 24 kostek ve třech řadách. Hranici lze změnit v `EventPlayer._roll_multi`.
- **2026-12-18 – Zvuk a rychlost se nastavují zvlášť.** `Juice` při startu klienta syntetizuje krátké zvuky
  do paměti. Předvolby drží v `user://juice.json`. Při spuštění tří oken přes `scripts/run_local.sh` mají
  hráčská okna vlastní předvolby `juice_hrac1.json` a `juice_hrac2.json` a začínají ztlumená, aby se stejný
  zásah neozval třikrát. Obojí lze změnit v horní liště mapy.

## Grafika mapy (po M12)

- **2026-12-18 – Textury povrchů z Meshy místo kreslení kódem.** Na výslovné přání uživatele (mění pravidlo
  zadání „grafiku kresli kódem“ jen pro povrchy mapy). 12 textur (10 podlah, zdivo, skála) přes Meshy
  text-to-image (`nano-banana-pro`), celkem 108 kreditů. Prompty a postup v `client/theme/tiles/PROMPTS.md`.
  Surové výstupy v `meshy_output/` jsou mimo git (`.gitignore`) i mimo Godot (`.gdignore`, jinak by se 1024px
  originály zabalily do exportu – web by narostl ze 3 na 18 MB). Chybí-li textura, kreslí se barva jako dřív.
  Před zveřejněním repa ověř podmínky Meshy pro vygenerované obrázky ve svém tarifu.
- **2026-12-18 – Jak se textury kreslí.** Textura pokrývá 4 × 4 políčka a každé políčko bere svou výseč podle
  polohy, takže vzor plynule navazuje (`UISkin.TILE_SPAN`). Opakování rozbíjí jemné nepravidelné ztmavení
  (šum podle id mapy, `UISkin.GRIME`). Zdi mají stín na sousední podlaze a světlou hranu; zeď na políčku
  „rock“ je skalní stěna, jinak zdivo. Dveře jsou dřevěné křídlo osazené podle sousedních zdí (otevřené
  vyklopené, zamčené s kováním). Šrafování obtížného terénu jen bez textury – s texturou je obtížnost
  vidět na povrchu (a hledání cesty ji započítá). Jas textur: `UISkin.TILE_TINT`.

## Portréty (po M12)

- **2026-12-18 – Portréty z Meshy.** Na přání uživatele („použij všechny dostupné tokeny, pusť se do postav“).
  83 portrétů (13 monster ze SRD obsahu, 40 postav = 5 druhů × 4 povolání × muž/žena, 30 NPC = 15 povolání
  z generátoru × muž/žena), `nano-banana-pro`, 9 kreditů za kus = 747 kreditů. Zkušební medailony z prvního
  promptu (kruh s rámečkem, nejednotné okraje) se zahodily; konečný prompt chce čtvercový portrét bez rámu
  s tmavým pozadím přes celý obrázek, kolečko ořezává až hra. Prompt a seznam v `client/theme/portraits/PROMPTS.md`.
- **Uložení.** JPG 384 px (`client/theme/portraits/<id>.jpg`, importované jako ztrátový WebP s mipmapami),
  dohromady 2,6 MB; web export narostl z 2,9 na 4,9 MB. Seznam id je vygenerovaný skript `PortraitList.IDS`,
  protože export neumí vypsat složku a JSON mimo `data/` se do exportu nebalí.
- **Veřejný klíč `portrait` na tvorovi.** `monster_id` hráči nedostanou (tajné), takže portrét nejde odvodit
  na klientu – server ho dá do tvora při jeho vzniku (`m_<monster_id>`, u postavy `CharacterBuilder.portrait_of`).
  Hráči tím vidí, jak monstrum vypadá, ale ne jeho statistiky. Homebrew monstrum může mít vlastní `portrait`
  (třeba půjčený vlk); bez něj zkouší `m_<id>` a když obrázek není, kreslí se iniciály jako dřív.
- **Volba portrétu.** Tvorba postavy navrhne portrét podle druhu a povolání (pohlaví náhodně, dokud hráč
  nevybere sám); na kartě postavy ho majitel nebo DM změní kliknutím (`char.update` s `portrait`, prázdné =
  výchozí). Starým postavám bez portrétu se vybere podle druhu a povolání a hashe id. Předpřipravené postavy
  mají portrét zadaný. NPC z generátoru dostane portrét podle povolání a pohlaví, DM ho může změnit.
  Server přijímá jen id `^[a-z0-9_]{1,48}$` (žádné cesty).
- **Žeton.** Portrét v kolečku přes barevný kroužek strany, výřez na obličej (`UISkin.PORTRAIT_TOKEN_UV`);
  mrtvý tvor šedě, zásah bíle problikne; u očíslovaných monster (Goblin 1, 2…) malé číslo v rohu.

## UI „Stůl“ (po M12)

- **2026-12-20 – Nový vzhled.** Na přání uživatele („udělej z toho super moderní appku, přehlednou a jednoduchou“).
  Námět je herní stůl, ne obecná tmavá aplikace: pozadí tmavý ořech `#1a1613`, panely jako kůže `#231e1a`,
  text pergamen `#efe6d6`. Hlavní tlačítko je **pergamen s inkoustem** (`#eadcc2` / `#1f1915`). Jantar `#f0b24a`
  znamená jen „vybráno / na tahu / fokus“, aby neztratil význam. Nebezpečné akce (ukončit souboj, průzkum)
  mají červený obrys. Paleta v `UISkin`, styly v `UITheme.build()`.
- **Písmo.** Cizí fonty jsou zakázané (kap. 0), takže zůstává vestavěný Open Sans SemiBold. Hierarchii dělá
  `FontVariation`: nadpisy zesílené (embolden 0,55), text o kousek slabší (−0,18). Velikosti 13/14/16/19/24/32/52.
  Velká písmena u nadpisů a popisků jsem zrušil (věta s velkým prvním písmenem), oddělovače „·“ v textech
  nahradily čárky.
- **Navigace.** Deset záložek kampaně se seskupilo do boční lišty: Hra (Postavy, Souboje, Mapy), Příběh (Svět,
  Wiki, Deník), Mezi sezeními (Nástěnka, Termíny), Kampaň (Homebrew, Členové a nastavení). Hráč Homebrew
  nevidí. `TabContainer` zůstal (bez záhlaví), takže `tabs.current_tab` v testech a nástrojích funguje dál.
  Nastavení hodů (fyzické kostky, příležitostné útoky) je dole v liště.
- **Stránka.** Nadpis, jedna věta, co se tu dělá, a nejvýš jedno hlavní tlačítko vpravo (`UITheme.page_header`).
  Obsah má max. šířku 980 px (`MaxWidth`), aby řádky nebyly přes celý monitor. Prázdná sekce má výzvu
  (`UITheme.empty_state`). Barevné prvky: `badge` (role, obtížnost), `chip` (filtry logu, kdo bojuje).
- **Ikony.** Zaškrtávátka, přepínače a šipka výběru jsou SVG kreslené v kódu (`DPITexture.create_from_string`),
  aby byly ostré při každém měřítku.
- **Animace.** Jediná úvodní: vějíř portrétů na přihlášení (`CastFan`), řídí se `Juice.anim_speed`, při vypnutých
  animacích se ukáže hned. Jinak se hýbou jen věci, které odpovídají na akci hráče (kostky, mapa).
- **Úzká obrazovka.** Pod 1000 px šířky (telefon na výšku) se boční lišta mění na výběr sekce v horní liště
  a log na tlačítko „Chat“. Souboj, průzkum a tvorba postavy jdou pod sebe (mapa nahoře). Na výšku se měřítko
  počítá z šířky (`w / 480`), aby text zůstal čitelný. Mapa se při změně rozvržení znovu vycentruje, dokud s ní
  hráč sám nepohnul (`GridView.user_moved`).
- **Úvodní text.** „Hrát lokálně bez serveru“ se jmenuje „Hrát na tomto počítači“ s vysvětlením pod nadpisem.

## Mapy v2

Zadání `~/Desktop/dnd-mapy.txt` (2026-12-21). Mapa je obrázek, mřížka slouží jen pravidlům, zdi jsou úsečky.
Pro změny map vznikla větev `maps-v2`.

- **MAP-0 – pojistka v `deploy/deploy.sh`.** Původní `grep -q -- "--dev"` chytal i komentář „NIKDY nepřidávej
  --dev“, takže skript vždycky skončil STOP. Teď `grep -qE -- '^[^#]*--dev'`, tedy jen `--dev` mimo komentář.
  Ověřeno na skutečném `deployment.yaml` (projde) i na testovacím řádku s `--dev` v `args` (zastaví).
- **MAP-0 – `.gitignore`.** Přidán `claude-session.md` (přepis session, nesmí do veřejného repa).
- **MAP-1 – formát v2 (`rules/map_data.gd`).** Mapa nese `version: 2`, `grid.cols/rows`, zdi jako úsečky
  v jednotkách políček (roh políčka (x,y) = bod (x,y)), `regions` (difficult/water/blocked/hazard) a `vision`.
  Mřížka pro souboj (`MapData.grid_data`) = `{version, w, h, walls, regions}`. Druhy zdí a co blokují
  (pohyb/výhled/krytí) jsou v `MapData.wall_flags` přesně podle tabulky v kap. 3 zadání.
- **MAP-1 – geometrie (`rules/grid.gd`).** Krok (střed→střed) je zablokovaný, když čára úsečku překročí NEBO se
  jí dotkne (i konce zdi a zdi končící v půlce hrany). Výhled a krytí: blokuje skutečné překřížení a společný
  úsek delší než 0,001; dotyk ve vrcholu blokuje jen tehdy, když úsečky z vrcholu vedou na obě strany čáry
  (škvíra mezi dvěma zdmi šikmo proti sobě je zavřená, vypouklý roh zdi výhled nebere). Tím je výhled
  na převedených mapách stejný jako dřív. Dotyky na koncích samotné čáry se nepočítají.
- **MAP-1 – krytí.** Rohy útočníka i cíle jsou posunuté o EPS = 0,005 dovnitř políčka (zadání kap. 5). Čára
  podél zdi na hraně řady tak zeď nebere. Na převedené demo mapě je průchodnost a výhled totožný s v1 (všech 1486
  kroků, všech 34 728 dvojic polí). Krytí se liší u 222/34 728 dvojic se zavřenými dveřmi a 1513/37 442
  s otevřenými, vždy jen směrem nahoru: čáry, které ve v1 vedly přesně přes vrchol zdi šikmo jednopolíčkovou
  mezerou, teď zeď o kousek protnou. Cíl šikmo za úzkým průchodem je tedy krytý víc než dřív, což odpovídá
  skutečnosti. `test_map_migration` hlídá, že krytí nikdy neklesne a že se liší u méně než 5 % dvojic.
- **MAP-1 – nepřístupná pole (`blocked`)** dostanou úsečky jen po hranách k průchozím sousedům (vnitřek bloku
  žádné nepotřebuje) a nedá se na ně vstoupit ani postavit token.
- **MAP-1 – dveře.** Na dosah jsou, když je střed políčka tokenu ≤ 1 políčko od úsečky dveří (hranice políčka se
  dotkne dveří, včetně políčka šikmo u konce dveří). „Ve dveřích někdo stojí“ = střed políčka ≤ 0,45 od úsečky.
  Stav dveří je v mapě (`walls[].state`). `door_changed` (souboj) i `door_toggled` (průzkum) nesou `state`;
  staré události s `open/locked` se převedou (`EventApplier.door_state_of`). Staré `door_toggled` bez `map_id`
  mapu nemění (dřív stav dveří v mapě nebyl).
- **MAP-1 – pohyb zůstává Dijkstra** nad vlastním `can_step` (žádný AStarGrid2D). Kroky se cachují
  v `PackedByteArray` w×h×8, úsečky jsou v prostorovém indexu po políčkách (řádkový supercover, okraj 1e-4).
- **MAP-1 – převod v1 → v2 (`rules/map_migration.gd`).** Úsečky na hranách mezi zdí a průchozím políčkem
  a na okraji mapy, sloučené do vodorovných a svislých běhů. Buňky zdí → `blocked`. Dveře vedou středem
  políčka napříč průchodem (vodorovně, když je zeď vlevo i vpravo, jinak svisle) a nechávají si id, stav,
  zámek a tajnost. Podlahy: rubble/mud/brush/ice → difficult, water → water, zbytek zmizí. Převod běží
  v `MapData.normalize` (uložení mapy, přehrávání událostí, snapshot, import, demo data) a pro mřížku souboje
  v `MapMigration.normalize_grid` (COMBAT_STARTED, načtení snapshotu). Je idempotentní.
- **MAP-1 – stará mřížka zůstala jen v testech** (`tests/legacy/grid_v1.gd` + `map_cave1_v1.json`) jako
  reference pro srovnávací test.
- **MAP-1 – mlha pro hráče.** Stav mlhy za běhu je v `state.fog[map] {enabled, revealed, explored}`, režim
  (`manual`/`dynamic`) v `map.vision`. Hráč dostane mřížku s `fog {active, mode, explored, visible}`, kde
  `explored`/`visible` jsou bitové masky w×h v base64 (`rules/cell_mask.gd`; 60×60 = 600 B místo tisíců čísel).
  Zdi dostane jen ty, které sousedí s prozkoumaným políčkem, s neutrálními id (`x1`…) kromě dveří (ty id
  potřebují k otevření). Tajné dveře, dokud nejsou otevřené, dostane jako obyčejnou zeď bez stavu a id;
  nebezpečí (`hazard`) a poznámky DM nedostane vůbec.
- **MAP-2 – úložiště assetů (`server/asset_store.gd`).** `data_dir/assets/<sha256>.<ext>` + `index.json`.
  Typ se pozná podle obsahu (PNG/JPEG/WebP hlavička), ne podle toho, co klient tvrdí. Server obrázek po nahrání
  sám dekóduje a rozměry bere z něj (ověří, že je to skutečně obrázek, max 16384 px na stranu). Max 25 MB
  (`AssetStore.MAX_BYTES`). Rozběhnuté nahrávání drží server v paměti, nejvýš 2 současně na uživatele,
  po 10 minutách nečinnosti zmizí. Kousky musí jít po pořadí; zopakovaný kousek se potvrdí bez zápisu.
- **MAP-2 – velikost kousku 256 KiB** (`AssetStore.CHUNK_BYTES`). V base64 je to ~350 KB na zprávu, tedy ~1/12
  limitu `Protocol.MAX_MESSAGE_BYTES` (4 MiB) a ~1/24 bufferu WebSocketu (`BUFFER_BYTES` = 8 MiB). Server
  posílá nejvýš 4 kousky na spojení za snímek a jen dokud odchozí buffer spojení nepřesáhne 2 MiB
  (`ServerCore.can_send` ← `WebSocketPeer.get_current_outbound_buffered_amount()`). Klient při nahrávání čeká
  nejvýš na 3 nepotvrzené kousky. Test `test_chunk_size_fits_limits` hlídá oba limity.
- **MAP-2 – kdo smí stáhnout.** Asset patří kampaním (`campaign_ids`): přidá se při nahrání a při uložení
  mapy, která ho používá. DM kampaně stáhne vždy. Hráč jen podklad mapy, která je teď aktivní (průzkum,
  souboj) nebo ji už viděl. „Viděl“ = `state.maps_seen[mid]`, které se nastaví z událostí `explore_started`
  a `combat_started`, takže se odvodí i při přehrání logu. U starých snapshotů stačí prozkoumané buňky.
  Ostatní (cizí kampaň, neviděná mapa) dostane `no_asset`. `dm.save_map` s neexistujícím podkladem skončí
  `no_asset`; rozměry a typ podkladu doplní server ze svého indexu.
- **MAP-2 – klientská cache (`client/asset_cache.gd`).** `user://assets/<sha256>.<ext>`; při čtení z disku se
  ověří sha256 (poškozený soubor se smaže a stáhne znovu). Stahování pokračuje po výpadku od posledního
  celého kousku (`asset.get {from}`; `resume()` po novém `campaign.snapshot`). DM má nahraný obrázek hned
  v cache. V lokální hře čte klient přímo z `AssetStore` serveru v aplikaci (`local_store`), bez druhé kopie.
- **MAP-3 – kreslení (`client/widgets/grid_view.gd`).** Svět má dál CELL = 64 jednotek na políčko. Obrázek
  mapy se kreslí s měřítkem 64/cell_px a posunem −offset_px, s mipmapami a lineárním filtrem. Mimo editor jen
  ta část obrázku, která leží pod mřížkou: okraj mimo mapu by hráčům mohl něco prozradit. Mřížka má barvu
  a průhlednost z mapy; přepínač „Mřížka“ má každý jen u sebe. Na prázdné mapě se mřížka ukáže vždy aspoň
  s neprůhledností 0,18.
- **MAP-3 – mlha** je textura w×h (pixel = políčko) s lineárním filtrem, takže okraje jsou měkké a přechod vede
  od středu k středu políčka. Hráč: neprozkoumané = barva stolu, prozkoumané mimo dohled = 55 % tma. DM:
  neprozkoumané lehce ztmavené (42 %), mimo dohled 18 %, přepínač „Pohled hráčů“ ukáže hráčskou mlhu.
  Mlha se kreslí pod tokeny (vlastní postavy zůstanou čitelné), ikony dveří nad ní. Klient si v mřížce hráče
  označí neprozkoumaná políčka jako nepřístupná, aby náhled cesty nevedl do neznáma; server počítá s celou
  mapou.
- **MAP-3 – zdi a dveře.** Na mapě s obrázkem zdi kreslí jen obrázek. DM je vidí s přepínačem „Zdi“ barevně
  (zeď azurová, dveře oranžové, tajné fialové, okno světle modré, závěs zelený, bariéra šedá, poslední tři
  čárkovaně, body na koncích) a s terénem. Na prázdné mapě je kreslí kód pro všechny: zdi tmavé silné čáry,
  dveře křídlo přes průchod. Dveře mají všude ikonu ve středu úsečky (otevřené, zavřené, zamčené; tajné jen
  pro DM s fialovým okrajem). Klik na ikonu je `door_clicked`. DM dostane nabídku (otevřít, zavřít,
  zamknout, odemknout, odhalit tajné dveře), hráč dveře přepne a server ověří dosah a zámek. DM režim
  „Dveře“ v souboji zmizel, protože ho nahradil klik na ikonu.
- **MAP-3 – úklid.** Smazané dlaždice (`client/theme/tiles`), `tools/make_tiles.gd`, `tools/ui_tiles.gd`
  a dlaždicové barvy a funkce v `UISkin`. Přihlašovací obrazovka přišla o 5% texturu dřeva na pozadí.
  `tools/ui_maps.gd` dělá snímky do `build/preview/maps-v2/`. Podklad jeskyně v něm kreslí kód podle
  geometrie mapy s mřížkou posunutou o okraj (ověření zarovnání), dokud nebude demo mapa z Meshy.
- **MAP-5 – výhled (`rules/vision.gd`).** Polygon viditelnosti úhlovým průchodem: paprsky k vrcholům úseček
  ±0,0002 rad, aktivní množina úseček podle úhlu, plus okraj mapy. Políčko je vidět, když jeho střed leží
  v polygonu (vyhledání hrany podle úhlu, O(log n) na políčko). Nejednoznačná políčka (střed přesně ve směru
  vrcholu zdi, na hraně polygonu nebo na zdi mířící na oko) rozhodne `line_blocked` – stejný test jako
  zaměřování, takže co hráč vidí, na to smí mířit (test porovná výhled s `has_los` na 4 mapách, 0 rozdílů).
  Rohy políček (volitelné v zadání) se nepočítají: pravidla krytí už rohy řeší a výhled ze středu odpovídá
  „co je za rohem, nevidím“.
- **MAP-5 – výkon.** 60×60, 372 zdí (330 úseček blokujících výhled), 6 tokenů: **~10 ms** přepočet,
  **0,23 ms** z cache (Apple M-series, headless; `tests/test_vision.gd::test_performance_60x60` tiskne čísla).
  Cache: políčka viditelná z (geometrie, buňka, velikost) – max 512 záznamů; výsledek `sight_for` podle
  tokenů, mlhy a geometrie – max 64; postavená TacticalGrid podle obsahu – max 16. Geometrie se otiskne
  `hash()` zdí (včetně stavu dveří) a terénu, takže zavření dveří cache samo zneplatní.
- **MAP-5 – kdo se dívá.** Dynamický režim: tokeny družiny (`side == "party"`) na mapě; v souboji na téže mapě
  tvorové družiny ze souboje. Výhled je společný (jako u stolu). Nastavení kampaně `vision_own_only`
  („Každý vidí jen očima svých postav“, výchozí vypnuto) omezí *aktuální* výhled hráče na jeho postavy;
  *prozkoumané* zůstává společné – co družina prošla, si nakreslí kdokoli z ní. DM vidí očima celé družiny.
- **MAP-5 – prozkoumané.** `ServerCore.broadcast` po každé dávce událostí spočítá, co družina právě vidí
  na mapě průzkumu a souboje, a nová políčka zapíše událostí `fog_revealed {map_id, cells, reason:"vision"}`
  (v logu, takže přežijí restart). Ruční režim beze změny: DM odkrývá štětcem a oblastmi.
- **MAP-5 – filtrování.** Hráč dostane cizí tvory a NPC tokeny jen na políčkách, která *právě* vidí; události
  o tvorech mimo výhled zahodí (už dřív podle `creature_visible`), u pohybu cizího tvora zůstane z cesty jen
  viditelná část; nový NPC token v mlze (`explore_token_set`) hráč nedostane. Světlo, tma a darkvision zatím
  nejsou – dohled je neomezený (rozšíření: dosah podle světla na políčku a smyslů tvora v `party_viewers`).
- **MAP-4 – editor (`client/screens/map_editor.gd`).** Nástroje jako čipy v pořadí práce (Podklad, Mřížka, Zdi,
  Dveře, Terén, Oblasti, Pasti, Spawny, Výhled). Mapa je GridView s `clip_to_map = false` (DM vidí celý obrázek
  i mimo mřížku) a oranžovým okrajem mapy. Editor bere levé tlačítko přes signál `gui_input` a `accept_event()`;
  posun (pravé tlačítko, mezerník + tah, dva prsty) a zoom (kolečko, gesto) dál dělá GridView.
- **MAP-4 – přichycení.** Body zdí k rohům políček, se Shiftem k polovinám, s Altem volně (0,01 políčka);
  existující bod do 10 px na obrazovce má přednost (spojené zdi). Tažený bod posune všechny konce na stejném místě.
  Dveře na zeď: úsek mezi sousedními průsečíky zdi s čarami mřížky (rovná zeď → 1 políčko, šikmá 45° → mezi
  rohy), kratší než 0,5 políčka se protáhne; zeď se rozdělí na až 3 kusy.
- **MAP-4 – zarovnání a nahrání.** Nový obrázek se do potvrzení nenahrává: GridView ho kreslí z `bg_override`
  a mřížka se zarovnává v pixelech původního obrázku (tah přes N × M, šipky ±1 / ±0,1 px, +/− ±0,1 px, počet
  políček). „Použít obrázek“ teprve zmenší (LANCZOS, min(1, 100/políčko, 4096/delší strana), volba 6144 px)
  a uloží WebP 0,85 (`client/map_import.gd`), přepočítá políčko i posun a nahraje přes AssetCache. Uložit mapu
  s nepotvrzeným obrázkem nejde. Odhad mřížky po nahrání: šířka obrázku / dosavadní počet sloupců.
- **MAP-4 – soubory.** `client/file_picker.gd`: na počítači FileDialog (nativní), na webu `<input type=file>`
  + FileReader `readAsDataURL` → base64 řetězec do callbacku (řetězec přes JavaScriptBridge projde spolehlivě
  i u desítek MB), uložení `download_buffer`. Balíček .zip = `map.json` (bez prozkoumaných políček)
  + `background.<ext>`; import ponechá id upravované mapy a obrázek znovu nahraje (sha256 vyjde stejně).
  Kopírování JSON do schránky z editoru zmizelo (import JSON mapy zůstal v záložce Mapy).
- **MAP-4 – zpět / znovu.** Snímky celé mapy (max. 60); šipky a posuvníky se do 1 s slučují do jednoho kroku.
- **MAP-6 – Universal VTT (`MapImport.parse_uvtt`).** Souřadnice jsou v políčkách od `map_origin`; mřížka
  začne prvním celým políčkem obrázku (posun = (ceil(origin) − origin) · pixels_per_grid), zdi se posunou
  o celé políčko. `line_of_sight` i `objects_line_of_sight` → zdi (navazující úseky v přímce se spojí),
  `portals` → dveře (`closed` → zavřené / otevřené). Body přes okraj se přitáhnou na okraj, úsečky celé mimo
  se zahodí. `lights` a `environment` se přeskočí (editor to napíše; světlo zatím pravidla neřeší).
  Velký soubor: JSON i base64 dekóduje engine; 2000 zdí < 1 s (test).
- **MAP-6 – ověření formátů (21. 12. 2026).** Pole mřížky, lomené čáry, objekty a dveře odpovídají
  [popisu UVTT od Arkenforge](https://arkenforge.com/universal-vtt-files/). Posun podle `map_origin`
  a koncové body `portals[].bounds` odpovídají i [popisu převodu souřadnic](https://gravewright.com/docs/en/universal-vtt.html).
  Testy používají vlastní syntetická data. Nastavení bufferů a měření fronty vychází z
  [rozhraní WebSocketPeer](https://docs.godotengine.org/en/4.6/classes/class_websocketpeer.html).
  V Godotu 4.7.2 ověřuje `test_network_map_image_explore_and_fight` skutečný přenos PNG po více částech,
  uložení do cache, pohyb s mlhou a přechod do souboje.
- **MAP-6 – Goblinní doupě (21. 12. 2026).** Automatické dělení podle barvy chybně uzavíralo chodbu
  a strážnici. V `tools/make_demo_map.gd` jsou ručně obkreslené body v pixelech originálu, vně polygonu
  jsou nepřístupná políčka. Mřížka 24 × 16 po 50 px s posunem (0, 48) vynechá prázdné okraje a sedí na
  dlažbě strážnice. Test kontroluje dostupnost všech průchozích polí po otevření dveří.
  Podklad je WebP v `data/demo/map_cave1_bg.bin`, aby ho Godot zabalil jako původní bajty.
  Nová demo kampaň ho uloží přes AssetStore. Restart ponechá uživatelské úpravy. Prompt je v
  [client/theme/maps/PROMPTS.md](client/theme/maps/PROMPTS.md). Do exportů nepatří náhledy z `build/`
  a do gitu ani druhý přepis konverzace `session-two.txt`.
- **MAP-6 – cache na webu.** Nový profil headless Chrome s hráčem v souboji po prvním načtení
  zaznamenal jedno `asset.get` a jedno `asset.done`. Po obnovení se stejnou adresou přišel nový
  `campaign.snapshot`, na snímku zůstala jeskyně a další `asset.get` neodešlo. Webový `user://assets`
  v IndexedDB tedy přežil reload. Volba `--check-map-cache` v `tools/web_check.py` hlídá oba průchody.
- **MAP-7 – podklad světa (21. 12. 2026).** `world.background` má shodná metadata jako podklad souboje.
  Obrázek se přizpůsobí rozsahu světa bez deformace, buňky mohou být obdélníkové. Kreslení, kliknutí i zoom
  používají stejný rozměr buňky. Původní `terrain` se uchová a po odebrání obrázku je znovu editovatelný.
  Piny zůstávají na svých souřadnicích. Odkrytí se řídí stejnými poli jako u terénu. Mlha s měkkým okrajem
  je jedna textura, jejíž pixely odpovídají buňkám světa.
- **MAP-7 – přístup k obrázkům.** Server používá pro metadata i stažení světa `WestMarches.player_background`.
  Hráč dostane obrázek, pokud existuje aspoň jeden odkrytý pin. Skrytí posledního pinu zamezí novému stažení
  přes mapu světa. Dříve staženou kopii hráč přirozeně má. Pouhé id obrázku z cizí kampaně nestačí k přiřazení
  podkladu ani k přeskočení uploadu. Totožné obrázky nadále sdílejí jeden soubor na disku.
- **MAP-7 – kontrola na šířce 430 px.** Pevné postranní panely zakryly náhled mapy. Při nedostatku místa
  se nástroje přesunou pod mapu a v editoru souboje se přepíná mezi monstry a družinou. Iniciativa má
  samostatný řádek a limit oddálení 0,1 umožní zobrazit vchod do jeskyně i na telefonu.

## Obsah do 5. úrovně, světlo a zálohy (28. 12. 2026, větev `obsah-uroven-5`)

- **LVL-1 – zdroj obsahu.** Všechna čísla (monstra, kouzla, povolání, druhy) jsou opsaná ze SRD 5.2.1 a zkontrolovaná
  proti jeho tabulkám. České popisy jsou vlastní krátká shrnutí.
- **LVL-2 – Multiattack.** Monstrum má `multiattack {count, attacks{id: max}}`, postava `attacks_per_action`. Jedna akce
  Attack otevře počítadlo útoků v tahu; útok mimo seznam Multiattacku je samostatná akce. Zvláštní akce (dech, pavučina)
  jsou kouzla s id `<monstrum>:<akce>` a obnovou hodem d6 na začátku tahu.
- **LVL-3 – volby povolání z dat.** `picks` v `classes.json` (povolání i podtřída): klíč, úroveň, počet podle úrovně,
  možnosti nebo zdroj (`skills`, `class_skills`, `cantrips:<seznam>`, `rituals:1`). Postava je drží v `picks{klíč: [id]}`,
  id volby je zároveň schopnost. Validace, tvorba postavy i postup na úroveň z toho staví stejné mřížky.
- **LVL-4 – „při zásahu“.** Smity, Stunning Strike, Cunning Strike, Open Hand a dary Goliathů se zapnou předem u útoku
  (`action.riders`) a platí se, až když útok zasáhne. Nepotřebují proto výzvu uprostřed hodu.
- **LVL-5 – reakce na zranění.** Uncanny Dodge, Deflect Attacks a Stone's Endurance přijdou jako jedna výzva s možnostmi,
  Hellish Rebuke a Storm's Thunder jako druhá po zranění. Cutting Words a Bardic Inspiration se nabídnou jen tehdy,
  když kostka může výsledek změnit.
- **LVL-6 – Wild Shape.** Podoby jsou zvířata z dat bez létání do CR ¼ (od 4. úrovně ½). Mění se pole tvora, původní
  hodnoty drží `shape_orig`; vlastní HP, Int, Wis, Cha a schopnosti zůstávají, dočasné HP = úroveň druida.
- **LVL-7 – co řeší DM.** Pět metamagií bez automatiky (Empowered, Extended, Seeking, Subtle, Transmuted), Divine Sense,
  přivolaní tvorové (Find Familiar, Find Steed), jazyky a nástroje. Kouzla bez automatického účinku mají `utility` a v UI „·“.
  Na 4. úrovni je jen zvýšení vlastností, ne jiné featy.
- **LVL-8 – odpočinek.** Dlouhý vrací všechny kostky životů (pravidla 2024, dřív se vracela polovina). Krátký sám použije
  Arcane Recovery a Sorcerous Restoration, když je co obnovit, a vrátí sloty Pact Magic. Magical Cunning se spustí
  utracením zdroje na kartě postavy.
- **LVL-9 – portréty.** Nová povolání si půjčují obrázek nejbližšího ze čtyř původních (`PORTRAIT_CLASS`). Od 28. 12. 2026 mají
  portrét všechna monstra a všech 9 druhů. Druhá dávka vznikla po čtyřech v jednom obrázku (`tools/split_portraits.py`), viz `PROMPTS.md`.
- **SVT-1 – světlo.** `light {ambient, sources[]}` v mapě a v mřížce souboje, úrovně 0 tma / 1 šero / 2 jasno po políčkách
  (`rules/light.gd`). Jasná mapa nic nepočítá a chová se jako dřív. Zdroj svítí do kruhu, zdi stíní stejným výhledem jako vidění.
- **SVT-2 – kdo vidí.** Políčko je vidět, když je na něm aspoň šero, nebo je v dosahu darkvision či blindsight. Ve tmě
  tedy platí nevýhoda na útok proti nespatřenému cíli, výhoda proti tomu, kdo útočníka nevidí, a jde se skrýt.
  Nevýhodu na Perception v šeru určuje DM.
- **SVT-3 – co dostane hráč.** Místo zdrojů světla jen masky jasno / šero pro políčka, která právě vidí, a záři viditelných
  zdrojů. Cizí pochodeň mimo dohled tak neprozradí. Nesené světlo má postava na kartě (`light`), NPC na tokenu.
- **SVT-4 – UVTT.** Světla se importují (`range` = šero, půlka = jasno), okolí podle `environment.ambient_light`.
- **ZAL-1 – zálohy.** Data jsou na local-path jednoho uzlu, proto CronJob na node4 posílá archiv přes TCP příjemci na node5.
  Příjemce nic nevydává, jen přijímá. Tokeny přihlášení v záloze nejsou. Nasazuje se zvlášť přes `deploy/zaloha.sh`.
- **ZAL-2 – zápis dat.** `save_text_atomic` dřív cílový soubor před přejmenováním smazal, po výpadku proudu mohl zmizet.
  Teď se přepisuje přejmenováním. Neúplný poslední řádek `events.jsonl` se při načtení ukončí, aby se k němu
  nepřilepila další událost.
- **UI-1 – míření kuželů.** Kužel, krychle a čára od sesílatele se teď míří myší. Dřív letěly vždy doprava.
- **ZON-1 – oblasti kouzel (`rules/zones.gd`).** Kouzlo s klíčem `zone` nechá na mapě oblast v `combat.zones`. Umí zakrýt výhled
  (`heavy` mlha, `dark` magická tma), obtížný terén, účinek při vstupu, na začátku a konci tahu, zranění za pohyb a ticho.
  Zmizí s koncentrací, přesunem nebo tlačítkem DM „Zrušit oblast“. Účinek dostane tvor z jedné zóny nejvýš jednou za tah.
- **ZON-2 – zjednodušení.** Mlha i tma zakrývají stejně zevnitř, zvenku i skrz (v pravidlech je z tmy ven vidět). Zranění
  Spike Growth se sečte za úsek pohybu. Web nehoří, Deafened v Silence a vítr rozhánějící mlhu řeší DM.
- **ZON-3 – pohyb.** Obtížný terén zóny se promítne do mřížky, cesta se jí proto vyhne, když to jde. Náhled cesty
  varuje názvem oblasti. Vstup s účinkem pohyb přeruší, po úspěšné záchraně pokračuje.
- **CHT-1 – hody z chatu (`server/chat_command.gd`).** `/r 2d6+3 popis` (i `2k6`), `/r 1d20+5 výhoda`, `/rs` vidí jen DM
  a autor, `/s text` šepot DM (DM: `/s jméno text`). Hází server. Neznámý příkaz se neodešle, vrátí nápovědu.
  Hod z chatu nic nemění ve hře – útoky a záchrany dál jdou přes akce a „Žádost o hod“.
- **CHT-2 – text od lidí v logu** se zbaví hranatých závorek, aby nešlo psát BBCode (obrázky, barvy, odkazy).
- **ODP-1 – příprava po dlouhém odpočinku.** Co a kolik jde vyměnit, je v `classes.json` (`rest_change`): Cleric, Druid
  a Wizard celý seznam kouzel (Wizard i jeden cantrip), Paladin a Ranger jedno kouzlo, Fighter a Barbarian jednu zbraň
  Weapon Mastery, Paladin, Ranger a Rogue všechny, Druid i krajinu kruhu. Odpočinek nastaví postavě `rest_open`, první uložená změna
  ho zruší; DM může přípravu měnit kdykoli. V souboji to nejde. Bard, Sorcerer a Warlock mění kouzla jen při postupu.
- **HAN-1 – handout s obrázkem.** DM ho vybere ze souboru, klient ho zmenší na 1600 px (WebP) a nahraje stejnou cestou jako
  mapy. Stáhnout ho smí DM a hráči, kterým byl handout poslaný. Text může chybět. Na TV (režim stolu) se ukáže, jen když
  je pro všechny.
- **TST-1 – zátěžový test (`tools/fuzz_combat.gd`).** Náhodné postavy proti náhodným monstrům s náhodnými akcemi; hlídá chyby
  skriptů, meze HP, slotů a zdrojů, pozice, koncentraci, pohled hráče a shodu s přehráním logu. Krátký běh je i v testech.
  Po větší změně pravidel stojí za to pustit `--runs=200`. Našel mimo jiné, že Sleep nikdy neskončil bezvědomím.
- **PHB-1 – nikdo nezůstane stát v cizím prostoru.** Kdo při průchodu uvázne (pavučina, příležitostný útok) nebo se zvětší
  při Wild Shape, uhne na nejbližší volné místo. Velkou podobu nejde zvolit, když se nevejde.
- **ZVR-1 – zvířata.** Rozběh (Gore, Hooves, Ram) = poslední rovný úsek pohybu aspoň dané délky směrem k cíli, platí pro jeden
  útok. Hejna projdou cizím prostorem, ale nekončí v něm. Swallow a podobné zvláštnosti řeší DM (jsou v popisu).
- **BEZ-1 – očista zpráv ze sítě (`net/message_schema.gd`).** Každá zpráva projde kontrolou typů a mezí dřív, než ji dostane router;
  špatná hodnota se zahodí a platí výchozí. Důvod: jedna zpráva s číslem místo seznamu (`"prepared": 999999999`) dokázala
  server zaseknout na minuty. U tvorby postavy projdou jen volby – vybavení, zlaťáky ani XP si hráč poslat nemůže.
  Nový klíč ve zprávě = přidat ho do `TOP` (jinak projde bez kontroly typu).
- **BEZ-2 – `tools/fuzz_server.gd`** posílá serveru tisíce rozbitých zpráv od hráčů i DM a hlídá chyby, pomalé zprávy a to, že se
  uložená kampaň znovu načte. Krátký běh je v testech.
- **VYB-1 – vybavení (`rules/items.gd`).** Položka inventáře = `{item, qty, equipped, attuned}`. Kouzelná zbraň nebo zbroj je
  základ + úprava v id (`longsword+1`, `plate_armor+mithral`), nedrží se zvlášť v datech. Nošené předměty mají účinky
  v `gear.json` (`wear`), jednorázové v `use`. Místo na těle je jedno na druh (prsteny dva), nová věc nahradí starou.
- **VYB-2 – lektvary a svitky v souboji** jsou pseudo-kouzla `item:…` a `scroll:…`, kus z inventáře je zdroj. Počet se po
  souboji odečte. Svitek použije jen ten, kdo má kouzlo v seznamu a dosáhne na jeho kruh (hod na vyšší kruh řeší DM).
- **VYB-3 – zjednodušení.** Oblékání a ladění jde kdykoli mimo souboj (čas hlídá DM), štít se v souboji nemění. Flame Tongue
  hoří pořád. Healer's Kit nemá deset použití na kus, počet kusů = počet použití. Zbroj bez zdatnosti nejde nasadit.
- **VYB-4 – opisování svitků.** Kouzelník zaplatí 50 zl za kruh; kouzlo je v knize navíc (`copied_spells`).
- **KZL-9 – škálují jen skutečné cantripy.** Dřív se na 5. úrovni zdvojnásobil i Divine Spark a Land's Aid.
- **TEL-1 – úzké obrazovky.** Dialogy berou velikost z `UITheme.fit()` a mřížky voleb počet sloupců z `UITheme.screen_size()`
  (1 sloupec na 260 jednotek). Řádky, které by se nevešly, se lámou přes `HFlowContainer`.
- **TEL-2 – dotyk (`client/widgets/touch_nav.gd`).** Klik se počítá až zvednutím prstu, který se neposunul; myš, kterou Godot
  z dotyku dopočítává, mapa ignoruje. V editorech je vypnutý (prst tam kreslí jako myš), u štětce mlhy taky.
- **TEL-3 – míření prstem.** Plošné kouzlo se prvním klepnutím jen zamíří (prst nemá náhled pod kurzorem), sešle ho tlačítko
  nebo druhé klepnutí na totéž pole. Na úzké obrazovce mapa sama jede za tím, kdo je na tahu.
- **SPO-1 – společníci (`rules/companions.gd`).** Seznam `companions` na kartě postavy; v souboji a průzkumu mají id
  `co_<postava>_<společník>`, stranu družiny a ovládá je hráč, kterému postava patří. HP po souboji zůstává na kartě, na 0 HP
  společník zmizí a jde ho vyvolat znovu. Dlouhý odpočinek ho vyléčí.
- **SPO-2 – kdo smí co.** Hráč si přivolá jen to, na co má kouzlo (kouzelníkovi stačí kniha). Cenu a čas seslání hlídají hráči.
  V souboji přivolává jen DM. Familiár neútočí ani příležitostně (vlastnost `no_attacks`), s Pact of the Chain smí.
- **SPO-3 – zjednodušení.** Oř hází vlastní iniciativu, v sedle ale hraje s jezdcem (JZD-1). V průzkumu zabírá jedno pole.
  Družina vidí i očima společníků, bonusovou akci na to nehlídáme.
- **SPO-4 – `dm.set_control`.** DM změní stranu a ovládání kteréhokoli tvora v souboji (okouzlené monstrum, najatý žoldnéř).
- **KZL-10 – Counterspell.** Krok `magic.counter` před sesláním se postupně ptá nepřátel, kteří ho umí, vidí sesilatele do 60 stop
  a mají reakci i slot 3. kruhu. Na cantripy se neptá (výzva by skákala pořád), Subtle Spell výzvu obejde. Ve výzvě je název kouzla.
  Counterspell na Counterspell appka neřeší. Svitek nebo seslání zdarma se přerušením spotřebuje.
- **KZL-11 – teleport velkého tvora** kontroluje celý jeho prostor (dřív jen levé horní políčko).
- **SVT-5 – slunce.** Okolní světlo `sun` je jasno, které navíc vadí tvorům s `sunlight_sensitivity` (útoky, ověření) a
  `sunlight_weakness` (i záchrany). Zdroj nebo nesené světlo s `sun: true` (Daylight) platí jen ve svém jasném okruhu. Výhled se
  kvůli slunci nepočítá. V mlze a magické tmě slunce nevadí.
- **JZD-1 – jízda (`rules/actions/riding.gd`).** Jezdec stojí v prostoru oře (`mount`, `ride_n`) a sám ho nezabírá. Oř hraje v jezdcově
  tahu (událost `mount_ready`) a jeho vlastní pořadí se přeskakuje; po sesednutí už v tom kole znovu nehraje. Když jezdec
  nemůže jednat, hraje oř sám ve svém pořadí.
- **JZD-2 – co smí.** Pohyb, Dash, Disengage, Dodge a bonusové schopnosti ze statblocku. Vede ho ten, kdo na něm jede, i když patří DM.
  Každý oř se bere jako vycvičený. Na postavách a na tom, kdo sám jede, se jezdit nedá.
- **JZD-3 – pády.** DEX DC 10, když je sražen jezdec nebo oř, nebo se oř hýbe proti své vůli. Odstrčený jezdec sletí vždy.
  Bezvědomý spadne hned. Při smrti oře rozhoduje záchrana jen o tom, jestli jezdec dopadne na nohy.
- **OCH-1 – Sanctuary (`rules/actions/wards.gd`).** Záchranu hází útočník dřív, než cokoli utratí. Neúspěch = útok ani kouzlo se nekoná,
  akce i slot zůstávají a na stejný cíl už v tom tahu mířit nejde. Platí na útoky a na kouzla, která zraňují vybrané cíle, ne na plošná.
- **OCH-2 – Warding Bond.** Sesilatel utrží přesně tolik, kolik chráněnec po rezistenci (typ `bond`, nic ho nesnižuje). Nové pouto na
  kohokoli z dvojice to staré ruší, takže nejde udělat kruh.
- **MON-1 – vlastnosti monster (`rules/actions/monster_traits.gd`).** Data: `features` (stench, fire_aura, redirect_attack…), u útoku
  `on_hit` (`ignite`, `drain_str`, `curse`), `recharge` (útok s obnovou), `damage_vs_bloodied` a `charge.then` (útok navíc po sražení).
- **MON-2 – hoření.** Efekt `start_turn_damage` s `burning: true`, nesčítá se. Akce „Uhasit se“ ho zruší a tvor je Prone.
- **MON-3 – vysátá Síla.** Efekt `str_drain` zhorší útoky Silou, záchrany a Athletics (`Creature.str_shift`). Do uložené postavy se nepíše.
- **MON-4 – Redirect Attack.** Ptá se před hodem na útok, i u kouzel s útočným hodem. Volitelné reakce monster bez odpovědi = ne.
- **KOU-1 – volba při seslání.** `options` v kouzle (seznam, nebo `skills` | `abilities` | `damage_types`), v akci klíč `option`. Hodnota
  se do efektu dosadí za `$option`, efekt s `option` platí jen pro danou volbu. Bez volby platí první možnost.
- **KOU-2 – Enlarge/Reduce.** Velikost žetonu se nemění (stejně jako u Large Form), počítá se jen Síla a zranění. Spojenec záchranu nehází
  (`willing_ok`).
- **KOU-3 – Plant Growth a Gust of Wind.** Porost je zóna `overgrown` (políčko stojí čtyřnásobek), vítr čára s `width_ft: 10`.
- **TÁB-1 – kouzla mimo souboj.** Zpráva `char.cast`, pravidla v `rules/camp_magic.gd`, server `server/camp_commands.gd`. Cíle jen postavy
  družiny, které nejsou v souboji. Když by kouzlo nikomu nepomohlo, neprojde a slot zůstane. Vzdálenosti se neřeší.
- **TÁB-2 – Aid a Mage Armor před bojem.** `aid` a `mage_armor` na postavě platí do dlouhého odpočinku a jdou s ní do souboje.
- **DM-1 – přesun žetonu.** Když se tvor na vybrané pole nevejde, server ho postaví na nejbližší volné místo.
- **HRÁ-1 – výzvy jen když mají smysl.** Cutting Words na zranění se ptá, jen když by úder spoluhráče srazil a kostka tomu může zabránit;
  Tactical Mind a inspirace na ověření jen při neúspěchu, který jde dohnat; vrácení úderu jen když je zranění na nule.
- **HRÁ-2 – Primal Knowledge.** Síla se použije sama, když je oprava nejvýš o 3 horší než původní (výhoda z Rage to vyváží).
- **HRÁ-3 – Memorize Spell.** Krátký odpočinek nastaví `rest_open` a `rest_short`; `CharacterBuilder.rest_changes` pak dovolí jen jedno kouzlo.
- **MON-5 – proměny monster.** `specials` s účinkem `form`, událost `SHAPE_CHANGED`. Hráč dostane jen `look` (jméno, portrét), `shape`
  a `shape_orig` jsou tajné. DM vidí na kartě pravou podobu.
- **MON-6 – nehmotní tvorové.** Vlastnost `incorporeal`: zeď, skála i tvor = obtížný terén. Uvnitř zdi appka zastavit nenechá, takže zranění
  za konec tahu v předmětu odpadá.
- **POH-1 – změna rychlosti v tahu.** `Engine.emit` po účinku nebo proměně tvora na tahu upraví `move_left` o rozdíl rychlostí. Rychlost 0 se
  přeskakuje (tvor se nehne a zbytek pohybu mu zůstane). Na začátku a konci tahu se počítá jen jednou.
- **HRÁ-4 – metamagie.** V akci jde nejvýš jedna v klíči `metamagic`; `empowered: true` je zvlášť, Seeking je výzva po minutém útoku.
  Empowered přehodí kostky v dolní polovině (nejvýš Cha) a bod strhne, jen když nějaká taková padne. Transmuted bere cílový typ z `damage_type`
  a platí i pro zónu a opakování kouzla (`transmute`). Metamagie jen pro kouzla se seznamem `classes` (ne pro dech Dragonborna ap.).
- **SRV-1 – záznam kostek.** `RulesEngine.rolled` drží všechny kostky poslední akce i pozice hodů; `edit_roll` podle nich přehrává. Jen v paměti,
  po restartu serveru se vrací ke kostkám z událostí `roll`.
- **TEST-1 – zátěžový test losuje i volby povolání** (metamagie, invokace, styl lovce, cantripy), dřív bral vždycky ty první.
- **KOU-4 – Calm Emotions.** Strach a okouzlení rovnou zmizí (podle SRD se jen potlačí). Lhostejný tvor (`indifferent`) neútočí a končí to
  zraněním jeho samého; zranění jeho spojenců hlídá DM.
- **KOU-5 – vlastní Haste a nové soustředění.** Appka ho nedovolí: konec Haste sesilatele zneschopní a nové soustředění by hned padlo.
- **VÝP-1 – generátor bez AI.** Vše z tabulek a pravidel, stejné semínko = stejný výsledek. Tři semínka (story, map, fights), aby šlo přehodit jen část.
- **VÝP-2 – mapa vzniká u DM, server ji jen ověří.** `MapGen` je čistá logika, `MapPainter` kreslí v SubViewportu (dva průchody: maska terénu, malba)
  a výsledek se nahraje jako běžný obrázek mapy. Zdi pro pravidla i obrys v obrázku jsou ze stejných bodů.
- **VÝP-3 – `dm.save_adventure` ukládá naráz** mapu, souboje, wiki a scénář; když něco neprojde kontrolou, neuloží se nic. Výpravy zná jen DM.
- **VÝP-4 – mazání výpravy** nechá záznamy wiki, které už hráči znají. Mapu, na které se hraje nebo kterou používá jiný souboj, smazat nejde.
- **VÝP-5 – rozpočet soubojů** podle SRD: běžné souboje Low/Moderate, závěr High (podle obtížnosti), velitel nejvýš CR úroveň + 2, nejvýš 2 nepřátelé
  na postavu (strop 9).
- **NAS-1 – kontrola image zkušebním podem.** `deploy.sh` spustí na uzlu pod se stejnými image a příkazem `true`; běžící verze se nedotkne, dokud neprojde.
- **OBCH-1 – peníze.** `gold` zůstává v celých zlaťácích (staré kampaně beze změny), zbytek do zlaťáku je v `cp` (měďáky). Počítá se vždy
  v měďácích přes `Money`. Stříbrňáky a měďáky se jen vypisují, elektrum ani platina se nepoužívají.
- **OBCH-2 – ceny.** Běžná výbava podle SRD (`cost_gp`), kouzelné předměty podle vzácnosti (Uncommon 400, Rare 4 000…), spotřební za polovinu,
  svitky dvojnásobek ceny opsání, kouzelná zbraň = základ + vzácnost. Výkup za polovinu, cennosti za plnou cenu.
- **OBCH-3 – cennost je předmět s id `val:<měďáky>:<název>`**, nepotřebuje záznam v datech a cenu si nese s sebou.
- **OBCH-4 – cenu počítá server.** Klient pošle cenu, kterou hráč viděl; když se mezitím změnila, obchod neproběhne. `rev` brání tomu, aby DM
  uložením staré úpravy vrátil něco, co si už někdo vzal.
- **OBCH-5 – kořist ze souboje** navrhne klient DM z tabulky (`rules/loot.gd`, vlastní čísla podle CR). Mince mají jen druhy, které něco vlastní
  (humanoidi, obři, víly, draci, běsi, nemrtví, nebešťané), zbraně zbydou asi z třetiny.
- **AUT-1 – autopilot je pravidlo, ne AI.** `Autopilot.next()` jen vybere běžnou akci, engine ji ověří a vyhodnotí stejně jako od DM (log, vrácení, úprava hodu).
- **AUT-2 – chování.** Int 8+ doráží raněné a ruší soustředění, ostatní jdou po nejbližším. Postavy na 0 HP nechávají být všichni, dorážet může jen DM ručně.
  Schované hrdiny monstrum nehledá poslepu, zkusí Search.
- **AUT-3 – převzetí.** Vlastní akce DM nebo Vrátit akci autopilota zastaví do konce tahu, jinak by vrácenou akci hned zopakoval.
- **AUT-4 – bez DM se nehraje.** Když je DM odpojený nebo není na koho útočit (všichni leží), autopilot čeká.
- **AUT-5 – nastavení.** Zapnutí jednotlivých monster žije v paměti jen po dobu souboje, trvalé je `settings.autopilot`. Hráči o autopilotovi nevědí.
- **ČAS-1 – herní čas** je počet minut (`state.clock`), kampaň začíná dne 1 v 8:00. Souboj čas neposouvá. Staré kampaně začnou na dni 1.
- **ČAS-2 – co přetrvá souboj.** Účinky kouzel s trváním od 10 minut, jen na postavách a jen když soustředění drží někdo z družiny. Oblasti na mapě
  (Web, Fog Cloud…) souboj nepřežijí. Trvající účinky mají v souboji `eid` od −100 dolů, ať se nepletou s novými.
- **ČAS-3 – kouzlo mimo souboj se odehraje na zkušební scéně** (`Lasting.scene`): stejný engine jako v boji, uloží se jen to, co po něm na postavě zbyde.
- **ČAS-4 – snížené maximum HP** (Life Drain, kletba mumie) je na kartě jako `hp_max_loss` a mizí dlouhým odpočinkem, pokud ho nedrží kletba.
- **CES-1 – čísla cestování.** Tempo, míle za den, DC orientace a sběru a záchrany při dlouhém pochodu jsou z SRD. Vlastní jsou: šance na setkání
  (6–20 % každé 4 hodiny), bloudění (1d4 hodiny), výnos sběru (2 porce + 1 za každých 5 nad DC) a tabulka počasí.
- **CES-2 – zjednodušení.** Záchrana proti krutému mrazu a horku se hází jednou za etapu, ne každou hodinu. Voda se hlídá jen v suchém podnebí (měch = den).
- **CES-3 – jídlo se jí při dlouhém odpočinku na cestě**, v bezpečném místě (pin „bezpečné místo“) ne. Hlad začne vyčerpávat pátým dnem.
- **CES-4 – hráči vidí** čas, počasí, tempo a okolí cesty, kterou prošli. Hody, bloudění a chystaná setkání vidí jen DM.
- **ÚRO-1 – strop 10. úroveň a 5. kruh** (`CharacterBuilder.MAX_LEVEL`, `MAX_SPELL_CIRCLE`). Data podtříd od 6. úrovně jsou v `subclass.levels`.
- **ÚRO-2 – Heroic Inspiration** se nabídne po minutém útoku (nejvýš jednou za tah) a po nepovedené záchraně, ne u každého hodu.
- **ÚRO-3 – co se vybírá samo.** Typ zranění u Divine Strike a spol. je ten, proti kterému se cíl nejhůř brání. Self-Restoration sundá první
  z Frightened, Charmed, Poisoned. Gift of the Protectors zachrání prvního, kdo by padl.
- **ÚRO-4 – aury paladina** platí, dokud je při vědomí; kdo do ní vejde, Frightened a Charmed ztratí na začátku svého tahu.
- **ÚRO-5 – přivolaní tvorové** jednají hned po sesilateli a zmizí s koncem soustředění. Základ mají v `monsters.json` se `summon: true`.
- **ÚRO-6 – Dominate** přehodí ovládanému stranu a ovladače, původní si pamatuje v `own`. Postavu ovládnutou monstrem hraje DM.
- **ÚRO-7 – Polymorph** nechá cíli jeho HP a HP podoby přidá jako dočasné; když dojdou, proměna končí.
- **MON-7 – monstra CR 4+** vznikla převodem textu SRD (čísla) a ručním dopsáním zvláštních akcí. Nová pole: `target.needs` (cíl musí být ve stavu,
  `needs_mine` = drží ho tenhle tvor), `with` (stav trvá, dokud trvá jiný od stejného zdroje), `start_damage` (zranění na začátku tahu, dokud
  stav trvá), `ft` (na jakou dálku drží sevření), `absorb`, `hit_back`, `end_aura`, `stench`, `gaze`, `pools`, `spellcasting.cast_at` a `quick`.
- **MON-8 – zjednodušení.** Tvora může svírat jen jeden držitel. Barbed Hide, Whelm a Vortex zraňují na začátku tahu oběti (podle SRD na začátku
  tahu monstra). Spolknutí je Blinded, Restrained a zranění, úplné krytí a vyvrhnutí řeší DM. Rozdělení slizu, posednutí duchem, vír džina
  a oživení stromů řeší DM. Protective Magic má pevně 2× Shield a 1× Counterspell. Half-Dragon je po rudém drakovi.
- **MON-9 – dech a aury velkých tvorů** vycházejí z políčka nejblíž k cíli, emanace se měří od okraje jejich prostoru.
- **MON-10 – kouzlo v Multiattacku.** Id kouzla nebo zvláštní akce v `multiattack.attacks` znamená, že jde použít místo jednoho útoku.
- **LEG-1 – legendární akce** jsou krok po konci tahu (`leg.offer`), nejvýš jedna na tvora. Po tahu spojence se appka ptá, jen když by jinak akce
  do začátku jeho tahu propadly. Přesun o půl rychlosti vede appka nejkratší cestou a příležitostné útoky platí. V doupěti by byly 4, bereme 3.
- **POR-1 – odvozené portréty.** Přebarvení a zrcadlení hotových obrázků, než se vygenerují vlastní. Kdo obrázek nemá, má kolečko s iniciálami.
