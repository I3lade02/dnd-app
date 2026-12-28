# ui_companions.gd – UI test s okny pro společníky: dialog přivolání, oddíl na kartě, familiár v souboji, menu „Ovládá…“.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_companions.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_companions"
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
	var add := func(who: String, kind: String, mid: String, nm: String, form: String = "fey"):
		cm.send(Protocol.CHAR_COMPANION, {"char_id": who, "op": "add", "kind": kind, "monster_id": mid, "name": nm, "form": form})
	add.call("ch_elarin", "familiar", "owl", "Hůlka")
	add.call("ch_elarin", "ally", "mastiff", "Rek")
	add.call("ch_elarin", "ally", "warhorse", "Šemík")
	await _wait(0.4)
	cm.send(Protocol.CHAR_COMPANION, {"char_id": "ch_elarin", "op": "away", "companion_id": "k3"})
	cm._show_sheet("ch_elarin")
	await _wait(0.4)
	for n in _all(root):
		if n is CharacterSheet:
			for l in _all(n):
				if l is Label and l.text == "Společníci":
					n._scroll.ensure_control_visible(l)
					n._scroll.scroll_vertical += 260
	await _wait(0.3)
	await _shot("k1_sheet")
	CompanionDialog.open(cm.ui, cm.db, cm.cs.campaign["characters"]["ch_elarin"], true, func(t, p): cm.send(t, p))
	await _wait(0.4)
	await _shot("k2_dialog")
	for n in cm.ui.get_children():
		if n is ConfirmationDialog:
			n.queue_free()
	cm._close_overlay()
	cm.send("dm.explore_start", {"map_id": "map_cave1"})
	await _wait(1.0)
	await _shot("k3_explore")
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_elarin", "ch_thorin"], "reveal_hidden": true})
	await _wait(1.2)
	for _i in 12:
		if cm.cs.combat_state().current_id() == "co_ch_elarin_k1":
			break
		cm.send("dm.end_turn", {})
		await _wait(0.4)
	await _wait(1.2)
	await _shot("k4_combat")
	cm.screen._select("m1")
	await _wait(0.2)
	cm.screen._menu_control(cm.cs.creature("m1"))
	await _wait(0.3)
	await _shot("k5_control")
	# Jízda: Šemík vedle Elarina, nasednout, přepnout na oře, ujet
	for n in _all(cm.screen):
		if n is PopupMenu:
			n.hide()
	cm.send(Protocol.CHAR_COMPANION, {"char_id": "ch_elarin", "op": "back", "companion_id": "k3"})
	await _wait(0.6)
	for _i in 14:
		if cm.cs.combat_state().current_id() == "pc_ch_elarin":
			break
		cm.send("dm.end_turn", {})
		await _wait(0.4)
	var me: Array = cm.cs.creature("pc_ch_elarin")["pos"]
	cm.send("dm.move_token", {"creature_id": "pc_ch_elarin", "to": [9, 6]})
	cm.send("dm.move_token", {"creature_id": "co_ch_elarin_k3", "to": [10, 6]})
	await _wait(1.5)
	await _shot("k6_beside")
	cm.send(Protocol.ACTION_REQUEST, {"actor_id": "pc_ch_elarin", "action": {"type": "mount", "mount_id": "co_ch_elarin_k3"}})
	await _wait(1.0)
	await _shot("k7_riding")
	cm.screen.actions.act_as.emit("co_ch_elarin_k3")
	await _wait(0.3)
	cm.screen._on_cell_clicked(Vector2i(13, 8), MOUSE_BUTTON_LEFT)
	await _wait(0.3)
	await _shot("k8_mount_panel")
	print("jezdec: ", cm.cs.creature("pc_ch_elarin").get("mount", "nesedí"), " ", me)
	print("hotovo")
	quit()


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
