# test_player_features.gd – schopnosti hráčů, které dřív dopočítával DM: Hex a Bestow Curse s volbou, přeskok Chromatic Orb, Tactical Mind,
# Primal Knowledge, vrácení úderu (Deflect Attacks), Cutting Words na zranění, Antitoxin, Memorize Spell.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")

var inbox: Dictionary = {}


func _pc(cls: String, cid: String, pos: Array, spells: Array = [], level: int = 5) -> Dictionary:
	var c := F.pc(cls, cid, pos, level)
	c["controller"] = "u_" + cid
	c["hp"] = 60
	c["hp_max"] = 60
	c["spells"] = c["spells"].filter(func(s): return not spells.has(s)) + spells
	return c


func _foe(cid: String, pos: Array, mid: String = "ogre") -> Dictionary:
	var m := F.monster(mid, cid, pos)
	m["hp"] = 90
	m["hp_max"] = 90
	return m


func test_hex_hits_one_ability() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_pc("warlock", "w", [2, 4], ["hex"]), _foe("o", [8, 4]), _foe("p", [9, 6])], F.grid(20, 12))
	var r := F.act(eng, st, "w", {"type": "cast", "spell_id": "hex", "slot_level": 3, "targets": ["o"], "option": "wis"})
	assert_true(r["ok"], str(r["reason"]))
	assert_eq([eng.check_mode(st, st.creature("o"), "perception")["mode"], eng.check_mode(st, st.creature("o"), "athletics")["mode"]], ["dis", "none"])
	eng.die(st, ResolutionContext.new(), "o", "test")
	F.act(eng, st, "w", {"type": "end_turn"})
	F.act(eng, st, "p", {"type": "end_turn"})
	r = F.act(eng, st, "w", {"type": "cast", "spell_id": "hex", "repeat": true, "targets": ["p"]})
	assert_true(r["ok"], str(r["reason"]))
	assert_eq(eng.check_mode(st, st.creature("p"), "perception")["mode"], "dis", "přesunutá kletba si vlastnost pamatuje")


func test_bestow_curse_choices() -> void:
	for opt in ["mark", "attacks", "dodge", "con"]:
		var eng := F.engine()
		var st := F.start(eng, [_pc("cleric", "c", [4, 4], ["bestow_curse"]), _foe("o", [5, 4])], F.grid(20, 12))
		var r := F.act(eng, st, "c", {"type": "cast", "spell_id": "bestow_curse", "slot_level": 3, "targets": ["o"], "option": opt}, [1])
		assert_true(r["ok"], str(r["reason"]))
		var o := st.creature("o")
		assert_eq(o["effects"].filter(func(e): return e["spell_id"] == "bestow_curse").size(), 1, opt)
		var atk: Dictionary = o["attacks"][0]
		assert_eq(AttackAction.attack_advantage(eng, st, o, st.creature("c"), atk)["mode"], "dis" if opt == "attacks" else "none", opt)
		assert_eq(eng.save_mode(st, o, "con")["mode"], "dis" if opt == "con" else "none", opt)
		r = F.act(eng, st, "c", {"type": "end_turn"}, [1])
		F.settle(eng, st, r)
		assert_eq(int(st.creature("o")["turn"]["action"]), 0 if opt == "dodge" else 1, opt)


func test_chromatic_orb_leaps() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_pc("sorcerer", "s", [2, 4], ["chromatic_orb"]), _foe("a", [8, 4]), _foe("b", [10, 4]), _foe("c", [18, 4])], F.grid(24, 12))
	var r := F.act(eng, st, "s", {"type": "cast", "spell_id": "chromatic_orb", "slot_level": 1, "targets": ["a"], "damage_type": "cold"}, [15, 4, 4, 2])
	assert_true(r["pending"] != null, "dvě čtyřky: přeskok")
	assert_eq([r["pending"].prompt["kind"], r["pending"].prompt["data"]["options"].map(func(o): return o["id"])], ["orb_leap", ["b"]], "jen do 30 stop a ne znovu na a")
	r = F.answer(eng, st, r["pending"], {"choice": "b"}, [15, 5, 5, 5])
	assert_true(r["pending"] == null, "slot 1. kruhu: jen jeden přeskok")
	assert_eq([90 - int(st.creature("a")["hp"]), 90 - int(st.creature("b")["hp"])], [10, 15])
	st = F.start(eng, [_pc("sorcerer", "s", [2, 4], ["chromatic_orb"]), _foe("a", [8, 4]), _foe("b", [10, 4])], F.grid(24, 12))
	r = F.act(eng, st, "s", {"type": "cast", "spell_id": "chromatic_orb", "slot_level": 1, "targets": ["a"], "damage_type": "cold"}, [15, 4, 3, 2])
	assert_true(r["pending"] == null, "samá různá čísla: nic")


