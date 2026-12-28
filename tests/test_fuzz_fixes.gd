# test_fuzz_fixes.gd – chyby, které našel zátěžový test (tools/fuzz_combat.gd): Sleep až do bezvědomí, návrat z Wild Shape,
# přerušený průchod cizím prostorem, velká zvířecí podoba potřebuje místo. A krátký zátěžový běh.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func test_sleep_second_failure_is_unconscious() -> void:
	var eng := F.engine()
	var w := F.pc("wizard", "w", [1, 1], 1, {"spellbook": ["sleep", "shield", "magic_missile", "mage_armor", "burning_hands", "thunderwave"], "prepared": ["sleep", "shield", "magic_missile", "mage_armor"]})
	var foe := F.monster("bandit", "b", [6, 6])
	var st := F.start(eng, [w, foe], F.grid())
	var r := F.act(eng, st, "w", {"type": "cast", "spell_id": "sleep", "slot_level": 1, "point": [6, 6]}, [1])
	assert_true(r["ok"], r["reason"])
	assert_true(Conditions.has(st.creature("b"), "incapacitated"))
	F.act(eng, st, "w", {"type": "end_turn"})
	F.act(eng, st, "b", {"type": "end_turn"}, [1])
	assert_true(Conditions.has(st.creature("b"), "unconscious"), "druhý neúspěch = Unconscious")
	assert_false(Conditions.has(st.creature("b"), "incapacitated"))


func test_wild_shape_and_back_can_attack() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.pc("druid", "d", [1, 1], 2), F.monster("bandit", "b", [2, 1])], F.grid())
	assert_true(F.act(eng, st, "d", {"type": "wild_shape", "form": "wolf"})["ok"])
	F.act(eng, st, "d", {"type": "end_turn"})
	F.act(eng, st, "b", {"type": "end_turn"})
	assert_true(F.act(eng, st, "d", {"type": "wild_shape_end"})["ok"])
	assert_not_has(st.creature("d"), "multiattack")
	var r := F.act(eng, st, "d", {"type": "attack", "attack_id": "unarmed", "target_id": "b"}, [15])
	assert_true(r["ok"], r["reason"])


func test_large_form_finds_room() -> void:
	# Velká podoba (2×2): v rohu vedle nepřítele se nevejde, jinak se posune tak, aby stála i na původním políčku.
	var eng := F.engine()
	var st := F.start(eng, [F.pc("druid", "d", [0, 0], 4), F.monster("bandit", "b", [1, 1])], F.grid())
	assert_eq(st.nearest_free(st.creature("d"), 2, 0), Vector2i(-1, -1))
	st = F.start(eng, [F.pc("druid", "d", [5, 5], 4), F.monster("bandit", "b", [6, 6])], F.grid())
	eng.dice = Dice.new(1)
	ClassActions._shape(eng, st, ResolutionContext.new(), st.creature("d"), "brown_bear")
	assert_eq(Creature.size_cells(st.creature("d")), 2)
	assert_true(Creature.footprint(st.creature("d")).has(Vector2i(5, 5)), "stojí i na původním políčku")
	assert_false(Creature.footprint(st.creature("d")).has(Vector2i(6, 6)))


func test_interrupted_passage_leaves_free_space() -> void:
	# Průchod políčkem spojence přeruší pavučina, která na něm leží.
	var eng := F.engine()
	var w := F.pc("sorcerer", "w", [1, 1], 5)
	w["spells"].append("web")
	var ally := F.monster("bandit", "a", [8, 8])
	var mover := F.monster("bandit", "m", [6, 8])
	var walls: Array = []
	for x in 24:
		walls.append([x, 7])
		walls.append([x, 9])
	var st := F.start(eng, [w, mover, ally], F.grid(24, 20, walls))
	st.data["zones"] = {"z1": Zones.make(F.db().spell("web"), "w", 2, [[8, 8], [9, 8]], "z1", false)}
	F.act(eng, st, "w", {"type": "end_turn"})
	var r := F.act(eng, st, "m", {"type": "move", "to": [9, 8]}, [1])
	assert_true(r["ok"], r["reason"])
	assert_true(Conditions.has(st.creature("m"), "restrained"))
	assert_ne(st.creature("m")["pos"], [8, 8], "nezůstane v políčku spojence")


func test_short_fuzz() -> void:
	var fz: SceneTree = load("res://tools/fuzz_combat.gd").new()
	fz.db = F.db()
	for s in 12:
		fz._combat(9000 + s, 6)
	assert_eq(fz.problems, {})
	assert_true(int(fz.stats["akcí"]) > 300)
	fz.free()
