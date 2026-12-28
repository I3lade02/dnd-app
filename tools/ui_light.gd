# ui_light.gd – UI test s okny pro osvětlení: editor (nástroj Světla), tmavá jeskyně v průzkumu očima DM a hráče,
# pochodeň u postavy, souboj ve tmě.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_light.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_light"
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
	var mid := str(cs.campaign["maps"].keys()[0])
	cm._show_editor(mid)
	await _wait(0.8)
	var ed := cm.screen as MapEditor
	ed.set_tool("light")
	ed.m["light"]["ambient"] = "dark"
	ed.light_kind = "campfire"
	ed.add_light(Vector2(12.5, 5.5))
	ed.light_kind = "torch"
	ed.add_light(Vector2(19.5, 7.5))
	ed._refresh_side()
	await _wait(0.4)
	await _shot("e1_editor_light")
	ed.save_map.emit(ed.m)
	await _wait(0.4)
	ed.dirty = false
	ed.close.emit()
	await _wait(0.4)
	# --- Průzkum
	cm.send("dm.explore_start", {"map_id": mid, "character_ids": ["ch_thorin", "ch_pip", "ch_mara", "ch_elarin"]})
	await _wait(1.0)
	var ex := cm.screen as ExploreScreen
	await _shot("x1_explore_dm")
	ex.grid.player_view = true
	ex.grid.queue_redraw()
	await _wait(0.2)
	await _shot("x2_explore_players")
	cm.send("dm.light", {"token_id": "pc_ch_mara", "kind": "torch"})
	await _wait(0.4)
	await _shot("x3_explore_players_torch")
	ex.grid.player_view = false
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin", "ch_pip", "ch_mara", "ch_elarin"], "reveal_hidden": true})
	await _wait(1.5)
	await _shot("c1_combat_dm")
	cm.send("dm.light", {"map_id": mid, "ambient": "dim"})
	await _wait(0.4)
	await _shot("c2_combat_dim")
	print("hotovo ", cm.screen_kind)
	quit()


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