func test_tactical_mind() -> void:
	var eng := F.engine()
	var f := _pc("fighter", "f", [4, 4], [], 2)
	var st := F.start(eng, [f, _foe("o", [5, 4])], F.grid(12, 12))
	var uses := int(st.creature("f")["resources"]["second_wind"]["current"])
	var go := func(first: int, second: int) -> Dictionary:
		var ctx := ResolutionContext.new()
		ctx.group = "t"
		ctx.push_back([{"op": "check.roll", "cid": "f", "skill": "athletics", "dc": 30, "label": "x", "key": "k"}])
		eng.dice = Dice.new(3)
		eng.dice.force([first])
		eng._out = []
		eng.run(st, ctx, false)
		var p: Dictionary = ctx.prompt.duplicate(true)
		var r := F.answer(eng, st, ctx, {"choice": "yes"}, [second])
		return {"prompt": p, "ok": F.find(r["events"], EventTypes.CHECK_RESOLVED)[0]["data"]["success"]}
	var bonus := Creature.skill_bonus(st.creature("f"), "athletics")
	var r1: Dictionary = go.call(30 - bonus - 5, 4) if 30 - bonus - 5 <= 20 else go.call(20, 1)
	assert_eq([str(r1["prompt"].get("kind", "")), r1["ok"], int(st.creature("f")["resources"]["second_wind"]["current"])], ["tactical_mind", false, uses], "nestačilo, použití zůstává")


func test_tactical_mind_saves_the_check() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_pc("fighter", "f", [4, 4], [], 2)], F.grid(12, 12))
	var uses := int(st.creature("f")["resources"]["second_wind"]["current"])
	var ctx := ResolutionContext.new()
	ctx.group = "t"
	var bonus := Creature.skill_bonus(st.creature("f"), "athletics")
	ctx.push_back([{"op": "check.roll", "cid": "f", "skill": "athletics", "dc": bonus + 10, "label": "x"}])
	eng.dice = Dice.new(3)
	eng.dice.force([7])
	eng._out = []
	eng.run(st, ctx, false)
	assert_eq(str(ctx.prompt.get("kind", "")), "tactical_mind")
	var r := F.answer(eng, st, ctx, {"choice": "yes"}, [3])
	assert_eq([F.find(r["events"], EventTypes.CHECK_RESOLVED)[0]["data"]["success"], int(st.creature("f")["resources"]["second_wind"]["current"])], [true, uses - 1])
	assert_eq(F.find(r["events"], EventTypes.ROLL).size(), 0, "hod se nezapíše podruhé")


func test_primal_knowledge() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_pc("barbarian", "b", [4, 4], [], 3)], F.grid(12, 12))
	var b := st.creature("b")
	b["abilities"]["str"] = 18
	b["abilities"]["dex"] = 10
	assert_has(b["features"], "primal_knowledge")
	assert_true(F.act(eng, st, "b", {"type": "rage"})["ok"])
	var ctx := ResolutionContext.new()
	ctx.group = "t"
	ctx.push_back([{"op": "check.roll", "cid": "b", "skill": "stealth", "label": "x"}])
	eng.dice = Dice.new(3)
	eng._out = []
	eng.run(st, ctx, false)
	var d: Dictionary = F.find(eng.take_events(), EventTypes.ROLL)[0]["data"]
	assert_eq([d["ability"], int(d["modifier"]), d["adv"] == "none"], ["str", Creature.skill_bonus(b, "stealth") + 4, false], "Silou a s výhodou Rage")


func _monk_hit(ranged: bool) -> Array:
	var eng := F.engine()
	var m := _pc("monk", "m", [4, 4])
	var st := F.start(eng, [F.monster("goblin_warrior", "g", [12, 4] if ranged else [5, 4]), m, _foe("o", [3, 4])], F.grid(20, 12))
	var aid := "shortbow" if ranged else "scimitar"
	var r := F.act(eng, st, "g", {"type": "attack", "attack_id": aid, "target_id": "m"}, [19, 1])
	assert_eq(r["pending"].prompt["kind"], "reduce_damage")
	return [eng, st, F.answer(eng, st, r["pending"], {"choice": "deflect_attacks"}, [10])]


