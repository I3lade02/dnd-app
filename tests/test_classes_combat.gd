# test_classes_combat.gd – schopnosti povolání a druhů v souboji (Rage, Smite, Focus, Metamagic, Wild Shape, dech…).
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _duel(c: Dictionary, foe_over: Dictionary = {}, order: Array = [], extra: Array = [], mid: String = "bandit") -> Array:
	# [engine, stav]: „p“ (postava) proti „b“ (monstrum vedle ní, 100 HP, AC 10)
	var eng := F.engine()
	var foe := F.monster(mid, "b", [5, 4])
	foe.merge({"hp": 100, "hp_max": 100, "ac": 10}, true)
	foe.merge(foe_over, true)
	return [eng, F.start(eng, [c, foe] + extra, F.grid(), order)]


func _hit(s: Array, attack_id: String, forced: Array, over: Dictionary = {}) -> Dictionary:
	return F.act(s[0], s[1], "p", {"type": "attack", "attack_id": attack_id, "target_id": "b"}.merged(over, true), forced)


func _lost(s: Array, id: String = "b", from: int = 100) -> int:
	return from - int(s[1].creature(id)["hp"])


func _do(s: Array, t: String, over: Dictionary = {}, forced: Array = []) -> Dictionary:
	return F.act(s[0], s[1], "p", {"type": t}.merged(over, true), forced)


func _end(s: Array) -> Array:
	return F.settle(s[0], s[1], F.act(s[0], s[1], s[1].current_id(), {"type": "end_turn"}))


# --- Barbarian ---------------------------------------------------------------------------------

func test_rage_damage_resistance_and_end() -> void:
	var s := _duel(F.pc("barbarian", "p", [4, 4], 1))
	assert_true(_do(s, "rage")["ok"])
	assert_eq(int(s[1].creature("p")["resources"]["rage"]["current"]), 1)
	assert_true(_hit(s, "greataxe", [10, 6])["ok"])
	assert_eq(_lost(s), 6 + 2 + 2, "1d12 + Str + 2 za Rage")
	_end(s)
	assert_true(Creature.has_effect(s[1].creature("p"), "rage"), "zaútočil – Rage trvá")
	var hp := int(s[1].creature("p")["hp"])
	F.settle(s[0], s[1], F.act(s[0], s[1], "b", {"type": "attack", "attack_id": "scimitar", "target_id": "p"}, [19, 6]))
	assert_eq(hp - int(s[1].creature("p")["hp"]), 3, "6 + 1 na polovinu")
	_end(s)
	_end(s)
	assert_false(Creature.has_effect(s[1].creature("p"), "rage"), "kolo bez útoku – Rage skončí")


func test_rage_extend_and_no_casting() -> void:
	var c := F.pc("barbarian", "p", [4, 4], 1, {}, "tiefling")
	var s := _duel(c)
	_do(s, "rage")
	var r := F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "fire_bolt", "targets": ["b"]})
	assert_false(r["ok"], "v Rage nelze sesílat")
	_end(s)
	_end(s)
	assert_true(_do(s, "rage_extend")["ok"], "Rage v prvním tahu nekončí, jde prodloužit")
	_end(s)
	assert_true(Creature.has_effect(s[1].creature("p"), "rage"))


func test_reckless_and_frenzy() -> void:
	var s := _duel(F.pc("barbarian", "p", [4, 4], 3))
	_do(s, "rage")
	assert_true(_do(s, "reckless")["ok"])
	var r := _hit(s, "greataxe", [3, 12, 5, 4, 4])
	assert_true(r["ok"], r["reason"])
	assert_eq(_lost(s), 5 + 2 + 2 + 8, "výhoda (12) a Frenzy 2d6")
	_end(s)
	var ar := F.act(s[0], s[1], "b", {"type": "attack", "attack_id": "scimitar", "target_id": "p"}, [2, 18, 1])
	assert_eq(F.find(ar["events"], "attack_resolved")[0]["data"]["hit"], true, "nepřítel má výhodu")


# --- Paladin -----------------------------------------------------------------------------------

func test_lay_on_hands() -> void:
	var ally := F.hero("a", [4, 5], {"hp": 3})
	var s := _duel(F.pc("paladin", "p", [4, 4], 2), {}, [], [ally])
	assert_true(_do(s, "lay_on_hands", {"target_id": "a"})["ok"])
	assert_eq(int(s[1].creature("a")["hp"]), 13)
	assert_eq(int(s[1].creature("p")["resources"]["lay_on_hands"]["current"]), 0)
	assert_false(_do(s, "lay_on_hands", {"target_id": "a"})["ok"])


