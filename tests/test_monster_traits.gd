# test_monster_traits.gd – vlastnosti monster, které dřív hlídal DM: smrad, zuřivost, hoření, vysátá Síla, kletba, prohození…
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func test_stench() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("x", [1, 1]), F.monster("ghast", "gh", [5, 4]), F.hero("a", [4, 4])], F.grid(20, 12), ["x", "a", "gh"])
	var r := F.act(eng, st, "x", {"type": "end_turn"}, [2])
	F.settle(eng, st, r)
	assert_true(Conditions.has(st.creature("a"), "poisoned"), "neúspěch: Poisoned")
	F.act(eng, st, "a", {"type": "end_turn"})
	F.act(eng, st, "gh", {"type": "end_turn"})
	assert_true(Conditions.has(st.creature("a"), "poisoned"), "drží do začátku dalšího tahu")
	r = F.act(eng, st, "x", {"type": "end_turn"}, [19])
	F.settle(eng, st, r)
	assert_false(Conditions.has(st.creature("a"), "poisoned"), "úspěch")
	F.act(eng, st, "a", {"type": "end_turn"})
	F.act(eng, st, "gh", {"type": "end_turn"})
	r = F.act(eng, st, "x", {"type": "end_turn"}, [1])
	assert_eq(F.find(r["events"], EventTypes.ROLL).size(), 0, "podruhé už nehází")


func test_rampage() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.monster("gnoll_warrior", "g", [5, 4]), F.hero("a", [4, 4], {"hp": 40, "hp_max": 40}), F.hero("b", [8, 4])], F.grid(20, 12), ["g", "a", "b"])
	assert_false(F.act(eng, st, "g", {"type": "rampage"})["ok"], "nikoho nezranil")
	st.creature("a")["hp"] = 20
	assert_true(F.act(eng, st, "g", {"type": "attack", "attack_id": "rend", "target_id": "a"}, [15, 3])["ok"])
	st.creature("g")["turn"]["move_left"] = 0
	var r := F.act(eng, st, "g", {"type": "rampage"})
	assert_true(r["ok"], str(r["reason"]))
	assert_eq([int(st.creature("g")["turn"]["move_left"]), int(st.creature("g")["turn"]["bonus"])], [15, 0])
	F.settle(eng, st, F.act(eng, st, "g", {"type": "move", "to": [7, 4]}))
	assert_false(F.act(eng, st, "g", {"type": "attack", "attack_id": "bone_bow", "target_id": "b"})["ok"], "jen zblízka")
	r = F.act(eng, st, "g", {"type": "attack", "attack_id": "rend", "target_id": "b"}, [15, 3])
	assert_true(r["ok"], str(r["reason"]))
	assert_false(F.act(eng, st, "g", {"type": "attack", "attack_id": "rend", "target_id": "b"})["ok"])
	assert_false(F.act(eng, st, "g", {"type": "rampage"})["ok"], "1/den")


func _duel(mid: String, mpos: Array = [5, 4], over: Dictionary = {}, g: Dictionary = {}) -> Array:
	# Monstrum m proti hrdinovi a na [4, 4]; začíná monstrum.
	var eng := F.engine()
	return [eng, F.start(eng, [F.monster(mid, "m", mpos), F.hero("a", [4, 4], {"hp": 60, "hp_max": 60}.merged(over, true))], g if not g.is_empty() else F.grid(30, 12), ["m", "a"])]


func _hit(s: Array, attack_id: String, forced: Array, tid: String = "a") -> Dictionary:
	var r := F.act(s[0], s[1], "m", {"type": "attack", "attack_id": attack_id, "target_id": tid}, forced)
	assert_true(r["ok"], str(r["reason"]))
	F.settle(s[0], s[1], r)
	return r


func test_burning_and_putting_it_out() -> void:
	var s := _duel("fire_elemental")
	_hit(s, "burn", [15, 3, 3])
	var a: Dictionary = s[1].creature("a")
	assert_true(MonsterTraits.is_burning(a))
	assert_eq(int(a["hp"]), 51)
	F.settle(s[0], s[1], F.act(s[0], s[1], "m", {"type": "end_turn"}, [6, 2]))
	a = s[1].creature("a")
	assert_eq(int(a["hp"]), 51 - 6 - 2, "aura na konci tahu živlu a hoření na začátku jeho tahu")
	assert_eq(Creature.effects_of(a, "start_turn_damage").size(), 1, "hoření se nesčítá")
	var r := F.act(s[0], s[1], "a", {"type": "extinguish"})
	assert_true(r["ok"], str(r["reason"]))
	a = s[1].creature("a")
	assert_eq([MonsterTraits.is_burning(a), Conditions.has(a, "prone"), int(a["turn"]["action"])], [false, true, 0])
	assert_false(F.act(s[0], s[1], "a", {"type": "extinguish"})["ok"])


