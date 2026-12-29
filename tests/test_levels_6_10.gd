# test_levels_6_10.gd – schopnosti povolání z 6.–10. úrovně: záchrany a přehozy, aury, Brutal Strike, Tactical Master,
# Evasion, Sculpt Spells, Divine Intervention, Natural Recovery, Sorcery Incarnate, odpočinky.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _duel(c: Dictionary, foe_over: Dictionary = {}, extra: Array = [], order: Array = [], mid: String = "bandit") -> Array:
	# [engine, stav]: „p“ (postava na 4, 4) proti „b“ (monstrum vedle ní, 100 HP, AC 10)
	var eng := F.engine()
	var foe := F.monster(mid, "b", [5, 4])
	foe.merge({"hp": 100, "hp_max": 100, "ac": 10}, true)
	foe.merge(foe_over, true)
	return [eng, F.start(eng, [c, foe] + extra, F.grid(), order)]


func _hit(s: Array, attack_id: String, forced: Array, over: Dictionary = {}) -> Dictionary:
	return F.act(s[0], s[1], "p", {"type": "attack", "attack_id": attack_id, "target_id": "b"}.merged(over, true), forced)


func _do(s: Array, t: String, over: Dictionary = {}, forced: Array = []) -> Dictionary:
	return F.act(s[0], s[1], "p", {"type": t}.merged(over, true), forced)


func _lost(s: Array, id: String = "b") -> int:
	return 100 - int(s[1].creature(id)["hp"])


func _end(s: Array) -> Array:
	return F.settle(s[0], s[1], F.act(s[0], s[1], s[1].current_id(), {"type": "end_turn"}))


func _save(s: Array, cid: String, ability: String, dc: int, forced: Array, extra: Dictionary = {}) -> Dictionary:
	# Pustí samotnou záchranu; vrací {events, pending}.
	var d := Dice.new(5)
	d.force(forced)
	s[0].dice = d
	var ctx := ResolutionContext.new()
	ctx.group = "t"
	ctx.push_back([{"op": "save.roll", "cid": cid, "ability": ability, "dc": dc, "source": "b", "label": "zkouška"}.merged(extra, true)])
	return s[0].run(s[1], ctx)


func _ok(r: Dictionary) -> bool:
	return bool(F.find(r["events"], EventTypes.SAVE_RESOLVED)[-1]["data"]["success"])


# --- Čísla ---------------------------------------------------------------------------------------

func test_tables() -> void:
	var d := F.db()
	var at := func(cls: String, lvl: int) -> Dictionary: return CharacterBuilder.derive(CharacterBuilder.build(F.auto_choices(cls, "human", lvl), d)["character"], d)
	assert_eq(at.call("wizard", 10)["slots"].keys(), ["1", "2", "3", "4", "5"])
	assert_eq(at.call("wizard", 10)["slots"]["5"]["max"], 2)
	assert_eq(at.call("warlock", 9)["slots"], {"5": {"max": 2, "current": 2}})
	assert_eq(at.call("paladin", 9)["slots"]["3"]["max"], 2)
	assert_eq([at.call("rogue", 10)["sneak_dice"], at.call("rogue", 7)["sneak_dice"]], ["5d6", "4d6"])
	assert_eq([at.call("barbarian", 9)["rage_damage"], at.call("barbarian", 6)["resources"]["rage"]["max"]], [3, 4])
	assert_eq([at.call("bard", 10)["bardic_die"], at.call("bard", 9)["bardic_die"]], [10, 8])
	assert_eq([at.call("monk", 5)["speed"], at.call("monk", 6)["speed"], at.call("monk", 10)["speed"]], [40, 45, 50])
	assert_eq(at.call("ranger", 6)["speed"], 40, "Roving")
	assert_eq(at.call("cleric", 6)["resources"]["channel_divinity"]["max"], 3)
	assert_eq(at.call("paladin", 10)["resources"]["lay_on_hands"]["max"], 50)
	# Dvě zvýšení po dvou v jedné vlastnosti jsou v pořádku, strop 20 platí
	var ch := F.auto_choices("sorcerer", "human", 8, {"asi": {"cha": 4}})
	assert_eq(CharacterBuilder.validate(ch, d), [])
	ch["asi"] = {"cha": 5}
	assert_true(CharacterBuilder.validate(ch, d).size() > 0)
	assert_eq([CharacterBuilder.asi_count(d.klass("fighter"), 8), CharacterBuilder.asi_count(d.klass("rogue"), 10), CharacterBuilder.asi_count(d.klass("bard"), 10)], [3, 3, 2])


