# ui_marches.gd – UI test s okny pro M10 (West Marches): mapa světa (DM editor, piny), plánovač (dostupnost DM
# a hráčů, vhodný termín, potvrzení), nástěnka (pověsti, návrh výpravy, zájemci, downtime a jeho vyřízení),
# konec sezení s návratem do bezpečí, deník „Co družina ví“ a pohled hráče na totéž.
# Hráči jsou další lokální spojení na tentýž vestavěný server.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_marches.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_marches"
var cm
var players: Array = []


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
	# Hráči: další spojení na vestavěný server
	for u in [["hrac1", "ch_pip"], ["hrac2", "ch_thorin"], ["hrac3", "ch_elarin"]]:
		var lc := LoopbackClient.new(cm.local_core)
		lc.connect_to()
		lc.request(Protocol.AUTH_DEV, {"username": u[0]})
		lc.request(Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
		lc.request(Protocol.CHAR_CLAIM, {"char_id": u[1]})
		players.append(lc)
	await _wait(0.6)
	var csn := cm.screen as CampaignScreen
	# --- Mapa světa (DM)
	_tab(csn, "Svět")
	await _wait(0.3)
	await _shot("m01_world_empty_dm")
	var wv := csn._world
	wv.w = WestMarches.default_world(1234, 40, 26)
	wv.w["pins"] = {
		"pin_lomna": {"id": "pin_lomna", "name": "Lomná", "kind": "town", "cell": [8, 13], "wiki_id": "loc_lomna", "revealed": true, "safe": true, "dm_note": ""},
		"pin_tabor": {"id": "pin_tabor", "name": "Tábor u brodu", "kind": "camp", "cell": [15, 10], "wiki_id": "", "revealed": true, "safe": true, "dm_note": ""},
		"pin_doupe": {"id": "pin_doupe", "name": "Goblinní doupě", "kind": "dungeon", "cell": [20, 15], "wiki_id": "", "revealed": true, "safe": false, "dm_note": "Vchod za vodopádem"},
		"pin_vez": {"id": "pin_vez", "name": "Stará strážní věž", "kind": "ruin", "cell": [30, 8], "wiki_id": "", "revealed": false, "safe": false, "dm_note": "Nekromant"},
	}
	wv.dirty = true
	wv.map._centered = false
	wv.refresh()
	wv.map.center()
	wv.tool = "paint"
	wv.terrain = "r"
	for x in range(9, 20):
		wv._paint(Vector2i(x, 13 if x < 15 else 14))
	wv.map.selected_pin = "pin_vez"
	wv.tool = "select"
	wv._refresh_side()
	await _wait(0.3)
	await _shot("m02_world_dm_editor")
	wv.send.emit("wm.world_save", {"world": wv.w})
	wv.dirty = false
	await _wait(0.4)
	print("world pins: ", cs.campaign.get("world", {}).get("pins", {}).size())
	# --- Plánovač
	var today := Time.get_date_dict_from_system()
	var base := Time.get_unix_time_from_datetime_dict({"year": today["year"], "month": today["month"], "day": today["day"], "hour": 12})
	var d1 := ScheduleView.date_str(base + 2 * 86400)
	var d2 := ScheduleView.date_str(base + 5 * 86400)
	var d3 := ScheduleView.date_str(base + 9 * 86400)
	for d in [d1, d2, d3]:
		cm.send("wm.availability", {"date": d, "value": "yes"})
	players[0].request("wm.availability", {"date": d1, "value": "yes"})
	players[0].request("wm.availability", {"date": d2, "value": "yes"})
	players[1].request("wm.availability", {"date": d2, "value": "yes"})
	players[1].request("wm.availability", {"date": d3, "value": "maybe"})
	players[2].request("wm.availability", {"date": d2, "value": "maybe"})
	players[2].request("wm.availability", {"date": d3, "value": "yes"})
	players[0].request("wm.availability", {"date": d3, "value": "yes"})
	await _wait(0.5)
	_tab(csn, "Termíny")
	await _wait(0.3)
	print("good dates: ", WestMarches.good_dates(cs.campaign))
	await _shot("m03_schedule_dm")
	cm.send("wm.plan", {"date": d2, "time": "18:00", "note": "u Vojty, vezměte kostky"})
	await _wait(0.4)
	await _shot("m04_schedule_planned")
	# --- Nástěnka
	cm.send("wm.board_post", {"kind": "rumor", "title": "Světla ve Staré věži", "text": "Pastevci prý v noci vidí ve věži modrá světla.", "public": true, "reward": "50 zl od starosty"})
	cm.send("wm.board_post", {"kind": "rumor", "title": "Ztracená karavana", "text": "Karavana z jihu nedorazila.", "public": false, "dm_note": "Přepadli ji gnollové"})
	players[0].request("wm.board_post", {"kind": "proposal", "title": "Goblinní doupě", "text": "Dodělat doupě – minule jsme utekli. Kdo jde?"})
	await _wait(0.4)
	var pid := ""
	for k in cs.campaign.get("board", {}):
		if str(cs.campaign["board"][k].get("kind", "")) == "proposal":
			pid = k
	players[1].request("wm.board_interest", {"post_id": pid, "on": true})
	players[0].request("wm.downtime_request", {"char_id": "ch_pip", "kind": "buy", "text": "Koupit lano (50 stop) a lektvar léčení."})
	players[1].request("wm.downtime_request", {"char_id": "ch_thorin", "kind": "train", "text": "Trénink s městskou stráží, chci se naučit lépe krýt štítem."})
	await _wait(0.5)
	_tab(csn, "Nástěnka")
	await _wait(0.3)
	await _shot("m05_board_dm")
	var req := ""
	for k in cs.campaign.get("downtime", {}):
		if str(cs.campaign["downtime"][k].get("char_id", "")) == "ch_pip":
			req = k
	cm.send("wm.downtime_resolve", {"req_id": req, "response": "Obchodník Hrubec ti prodal lano a lektvar, dal ti slevu.", "gold": -45, "item": "potion_of_healing", "qty": 1})
	await _wait(0.4)
	var hidden := ""
	for k in cs.campaign.get("board", {}):
		if not bool(cs.campaign["board"][k].get("public", true)):
			hidden = k
	cm.send("wm.board_update", {"post_id": hidden, "public": true})    # pověst jako odměna: zveřejnit
	await _wait(0.3)
	# --- Sezení a návrat do bezpečí
	cm.send("dm.session_start", {"goal": "Goblinní doupě", "character_ids": ["ch_pip", "ch_thorin", "ch_elarin"]})
	await _wait(0.4)
	_tab(csn, "Deník")
	await _wait(0.3)
	csn._journal._end_dialog(cs.campaign["sessions"][cs.campaign["active_session"]], cs.campaign["characters"])
	await _wait(0.3)
	var dlg: ConfirmationDialog = null
	for c in csn._journal.get_children():
		if c is ConfirmationDialog:
			dlg = c
	var hb: HBoxContainer = dlg.get_child(0).get_child(2)    # druhá postava
	(hb.get_child(0) as CheckBox).button_pressed = false
	(hb.get_child(1) as LineEdit).text = "v goblinním doupěti (spoutaný)"
	await _wait(0.2)
	await _shot("m06_session_end_safety")
	dlg.get_ok_button().pressed.emit()
	await _wait(0.6)
	await _shot("m07_journal_known")
	_tab(csn, "Postavy")
	await _wait(0.3)
	await _shot("m08_chars_safety")
	print("safety: ", cs.campaign["characters"]["ch_thorin"].get("safety", {}))
	# --- Pohled hráče (hrac1)
	cm.conn.close()
	cm.cs.reset_campaign()
	cm.user = {}
	cm.dev_user = "hrac1"
	cm.auto_open = "demo"
	cm.start_local()
	await _wait(1.0)
	csn = cm.screen as CampaignScreen
	csn.log_panel.rebuild()
	print("player: ", cs.user_id(), " is_dm ", cs.is_dm(), " board ", cs.campaign.get("board", {}).size(), " downtime ", cs.campaign.get("downtime", {}).size())
	_tab(csn, "Nástěnka")
	await _wait(0.3)
	await _shot("m09_board_player")
	_tab(csn, "Termíny")
	await _wait(0.3)
	await _shot("m10_schedule_player")
	_tab(csn, "Svět")
	await _wait(0.4)
	csn._world.map.selected_pin = "pin_lomna"
	csn._world._refresh_side()
	await _wait(0.2)
	await _shot("m11_world_player")
	_tab(csn, "Deník")
	await _wait(0.3)
	await _shot("m12_journal_player")
	quit(0)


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
