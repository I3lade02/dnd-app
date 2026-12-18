# test_death_saves.gd – pád na 0 HP, záchrany proti smrti, přirozená 1/20, zranění v bezvědomí,
# masivní zranění, stabilizace, léčení.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _setup(hp: int = 4) -> Array:
	var eng := F.engine()
	var st := F.start(eng, [F.monster("goblin_warrior", "g", [2, 1]), F.hero("hero", [1, 1])], F.grid())
	st.creature("hero")["hp"] = hp
	return [eng, st]


func _drop(s: Array) -> void:
	F.act(s[0], s[1], "g", {"type": "attack", "attack_id": "scimitar", "target_id": "hero"}, [18, 4])


func _hero_turn(s: Array, forced: Array) -> Dictionary:
	# Konec goblinova tahu → začátek hrdinova (hod na smrt).
	return F.act(s[0], s[1], "g", {"type": "end_turn"}, forced)


func test_drop_to_zero_unconscious_prone() -> void:
	var s := _setup()
	_drop(s)
	var h: Dictionary = s[1].creature("hero")
	assert_eq(h["hp"], 0)
	assert_true(Conditions.has(h, "unconscious"))
	assert_true(Conditions.has(h, "prone"))
	assert_false(Creature.is_dead(h))


func test_three_failures_die() -> void:
	var s := _setup()
	_drop(s)
	for i in 3:
		_hero_turn(s, [5])
		s[1].data["turn_index"] = 0
		s[1].creature("g")["turn"]["action"] = 1
	assert_true(Creature.is_dead(s[1].creature("hero")))


func test_three_successes_stable() -> void:
	var s := _setup()
	_drop(s)
	for i in 3:
		_hero_turn(s, [12])
		s[1].data["turn_index"] = 0
	var h: Dictionary = s[1].creature("hero")
	assert_true(h["death"]["stable"])
	assert_false(Creature.is_dead(h))
	assert_eq(h["hp"], 0)


func test_nat20_regains_1hp() -> void:
	var s := _setup()
	_drop(s)
	var r := _hero_turn(s, [20])
	var h: Dictionary = s[1].creature("hero")
	assert_eq(h["hp"], 1)
	assert_false(Conditions.has(h, "unconscious"))
	assert_true(Conditions.has(h, "prone"), "zůstává ležet")
	assert_eq(F.find(r["events"], "revived").size(), 1)


func test_nat1_two_failures() -> void:
	var s := _setup()
	_drop(s)
	_hero_turn(s, [1])
	assert_eq(s[1].creature("hero")["death"]["f"], 2)


func test_damage_while_down_and_crit() -> void:
	var s := _setup()
	_drop(s)
	s[1].creature("g")["turn"]["action"] = 1
	F.act(s[0], s[1], "g", {"type": "attack", "attack_id": "scimitar", "target_id": "hero"}, [12, 1, 1])
	assert_eq(s[1].creature("hero")["death"]["f"], 2, "zásah z 5 stop do bezvědomého = kritický = 2 neúspěchy")
	s[1].creature("g")["turn"]["action"] = 1
	F.act(s[0], s[1], "g", {"type": "attack", "attack_id": "scimitar", "target_id": "hero"}, [12, 1, 1])
	assert_true(Creature.is_dead(s[1].creature("hero")))


func test_massive_damage_kills() -> void:
	var s := _setup(4)
	s[1].creature("hero")["hp_max"] = 10
	var ctx := ResolutionContext.new()
	ctx.push_back([{"op": "dmg.apply", "target": "hero", "parts": [{"amount": 15, "type": "fire"}], "source": "g"}])
	s[0].run(s[1], ctx)
	assert_true(Creature.is_dead(s[1].creature("hero")), "zbytek 11 ≥ max HP 10")


func test_healing_revives_and_resets() -> void:
	var s := _setup()
	_drop(s)
	_hero_turn(s, [5])
	var ctx := ResolutionContext.new()
	ctx.push_back([{"op": "heal.apply", "target": "hero", "amount": 4, "source": "x"}])
	s[0].run(s[1], ctx)
	var h: Dictionary = s[1].creature("hero")
	assert_eq(h["hp"], 4)
	assert_false(Conditions.has(h, "unconscious"))
	assert_eq(h["death"]["f"], 0)
	assert_eq(h["death"]["s"], 0)


func test_monster_dies_at_zero_and_undead_fortitude() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [1, 1]), F.monster("zombie", "z", [2, 1])], F.grid())
	st.creature("z")["hp"] = 5
	# 9 zranění: DC 5 + 9 = 14, hod 18 − 2 = 16 → přežije s 1 HP
	F.act(eng, st, "hero", {"type": "attack", "attack_id": "longsword", "target_id": "z"}, [15, 6, 18])
	assert_eq(st.creature("z")["hp"], 1)
	assert_false(Creature.is_dead(st.creature("z")))
