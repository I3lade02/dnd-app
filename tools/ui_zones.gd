# ui_zones.gd – UI test s okny pro oblasti kouzel na mapě (mlha, tma, pavučina, trny, paprsek) a hody z chatu.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_zones.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_zones"
var cm


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out_dir)
	cm = load("res://client/client_main.gd").new()
	cm.local_data_dir = out_dir.path_join("demo_%d" % Time.get_ticks_usec())
	cm.args = {"local": true}
	root.add_child(cm)
	await _wait(1.0)
	var cs: ClientState = cm.cs
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin", "ch_pip", "ch_mara", "ch_elarin"], "reveal_hidden": true})
	await _wait(1.5)
	for t in ["/r 2d6+3 zranění mečem", "/r 1d20+5 výhoda", "/rs 1d20", "/r 8d6 fireball"]:
		cm.send(Protocol.CHAT_SEND, {"text": t})
		await _wait(0.2)
	var db := ContentDB.load_default()
	var g := TacticalGrid.from_data(cs.combat["grid"])
	var zones := {}
	var spots := {"fog_cloud": Vector2i(6, 6), "darkness": Vector2i(14, 5), "web": Vector2i(20, 3), "spike_growth": Vector2i(11, 13), "moonbeam": Vector2i(3, 13)}
	for sid in spots:
		var sp: Dictionary = db.spell(sid)
		var ar: Dictionary = sp["target"]
		var cells: Array = g.area_cells(str(ar["shape"]), int(ar["size_ft"]), spots[sid], spots[sid], false)
		zones["z%d" % (zones.size() + 1)] = Zones.make(sp, "x", int(sp["level"]), cells.map(func(c): return [c.x, c.y]), "z%d" % (zones.size() + 1), true)
	cs.combat["zones"] = zones
	var scr := cm.screen as CombatScreen
	scr.grid._sight_key = ""      # oblasti jsou vložené mimo server, výhled se musí spočítat znovu
	scr.grid.queue_redraw()
	await _wait(1.5)
	await _shot("z1_dm")
	scr.grid.player_view = true
	scr.grid.queue_redraw()
	await _wait(0.4)
	await _shot("z2_players")
	scr.grid.player_view = false
	cm.send(Protocol.CHAT_SEND, {"text": "/r 1d20+5 nevýhoda plížení"})
	await _wait(0.9)
	await _shot("z3_chat_d20")
	print("hotovo")
	quit()


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
