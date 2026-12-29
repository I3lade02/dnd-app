# test_autopilot.gd – „Zahraj za mě“: kdo na koho, odkud, čím, kdy ne, a že tah vždycky skončí.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _turn(eng: RulesEngine, st: CombatState, cid: String, tactic: String = "auto") -> Array:
	# Odehraje celý tah a vrátí použité akce.
	var out: Array = []
	for _i in 14:
		var a := Autopilot.next(eng, st, cid, tactic)
		var v := eng.validate(st, F.dm(), cid, a)
		assert_true(v["ok"], "%s: %s" % [JSON.stringify(a), v["reason"]])
		if a["type"] == "end_turn" or not v["ok"]:
			return out
		out.append(a)
		F.settle(eng, st, eng.resolve(st, cid, a))
		if Creature.is_down(st.creature(cid)):
			return out
	assert_true(false, "tah nekončí: %s" % str(out))
	return out


func _types(acts: Array) -> Array:
	return acts.map(func(a): return str(a["type"]) + (":" + str(a.get("attack_id", a.get("spell_id", ""))) if a.has("attack_id") or a.has("spell_id") else ""))


func test_walks_up_and_hits_twice() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.monster("ape", "m", [0, 5]), F.hero("h", [5, 5])], F.grid2(12, 12), ["m", "h"])
	var acts := _turn(eng, st, "m")
	assert_eq(_types(acts), ["move", "attack:fist", "attack:fist"])
	assert_eq(st.gap_ft(st.creature("m"), st.creature("h")), 5)


func test_far_target_dash() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.monster("zombie", "m", [0, 5]), F.hero("h", [20, 5])], F.grid2(24, 12), ["m", "h"])
	assert_eq(_types(_turn(eng, st, "m")), ["move", "dash", "move"])
	assert_eq(Creature.pos(st.creature("m")).x, 8, "20 stop + Dash")


func test_archer_shoots_and_keeps_distance() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.monster("scout", "m", [0, 5]), F.hero("h", [12, 5])], F.grid2(24, 12), ["m", "h"])
	assert_eq(_types(_turn(eng, st, "m")), ["attack:longbow", "attack:longbow"], "není proč chodit blíž")


func test_goblin_slips_away_before_shooting() -> void:
	# Goblin u bojovníka: rána zblízka má stejnou sílu, takže zůstane; ale když odchází, nejdřív se stáhne.
	var eng := F.engine()
	var g := F.monster("goblin_warrior", "m", [5, 5])
	g["attacks"] = g["attacks"].filter(func(a): return a["id"] == "shortbow")
	var st := F.start(eng, [g, F.hero("h", [6, 5])], F.grid2(24, 12), ["m", "h"])
	assert_eq(_types(_turn(eng, st, "m")), ["disengage", "move", "attack:shortbow"])


func test_downed_heroes_are_left_alone() -> void:
	var eng := F.engine()
	var down := F.hero("a", [6, 5], {"hp": 0})
	down["conditions"] = [{"id": "unconscious"}]
	var st := F.start(eng, [F.monster("ogre", "m", [5, 5]), down, F.hero("b", [14, 5])], F.grid2(24, 12), ["m", "a", "b"])
	for a in _turn(eng, st, "m"):
		assert_true(a.get("target_id", "") != "a", "na ležícího neútočí")


func test_tactics_pick_target() -> void:
	var eng := F.engine()
	for t in [["nearest", "a"], ["weakest", "b"], ["auto", "b"]]:
		var st := F.start(eng, [F.monster("bandit_captain", "m", [5, 5]), F.hero("a", [6, 5]), F.hero("b", [5, 8], {"hp": 3})], F.grid2(24, 12), ["m", "a", "b"])
		var first: Dictionary = _turn(eng, st, "m", t[0]).filter(func(a): return a["type"] == "attack")[0]
		assert_eq(first["target_id"], t[1], t[0])
	var st2 := F.start(eng, [F.monster("wolf", "m", [5, 5]), F.hero("a", [6, 5]), F.hero("b", [12, 5], {"hp": 3})], F.grid2(24, 12), ["m", "a", "b"])
	assert_eq(_turn(eng, st2, "m")[0]["target_id"], "a", "vlk jde po tom, kdo je vedle")
	var st3 := F.start(eng, [F.monster("ogre", "m", [5, 5]), F.hero("a", [9, 5])], F.grid2(24, 12), ["m", "a"])
	var hold := _turn(eng, st3, "m", "hold")
	assert_eq([hold.filter(func(a): return a["type"] == "move").size(), hold[0]["attack_id"]], [0, "javelin_throw"], "drží pozici, hodí oštěp")