func test_deflect_attacks_sends_it_back() -> void:
	var s := _monk_hit(false)
	var focus := int(s[1].creature("m")["resources"]["focus"]["current"])
	var r: Dictionary = s[2]
	assert_eq(r["pending"].prompt["kind"], "deflect_back")
	assert_eq(r["pending"].prompt["data"]["options"].map(func(o): return o["id"]), ["g", "o"], "zblízka jen do 5 stop")
	r = F.answer(s[0], s[1], r["pending"], {"choice": "o"}, [1, 5, 5])
	assert_eq(90 - int(s[1].creature("o")["hp"]), 10 + Creature.amod(s[1].creature("m"), "dex"))
	assert_eq([int(s[1].creature("m")["hp"]), int(s[1].creature("m")["resources"]["focus"]["current"])], [60, focus - 1])
	s = _monk_hit(true)
	assert_eq(s[2]["pending"].prompt["data"]["options"].map(func(o): return o["id"]), ["g", "o"], "střela až 60 stop")


func test_cutting_words_keeps_a_friend_standing() -> void:
	var eng := F.engine()
	for hp in [6, 40]:
		var bard := _pc("bard", "b", [6, 6])
		assert_has(bard["features"], "cutting_words")
		var a := F.hero("a", [4, 4], {"hp": hp, "hp_max": 40})
		var st := F.start(eng, [F.monster("goblin_warrior", "g", [5, 4]), a, bard], F.grid(20, 12))
		var r := F.act(eng, st, "g", {"type": "attack", "attack_id": "scimitar", "target_id": "a"}, [19, 5])
		if r["pending"] != null and str(r["pending"].prompt["data"]["text"]).contains("proti AC"):
			r = F.answer(eng, st, r["pending"], {"choice": "no"}, [5])
		assert_eq(r["pending"] != null, hp == 6, "ptá se jen, když jde o pád (HP %d)" % hp)
		if hp == 6:
			assert_eq(r["pending"].prompt["kind"], "cutting_words")
			F.answer(eng, st, r["pending"], {"choice": "yes"}, [4])
			assert_eq(int(st.creature("a")["hp"]), 6 - (5 + 2 - 4))


func test_antitoxin() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("a", [4, 4])], F.grid(12, 12))
	eng.add_effect(st, ResolutionContext.new(), "a", "save_adv_vs", {"name": "Antitoxin", "condition": "poisoned", "source_id": "a", "ends": {"type": "long"}})
	assert_eq([eng.save_mode(st, st.creature("a"), "con", "poisoned")["mode"], eng.save_mode(st, st.creature("a"), "con", "stunned")["mode"]], ["adv", "none"])
	assert_eq(str(F.db().get_def("gear", "antitoxin")["use"]["effects"][0]["stat"]), "save_adv_vs")


func _msg(core: ServerCore, conn: int, t: String, p: Dictionary) -> Dictionary:
	core.handle(conn, {"t": t, "p": p, "id": "q"})
	var got: Array = inbox.get(conn, []).filter(func(m): return m.get("t", "") in [Protocol.OK, Protocol.ERROR])
	return got.back() if got.size() > 0 else {}


