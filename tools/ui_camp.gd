# ui_camp.gd – UI test s okny pro kouzla mimo souboj: tlačítko na kartě, dialog (léčení, rituál, Lay On Hands), výsledek.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_camp.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_camp"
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
	# Thorin přijde ze souboje zraněný
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin"], "reveal_hidden": true})
	await _wait(0.6)
	cm.send("dm.set_hp", {"creature_id": "pc_ch_thorin", "hp": 2})
	await _wait(0.3)
	cm.send("dm.end_combat", {})
	await _wait(0.8)
	cm._show_sheet("ch_mara")
	await _wait(0.4)
	for n in _all(root):
		if n is Button and n.text.begins_with("Seslat mimo"):
			cm.overlay._scroll.ensure_control_visible(n)
			await _wait(0.2)
			await _shot("c1_sheet")
			n.pressed.emit()
			break
	await _wait(0.5)
	var dlg: ConfirmationDialog = null
	for n in cm.ui.get_children():
		if n is ConfirmationDialog:
			dlg = n
	var me = dlg.get_meta("model")
	for i in me.opts.size():
		if me.opts[i]["id"] == "cure_wounds":
			me.list.select(i)
			me.refresh(true)
	await _wait(0.3)
	await _shot("c2_dialog")
	for b in me.who.get_children():
		if b.text.begins_with("Thorin"):
			b.pressed.emit()
			break
	await _wait(0.3)
	await _shot("c3_target")
	print("zpráva: ", me.message())
	dlg.confirmed.emit()
	await _wait(0.6)
	await _shot("c4_done")
	print("Thorin: ", cm.cs.campaign["characters"]["ch_thorin"]["hp"], " sloty Mary: ", cm.cs.campaign["characters"]["ch_mara"]["slots"])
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
