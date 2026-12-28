# ui_options.gd – UI test s okny pro kouzla s volbou: nabídka dovedností u Guidance, efekt s názvem volby, tlačítko „Uhasit se“, Sanctuary.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_options.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_options"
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
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_mara", "ch_thorin"], "reveal_hidden": true})
	await _wait(1.2)
	for _i in 12:
		if cm.cs.combat_state().current_id() == "pc_ch_mara":
			break
		cm.send("dm.end_turn", {})
		await _wait(0.4)
	await _wait(1.0)
	cm.send("dm.move_token", {"creature_id": "pc_ch_thorin", "to": _beside()})
	await _wait(0.8)
	Input.warp_mouse(Vector2(700, 300))
	await _wait(0.2)
	cm.screen._begin_spell("guidance", 0, false)
	await _wait(0.4)
	await _shot("o1_menu")
	for n in _all(cm.screen):
		if n is PopupMenu and n.visible:
			print("položek: ", n.item_count)
			n.id_pressed.emit(16)
			n.hide()
			break
	await _wait(0.3)
	await _shot("o2_target")
	cm.screen._on_cell_clicked(_cell("pc_ch_thorin"), MOUSE_BUTTON_LEFT)
	await _wait(0.8)
	cm.screen._select("pc_ch_thorin")
	await _wait(0.4)
	await _shot("o3_effect")
	print("Thorin: ", cm.cs.creature("pc_ch_thorin").get("effects", []))
	print("hotovo")
	quit()


func _cell(cid: String) -> Vector2i:
	var p: Array = cm.cs.creature(cid)["pos"]
	return Vector2i(int(p[0]), int(p[1]))


func _beside() -> Array:
	var p := _cell("pc_ch_mara")
	return [p.x + 1, p.y]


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
