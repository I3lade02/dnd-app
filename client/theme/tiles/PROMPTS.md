# Textury povrchů mapy

Vygenerováno 2026-12-18 přes Meshy (text-to-image, model `nano-banana-pro`, poměr 1:1, 1024 px, 9 kreditů za
obrázek) na přání uživatele. Zpracováno nástrojem `tools/make_tiles.gd` (512 px, bezešvé okraje, .import se
ztrátovou kompresí a mipmapami). Surové výstupy leží v `meshy_output/` (mimo git i mimo Godot).

## Jak přidat nebo vyměnit povrch

1. Vygeneruj obrázek se stejným úvodem a závěrem promptu (viz níže), jen se změněným popisem povrchu.
2. Ulož ho jako `<složka>/<název>.png` nebo `<složka>/<název>/image_0.png` (rozložení z Meshy CLI).
3. `godot --headless --path . --script res://tools/make_tiles.gd -- --src=<složka> --only=<název>`
4. `godot --headless --path . --import`
5. Kontrola: `godot --path . --resolution 1600x900 --script res://tools/ui_tiles.gd -- --out=<složka>`

Název souboru = id povrchu na mapě (`stone`, `water`…), zdivo je `wall`. Jas se ladí v `UISkin.TILE_TINT`.

## Prompt

Úvod: „Seamless tileable texture for a fantasy tabletop battle map, viewed straight from directly above
(orthographic top-down, no perspective).“

Závěr: „Flat even diffuse lighting, no cast shadows, no light direction. Hand-painted realistic style, muted
natural colors, medium contrast. The pattern fills the whole image edge to edge; no objects, no characters,
no text, no border, no vignette.“

| Povrch | Popis |
|---|---|
| stone | Old grey dungeon flagstone floor: irregular rectangular stone slabs of varied size with thin dark mortar gaps, small cracks, a little moss and dust in the joints. |
| wall | The top surface of a thick solid dungeon wall: dark slate-grey rough-hewn stone blocks tightly fitted in an irregular masonry pattern, deep dark joints, chipped edges, noticeably darker and colder than a floor. |
| dirt | Packed brown earth floor of a cave or dirt road: compact soil with small pebbles, faint scuffs and a few dry grass bits. |
| tiles | Worn temple floor of large square sandstone tiles laid in a regular grid, all tiles the same size, thin joints, faint carved border lines, light dust and hairline cracks, warm beige color. |
| rubble | Rubble-strewn floor: scattered broken stone chunks, fallen masonry fragments and gravel over dusty grey-brown ground, clearly rough and hard to walk on. |
| water | Shallow murky water: dark blue-green water surface with soft ripples and a few submerged pebbles visible, calm, no reflections of objects, no foam. |
| mud | Wet dark brown mud with shallow puddles, boot prints and glossy wet patches. |
| brush | Dense low undergrowth: tangled shrubs, ferns and small bushes covering the ground completely, dark green with some brown twigs. |
| ice | Frozen ice surface: pale blue-white ice with cracks, frost patches and trapped air bubbles. |
| grass | Short meadow grass covering the ground completely, small clover patches and a few tiny wildflowers, natural green. |
| wood | Wooden plank floor: weathered oak boards running horizontally, visible plank seams and nail heads, worn warm brown color. |
| rock | Natural cave rock: rough dark grey-brown bedrock surface with cracks, ridges and mineral streaks, solid and uneven, darker than a floor. |
