# ui_shape.gd – UI test proměny Impa (nabídka podob, karta tvora u DM), přeskoku Chromatic Orb a výměny kouzla po krátkém odpočinku.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_shape.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_shape"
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
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_elarin", "ch_mara"], "reveal_hidden": true})
	await _wait(1.2)
	var e := _cell("pc_ch_elarin")
	cm.send("dm.add_combatant", {"monster_id": "imp", "cell": [e.x + 3, e.y]})
	await _wait(1.0)
	var imp := ""
	for c in cm.cs.combat_state().creatures():
		if str(c.get("name", "")).begins_with("Imp"):
			imp = str(c["id"])
	print("imp: ", imp)
	for _i in 14:
		if cm.cs.combat_state().current_id() == imp:
			break
		cm.send("dm.end_turn", {})
		await _wait(0.4)
	await _wait(0.8)
	cm.screen._select(imp)
	Input.warp_mouse(Vector2(700, 300))
	await _wait(0.4)
	await _shot("s1_imp")
	cm.screen._begin_spell("imp:shape_shift", 0, false)
	await _wait(0.4)
	await _shot("s2_menu")
	for n in _all(cm.screen):
		if n is PopupMenu and n.visible:
			print("položek: ", n.item_count)
			n.id_pressed.emit(n.get_item_id(1))
			n.hide()
			break
	await _wait(1.0)
	cm.screen._select(imp)
	await _wait(0.6)
	await _shot("s3_raven")
	var now: Dictionary = cm.cs.creature(imp)
	print("teď: ", now.get("name", ""), " ", now.get("speed", 0), " ", now.get("portrait", ""))
	# Výzva s cíli (přeskok koule) a s volbou Ano/Ne
	cm.screen.reaction.show_prompt({"prompt_id": "x", "kind": "orb_leap", "creature_id": "pc_ch_elarin", "data": {"title": "Koule přeskakuje!",
		"text": "Chromatic Orb: padla stejná čísla. Kam přeskočí?", "options": [{"id": "a", "name": "Goblin Warrior 1"}, {"id": "b", "name": "Goblin Boss"}]}},
		func(_id): return "Elarin", true)
	cm.screen.place_prompt()
	await _wait(0.4)
	await _shot("s4_leap")
	print("hotovo")
	quit()


func _cell(cid: String) -> Vector2i:
	var p: Array = cm.cs.creature(cid)["pos"]
	return Vector2i(int(p[0]), int(p[1]))


func _all(n: Node) -> Array:
	var out: Array = [n]
	for c in n.get_children(true):
		out.append_array(_all(c))
	return out


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
