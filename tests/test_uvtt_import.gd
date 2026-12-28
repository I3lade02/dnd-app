# test_uvtt_import.gd – import podkladu mapy (zadání map, kap. 4 a 7.3): Universal VTT (mřížka, posun, zdi,
# dveře, světla), zarovnání mřížky tahem a počtem políček, zmenšení do WebP, balíček .zip
# a umístění dveří na zeď v editoru.
extends "res://tests/test_base.gd"


func _png(w: int, h: int) -> PackedByteArray:
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(0.4, 0.35, 0.3))
	img.fill_rect(Rect2i(10, 10, 20, 20), Color(0.1, 0.1, 0.1))
	return img.save_png_to_buffer()


func _uvtt(extra: Dictionary = {}) -> String:
	# 4 × 3 políčka po 50 px, obrázek o půl políčka posunutý (map_origin 0.5), zeď jako lomená čára se dvěma
	# kousky v přímce, sloup v objects_line_of_sight, zavřené a otevřené dveře, světlo a prostředí.
	var d := {"format": 0.3,
		"resolution": {"map_origin": {"x": 0.5, "y": 0.5}, "map_size": {"x": 4.5, "y": 3.5}, "pixels_per_grid": 50},
		"line_of_sight": [[{"x": 1.0, "y": 1.0}, {"x": 2.0, "y": 1.0}, {"x": 3.0, "y": 1.0}, {"x": 3.0, "y": 3.0}]],
		"objects_line_of_sight": [[{"x": 2.0, "y": 2.0}, {"x": 2.5, "y": 2.0}, {"x": 2.5, "y": 2.5}, {"x": 2.0, "y": 2.5}, {"x": 2.0, "y": 2.0}]],
		"portals": [
			{"position": {"x": 3.0, "y": 3.5}, "bounds": [{"x": 3.0, "y": 3.0}, {"x": 3.0, "y": 4.0}], "rotation": 1.57, "closed": true, "freestanding": false},
			{"position": {"x": 1.5, "y": 1.0}, "bounds": [{"x": 4.0, "y": 1.0}, {"x": 5.0, "y": 1.0}], "rotation": 0, "closed": false, "freestanding": false}],
		"environment": {"baked_lighting": true, "ambient_light": "ff000000"},
		"lights": [{"position": {"x": 2, "y": 2}, "range": 3, "intensity": 1, "color": "ffffffff", "shadows": true}],
		"image": Marshalls.raw_to_base64(_png(225, 175))}
	d.merge(extra, true)
	return JSON.stringify(d)


func test_parse_uvtt() -> void:
	var r := MapImport.parse_uvtt(_uvtt())
	assert_true(bool(r["ok"]), str(r.get("error", "")))
	assert_eq(float(r["cell_px"]), 50.0)
	assert_eq(r["offset_px"], [25.0, 25.0], "první celé políčko obrázku začíná o půl políčka dál")
	assert_eq([int(r["cols"]), int(r["rows"])], [4, 3])
	var walls: Array = r["walls"]
	var kinds := {}
	for w in walls:
		kinds[str(w["kind"])] = int(kinds.get(str(w["kind"]), 0)) + 1
	assert_eq(int(kinds.get("door", 0)), 2)
	assert_eq(int(r["doors"]), 2)
	# Lomená čára: (1,1)-(2,1)-(3,1) se spojí v jednu zeď; souřadnice se posunou o celé políčko (origin 0.5 → 1).
	var first: Dictionary = walls[0]
	assert_eq(first["a"], [0.0, 0.0])
	assert_eq(first["b"], [2.0, 0.0])
	assert_eq(walls[1]["b"], [2.0, 2.0])
	assert_eq(int(kinds.get("wall", 0)), 2 + 4, "zeď ze dvou úseků a sloup ze čtyř")
	var closed := walls.filter(func(w): return str(w["kind"]) == "door" and str(w.get("state", "")) == "closed")
	assert_eq(closed.size(), 1)
	assert_eq(closed[0]["a"], [2.0, 2.0])
	assert_eq(closed[0]["b"], [2.0, 3.0])
	assert_eq(walls.filter(func(w): return str(w.get("state", "")) == "open").size(), 1)
	assert_eq((r["ignored"] as Array).size(), 0)
	# Světlo: posun jako u zdí, dosah 3 políčka = šero 15 stop, půlka jasno; černé okolí = tma
	assert_eq(r["light"]["ambient"], "dark")
	assert_eq(r["light"]["sources"][0]["pos"], [1.0, 1.0])
	assert_eq([r["light"]["sources"][0]["bright"], r["light"]["sources"][0]["dim"], r["light"]["sources"][0]["color"]], [7, 15, "#ffffff"])
	# Výsledek je platná mapa v2.
	var m := MapData.blank("m_uv", "UVTT", int(r["cols"]), int(r["rows"]))
	m["walls"] = walls
	m["grid"]["cell_px"] = r["cell_px"]
	m["grid"]["offset_px"] = r["offset_px"]
	assert_eq(ContentValidator.validate_map(m), [])
	var img := MapImport.load_image(r["image_bytes"])
	assert_eq(img.get_size(), Vector2i(225, 175))


