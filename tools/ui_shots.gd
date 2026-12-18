# ui_shots.gd – kouřový test UI s okny: spustí klienta v lokálním režimu (server v procesu), projde obrazovky
# (kampaň, tvorba postavy, karta, souboj s několika akcemi) a uloží screenshoty. Chyby skriptů vypíše Godot.
# Spuštění (s oknem): "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_shots.gd -- --out=/cesta/k/adresari
extends SceneTree

var out_dir := "user://ui_shots"
var cm


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var ClientMain = load("res://client/client_main.gd")
	cm = ClientMain.new()
	# Vlastní adresář pro každý běh. Test nesmí mazat uživatelovu lokální kampaň.
	cm.local_data_dir = out_dir.path_join("demo_%d" % Time.get_ticks_usec())
	cm.args = {"local": true}
	root.add_child(cm)
	await _wait(1.0)
	# Rychlost snímků nezávisí na uživatelově nastavení. Změna se neukládá.
	Juice.inst.anim_speed = 1.0
	await _shot("01_campaign")
	# Tvorba postavy
	cm._show_creator()
	await _wait(0.5)
	await _shot("02_creator")
	# Karta postavy
	cm._show_campaign()
	await _wait(0.3)
	cm._show_sheet("ch_mara")
	await _wait(0.4)
	await _shot("03_sheet")
	cm._close_overlay()
	# Souboje – záložka
	(cm.screen as CampaignScreen).tabs.current_tab = 1
	await _wait(0.3)
	await _shot("04_fights")
	# Spuštění souboje se všemi předpřipravenými postavami
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin", "ch_pip", "ch_mara", "ch_elarin"], "reveal_hidden": false})
	await _wait(2.5)
	await _shot("05_combat_start")
	# Serverové hody s vynucenými výsledky pro kontrolu vzhledu obou d20.
	var demo: Campaign = cm.local_core.get_campaign("demo")
	demo.dice.force([4, 20, 1, 13])
	for mode in ["adv", "dis"]:
		cm.send("dm.request_roll", {"char_id": "ch_thorin", "kind": "skill", "key": "athletics", "adv": mode, "dc": 15})
		await _wait(0.9)
		await _shot("05_roll_" + mode)
		await _wait(0.9)
	# Pár tahů: aktivní tvor se pohne k nejbližšímu nepříteli a zaútočí, monstra jen ukončí tah
	var spell_plan := {"Elarin": ["magic_missile", "burning_hands", "fire_bolt"], "Mara": ["bless", "healing_word", "sacred_flame"]}
	var cast_count := {}
	for i in 16:
		var cs: ClientState = cm.cs
		var cur := cs.current_id()
		var c := cs.creature(cur)
		var sc := cm.screen as CombatScreen
		if c.get("kind", "") == "pc" and Creature.is_active(c):
			var nm := str(c.get("name", ""))
			if spell_plan.has(nm):
				var k := int(cast_count.get(nm, 0))
				cast_count[nm] = k + 1
				var plan: Array = spell_plan[nm]
				await _cast(sc, cs, cur, str(plan[k % plan.size()]), "11_%s_%d" % [nm, k])
			else:
				await _move_attack(sc, cs, cur, i)
		await _answer_prompts(cs)
		if cs.current_id() == cur:
			cm.send("dm.end_turn", {})
		await _wait(1.0)
		await _answer_prompts(cs)
	# DM nástroje: úprava HP, stav, přesun, vrácení akce
	var any_m := ""
	for cid in cm.cs.combat.get("creatures", {}):
		if str(cid).begins_with("m") and not Creature.is_dead(cm.cs.creature(cid)):
			any_m = cid
	if any_m != "":
		cm.send("dm.set_hp", {"creature_id": any_m, "hp": 1})
		cm.send("dm.add_condition", {"creature_id": any_m, "condition": "frightened"})
		await _wait(0.8)
		(cm.screen as CombatScreen)._select(any_m)
		await _wait(0.5)
		await _shot("12_dm_override")
		cm.send("dm.undo", {})
		await _wait(0.8)
	await _shot("10_after_turns")
	cm.queue_free()
	await create_timer(0.2).timeout
	print("UI_SHOTS_DONE ", out_dir)
	quit(0)


