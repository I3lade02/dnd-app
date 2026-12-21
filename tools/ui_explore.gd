# ui_explore.gd – UI test s okny pro M8: záložka Mapy, průzkum (pohyb, mlha, oblast, NPC, handout), souboj
# spuštěný z průzkumu a návrat, editor map (štětec, obdélník, dveře, dekorace, oblast, spawn, undo) a režim stolu.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_explore.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_explore"
var cm


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var ClientMain = load("res://client/client_main.gd")
	cm = ClientMain.new()
	cm.local_data_dir = out_dir.path_join("demo_%d" % Time.get_ticks_usec())
	cm.args = {"local": true}
	root.add_child(cm)
	await _wait(1.0)
	var cs: ClientState = cm.cs
	(cm.screen as CampaignScreen).tabs.current_tab = 3
	await _wait(0.3)
	await _shot("m01_maps_tab")
	# Průzkum
	cm.send("dm.explore_start", {"map_id": "map_cave1"})
	await _wait(1.0)
	print("screen after explore_start: ", cm.screen_kind, " tokens: ", cs.explore.get("tokens", {}).size())
	await _shot("m02_explore")
	var ex := cm.screen as ExploreScreen
	if ex == null:
		push_error("ExploreScreen se neotevřela")
		quit(1)
		return
	# DM vybere Thorina a klikne na pole (pohyb s animací)
	ex._on_cell_clicked(Vector2i(1, 7), MOUSE_BUTTON_LEFT)
	ex._on_cell_hovered(Vector2i(9, 9))
	await _wait(0.2)
	await _shot("m03_path_preview")
	ex._on_cell_clicked(Vector2i(9, 9), MOUSE_BUTTON_LEFT)
	await _wait(1.6)
	print("thorin pos: ", cs.explore["tokens"].get("pc_ch_thorin", {}).get("pos"))
	# Oblast, odkrytí, text k přečtení
	ex._area_sel = "area_cave"
	ex._refresh_side()
	cm.send("dm.reveal_area", {"map_id": "map_cave1", "area_id": "area_pool"})
	await _wait(0.5)
	await _shot("m04_area_panel")
	cm.send("dm.send_handout", {"title": "Velká jeskyně", "text": "Strop se ztrácí ve tmě, kapky vody bubnují do jezírka.", "to": "", "kind": "read_aloud"})
	cm.send("dm.explore_token", {"name": "Starý lovec", "cell": [6, 8], "hidden": false})
	cm.send("dm.explore_token", {"name": "Zvěd", "cell": [12, 9], "hidden": true})
	await _wait(0.6)
	# Štětec mlhy
	ex.mode = "reveal"
	ex.brush = 2
	ex._paint_at(Vector2i(18, 3))
	ex._flush_paint()
	ex.mode = ""
	await _wait(0.5)
	await _shot("m05_npc_fog")
	ex._dlg_npc()
	await _wait(0.4)
	await _shot("m06_npc_dialog")
	for c in ex.get_children():
		if c is ConfirmationDialog:
			c.queue_free()
	# Souboj z průzkumu
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin", "ch_pip", "ch_mara", "ch_elarin"], "reveal_hidden": true})
	await _wait(2.0)
	print("screen in combat: ", cm.screen_kind, " thorin: ", cs.creature("pc_ch_thorin").get("pos"))
	await _shot("m07_combat_from_explore")
	cm.send("dm.end_combat", {})
	await _wait(1.5)
	print("screen after combat: ", cm.screen_kind)
	await _shot("m08_back_to_explore")
	# Editor map
	cm._show_editor("map_cave1")
	await _wait(0.5)
	var ed := cm.screen as MapEditor
	ed.set_tool("terrain")
	ed.brush_kind = "water"
	ed._push_undo()
	ed._begin_regions()
	for x in range(8, 12):
		ed.paint_terrain(Vector2i(x, 12))
	ed._reg = {}
	ed._changed()
	ed.set_tool("traps")
	ed.obj_kind = "decor"
	ed.decor = "chest"
	ed.place_object(Vector2i(10, 2))
	ed.decor = "fire"
	ed.place_object(Vector2i(12, 10))
	ed.decor = "pillar"
	ed.place_object(Vector2i(6, 5))
	ed.set_tool("areas")
	ed.sel_area = "area_entry"
	ed._refresh_side()
	await _wait(0.4)
	await _shot("m09_editor")
	ed.undo()
	ed.redo()
	ed.save()
	await _wait(0.6)
	print("decor saved: ", cs.campaign["maps"]["map_cave1"]["objects"].filter(func(o): return o.get("kind", "") == "decor").size())
	cm._show_editor("")
	await _wait(0.4)
	var ed2 := cm.screen as MapEditor
	ed2.add_room(Vector2(9, 4), Vector2(14, 9))
	ed2.toggle_spawn(Vector2i(2, 2))
	ed2.toggle_spawn(Vector2i(3, 2))
	ed2.set_tool("walls")
	await _wait(0.3)
	await _shot("m10_new_map")
	ed2.save()
	await _wait(0.5)
	print("maps: ", cs.campaign["maps"].size())
	cm._show_campaign()
	await _wait(0.3)
	(cm.screen as CampaignScreen).tabs.current_tab = 3
	await _wait(0.3)
	await _shot("m11_maps_after")
	# Režim stolu
	cm.table_mode = true
	cm.open_campaign("demo")
	await _wait(1.2)
	print("table screen: ", cm.screen_kind)
	cm.send("dm.send_handout", {"title": "Ozvěna", "text": "Z hloubi jeskyně se ozve vlčí vytí.", "to": "", "kind": "read_aloud"})
	await _wait(0.8)
	await _shot("m12_table")
	quit()


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
