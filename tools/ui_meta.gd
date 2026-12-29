# ui_meta.gd – UI test metamagie: přepínače (jedna + Empowered) a volba typu zranění u Transmuted Spell.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_meta.gd -- --out=/cesta
extends SceneTree

const F = preload("res://tests/fixtures.gd")

var out_dir := "user://ui_meta"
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
	var ch: Dictionary = F.auto_choices("sorcerer", "tiefling", 3)
	ch["picks"]["metamagic"] = ["metamagic_transmuted", "metamagic_empowered"]
	cm.send(Protocol.CHAR_CREATE, {"choices": ch})
	await _wait(0.5)
	var sid := ""
	for k in cm.cs.campaign["characters"]:
		if str(cm.cs.campaign["characters"][k].get("class", "")) == "sorcerer":
			sid = k
	print("sorcerer: ", sid)
	cm.send("dm.approve_character", {"char_id": sid})
	await _wait(0.3)
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": [sid], "reveal_hidden": true})
	await _wait(1.2)
	for _i in 14:
		if cm.cs.combat_state().current_id() == "pc_" + sid:
			break
		cm.send("dm.end_turn", {})
		await _wait(0.4)
	await _wait(0.8)
	cm.screen._select("pc_" + sid)
	Input.warp_mouse(Vector2(200, 300))
	cm.screen.actions.metamagic = "transmuted"
	cm.screen.actions.empowered = true
	cm.screen.actions.rebuild()
	await _wait(0.4)
	for n in _all(cm.screen):
		if n is Label and n.text.begins_with("Metamagic ("):
			var sc = n
			while sc != null and not (sc is ScrollContainer):
				sc = sc.get_parent()
			if sc != null:
				sc.ensure_control_visible(n)
	await _wait(0.3)
	await _shot("m1_chips")
	var sp := ""
	for x in cm.cs.creature("pc_" + sid)["spells"]:
		if x == "fire_bolt":
			sp = x
	print("kouzlo: ", sp, " ", cm.cs.creature("pc_" + sid)["spells"])
	cm.screen._begin_spell(sp, 1 if int(cm.db.spell(sp).get("level", 0)) > 0 else 0, false)
	await _wait(0.4)
	await _shot("m2_menu")
	for n in _all(cm.screen):
		if n is PopupMenu and n.visible:
			print("položek: ", n.item_count)
			n.id_pressed.emit(0)
			n.hide()
			break
	await _wait(0.4)
	print("akce: ", cm.screen.mode_data.get("action", {}))
	await _shot("m3_target")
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