func test_breath_on_a_crowd() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.monster("red_dragon_wyrmling", "m", [2, 5]), F.hero("a", [6, 4]), F.hero("b", [6, 5]), F.hero("c", [6, 6])], F.grid2(24, 12), ["m", "a", "b", "c"])
	var acts := _turn(eng, st, "m")
	var c: Array = acts.filter(func(a): return a["type"] == "cast")
	assert_eq(c.size(), 1, str(_types(acts)))
	assert_eq(c[0]["spell_id"], "red_dragon_wyrmling:fire_breath")
	# Do vlastních dech nemíří
	var st2 := F.start(eng, [F.monster("hell_hound", "m", [2, 5]), F.monster("goblin_warrior", "g1", [4, 4]), F.monster("goblin_warrior", "g2", [4, 5]), F.monster("goblin_warrior", "g3", [4, 6]),
		F.hero("a", [6, 5])], F.grid2(9, 12), ["m", "a", "g1", "g2", "g3"])
	F.settle(eng, st2, eng.resolve(st2, "m", Autopilot.next(eng, st2, "m")))
	assert_eq([st2.creature("g1")["hp"], st2.creature("g2")["hp"]], [st2.creature("g1")["hp_max"], st2.creature("g2")["hp_max"]])


func test_opens_doors_and_waits_behind_locked() -> void:
	var eng := F.engine()
	for s in ["closed", "locked"]:
		var walls := [[6, 0, 6, 5, "wall"], [6, 5, 6, 6, "door", s, "d1"], [6, 6, 6, 12, "wall"]]
		var st := F.start(eng, [F.monster("bandit", "m", [3, 5]), F.hero("h", [10, 5])], F.grid2(12, 12, walls), ["m", "h"])
		var acts := _types(_turn(eng, st, "m"))
		assert_eq(acts.has("door"), s == "closed", "%s: %s" % [s, str(acts)])
	var st2 := F.start(eng, [F.monster("wolf", "m", [3, 5]), F.hero("h", [10, 5])], F.grid2(12, 12, [[6, 0, 6, 5, "wall"], [6, 5, 6, 6, "door", "closed", "d1"], [6, 6, 6, 12, "wall"]]), ["m", "h"])
	assert_false(_types(_turn(eng, st2, "m")).has("door"), "vlk kliku nezmáčkne")


func test_priest_heals_and_state_is_untouched() -> void:
	var eng := F.engine()
	var hurt := F.monster("bandit_captain", "b", [3, 5])
	hurt["hp"] = 5
	var st := F.start(eng, [F.monster("priest", "m", [2, 5]), hurt, F.hero("h", [8, 5])], F.grid2(12, 12), ["m", "h", "b"])
	var before := Replay.state_hash(st)
	Autopilot.next(eng, st, "m")
	assert_eq(Replay.state_hash(st), before, "rozhodování nic nemění")
	assert_true(_types(_turn(eng, st, "m")).has("cast:healing_word"))


func test_hidden_hero_and_stunned_monster() -> void:
	var eng := F.engine()
	var h := F.hero("h", [7, 5])
	h["conditions"] = [{"id": "invisible", "source": "h"}]
	var st := F.start(eng, [F.monster("ogre", "m", [5, 5]), h], F.grid2(12, 12), ["m", "h"])
	assert_eq(_types(_turn(eng, st, "m")), ["search"])
	var o := F.monster("ogre", "m", [5, 5])
	o["conditions"] = [{"id": "stunned"}]
	var st2 := F.start(eng, [o, F.hero("h", [7, 5])], F.grid2(12, 12), ["m", "h"])
	assert_eq(Autopilot.next(eng, st2, "m"), {"type": "end_turn"})


# --- Server --------------------------------------------------------------------------------

var inbox: Dictionary = {}
var core: ServerCore


func _msg(conn: int, t: String, p: Dictionary) -> String:
	# Vrátí "" (v pořádku), nebo kód chyby.
	core.handle(conn, {"t": t, "p": p, "id": "q"})
	var got: Array = inbox.get(conn, []).filter(func(m): return m.get("t", "") in [Protocol.OK, Protocol.ERROR])
	return "" if got.is_empty() or got.back()["t"] == Protocol.OK else str(got.back()["p"]["code"])