func test_divine_smite() -> void:
	var s := _duel(F.pc("paladin", "p", [4, 4], 2), {}, [], [], "zombie")
	var r := _hit(s, "longsword", [10, 4, 8, 8, 8], {"riders": ["divine_smite"]})
	assert_true(r["ok"], r["reason"])
	assert_eq(_lost(s), 4 + 2 + 24, "1d8 + Str a 3d8 proti nemrtvému")
	var p: Dictionary = s[1].creature("p")
	assert_eq(int(p["free_casts"]["divine_smite"]["current"]), 0, "první je zdarma")
	assert_eq(int(p["slots"]["1"]["current"]), 2)
	assert_eq(int(p["turn"]["bonus"]), 0)
	# Při minutí se nic neutratí
	_end(s)
	_end(s)
	_hit(s, "longsword", [2], {"riders": ["divine_smite"]})
	assert_eq(int(s[1].creature("p")["slots"]["1"]["current"]), 2)
	assert_eq(int(s[1].creature("p")["turn"]["bonus"]), 1)


func test_sacred_weapon() -> void:
	var s := _duel(F.pc("paladin", "p", [4, 4], 3), {"ac": 14})
	assert_true(_do(s, "sacred_weapon")["ok"])
	var r := _hit(s, "longsword", [8, 1])   # 8 + 4 + 2 (Cha 14) = 14
	assert_true(F.find(r["events"], "attack_resolved")[0]["data"]["hit"], "Charisma k zásahu")


# --- Bard --------------------------------------------------------------------------------------

func test_bardic_inspiration_turns_miss_to_hit() -> void:
	var bard := F.pc("bard", "p", [4, 4], 1)
	var ally := F.hero("a", [5, 5])
	var s := _duel(bard, {"ac": 16}, ["p", "a", "b"], [ally])
	assert_true(_do(s, "bardic_inspiration", {"target_id": "a"})["ok"])
	_end(s)
	var r := F.act(s[0], s[1], "a", {"type": "attack", "attack_id": "longsword", "target_id": "b"}, [8])   # 13 proti 16
	assert_true(r["pending"] != null, "nabídne kostku")
	r = F.answer(s[0], s[1], r["pending"], {"choice": "yes"}, [5, 4])
	assert_eq(_lost(s), 4 + 3)
	assert_false(Creature.has_effect(s[1].creature("a"), "bardic_inspiration"))


func test_cutting_words() -> void:
	var bard := F.pc("bard", "p", [4, 6], 3)
	var ally := F.hero("a", [5, 5])
	var s := _duel(bard, {}, ["b", "p", "a"], [ally])
	var r := F.act(s[0], s[1], "b", {"type": "attack", "attack_id": "scimitar", "target_id": "a"}, [14])   # 17 proti 16
	assert_true(r["pending"] != null, "bard může zasáhnout")
	r = F.answer(s[0], s[1], r["pending"], {"choice": "yes"}, [3])
	F.settle(s[0], s[1], r)
	assert_eq(int(s[1].creature("a")["hp"]), 20, "srazil zásah")
	assert_eq(int(s[1].creature("p")["turn"]["reaction"]), 0)


# --- Monk --------------------------------------------------------------------------------------

func test_monk_bonus_strike_and_flurry() -> void:
	var s := _duel(F.pc("monk", "p", [4, 4], 2))
	assert_true(_hit(s, "unarmed", [10, 6])["ok"])
	assert_eq(_lost(s), 6 + 3, "1d6 + Dex")
	assert_true(_hit(s, "unarmed", [10, 1], {"mode": "martial"})["ok"])
	assert_false(_hit(s, "unarmed", [10, 1], {"mode": "martial"})["ok"], "bonusová akce je jen jedna")
	_end(s)
	_end(s)
	assert_true(_hit(s, "unarmed", [10, 1], {"mode": "flurry"})["ok"])
	assert_true(_hit(s, "unarmed", [10, 1], {"mode": "flurry"})["ok"], "druhý úder bez další ceny")
	assert_false(_hit(s, "unarmed", [10, 1], {"mode": "flurry"})["ok"])
	assert_eq(int(s[1].creature("p")["resources"]["focus"]["current"]), 1)


