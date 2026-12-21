# make_demo_map.gd – z obrysu jeskyně a původního obrázku z Meshy sestaví mapu v2 pro demo.
# "$GODOT" --headless --path . --script res://tools/make_demo_map.gd -- --src=<image_0.png> [--write]
extends SceneTree

const OUT_JSON := "res://data/demo/map_cave1.json"
const OUT_BG := "res://data/demo/map_cave1_bg.bin"
# Mřížka 24 × 16 po 50 px, oříznuté jsou jen prázdné okraje nahoře a dole.
const COLS := 24
const ROWS := 16
const CELL := 50
const TOP := 48
# Obrys podlahy v pixelech originálu, po směru hodinových ručiček, včetně otevřeného průchodu do strážnice.
const OUTLINE := [
	[0, 415], [76, 417], [127, 393], [214, 397], [250, 384], [269, 308],
	[306, 263], [325, 210], [360, 170], [440, 117], [485, 109], [534, 79],
	[616, 79], [659, 98], [735, 115], [854, 210], [884, 277], [918, 334],
	[925, 399], [1000, 398], [1000, 356], [1160, 356], [1160, 538], [1000, 538],
	[1000, 498], [923, 495], [884, 604], [838, 677], [714, 756], [556, 779],
	[489, 771], [365, 696], [277, 591], [252, 504], [189, 484], [101, 514],
	[0, 514]
]
const ROCKS := [[6, 4], [16, 4], [17, 4], [16, 5], [17, 5], [6, 11], [7, 11], [7, 12], [16, 12]]
const RUBBLE := [[5, 5], [6, 5], [7, 5], [8, 5], [7, 6], [8, 6], [15, 6], [16, 6], [17, 6],
	[6, 10], [7, 10], [8, 10], [8, 11], [15, 10], [16, 10], [17, 10], [15, 11], [16, 11]]
const WATER := [[12, 10], [13, 10], [14, 10], [10, 11], [11, 11], [12, 11], [13, 11], [14, 11],
	[10, 12], [11, 12], [12, 12], [13, 12], [14, 12], [11, 13], [12, 13]]
const SPAWNS := [[1, 7], [1, 8], [2, 7], [2, 8], [3, 7], [3, 8]]
const AREAS := [
	{"id": "area_entry", "name": "Vstupní chodba", "read_aloud": "Z průvanu je cítit mokrá srst a kouř. Kdesi před vámi cinkne kov o kámen.",
		"dm_note": "Vlk hlídá ústí chodby. Když zavrčí, goblini u ohniště sáhnou po zbraních."},
	{"id": "area_cave", "name": "Velká jeskyně", "read_aloud": "Chodba se rozšiřuje do vysoké síně. Na severu dohasíná oheň, na jihu se leskne hladina jezírka. V protější stěně vidíte dřevěné dveře.",
		"dm_note": "Suť podél stěn zpomaluje pohyb. Před táborem je zakrytá jáma."},
	{"id": "area_camp", "name": "Tábor u ohniště", "read_aloud": "Kolem kruhu ožehnutých kamenů leží čtyři rozhozené kožešiny. Z jedné bedny vykukuje bochník chleba s otiskem podkovy.",
		"dm_note": "Stejnou značku má chléb od Vojty z hostince U Rezavé podkovy."},
	{"id": "area_pool", "name": "Jezírko", "read_aloud": "Voda je ledová. Pod hladinou se při každém dopadu kapky něco zableskne.",
		"dm_note": "Voda po kolena je obtížný terén. Na dně leží rezavá dýka a sedm zlatých."},
	{"id": "area_room", "name": "Strážnice", "read_aloud": "Za těžkými dveřmi je malá vydlážděná místnost. V prachu na podlaze vedou stopy k uvolněné dlaždici.",
		"dm_note": "Pod dlaždicí je váček s 25 zlatými a léčivý lektvar."}
]


