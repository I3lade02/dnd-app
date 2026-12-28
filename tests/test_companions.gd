# test_companions.gd – společníci: familiár a oř na kartě, v průzkumu a v souboji, kdo je ovládá, co po souboji zůstane;
# DM předává ovládání monster hráčům.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")

var inbox: Dictionary = {}


func _core() -> ServerCore:
	inbox = {}
	var c := ServerCore.new(OS.get_user_data_dir().path_join("test_co_%d" % Time.get_ticks_usec()), true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	c.log_enabled = false
	for i in 3:
		c.connect_client(i + 1)
	_msg(c, 1, Protocol.AUTH_DEV, {"username": "dm"})
	_msg(c, 2, Protocol.AUTH_DEV, {"username": "hrac1"})
	_msg(c, 3, Protocol.AUTH_DEV, {"username": "hrac2"})
	for i in 3:
		_msg(c, i + 1, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(c, 2, Protocol.CHAR_CLAIM, {"char_id": "ch_elarin"})
	_msg(c, 3, Protocol.CHAR_CLAIM, {"char_id": "ch_thorin"})
	# Elarin umí Find Familiar z knihy
	var ch: Dictionary = _state(c)["characters"]["ch_elarin"]
	if not ch["spellbook"].has("find_familiar"):
		ch["spellbook"].append("find_familiar")
	return c


func _msg(core: ServerCore, conn: int, t: String, p: Dictionary) -> Dictionary:
	inbox[conn] = []
	core.handle(conn, {"t": t, "p": p, "id": "q"})
	for m in inbox[conn]:
		if m.get("t", "") == Protocol.ERROR:
			return m.get("p", {})
	return {}


func _camp(core: ServerCore) -> Campaign:
	return core.campaigns["demo"]


func _state(core: ServerCore) -> Dictionary:
	return _camp(core).state


func _uid(core: ServerCore, char_id: String) -> String:
	return str(_state(core)["characters"][char_id]["owner_user_id"])


func _char(cls: String, level: int) -> Dictionary:
	var ch: Dictionary = CharacterBuilder.build(F.auto_choices(cls, "human", level), F.db())["character"]
	ch["id"] = "x"
	ch["owner_user_id"] = "u1"
	return ch


func test_who_can_summon_what() -> void:
	var db := F.db()
	assert_eq(Companions.options(_char("fighter", 1), db).size(), 0)
	var wiz := _char("wizard", 1)
	wiz["spellbook"].erase("find_familiar")
	wiz["prepared"] = wiz.get("prepared", []).filter(func(s): return s != "find_familiar")
	assert_eq(Companions.options(wiz, db).size(), 0, "bez kouzla nic")
	wiz["spellbook"].append("find_familiar")
	var o := Companions.options(wiz, db)
	assert_true(o.any(func(x): return x["monster_id"] == "owl"))
	assert_false(o.any(func(x): return x["monster_id"] == "imp"), "imp jen s Pact of the Chain")
	assert_true(o.all(func(x): return str(db.monster(x["monster_id"])["cr"]) == "0"))
	assert_true(Companions.options(_char("druid", 2), db).any(func(x): return x["kind"] == "familiar"), "Wild Companion")
	for id in Companions.FAMILIARS + Companions.CHAIN + [Companions.STEED]:
		assert_false(db.monster(id).is_empty(), id)
	assert_false(db.all("monsters").any(func(m): return m["id"] == Companions.STEED), "oř se neplete do nabídky monster")


func test_familiar_cannot_attack_but_can_help() -> void:
	var ch := _char("wizard", 1)
	var owl := Companions.make(ch, {"id": "k1", "kind": "familiar", "monster_id": "owl", "name": "Hůlka", "form": "fey"}, F.db())
	assert_eq([owl["side"], owl["controller"], owl["name"], owl["creature_type"]], ["party", "u1", "Hůlka", "fey"])
	owl["pos"] = [2, 1]
	var hero := F.hero("a", [1, 1])
	var gob := F.monster("goblin_warrior", "g", [3, 1])
	var eng := F.engine()
	var st := F.start(eng, [owl, hero, gob], F.grid(), [owl["id"], "a", "g"])
	var ctx := {"user_id": "u1", "is_dm": false}
	assert_false(eng.validate(st, ctx, owl["id"], {"type": "attack", "attack_id": "unarmed", "target_id": "g"})["ok"], "familiár neútočí")
	assert_eq(MoveAction.oa_candidates(eng, st, st.creature("g"), Vector2i(3, 1), Vector2i(6, 1), ["a"]).size(), 0, "ani příležitostně")


func test_steed_follows_the_spell() -> void:
	var ch := _char("paladin", 5)
	var d := CharacterBuilder.derive(ch, F.db())
	var s := Companions.make(ch, {"id": "k1", "kind": "steed", "monster_id": Companions.STEED, "name": "Blesk", "form": "fiend"}, F.db())
	assert_eq([int(s["ac"]), int(s["hp_max"]), int(s["speed"]), s["size"]], [12, 25, 60, "large"])
	assert_eq(int(s["attacks"][0]["to_hit"]), int(d["spellcasting"]["attack"]))
	assert_eq(s["attacks"][0]["damage"], [{"dice": "1d8", "bonus": 2, "type": "necrotic"}])
	assert_eq(s["spells"], ["otherworldly_steed:fell_glare"])
	assert_eq(MagicAction.save_dc(F.db().spell("otherworldly_steed:fell_glare"), s), int(d["spellcasting"]["dc"]))


func test_player_summons_and_plays_familiar() -> void:
	var core := _core()
	var e := _msg(core, 2, Protocol.CHAR_COMPANION, {"char_id": "ch_elarin", "op": "add", "kind": "ally", "monster_id": "ogre"})
	assert_true(str(e.get("message", "")).contains("nemá kouzlo"), str(e))
	assert_false(_msg(core, 3, Protocol.CHAR_COMPANION, {"char_id": "ch_elarin", "op": "add", "kind": "familiar", "monster_id": "owl"}).is_empty(), "cizí postava")
	assert_eq(_msg(core, 2, Protocol.CHAR_COMPANION, {"char_id": "ch_elarin", "op": "add", "kind": "familiar", "monster_id": "owl", "name": "[b]Hůlka[/b]"}), {})
	var arr: Array = _state(core)["characters"]["ch_elarin"]["companions"]
	assert_eq(arr[0]["name"], "(b)Hůlka(/b)")
	# Nový familiár nahradí starého
	_msg(core, 2, Protocol.CHAR_COMPANION, {"char_id": "ch_elarin", "op": "add", "kind": "familiar", "monster_id": "cat", "name": "Mour"})
	arr = _state(core)["characters"]["ch_elarin"]["companions"]
	assert_eq(arr.map(func(k): return k["monster_id"]), ["cat"])
	var cid := Companions.creature_id("ch_elarin", str(arr[0]["id"]))
	# Průzkum: token patří témuž hráči
	_msg(core, 1, "dm.explore_start", {"map_id": "map_cave1"})
	var toks: Dictionary = _state(core)["explore"]["tokens"]
	assert_true(toks.has(cid), str(toks.keys()))
	assert_eq(Exploration.can_move(_state(core), cid, _uid(core, "ch_elarin"), false), "")
	assert_ne(Exploration.can_move(_state(core), cid, _uid(core, "ch_thorin"), false), "")
	assert_true(Vision.with_light({"characters": {"ch_elarin": {"light": "torch"}}}, toks[cid]).get("light", {}).is_empty(), "kočka nenese pochodeň")
	_msg(core, 2, Protocol.CHAR_COMPANION, {"char_id": "ch_elarin", "op": "away", "companion_id": arr[0]["id"]})
	assert_false(_state(core)["explore"]["tokens"].has(cid), "poslaný pryč zmizí z mapy")
	_msg(core, 2, Protocol.CHAR_COMPANION, {"char_id": "ch_elarin", "op": "back", "companion_id": arr[0]["id"]})
	assert_true(_state(core)["explore"]["tokens"].has(cid))
	# Souboj
	assert_eq(_msg(core, 1, "dm.start_combat", {"encounter_id": _state(core)["encounters"].keys()[0]}), {})
	var cb := _camp(core).combat
	assert_true(cb.has_creature(cid))
	assert_eq(cb.creature(cid)["controller"], _uid(core, "ch_elarin"))
	assert_eq(cb.creature(cid)["pos"], _state(core)["explore"]["tokens"][cid]["pos"], "stojí tam, kde v průzkumu")
	var cells := {}
	for c in cb.creatures():
		for f in Creature.footprint(c):
			assert_false(cells.has(f), "nikdo nestojí na nikom")
			cells[f] = true
	assert_true(_msg(core, 2, Protocol.CHAR_COMPANION, {"char_id": "ch_elarin", "op": "away", "companion_id": arr[0]["id"]}).has("message"), "v souboji jen DM")
	# Spoluhráč vidí HP kočky, ale ne její vlastnosti
	var seen := Visibility.filter_creature(cb.creature(cid), _uid(core, "ch_thorin"))
	assert_true(seen.has("hp") and not seen.has("abilities"))
	# Kočka padne: po souboji je na kartě jako zmizelá a jde vyvolat znovu
	if _camp(core).pending != null:
		core.router.answer_pending(_camp(core), {"choice": "pass"})
	_msg(core, 1, "dm.set_hp", {"creature_id": cid, "hp": 0})
	assert_true(Creature.is_dead(cb.creature(cid)))
	assert_eq(_msg(core, 1, "dm.end_combat", {}), {})
	arr = _state(core)["characters"]["ch_elarin"]["companions"]
	assert_true(bool(arr[0].get("dead", false)))
	assert_true(_msg(core, 2, Protocol.CHAR_COMPANION, {"char_id": "ch_elarin", "op": "back", "companion_id": arr[0]["id"]}).has("message"))
	assert_eq(_msg(core, 2, Protocol.CHAR_COMPANION, {"char_id": "ch_elarin", "op": "restore", "companion_id": arr[0]["id"]}), {})
	assert_true(Companions.present(_state(core)["characters"]["ch_elarin"]["companions"][0]))


func test_wounds_stay_until_long_rest() -> void:
	var ch := _char("paladin", 5)
	ch["companions"] = [{"id": "k1", "kind": "steed", "monster_id": Companions.STEED, "name": "Blesk", "form": "celestial"}]
	var c := Companions.make(ch, ch["companions"][0], F.db())
	c["hp"] = 7
	var after := Companions.after_combat(ch, [c])
	assert_eq(int(Companions.make(after, after["companions"][0], F.db())["hp"]), 7)
	assert_false(ch["companions"][0].has("hp"), "původní karta se nemění")
	Companions.after_long_rest(after)
	assert_eq(int(Companions.make(after, after["companions"][0], F.db())["hp"]), 25)


func test_dm_hands_monster_to_player() -> void:
	var core := _core()
	_msg(core, 1, "dm.start_combat", {"encounter_id": _state(core)["encounters"].keys()[0]})
	if _camp(core).pending != null:
		core.router.answer_pending(_camp(core), {"choice": "pass"})
	var cb := _camp(core).combat
	var u := _uid(core, "ch_thorin")
	assert_false(_msg(core, 3, "dm.set_control", {"creature_id": "m1", "side": "party", "controller": u}).is_empty(), "hráč si monstrum nevezme sám")
	assert_false(_msg(core, 1, "dm.set_control", {"creature_id": "m1", "side": "party", "controller": "nikdo"}).is_empty())
	assert_eq(_msg(core, 1, "dm.set_control", {"creature_id": "m1", "side": "party", "controller": u}), {})
	assert_eq([cb.creature("m1")["side"], cb.creature("m1")["controller"]], ["party", u])
	assert_true(Visibility.filter_creature(cb.creature("m1"), u).has("abilities"), "kdo ho hraje, vidí jeho akce")
	assert_eq(_msg(core, 1, "dm.add_combatant", {"monster_id": "warhorse", "cell": [2, 2], "side": "party", "controller": u}), {})
	var horse: Array = cb.creatures().filter(func(c): return c.get("monster_id", "") == "warhorse")
	assert_eq([horse[0]["side"], horse[0]["controller"]], ["party", u])


func test_dm_adds_companion_in_combat() -> void:
	var core := _core()
	_msg(core, 1, "dm.start_combat", {"encounter_id": _state(core)["encounters"].keys()[0]})
	if _camp(core).pending != null:
		core.router.answer_pending(_camp(core), {"choice": "pass"})
	assert_eq(_msg(core, 1, Protocol.CHAR_COMPANION, {"char_id": "ch_thorin", "op": "add", "kind": "ally", "monster_id": "mastiff", "name": "Rek"}), {})
	var cid := Companions.creature_id("ch_thorin", "k1")
	var cb := _camp(core).combat
	assert_true(cb.has_creature(cid) and cb.data["order"].has(cid))
	assert_true(cb.creature(cid)["attacks"].size() > 0, "spojenec útočí normálně")
	assert_eq(_msg(core, 1, Protocol.CHAR_COMPANION, {"char_id": "ch_thorin", "op": "remove", "companion_id": "k1"}), {})
	assert_false(cb.has_creature(cid))


func test_large_steed_teleports_only_where_it_fits() -> void:
	var ch := _char("paladin", 5)
	var s := Companions.make(ch, {"id": "k1", "kind": "steed", "monster_id": Companions.STEED, "name": "Blesk", "form": "fey"}, F.db())
	s["pos"] = [1, 1]
	var eng := F.engine()
	var st := F.start(eng, [s, F.monster("goblin_warrior", "g", [6, 5])], F.grid(12, 12), [s["id"], "g"])
	var step := {"type": "cast", "spell_id": "otherworldly_steed:fey_step", "slot_level": 0}
	assert_false(F.act(eng, st, s["id"], step.merged({"point": [5, 4]}))["ok"], "goblin by stál pod ořem")
	assert_false(F.act(eng, st, s["id"], step.merged({"point": [11, 3]}))["ok"], "půlka by byla mimo mapu")
	var r := F.act(eng, st, s["id"], step.merged({"point": [8, 3]}))
	assert_true(r["ok"], str(r.get("reason", "")))
	assert_eq(st.creature(s["id"])["pos"], [8, 3])


func test_riding_over_the_network() -> void:
	var core := _core()
	_state(core)["characters"]["ch_thorin"]["companions"] = [{"id": "k1", "kind": "ally", "monster_id": "warhorse", "name": "Šemík"}]
	assert_eq(_msg(core, 1, "dm.start_combat", {"encounter_id": _state(core)["encounters"].keys()[0]}), {})
	var camp := _camp(core)
	if camp.pending != null:
		core.router.answer_pending(camp, {"choice": "pass"})
	var cb := camp.combat
	var horse := Companions.creature_id("ch_thorin", "k1")
	for i in 40:
		if cb.current_id() == "pc_ch_thorin":
			break
		if camp.pending != null:
			core.router.answer_pending(camp, {"choice": "no"})
		else:
			_msg(core, 1, "dm.end_turn", {})
	assert_eq(cb.current_id(), "pc_ch_thorin")
	_msg(core, 1, "dm.move_token", {"creature_id": "pc_ch_thorin", "to": [8, 6]})
	_msg(core, 1, "dm.move_token", {"creature_id": horse, "to": [8, 6]})
	var cells := {}
	for c in cb.creatures():
		for f in Creature.footprint(c):
			assert_false(cells.has(f), "přesun od DM nikoho nepostaví na jiného")
			cells[f] = true
	assert_eq(_msg(core, 3, Protocol.ACTION_REQUEST, {"actor_id": "pc_ch_thorin", "action": {"type": "mount", "mount_id": horse}}), {})
	assert_eq(cb.creature("pc_ch_thorin").get("mount", ""), horse)
	assert_eq(_msg(core, 3, Protocol.ACTION_REQUEST, {"actor_id": horse, "action": {"type": "dash"}}), {})
	assert_eq(_msg(core, 3, Protocol.ACTION_REQUEST, {"actor_id": "pc_ch_thorin", "action": {"type": "dismount"}}), {})
	assert_false(cb.creature("pc_ch_thorin").has("mount"))