func test_stunning_strike_and_open_hand() -> void:
	var s := _duel(F.pc("monk", "p", [4, 4], 5))
	var r := _hit(s, "unarmed", [10, 5, 1], {"riders": ["stunning_strike"]})
	assert_true(r["ok"], r["reason"])
	assert_true(Conditions.has(s[1].creature("b"), "stunned"))
	r = _hit(s, "unarmed", [10, 10, 5, 1], {"mode": "flurry", "riders": ["open_hand_topple"]})
	assert_true(r["ok"], r["reason"])
	assert_true(Conditions.has(s[1].creature("b"), "prone"))


func test_deflect_attacks() -> void:
	var s := _duel(F.pc("monk", "p", [4, 4], 3), {}, ["b", "p"])
	var hp := int(s[1].creature("p")["hp"])
	var r := F.act(s[0], s[1], "b", {"type": "attack", "attack_id": "scimitar", "target_id": "p"}, [18, 6])
	assert_true(r["pending"] != null)
	F.answer(s[0], s[1], r["pending"], {"choice": "deflect_attacks"}, [5])
	assert_eq(int(s[1].creature("p")["hp"]), hp, "7 zranění − (5 + Dex + 3)")


func test_patient_defense_and_step() -> void:
	var s := _duel(F.pc("monk", "p", [4, 4], 3))
	assert_true(_do(s, "patient_defense")["ok"])
	assert_true(Creature.has_effect(s[1].creature("p"), "dodge") and Creature.has_effect(s[1].creature("p"), "disengage"))
	_end(s)
	_end(s)
	var m := int(s[1].creature("p")["turn"]["move_left"])
	assert_true(_do(s, "step_of_the_wind")["ok"])
	assert_eq(int(s[1].creature("p")["turn"]["move_left"]), m * 2)


# --- Rogue -------------------------------------------------------------------------------------

func test_cunning_strike_costs_a_die() -> void:
	var ally := F.hero("a", [5, 5])
	var s := _duel(F.pc("rogue", "p", [4, 4], 5), {}, [], [ally])
	var r := _hit(s, "shortsword", [10, 1, 1, 1, 1], {"riders": ["cunning_trip"]})
	assert_true(r["ok"], r["reason"])
	assert_eq(_lost(s), 1 + 4 + 2, "Sneak Attack jen 2d6")
	assert_true(Conditions.has(s[1].creature("b"), "prone"), "neúspěšná záchrana Dex")


func test_uncanny_dodge() -> void:
	var s := _duel(F.pc("rogue", "p", [4, 4], 5), {}, ["b", "p"])
	var hp := int(s[1].creature("p")["hp"])
	var r := F.act(s[0], s[1], "b", {"type": "attack", "attack_id": "scimitar", "target_id": "p"}, [18, 6])
	F.answer(s[0], s[1], r["pending"], {"choice": "uncanny_dodge"})
	assert_eq(hp - int(s[1].creature("p")["hp"]), 3, "7 na polovinu")


# --- Ranger -----------------------------------------------------------------------------------

func test_hunters_mark_moves_after_kill() -> void:
	var b2 := F.monster("bandit", "b2", [5, 5])
	b2.merge({"hp": 50, "hp_max": 50, "ac": 10}, true)
	var s := _duel(F.pc("ranger", "p", [4, 4], 1), {"hp": 5, "hp_max": 5}, [], [b2])
	var cast := {"type": "cast", "spell_id": "hunters_mark", "slot_level": 1, "targets": ["b"], "free": true}
	assert_true(F.act(s[0], s[1], "p", cast)["ok"])
	assert_eq(int(s[1].creature("p")["free_casts"]["hunters_mark"]["current"]), 1)
	_hit(s, "scimitar", [10, 1, 4])
	assert_true(Creature.is_dead(s[1].creature("b")), "1 + Dex + 1d6")
	var mv := {"type": "cast", "spell_id": "hunters_mark", "targets": ["b2"], "repeat": true}
	assert_false(F.act(s[0], s[1], "p", mv)["ok"], "bonusová akce už je pryč")
	F.act(s[0], s[1], "p", {"type": "end_turn"})
	_end(s)
	var r := F.act(s[0], s[1], "p", mv)
	assert_true(r["ok"], r["reason"])
	assert_true(Creature.has_effect(s[1].creature("b2"), "mark"))
	assert_eq(int(s[1].creature("p")["free_casts"]["hunters_mark"]["current"]), 1, "přesun nic nestojí")