func test_subclass_and_pick_effects() -> void:
	var d := F.db()
	var dru := CharacterBuilder.derive(CharacterBuilder.build(F.auto_choices("druid", "human", 10, {"picks": {"land": ["land_polar"]}}), d)["character"], d)
	assert_has(dru["resist"], "cold", "Nature's Ward podle krajiny")
	assert_eq(dru["cond_immune"], ["poisoned"])
	assert_has(dru["free_group"]["spells"], "sleet_storm", "Natural Recovery: kouzla kruhu")
	assert_false(dru["free_group"]["spells"].has("ray_of_frost"), "cantripy ne")
	var so := CharacterBuilder.derive(CharacterBuilder.build(F.auto_choices("sorcerer", "human", 6, {"picks": {"elemental_affinity": ["affinity_fire"]}}), d)["character"], d)
	assert_eq([so["affinity"], so["resist"].has("fire")], ["fire", true])
	var bard := F.auto_choices("bard", "human", 6, {"picks": {"magical_discoveries": ["fireball", "sacred_flame"]}})
	var bd := CharacterBuilder.build(bard, d)
	assert_true(bd["ok"], str(bd["errors"]))
	assert_has(CharacterBuilder.derive(bd["character"], d)["spells"], "fireball", "Magical Discoveries")
	assert_has(CharacterBuilder.spell_pool({"class": "bard", "level": 10}, d), "fireball", "Magical Secrets")
	assert_false(CharacterBuilder.spell_pool({"class": "bard", "level": 9}, d).has("fireball"))


# --- Záchrany a přehozy -----------------------------------------------------------------------------

func test_indomitable_and_heroic_inspiration() -> void:
	var s := _duel(F.pc("fighter", "p", [4, 4], 9))
	var r := _save(s, "p", "wis", 20, [3])
	assert_eq(r["pending"].prompt["kind"], "indomitable")
	r = F.answer(s[0], s[1], r["pending"], {"choice": "yes"}, [12])
	assert_true(_ok(r), "12 + 9 + Moudrost")
	assert_eq(int(s[1].creature("p")["resources"]["indomitable"]["current"]), 0)
	r = _save(s, "p", "wis", 20, [3])
	assert_true(r["pending"] == null and not _ok(r), "podruhé už ne")
	s[1].creature("p")["inspiration"] = true
	r = _save(s, "p", "wis", 15, [3])
	assert_eq(r["pending"].prompt["kind"], "heroic_inspiration")
	r = F.answer(s[0], s[1], r["pending"], {"choice": "yes"}, [19])
	assert_true(_ok(r))
	assert_false(bool(s[1].creature("p")["inspiration"]), "utracená")


func test_heroic_inspiration_on_attack() -> void:
	var c := F.pc("fighter", "p", [4, 4], 10)
	var s := _duel(c)
	assert_true(bool(s[1].creature("p")["inspiration"]), "Heroic Warrior ji dá na začátku tahu")
	var r := _hit(s, "greatsword", [2])
	assert_eq(r["pending"].prompt["kind"], "heroic_inspiration")
	r = F.answer(s[0], s[1], r["pending"], {"choice": "yes"}, [18, 3, 3])
	assert_true(_lost(s) > 0)
	assert_eq(F.find(r["events"], EventTypes.ROLL)[0]["data"]["nat"], 18)
	assert_false(bool(s[1].creature("p")["inspiration"]))


