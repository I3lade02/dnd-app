# ui_travel.gd – UI test cestování: mapa světa, družina, trasa, etapa, tábor, setkání s mapou a soubojem, trvající účinky na kartě, pohled hráče.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_travel.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_travel"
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
	await _wait(1.2)
	var w := WestMarches.default_world(11, 36, 24)
	w["pins"] = {"a": {"id": "a", "name": "Lhota", "kind": "town", "cell": [8, 12], "revealed": true, "safe": true, "wiki_id": "", "dm_note": ""},
		"b": {"id": "b", "name": "Stará věž", "kind": "ruin", "cell": [22, 9], "revealed": false, "safe": false, "wiki_id": "", "dm_note": ""}}
	cm.send("wm.world_save", {"world": w})
	cm.send("dm.set_travel", {"cell": [8, 12], "travel": {"season": "autumn"}})
	cm.send("dm.give_item", {"char_id": "ch_mara", "item": "rations", "qty": 9})
	await _wait(0.6)
	cm.screen.open_tab("Svět")
	var wv: WorldView = cm.screen._world
	wv.trip.goal = Vector2i(22, 9)
	wv.trip.settings_open = true
	wv.refresh()
	await _wait(0.4)
	await _shot("c1_trasa")
	cm.send("dm.travel_go", {"to": [22, 9], "amount": 8, "char_ids": ["ch_mara"]})
	await _wait(0.6)
	await _shot("c2_po_etape")
	print("po etapě: ", cm.cs.campaign["travel"]["pos"], " ", Lasting.clock_text(int(cm.cs.campaign["clock"])))
	cm.send("dm.travel_camp", {})
	await _wait(0.6)
	await _shot("c3_tabor")
	cm.send("dm.add_lasting", {"char_id": "ch_mara", "name": "Kletba havrana", "kind": "curse", "condition": "poisoned", "amount": 4320, "text": "V noci krákorá."})
	cm._make_ambush({"kind": "fight", "monsters": ["wolf", "wolf", "dire_wolf"], "terrain": "f", "night": false, "dist_ft": 70})
	await _wait(3.5)
	await _shot("c4_setkani")
	for d in cm.find_children("*", "ConfirmationDialog", true, false):
		if d.visible:
			d.confirmed.emit()
	await _wait(2.0)
	await _shot("c5_souboj")
	print("souboj: ", cm.cs.in_combat())
	cm.send("dm.end_combat", {})
	await _wait(1.0)
	if cm.screen_kind != "campaign":
		cm._show_campaign()
		await _wait(0.4)
	cm.screen.show_sheet.emit("ch_mara")
	await _wait(0.5)
	for sc in cm.find_children("*", "ScrollContainer", true, false):
		if sc.get_parent() is PanelContainer or sc.custom_minimum_size.y > 500:
			sc.scroll_vertical = 700
	await _wait(0.2)
	await _shot("c6_karta")
	print("hotovo")
	quit()


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
