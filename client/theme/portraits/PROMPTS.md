# Portréty – zadání pro Meshy

Celkem 237 portrétů ve dvou dávkách. Druhá (154, prosinec 2026) je na konci souboru.

## První dávka

Portréty postav, monster a NPC vygenerované v Meshy text-to-image (model `nano-banana-pro`, poměr 1:1,
9 kreditů za obrázek, 83 obrázků = 747 kreditů). Na výslovné přání uživatele, viz DECISIONS.md.

## Šablona promptu

`$SUBJ` se nahradí popisem z tabulky níže:

```
Square head-and-shoulders character portrait of $SUBJ, for a fantasy tabletop game, three-quarter view facing the viewer. Tight crop: the head is centered and fills most of the image. Plain dark neutral background with a subtle smooth gradient that fills the entire square edge to edge. Hand-painted realistic fantasy illustration, muted natural colors, soft dramatic key light from the upper left. Not a token or medallion: no circle, no ring, no frame, no border, no text, no watermark.
```

## Postup

1. Vygenerovat obrázky do `meshy_output/<projekt>/<id>/image_0.png` (mimo git i mimo Godot).
2. `"$GODOT" --headless --path . --script res://tools/make_portraits.gd -- --src=meshy_output/<projekt>`
   – ořízne na čtverec, zmenší na 384 px, uloží `client/theme/portraits/<id>.jpg` + `.import`
   a přegeneruje seznam `client/theme/portrait_list.gd`.
3. `"$GODOT" --headless --path . --import`

## Id portrétů

- `m_<monster_id>` – monstrum (homebrew monstrum si může vybrat jiný portrét),
- `pc_<druh>_<povolání>_<m|f>` – postava (výchozí podle druhu a povolání, hráč může změnit),
- `npc_<povolání bez diakritiky>_<m|f>` – NPC z generátoru (`NpcGen.OCCUPATIONS`).

## Seznam