func test_countercharm_and_dark_luck() -> void:
	var bard := F.pc("bard", "p", [4, 4], 7)
	var ally := F.hero("a", [4, 5])
	var s := _duel(bard, {}, [ally])
	var r := _save(s, "a", "wis", 15, [4], {"vs_condition": "frightened"})
	assert_eq([r["pending"].prompt["kind"], r["pending"].prompt["creature_id"]], ["countercharm", "p"])
	r = F.answer(s[0], s[1], r["pending"], {"choice": "yes"}, [6, 17])
	assert_true(_ok(r), "nový hod má výhodu")
	assert_false(Creature.has_reaction(s[1].creature("p")))
	r = _save(s, "a", "wis", 15, [4], {"vs_condition": "poisoned"})
	assert_true(r["pending"] == null, "jen Charmed a Frightened")
	s = _duel(F.pc("warlock", "p", [4, 4], 6))
	var uses := int(s[1].creature("p")["resources"]["dark_ones_own_luck"]["current"])
	r = _save(s, "p", "str", 10, [6])
	assert_eq(r["pending"].prompt["kind"], "dark_luck")
	r = F.answer(s[0], s[1], r["pending"], {"choice": "yes"}, [9])
	assert_true(_ok(r))
	assert_eq(int(s[1].creature("p")["resources"]["dark_ones_own_luck"]["current"]), uses - 1)


func test_paladin_auras() -> void:
	var pal := F.pc("paladin", "p", [4, 4], 10)
	var near := F.hero("a", [5, 5])
	var far := F.hero("c", [10, 10])
	var s := _duel(pal, {}, [near, far])
	var cha := maxi(1, Creature.amod(s[1].creature("p"), "cha"))
	assert_eq([s[1].protection_aura(near), s[1].protection_aura(far), s[1].protection_aura(s[1].creature("b"))], [cha, 0, 0])
	var r := _save(s, "a", "wis", 10 + cha, [10])
	assert_true(_ok(r), "10 + Charisma paladina")
	var ctx := ResolutionContext.new()
	ctx.group = "x"
	assert_false(s[0].add_condition(s[1], ctx, "a", "frightened", "b"), "Aura of Courage")
	assert_false(s[0].add_condition(s[1], ctx, "a", "charmed", "b"), "Aura of Devotion")
	assert_true(s[0].add_condition(s[1], ctx, "c", "frightened", "b"), "mimo auru")
	s[0].add_condition(s[1], ctx, "p", "stunned", "b")
	assert_eq(s[1].protection_aura(near), 0, "omráčený paladin auru nemá")


func test_abjure_foes_one_thing_per_turn() -> void:
	var s := _duel(F.pc("paladin", "p", [4, 4], 9))
	var r := _do(s, "cast", {"spell_id": "abjure_foes", "targets": ["b"]}, [2])
	assert_true(r["ok"], r["reason"])
	assert_eq(str(Conditions.get_entry(s[1].creature("b"), "frightened").get("tag", "")), "abjured")
	_end(s)
	r = F.act(s[0], s[1], "b", {"type": "move", "to": [6, 4]})
	F.settle(s[0], s[1], r)
	var t: Dictionary = s[1].creature("b")["turn"]
	assert_eq([int(t["action"]), int(t["bonus"])], [0, 0], "kdo se pohnul, už nic jiného")


# --- Barbarian, Fighter, Monk, Rogue ---------------------------------------------------------------

func test_brutal_strike() -> void:
	var s := _duel(F.pc("barbarian", "p", [4, 4], 9))
	_do(s, "rage")
	_do(s, "reckless")
	var r := _hit(s, "greataxe", [12, 5, 7, 4, 4, 4], {"riders": ["brutal_forceful"]})
	assert_true(r["ok"], r["reason"])
	assert_eq(F.find(r["events"], EventTypes.ROLL)[0]["data"]["adv"], "none", "výhody se vzdal")
	assert_eq(Creature.pos(s[1].creature("b")), Vector2i(8, 4), "o 15 stop dál")
	assert_true(Creature.has_effect(s[1].creature("p"), "disengage"), "pohyb bez příležitostných útoků")
	assert_ne(Riders.block(s[0], s[1], s[1].creature("p"), "brutal_hamstring"), "", "jednou za tah")


