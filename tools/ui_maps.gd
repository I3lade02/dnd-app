# ui_maps.gd – snímky map v2 (zadání map, kap. 0 bod 4 a 8.3): průzkum a souboj na prázdné (převedené) mapě
# i na mapě s obrázkem, pohled DM (se zdmi i bez nich) a pohled hráče s mlhou, editor map (DM) a import.
# Obrázek mapy kreslí kód podle geometrie demo jeskyně (mřížka posunutá o okraj, ověří zarovnání podkladu).
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_maps.gd -- --out=build/preview/maps-v2
extends SceneTree

const CELL_PX := 72
const MARGIN := Vector2i(30, 22)

var out_dir := "user://ui_maps"
var cm            # ClientMain DM (lokální server v aplikaci)
var cp            # ClientMain hráče (stejný lokální server)
var only := ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
		elif a.begins_with("--only="):
			only = a.substr(7)
	if not out_dir.begins_with("/") and not out_dir.begins_with("user://"):
		out_dir = ProjectSettings.globalize_path("res://").path_join(out_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var ClientMain = load("res://client/client_main.gd")
	cm = ClientMain.new()
	cm.local_data_dir = "user://ui_maps_data/demo_%d" % Time.get_ticks_usec()
	cm.args = {"local": true}
	root.add_child(cm)
	await _wait(1.0)
	var cs: ClientState = cm.cs
	# 1) Prázdná mapa (převedená demo jeskyně) – průzkum DM
	cm.send("dm.explore_start", {"map_id": "map_cave1"})
	await _wait(1.0)
	var ex := cm.screen as ExploreScreen
	if ex == null:
		push_error("ExploreScreen se neotevřela")
		quit(1)
		return
	await _shot("explore_blank_dm")
	ex.grid.show_walls = true
	ex.grid.queue_redraw()
	await _shot("explore_blank_dm_walls")
	ex.grid.show_walls = false
	# 2) Obrázek mapy: DM nahraje podklad a uloží demo jeskyni s ním (geometrie se nemění)
	var png := paint_cave(cs.campaign["maps"]["map_cave1"])
	var res := {}
	AssetCache.get_shared().upload("demo", png, func(ok, idm, info):
		res["ok"] = ok
		res["id"] = idm
		res["info"] = info)
	for _i in 200:
		await process_frame
		if res.has("ok"):
			break
	print("upload: ", res.get("ok"), " ", str(res.get("id", "")).left(16))
	var m: Dictionary = cs.campaign["maps"]["map_cave1"].duplicate(true)
	m["background"] = {"asset_id": str(res.get("id", ""))}
	m["grid"]["cell_px"] = CELL_PX
	m["grid"]["offset_px"] = [MARGIN.x, MARGIN.y]
	m["grid"]["opacity"] = 0.18
	cm.send("dm.save_map", {"map": m})
	await _wait(0.8)
	await _shot("explore_image_dm")
	ex = cm.screen as ExploreScreen
	ex.grid.show_walls = true
	ex.grid.queue_redraw()
	await _shot("explore_image_dm_walls")
	ex.grid.show_walls = false
	ex.grid.player_view = true
	ex.grid.queue_redraw()
	await _shot("explore_image_dm_playerview")
	ex.grid.player_view = false
	# 3) Pohled hráče (druhý klient na stejném lokálním serveru)
	cp = ClientMain.new()
	cp.local_core = cm.local_core
	cp.dev_user = "hrac1"
	cp.auto_open = "demo"
	cp.args = {"local": true}
	root.add_child(cp)
	await _wait(1.0)
	cp.send(Protocol.CHAR_CLAIM, {"char_id": "ch_pip"})
	await _wait(0.6)
	_show(cp)
	await _wait(0.6)
	await _shot("explore_image_player")
	var pex = cp.screen as ExploreScreen
	if pex != null:
		pex.grid.show_grid = false
		pex.grid.queue_redraw()
		await _shot("explore_image_player_nogrid")
		pex.grid.show_grid = true
	# 4) Souboj na mapě s obrázkem
	_show(cm)
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin", "ch_pip", "ch_mara", "ch_elarin"], "reveal_hidden": false})
	await _wait(2.0)
	await _shot("combat_image_dm")
	var cbs = cm.screen as CombatScreen
	if cbs != null:
		cbs.grid.show_walls = true
		cbs.grid.queue_redraw()
		await _shot("combat_image_dm_walls")
	_show(cp)
	await _wait(1.2)
	await _shot("combat_image_player")
	_show(cm)
	cm.send("dm.end_combat", {})
	await _wait(1.5)
	# 5) Souboj na prázdné mapě (bez obrázku) – vrátit podklad pryč
	m["background"] = null
	cm.send("dm.save_map", {"map": m})
	await _wait(0.5)
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin", "ch_pip", "ch_mara", "ch_elarin"], "reveal_hidden": false})
	await _wait(2.0)
	await _shot("combat_blank_dm")
	_show(cp)
	await _wait(1.0)
	await _shot("combat_blank_player")
	_show(cm)
	cm.send("dm.end_combat", {})
	await _wait(1.0)
	await _editor_shots(cs)
	print("ui_maps hotovo: ", out_dir)
	quit(0)


func _editor_shots(_cs: ClientState) -> void:
	# Editor map (MAP-4) – doplní snímky editoru, prázdné mapy a importu.
	pass


func _show(which) -> void:
	for c in [cm, cp]:
		if c == null:
			continue
		for ch in c.get_children():
			if ch is CanvasLayer:
				ch.visible = c == which


# --- Obrázek mapy kreslený kódem (podle geometrie mapy v2) ---------------------------

static func paint_cave(m: Dictionary) -> PackedByteArray:
	# Kamenná podlaha se šumem, skála v nepřístupných polích, voda, suť, tmavé obrysy zdí, dveře. Mřížka v obrázku
	# není (zarovnání dělá aplikace) – okraj MARGIN kolem mapy ověří posun offset_px.
	var cols := MapData.cols(m)
	var rows := MapData.rows(m)
	var w := cols * CELL_PX + MARGIN.x * 2
	var h := rows * CELL_PX + MARGIN.y * 2
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.02
	noise.fractal_octaves = 4
	var reg: Dictionary = m.get("regions", {})
	var blocked := MapData.region_set(reg, "blocked")
	var water := MapData.region_set(reg, "water")
	var rough := MapData.region_set(reg, "difficult")
	for y in h:
		for x in w:
			var cx := floori(float(x - MARGIN.x) / CELL_PX)
			var cy := floori(float(y - MARGIN.y) / CELL_PX)
			var c := Vector2i(cx, cy)
			var n := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var col: Color
			if cx < 0 or cy < 0 or cx >= cols or cy >= rows or blocked.has(c):
				col = Color(0.16, 0.15, 0.14).lerp(Color(0.27, 0.25, 0.22), n)
			elif water.has(c):
				col = Color(0.12, 0.27, 0.36).lerp(Color(0.2, 0.42, 0.52), n)
			elif rough.has(c):
				col = Color(0.36, 0.3, 0.24).lerp(Color(0.5, 0.43, 0.34), n)
				if (x * 7 + y * 13) % 29 == 0:
					col = col.darkened(0.45)
			else:
				col = Color(0.42, 0.39, 0.34).lerp(Color(0.58, 0.54, 0.47), n)
			img.set_pixel(x, y, col)
	for wd in m.get("walls", []):
		var a := MapData.pt(wd["a"]) * CELL_PX + Vector2(MARGIN)
		var b := MapData.pt(wd["b"]) * CELL_PX + Vector2(MARGIN)
		var door := MapData.is_door(wd)
		var t := 5 if door else 7
		var r := Rect2i(Vector2i(mini(a.x, b.x) - t, mini(a.y, b.y) - t), Vector2i(absi(int(b.x - a.x)) + 2 * t, absi(int(b.y - a.y)) + 2 * t))
		img.fill_rect(r, Color(0.45, 0.3, 0.15) if door else Color(0.07, 0.06, 0.05))
	return img.save_png_to_buffer()


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	if only != "" and not name.contains(only):
		return
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("snímek ", name)
