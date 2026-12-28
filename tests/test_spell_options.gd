# test_spell_options.gd – kouzla s volbou při seslání (Guidance, Resistance, Enhance Ability, Enlarge/Reduce) a další, která dřív řešil DM.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _fight(cls: String, spells: Array, foes: Array = []) -> Array:
	var eng := F.engine()
	var c := F.pc(cls, "c", [4, 4], 5)
	c["controller"] = "u_c"
	c["spells"] = c["spells"].filter(func(s): return not spells.has(s)) + spells
	var all: Array = [c, F.hero("a", [5, 4], {"hp": 40, "hp_max": 40})] + foes
	return [eng, F.start(eng, all, F.grid(60, 30), all.map(func(x): return x["id"]))]


func _cast(s: Array, spell: String, more: Dictionary, forced: Array = []) -> Dictionary:
	var lvl := int(s[0].content.spell(spell).get("level", 0))
	var r := F.act(s[0], s[1], "c", {"type": "cast", "spell_id": spell, "slot_level": lvl}.merged(more, true), forced)
	assert_true(r["ok"], spell + ": " + str(r["reason"]))
	F.settle(s[0], s[1], r)
	return r


func test_guidance_for_the_chosen_skill() -> void:
	var s := _fight("cleric", ["guidance"])
	assert_false(F.act(s[0], s[1], "c", {"type": "cast", "spell_id": "guidance", "targets": ["a"], "option": "flying"})["ok"], "neznámá volba")
	_cast(s, "guidance", {"targets": ["a"], "option": "investigation"})
	var e: Dictionary = Creature.effects_of(s[1].creature("a"), "guidance")[0]
	assert_eq([e["skill"], e["name"]], ["investigation", "Guidance (Investigation)"])
	F.act(s[0], s[1], "c", {"type": "end_turn"})
	var r := F.act(s[0], s[1], "a", {"type": "study", "skill": "investigation"}, [10, 3])
	assert_eq(int(F.find(r["events"], EventTypes.ROLL)[0]["data"]["bonus_dice"]), 3)


func test_resistance_reduces_once_per_turn() -> void:
	var s := _fight("cleric", ["resistance"])
	_cast(s, "resistance", {"targets": ["a"], "option": "fire"})
	var ctx := ResolutionContext.new()
	var hit := func(dt: String) -> int:
		var before := int(s[1].creature("a")["hp"])
		s[0].dice = Dice.new(3)
		s[0].dice.force([2])
		s[0]._step_damage(s[1], ctx, {"target": "a", "source": "c", "parts": [{"amount": 6, "type": dt}]})
		return before - int(s[1].creature("a")["hp"])
	assert_eq([hit.call("cold"), hit.call("fire"), hit.call("fire")], [6, 4, 6])


func test_enhance_ability() -> void:
	var s := _fight("cleric", ["enhance_ability"])
	_cast(s, "enhance_ability", {"targets": ["a"], "option": "dex"})
	var a: Dictionary = s[1].creature("a")
	assert_eq([s[0].check_mode(s[1], a, "stealth")["mode"], s[0].check_mode(s[1], a, "athletics")["mode"]], ["adv", "none"])


func test_enlarge_and_reduce() -> void:
	var g := F.monster("goblin_warrior", "g", [6, 4])
	g["hp"] = 60
	g["hp_max"] = 60
	var s := _fight("wizard", ["enlarge_reduce"], [g])
	_cast(s, "enlarge_reduce", {"targets": ["a"], "option": "enlarge"})
	assert_true(Creature.has_effect(s[1].creature("a"), "enlarge"), "spojenec se nebrání")
	assert_false(Creature.has_effect(s[1].creature("a"), "reduce"))
	assert_eq(s[0].save_mode(s[1], s[1].creature("a"), "str")["mode"], "adv")
	F.act(s[0], s[1], "c", {"type": "end_turn"})
	var r := F.act(s[0], s[1], "a", {"type": "attack", "attack_id": "longsword", "target_id": "g"}, [15, 5, 4])
	F.settle(s[0], s[1], r)
	assert_eq(int(s[1].creature("g")["hp"]), 60 - 5 - 3 - 4)
	F.act(s[0], s[1], "a", {"type": "end_turn"})
	F.act(s[0], s[1], "g", {"type": "end_turn"})
	_cast(s, "enlarge_reduce", {"targets": ["g"], "option": "reduce"}, [1])
	assert_eq([Creature.has_effect(s[1].creature("g"), "reduce"), Creature.has_effect(s[1].creature("a"), "enlarge")], [true, false], "jen jedna koncentrace")