func test_parse_uvtt_errors_and_edges() -> void:
	assert_false(bool(MapImport.parse_uvtt("nic")["ok"]))
	assert_false(bool(MapImport.parse_uvtt(JSON.stringify({"resolution": {"pixels_per_grid": 50}}))["ok"]), "bez obrázku")
	assert_false(bool(MapImport.parse_uvtt(_uvtt({"resolution": {"map_size": {"x": 4, "y": 3}}}))["ok"]), "bez pixels_per_grid")
	# Zeď přesahující okraj se přitáhne na okraj, zeď celá mimo mapu se zahodí.
	var r := MapImport.parse_uvtt(_uvtt({"line_of_sight": [[{"x": 0.0, "y": 2.0}, {"x": 9.0, "y": 2.0}], [{"x": 7.0, "y": 0.0}, {"x": 8.0, "y": 3.0}]],
		"objects_line_of_sight": [], "portals": []}))
	assert_true(bool(r["ok"]))
	assert_eq((r["walls"] as Array).size(), 1)
	assert_eq(r["walls"][0]["a"], [0.0, 1.0])
	assert_eq(r["walls"][0]["b"], [4.0, 1.0])
	assert_eq(MapImport.kind_of("mapa.dd2vtt", PackedByteArray()), "uvtt")
	assert_eq(MapImport.kind_of("mapa.json", _uvtt().to_utf8_buffer()), "uvtt")
	assert_eq(MapImport.kind_of("x.bin", _png(4, 4)), "image")


func test_large_uvtt_is_fast() -> void:
	# Velký export (2000 úseček, 60 × 60) se načte rychle a UI nezamrzne na dlouho.
	var lines: Array = []
	for i in 2000:
		var x := float(i % 60)
		var y := float(i / 60 % 60)
		lines.append([{"x": x, "y": y}, {"x": x + 0.5, "y": y + 0.7}])
	var t0 := Time.get_ticks_msec()
	var r := MapImport.parse_uvtt(_uvtt({"resolution": {"map_origin": {"x": 0, "y": 0}, "map_size": {"x": 60, "y": 60}, "pixels_per_grid": 50},
		"line_of_sight": lines, "objects_line_of_sight": [], "portals": []}))
	var dt := Time.get_ticks_msec() - t0
	assert_true(bool(r["ok"]))
	assert_eq((r["walls"] as Array).size(), 2000)
	assert_true(dt < 1000, "2000 zdí za %d ms" % dt)


func test_grid_alignment() -> void:
	# Tah přes 3 × 3 políčka od (30, 22) – políčko 72 px, posun 30, 22.
	var g := MapImport.grid_from_drag(Vector2(30, 22), Vector2(30 + 216, 22 + 216), 3, 3)
	assert_eq(float(g["cell_px"]), 72.0)
	assert_eq(g["offset_px"], [30.0, 22.0])
	# Tah z jiného políčka i opačným směrem dá stejnou mřížku (posun modulo políčko).
	var g2 := MapImport.grid_from_drag(Vector2(30 + 72 * 5, 22 + 72 * 4), Vector2(30 + 72 * 2, 22 + 72 * 1), 3, 3)
	assert_eq(g2["offset_px"], [30.0, 22.0])
	assert_true(MapImport.grid_from_drag(Vector2(0, 0), Vector2(5, 5), 3, 3).is_empty(), "moc malý tah")
	var c := MapImport.grid_from_counts(1200, 800, 24, 16)
	assert_eq(float(c["cell_px"]), 50.0)
	assert_eq(MapImport.fit_counts(1788, 1196, 72.0, Vector2(30, 22)), Vector2i(24, 16))