func test_retaliation_and_mindless_rage() -> void:
	var s := _duel(F.pc("barbarian", "p", [4, 4], 10))
	var ctx := ResolutionContext.new()
	ctx.group = "x"
	s[0].add_condition(s[1], ctx, "p", "frightened", "b")
	_do(s, "rage")
	assert_false(Conditions.has(s[1].creature("p"), "frightened"), "Mindless Rage")
	_end(s)
	var r := F.act(s[0], s[1], "b", {"type": "attack", "attack_id": "scimitar", "target_id": "p"}, [19, 6])
	assert_eq(r["pending"].prompt["kind"], "retaliate")
	F.settle(s[0], s[1], F.answer(s[0], s[1], r["pending"], {"choice": "retaliation"}, [15, 8]))
	assert_true(_lost(s) >= 8, "úder zpátky")
	assert_false(Creature.has_reaction(s[1].creature("p")))


func test_tactical_master_replaces_mastery() -> void:
	var s := _duel(F.pc("fighter", "p", [4, 4], 9, {"weapon_masteries": ["greatsword", "longsword", "maul", "flail"]}))
	var r := _hit(s, "greatsword", [15, 3, 3], {"riders": ["tactical_push"]})
	assert_true(r["ok"], r["reason"])
	assert_eq(Creature.pos(s[1].creature("b")), Vector2i(7, 4), "Push místo Graze")


func test_monk_10() -> void:
	var s := _duel(F.pc("monk", "p", [4, 4], 10))
	for i in 3:
		assert_true(_hit(s, "unarmed", [15, 4], {"mode": "flurry"})["ok"], "tři údery za jeden Focus")
	assert_eq(int(s[1].creature("p")["resources"]["focus"]["current"]), 9)
	assert_false(_hit(s, "unarmed", [15, 4], {"mode": "flurry"})["ok"], "čtvrtý už ne")
	var ctx := ResolutionContext.new()
	ctx.group = "x"
	s[0].add_condition(s[1], ctx, "p", "poisoned", "b")
	_end(s)
	assert_false(Conditions.has(s[1].creature("p"), "poisoned"), "Self-Restoration na konci tahu")
	# Empowered Strikes: proti odolnosti vůči drtivému zraní silou
	s = _duel(F.pc("monk", "p", [4, 4], 6), {"resist": ["bludgeoning"]})
	var r := _hit(s, "unarmed", [15, 4])
	assert_eq(F.find(r["events"], EventTypes.DAMAGE_APPLIED)[0]["data"]["types"], ["force"])
	s[1].creature("p")["hp"] = 10
	assert_true(_do(s, "wholeness_of_body", {}, [5])["ok"])
	assert_eq(int(s[1].creature("p")["hp"]), 15 + Creature.amod(s[1].creature("p"), "wis"))


func test_evasion() -> void:
	var rogue := F.pc("rogue", "a", [6, 4], 7)
	var s := _duel(F.pc("wizard", "p", [1, 4], 5, {"prepared": ["fireball"], "spellbook": ["fireball"]}), {"pos": [7, 4]}, [rogue], ["p", "a", "b"])
	s[1].creature("a")["hp"] = 60
	s[1].creature("a")["hp_max"] = 60
	s[1].creature("a")["side"] = "enemy"
	var r := _do(s, "cast", {"spell_id": "fireball", "slot_level": 3, "point": [7, 4]}, [6, 6, 6, 6, 6, 6, 6, 6, 1, 1])
	F.settle(s[0], s[1], r)
	assert_eq(60 - int(s[1].creature("a")["hp"]), 24, "neúspěch jen půlka ze 48")
	assert_eq(_lost(s), 48)


func test_reliable_talent() -> void:
	var s := _duel(F.pc("rogue", "p", [4, 4], 7))
	var prof := str(s[1].creature("p")["skill_prof"][0])
	var d := Dice.new(5)
	d.force([2])
	s[0].dice = d
	var ctx := ResolutionContext.new()
	ctx.group = "t"
	ctx.push_back([{"op": "check.roll", "cid": "p", "skill": prof, "label": "x"}])
	var r: Dictionary = s[0].run(s[1], ctx)
	assert_eq(int(F.find(r["events"], EventTypes.CHECK_RESOLVED)[0]["data"]["total"]), 10 + Creature.skill_bonus(s[1].creature("p"), prof))


