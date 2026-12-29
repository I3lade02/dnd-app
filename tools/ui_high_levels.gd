# ui_high_levels.gd – UI test úrovní 6–10 a silných monster: dialog postupu, panel akcí postav 10. úrovně (Divine Intervention, zeď,
# proměna), přidání monstra s hledáním, dech velkého draka a výzva k legendární akci.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_high_levels.gd -- --out=/cesta
extends SceneTree

const F = preload("res://tests/fixtures.gd")

var out_dir := "user://ui_high"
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
	var cs: ClientState = cm.cs
	var ids := {}
	for spec in [["cleric", 10, "human"], ["wizard", 10, "elf"], ["sorcerer", 10, "tiefling"], ["fighter", 8, "dwarf"], ["bard", 9, "halfling"], ["druid", 6, "gnome"], ["warlock", 8, "human"], ["fighter", 5, "orc"]]:
		var before: Array = cs.campaign["characters"].keys()
		cm.send(Protocol.CHAR_CREATE, {"choices": F.auto_choices(spec[0], spec[2], spec[1])})
		await _wait(0.4)
		for k in cs.campaign["characters"]:
			if not before.has(k):
				ids["%s%d" % [spec[0], spec[1]]] = k
	print("postavy: ", ids.keys())
	cm.send("dm.long_rest", {})
	await _wait(0.5)
	for c in ["fighter8", "bard9", "druid6", "warlock8", "fighter5"]:
		LevelUpDialog.open(cm.ui, cm.db, cs.campaign["characters"][ids[c]], func(t, p): cm.send(t, p))
		await _wait(0.5)
		await _shot("l_%s" % c)
		for n in cm.ui.get_children():
			if n is ConfirmationDialog:
				for s in n.find_children("*", "ScrollContainer", true, false):
					s.scroll_vertical = 600
				await _wait(0.2)
				await _shot("l_%s_2" % c)
				n.queue_free()
		await _wait(0.2)
	cm._show_sheet(ids["cleric10"])
	await _wait(0.4)
	await _shot("s_cleric")
	cm._close_overlay()
	# --- Souboj s drakem
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": [ids["cleric10"], ids["wizard10"], ids["sorcerer10"]], "reveal_hidden": true})
	await _wait(1.5)
	var cb := cm.screen as CombatScreen
	cb._menu_add_monster()
	await _wait(0.4)
	for n in cb.find_children("*", "LineEdit", true, false):
		if str(n.placeholder_text).begins_with("hledat"):
			n.text = "dragon"
			n.text_changed.emit("dragon")
	await _wait(0.2)
	await _shot("m_pridat")
	for n in cb.get_children():
		if n is ConfirmationDialog:
			n.queue_free()
	var spot := _free_spot(cb, 3)
	cm.send("dm.add_combatant", {"monster_id": "adult_black_dragon", "cell": [spot.x, spot.y]})
	await _wait(0.8)
	for i in 26:
		var cid := str(cs.current_id())
		var c := cs.creature(cid)
		if not cs.prompt.is_empty():
			await _shot("p_%s" % str(cs.prompt.get("kind", "")))
			var o: Array = cs.prompt.get("data", {}).get("options", [])
			cm.send(Protocol.REACTION_ANSWER, {"prompt_id": cs.prompt["prompt_id"], "choice": str(o[0]["id"]) if i < 4 and not o.is_empty() else "no"})
			await _wait(1.2)
			continue
		if str(c.get("kind", "")) == "pc":
			cb._refresh_side()
			await _wait(0.3)
			var cls: String = c["class_levels"].keys()[0]
			await _shot("b_%s" % cls)
			var scr: ScrollContainer = cb.side.get_parent()
			scr.scroll_vertical = 700
			await _wait(0.2)
			await _shot("b_%s_2" % cls)
			scr.scroll_vertical = 1600
			await _wait(0.2)
			await _shot("b_%s_3" % cls)
			scr.scroll_vertical = 0
			if cls == "wizard":
				cb._begin_spell("wall_of_fire", 4, false, false, "", "ring")
				cb._on_cell_hovered(Creature.pos(c) + Vector2i(3, 2))
				await _wait(0.3)
				await _shot("b_wall")
				cb._set_mode("", {})
		elif str(c.get("monster_id", "")) == "adult_black_dragon":
			cb._refresh_side()
			await _wait(0.3)
			await _shot("d_panel")
			cb._begin_spell("adult_black_dragon:acid_breath", 0, false)
			cb._on_cell_hovered(Creature.pos(c) + Vector2i(-4, 1))
			await _wait(0.3)
			await _shot("d_breath")
			cb._set_mode("", {})
		cm.send("dm.end_turn", {})
		await _wait(0.9)
	print("hotovo, obrazovka ", cm.screen_kind)
	quit()


func _free_spot(cb: CombatScreen, n: int) -> Vector2i:
	var st := cb.cs.combat_state()
	for y in range(2, 30):
		for x in range(2, 40):
			if st.fits({"id": "", "size": "huge", "pos": [x, y]}, Vector2i(x, y), n):
				return Vector2i(x, y)
	return Vector2i(3, 3)


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
