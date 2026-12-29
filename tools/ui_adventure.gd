# ui_adventure.gd – UI test výprav: generátor, přehození části, uložení, seznam, scénář, průzkum na vygenerované mapě a souboj z ní.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_adventure.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_adventure"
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
	cm._show_adventure()
	var s = cm.screen
	s.seeds = {"story": 12, "map": 21, "fights": 3}
	s.opts["theme"] = "goblins"
	s.opts["kind"] = "cave"
	s._refresh_left()
	s.generate()
	await _wait(1.2)
	await _shot("a1_generator")
	s.reroll("map")
	await _wait(1.2)
	print("mapa se změnila, titul drží: ", s.adv["title"])
	s.opts["kind"] = "forest"
	s.generate()
	await _wait(1.2)
	await _shot("a2_les")
	s.save()
	await _wait(2.5)
	await _shot("a3_seznam")
	var advs: Dictionary = cm.cs.campaign.get("adventures", {})
	print("uloženo výprav: ", advs.size(), ", obrazovka ", cm.screen_kind)
	if advs.is_empty():
		quit()
		return
	cm.screen._advs.open_id = advs.keys()[0]
	cm.screen._advs.refresh()
	await _wait(0.4)
	await _shot("a4_scenar")
	var a: Dictionary = advs.values()[0]
	cm.send("dm.set_adventure", {"adventure_id": a["id"], "status": "running"})
	cm.send("dm.explore_start", {"map_id": a["map_id"]})
	await _wait(1.8)
	await _shot("a5_pruzkum")
	cm.send("dm.start_combat", {"encounter_id": a["encounter_ids"][0], "character_ids": ["ch_mara", "ch_thorin", "ch_pip"]})
	await _wait(2.0)
	await _shot("a6_souboj")
	print("v souboji: ", cm.cs.in_combat(), " monster ", cm.cs.combat_state().creatures().size())
	print("hotovo")
	quit()


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
