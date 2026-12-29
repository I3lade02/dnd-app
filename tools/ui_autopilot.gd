# ui_autopilot.gd – UI test autopilota: „Zahraj za mě“, všechna monstra na autopilota, menu a převzetí tahu.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_autopilot.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_autopilot"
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
	cm.send("dm.start_combat", {"encounter_id": cm.cs.campaign["encounters"].keys()[0], "character_ids": ["ch_mara", "ch_thorin", "ch_pip"]})
	await _wait(2.0)
	for _i in 9:
		if str(cm.cs.creature(cm.cs.current_id()).get("kind", "")) != "pc":
			break
		cm.send("dm.end_turn", {})
		await _wait(0.4)
	await _shot("p1_na_tahu_monstrum")
	print("na tahu ", cm.cs.creature(cm.cs.current_id()).get("name", ""))
	cm.send("dm.autoplay", {"on": true})
	await _wait(0.3)
	await _shot("p2_hraje_appka")
	await _wait(6.0)
	await _shot("p3_po_tahu")
	cm.send("dm.set_autopilot", {"all": true, "on": true})
	await _wait(0.3)
	cm.screen._menu_autopilot()
	await _wait(0.3)
	await _shot("p4_menu")
	for p in cm.find_children("*", "PopupMenu", true, false):
		p.hide()
	var from := int(cm.cs.combat.get("turn_id", 0))
	for _i in 60:
		await _wait(0.5)
		if str(cm.cs.creature(cm.cs.current_id()).get("kind", "")) == "pc":
			break
	print("tahů odehráno: ", int(cm.cs.combat.get("turn_id", 0)) - from, ", na tahu ", cm.cs.creature(cm.cs.current_id()).get("name", ""))
	await _shot("p5_ceka_na_hrace")
	print("hotovo")
	quit()


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