func _initialize() -> void:
	var src := ""
	var write := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--src="):
			src = a.substr(6)
		elif a == "--write":
			write = true
	var img := Image.load_from_file(src)
	if img == null or img.get_size() != Vector2i(1200, 896):
		push_error("Očekávám původní obrázek z Meshy o rozměru 1200 × 896 px.")
		quit(1)
		return
	img.convert(Image.FORMAT_RGB8)
	var m := MapData.blank("map_cave1", "Goblinní doupě", COLS, ROWS)
	m["grid"].merge({"cell_px": CELL, "offset_px": [0, TOP], "opacity": 0.22}, true)
	var fin := MapImport.finalize(img, m["grid"])
	var bytes: PackedByteArray = fin["bytes"]
	m["grid"] = fin["grid"]
	m["background"] = {"asset_id": AssetStore.sha256_hex(bytes), "mime": fin["mime"],
		"width_px": fin["width"], "height_px": fin["height"]}
	_trace(m)
	var errs := ContentValidator.validate_map(m)
	if not errs.is_empty() or bytes.is_empty():
		push_error("Neplatná mapa nebo obrázek. " + "; ".join(errs))
		quit(1)
		return
	print("%d úseček, %d polí skály, %d B WebP" % [m["walls"].size(), m["regions"]["blocked"].size(), bytes.size()])
	if write:
		var file := FileAccess.open(OUT_BG, FileAccess.WRITE)
		if file == null or not file.store_buffer(bytes):
			push_error("Nelze uložit " + OUT_BG)
			quit(1)
			return
		file.close()
		file = FileAccess.open(OUT_JSON, FileAccess.WRITE)
		if file == null or not file.store_string(_pretty(m)):
			push_error("Nelze uložit " + OUT_JSON)
			quit(1)
			return
		file.close()
	quit(0)


func _trace(m: Dictionary) -> void:
	var polygon := PackedVector2Array()
	var points: Array = []
	for p in OUTLINE:
		polygon.append(Vector2(p[0], p[1]))
		points.append([p[0] / float(CELL), (p[1] - TOP) / float(CELL)])
	for i in points.size():
		m["walls"].append({"id": "w%d" % (i + 1), "a": points[i], "b": points[(i + 1) % points.size()], "kind": "wall"})
	m["walls"].append({"id": "door1", "a": [20, 7], "b": [20, 9], "kind": "door", "state": "closed"})
	m["regions"]["water"] = WATER.duplicate(true)
	m["regions"]["difficult"] = RUBBLE.duplicate(true)
	m["areas"] = AREAS.duplicate(true)
	for area in m["areas"]:
		area["cells"] = []
	for y in ROWS:
		var row := ""
		for x in COLS:
			var c := [x, y]
			var center := Vector2((x + 0.5) * CELL, TOP + (y + 0.5) * CELL)
			if not Geometry2D.is_point_in_polygon(center, polygon) or ROCKS.has(c):
				m["regions"]["blocked"].append(c)
				row += "#"
				continue
			row += "~" if WATER.has(c) else (":" if RUBBLE.has(c) else ".")
			var area := 1
			if x < 5:
				area = 0
			elif x >= 20:
				area = 4
			elif WATER.has(c):
				area = 3
			elif y < 5:
				area = 2
			m["areas"][area]["cells"].append(c)
		print("%2d %s" % [y, row])
	for i in SPAWNS.size():
		m["spawns"].append({"id": "sp%d" % (i + 1), "cell": SPAWNS[i], "label": "Vstup družiny"})
	m["objects"].append({"id": "trap1", "kind": "trap", "cell": [11, 5], "hidden": true,
		"note": "Jáma zakrytá větvemi. Záchrana na Obratnost SO 13, při neúspěchu 2k6 bodného zranění a pád na zem."})


func _pretty(m: Dictionary) -> String:
	# Jeden řádek na úsečku nebo oblast, jednotlivé souřadnice zůstanou pohromadě.
	var parts: Array = []
	for k in m:
		var value := JSON.stringify(m[k])
		if k in ["walls", "areas", "spawns"]:
			var records := PackedStringArray()
			for item in m[k]:
				records.append("    " + JSON.stringify(item))
			value = "[\n" + ",\n".join(records) + "\n  ]"
		parts.append("  %s: %s" % [JSON.stringify(k), value])
	return "{\n" + ",\n".join(parts) + "\n}\n"
