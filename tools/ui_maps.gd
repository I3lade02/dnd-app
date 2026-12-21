# ui_maps.gd – snímky map v2 (zadání map, kap. 0 bod 4 a 8.3): průzkum a souboj na prázdné mapě
# i na mapě s obrázkem, pohled DM (se zdmi i bez nich) a pohled hráče s mlhou, editor map (DM) a import.
# Snímky i syntetický soubor Universal VTT používají skutečný obrázek demo jeskyně.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_maps.gd -- --out=build/preview/maps-v2
extends SceneTree

const CELL_PX := 50
const MARGIN := Vector2i(0, 48)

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
	if only == "" or only.contains("world"):
		await _world_shots()
		if only != "":
			quit()
			return
	# 1) Průzkum bez obrázku, jen s geometrií jeskyně.
	var demo: Dictionary = cs.campaign["maps"]["map_cave1"].duplicate(true)
	var m := demo.duplicate(true)
	m["background"] = null
	cm.send("dm.save_map", {"map": m})
	await _wait(0.4)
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
	# 2) Obnovit podklad tak, jak ho na serveru připravuje DevSeed.
	cm.send("dm.save_map", {"map": demo})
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
	# 5) Souboj na prázdné mapě.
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
	await _editor_shots(cs, demo)
	for client in [cm, cp]:
		client.conn.close()
		client.queue_free()
	await process_frame
	AssetCache.shared = null
	await process_frame
	print("ui_maps hotovo: ", out_dir)
	quit(0)


func _world_shots() -> void:
	# Použij stejný obrázek i pro zkoušku pinů na mapě světa, tentokrát bez ořezu okraje.
	var campaign := cm.screen as CampaignScreen
	campaign.open_tab("Svět")
	await _wait(0.3)
	var view := campaign._world
	await view.load_background("jeskyne.webp", FileAccess.get_file_as_bytes("res://data/demo/map_cave1_bg.bin"), 16, 12)
	for _i in 300:
		await process_frame
		if not view._uploading:
			break
	if not view.w.has("background"):
		push_error("Chybí obrázek světa. " + view._image_error)
		quit(1)
		return
	view.w["pins"] = {
		"camp": {"id": "camp", "name": "Tábor", "cell": [7, 2], "kind": "camp", "revealed": true},
		"pool": {"id": "pool", "name": "Jezírko", "cell": [8, 8], "kind": "poi", "revealed": true},
		"guard": {"id": "guard", "name": "Strážnice", "cell": [14, 5], "kind": "danger", "revealed": false}}
	view.send.emit("wm.world_save", {"world": view.w})
	view.dirty = false
	await _wait(0.5)
	view.map.center()
	await _shot("world_image_dm")
	var player = cm.get_script().new()
	player.local_core = cm.local_core
	player.dev_user = "hrac1"
	player.auto_open = "demo"
	player.args = {"local": true}
	root.add_child(player)
	await _wait(0.8)
	var screen := player.screen as CampaignScreen
	screen.open_tab("Svět")
	await _wait(0.3)
	screen._world.map.center()
	await _shot("world_image_player")
	player.conn.close()
	player.queue_free()
	await process_frame
	AssetCache.get_shared().conn = cm.conn
	view._remove_background()
	await _shot("world_back_to_terrain")
	campaign.open_tab("Mapy")