func test_hunter_prey_options() -> void:
	var s := _duel(F.pc("ranger", "p", [4, 4], 3, {"picks": {"hunters_prey": ["colossus_slayer"]}}), {"hp": 99})
	_hit(s, "scimitar", [10, 1, 8])
	assert_eq(_lost(s, "b", 99), 1 + 3 + 8, "Colossus Slayer 1d8")
	var b2 := F.monster("bandit", "b2", [5, 5])
	b2.merge({"hp": 50, "hp_max": 50, "ac": 10}, true)
	s = _duel(F.pc("ranger", "p", [4, 4], 3, {"picks": {"hunters_prey": ["horde_breaker"]}}), {}, [], [b2])
	assert_false(F.act(s[0], s[1], "p", {"type": "attack", "mode": "horde", "target_id": "b2"})["ok"])
	_hit(s, "scimitar", [10, 1])
	var r := F.act(s[0], s[1], "p", {"type": "attack", "mode": "horde", "target_id": "b2"}, [10, 1])
	assert_true(r["ok"], r["reason"])
	assert_true(int(s[1].creature("b2")["hp"]) < 50)


# --- Sorcerer -------------------------------------------------------------------------------------

func _sorc(level: int, mm: Array, spells: Array = []) -> Dictionary:
	var c := F.pc("sorcerer", "p", [4, 4], level, {"picks": {"metamagic": mm}} if level >= 2 else {})
	for x in spells:
		if not c["spells"].has(x):
			c["spells"].append(x)
	return c


func test_metamagic_quickened_and_twinned() -> void:
	var b2 := F.monster("bandit", "b2", [6, 5])
	var s := _duel(_sorc(3, ["metamagic_quickened", "metamagic_twinned"], ["hold_person", "fire_bolt"]), {}, [], [b2])
	var r := F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "fire_bolt", "targets": ["b"], "metamagic": "quickened"}, [15, 5])
	assert_true(r["ok"], r["reason"])
	var p: Dictionary = s[1].creature("p")
	assert_eq([int(p["turn"]["action"]), int(p["turn"]["bonus"]), int(p["resources"]["sorcery_points"]["current"])], [1, 0, 1])
	r = F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "hold_person", "slot_level": 2, "targets": ["b", "b2"], "metamagic": "twinned"}, [1, 1])
	assert_true(r["ok"], r["reason"])
	assert_true(Conditions.has(s[1].creature("b"), "paralyzed") and Conditions.has(s[1].creature("b2"), "paralyzed"), "dva cíle slotem 2. kruhu")
	r = F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "fire_bolt", "targets": ["b"], "metamagic": "distant"})
	assert_false(r["ok"], "neumí")


func test_metamagic_heightened_and_careful() -> void:
	var ally := F.hero("a", [5, 5])
	var s := _duel(_sorc(3, ["metamagic_heightened", "metamagic_careful"], ["shatter"]), {}, [], [ally])
	var r := F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "shatter", "slot_level": 2, "point": [5, 5], "metamagic": "careful"}, [8, 8, 8, 1])
	assert_true(r["ok"], r["reason"])
	assert_eq(int(s[1].creature("a")["hp"]), 20, "spojenec chráněn")
	assert_eq(_lost(s), 24)


func test_innate_sorcery_and_font_of_magic() -> void:
	var s := _duel(_sorc(3, ["metamagic_quickened", "metamagic_careful"], ["fire_bolt"]), {"pos": [8, 4]})
	assert_true(_do(s, "innate_sorcery")["ok"])
	assert_eq(MagicAction.save_dc({}, s[1].creature("p")), int(s[1].creature("p")["spellcasting"]["dc"]) + 1)
	F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "fire_bolt", "targets": ["b"]}, [1, 15, 5])
	assert_eq(_lost(s), 5, "výhoda na útok kouzlem")
	assert_false(_do(s, "slot_to_points")["ok"], "body plné")
	_end(s)
	_end(s)
	assert_false(_do(s, "points_to_slot")["ok"], "sloty plné")
	F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "magic_missile" if s[1].creature("p")["spells"].has("magic_missile") else "chromatic_orb", "slot_level": 1, "targets": ["b"]})
	assert_true(_do(s, "points_to_slot")["ok"])
	assert_eq(int(s[1].creature("p")["slots"]["1"]["current"]), 4)
	assert_eq(int(s[1].creature("p")["resources"]["sorcery_points"]["current"]), 1)
	assert_true(_do(s, "slot_to_points")["ok"])
	assert_eq(int(s[1].creature("p")["resources"]["sorcery_points"]["current"]), 2)


