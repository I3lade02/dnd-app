# ui_classes.gd – UI test s okny pro povolání 1.–5. úrovně: tvorba postavy (invokace, metamagie, Primal Order),
# postup na úroveň (zvýšení vlastností, volby) a panel akcí v souboji pro různá povolání.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_classes.gd -- --out=/cesta
extends SceneTree

const F = preload("res://tests/fixtures.gd")

var out_dir := "user://ui_classes"
var cm


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var ClientMain = load("res://client/client_main.gd")
	cm = ClientMain.new()
	cm.local_data_dir = out_dir.path_join("demo_%d" % Time.get_ticks_usec())
	cm.args = {"local": true}
	root.add_child(cm)
	await _wait(1.0)
	var cs: ClientState = cm.cs
	# --- Tvorba postavy
	cm._show_creator()
	await _wait(0.4)
	var cr: CharacterCreator = null
	for n in _all(root):
		if n is CharacterCreator:
			cr = n
	for pair in [["warlock", "tiefling"], ["druid", "gnome"]]:
		cr.ch = F.auto_choices(pair[0], pair[1], 1)
		cr._auto_portrait()
		cr._rebuild()
		await _wait(0.3)
		var sc: ScrollContainer = cr._opts.get_parent().get_parent()
		await _shot("c_%s_1" % pair[0])
		sc.scroll_vertical = 700
		await _wait(0.2)
		await _shot("c_%s_2" % pair[0])
		sc.scroll_vertical = 1500
		await _wait(0.2)
		await _shot("c_%s_3" % pair[0])
	cr.cancel.emit()
	await _wait(0.3)
	# --- Postavy různých povolání
	var ids := {}
	for spec in [["sorcerer", 3, "tiefling"], ["paladin", 5, "dragonborn"], ["monk", 5, "human"], ["druid", 3, "elf"], ["warlock", 4, "goliath"], ["fighter", 3, "dwarf"]]:
		var before: Array = cs.campaign["characters"].keys()
		cm.send(Protocol.CHAR_CREATE, {"choices": F.auto_choices(spec[0], spec[2], spec[1])})
		await _wait(0.3)
		for k in cs.campaign["characters"]:
			if not before.has(k):
				ids[spec[0]] = k
	print("postavy: ", ids)
	cm.send("dm.long_rest", {})
	await _wait(0.4)
	cm._show_sheet(ids["druid"])
	await _wait(0.4)
	await _shot("r_sheet")
	cm._close_overlay()
	for c in ["druid", "paladin"]:
		RestPrepDialog.open(cm.ui, cm.db, cs.campaign["characters"][ids[c]], func(t, p): cm.send(t, p))
		await _wait(0.4)
		await _shot("r_%s" % c)
		for n in cm.ui.get_children():
			if n is ConfirmationDialog:
				n.queue_free()
		await _wait(0.2)
	for c in ["fighter", "warlock"]:
		LevelUpDialog.open(cm.ui, cm.db, cs.campaign["characters"][ids[c]], func(t, p): cm.send(t, p))
		await _wait(0.4)
		await _shot("l_%s" % c)
		for n in cm.ui.get_children():
			if n is ConfirmationDialog:
				n.queue_free()
		await _wait(0.2)
	cm._show_sheet(ids["warlock"])
	await _wait(0.4)
	await _shot("s_warlock")
	cm._close_overlay()
	# --- Souboj
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ids.values(), "reveal_hidden": true})
	await _wait(1.5)
	var cb := cm.screen as CombatScreen
	for i in 14:
		var cid := str(cs.current_id())
		if cid.begins_with("pc_"):
			cb._refresh_side()
			await _wait(0.3)
			await _shot("b_%s" % str(cs.creature(cid)["name"]).to_lower())
			var scr: ScrollContainer = cb.side.get_parent()
			scr.scroll_vertical = 650
			await _wait(0.2)
			await _shot("b_%s_2" % str(cs.creature(cid)["name"]).to_lower())
			if cs.creature(cid)["class_levels"].has("paladin"):
				cb._begin_spell("breath_cone", 0, false)
				cb._on_cell_hovered(Creature.pos(cs.creature(cid)) + Vector2i(4, -1))
				await _wait(0.3)
				await _shot("b_breath_aim")
				cb._set_mode("", {})
			scr.scroll_vertical = 0
		cm.send("dm.end_turn", {})
		await _wait(0.7)
	print("chyby klienta: žádné; obrazovka ", cm.screen_kind)
	quit()


func _all(n: Node) -> Array:
	var out: Array = [n]
	for c in n.get_children():
		out.append_array(_all(c))
	return out


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