func test_suggestion_charms_until_hurt() -> void:
	var s := _fight("wizard", ["suggestion"], [F.monster("goblin_warrior", "g", [8, 4])])
	_cast(s, "suggestion", {"targets": ["g"]}, [1])
	assert_true(Conditions.has(s[1].creature("g"), "charmed"))
	s[0]._step_damage(s[1], ResolutionContext.new(), {"target": "g", "source": "a", "parts": [{"amount": 1, "type": "fire"}]})
	assert_false(Conditions.has(s[1].creature("g"), "charmed"))


func test_fly_speed() -> void:
	var s := _fight("wizard", ["fly"])
	_cast(s, "fly", {"targets": ["a"]})
	assert_eq(Creature.current_speed(s[1].creature("a")), 60)
	s[0].end_concentration(s[1], ResolutionContext.new(), "c", "x")
	assert_eq(Creature.current_speed(s[1].creature("a")), 30)


func test_plant_growth_quadruples_the_cost() -> void:
	var s := _fight("druid", ["plant_growth"])
	_cast(s, "plant_growth", {"point": [20, 4]})
	F.act(s[0], s[1], "c", {"type": "end_turn"})
	assert_eq(int(s[1].creature("a")["turn"]["move_left"]), 30)
	assert_false(F.act(s[0], s[1], "a", {"type": "move", "to": [7, 4]})["ok"])
	assert_true(F.act(s[0], s[1], "a", {"type": "move", "to": [6, 4]})["ok"])
	assert_eq(int(s[1].creature("a")["turn"]["move_left"]), 10)


func test_gust_of_wind() -> void:
	var g := F.monster("goblin_warrior", "g", [8, 4])
	var h := F.monster("goblin_warrior", "h", [8, 8])
	var s := _fight("wizard", ["gust_of_wind"], [g, h])
	s[1].creature("a")["pos"] = [4, 10]
	var cells: Array = MagicAction.area_cells_for(s[1], s[1].creature("c"), s[0].content.spell("gust_of_wind"), [10, 4])
	assert_eq(cells.size(), 24, "12 × 2 políčka")
	_cast(s, "gust_of_wind", {"point": [10, 4]}, [1])
	assert_eq(s[1].creature("g")["pos"], [11, 4], "15 stop pryč")
	assert_eq(Zones.all(s[1]).size(), 1)
	F.act(s[0], s[1], "c", {"type": "end_turn"})
	F.act(s[0], s[1], "a", {"type": "end_turn"})
	var r := F.act(s[0], s[1], "g", {"type": "end_turn"}, [1])
	F.settle(s[0], s[1], r)
	assert_eq(s[1].creature("g")["pos"], [14, 4], "na konci tahu znovu")
	F.act(s[0], s[1], "h", {"type": "end_turn"})
	r = F.act(s[0], s[1], "c", {"type": "cast", "spell_id": "gust_of_wind", "repeat": true, "point": [8, 8]}, [1])
	assert_true(r["ok"], str(r["reason"]))
	F.settle(s[0], s[1], r)
	assert_eq([int(s[1].creature("c")["turn"]["bonus"]), Zones.all(s[1]).size()], [0, 1])
	assert_eq(s[1].creature("h")["pos"], [11, 11], "nový směr")


func test_potion_of_growth() -> void:
	var use: Dictionary = F.db().get_def("gear", "potion_of_growth").get("use", {})
	assert_false(bool(use.get("utility", false)))
	assert_eq(str(use["effects"][0]["stat"]), "enlarge")