# --- Kouzelníci -------------------------------------------------------------------------------------

func test_sculpt_spells_and_empowered_evocation() -> void:
	var wiz := F.pc("wizard", "p", [1, 4], 10, {"prepared": ["fireball"], "spellbook": ["fireball"]})
	var ally := F.hero("a", [6, 4])
	var s := _duel(wiz, {"pos": [7, 4]}, [ally])
	var hp := int(s[1].creature("a")["hp"])
	var r := _do(s, "cast", {"spell_id": "fireball", "slot_level": 3, "point": [7, 4]}, [1, 1, 1, 1, 1, 1, 1, 1, 1])
	F.settle(s[0], s[1], r)
	assert_eq(int(s[1].creature("a")["hp"]), hp, "spojence kouzlo mine")
	assert_eq(_lost(s), 8 + Creature.amod(s[1].creature("p"), "int"), "+Int jednou")


func test_elemental_affinity_and_two_metamagics() -> void:
	var c := F.pc("sorcerer", "p", [4, 4], 7, {"cantrips": ["fire_bolt"], "picks": {"elemental_affinity": ["affinity_fire"], "metamagic": ["metamagic_quickened", "metamagic_heightened"]}})
	var s := _duel(c, {"pos": [8, 4]})
	var cha := Creature.amod(s[1].creature("p"), "cha")
	assert_true(_do(s, "cast", {"spell_id": "fire_bolt", "targets": ["b"]}, [15, 5, 5])["ok"])
	assert_eq(_lost(s), 10 + cha)
	s = _duel(F.pc("sorcerer", "p", [4, 4], 7, {"prepared": ["shatter"], "picks": {"metamagic": ["metamagic_quickened", "metamagic_heightened"]}}))
	var both := {"spell_id": "shatter", "slot_level": 2, "point": [6, 4], "metamagic": "quickened+heightened"}
	assert_false(_do(s, "cast", both)["ok"], "bez Innate Sorcery jen jedna")
	s[1].creature("p")["resources"]["innate_sorcery"]["current"] = 0
	assert_true(_do(s, "innate_sorcery")["ok"], "Sorcery Incarnate: za 2 body")
	assert_eq(int(s[1].creature("p")["resources"]["sorcery_points"]["current"]), 5)
	s[1].creature("p")["turn"]["bonus"] = 1
	assert_true(_do(s, "cast", both, [4, 4, 4, 15, 2])["ok"])
	assert_eq(int(s[1].creature("p")["resources"]["sorcery_points"]["current"]), 1)


func test_points_to_higher_slot() -> void:
	var s := _duel(F.pc("sorcerer", "p", [4, 4], 7))
	s[1].creature("p")["slots"]["3"]["current"] = 0
	assert_eq(ClassActions.slot_options(s[1].creature("p")), [3])
	assert_true(_do(s, "points_to_slot", {"slot_level": 3})["ok"])
	assert_eq([int(s[1].creature("p")["slots"]["3"]["current"]), int(s[1].creature("p")["resources"]["sorcery_points"]["current"])], [1, 2])


func test_divine_intervention_and_blessed_healer() -> void:
	var ally := F.hero("a", [4, 5], {"hp": 3})
	var s := _duel(F.pc("cleric", "p", [4, 4], 10, {"prepared": ["bless"]}), {}, [ally])
	s[1].creature("p")["hp"] = 20
	var slots: Dictionary = s[1].creature("p")["slots"].duplicate(true)
	var r := _do(s, "cast", {"spell_id": "mass_healing_word", "slot_level": 3, "targets": ["a"], "intervention": true}, [2, 2])
	assert_true(r["ok"], r["reason"])
	assert_true(int(s[1].creature("a")["hp"]) > 3)
	assert_eq(s[1].creature("p")["slots"], slots, "bez slotu")
	assert_eq(int(s[1].creature("p")["turn"]["action"]), 0, "stojí akci")
	assert_false(_do(s, "cast", {"spell_id": "fireball", "slot_level": 3, "point": [6, 4], "intervention": true})["ok"])
	s[1].creature("p")["turn"]["action"] = 1
	s[1].creature("p")["hp"] = 20
	assert_true(_do(s, "cast", {"spell_id": "cure_wounds", "slot_level": 2, "targets": ["a"]}, [1, 1, 1, 1])["ok"])
	assert_eq(int(s[1].creature("p")["hp"]), 24, "Blessed Healer: 2 + kruh")


