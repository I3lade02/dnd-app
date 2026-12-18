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
	# Čistá lokální data
	_rm_tree(ProjectSettings.globalize_path("user://local_server"))
	var ClientMain = load("res://client/client_main.gd")
	cm = ClientMain.new()
	cm.args = {"local": true}
	root.add_child(cm)
	await _wait(1.0)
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
	# Pár tahů: aktivní tvor se pohne k nejbližšímu nepříteli a zaútočí, monstra jen ukončí tah
	for i in 6:
		var cs: ClientState = cm.cs
		var cur := cs.current_id()
		var c := cs.creature(cur)
		if c.get("kind", "") == "pc":
			var sc := cm.screen as CombatScreen
			var st := cs.combat_state()
			var reach := MoveAction.reachable_cells(st, st.creature(cur))
			var best := Vector2i(-1, -1)
			var bestd := 9999
			for cell in reach:
				var d := 0
				for e in st.creatures():
					if e.get("kind", "") != "pc" and not Creature.is_dead(e):
						d = TacticalGrid.dist_cells(cell, Creature.pos(e))
						if d < bestd and st.creature_at(cell) == "":
							bestd = d
							best = cell
			if best.x >= 0:
				sc._on_cell_clicked(best, MOUSE_BUTTON_LEFT)
				await _wait(0.2)
				if i == 0:
					await _shot("06_move_preview")
				sc._on_cell_clicked(best, MOUSE_BUTTON_LEFT)
				await _wait(1.5)
			var atks: Array = st.creature(cur).get("attacks", [])
			if atks.size() > 0:
				sc._begin_attack(str(atks[0]["id"]), "main", "damage", {})
				await _wait(0.2)
				if sc.mode == "attack" and sc.mode_data.get("targets", []).size() > 0:
					if i == 0:
						await _shot("07_targeting")
					var tid: String = sc.mode_data["targets"][0]
					if not Creature.is_hostile(cs.creature(cur), cs.creature(tid)):
						sc._set_mode("", {})
						cm.send("dm.end_turn", {})
						await _wait(1.0)
						continue
					var tc := Creature.pos(cs.creature(tid))
					sc._on_cell_clicked(tc, MOUSE_BUTTON_LEFT)
					await _wait(0.9)
					await _shot("08_attack_%d" % i)
					await _wait(1.5)
		if not cs.prompt.is_empty():
			await _shot("09_prompt_%d" % i)
			cm.send(Protocol.REACTION_ANSWER, {"prompt_id": cs.prompt.get("prompt_id", ""), "choice": "yes"})
			await _wait(2.0)
		cm.send("dm.end_turn", {})
		await _wait(1.2)
	await _shot("10_after_turns")
	cm.screen._cycle_speed()
	print("UI_SHOTS_DONE ", out_dir)
	quit(0)


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("shot ", name)


func _rm_tree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_rm_tree(path.path_join(sub))
		d.remove(sub)