func _answer_prompts(cs: ClientState) -> void:
	for k in 4:
		if cs.prompt.is_empty():
			return
		await _wait(0.6)
		await _shot("09_prompt_%s" % str(cs.prompt.get("kind", "")))
		cm.send(Protocol.REACTION_ANSWER, {"prompt_id": cs.prompt.get("prompt_id", ""), "choice": "yes", "digital": true})
		await _wait(1.5)


func _cast(sc: CombatScreen, cs: ClientState, cur: String, spell: String, shot: String) -> void:
	var sp: Dictionary = sc.eng.content.spell(spell)
	var lvl := int(sp.get("level", 0))
	sc._begin_spell(spell, lvl, false)
	await _wait(0.3)
	if sc.mode != "spell":
		print("SPELL_SKIPPED ", spell, " (žádný cíl)")
		return
	if bool(sc.mode_data.get("area", false)):
		# zamiř na nejbližšího nepřítele
		var me := cs.creature(cur)
		var best := Vector2i(-1, -1)
		var bd := 9999
		for e in cs.combat_state().creatures():
			if Creature.is_hostile(me, e) and not Creature.is_dead(e):
				var d := TacticalGrid.dist_cells(Creature.pos(me), Creature.pos(e))
				if d < bd:
					bd = d
					best = Creature.pos(e)
		sc._on_cell_hovered(best)
		await _wait(0.3)
		await _shot(shot + "_area")
		sc._on_cell_clicked(best, MOUSE_BUTTON_LEFT)
	else:
		var targets: Array = sc.mode_data.get("targets", [])
		var hostile := str(sp.get("target", {}).get("affects", "")) != "ally" and not ["bless", "healing_word", "cure_wounds", "shield_of_faith"].has(spell)
		var me2 := cs.creature(cur)
		var pick: Array = targets.filter(func(t): return Creature.is_hostile(me2, cs.creature(t)) == hostile)
		if pick.is_empty():
			sc._set_mode("", {})
			print("SPELL_SKIPPED ", spell, " (žádný vhodný cíl)")
			return
		var maxn := int(sc.mode_data.get("max", 1))
		for j in maxn:
			if sc.mode != "spell":
				break
			sc._on_cell_clicked(Creature.pos(cs.creature(pick[j % pick.size()])), MOUSE_BUTTON_LEFT)
			await _wait(0.15)
			if j == 0 and sc.mode == "spell":
				await _shot(shot + "_targets")
		if sc.mode == "spell":
			sc._cast_now()
	await _wait(1.0)
	await _shot(shot + "_cast")
	await _wait(1.5)
	print("SPELL_CAST ", spell)


func _move_attack(sc: CombatScreen, cs: ClientState, cur: String, i: int) -> void:
	var st := cs.combat_state()
	var reach := MoveAction.reachable_cells(st, st.creature(cur))
	var best := Vector2i(-1, -1)
	var bestd := 9999
	for cell in reach:
		for e in st.creatures():
			if e.get("kind", "") != "pc" and not Creature.is_dead(e):
				var d := TacticalGrid.dist_cells(cell, Creature.pos(e))
				if d < bestd and st.creature_at(cell) == "":
					bestd = d
					best = cell
	if best.x >= 0:
		sc._on_cell_clicked(best, MOUSE_BUTTON_LEFT)
		await _wait(0.2)
		if i < 2:
			await _shot("06_move_preview_%d" % i)
		sc._on_cell_clicked(best, MOUSE_BUTTON_LEFT)
		await _wait(1.5)
	await _answer_prompts(cs)
	var atks: Array = cs.creature(cur).get("attacks", [])
	for a in atks:
		sc._begin_attack(str(a["id"]), "main", "damage", {})
		await _wait(0.2)
		if sc.mode == "attack" and sc.mode_data.get("targets", []).size() > 0:
			var tid: String = sc.mode_data["targets"][0]
			if Creature.is_hostile(cs.creature(cur), cs.creature(tid)):
				sc._on_cell_clicked(Creature.pos(cs.creature(tid)), MOUSE_BUTTON_LEFT)
				await _wait(0.9)
				await _shot("08_attack_%d" % i)
				await _wait(1.5)
				return
		sc._set_mode("", {})


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("shot ", name)