func _editor_shots(cs: ClientState, demo: Dictionary) -> void:
	# Editor map (MAP-4): prázdná mapa se zdmi, nahrání obrázku a zarovnání mřížky, obkreslení, dveře, terén,
	# testovací oko, import Universal VTT a nová prázdná mapa.
	# Sdílená cache assetů patří poslednímu klientovi (hráč) – nahrává DM.
	AssetCache.get_shared().conn = cm.conn
	await _wait(3.0)
	cm._show_editor("map_cave1")
	await _wait(0.6)
	var ed := cm.screen as MapEditor
	ed.set_tool("walls")
	ed.wall_mode = "line"
	ed._refresh_side()
	ed._poly = [Vector2(2, 2), Vector2(5, 2)]
	ed._cursor = Vector2(5, 5)
	ed._mouse_in = true
	ed.grid.queue_redraw()
	await _shot("editor_blank_walls")
	ed._poly.clear()
	# Nahrání obrázku (bez mřížky v obrázku) – před zarovnáním, tah přes 3 × 3 políčka, po zarovnání
	var bytes := FileAccess.get_file_as_bytes("res://data/demo/map_cave1_bg.bin")
	ed.load_image_bytes(bytes, false)
	await _wait(0.4)
	await _shot("editor_import_raw")
	ed._align_from = Vector2(MARGIN) + Vector2(CELL_PX, CELL_PX) * 4
	ed._align_to = ed._align_from + Vector2(CELL_PX, CELL_PX) * 3
	ed.grid.queue_redraw()
	await _shot("editor_import_align")
	ed.align_drag(ed._align_from, ed._align_to)
	ed._align_from = null
	await _wait(0.2)
	await _shot("editor_import_aligned")
	var done := {}
	ed.apply_pending_image(func(ok): done["ok"] = ok)
	for _i in 300:
		await process_frame
		if done.has("ok"):
			break
	print("editor upload: ", done.get("ok"), " grid ", ed.m["grid"]["cell_px"], " ", ed.m["grid"]["offset_px"], " – ", ed.status_l.text)
	await _wait(0.3)
	ed.set_tool("walls")
	ed.wall_mode = "edit"
	ed.sel_wall = str(ed.m["walls"][3]["id"])
	ed._refresh_side()
	await _shot("editor_image_walls")
	ed.set_tool("doors")
	for wd in ed.m["walls"]:
		if MapData.is_door(wd):
			ed.sel_wall = str(wd["id"])
	ed._refresh_side()
	await _shot("editor_image_doors")
	ed.set_tool("terrain")
	ed.brush_kind = "hazard"
	ed.brush_size = 3
	ed._begin_regions()
	ed.paint_terrain(Vector2i(11, 5))
	ed._reg = {}
	ed._changed()
	ed._refresh_side()
	await _shot("editor_image_terrain")
	ed.set_tool("vision")
	ed.set_eye(Vector2i(8, 8))
	await _shot("editor_image_eye")
	ed.save()
	await _wait(0.6)
	print("saved background: ", cs.campaign["maps"]["map_cave1"].get("background"))
	# Import Universal VTT (syntetický soubor z geometrie jeskyně)
	var uv := make_uvtt(cs.campaign["maps"]["map_cave1"], bytes)
	ed.import_file("jeskyne.dd2vtt", uv.to_utf8_buffer())
	await _wait(0.6)
	await _shot("editor_import_uvtt")
	ed.cancel_pending_image()
	ed.undo()
	await _wait(3.0)
	# Nová prázdná mapa: místnost, chodba, dveře, terén
	cm._show_editor("")
	await _wait(0.5)
	var ne := cm.screen as MapEditor
	ne.add_room(Vector2(2, 2), Vector2(10, 9))
	ne.add_room(Vector2(14, 4), Vector2(21, 12))
	ne._push_undo()
	ne.add_wall(Vector2(10, 5), Vector2(14, 5))
	ne.add_wall(Vector2(10, 7), Vector2(14, 7))
	ne._changed()
	for wd in ne.m["walls"].duplicate():
		var a := MapData.pt(wd["a"])
		var b := MapData.pt(wd["b"])
		if a.x == 10 and b.x == 10 and minf(a.y, b.y) == 2:
			ne.place_door_on_wall(str(wd["id"]), Vector2(10, 5.5))
	for wd in ne.m["walls"].duplicate():
		var a2 := MapData.pt(wd["a"])
		var b2 := MapData.pt(wd["b"])
		if a2.x == 14 and b2.x == 14 and minf(a2.y, b2.y) == 4 and maxf(a2.y, b2.y) == 12:
			ne.place_door_on_wall(str(wd["id"]), Vector2(14, 6.5))
	ne.brush_kind = "water"
	ne.brush_size = 3
	ne._begin_regions()
	ne.paint_terrain(Vector2i(17, 9))
	ne.brush_kind = "difficult"
	ne.paint_terrain(Vector2i(5, 6))
	ne._reg = {}
	ne._changed()
	ne.toggle_spawn(Vector2i(3, 3))
	ne.toggle_spawn(Vector2i(4, 3))
	ne.set_tool("doors")
	await _wait(0.3)
	await _shot("editor_new_blank")
	ne.save()
	await _wait(0.5)
	print("maps: ", cs.campaign["maps"].size())
	# Přenos původní jeskyně do rozehrané kampaně přes stejný formát jako v editoru.
	var archive := MapImport.export_zip(demo, bytes)
	var file := FileAccess.open(out_dir.path_join("goblinni-doupe.zip"), FileAccess.WRITE)
	if file == null or archive.is_empty() or not file.store_buffer(archive):
		push_error("Balíček jeskyně se nepodařilo uložit.")
		quit(1)
		return
	file.close()
	cm._show_editor("")
	await _wait(0.5)
	var imported := cm.screen as MapEditor
	var new_id: String = imported.m["id"]
	await imported.import_file("goblinni-doupe.zip", archive)
	for _i in 300:
		await process_frame
		if imported.busy == "":
			break
	var bg = imported.m.get("background")
	# Po načtení JSON jsou i celočíselné souřadnice typu float.
	var walls_ok: bool = JsonUtil.normalize(imported.m["walls"]) == demo["walls"]
	var original: Dictionary = demo["background"]
	if not (bg is Dictionary) or bg["asset_id"] != original["asset_id"] \
			or int(bg["width_px"]) != int(original["width_px"]) or int(bg["height_px"]) != int(original["height_px"]) \
			or imported.m["id"] != new_id or not walls_ok:
		push_error("Import jeskyně selhal. %s, id %s (čekám %s), podklad %s (čekám %s), shoda zdí %s" % [
			imported.status_l.text, imported.m["id"], new_id, bg, original, walls_ok])
		quit(1)
		return
	await _shot("editor_import_zip")