func _fight(name: String) -> Campaign:
	inbox = {}
	core = ServerCore.new(tmp_dir(name), true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	core.log_enabled = false
	core.now_override = 1000000
	for pair in [[1, "dm"], [2, "hrac1"]]:
		core.connect_client(pair[0])
		_msg(pair[0], Protocol.AUTH_DEV, {"username": pair[1]})
		_msg(pair[0], Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	var camp := core.get_campaign("demo")
	assert_eq(_msg(2, Protocol.CHAR_CLAIM, {"char_id": "ch_thorin"}), "")
	assert_eq(_msg(1, "dm.start_combat", {"encounter_id": camp.state["encounters"].keys()[0], "character_ids": ["ch_thorin"]}), "")
	camp.dice = Dice.new(5)
	for k in ["hp", "hp_max"]:
		camp.combat.creature("pc_ch_thorin")[k] = 500      # ať vydrží celý test
	return camp


func _to_monster(camp: Campaign) -> String:
	for _i in 12:
		var cid := camp.combat.current_id()
		if str(camp.combat.creature(cid)["kind"]) != "pc":
			return cid
		_msg(1, "dm.end_turn", {})
	return ""


func _run(camp: Campaign, seconds: int) -> void:
	for _i in seconds * 4:
		core.now_override += 250
		core.tick()
		if camp.pending != null:      # hráč na výzvy odpovídá ne
			core.router.answer_pending(camp, {"choice": "no"})


func _last_combat(conn: int) -> Dictionary:
	var out := {}
	for m in inbox[conn]:
		if m.get("p", {}).get("combat") is Dictionary:
			out = m["p"]["combat"]
	return out


func test_server_plays_one_turn() -> void:
	var camp := _fight("auto_one")
	var cid := _to_monster(camp)
	var turn := camp.combat.turn_id()
	_run(camp, 10)
	assert_eq(camp.combat.turn_id(), turn, "bez pokynu se nehraje")
	assert_eq(_msg(2, "dm.autoplay", {}), "not_dm")
	assert_eq(_msg(1, "dm.autoplay", {}), "")
	assert_eq([_last_combat(1)["auto"]["playing"], _last_combat(2).has("auto")], [cid, false], "hráči o autopilotovi neví")
	_run(camp, 60)
	assert_eq(camp.combat.turn_id(), turn + 1, "jen tenhle tah")


func test_server_plays_all_and_dm_takes_over() -> void:
	var camp := _fight("auto_all")
	assert_eq(_msg(1, "dm.set_autopilot", {"all": true, "on": true}), "")
	assert_true(camp.state["settings"]["autopilot"])
	_to_monster(camp)
	_run(camp, 240)
	assert_eq(camp.combat.current_id(), "pc_ch_thorin", "na hráče se čeká")
	assert_true(camp.combat_events.any(func(e): return e["type"] == EventTypes.ATTACK_DECLARED), "někdo zaútočil")
	# Převzetí: DM sáhne na tvora → tenhle tah si dohraje sám, další už zase appka
	_msg(1, "dm.end_turn", {})
	var cid := camp.combat.current_id()
	assert_eq(_last_combat(1)["auto"]["playing"], cid)
	assert_eq(_msg(1, Protocol.ACTION_REQUEST, {"actor_id": cid, "action": {"type": "dodge"}}), "")
	var turn := camp.combat.turn_id()
	_run(camp, 30)
	assert_eq([camp.combat.turn_id(), _last_combat(1)["auto"]["held"]], [turn, true])
	_msg(1, "dm.end_turn", {})
	_run(camp, 60)
	assert_true(camp.combat.turn_id() > turn + 1)
	# Vrácení akce autopilota taky zastaví
	for _i in 8:
		if camp.combat.current_id() == "pc_ch_thorin":
			_msg(1, "dm.end_turn", {})
	_run(camp, 3)
	_msg(1, "dm.undo", {})
	assert_true(AutoDriver.wants(camp).is_empty())
	# Jeden tvor zpátky pro DM, taktika pro jiného
	var ids: Array = camp.combat.creature_ids().filter(func(x): return x != "pc_ch_thorin")
	_msg(1, "dm.set_autopilot", {"creature_ids": [ids[0]], "on": false})
	_msg(1, "dm.set_autopilot", {"creature_ids": [ids[1]], "on": true, "tactic": "weakest"})
	assert_eq([AutoDriver.tactic_of(camp, ids[0]), AutoDriver.tactic_of(camp, ids[1]), AutoDriver.tactic_of(camp, "pc_ch_thorin")], ["", "weakest", ""])


func test_server_waits_without_dm() -> void:
	var camp := _fight("auto_nodm")
	_msg(1, "dm.set_autopilot", {"all": true, "on": true})
	_to_monster(camp)
	var turn := camp.combat.turn_id()
	core.disconnect_client(1)
	_run(camp, 30)
	assert_eq(camp.combat.turn_id(), turn)


func test_reaction_is_answered_for_monster() -> void:
	var camp := _fight("auto_oa")
	_msg(1, "dm.set_autopilot", {"all": true, "on": true})
	var foe: Dictionary = camp.combat.creatures().filter(func(c): return c["kind"] != "pc" and not Creature.melee_attacks(c).is_empty())[0]
	for _i in 12:
		if camp.combat.current_id() == "pc_ch_thorin":
			break
		_msg(1, "dm.end_turn", {})
	var hero := camp.combat.creature("pc_ch_thorin")
	hero["pos"] = [5, 5]
	for o in camp.combat.creatures():
		if o["id"] != hero["id"]:
			o["pos"] = [20, 2 + camp.combat.creature_ids().find(o["id"])]
	foe["pos"] = [6, 5]
	camp.combat.invalidate_grid()
	var reach := MoveAction.reachable_cells(camp.combat, hero)
	var to := Vector2i(-1, -1)
	for x in reach:
		if camp.combat.gap_ft_at(hero, x, foe) > 5 and x.x < 5:
			to = x
	assert_true(to.x >= 0, "je kam odejít")
	assert_eq(_msg(2, Protocol.ACTION_REQUEST, {"actor_id": hero["id"], "action": {"type": "move", "to": [to.x, to.y]}}), "")
	assert_eq(camp.pending, null, "výzvu za monstrum zodpověděla appka")
	assert_true(camp.combat_events.any(func(e): return e["type"] == EventTypes.ATTACK_DECLARED and e["data"]["attacker_id"] == foe["id"]), "a zaútočila")