| id | popis |
|---|---|
| `m_bandit` | a human bandit with a dark hood and a scarf over the lower face, narrowed eyes, worn leather jerkin |
| `m_bugbear_warrior` | a bugbear warrior: a large hairy goblinoid with coarse brown fur, a bear-like snout, long pointed ears and a fierce scowl, wearing hide armor |
| `m_cultist` | a human cultist in a dark crimson hooded robe, the face half in shadow, pale skin, a bone pendant |
| `m_dire_wolf` | a huge dire wolf with dark shaggy fur, a massive head, scarred muzzle and glowing amber eyes |
| `m_giant_rat` | a giant rat with mangy brown fur, beady red eyes, long whiskers and yellow incisors |
| `m_goblin_warrior` | a small goblin warrior with green skin, long pointed ears, sharp yellow eyes and a toothy grin, wearing crude scavenged leather armor |
| `m_guard` | a human town guard in a steel kettle helmet and a blue-and-yellow quartered tabard over mail, holding a spear |
| `m_hobgoblin_warrior` | a hobgoblin warrior: a tall disciplined goblinoid soldier with dark orange skin, a flat nose and pointed ears, wearing lacquered red-black plate armor |
| `m_ogre` | an ogre: a huge brutish giant with warty grey-tan skin, a heavy underbite with crooked teeth, small eyes and a crude hide mantle |
| `m_skeleton` | an animated human skeleton warrior with faint cold blue light in its eye sockets, wearing a rusty dented helmet and scraps of mail |
| `m_tough` | a burly human thug with a shaved scarred head, a broken nose and a leather jerkin, cracking knuckles |
| `m_wolf` | a grey wolf with thick fur, ears forward, bared fangs and piercing amber eyes |
| `m_zombie` | a rotting human zombie with grey-green skin, sunken milky eyes, torn peasant clothes and a slack jaw |
| `npc_bylinkarka_f` | a female human, a herbalist with dried herbs tucked into a shawl, kind wrinkled eyes |
| `npc_bylinkarka_m` | a male human, a herbalist with dried herbs tucked into a shawl, kind wrinkled eyes |
| `npc_dratenik_f` | a female human, a traveling tinker carrying coils of wire and small pots on a strap, cheerful face |
| `npc_dratenik_m` | a male human, a traveling tinker carrying coils of wire and small pots on a strap, cheerful face |
| `npc_hornik_f` | a female human, a miner with a dirty face, a leather helmet with a candle stub and a pickaxe over the shoulder |
| `npc_hornik_m` | a male human, a miner with a dirty face, a leather helmet with a candle stub and a pickaxe over the shoulder |
| `npc_hostinsky_f` | a female human, a village innkeeper wearing a stained apron over a linen shirt, welcoming smile |
| `npc_hostinsky_m` | a male human, a village innkeeper wearing a stained apron over a linen shirt, welcoming smile |
| `npc_knez_f` | a female human, a village priest in a plain brown habit with a wooden sun-disc pendant, gentle expression |
| `npc_knez_m` | a male human, a village priest in a plain brown habit with a wooden sun-disc pendant, gentle expression |
| `npc_kovar_f` | a female human, a village blacksmith with soot-smudged skin, a leather apron and strong arms |
| `npc_kovar_m` | a male human, a village blacksmith with soot-smudged skin, a leather apron and strong arms |
| `npc_kupec_f` | a female human, a traveling merchant in a fur-trimmed coat and a feathered cap, shrewd smile |
| `npc_kupec_m` | a male human, a traveling merchant in a fur-trimmed coat and a feathered cap, shrewd smile |
| `npc_lovec_f` | a female human, a hunter in a green-brown hooded cloak with a bow over the shoulder, sharp watchful eyes |
| `npc_lovec_m` | a male human, a hunter in a green-brown hooded cloak with a bow over the shoulder, sharp watchful eyes |
| `npc_mlynar_f` | a female human, an elderly miller dusted with flour, wearing a cloth cap |
| `npc_mlynar_m` | a male human, an elderly miller dusted with flour, wearing a cloth cap |
| `npc_pastyr_f` | a female human, a young shepherd in a rough wool cloak holding a crook |
| `npc_pastyr_m` | a male human, a young shepherd in a rough wool cloak holding a crook |
| `npc_pisar_f` | a female human, a scribe with ink-stained fingers, round spectacles and a quill behind the ear |
| `npc_pisar_m` | a male human, a scribe with ink-stained fingers, round spectacles and a quill behind the ear |
| `npc_prevoznik_f` | a female human, a river ferryman in a wide-brimmed hat and an oilskin coat, weathered face |
| `npc_prevoznik_m` | a male human, a river ferryman in a wide-brimmed hat and an oilskin coat, weathered face |
| `npc_strazny_f` | a female human, a village watchman in a padded gambeson and a simple iron cap, holding a lantern |
| `npc_strazny_m` | a male human, a village watchman in a padded gambeson and a simple iron cap, holding a lantern |
| `npc_tulak_f` | a female human, a ragged wanderer with a patched cloak, unkempt hair and tired eyes |
| `npc_tulak_m` | a male human, a ragged wanderer with a patched cloak, unkempt hair and tired eyes |
| `npc_zlodej_f` | a female human, a street thief in a dark patched hood, a sly grin and quick eyes |
| `npc_zlodej_m` | a male human, a street thief in a dark patched hood, a sly grin and quick eyes |
| `pc_dwarf_cleric_f` | a female dwarf with thick braided copper hair, freckles and a stocky build, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_dwarf_cleric_m` | a male dwarf with a thick braided beard and a weathered face, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_dwarf_fighter_f` | a female dwarf with thick braided copper hair, freckles and a stocky build, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_dwarf_fighter_m` | a male dwarf fighter with a thick braided red-brown beard, weathered face, wearing battered chainmail and a leather gorget |
| `pc_dwarf_rogue_f` | a female dwarf with thick braided copper hair, freckles and a stocky build, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_dwarf_rogue_m` | a male dwarf with a thick braided beard and a weathered face, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_dwarf_wizard_f` | a female dwarf with thick braided copper hair, freckles and a stocky build, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_dwarf_wizard_m` | a male dwarf with a thick braided beard and a weathered face, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_elf_cleric_f` | a female elf with long pointed ears, long silver-blond hair and elegant features, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_elf_cleric_m` | a male elf with long pointed ears, long straight black hair and sharp elegant features, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_elf_fighter_f` | a female elf with long pointed ears, long silver-blond hair and elegant features, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_elf_fighter_m` | a male elf with long pointed ears, long straight black hair and sharp elegant features, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_elf_rogue_f` | a female elf with long pointed ears, long silver-blond hair and elegant features, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_elf_rogue_m` | a male elf with long pointed ears, long straight black hair and sharp elegant features, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_elf_wizard_f` | a female elf wizard with long pointed ears, silver-blond hair, calm intelligent eyes, wearing deep blue scholar's robes with a high collar |
| `pc_elf_wizard_m` | a male elf with long pointed ears, long straight black hair and sharp elegant features, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_halfling_cleric_f` | a female halfling, small and cheerful, with curly auburn hair and a round friendly face, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_halfling_cleric_m` | a male halfling, small and cheerful, with curly brown hair and a round friendly face, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_halfling_fighter_f` | a female halfling, small and cheerful, with curly auburn hair and a round friendly face, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_halfling_fighter_m` | a male halfling, small and cheerful, with curly brown hair and a round friendly face, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_halfling_rogue_f` | a female halfling, small and cheerful, with curly auburn hair and a round friendly face, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_halfling_rogue_m` | a male halfling, small and cheerful, with curly brown hair and a round friendly face, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_halfling_wizard_f` | a female halfling, small and cheerful, with curly auburn hair and a round friendly face, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_halfling_wizard_m` | a male halfling, small and cheerful, with curly brown hair and a round friendly face, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_human_cleric_f` | a female human with braided dark hair and keen eyes, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_human_cleric_m` | a male human with a short dark beard and keen eyes, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_human_fighter_f` | a female human with braided dark hair and keen eyes, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_human_fighter_m` | a male human with a short dark beard and keen eyes, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_human_rogue_f` | a female human with braided dark hair and keen eyes, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_human_rogue_m` | a male human with a short dark beard and keen eyes, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_human_wizard_f` | a female human with braided dark hair and keen eyes, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_human_wizard_m` | a male human with a short dark beard and keen eyes, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_orc_cleric_f` | a female orc with grey-green skin, a strong jaw, dark hair in a topknot and small protruding lower tusks, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_orc_cleric_m` | a male orc with grey-green skin, a heavy brow and small protruding lower tusks, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_orc_fighter_f` | a female orc with grey-green skin, a strong jaw, dark hair in a topknot and small protruding lower tusks, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_orc_fighter_m` | a male orc with grey-green skin, a heavy brow and small protruding lower tusks, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_orc_rogue_f` | a female orc with grey-green skin, a strong jaw, dark hair in a topknot and small protruding lower tusks, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_orc_rogue_m` | a male orc with grey-green skin, a heavy brow and small protruding lower tusks, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_orc_wizard_f` | a female orc with grey-green skin, a strong jaw, dark hair in a topknot and small protruding lower tusks, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_orc_wizard_m` | a male orc with grey-green skin, a heavy brow and small protruding lower tusks, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |

## Druhá dávka (28. 12. 2026): 122 monster a 4 druhy

Čtyři portréty v jednom obrázku 1024 px (mřížka 2×2), model `nano-banana-2-lite`, 3 kredity za obrázek. Na portrét zbyde přes
490 px a hra potřebuje jen 384. 154 portrétů stálo 132 kreditů včetně zkoušek a tří opravených mřížek (po jednom by to bylo 1386).

Šablona: úvod, čtyři popisy z tabulky (`Top left: …. Top right: …. Bottom left: …. Bottom right: ….`) a závěr:

```
One square full-bleed image divided into an exact 2x2 grid of four separate square head-and-shoulders portraits for a fantasy tabletop game. Each portrait fills exactly one quarter of the image and reaches the outer edges of the image, with no white margin, no paper and no drop shadow.
In every quarter: three-quarter view facing the viewer, tight crop, the head is centered in its own quarter and fills most of it, nothing crosses into a neighboring quarter. The same plain dark charcoal blue-grey background with a subtle smooth gradient in all four quarters. Hand-painted realistic fantasy illustration, muted natural colors, soft dramatic key light from the upper left. No circles, no rings, no frames, no text, no labels, no watermark.
```

1. Mřížky do `meshy_output/<projekt>/o/NN.png`, id portrétů po čtveřicích v `meshy_output/<projekt>/grids.json`.
2. `python3 tools/split_portraits.py meshy_output/<projekt> meshy_output/<projekt>/cut` (potřebuje Pillow).
3. `make_portraits.gd -- --src=meshy_output/<projekt>/cut` a `--import` jako u první dávky.

| id | popis |
|---|---|
| `m_allosaurus` | an allosaurus dinosaur with brown and green scales, small brow crests and a huge jaw full of curved teeth |
| `m_animated_armor` | an animated suit of empty plate armor, no person inside, a faint blue arcane glow in the dark gap of the visor |
| `m_ape` | a large dark-furred ape with a heavy brow and thoughtful brown eyes |
| `m_baboon` | a baboon with a long dog-like muzzle, a grey-brown mane, a dark bare face and bared canines |
| `m_badger` | a badger with a black-and-white striped face and grizzled grey fur, snarling, plain empty background |
| `m_bandit_captain` | a female human bandit captain with a scar across one eye, dark curly hair, a red bandana and a studded leather coat |
| `m_bat` | a small brown bat with large ears and tiny bright eyes, wings half folded |
| `m_berserker` | a wild human berserker with a tangled red beard, blue war paint, a bear pelt over bare shoulders, roaring |
| `m_black_bear` | a black bear with a brown muzzle and small dark eyes |
| `m_blood_hawk` | a blood hawk: a savage hawk with dark crimson feathers, a black razor-sharp beak and blazing red eyes |
| `m_boar` | a wild boar with bristly dark brown fur, small angry eyes and curved tusks |
| `m_brown_bear` | a big brown grizzly bear with a scarred muzzle, roaring |
| `m_bugbear_stalker` | a bugbear stalker: a large hairy goblinoid with dark grey fur, a bear-like snout, long ears and glinting eyes, wearing a black hooded cloak |
| `m_cat` | a scruffy grey tabby cat with green eyes and a torn ear |
| `m_constrictor_snake` | a thick constrictor snake with brown and tan patterned scales, the coils behind its head |
| `m_crab` | a small orange-brown crab seen close up, claws raised, eyes on short stalks |
| `m_crocodile` | a crocodile with rough green-brown armored scales, a long toothy snout and a cold slit eye |
| `m_cultist_fanatic` | a female human cult fanatic in a black and crimson robe, shaved head with ritual tattoos and wide burning eyes |
| `m_deer` | a gentle red deer doe with large dark eyes and alert ears |
| `m_draft_horse` | a massive grey draft horse with a thick neck, a white blaze and a work harness |
| `m_eagle` | a brown eagle with a hooked yellow beak and fierce golden eyes |
| `m_earth_elemental` | an earth elemental: a hulking being of cracked boulders and packed soil with a craggy face and glowing amber crystal eyes |
| `m_elk` | a majestic elk stag with huge branching antlers and a shaggy brown neck |
| `m_ettercap` | an ettercap: a hunched spider-like humanoid with grey-purple skin, a spider's face with many black eyes, mandibles and long claws |
| `m_ettin` | an ettin: a filthy giant with two heads side by side on one broad body, both with tusked underbites and stringy hair, one angry and one sleepy |
| `m_fire_elemental` | a fire elemental: a living being of roaring orange flames with a vaguely humanoid face and white-hot eyes |
| `m_flesh_golem` | a flesh golem: a huge lopsided hulk sewn together from patches of clearly different skin tones, pale, brown and ashen, a slumped neckless head with one eye bigger than the other, thick black stitches, bare scalp with tufts of mismatched hair and leather straps around the chest |
| `m_frog` | a small green frog with bright orange eyes |
| `m_gargoyle` | a gargoyle: a horned demonic creature of cracked grey stone with folded stone wings and glowing eyes |
| `m_ghast` | a ghast: a bloated grey-green undead ghoul lord with long claws, rotten robes, red glowing eyes and a foul vapor around it |
| `m_ghoul` | a ghoul: a gaunt hairless undead with grey-violet skin, sunken yellow eyes, a long tongue and needle-like teeth |
| `m_giant_badger` | a giant badger with a broad black-and-white striped head, thick grey fur and long claws, growling |
| `m_giant_bat` | a giant bat with dark leathery wings spread, huge ears and long fangs |
| `m_giant_boar` | a giant dire boar with a black bristly mane, scars, huge yellowed tusks and red eyes |
| `m_giant_centipede` | a giant centipede with a segmented rust-red body, long antennae and curved venomous mandibles |
| `m_giant_constrictor_snake` | a colossal constrictor snake with dark green and black patterned scales and heavy coils, an immense head |
| `m_giant_crab` | a giant crab with a barnacle-covered blue-grey shell and enormous crushing claws |
| `m_giant_eagle` | a majestic giant eagle with white and golden-brown feathers, a massive hooked beak and wise glowing golden eyes |
| `m_giant_frog` | a giant frog with a wide mouth, mottled green and brown skin and bulging yellow eyes |
| `m_giant_goat` | a giant mountain goat with huge curled horns and thick shaggy white-grey fur |
| `m_giant_hyena` | a giant hyena with a massive neck, dark spotted fur, scars and a slavering grin |
| `m_giant_lizard` | a giant riding lizard with rough grey-green scales, a heavy jaw and orange eyes |
| `m_giant_scorpion` | a monstrous giant scorpion with glossy black armored plates, huge pincers and a dripping stinger looming above |
| `m_giant_spider` | a giant black spider with a hairy body, eight gleaming red eyes and dripping fangs |
| `m_giant_toad` | a giant toad with warty brown skin, a very wide mouth and golden eyes |
| `m_giant_venomous_snake` | a giant venomous snake with a flared hood, black and yellow scales and long dripping fangs |
| `m_giant_wasp` | a giant wasp with a black and yellow armored head, large dark compound eyes and sharp mandibles |
| `m_giant_weasel` | a giant weasel with sleek reddish-brown fur, a long neck and bared teeth |
| `m_giant_wolf_spider` | a giant wolf spider with grey-brown furry stripes and two large shining front eyes |
| `m_gladiator` | a muscular human gladiator with a bronze crested helmet, scarred bare shoulders and a leather harness |
| `m_gnoll_warrior` | a gnoll warrior: a tall hyena-headed humanoid with mangy spotted fur, a bristling mane, bone jewelry and a bloodthirsty snarl |
| `m_goat` | a white and brown goat with short horns and a beard |
| `m_goblin_boss` | a goblin boss: a stout older goblin with yellow-green skin, a notched ear, a crooked iron crown and a chain shirt, smug sneer |
| `m_goblin_minion` | a scrawny young goblin with yellow-green skin, a dented cooking pot worn as a helmet, upright pointed ears poking out, a gap-toothed nervous grin and a patched wool scarf |
| `m_griffon` | a griffon with the head of a great eagle, golden-brown feathers, tufted ears and a lion's muscular shoulders |
| `m_guard_captain` | a stern female human guard captain in a polished breastplate with a blue-and-yellow sash and short grey hair |
| `m_hawk` | a small red-tailed hawk with a sharp beak and keen eyes |
| `m_hell_hound` | a hell hound: a muscular black hound with ember-red eyes, a scorched rust-colored coat and flames flickering between its teeth |
| `m_hill_giant` | a hill giant: an enormous dull-witted brute with tan skin, tiny eyes, a broad flat nose, matted hair and ragged furs |
| `m_hobgoblin_captain` | a hobgoblin captain: a tall goblinoid officer with dark red-orange skin, a flat nose, pointed ears and a tall plumed helmet with ornate black and gold armor |
| `m_hyena` | a spotted hyena with a sloping neck, round ears and a grinning jaw full of teeth |
| `m_imp` | an imp: a tiny devil with brick-red skin, small curved horns, leathery bat wings, yellow eyes and a wicked grin |
| `m_jackal` | a lean golden-grey jackal with large pointed ears and a narrow muzzle |
| `m_knight` | a human knight in polished steel plate armor with a raised visor and a dark blue surcoat, stern noble face |
| `m_kobold_warrior` | a kobold warrior: a tiny reptilian humanoid with rusty-red scales, a crocodile-like snout, small horns and a patchwork leather hood |
| `m_lion` | a male lion with a thick golden mane |
| `m_lizard` | a small green-brown lizard with a striped back and a flicking tongue |
| `m_manticore` | a manticore: a monster with the wrinkled face of an old bearded man, human nose and human eyes, a cruel grin with several rows of sharp teeth, a shaggy red-brown lion mane, a lion's body and leathery wings behind |
| `m_mastiff` | a large fawn mastiff dog with a black muzzle, a wrinkled brow and a spiked collar |
| `m_minotaur` | a minotaur: a massive bull-headed humanoid with dark brown fur, long sharp horns, a brass nose ring and furious red eyes |
| `m_minotaur_skeleton` | the animated skeleton of a minotaur: a huge bull skull with long horns and faint red light in its eye sockets |
| `m_mule` | a stubborn brown mule with long ears and a rope halter |
| `m_mummy` | a mummy: a dried undead wrapped in ancient dusty linen bandages, faint green glow in its hollow eyes, a tarnished gold collar |
| `m_octopus` | a reddish-brown octopus with curling tentacles and a golden slit-pupiled eye, underwater |
| `m_ogre_zombie` | an undead ogre: a huge bloated brute with rotting grey-green skin, a missing eye, exposed teeth and torn hide clothing |
| `m_otherworldly_steed` | an otherworldly celestial steed: a white horse with a flowing silver mane that glows with soft starlight and pale shining eyes |
| `m_owl` | a tawny owl with a round face and large dark eyes |
| `m_owlbear` | an owlbear: a hulking bear with shaggy brown bear fur, round bear ears and bear shoulders and paws with claws raised, but with an owl's flat feathered face, huge round orange eyes and a hooked beak |
| `m_panther` | a sleek black panther with glowing yellow-green eyes |
| `m_piranha` | a piranha with silver and red scales, a strong underbite and jagged triangular teeth, underwater |
| `m_pirate` | a sun-tanned human pirate with a tricorn hat, a gold earring, a stubbled chin and a roguish grin |
| `m_polar_bear` | a polar bear with thick white fur, a black nose and small black eyes |
| `m_pony` | a sturdy chestnut pony with a shaggy blond mane |
| `m_priest` | a middle-aged female human priest in ornate white and gold vestments with a bronze sun-disc pendant, wise calm face |
| `m_priest_acolyte` | a young male human acolyte with short hair, a simple brown and white robe and a small wooden sun-disc pendant |
| `m_pseudodragon` | a pseudodragon: a cat-sized friendly dragon with reddish-brown scales, small horns and curious amber eyes |
| `m_quasit` | a quasit: a tiny green-skinned demon with a bald warty head, curved horns, long clawed fingers and a spiteful sneer |
| `m_rat` | a small brown rat with round ears and shiny black eyes |
| `m_raven` | a glossy black raven with a thick beak and an intelligent dark eye |
| `m_red_dragon_wyrmling` | a red dragon hatchling with bright crimson scales, amber eyes, small swept-back horns and smoke curling from its nostrils |
| `m_rhinoceros` | a grey rhinoceros with thick folded skin and a long sharp horn |
| `m_riding_horse` | a bay riding horse with a dark mane and a leather bridle |
| `m_saber_toothed_tiger` | a saber-toothed tiger with tawny fur and two enormous curved fangs |
| `m_scorpion` | a small dark brown scorpion seen close up, claws raised and stinger curled above its back |
| `m_scout` | a female human scout with a green hooded cloak, short brown hair, a longbow over the shoulder and watchful eyes |
| `m_seahorse` | a small golden seahorse with a curled ridged neck, underwater |
| `m_shadow` | a living shadow: a humanoid silhouette of pure black darkness with wispy smoky edges and two pale glowing eyes, standing in front of a bright pale grey mist so that the black shape is clearly visible |
| `m_specter` | a specter: a translucent pale blue ghost of a wailing person with hollow black eyes and drifting hair |
| `m_sphinx_of_wonder` | a tiny sphinx: a small cat-sized winged lion cub with golden fur, feathered wings and star-like bright eyes |
| `m_spider` | a small brown house spider seen close up, eight tiny black eyes and thin legs |
| `m_sprite` | a sprite: a tiny fey archer with pale blue-violet skin, silver hair braided with small white flowers, translucent moth wings, bark armor and large dark eyes, serious and proud |
| `m_spy` | a human spy with a plain forgettable face, a dark high-collared coat and a wide-brimmed hat shading sharp eyes |
| `m_swarm_of_bats` | a dense swirling cloud of many small bats filling the quarter, wings and fangs |
| `m_swarm_of_insects` | a dense buzzing swarm of beetles, wasps and locusts filling the quarter |
| `m_swarm_of_rats` | a dense writhing mass of many brown rats filling the quarter, red eyes and teeth |
| `m_swarm_of_ravens` | a dense swirling flock of black ravens filling the quarter, beaks open, one raven in front |
| `m_swarm_of_venomous_snakes` | a tangled mass of many hissing green and brown snakes filling the quarter |
| `m_tiger` | an orange tiger with bold black stripes and intense amber eyes, snarling |
| `m_tough_boss` | a heavyset human gang boss with a broken nose, slicked-back hair, a fur-collared coat and gold rings, a cold smile |
| `m_troll` | a troll: a tall gangly monster with rubbery moss-green skin, a very long nose, black stringy hair and sharp yellow teeth |
| `m_venomous_snake` | a slender venomous snake with a triangular head, green scales, bared fangs and a forked tongue |
| `m_vulture` | a vulture with a bald wrinkled pink head, a hooked beak and a ruff of dark feathers |
| `m_warhorse` | a powerful black warhorse with steel head armor and a fierce eye |
| `m_warhorse_skeleton` | the animated skeleton of a warhorse: a bare horse skull with cold blue light in its eye sockets and rusted barding |
| `m_warrior_infantry` | a young human foot soldier in a simple iron helmet and a padded gambeson, holding a spear, nervous but determined |
| `m_warrior_veteran` | a grizzled human veteran soldier with a grey beard, a scarred cheek and well-worn plate-and-mail armor |
| `m_weasel` | a small brown weasel with a white throat and bright black eyes |
| `m_white_dragon_wyrmling` | a white dragon hatchling with icy white scales, pale blue eyes, a small frill crest and frosty breath |
| `m_wight` | a wight: an undead warrior lord with pale grey skin, cold white glowing eyes, long white hair and blackened ancient armor |
| `m_winter_wolf` | a winter wolf: a huge wolf with snow-white fur, pale blue glowing eyes and frost on its muzzle |
| `m_worg` | a worg: an evil oversized wolf-like beast with coarse black fur, a hunched neck, cruel intelligent red eyes and huge fangs |
| `m_wraith` | a wraith: a ghostly hooded figure of black smoke and tattered shroud with two burning cold white eyes and no visible face |
| `pc_dragonborn_cleric_f` | a female dragonborn with a scaled draconic head, deep teal-blue scales, a slender snout and a crest of small horns, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_dragonborn_cleric_m` | a male dragonborn with a scaled draconic head, bronze-gold scales, a short blunt snout and swept-back horns, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_dragonborn_fighter_f` | a female dragonborn with a scaled draconic head, deep teal-blue scales, a slender snout and a crest of small horns, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_dragonborn_fighter_m` | a male dragonborn with a scaled draconic head, bronze-gold scales, a short blunt snout and swept-back horns, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_dragonborn_rogue_f` | a female dragonborn with a scaled draconic head, deep teal-blue scales, a slender snout and a crest of small horns, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_dragonborn_rogue_m` | a male dragonborn with a scaled draconic head, bronze-gold scales, a short blunt snout and swept-back horns, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_dragonborn_wizard_f` | a female dragonborn with a scaled draconic head, deep teal-blue scales, a slender snout and a crest of small horns, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_dragonborn_wizard_m` | a male dragonborn with a scaled draconic head, bronze-gold scales, a short blunt snout and swept-back horns, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_gnome_cleric_f` | a female gnome, very small, with a pointed nose, tousled copper hair and bright curious eyes, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_gnome_cleric_m` | a male gnome, very small, with a large nose, bushy eyebrows, wild grey-white hair and bright curious eyes, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_gnome_fighter_f` | a female gnome, very small, with a pointed nose, tousled copper hair and bright curious eyes, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_gnome_fighter_m` | a male gnome, very small, with a large nose, bushy eyebrows, wild grey-white hair and bright curious eyes, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_gnome_rogue_f` | a female gnome, very small, with a pointed nose, tousled copper hair and bright curious eyes, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_gnome_rogue_m` | a male gnome, very small, with a large nose, bushy eyebrows, wild grey-white hair and bright curious eyes, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_gnome_wizard_f` | a female gnome, very small, with a pointed nose, tousled copper hair and bright curious eyes, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_gnome_wizard_m` | a male gnome, very small, with a large nose, bushy eyebrows, wild grey-white hair and bright curious eyes, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_goliath_cleric_f` | a female goliath, a towering giant-kin with stone-grey skin, darker mottled markings, long dark braided hair and a strong jaw, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_goliath_cleric_m` | a male goliath, a towering giant-kin with stone-grey skin, a bald head with darker mottled markings and a heavy brow, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_goliath_fighter_f` | a female goliath, a towering giant-kin with stone-grey skin, darker mottled markings, long dark braided hair and a strong jaw, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_goliath_fighter_m` | a male goliath, a towering giant-kin with stone-grey skin, a bald head with darker mottled markings and a heavy brow, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_goliath_rogue_f` | a female goliath, a towering giant-kin with stone-grey skin, darker mottled markings, long dark braided hair and a strong jaw, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_goliath_rogue_m` | a male goliath, a towering giant-kin with stone-grey skin, a bald head with darker mottled markings and a heavy brow, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_goliath_wizard_f` | a female goliath, a towering giant-kin with stone-grey skin, darker mottled markings, long dark braided hair and a strong jaw, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_goliath_wizard_m` | a male goliath, a towering giant-kin with stone-grey skin, a bald head with darker mottled markings and a heavy brow, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_tiefling_cleric_f` | a female tiefling with deep crimson skin, curled ram-like horns, solid golden eyes and long black hair, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_tiefling_cleric_m` | a male tiefling with dusky red-violet skin, horns curling back from the forehead, solid silver eyes and a short black goatee, as a cleric wearing simple grey vestments over a chain shirt and a bronze sun-disc holy symbol pendant |
| `pc_tiefling_fighter_f` | a female tiefling with deep crimson skin, curled ram-like horns, solid golden eyes and long black hair, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_tiefling_fighter_m` | a male tiefling with dusky red-violet skin, horns curling back from the forehead, solid silver eyes and a short black goatee, as a fighter wearing battered chainmail and a leather gorget, a sword hilt visible over the shoulder |
| `pc_tiefling_rogue_f` | a female tiefling with deep crimson skin, curled ram-like horns, solid golden eyes and long black hair, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_tiefling_rogue_m` | a male tiefling with dusky red-violet skin, horns curling back from the forehead, solid silver eyes and a short black goatee, as a rogue wearing a dark hooded leather coat with the hood down, a dagger strap across the chest, a sly confident look |
| `pc_tiefling_wizard_f` | a female tiefling with deep crimson skin, curled ram-like horns, solid golden eyes and long black hair, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
| `pc_tiefling_wizard_m` | a male tiefling with dusky red-violet skin, horns curling back from the forehead, solid silver eyes and a short black goatee, as a wizard wearing deep blue scholar's robes with a high collar, a faint magical glow near one hand |
