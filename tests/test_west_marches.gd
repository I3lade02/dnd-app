# test_west_marches.gd – M10: plánovač (dostupnost, vhodné termíny, potvrzení jen DM), nástěnka (návrhy hráčů,
# zájemci, neveřejné pověsti, poznámka DM), downtime (soukromé žádosti, vyřízení mění postavu), mapa světa
# (validace, co vidí hráč) a návrat do bezpečí na konci sezení.
extends "res://tests/test_base.gd"

var inbox: Dictionary = {}


func _core() -> ServerCore:
	var dir := OS.get_user_data_dir().path_join("test_wm_%d" % Time.get_ticks_usec())
	inbox = {}
	var c := ServerCore.new(dir, true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	c.log_enabled = false
	return c


func _msg(core: ServerCore, conn: int, t: String, p: Dictionary) -> Dictionary:
	core.handle(conn, {"t": t, "p": p, "id": "q"})
	var l: Array = inbox.get(conn, [])
	for i in range(l.size() - 1, -1, -1):
		if l[i].get("t", "") == Protocol.OK or l[i].get("t", "") == Protocol.ERROR:
			return l[i]
	return {}


func _view(conn: int) -> Dictionary:
	var l: Array = inbox.get(conn, [])
	for i in range(l.size() - 1, -1, -1):
		if l[i].get("t", "") == Protocol.STATE_PATCH and l[i]["p"].has("campaign"):
			return l[i]["p"]["campaign"]
	return {}


func _events(conn: int, type: String) -> Array:
	var out: Array = []
	for m in inbox.get(conn, []):
		if m.get("t", "") == Protocol.EVENTS:
			for e in m["p"].get("events", []):
				if e.get("type", "") == type:
					out.append(e)
	return out


func _setup() -> ServerCore:
	var core := _core()
	for i in 4:
		core.connect_client(i + 1)
	_msg(core, 1, Protocol.AUTH_DEV, {"username": "dm"})
	_msg(core, 2, Protocol.AUTH_DEV, {"username": "hrac1"})
	_msg(core, 3, Protocol.AUTH_DEV, {"username": "hrac2"})
	_msg(core, 4, Protocol.AUTH_DEV, {"username": "hrac3"})
	for i in 4:
		_msg(core, i + 1, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(core, 2, Protocol.CHAR_CLAIM, {"char_id": "ch_pip"})
	_msg(core, 3, Protocol.CHAR_CLAIM, {"char_id": "ch_thorin"})
	return core


func test_scheduler_good_dates_and_plan() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	assert_eq(_msg(core, 2, "wm.availability", {"date": "2026-13-01", "value": "yes"})["t"], Protocol.ERROR, "neplatné datum")
	_msg(core, 1, "wm.availability", {"date": "2026-12-20", "value": "yes"})
	_msg(core, 2, "wm.availability", {"date": "2026-12-20", "value": "yes"})
	_msg(core, 3, "wm.availability", {"date": "2026-12-20", "value": "maybe"})
	assert_eq(WestMarches.good_dates(camp.state).size(), 0, "jen 1 hráč jistě")
	_msg(core, 4, "wm.availability", {"date": "2026-12-20", "value": "yes"})
	var gd := WestMarches.good_dates(camp.state)
	assert_eq(gd.size(), 1)
	assert_eq(int(gd[0]["players"]), 2)
	assert_eq(int(gd[0]["maybe"]), 1)
	_msg(core, 1, "wm.schedule_setting", {"min_players": 3})
	assert_eq(WestMarches.good_dates(camp.state).size(), 0)
	assert_eq(_msg(core, 2, "wm.plan", {"date": "2026-12-20"})["t"], Protocol.ERROR, "potvrzuje jen DM")
	assert_eq(_msg(core, 1, "wm.plan", {"date": "2026-12-20", "time": "18:00", "note": "U Vojty"})["t"], Protocol.OK)
	assert_eq(_view(3)["schedule"]["planned"].size(), 1, "hráč vidí potvrzený termín")
	_msg(core, 2, "wm.availability", {"date": "2026-12-20", "value": ""})
	assert_false(camp.state["schedule"]["avail"][camp.state["members"].keys().filter(func(u): return camp.state["members"][u]["name"] == "hrac1")[0]].has("2026-12-20"))


func test_board_proposals_rumors_and_interest() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	assert_eq(_msg(core, 2, "wm.board_post", {"kind": "rumor", "title": "x"})["t"], Protocol.ERROR, "pověsti jen DM")
	assert_eq(_msg(core, 2, "wm.board_post", {"kind": "proposal", "title": "Stará věž", "text": "Prý tam je poklad."})["t"], Protocol.OK)
	var pid := ""
	for k in camp.state["board"]:
		pid = k
	assert_eq(camp.state["board"][pid]["interested"].size(), 1, "autor má zájem")
	_msg(core, 3, "wm.board_interest", {"post_id": pid, "on": true})
	assert_eq(camp.state["board"][pid]["interested"].size(), 2)
	assert_eq(_msg(core, 3, "wm.board_delete", {"post_id": pid})["t"], Protocol.ERROR, "cizí příspěvek")
	_msg(core, 1, "wm.board_post", {"kind": "rumor", "title": "Vlci v lese", "text": "…", "public": false, "dm_note": "Jsou to vlkodlaci"})
	var rid := ""
	for k in camp.state["board"]:
		if camp.state["board"][k]["kind"] == "rumor":
			rid = k
	assert_false(_view(2)["board"].has(rid), "nezveřejněná pověst")
	assert_eq(_events(2, WestMarches.BOARD_POSTED).size(), 1, "hráč dostal jen návrh")
	_msg(core, 1, "wm.board_update", {"post_id": rid, "public": true})
	assert_true(_view(2)["board"].has(rid))
	assert_false(_view(2)["board"][rid].has("dm_note"))
	assert_true(_view(1)["board"][rid].has("dm_note"))
	assert_eq(_msg(core, 2, "wm.board_update", {"post_id": pid, "status": "closed"})["t"], Protocol.OK, "autor uzavře")
	assert_eq(_msg(core, 3, "wm.board_interest", {"post_id": pid, "on": false})["t"], Protocol.ERROR, "uzavřený")


func test_downtime_private_and_resolution_changes_character() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	assert_eq(_msg(core, 2, "wm.downtime_request", {"char_id": "ch_thorin", "kind": "buy", "text": "x"})["t"], Protocol.ERROR, "cizí postava")
	assert_eq(_msg(core, 2, "wm.downtime_request", {"char_id": "ch_pip", "kind": "buy", "text": "Koupit lano a lektvar."})["t"], Protocol.OK)
	var req := ""
	for k in camp.state["downtime"]:
		req = k
	assert_true(_view(2)["downtime"].has(req))
	assert_false(_view(3)["downtime"].has(req), "jiný hráč žádost nevidí")
	assert_eq(_events(3, WestMarches.DT_REQUESTED).size(), 0)
	var gold0 := int(camp.state["characters"]["ch_pip"].get("gold", 0))
	assert_eq(_msg(core, 2, "wm.downtime_resolve", {"req_id": req})["t"], Protocol.ERROR, "vyřizuje DM")
	var r := _msg(core, 1, "wm.downtime_resolve", {"req_id": req, "response": "Hotovo, obchodník ti dal slevu.", "gold": -40,
		"item": "potion_of_healing", "qty": 1, "xp": 10})
	assert_eq(r["t"], Protocol.OK, str(r))
	var pip: Dictionary = camp.state["characters"]["ch_pip"]
	assert_eq(int(pip["gold"]), maxi(0, gold0 - 40))
	assert_true(pip["inventory"].any(func(it): return it["item"] == "potion_of_healing"))
	assert_eq(str(_view(2)["downtime"][req]["status"]), "done")
	assert_eq(_msg(core, 1, "wm.downtime_resolve", {"req_id": req})["t"], Protocol.ERROR, "už vyřízeno")


func test_world_map_validation_and_player_view() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	assert_true(_view(2)["world"].is_empty(), "zatím bez mapy světa")
	var w := WestMarches.default_world(42, 20, 12)
	w["pins"] = {"pin_a": {"name": "Lomná", "kind": "town", "cell": [5, 5], "wiki_id": "loc_lomna", "revealed": true, "safe": true},
		"pin_b": {"name": "Věž", "kind": "ruin", "cell": [15, 8], "wiki_id": "sec_x", "revealed": false, "dm_note": "past"}}
	var bad := w.duplicate(true)
	bad["pins"]["pin_c"] = {"name": "Mimo", "cell": [30, 1]}
	assert_eq(_msg(core, 1, "wm.world_save", {"world": bad})["t"], Protocol.ERROR)
	assert_eq(_msg(core, 2, "wm.world_save", {"world": w})["t"], Protocol.ERROR, "jen DM")
	assert_eq(_msg(core, 1, "wm.world_save", {"world": w})["t"], Protocol.OK)
	var pv: Dictionary = _view(2)["world"]
	assert_eq(pv["pins"].size(), 1, "jen odkrytý pin")
	assert_eq(str(pv["terrain"][5][5]) != "?", true, "terén u odkrytého pinu")
	assert_eq(str(pv["terrain"][0][19]), "?", "vzdálený terén neznámý")
	assert_eq(str(pv["pins"]["pin_a"]["wiki_id"]), "loc_lomna", "známý záznam wiki")
	_msg(core, 1, "wm.pin_reveal", {"pin_id": "pin_b", "revealed": true})
	pv = _view(2)["world"]
	assert_eq(pv["pins"].size(), 2)
	assert_false(pv["pins"]["pin_b"].has("dm_note"))
	assert_false(pv["pins"]["pin_b"].has("wiki_id"), "neznámý záznam wiki se nepošle")
	assert_true(_view(1)["world"]["pins"]["pin_b"].has("dm_note"))


func test_session_end_marks_safety() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	_msg(core, 1, "dm.session_start", {"goal": "Věž"})
	var r := _msg(core, 1, "dm.session_end", {"safety": {"ch_pip": {"safe": false, "where": "ve Staré věži"}}})
	assert_eq(r["t"], Protocol.OK, str(r))
	assert_false(bool(camp.state["characters"]["ch_pip"]["safety"]["safe"]))
	assert_eq(str(_view(3)["characters"]["ch_pip"]["safety"]["where"]), "ve Staré věži", "ostatní vidí, kde zůstal")
	assert_true(bool(camp.state["characters"]["ch_thorin"].get("safety", {"safe": true})["safe"]))
	var sess: Dictionary = camp.state["sessions"].values()[0]
	assert_eq(sess["auto_summary"]["unsafe"].size(), 1, "shrnutí sezení zná, kdo zůstal venku")
	assert_true(SessionLog.summary_text(sess, camp.state["characters"]).contains("Mimo bezpečí zůstává: Pip (ve Staré věži)"))
	_msg(core, 1, "wm.safety", {"char_id": "ch_pip", "safe": true})
	assert_true(bool(camp.state["characters"]["ch_pip"]["safety"]["safe"]))


func test_world_image_visibility_and_persistence() -> void:
	var core := _setup()
	var dm := str(core.user_of(1)["id"])
	var player := str(core.user_of(2)["id"])
	var w := WestMarches.default_world(42, 16, 10)
	w["pins"] = {"town": {"cell": [2, 2], "name": "Lomná", "revealed": false, "dm_note": "tajemství"},
		"tower": {"cell": [14, 8], "name": "Věž", "revealed": false}}
	w["background"] = "chyba"
	assert_eq(_msg(core, 1, "wm.world_save", {"world": w})["p"]["code"], "bad_world")
	w["background"] = {"asset_id": "0".repeat(64)}
	assert_eq(_msg(core, 1, "wm.world_save", {"world": w})["p"]["code"], "no_asset")
	var bytes := Image.create(64, 32, false, Image.FORMAT_RGB8).save_png_to_buffer()
	var id: String = core.assets.store(bytes, "image/png", dm, "demo")["asset_id"]
	w["background"] = {"asset_id": id, "width_px": 999, "mime": "image/jpeg", "note": "tajemství"}
	assert_eq(_msg(core, 2, "wm.world_save", {"world": w})["t"], Protocol.ERROR)
	assert_eq(_msg(core, 1, "wm.world_save", {"world": w})["t"], Protocol.OK)
	var expected := {"asset_id": id, "mime": "image/png", "width_px": 64, "height_px": 32}
	assert_eq(_view(1)["world"]["background"], expected)
	assert_true(core.asset_allowed(dm, id))
	assert_false(core.asset_allowed(player, id))
	assert_not_has(_view(2)["world"], "background")
	assert_not_has(_events(2, WestMarches.WORLD_SAVED).back()["data"]["world"], "background")
	_msg(core, 1, "wm.pin_reveal", {"pin_id": "town", "revealed": true})
	var view: Dictionary = _view(2)["world"]
	assert_eq(view["background"], expected)
	assert_true(core.asset_allowed(player, id))
	assert_not_has(view["pins"], "tower")
	assert_not_has(view["pins"]["town"], "dm_note")
	assert_eq(view["terrain"][8][14], "?")
	assert_ne(view["terrain"][2][2], "?")
	var restored := ServerCore.new(core.data_dir, true)
	assert_true(restored.asset_allowed(player, id))
	assert_eq(restored.get_campaign("demo").state["world"]["background"]["asset_id"], id)
	_msg(core, 1, "wm.pin_reveal", {"pin_id": "town", "revealed": false})
	assert_false(core.asset_allowed(player, id))
	assert_not_has(_view(2)["world"], "background")
	w.erase("background")
	_msg(core, 1, "wm.world_save", {"world": w})
	assert_not_has(_view(1)["world"], "background")
	assert_eq(_view(1)["world"]["terrain"], w["terrain"])
	assert_eq(_view(1)["world"]["pins"].size(), 2)


func test_world_image_aspect_ratio_and_pin_picking() -> void:
	var w := WestMarches.default_world(42, 20, 10)
	var map := WorldMap.new()
	map.size = Vector2(940, 630)
	map.world = w
	assert_eq(map.cell_size, Vector2.ONE * WorldMap.CELL)
	for dims in [Vector2i(640, 480), Vector2i(500, 1400), Vector2i(2048, 512)]:
		w["background"] = {"width_px": dims.x, "height_px": dims.y}
		map.world = w
		map.center()
		var extent := map.cell_rect(Vector2i(19, 9)).end - map.cam
		assert_true(is_equal_approx(extent.aspect(), Vector2(dims).aspect()))
		assert_true(extent.x <= map.size.x and extent.y <= map.size.y)
		for c in [Vector2i.ZERO, Vector2i(7, 5), Vector2i(19, 9)]:
			var p := map.cell_rect(c).get_center()
			map._zoom_at(p, 1.15)
			assert_eq(map.to_cell(p), c, "pin i po přiblížení")
	map.free()
