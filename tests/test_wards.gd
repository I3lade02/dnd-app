# test_wards.gd – Sanctuary, Warding Bond a Life Bond: věci, které dřív hlídal DM ručně.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _cleric(cid: String, pos: Array, spells: Array) -> Dictionary:
	var c := F.pc("cleric", cid, pos, 5)
	c["controller"] = "u_" + cid
	c["hp"] = 40
	c["hp_max"] = 40
	c["spells"] = c["spells"].filter(func(s): return not spells.has(s)) + spells
	return c


func _guarded() -> Array:
	# Klerik c chrání hrdinu a; goblin g stojí vedle obou.
	var eng := F.engine()
	var g := F.monster("goblin_warrior", "g", [5, 4])
	g["hp"] = 60
	g["hp_max"] = 60
	var s := [eng, F.start(eng, [_cleric("c", [5, 5], ["sanctuary", "warding_bond", "guiding_bolt", "fireball"]), F.hero("a", [4, 4], {"hp": 40, "hp_max": 40}), g],
		F.grid(40, 12), ["c", "g", "a"])]
	var r := F.act(eng, s[1], "c", {"type": "cast", "spell_id": "sanctuary", "slot_level": 1, "targets": ["a"]})
	assert_true(r["ok"], str(r["reason"]))
	assert_eq(Creature.effects_of(s[1].creature("a"), "sanctuary").size(), 1)
	F.act(eng, s[1], "c", {"type": "end_turn"})
	return s


func _swing(s: Array, tid: String, forced: Array) -> Dictionary:
	return F.act(s[0], s[1], "g", {"type": "attack", "attack_id": s[1].creature("g")["attacks"][0]["id"], "target_id": tid}, forced)


func test_sanctuary_turns_the_attacker_away() -> void:
	var s := _guarded()
	var r := _swing(s, "a", [1])
	assert_true(r["ok"], str(r["reason"]))
	assert_eq(F.find(r["events"], EventTypes.ATTACK_DECLARED).size(), 0, "útok se nekoná")
	assert_eq([int(s[1].creature("a")["hp"]), int(s[1].creature("g")["turn"]["action"])], [40, 1], "akce zůstává")
	r = _swing(s, "a", [20, 20])
	assert_false(r["ok"], "na stejný cíl už v tomhle tahu ne")
	assert_true(str(r["reason"]).contains("Sanctuary"))
	assert_true(_swing(s, "c", [15, 4])["ok"], "na jiného ano")
	assert_eq(int(s[1].creature("g")["turn"]["action"]), 0)


func test_sanctuary_save_lets_the_attack_through() -> void:
	var s := _guarded()
	var r := _swing(s, "a", [20, 19, 4])
	assert_eq(F.find(r["events"], EventTypes.ATTACK_DECLARED).size(), 1)
	assert_true(int(s[1].creature("a")["hp"]) < 40)
	assert_eq(Creature.effects_of(s[1].creature("a"), "sanctuary").size(), 1, "ochrana trvá dál")


func test_sanctuary_ends_when_the_warded_attacks() -> void:
	var s := _guarded()
	F.act(s[0], s[1], "g", {"type": "end_turn"})
	var r := F.act(s[0], s[1], "a", {"type": "attack", "attack_id": "longsword", "target_id": "g"}, [2])
	assert_true(r["ok"], str(r["reason"]))
	assert_eq(Creature.effects_of(s[1].creature("a"), "sanctuary").size(), 0)


func test_sanctuary_and_spells() -> void:
	var s := _guarded()
	var m := _cleric("m", [10, 5], ["guiding_bolt", "fireball", "bless"])
	var eng: RulesEngine = s[0]
	m["side"] = "enemy"
	var a: Dictionary = s[1].creature("a").duplicate(true)
	var st := F.start(eng, [m, a], F.grid(40, 12), ["m", "a"])
	var slots := int(st.creature("m")["slots"]["1"]["current"])
	var r := F.act(eng, st, "m", {"type": "cast", "spell_id": "guiding_bolt", "slot_level": 1, "targets": ["a"]}, [1])
	F.settle(eng, st, r)
	assert_eq([int(st.creature("a")["hp"]), int(st.creature("m")["slots"]["1"]["current"]), int(st.creature("m")["turn"]["action"])], [40, slots, 1], "kouzlo se nekoná a nic nestojí")
	assert_false(F.act(eng, st, "m", {"type": "cast", "spell_id": "guiding_bolt", "slot_level": 1, "targets": ["a"]})["ok"])
	r = F.act(eng, st, "m", {"type": "cast", "spell_id": "fireball", "slot_level": 3, "point": [4, 4]})
	assert_true(r["ok"], str(r["reason"]))
	F.settle(eng, st, r)
	assert_true(int(st.creature("a")["hp"]) < 40, "plošné kouzlo ochrana nezastaví")