func test_natural_recovery_free_cast() -> void:
	var s := _duel(F.pc("druid", "p", [4, 4], 6, {"picks": {"land": ["land_arid"]}}))
	assert_eq(MagicAction.free_source(s[1].creature("p"), "fireball"), "res:natural_recovery_cast")
	assert_true(_do(s, "cast", {"spell_id": "burning_hands", "slot_level": 1, "point": [6, 4], "free": true}, [1, 1, 1, 10])["ok"])
	assert_eq(MagicAction.free_source(s[1].creature("p"), "fireball"), "", "jedno za dlouhý odpočinek, ať je to kterékoli")


func test_once_per_turn_strikes() -> void:
	var s := _duel(F.pc("cleric", "p", [4, 4], 7, {"picks": {"blessed_strikes": ["divine_strike"]}}), {"immune": ["radiant"]})
	var a := AttackAction.best_melee(s[1].creature("p"))
	var r := _hit(s, a, [15, 3, 6])
	assert_has(F.find(r["events"], EventTypes.DAMAGE_APPLIED)[0]["data"]["types"], "necrotic", "vybere, co na cíl platí")
	s = _duel(F.pc("cleric", "p", [4, 4], 7, {"cantrips": ["sacred_flame"], "picks": {"blessed_strikes": ["potent_spellcasting"]}}))
	assert_true(_do(s, "cast", {"spell_id": "sacred_flame", "targets": ["b"]}, [1, 4, 4])["ok"])
	assert_eq(_lost(s), 8 + Creature.amod(s[1].creature("p"), "wis"))


# --- Smrt a odpočinek ----------------------------------------------------------------------------------

func test_gift_of_the_protectors() -> void:
	var w := F.pc("warlock", "p", [4, 4], 9, {"picks": {"invocations": ["pact_of_the_tome", "gift_of_the_protectors", "devils_sight", "eldritch_mind", "armor_of_shadows", "mask_of_many_faces", "misty_visions"]}})
	assert_false(w.is_empty())
	var s := _duel(w, {}, [F.hero("a", [4, 5], {"hp": 5})])
	var ctx := ResolutionContext.new()
	ctx.group = "x"
	for want in [1, 0]:
		ctx.push_back([{"op": "dmg.apply", "target": "a", "source": "b", "parts": [{"amount": 7, "type": "fire"}]}])
		s[0].run(s[1], ctx)
		assert_eq(int(s[1].creature("a")["hp"]), want)


func test_short_rest_recovers_druid_slots_and_ranger_exhaustion() -> void:
	var core := ServerCore.new(tmp_dir("test_l610"), true, func(_c, _t): pass)
	core.log_enabled = false
	var camp = core.get_campaign("demo")
	var d := F.db()
	for cls in ["druid", "ranger"]:
		var ch: Dictionary = CharacterBuilder.build(F.auto_choices(cls, "human", 10), d)["character"]
		ch["id"] = cls
		for k in ch["slots"]:
			ch["slots"][k]["current"] = 0
		ch["conditions"] = [{"id": "exhaustion", "level": 2}]
		camp.state["characters"][cls] = ch
	var out: Dictionary = core.router.rest_result(camp, false, ["druid", "ranger"])
	assert_eq(int(out["druid"]["slots"]["5"]["current"]), 1, "Natural Recovery: 5 kruhů")
	assert_eq(int(out["druid"]["resources"]["natural_recovery_slots"]["current"]), 0)
	assert_eq([int(out["druid"]["conditions"][0]["level"]), int(out["ranger"]["conditions"][0]["level"])], [2, 1], "Tireless")
