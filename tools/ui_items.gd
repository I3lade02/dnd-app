# ui_items.gd – UI test s okny pro vybavení: dialog DM „Dát předmět“, inventář na kartě, předměty v panelu akcí.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_items.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_items"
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
	for pair in [["potion_of_healing", 3], ["scroll:sleep", 1], ["longsword+flame_tongue", 1], ["cloak_of_protection", 1], ["ring_of_resistance_fire", 1], ["acid", 2], ["bag_of_holding", 1]]:
		cm.send("dm.give_item", {"char_id": "ch_elarin", "item": pair[0], "qty": pair[1], "gold": 20})
	cm.send(Protocol.CHAR_ITEM, {"char_id": "ch_elarin", "item": "cloak_of_protection", "op": "equip"})
	cm.send(Protocol.CHAR_ITEM, {"char_id": "ch_elarin", "item": "cloak_of_protection", "op": "attune"})
	await _wait(0.4)
	cm.screen._dlg_item(cm.cs.campaign["characters"].values())
	await _wait(0.4)
	var dlg: ConfirmationDialog = null
	for n in _all(root):
		if n is ConfirmationDialog and n.visible:
			dlg = n
	if dlg != null:
		var obs: Array = _all(dlg).filter(func(n): return n is OptionButton)
		var pick: OptionButton = obs[1]
		for i in pick.item_count:
			if str(pick.get_item_metadata(i)) == "longsword":
				pick.select(i)
				pick.item_selected.emit(i)
		obs[2].select(5)
		obs[2].item_selected.emit(5)
	await _wait(0.3)
	await _shot("i1_give")
	if dlg != null:
		dlg.queue_free()
	cm._show_sheet("ch_elarin")
	await _wait(0.4)
	for n in _all(root):
		if n is CharacterSheet:
			n._scroll.scroll_vertical = 1040
	await _wait(0.3)
	await _shot("i2_sheet")
	cm._close_overlay()
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_elarin"], "reveal_hidden": true})
	await _wait(1.2)
	for _i in 8:
		if cm.cs.combat_state().current_id() == "pc_ch_elarin":
			break
		cm.send("dm.end_turn", {})
		await _wait(0.4)
	await _wait(1.0)
	for n in _all(cm.screen):
		if n is ScrollContainer and n.is_ancestor_of(cm.screen.actions):
			n.scroll_vertical = 330
	await _wait(0.3)
	await _shot("i3_combat")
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