func test_strength_drain() -> void:
	var s := _duel("shadow")
	_hit(s, "draining_swipe", [15, 3])
	var a: Dictionary = s[1].creature("a")
	var lost := 16 - Creature.str_score(a)
	assert_true(lost >= 1 and lost <= 4)
	assert_eq(Creature.save_bonus(a, "str"), 5 + Ability.mod(16 - lost) - 3)
	s[0].add_effect(s[1], ResolutionContext.new(), "a", "str_drain", {"name": "x", "value": 6, "source_id": "m", "ends": {"type": "long"}})
	a = s[1].creature("a")
	assert_eq(Creature.str_shift(a), Ability.mod(16 - lost - 6) - 3)
	F.act(s[0], s[1], "m", {"type": "end_turn"})
	var r := F.act(s[0], s[1], "a", {"type": "attack", "attack_id": "longsword", "target_id": "m"}, [10])
	var roll: Dictionary = F.find(r["events"], EventTypes.ROLL)[0]["data"]
	assert_eq(int(roll["modifier"]), 5 + Creature.str_shift(a), "útok Silou je slabší")


func test_strength_drain_kills() -> void:
	var s := _duel("shadow", [5, 4], {"abilities": {"str": 1, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 10}})
	_hit(s, "draining_swipe", [15, 3])
	assert_true(Creature.is_dead(s[1].creature("a")))


func test_shadow_stealth_needs_shadow() -> void:
	var g := F.grid(30, 12)
	var s := _duel("shadow", [5, 4], {}, g)
	var act := {"type": "hide", "as_bonus": true}
	assert_true(str(F.act(s[0], s[1], "m", act)["reason"]).contains("přítmí"))
	assert_true(StandardActions.bonus_allowed(s[1].creature("m"), "hide"))
	s[1].data["grid"]["light"] = {"ambient": "dim", "sources": []}
	assert_true(s[1].in_shadow(s[1].creature("m")))
	assert_false(str(F.act(s[0], s[1], "m", act)["reason"]).contains("přítmí"), "v šeru to vázne už jen na výhledu")


func test_mummy_curse_and_remove_curse() -> void:
	var s := _duel("mummy")
	_hit(s, "rotting_fist", [15, 3, 1, 1, 1])
	s[1].creature("a")["hp"] = 30
	var hp := 30
	var ctx := ResolutionContext.new()
	s[0]._step_heal(s[1], ctx, {"target": "a", "amount": 10, "source": "a", "reason": "x"})
	assert_eq(int(s[1].creature("a")["hp"]), hp, "prokletý se neléčí")
	MonsterTraits.exec(s[0], s[1], ctx, {"op": "mon.lift_curse", "target": "a"})
	s[0]._step_heal(s[1], ctx, {"target": "a", "amount": 10, "source": "a", "reason": "x"})
	assert_eq(int(s[1].creature("a")["hp"]), hp + 10)
	var sp: Dictionary = F.db().spell("remove_curse")
	assert_false(bool(sp.get("utility", false)))


func test_goblin_boss_redirects() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("a", [4, 4]), F.monster("goblin_boss", "b", [5, 4]), F.monster("goblin_warrior", "g", [6, 4])], F.grid(20, 12), ["a", "b", "g"])
	var r := F.act(eng, st, "a", {"type": "attack", "attack_id": "longsword", "target_id": "b"})
	assert_true(r["pending"] != null)
	assert_eq([r["pending"].prompt["kind"], r["pending"].prompt["data"]["options"].size()], ["redirect", 1])
	r = F.answer(eng, st, r["pending"], {"choice": "g"}, [15, 5])
	assert_eq([st.creature("b")["pos"], st.creature("g")["pos"]], [[6, 4], [5, 4]], "prohodili se")
	assert_true(int(st.creature("g")["hp"]) < int(st.creature("g")["hp_max"]), "ránu dostal spojenec")
	assert_eq(int(st.creature("b")["hp"]), int(st.creature("b")["hp_max"]))
	assert_eq(int(st.creature("b")["turn"]["reaction"]), 0)


