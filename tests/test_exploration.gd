# test_exploration.gd – režim průzkumu: start s tokeny na spawn bodech, volný pohyb (jen odkrytými buňkami,
# ne přes zavřené dveře), zámek pohybu, dveře u hráče, skryté NPC, handouty (všem / jednomu), režim stolu
# a přenos pozic do souboje a zpět.
extends "res://tests/test_base.gd"

var inbox: Dictionary = {}


func _core() -> ServerCore:
	var dir := OS.get_user_data_dir().path_join("test_ex_%d" % Time.get_ticks_usec())
	inbox = {}
	var c := ServerCore.new(dir, true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	c.log_enabled = false
	return c


func _msg(core: ServerCore, conn: int, t: String, p: Dictionary) -> void:
	core.handle(conn, {"t": t, "p": p, "id": "q"})


func _last(conn: int) -> Dictionary:
	var l: Array = inbox.get(conn, [])
	return l[l.size() - 1] if l.size() > 0 else {}


func _last_of(conn: int, t: String) -> Dictionary:
	var l: Array = inbox.get(conn, [])
	for i in range(l.size() - 1, -1, -1):
		if l[i].get("t", "") == t:
			return l[i]
	return {}


func _setup() -> ServerCore:
	var core := _core()
	for i in 3:
		core.connect_client(i + 1)
	_msg(core, 1, Protocol.AUTH_DEV, {"username": "dm"})
	_msg(core, 2, Protocol.AUTH_DEV, {"username": "hrac1"})
	_msg(core, 3, Protocol.AUTH_DEV, {"username": "hrac2"})
	for i in 3:
		_msg(core, i + 1, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(core, 2, Protocol.CHAR_CLAIM, {"char_id": "ch_pip"})
	_msg(core, 3, Protocol.CHAR_CLAIM, {"char_id": "ch_thorin"})
	_msg(core, 1, "dm.explore_start", {"map_id": "map_cave1"})
	return core


func test_start_places_tokens_on_spawns() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	var toks: Dictionary = camp.state["explore"]["tokens"]
	assert_eq(toks.size(), 2)
	assert_has(toks, "pc_ch_pip")
	var p: Array = toks["pc_ch_pip"]["pos"]
	assert_true([[1, 7], [1, 8], [2, 7], [2, 8]].has([int(p[0]), int(p[1])]), "na spawnu")
	var v: Dictionary = _last_of(2, Protocol.STATE_PATCH)["p"]
	assert_eq(v["explore"]["map_id"], "map_cave1")
	assert_has(v["explore"]["grid"], "fog_mask", "hráč má mřížku s mlhou")


func test_player_moves_only_through_revealed_cells() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	_msg(core, 2, Protocol.EXPLORE_MOVE, {"token_id": "pc_ch_pip", "to": [10, 8]})
	assert_eq(camp.state["explore"]["tokens"]["pc_ch_pip"]["pos"], [10, 8])
	# Za dveřmi (18,4) je mlha a dveře jsou zavřené
	_msg(core, 2, Protocol.EXPLORE_MOVE, {"token_id": "pc_ch_pip", "to": [19, 3]})
	assert_eq(_last(2).get("t", ""), Protocol.ERROR)
	assert_eq(camp.state["explore"]["tokens"]["pc_ch_pip"]["pos"], [10, 8])
	# Cizí token hráč neovládá
	_msg(core, 2, Protocol.EXPLORE_MOVE, {"token_id": "pc_ch_thorin", "to": [5, 8]})
	assert_eq(_last(2)["p"]["code"], "cannot_move")
	# DM smí kamkoli průchozí (i do mlhy), ale ne přes zavřené dveře
	_msg(core, 1, Protocol.EXPLORE_MOVE, {"token_id": "pc_ch_thorin", "to": [19, 3]})
	assert_eq(_last(1)["p"]["code"], "cannot_move")
	_msg(core, 1, "dm.door", {"door_id": "door1", "open": true})
	_msg(core, 1, Protocol.EXPLORE_MOVE, {"token_id": "pc_ch_thorin", "to": [19, 3]})
	assert_eq(camp.state["explore"]["tokens"]["pc_ch_thorin"]["pos"], [19, 3])


func test_lock_movement_and_player_door() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	_msg(core, 1, "dm.set_setting", {"key": "lock_player_movement", "value": true})
	_msg(core, 2, Protocol.EXPLORE_MOVE, {"token_id": "pc_ch_pip", "to": [10, 8]})
	assert_eq(_last(2)["p"]["code"], "cannot_move")
	_msg(core, 1, "dm.set_setting", {"key": "lock_player_movement", "value": false})
	_msg(core, 2, Protocol.EXPLORE_DOOR, {"door_id": "door1", "open": true})
	assert_eq(_last(2)["p"]["code"], "too_far")
	_msg(core, 2, Protocol.EXPLORE_MOVE, {"token_id": "pc_ch_pip", "to": [16, 4]})
	_msg(core, 2, Protocol.EXPLORE_DOOR, {"door_id": "door1", "open": true})
	assert_eq(_last(2)["t"], Protocol.OK)
	var door: Dictionary = camp.state["maps"]["map_cave1"]["layers"]["objects"][0]
	assert_eq(door["state"], "open")


func test_hidden_npc_and_fogged_tokens_not_sent() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	_msg(core, 1, "dm.explore_token", {"name": "Zvěd", "cell": [8, 8], "hidden": true})
	_msg(core, 1, "dm.explore_token", {"name": "Kupec", "cell": [9, 8], "hidden": false})
	_msg(core, 1, "dm.explore_token", {"name": "Stín", "cell": [20, 3], "hidden": false})
	var uid := str(core.auth.find_user("hrac1")["id"])
	var v: Dictionary = core.view_for(camp, uid)
	var names: Array = []
	for tid in v["explore"]["tokens"]:
		names.append(v["explore"]["tokens"][tid]["name"])
	assert_true(names.has("Kupec"))
	assert_false(names.has("Zvěd"), "skryté NPC hráč nevidí")
	assert_false(names.has("Stín"), "token v mlze hráč nevidí")
	var vd: Dictionary = core.view_for(camp, str(core.auth.find_user("dm")["id"]))
	assert_eq(vd["explore"]["tokens"].size(), 5)


func test_handouts_to_all_and_whisper() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	var u1 := str(core.auth.find_user("hrac1")["id"])
	var u2 := str(core.auth.find_user("hrac2")["id"])
	_msg(core, 1, "dm.send_handout", {"title": "Dopis", "text": "Sejdeme se u mlýna.", "to": ""})
	_msg(core, 1, "dm.send_handout", {"title": "Tajemství", "text": "Vidíš stopy krve.", "to": u1})
	assert_eq(core.view_for(camp, u1)["campaign"]["handouts"].size(), 2)
	assert_eq(core.view_for(camp, u2)["campaign"]["handouts"].size(), 1, "šeptaný handout jen adresátovi")
	var got_secret := false
	for m in inbox.get(3, []):
		if m.get("t", "") == Protocol.EVENTS:
			for e in m["p"]["events"]:
				if e["type"] == Exploration.HANDOUT_SENT and e["data"]["handout"]["title"] == "Tajemství":
					got_secret = true
	assert_false(got_secret)


func test_table_view_sees_like_player() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	_msg(core, 1, "dm.explore_token", {"name": "Zvěd", "cell": [8, 8], "hidden": true})
	core.connect_client(4)
	_msg(core, 4, Protocol.AUTH_DEV, {"username": "dm"})
	_msg(core, 4, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0, "view": "table"})
	var snap: Dictionary = _last_of(4, Protocol.CAMPAIGN_SNAPSHOT)["p"]
	assert_false(bool(snap["you"]["is_dm"]))
	assert_eq(snap["explore"]["tokens"].size(), 2, "stůl nevidí skryté NPC")
	assert_has(snap["explore"]["grid"], "fog_mask")
	assert_true(camp.is_dm(str(core.auth.find_user("dm")["id"])))


func test_combat_uses_explore_positions_and_returns_them() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	_msg(core, 2, Protocol.EXPLORE_MOVE, {"token_id": "pc_ch_pip", "to": [6, 9]})
	_msg(core, 1, "dm.start_combat", {"encounter_id": "enc_goblins"})
	assert_true(camp.combat.is_active())
	assert_eq(camp.combat.creature("pc_ch_pip")["pos"], [6, 9])
	_msg(core, 2, Protocol.EXPLORE_MOVE, {"token_id": "pc_ch_pip", "to": [7, 9]})
	assert_eq(_last(2)["p"]["message"], "Probíhá souboj.")
	camp.combat.creature("pc_ch_pip")["pos"] = [7, 10]
	_msg(core, 1, "dm.end_combat", {})
	assert_false(camp.combat.is_active())
	assert_eq(camp.state["explore"]["tokens"]["pc_ch_pip"]["pos"], [7, 10])
