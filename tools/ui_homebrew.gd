# ui_homebrew.gd – UI test s okny pro M11 (homebrew editor): monstrum, zbraň (kopie ze SRD), kouzlo, podtřída,
# JSON režim, homebrew monstrum v encounter builderu a v souboji, postup na úroveň 3 s homebrew podtřídou a karta
# postavy s ručními počitadly zdrojů.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_homebrew.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_homebrew"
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
	var csn := cm.screen as CampaignScreen
	_tab(csn, "Homebrew")
	await _wait(0.3)
	await _shot("h01_homebrew_empty")
	var hv := csn._homebrew
	# --- Monstrum
	hv._new_blank()
	hv.obj["name"] = "Mlžný vlk"
	hv.obj["type"] = "monstrosity"
	hv.obj["cr"] = "1"
	hv.obj["ac"] = 13
	hv.obj["hp"] = {"avg": 22, "dice": "4d8+4"}
	hv.obj["speed"] = {"walk": 40}
	hv.obj["abilities"] = {"str": 14, "dex": 15, "con": 12, "int": 3, "wis": 12, "cha": 6}
	hv.obj["skills"] = {"perception": 3, "stealth": 4}
	hv.obj["resistances"] = ["cold"]
	hv.obj["traits"] = [{"name": "Mlžný závoj", "text": "V mlze nebo šeru má vlk výhodu na Stealth."}]
	hv.obj["actions"] = [{"name": "Kousnutí", "kind": "melee_weapon", "to_hit": 4, "reach_ft": 5,
		"damage": [{"dice": "2d4+2", "type": "piercing"}, {"dice": "1d4", "type": "cold"}]}]
	hv._build_form()
	await _wait(0.3)
	await _shot("h02_monster_form")
	hv._save()
	await _wait(0.5)
	print("monsters: ", cs.campaign.get("homebrew", {}).get("monsters", {}).keys())
	var mid: String = cs.campaign["homebrew"]["monsters"].keys()[0]
	# --- Zbraň (kopie ze SRD)
	hv._switch_kind("weapons")
	hv._copy_srd("longsword")
	hv.obj["name"] = "Mrazivý meč"
	hv.obj["damage"]["type"] = "cold"
	hv._build_form()
	await _wait(0.3)
	await _shot("h03_weapon_copy")
	hv._save()
	await _wait(0.4)
	# --- Kouzlo
	hv._switch_kind("spells")
	hv._new_blank()
	hv.obj["name"] = "Ledový dech"
	hv.obj["level"] = 1
	hv.obj["target"] = {"mode": "area", "shape": "cone", "size_ft": 15, "origin": "self"}
	hv.obj["effects"] = [{"type": "save", "ability": "con", "on_fail": [{"type": "damage", "dice": "2d8", "damage_type": "cold"}],
		"on_success": [{"type": "damage", "dice": "2d8", "damage_type": "cold", "multiplier": 0.5}]}]
	hv.obj["upcast"] = {"dice_per_level": "1d8"}
	hv.obj["desc"] = "Kužel 15 stop, záchrana Con, 2d8 chladem (úspěch polovina)."
	hv._build_form()
	await _wait(0.3)
	await _shot("h04_spell_form")
	hv._save()
	await _wait(0.4)
	hv.json_mode = true
	hv._build_form()
	await _wait(0.2)
	await _shot("h05_spell_json")
	hv.json_mode = false
	# --- Podtřída
	hv._switch_kind("subclasses")
	hv._new_blank()
	hv.obj["name"] = "Strážce brodu"
	hv.obj["class"] = "fighter"
	hv.obj["description"] = "Bojovník, který drží průchod a chrání slabší."
	hv.obj["features"] = [{"level": 3, "name": "Neprojdeš", "text": "Když zasáhneš tvora příležitostným útokem, jeho rychlost klesne na 0 do konce tahu."},
		{"level": 3, "name": "Hradba", "text": "Reakcí utratíš bod Hradby: spojenec do 5 stop dostane +2 AC proti jednomu útoku."}]
	hv.obj["resources"] = [{"name": "Hradba", "max": "pb", "recharge": "short"}]
	hv._build_form()
	await _wait(0.3)
	await _shot("h06_subclass_form")
	hv._save()
	await _wait(0.4)
	print("homebrew: ", cs.campaign["homebrew"].keys().map(func(k): return "%s=%d" % [k, cs.campaign["homebrew"][k].size()]))
	# --- Encounter builder s homebrew monstrem
	cm._show_encounter_editor("")
	await _wait(0.5)
	var ee := cm.screen as EncounterEditor
	ee.place(mid, Vector2i(14, 7))
	ee.place(mid, Vector2i(15, 9))
	ee.place("goblin_warrior", Vector2i(16, 8))
	ee.filter_e.text = "vlk"
	ee._refresh_left()
	await _wait(0.3)
	await _shot("h07_encounter_homebrew")
	ee.name_e.text = "Mlžní vlci"
	ee.en["name"] = "Mlžní vlci"
	ee.save_encounter.emit(ee.en.duplicate(true))
	await _wait(0.5)
	var eid := ""
	for k in cs.campaign.get("encounters", {}):
		if str(cs.campaign["encounters"][k].get("name", "")) == "Mlžní vlci":
			eid = k
	ee.dirty = false
	ee._on_close()
	await _wait(0.5)
	# --- Postup na úroveň 3 s homebrew podtřídou
	cm.send("dm.award_xp", {"amount": 900, "char_ids": ["ch_thorin"]})
	await _wait(0.3)
	cm.send(Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin", "changes": {}})
	await _wait(0.4)
	LevelUpDialog.open(cm.ui, cm.db, cs.campaign["characters"]["ch_thorin"], func(t, p): cm.send(t, p))
	await _wait(0.3)
	var dlg: ConfirmationDialog = _find(cm.ui, func(n): return n is ConfirmationDialog)
	var sob: OptionButton = _find(dlg, func(n): return n is OptionButton and n.item_count > 1 and str(n.get_item_text(0)).ends_with("(SRD)"))
	sob.select(1)
	sob.item_selected.emit(1)
	await _wait(0.3)
	await _shot("h08_levelup_subclass")
	dlg.get_ok_button().pressed.emit()
	await _wait(0.6)
	print("thorin: level ", cs.campaign["characters"]["ch_thorin"].get("level"), " subclass ", cs.campaign["characters"]["ch_thorin"].get("subclass"))
	# --- Karta postavy s počitadly
	cm._show_sheet("ch_thorin")
	await _wait(0.4)
	var sh: CharacterSheet = cm.overlay
	var minus: Button = _find(sh, func(n): return n is Button and n.text == "–" and not n.disabled and n.tooltip_text == "Utratit 1", true)
	minus.pressed.emit()
	await _wait(0.6)
	await _shot("h09_sheet_subclass_resources")
	cm._close_overlay()
	# --- Souboj s homebrew monstrem
	cm.send("dm.start_combat", {"encounter_id": eid, "character_ids": ["ch_thorin", "ch_pip", "ch_mara", "ch_elarin"], "reveal_hidden": true})
	await _wait(2.0)
	await _shot("h10_combat_homebrew")
	print("combat creatures: ", cs.combat.get("creatures", {}).values().map(func(c): return str(c.get("name", ""))))
	quit(0)


func _find(n: Node, pred: Callable, last: bool = false) -> Node:
	var found: Node = null
	for c in n.get_children():
		if pred.call(c):
			if not last:
				return c
			found = c
		var r := _find(c, pred, last)
		if r != null:
			if not last:
				return r
			found = r
	return found


func _tab(csn: CampaignScreen, title: String) -> void:
	for i in csn.tabs.get_tab_count():
		if csn.tabs.get_tab_control(i).name == title:
			csn.tabs.current_tab = i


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
