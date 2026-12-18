# ui_campaign.gd – UI test s okny pro M9: encounter builder (filtr CR, položení monster, obtížnost), wiki (odkazy,
# zpětné odkazy, editor), sezení (start, souboj, konec, shrnutí, recap), postup na úroveň (dialog, karta postavy)
# a nová kouzla v akčním panelu.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_campaign.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_campaign"
var cm


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out_dir)
	_rm_tree(ProjectSettings.globalize_path("user://local_server"))
	var ClientMain = load("res://client/client_main.gd")
	cm = ClientMain.new()
	cm.args = {"local": true}
	root.add_child(cm)
	await _wait(1.0)
	var cs: ClientState = cm.cs
	# --- Encounter builder
	cm._show_encounter_editor("")
	await _wait(0.5)
	var ee := cm.screen as EncounterEditor
	ee.place("ogre", Vector2i(14, 6))
	ee.place("bugbear_warrior", Vector2i(16, 8))
	ee.place("goblin_warrior", Vector2i(15, 10))
	ee.place("goblin_warrior", Vector2i(16, 10))
	ee.to_place = "dire_wolf"
	ee._refresh_list()
	ee.grid.hover = Vector2i(13, 9)
	ee.en["party_cells"] = [[3, 7], [3, 8], [4, 7], [4, 8]]
	ee.sel = 0
	ee._refresh_right()
	await _wait(0.4)
	print("encounter difficulty: ", ee.difficulty()["label"], " xp ", ee.difficulty()["xp"], " monsters ", ee.en["monsters"].size())
	await _shot("n01_encounter_builder")
	ee.cr_min = 4
	ee._refresh_left()
	await _wait(0.2)
	await _shot("n02_encounter_filter")
	ee.name_e.text = "Zlobří doupě"
	ee.en["name"] = "Zlobří doupě"
	ee.save_encounter.emit(ee.en.duplicate(true))
	await _wait(0.5)
	print("encounters saved: ", cs.campaign.get("encounters", {}).keys())
	ee.dirty = false
	ee._on_close()
	await _wait(0.5)
	(cm.screen as CampaignScreen).tabs.current_tab = 1
	await _wait(0.3)
	await _shot("n03_fights_tab")
	# --- Wiki
	var csn := cm.screen as CampaignScreen
	csn.tabs.current_tab = 2
	csn._wiki.select("loc_lomna")
	await _wait(0.3)
	await _shot("n04_wiki_dm_editor")
	# --- Sezení
	cm.send("dm.session_start", {"goal": "Prozkoumat goblinní doupě", "character_ids": ["ch_thorin", "ch_pip", "ch_mara", "ch_elarin"]})
	await _wait(0.5)
	cm.send("dm.give_item", {"char_id": "ch_pip", "item": "potion_of_healing", "qty": 1, "gold": 25})
	cm.send("dm.award_xp", {"amount": 900, "char_ids": ["ch_thorin", "ch_pip", "ch_mara", "ch_elarin"]})
	await _wait(0.5)
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin", "ch_pip", "ch_mara", "ch_elarin"], "reveal_hidden": true})
	await _wait(1.5)
	for c in cs.combat.get("creatures", {}).values():
		if str(c.get("name", "")).begins_with("Goblin"):
			cm.send("dm.set_hp", {"creature_id": c["id"], "hp": 0})
	await _wait(0.5)
	cm.send("dm.end_combat", {})
	await _wait(1.5)
	cm.stay_in_lobby = true
	cm._show_campaign()
	await _wait(0.5)
	csn = cm.screen as CampaignScreen
	csn.tabs.current_tab = 4
	await _wait(0.3)
	await _shot("n05_journal_live")
	cm.send("dm.session_end", {})
	await _wait(0.6)
	var sid := ""
	for k in cs.campaign.get("sessions", {}):
		sid = k
	cm.send("dm.session_recap", {"session_id": sid, "text": "Družina vyrazila z Lomné do jeskyní. U vchodu je přepadla hlídka goblinů s vlkem – po krátkém boji goblini padli a Pip našel u jednoho z nich lektvar a měšec."})
	await _wait(0.6)
	await _shot("n06_journal_recap")
	# --- Postup na úroveň (všichni mají 900 XP → úroveň 2)
	cm._show_sheet("ch_elarin")
	await _wait(0.4)
	await _shot("n07_sheet_levelup_button")
	var ch: Dictionary = cs.campaign["characters"]["ch_elarin"]
	cm._close_overlay()
	LevelUpDialog.open(cm.ui, cm.db, ch, func(t, p): cm.send(t, p))
	await _wait(0.4)
	await _shot("n08_levelup_dialog_wizard")
	for c in cm.ui.get_children():
		if c is ConfirmationDialog:
			c.queue_free()
	var prep: Array = ch["prepared"].duplicate()
	prep.append("thunderwave")
	cm.send(Protocol.CHAR_LEVEL_UP, {"char_id": "ch_elarin", "changes": {"scholar": "arcana", "prepared": prep}})
	var mprep: Array = cs.campaign["characters"]["ch_mara"]["prepared"].duplicate()
	mprep.append("shield_of_faith")
	cm.send(Protocol.CHAR_LEVEL_UP, {"char_id": "ch_mara", "changes": {"prepared": mprep}})
	cm.send(Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin", "changes": {}})
	await _wait(0.6)
	print("levels: ", ["ch_elarin", "ch_mara", "ch_thorin"].map(func(k): return int(cs.campaign["characters"][k].get("level", 1))))
	# Úroveň 3 pro Maru (DM, XP 900 = úr. 3 stačí)
	var mprep3: Array = cs.campaign["characters"]["ch_mara"]["prepared"].duplicate()
	mprep3.append("hold_person")
	LevelUpDialog.open(cm.ui, cm.db, cs.campaign["characters"]["ch_mara"], func(t, p): cm.send(t, p))
	await _wait(0.4)
	await _shot("n09_levelup_dialog_cleric3")
	for c in cm.ui.get_children():
		if c is ConfirmationDialog:
			c.queue_free()
	cm.send(Protocol.CHAR_LEVEL_UP, {"char_id": "ch_mara", "changes": {"prepared": mprep3}})
	await _wait(0.5)
	cm._show_sheet("ch_mara")
	await _wait(0.4)
	await _shot("n10_sheet_mara3")
	cm._close_overlay()
	# --- Souboj: Channel Divinity a Misty Step v akčním panelu
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_mara", "ch_elarin"], "reveal_hidden": true})
	await _wait(1.5)
	for i in 8:
		if str(cs.current_id()) == "pc_ch_mara":
			break
		cm.send("dm.end_turn", {})
		await _wait(0.6)
	var cb := cm.screen as CombatScreen
	if cb != null:
		cb._refresh_side()
		await _wait(0.3)
		await _shot("n11_combat_cleric_panel")
	print("final screen: ", cm.screen_kind)
	quit(0)


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))


func _rm_tree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sd in d.get_directories():
		_rm_tree(path.path_join(sd))
	DirAccess.remove_absolute(path)