static func make_uvtt(m: Dictionary, bytes: PackedByteArray) -> String:
	# Universal VTT z mapy v2: zdi → line_of_sight, dveře → portals, obrázek base64 (pro snímek importu).
	var los: Array = []
	var portals: Array = []
	for wd in m.get("walls", []):
		var a := MapData.pt(wd["a"])
		var b := MapData.pt(wd["b"])
		# Body jsou v souřadnicích původní mapy; map_origin říká, kde v nich začíná obrázek (o okraj vlevo nahoře).
		var pa := {"x": a.x, "y": a.y}
		var pb := {"x": b.x, "y": b.y}
		if MapData.is_door(wd):
			portals.append({"position": {"x": (pa["x"] + pb["x"]) / 2.0, "y": (pa["y"] + pb["y"]) / 2.0}, "bounds": [pa, pb],
				"rotation": 0.0, "closed": str(wd.get("state", "closed")) != "open", "freestanding": false})
		else:
			los.append([pa, pb])
	var cols := MapData.cols(m)
	var rows := MapData.rows(m)
	return JSON.stringify({"format": 0.3, "resolution": {"map_origin": {"x": -MARGIN.x / float(CELL_PX), "y": -MARGIN.y / float(CELL_PX)},
		"map_size": {"x": cols + 2.0 * MARGIN.x / CELL_PX, "y": rows + 2.0 * MARGIN.y / CELL_PX}, "pixels_per_grid": CELL_PX},
		"line_of_sight": los, "objects_line_of_sight": [], "portals": portals, "environment": {"baked_lighting": true, "ambient_light": "ffffffff"},
		"lights": [{"position": {"x": 5, "y": 5}, "range": 4}], "image": Marshalls.raw_to_base64(bytes)})


func _show(which) -> void:
	for c in [cm, cp]:
		if c == null:
			continue
		for ch in c.get_children():
			if ch is CanvasLayer:
				ch.visible = c == which


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	if only != "" and not name.contains(only):
		return
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("snímek ", name)
