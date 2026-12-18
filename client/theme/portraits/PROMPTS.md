# Portréty – zadání pro Meshy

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