func test_finalize_scales_to_webp() -> void:
	# 100 px na políčko: obrázek s políčkem 200 px se zmenší na polovinu, posun mřížky taky.
	var img := Image.create(800, 600, false, Image.FORMAT_RGB8)
	img.fill(Color(0.5, 0.4, 0.3))
	var g := MapData.default_grid(4, 3)
	g["cell_px"] = 200.0
	g["offset_px"] = [0.0, 0.0]
	var r := MapImport.finalize(img, g)
	assert_eq([int(r["width"]), int(r["height"])], [400, 300])
	assert_eq(float(r["grid"]["cell_px"]), 100.0)
	assert_eq(AssetStore.sniff_mime(r["bytes"]), "image/webp")
	var back := MapImport.load_image(r["bytes"])
	assert_eq(back.get_size(), Vector2i(400, 300))
	# Delší strana nejvýš 4096 px (s volbou velkých obrázků 6144 px).
	assert_true(absf(MapImport.scale_for(8192, 1000, 50.0) - 0.5) < 1e-6)
	assert_true(absf(MapImport.scale_for(8192, 1000, 50.0, true) - 0.75) < 1e-6)
	assert_eq(MapImport.scale_for(1000, 800, 80.0), 1.0, "malý obrázek se nezvětšuje")
	var g3 := MapData.default_grid(4, 3)
	g3["cell_px"] = 125.0
	g3["offset_px"] = [50.0, 25.0]
	var r3 := MapImport.finalize(img, g3)
	assert_eq(float(r3["grid"]["cell_px"]), 100.0)
	assert_eq(r3["grid"]["offset_px"], [40.0, 20.0])


func test_zip_roundtrip() -> void:
	var m := MapData.blank("m_zip", "Balíček", 6, 5)
	m["walls"] = [{"id": "w1", "a": [1, 1], "b": [4, 1], "kind": "wall"}]
	m["vision"]["explored"] = [[1, 1]]
	var png := _png(60, 50)
	var z := MapImport.export_zip(m, png)
	assert_true(z.size() > 100)
	var r := MapImport.import_zip(z)
	assert_true(bool(r["ok"]), str(r.get("error", "")))
	assert_eq(str(r["map"]["name"]), "Balíček")
	assert_eq((r["map"]["walls"] as Array).size(), 1)
	assert_eq(r["map"]["vision"]["explored"], [], "prozkoumané se do balíčku nedává")
	assert_eq(r["image_bytes"], png)
	assert_false(bool(MapImport.import_zip("není zip".to_utf8_buffer())["ok"]))


func test_door_span_on_wall() -> void:
	# Dveře mezi nejbližšími body přichycení: rovná zeď → 1 políčko, šikmá zeď 45° → úsek mezi rohy políček.
	var s := MapEditor.door_span(Vector2(2, 5), Vector2(10, 5), Vector2(6.3, 5.1))
	assert_eq([s[0], s[1]], [Vector2(6, 5), Vector2(7, 5)])
	var s2 := MapEditor.door_span(Vector2(0, 0), Vector2(3, 3), Vector2(1.4, 1.5))
	assert_true(s2[0].is_equal_approx(Vector2(1, 1)) and s2[1].is_equal_approx(Vector2(2, 2)), str(s2))
	# Zeď kratší než políčko: dveře přes celou zeď.
	var s3 := MapEditor.door_span(Vector2(3, 2), Vector2(3, 2.6), Vector2(3, 2.3))
	assert_eq([s3[0], s3[1]], [Vector2(3, 2), Vector2(3, 2.6)])