func test_chromatic_orb_type() -> void:
	var s := _duel(_sorc(3, ["metamagic_quickened", "metamagic_careful"]), {"immune": ["acid"], "pos": [8, 4]})
	var r := F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "chromatic_orb", "slot_level": 1, "targets": ["b"], "damage_type": "acid"}, [15, 1, 2, 3])
	assert_true(r["ok"], r["reason"])
	assert_eq(_lost(s), 0, "imunní vůči kyselině")
	_end(s)
	_end(s)
	F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "chromatic_orb", "slot_level": 1, "targets": ["b"], "damage_type": "cold"}, [15, 1, 2, 3])
	assert_eq(_lost(s), 6)


# --- Warlock --------------------------------------------------------------------------------------

func test_eldritch_blast_invocations() -> void:
	var c := F.pc("warlock", "p", [4, 4], 5, {"cantrips": ["eldritch_blast"], "picks": {"invocations": ["agonizing_blast", "repelling_blast"]}})
	assert_false(c.is_empty())
	var s := _duel(c, {"pos": [6, 4]})
	var r := F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "eldritch_blast", "targets": ["b"]}, [15, 1, 15, 2])
	assert_true(r["ok"], r["reason"])
	var cha := Creature.amod(s[1].creature("p"), "cha")
	assert_eq(_lost(s), 1 + 2 + 2 * cha, "dva paprsky na týž cíl, +Cha ke každému")
	assert_eq(int(s[1].creature("b")["pos"][0]), 10, "dvakrát odstrčen o 10 stop")


func test_hellish_rebuke_and_dark_ones_blessing() -> void:
	var c := F.pc("warlock", "p", [4, 4], 3)
	c["spells"].append("hellish_rebuke")
	var s := _duel(c, {"hp": 6, "hp_max": 100}, ["b", "p"])
	var r := F.act(s[0], s[1], "b", {"type": "attack", "attack_id": "scimitar", "target_id": "p"}, [18, 1])
	assert_true(r["pending"] != null, "odveta")
	r = F.answer(s[0], s[1], r["pending"], {"choice": "hellish_rebuke"}, [5, 5, 5, 1])
	F.settle(s[0], s[1], r)
	assert_true(Creature.is_dead(s[1].creature("b")))
	assert_eq(int(s[1].creature("p")["temp_hp"]), Creature.amod(s[1].creature("p"), "cha") + 3, "Dark One's Blessing")


func test_pact_blade_and_eldritch_smite() -> void:
	var c := F.pc("warlock", "p", [4, 4], 5, {"picks": {"invocations": ["pact_of_the_blade", "eldritch_smite", "thirsting_blade"]}})
	var s := _duel(c)
	var cha := Creature.amod(c, "cha")
	var r := _hit(s, "pact_blade", [10, 3, 3, 1, 1, 1, 1], {"riders": ["eldritch_smite"]})
	assert_true(r["ok"], r["reason"])
	assert_eq(_lost(s), 6 + cha + 4, "2d6 + Cha + 4d8 (slot 3. kruhu)")
	assert_true(Conditions.has(s[1].creature("b"), "prone"))
	assert_true(_hit(s, "pact_blade", [10, 10, 1, 1])["ok"], "Thirsting Blade")


func test_hex_and_at_will() -> void:
	var c := F.pc("warlock", "p", [4, 4], 2, {"cantrips": ["eldritch_blast"], "picks": {"invocations": ["armor_of_shadows"]}, "prepared": ["hex"], "inventory": []})
	var s := _duel(c, {"pos": [8, 4]})
	assert_true(F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "hex", "slot_level": 1, "targets": ["b"]})["ok"])
	F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "eldritch_blast", "targets": ["b"]}, [15, 1, 6])
	assert_eq(_lost(s), 9, "1d10 + 1d6 za Hex + Cha (Agonizing Blast)")
	_end(s)
	_end(s)
	var r := F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "mage_armor", "slot_level": 1, "targets": ["p"], "free": true})
	assert_true(r["ok"], r["reason"])
	assert_eq(int(s[1].creature("p")["slots"]["1"]["current"]), 1, "Armor of Shadows nestojí slot")