func test_goblin_boss_redirects_spells() -> void:
	var eng := F.engine()
	var w := F.pc("wizard", "w", [2, 4], 3)
	w["spells"] = w["spells"] + ["fire_bolt"]
	var st := F.start(eng, [w, F.monster("goblin_boss", "b", [8, 4]), F.monster("goblin_warrior", "g", [9, 4])], F.grid(20, 12), ["w", "b", "g"])
	var r := F.act(eng, st, "w", {"type": "cast", "spell_id": "fire_bolt", "targets": ["b"]})
	assert_true(r["ok"], str(r["reason"]))
	assert_true(r["pending"] != null and r["pending"].prompt["kind"] == "redirect")
	F.answer(eng, st, r["pending"], {"choice": "g"}, [19, 8])
	assert_eq([int(st.creature("b")["hp"]), Creature.is_dead(st.creature("g")) or int(st.creature("g")["hp"]) < 10], [int(st.creature("b")["hp_max"]), true])


func test_goblin_boss_can_refuse() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("a", [4, 4]), F.monster("goblin_boss", "b", [5, 4]), F.monster("goblin_warrior", "g", [6, 4])], F.grid(20, 12), ["a", "b", "g"])
	var r := F.act(eng, st, "a", {"type": "attack", "attack_id": "longsword", "target_id": "b"})
	r = F.answer(eng, st, r["pending"], {"choice": "no"}, [18, 5])
	assert_true(int(st.creature("b")["hp"]) < int(st.creature("b")["hp_max"]))
	assert_eq(int(st.creature("a")["turn"]["action"]), 0, "akce se utratila jen jednou")


func test_minotaur_gore_recharges() -> void:
	var s := _duel("minotaur", [9, 4])
	assert_true(F.act(s[0], s[1], "m", {"type": "move", "to": [5, 4]})["ok"])
	_hit(s, "gore", [15])
	assert_true(Conditions.has(s[1].creature("a"), "prone"), "rozběh sráží")
	assert_eq(Creature.melee_attacks(s[1].creature("m")).map(func(x): return x["id"]), ["abyssal_glaive"])
	s[1].creature("m")["turn"]["action"] = 1
	assert_true(str(F.act(s[0], s[1], "m", {"type": "attack", "attack_id": "gore", "target_id": "a"})["reason"]).contains("neobnovil"))
	assert_true(F.act(s[0], s[1], "m", {"type": "attack", "attack_id": "abyssal_glaive", "target_id": "a"})["ok"])


func test_allosaurus_bites_a_floored_target() -> void:
	var s := _duel("allosaurus", [12, 4])
	assert_true(F.act(s[0], s[1], "m", {"type": "move", "to": [5, 4]})["ok"])
	var r := F.act(s[0], s[1], "m", {"type": "attack", "attack_id": "claws", "target_id": "a"}, [15, 4, 15, 12, 5, 5])
	assert_eq(F.find(r["events"], EventTypes.ATTACK_DECLARED).map(func(e): return e["data"]["attack_id"]), ["claws", "bite"])
	assert_eq(int(s[1].creature("m")["turn"]["action"]), 0)


func test_small_beasts() -> void:
	var s := _duel("blood_hawk")
	_hit(s, "beak", [15, 4])
	assert_eq(int(s[1].creature("a")["hp"]), 60 - 6)
	s = _duel("blood_hawk")
	s[1].creature("a")["hp"] = 30
	_hit(s, "beak", [15, 8])
	assert_eq(int(s[1].creature("a")["hp"]), 30 - 10, "zkrvavený cíl: 1d8+2")
	s = _duel("goat", [9, 4])
	F.act(s[0], s[1], "m", {"type": "move", "to": [5, 4]})
	_hit(s, "ram", [19, 4])
	assert_eq(int(s[1].creature("a")["hp"]), 60 - 4, "po rozběhu 1d4")


func test_troll_charge() -> void:
	var s := _duel("troll", [12, 4])
	var r := F.act(s[0], s[1], "m", {"type": "charge_dash"})
	assert_true(r["ok"], str(r["reason"]))
	assert_eq([int(s[1].creature("m")["turn"]["move_left"]), int(s[1].creature("m")["turn"]["bonus"])], [45, 0])


