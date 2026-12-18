# test_roll_request.gd – „Žádost o hod“: DM požádá hráče o hod se skrytým DC, hráč DC nevidí, odpoví (fyzicky
# nebo digitálně), výsledek se spočítá s bonusem postavy; volná postava se hodí hned.
extends "res://tests/test_base.gd"

var inbox: Dictionary = {}   # conn_id -> [zprávy]


func _core() -> ServerCore:
	var dir := OS.get_user_data_dir().path_join("test_rr_%d" % Time.get_ticks_usec())
	inbox = {}
	var c := ServerCore.new(dir, true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	c.log_enabled = false
	return c


func _msg(core: ServerCore, conn: int, t: String, p: Dictionary) -> void:
	core.handle(conn, {"t": t, "p": p, "id": "q"})


func _events(conn: int, type: String) -> Array:
	var out: Array = []
	for m in inbox.get(conn, []):
		if m.get("t", "") == Protocol.EVENTS:
			for e in m["p"]["events"]:
				if e.get("type", "") == type:
					out.append(e)
	return out


func _setup() -> ServerCore:
	var core := _core()
	core.connect_client(1)
	core.connect_client(2)
	_msg(core, 1, Protocol.AUTH_DEV, {"username": "dm"})
	_msg(core, 2, Protocol.AUTH_DEV, {"username": "hrac1"})
	_msg(core, 1, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(core, 2, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(core, 2, Protocol.CHAR_CLAIM, {"char_id": "ch_pip"})
	return core


func test_player_roll_with_hidden_dc() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	_msg(core, 1, "dm.request_roll", {"char_id": "ch_pip", "kind": "skill", "key": "perception", "dc": 15, "label": "Slyšíš kroky?"})
	var req_p := _events(2, Campaign.ROLL_REQUESTED)
	assert_eq(req_p.size(), 1, "hráč dostal žádost")
	assert_not_has(req_p[0]["data"]["req"], "dc", "hráč nevidí DC")
	var req_dm := _events(1, Campaign.ROLL_REQUESTED)
	assert_eq(int(req_dm[0]["data"]["req"]["dc"]), 15, "DM DC vidí")
	var uid := str(core.auth.find_user("hrac1")["id"])
	var view: Dictionary = core.view_for(camp, uid)
	assert_eq(view["campaign"]["roll_requests"].size(), 1)
	var rid: String = view["campaign"]["roll_requests"].keys()[0]
	assert_not_has(view["campaign"]["roll_requests"][rid], "dc")
	# Pip: Wis 13 (+1), expertise v Perception (+4) → +5; fyzický hod 12 → 17 ≥ 15
	_msg(core, 2, Protocol.ROLL_REQUEST_ANSWER, {"req_id": rid, "result": 12})
	var res := _events(2, Campaign.ROLL_REQUEST_RESULT)
	assert_eq(res.size(), 1)
	assert_eq(int(res[0]["data"]["total"]), 17)
	assert_not_has(res[0]["data"], "dc")
	assert_eq(_events(1, Campaign.ROLL_REQUEST_RESULT)[0]["data"]["dc"], 15)
	assert_true(bool(res[0]["data"]["success"]))
	assert_true(bool(res[0]["data"]["physical"]))
	assert_eq(camp.state["roll_requests"].size(), 0, "žádost vyřízena")
	# Druhá odpověď už neplatí
	_msg(core, 2, Protocol.ROLL_REQUEST_ANSWER, {"req_id": rid, "result": 5})
	assert_eq(_events(2, Campaign.ROLL_REQUEST_RESULT).size(), 1)


func test_private_result_keeps_success_and_dc_for_dm_only() -> void:
	var core := _setup()
	_msg(core, 1, "dm.set_setting", {"key": "publish_dc_results", "value": false})
	_msg(core, 1, "dm.request_roll", {"char_id": "ch_pip", "kind": "skill", "key": "perception", "dc": 15})
	var rid = core.get_campaign("demo").state["roll_requests"].keys()[0]
	_msg(core, 2, Protocol.ROLL_REQUEST_ANSWER, {"req_id": rid, "result": 12})
	var player: Dictionary = _events(2, Campaign.ROLL_REQUEST_RESULT)[0]["data"]
	assert_not_has(player, "dc")
	assert_not_has(player, "success")
	assert_true(_events(1, Campaign.ROLL_REQUEST_RESULT)[0]["data"]["success"])


func test_other_player_cannot_answer_and_free_character_rolls_now() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	core.connect_client(3)
	_msg(core, 3, Protocol.AUTH_DEV, {"username": "hrac2"})
	_msg(core, 3, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(core, 1, "dm.request_roll", {"char_id": "ch_pip", "kind": "save", "key": "dex", "dc": 12})
	assert_eq(_events(3, Campaign.ROLL_REQUESTED).size(), 0, "cizí hráč žádost nevidí")
	var rid: String = camp.state["roll_requests"].keys()[0]
	_msg(core, 3, Protocol.ROLL_REQUEST_ANSWER, {"req_id": rid})
	assert_eq(camp.state["roll_requests"].size(), 1, "cizí hráč nemůže odpovědět")
	# Volná postava (Thorin) – DM hodí hned digitálně
	_msg(core, 1, "dm.request_roll", {"char_id": "ch_thorin", "kind": "skill", "key": "athletics", "dc": 10})
	var res := _events(1, Campaign.ROLL_REQUEST_RESULT)
	assert_eq(res.size(), 1)
	assert_eq(str(res[0]["data"]["char_id"]), "ch_thorin")
	assert_false(bool(res[0]["data"]["physical"]))