func test_memorize_spell_after_a_short_rest() -> void:
	inbox = {}
	var core := ServerCore.new(tmp_dir("test_ms"), true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	core.log_enabled = false
	for pair in [[1, "dm"], [2, "hrac1"]]:
		core.connect_client(pair[0])
		_msg(core, pair[0], Protocol.AUTH_DEV, {"username": pair[1]})
		_msg(core, pair[0], Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(core, 2, Protocol.CHAR_CLAIM, {"char_id": "ch_elarin"})
	var chars: Dictionary = core.get_campaign("demo").state["characters"]
	var w: Dictionary = CharacterBuilder.build(F.auto_choices("wizard", "human", 5), F.db())["character"]
	w.merge({"id": "ch_elarin", "owner_user_id": chars["ch_elarin"]["owner_user_id"], "approved": true}, true)
	chars["ch_elarin"] = w
	var get := func() -> Dictionary: return core.get_campaign("demo").state["characters"]["ch_elarin"]
	assert_eq(_msg(core, 1, "dm.short_rest", {})["t"], Protocol.OK)
	assert_eq([bool(get.call().get("rest_open", false)), CharacterBuilder.rest_changes(get.call(), F.db())], [true, {"prepared": 1}])
	var prep: Array = get.call()["prepared"].duplicate()
	var spare: Array = get.call()["spellbook"].filter(func(s): return not prep.has(s))
	assert_true(spare.size() >= 2)
	var two := prep.duplicate()
	two[0] = spare[0]
	two[1] = spare[1]
	assert_eq(_msg(core, 2, Protocol.CHAR_PREPARE, {"char_id": "ch_elarin", "changes": {"prepared": two}})["t"], Protocol.ERROR, "dvě naráz ne")
	var one := prep.duplicate()
	one[0] = spare[0]
	assert_eq(_msg(core, 2, Protocol.CHAR_PREPARE, {"char_id": "ch_elarin", "changes": {"prepared": one}})["t"], Protocol.OK)
	assert_eq([get.call().has("rest_short"), get.call().has("rest_open"), get.call()["prepared"].has(spare[0])], [false, false, true])
	_msg(core, 1, "dm.short_rest", {})
	_msg(core, 1, "dm.long_rest", {})
	assert_false(get.call().has("rest_short"), "dlouhý odpočinek dovolí všechno")


func test_speed_change_counts_at_once() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_pc("wizard", "w", [2, 4], ["haste", "longstrider"]), _foe("o", [18, 4])], F.grid(30, 12))
	assert_true(F.act(eng, st, "w", {"type": "move", "to": [4, 4]})["ok"])
	var r := F.act(eng, st, "w", {"type": "cast", "spell_id": "haste", "slot_level": 3, "targets": ["w"]})
	assert_true(r["ok"], str(r["reason"]))
	var sp := Creature.current_speed(st.creature("w"))
	assert_eq([sp, int(st.creature("w")["turn"]["move_left"])], [60, 50], "dvojnásobná rychlost minus 10 stop, co už prošel")
	F.settle(eng, st, F.act(eng, st, "w", {"type": "end_turn"}))
	F.settle(eng, st, F.act(eng, st, "o", {"type": "end_turn"}))
	assert_eq(int(st.creature("w")["turn"]["move_left"]), 60, "další tah má rychlost jen jednou")


func test_newcomer_does_not_steal_the_turn() -> void:
	inbox = {}
	var core := ServerCore.new(tmp_dir("test_nc"), true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	core.log_enabled = false
	core.connect_client(1)
	_msg(core, 1, Protocol.AUTH_DEV, {"username": "dm"})
	_msg(core, 1, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	assert_eq(_msg(core, 1, "dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_mara"]})["t"], Protocol.OK)
	var cs: CombatState = core.get_campaign("demo").combat
	for cid in cs.data["initiative"]:
		cs.data["initiative"][cid]["total"] = -20
	var now := cs.current_id()
	var left := int(cs.current()["turn"]["move_left"])
	assert_eq(_msg(core, 1, "dm.add_combatant", {"monster_id": "imp", "cell": [6, 6]})["t"], Protocol.OK)
	assert_eq([cs.current_id(), int(cs.current()["turn"]["move_left"]), str(cs.creature(cs.data["order"][0])["name"])], [now, left, "Imp"])


func test_dm_edits_a_roll() -> void:
	inbox = {}
	var core := ServerCore.new(tmp_dir("test_er"), true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	core.log_enabled = false
	core.connect_client(1)
	_msg(core, 1, Protocol.AUTH_DEV, {"username": "dm"})
	_msg(core, 1, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	assert_eq(_msg(core, 1, "dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin"]})["t"], Protocol.OK)
	var camp = core.get_campaign("demo")
	for _i in 8:
		if camp.combat.current_id() == "pc_ch_thorin":
			break
		_msg(core, 1, "dm.end_turn", {})
	var me: Dictionary = camp.combat.creature("pc_ch_thorin")
	var foe: Dictionary = camp.combat.creatures().filter(func(c): return str(c["name"]).begins_with("Goblin"))[0]
	assert_eq(_msg(core, 1, "dm.move_token", {"creature_id": foe["id"], "to": [me["pos"][0] + 1, me["pos"][1]]})["t"], Protocol.OK)
	_msg(core, 1, "dm.reveal_token", {"creature_id": foe["id"], "hidden": false})
	camp.dice.force([2])
	var aid := str(me["attacks"][0]["id"])
	assert_eq(_msg(core, 1, Protocol.ACTION_REQUEST, {"actor_id": "pc_ch_thorin", "action": {"type": "attack", "attack_id": aid, "target_id": foe["id"]}})["t"], Protocol.OK)
	var rolls: Array = camp.combat_events.filter(func(e): return e["type"] == EventTypes.ROLL and str(e["data"].get("kind", "")) == "attack")
	var res: Array = rolls.back()["data"]["results"].map(func(_x): return 20)
	assert_eq(_msg(core, 1, "dm.edit_roll", {"roll_id": rolls.back()["data"]["roll_id"], "results": res})["t"], Protocol.OK)
	var done: Array = camp.combat_events.filter(func(e): return e["type"] == EventTypes.ATTACK_RESOLVED)
	assert_eq([done.back()["data"]["hit"], done.back()["data"]["crit"]], [true, true])