func test_haste_lethargy() -> void:
	var eng := F.engine()
	var w := F.pc("wizard", "w", [2, 4], 5)
	w["controller"] = "u_w"
	w["spells"] = w["spells"] + ["haste"]
	var st := F.start(eng, [w, F.hero("a", [4, 4])], F.grid(20, 12), ["w", "a"])
	var r := F.act(eng, st, "w", {"type": "cast", "spell_id": "haste", "slot_level": 3, "targets": ["a"]})
	assert_true(r["ok"], str(r["reason"]))
	F.act(eng, st, "w", {"type": "end_turn"})
	assert_eq(int(st.creature("a")["turn"]["move_left"]), 60)
	F.act(eng, st, "a", {"type": "end_turn"})
	eng.end_concentration(st, ResolutionContext.new(), "w", "test")
	var a := st.creature("a")
	assert_eq([Conditions.has(a, "incapacitated"), Creature.current_speed(a)], [true, 0])
	F.act(eng, st, "w", {"type": "end_turn"})
	assert_false(F.act(eng, st, "a", {"type": "dodge"})["ok"], "další tah propadne")
	F.act(eng, st, "a", {"type": "end_turn"})
	a = st.creature("a")
	assert_eq([Conditions.has(a, "incapacitated"), Creature.current_speed(a)], [false, 30])


func test_shape_shift_hides_the_imp() -> void:
	var s := _duel("imp")
	var r := F.act(s[0], s[1], "m", {"type": "cast", "spell_id": "imp:shape_shift", "option": "raven"})
	assert_true(r["ok"], str(r["reason"]))
	var m: Dictionary = s[1].creature("m")
	assert_eq([m["name"], m["portrait"], int(m["speed"]), int(m["turn"]["action"])], ["Raven", "m_raven", 60, 0])
	# Hráč: jméno a portrét havrana, nic o původní podobě
	var seen := Visibility.filter_creature(m, "u_a")
	assert_false(JSON.stringify(seen).to_lower().contains("imp"), JSON.stringify(seen))
	m["turn"]["action"] = 1
	assert_true(F.act(s[0], s[1], "m", {"type": "cast", "spell_id": "imp:shape_shift", "option": "rat"})["ok"])
	assert_eq([s[1].creature("m")["name"], int(s[1].creature("m")["speed"])], ["Rat", 20])
	s[0].die(s[1], ResolutionContext.new(), "m", "test")
	assert_eq([s[1].creature("m")["portrait"], int(s[1].creature("m")["speed"])], ["m_imp", 40], "po smrti zpátky")


func test_incorporeal_goes_through_walls() -> void:
	var walls: Array = [[6, 0, 6, 12, "wall"]]
	var eng := F.engine()
	var st := F.start(eng, [F.monster("specter", "m", [4, 4]), F.monster("goblin_warrior", "g", [4, 7])], F.grid2(20, 12, walls), ["m", "g"])
	assert_false(MoveAction.reachable_cells(st, st.creature("g")).has(Vector2i(7, 7)))
	var before := int(st.creature("m")["turn"]["move_left"])
	var r := F.act(eng, st, "m", {"type": "move", "to": [7, 4]})
	assert_true(r["ok"], str(r["reason"]))
	assert_eq(before - int(st.creature("m")["turn"]["move_left"]), 20, "3 pole a zeď jako obtížný terén")
	assert_eq(st.creature("m")["pos"], [7, 4])


func test_players_copy_of_a_shape_shifter() -> void:
	# Hráčův klient si z události udělá totéž, co by dostal od serveru znovu, a nic navíc.
	var s := _duel("quasit")
	var before := Visibility.filter_creature(s[1].creature("m"), "u_a")
	var copy := CombatState.new({"creatures": {"m": before.duplicate(true)}, "order": ["m"], "zones": {}})
	var r := F.act(s[0], s[1], "m", {"type": "cast", "spell_id": "quasit:shape_shift", "option": "giant_toad"})
	var shaped := F.find(r["events"], EventTypes.SHAPE_CHANGED)
	assert_eq(shaped.size(), 1)
	var seen: Dictionary = Visibility.filter_event(shaped[0], "u_a", false, s[1].data, {"dm_user_id": "dm"})
	assert_false(JSON.stringify(seen).to_lower().contains("quasit") or seen["data"].has("fields"), JSON.stringify(seen))
	EventApplier.apply(copy, seen)
	var now := Visibility.filter_creature(s[1].creature("m"), "u_a")
	for k in ["name", "portrait"]:
		assert_eq(copy.creature("m")[k], now[k])
	assert_false(copy.creature("m").has("shape") or copy.creature("m").has("shape_orig"))