# --- Druid ---------------------------------------------------------------------------------------

func test_wild_shape() -> void:
	var s := _duel(F.pc("druid", "p", [4, 4], 2))
	assert_false(_do(s, "wild_shape", {"form": "brown_bear"})["ok"], "CR 1 je moc")
	var r := _do(s, "wild_shape", {"form": "wolf"})
	assert_true(r["ok"], r["reason"])
	var p: Dictionary = s[1].creature("p")
	assert_eq(int(p["temp_hp"]), 2)
	assert_eq(int(p["speed"]), 40)
	assert_eq(str(p["attacks"][0]["id"]), "bite")
	assert_false(F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "acid_splash", "targets": ["b"]})["ok"], "ve zvířecí podobě nelze sesílat")
	assert_true(_hit(s, "bite", [10, 3])["ok"])
	_end(s)
	_end(s)
	assert_true(_do(s, "wild_shape_end")["ok"])
	p = s[1].creature("p")
	assert_eq(int(p["speed"]), 30)
	assert_true(p["spells"].size() > 0)
	# Shozen na 0 HP: podoba končí
	_end(s)
	_end(s)
	_do(s, "wild_shape", {"form": "wolf"})
	s[0].emit(s[1], ResolutionContext.new(), EventTypes.TEMP_HP_SET, {"target_id": "p", "temp": 0, "before": 2})
	_end(s)
	s[1].creature("p")["hp"] = 1
	# Vlk předtím banditu srazil k zemi – útočí s nevýhodou, proto dvě d20
	F.settle(s[0], s[1], F.act(s[0], s[1], "b", {"type": "attack", "attack_id": "scimitar", "target_id": "p"}, [19, 19, 1]))
	assert_eq(str(s[1].creature("p").get("shape", "")), "", "v bezvědomí je zpět ve své podobě")


func test_lands_aid() -> void:
	var ally := F.hero("a", [6, 5], {"hp": 5})
	var s := _duel(F.pc("druid", "p", [4, 4], 3), {}, [], [ally])
	var r := F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "lands_aid", "point": [5, 5]}, [4, 4, 1, 3, 3])
	assert_true(r["ok"], r["reason"])
	assert_eq(_lost(s), 8)
	assert_eq(int(s[1].creature("a")["hp"]), 11, "5 + 2d6")
	assert_eq(int(s[1].creature("p")["resources"]["wild_shape"]["current"]), 1)


# --- Fighter, Cleric ----------------------------------------------------------------------------

func test_sear_undead() -> void:
	var s := _duel(F.pc("cleric", "p", [4, 4], 5), {}, [], [], "zombie")
	var r := F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "turn_undead", "point": [4, 4]}, [1, 8, 8, 8])
	assert_true(r["ok"], r["reason"])
	assert_true(_lost(s) >= 8, "Sear Undead zraní")
	assert_true(Conditions.has(s[1].creature("b"), "frightened"), "a odvrátí")


func test_tactical_shift() -> void:
	var c := F.pc("fighter", "p", [4, 4], 5)
	c["hp"] = 5
	var s := _duel(c)
	var m := int(s[1].creature("p")["turn"]["move_left"])
	assert_true(_do(s, "second_wind")["ok"])
	assert_eq(int(s[1].creature("p")["turn"]["move_left"]), m + int(m / 2))


# --- Druhy ----------------------------------------------------------------------------------------

func test_dragonborn_breath_replaces_one_attack() -> void:
	var c := F.pc("fighter", "p", [4, 4], 5, {"lineage": "white"}, "dragonborn")
	var s := _duel(c)
	var r := F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "breath_cone", "point": [7, 4]}, [5, 5, 1])
	assert_true(r["ok"], r["reason"])
	assert_eq(_lost(s), 10, "2d10 na 5. úrovni")
	assert_eq(F.find(r["events"], "damage_applied")[0]["data"]["types"], ["cold"])
	assert_eq(int(s[1].creature("p")["turn"]["attacks_left"]), 1, "druhý útok zbývá")
	assert_true(_hit(s, "greatsword", [15, 1, 1])["ok"])