func test_no_new_concentration_while_hasted_by_yourself() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_pc("wizard", "w", [2, 4], ["haste", "blur"]), F.hero("a", [3, 4]), _foe("o", [18, 4])], F.grid(30, 12))
	assert_true(F.act(eng, st, "w", {"type": "cast", "spell_id": "haste", "slot_level": 3, "targets": ["w"]})["ok"])
	st.creature("w")["turn"]["action"] = 1
	st.creature("w")["flags"] = {}
	assert_false(F.act(eng, st, "w", {"type": "cast", "spell_id": "blur", "slot_level": 2, "targets": ["w"]})["ok"], "únava po Haste by nové soustředění hned zrušila")


func test_pass_without_trace() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_pc("ranger", "r", [2, 4], ["pass_without_trace"]), F.hero("a", [4, 4]), F.hero("b", [12, 4])], F.grid(30, 12))
	var r := F.act(eng, st, "r", {"type": "cast", "spell_id": "pass_without_trace", "slot_level": 2, "targets": ["r"]})
	assert_true(r["ok"], str(r["reason"]))
	var bonus := func(cid: String) -> int:
		var ctx := ResolutionContext.new()
		ctx.group = "t"
		ctx.push_back([{"op": "check.roll", "cid": cid, "skill": "stealth", "label": "x"}])
		eng.dice = Dice.new(3)
		eng.manual("t")
		eng.run(st, ctx, false)
		return int(F.find(eng.take_events(), EventTypes.ROLL)[0]["data"]["modifier"]) - Creature.skill_bonus(st.creature(cid), "stealth")
	assert_eq([bonus.call("r"), bonus.call("a"), bonus.call("b")], [10, 10, 0], "do 30 stop")


func test_calm_emotions() -> void:
	var eng := F.engine()
	var foe := F.monster("bandit", "o", [8, 4])
	foe["hp"] = 60
	foe["hp_max"] = 60
	var st := F.start(eng, [_pc("cleric", "c", [2, 4], ["calm_emotions"]), F.hero("a", [7, 4]), foe, _foe("g", [9, 5])], F.grid(30, 12), ["c", "o", "a", "g"])
	eng.add_condition(st, ResolutionContext.new(), "a", "frightened", "o")
	var r := F.act(eng, st, "c", {"type": "cast", "spell_id": "calm_emotions", "slot_level": 2, "point": [7, 4], "option": "indifferent"}, [1])
	assert_true(r["ok"], str(r["reason"]))
	assert_eq([Creature.has_effect(st.creature("o"), "indifferent"), Creature.has_effect(st.creature("g"), "indifferent"), Conditions.has(st.creature("a"), "frightened")], [true, false, true], "jen humanoidi, strach zůstal")
	F.act(eng, st, "c", {"type": "end_turn"})
	assert_false(F.act(eng, st, "o", {"type": "attack", "attack_id": st.creature("o")["attacks"][0]["id"], "target_id": "a"})["ok"])
	var ctx := ResolutionContext.new()
	ctx.group = "t"
	ctx.push_back([{"op": "dmg.apply", "target": "o", "source": "a", "parts": [{"amount": 3, "type": "slashing"}], "crit": false}])
	eng.run(st, ctx, false)
	assert_false(Creature.has_effect(st.creature("o"), "indifferent"), "zranění lhostejnost ukončí")
	st = F.start(eng, [_pc("cleric", "c", [2, 4], ["calm_emotions"]), F.hero("a", [7, 4])], F.grid(30, 12), ["c", "a"])
	eng.add_condition(st, ResolutionContext.new(), "a", "frightened", "c")
	r = F.act(eng, st, "c", {"type": "cast", "spell_id": "calm_emotions", "slot_level": 2, "point": [7, 4], "option": "calm"})
	assert_eq([Conditions.has(st.creature("a"), "frightened"), Conditions.is_immune(st.creature("a"), "charmed")], [false, true])
