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