func test_goliath_gifts() -> void:
	var s := _duel(F.pc("fighter", "p", [4, 4], 1, {"lineage": "hill"}, "goliath"))
	_hit(s, "greatsword", [12, 1, 1], {"riders": ["hills_tumble"]})
	assert_true(Conditions.has(s[1].creature("b"), "prone"))
	assert_eq(int(s[1].creature("p")["resources"]["giant_ancestry"]["current"]), 1)
	s = _duel(F.pc("fighter", "p", [4, 4], 1, {"lineage": "stone"}, "goliath"), {}, ["b", "p"])
	var hp := int(s[1].creature("p")["hp"])
	var r := F.act(s[0], s[1], "b", {"type": "attack", "attack_id": "scimitar", "target_id": "p"}, [18, 6])
	F.answer(s[0], s[1], r["pending"], {"choice": "stones_endurance"}, [3])
	assert_eq(hp - int(s[1].creature("p")["hp"]), maxi(0, 7 - 3 - Creature.amod(s[1].creature("p"), "con")))
	s = _duel(F.pc("fighter", "p", [4, 4], 5, {"lineage": "cloud"}, "goliath"))
	r = F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "clouds_jaunt", "point": [4, 9]})
	assert_true(r["ok"], r["reason"])
	assert_eq(s[1].creature("p")["pos"], [4, 9])
	_end(s)
	_end(s)
	assert_true(_do(s, "large_form")["ok"])


# --- Kouzla se zbraní a podpora -------------------------------------------------------------------

func test_true_strike_and_shillelagh() -> void:
	var c := F.pc("druid", "p", [4, 4], 1, {"cantrips": ["shillelagh"]})
	var s := _duel(c)
	assert_false(_hit(s, "quarterstaff_shillelagh", [10, 1])["ok"], "nejdřív seslat")
	assert_true(F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "shillelagh", "targets": ["p"]})["ok"])
	assert_true(_hit(s, "quarterstaff_shillelagh", [10, 8])["ok"])
	assert_eq(_lost(s), 8 + Creature.amod(c, "wis"))
	c = F.pc("wizard", "p", [4, 4], 5, {"cantrips": ["true_strike"]})
	s = _duel(c)
	assert_true(_hit(s, "dagger_true_strike", [10, 4, 6])["ok"])
	assert_eq(_lost(s), 4 + Creature.amod(c, "int") + 6)
	assert_eq(int(s[1].creature("p")["turn"]["action"]), 0)


func test_haste_action() -> void:
	var c := F.pc("fighter", "p", [4, 4], 1)
	var w := F.pc("sorcerer", "w", [4, 6], 5)
	w["spells"].append("haste")
	var s := _duel(c, {}, ["w", "p", "b"], [w])
	assert_true(F.act(s[0], s[1], "w", {"type": "cast", "spell_id": "haste", "slot_level": 3, "targets": ["p"]})["ok"])
	_end(s)
	var p: Dictionary = s[1].creature("p")
	assert_eq(Creature.current_speed(p), 60)
	assert_true(_hit(s, "greatsword", [10, 1, 1])["ok"])
	assert_false(_hit(s, "greatsword", [10, 1, 1])["ok"])
	assert_true(_hit(s, "greatsword", [10, 1, 1], {"mode": "haste"})["ok"], "útok navíc z Haste")
	assert_false(F.act(s[0], s[1], "p", {"type": "dash", "as_haste": true})["ok"], "akce z Haste je pryč")


func test_mirror_image_and_bane() -> void:
	var c := F.pc("sorcerer", "p", [4, 4], 3)
	c["spells"].append_array(["mirror_image", "bane"])
	var s := _duel(c)
	F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "mirror_image", "slot_level": 2, "targets": ["p"]})
	_end(s)
	var hp := int(s[1].creature("p")["hp"])
	F.settle(s[0], s[1], F.act(s[0], s[1], "b", {"type": "attack", "attack_id": "scimitar", "target_id": "p"}, [19, 6, 1, 1]))
	assert_eq(int(s[1].creature("p")["hp"]), hp, "strefil obraz")
	assert_eq(int(Creature.effects_of(s[1].creature("p"), "mirror_image")[0]["value"]), 2)