func test_sanctuary_on_self_survives_its_own_casting() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_cleric("c", [5, 5], ["sanctuary", "bless"])], F.grid(12, 12), ["c"])
	F.act(eng, st, "c", {"type": "cast", "spell_id": "sanctuary", "slot_level": 1, "targets": ["c"]})
	assert_eq(Creature.effects_of(st.creature("c"), "sanctuary").size(), 1)
	var r := F.act(eng, st, "c", {"type": "cast", "spell_id": "sacred_flame", "targets": ["c"]})
	F.act(eng, st, "c", {"type": "end_turn"})
	r = F.act(eng, st, "c", {"type": "cast", "spell_id": "bless", "slot_level": 1, "targets": ["c"]})
	assert_true(r["ok"], str(r["reason"]))
	assert_eq(Creature.effects_of(st.creature("c"), "sanctuary").size(), 0, "další kouzlo ji ukončí")


func _bond() -> Array:
	var eng := F.engine()
	var g := F.monster("goblin_warrior", "g", [3, 4])
	var st := F.start(eng, [_cleric("c", [5, 5], ["warding_bond"]), F.hero("a", [4, 4], {"hp": 40, "hp_max": 40}), g, _cleric("d", [6, 6], ["warding_bond"])],
		F.grid(40, 12), ["c", "g", "a", "d"])
	var ac := Creature.current_ac(st.creature("a"))
	var r := F.act(eng, st, "c", {"type": "cast", "spell_id": "warding_bond", "slot_level": 2, "targets": ["a"]})
	assert_true(r["ok"], str(r["reason"]))
	assert_eq(Creature.current_ac(st.creature("a")), ac + 1)
	return [eng, st]


func test_warding_bond_shares_damage() -> void:
	var s := _bond()
	F.act(s[0], s[1], "c", {"type": "end_turn"})
	var r := _swing(s, "a", [18, 5])
	assert_true(r["ok"], str(r["reason"]))
	var lost := 40 - int(s[1].creature("a")["hp"])
	assert_eq(lost, 3, "5 + 2 = 7 sečných, půlka je 3")
	assert_eq(int(s[1].creature("c")["hp"]), 40 - lost, "klerik utrží totéž")


func test_warding_bond_breaks() -> void:
	var s := _bond()
	F.act(s[0], s[1], "c", {"type": "end_turn"})
	F.act(s[0], s[1], "g", {"type": "end_turn"})
	assert_false(F.act(s[0], s[1], "a", {"type": "cast", "spell_id": "warding_bond", "slot_level": 2, "targets": ["a"]})["ok"])
	F.act(s[0], s[1], "a", {"type": "end_turn"})
	# Nové pouto na jednoho z dvojice (tady na sesilatele prvního) to staré ruší
	F.act(s[0], s[1], "d", {"type": "cast", "spell_id": "warding_bond", "slot_level": 2, "targets": ["c"]})
	assert_eq([Creature.effects_of(s[1].creature("a"), "warding_bond").size(), Creature.effects_of(s[1].creature("c"), "warding_bond").size()], [0, 1])
	# Vzdálenost nad 60 stop ho přetrhne
	s[1].creature("d")["pos"] = [30, 6]
	F.act(s[0], s[1], "d", {"type": "end_turn"})
	assert_eq(Creature.effects_of(s[1].creature("c"), "warding_bond").size(), 0)


func test_life_bond() -> void:
	var eng := F.engine()
	var a := F.hero("a", [4, 4], {"hp": 10, "hp_max": 40, "char_id": "ch_a"})
	var h := F.monster("otherworldly_steed", "h", [5, 4])
	h["companion_of"] = "ch_a"
	h["side"] = "party"
	h["hp_max"] = 30
	h["hp"] = 5
	var st := F.start(eng, [_cleric("c", [3, 4], ["cure_wounds"]), a, h], F.grid(20, 12), ["c", "a", "h"])
	var r := F.act(eng, st, "c", {"type": "cast", "spell_id": "cure_wounds", "slot_level": 1, "targets": ["a"]})
	F.settle(eng, st, r)
	var got := int(st.creature("a")["hp"]) - 10
	assert_true(got > 0)
	assert_eq(int(st.creature("h")["hp"]), 5 + got, "oř se léčí o stejně")