func test_metamagic_subtle_transmuted_extended() -> void:
	var s := _duel(_sorc(3, ["metamagic_subtle", "metamagic_transmuted"], ["fire_bolt", "scorching_ray", "chromatic_orb", "blur"]), {"pos": [9, 4]})
	var p: Dictionary = s[1].creature("p")
	s[1].data["zones"] = {"z": {"id": "z", "name": "Silence", "cells": [[4, 4]], "silence": true, "source_id": "b", "spell_id": "silence"}}
	if Zones.in_silence(s[1], p):
		assert_false(F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "fire_bolt", "targets": ["b"]})["ok"])
	s[1].creature("b")["resist"] = ["fire"]
	var r := F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "fire_bolt", "targets": ["b"], "metamagic": "subtle"}, [15, 8])
	assert_true(r["ok"], str(r["reason"]))
	assert_eq(_lost(s), 4, "odolnost proti ohni")
	s[1].data["zones"] = {}
	p["turn"]["action"] = 1
	assert_false(F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "chromatic_orb", "slot_level": 1, "targets": ["b"], "damage_type": "acid", "metamagic": "transmuted"})["ok"], "typ si vybíráš tak jako tak")
	assert_false(F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "fire_bolt", "targets": ["b"], "damage_type": "force", "metamagic": "transmuted"})["ok"])
	r = F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "fire_bolt", "targets": ["b"], "damage_type": "cold", "metamagic": "transmuted"}, [15, 8])
	assert_true(r["ok"], str(r["reason"]))
	assert_eq([_lost(s), int(p["resources"]["sorcery_points"]["current"])], [12, 1], "chlad projde celý")
	s = _duel(_sorc(3, ["metamagic_extended", "metamagic_subtle"], ["fire_bolt", "blur"]), {"pos": [9, 4]})
	assert_false(F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "fire_bolt", "targets": ["b"], "metamagic": "extended"})["ok"])
	assert_true(F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "blur", "slot_level": 2, "targets": ["p"], "metamagic": "extended"})["ok"])
	assert_eq(s[0].save_mode(s[1], s[1].creature("p"), "con", "", false, {"label": "Koncentrace"})["mode"], "adv")


func test_metamagic_empowered_and_seeking() -> void:
	var s := _duel(_sorc(3, ["metamagic_empowered", "metamagic_seeking"], ["fire_bolt", "shatter"]), {"pos": [9, 4]})
	var p: Dictionary = s[1].creature("p")
	var cha := Creature.amod(p, "cha")
	assert_true(cha >= 2)
	var r := F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "shatter", "slot_level": 2, "point": [9, 4], "empowered": true}, [1, 7, 4, 8, 8, 1])
	assert_true(r["ok"], str(r["reason"]))
	assert_eq([_lost(s), int(p["resources"]["sorcery_points"]["current"])], [23, 2], "1 a 4 se hodí znovu")
	p["turn"]["action"] = 1
	r = F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "fire_bolt", "targets": ["b"], "empowered": true}, [2])
	assert_eq(r["pending"].prompt["kind"], "seeking_spell")
	var before := int(s[1].creature("b")["hp"])
	r = F.answer(s[0], s[1], r["pending"], {"choice": "yes"}, [15, 9])
	assert_eq([before - int(s[1].creature("b")["hp"]), int(p["resources"]["sorcery_points"]["current"])], [9, 1], "druhý hod trefil, devítka se nepřehazuje")
	p["turn"]["action"] = 1
	r = F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "fire_bolt", "targets": ["b"]}, [2])
	r = F.answer(s[0], s[1], r["pending"], {"choice": "no"})
	assert_eq([F.find(r["events"], EventTypes.ROLL).size(), F.find(r["events"], EventTypes.ATTACK_RESOLVED)[0]["data"]["hit"]], [0, false])


func test_roll_record_keeps_every_die() -> void:
	# Úprava hodu DM přehrává akci podle záznamu všech kostek, i těch mimo hody.
	var s := _duel(_sorc(3, ["metamagic_empowered", "metamagic_seeking"], ["fire_bolt", "shatter"]), {"pos": [9, 4]})
	var r := F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "shatter", "slot_level": 2, "point": [9, 4], "empowered": true}, [1, 7, 8, 5, 12])
	var rolls := F.find(r["events"], EventTypes.ROLL)
	assert_eq(s[0].rolled["values"], [1, 7, 8, 5, 12])
	assert_eq(rolls.map(func(e): return int(s[0].rolled["at"][e["data"]["roll_id"]])), [0, 4], "zranění od začátku, záchrana až za přehozem")
