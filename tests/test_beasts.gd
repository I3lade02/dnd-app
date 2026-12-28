# test_beasts.gd – zvířata: rozběh (Gore, Hooves), hejna (menší zranění pod polovinou HP, průchod, bez léčení),
# Bloodied Fury, výběr podob pro Wild Shape.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _foe(pos: Array, cid: String = "b") -> Dictionary:
	var f := F.hero(cid, pos)
	f.merge({"hp": 100, "hp_max": 100, "ac": 10}, true)
	return f


func _dmg(evs: Array) -> int:
	var n := 0
	for e in F.find(evs, "damage_applied"):
		n += int(e["data"]["amount"])
	return n


func test_charge_after_straight_run() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.monster("warhorse", "h", [0, 5]), _foe([8, 5])], F.grid(20, 12))
	assert_true(F.act(eng, st, "h", {"type": "move", "to": [6, 5]})["ok"])
	assert_eq(int(st.creature("h")["turn"]["run"]["n"]), 6)
	var r := F.act(eng, st, "h", {"type": "attack", "attack_id": "hooves", "target_id": "b"}, [15, 1, 1, 1, 1])
	assert_true(r["ok"], r["reason"])
	assert_eq(_dmg(r["events"]), 8, "2d4+4 a za rozběh 2d4")
	assert_true(Conditions.has(st.creature("b"), "prone"))
	assert_not_has(st.creature("h")["turn"], "run", "platí jen pro jeden útok")


func test_no_charge_when_short_sideways_or_too_big() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.monster("warhorse", "h", [3, 5]), _foe([8, 5])], F.grid(20, 12))
	F.act(eng, st, "h", {"type": "move", "to": [6, 5]})
	var r := F.act(eng, st, "h", {"type": "attack", "attack_id": "hooves", "target_id": "b"}, [15, 1, 1, 1, 1])
	assert_eq(_dmg(r["events"]), 6, "jen 15 stop")
	assert_false(Conditions.has(st.creature("b"), "prone"))
	st = F.start(eng, [F.monster("warhorse", "h", [6, 0]), _foe([8, 5])], F.grid(20, 12))
	F.act(eng, st, "h", {"type": "move", "path": [[6, 1], [6, 2], [6, 3], [6, 4], [6, 5]]})
	r = F.act(eng, st, "h", {"type": "attack", "attack_id": "hooves", "target_id": "b"}, [15, 1, 1, 1, 1])
	assert_eq(_dmg(r["events"]), 6, "běžel kolem, ne k cíli")
	var big := _foe([5, 5])
	big["size"] = "large"
	st = F.start(eng, [F.monster("boar", "h", [0, 5]), big], F.grid(20, 12))
	F.act(eng, st, "h", {"type": "move", "to": [4, 5]})
	r = F.act(eng, st, "h", {"type": "attack", "attack_id": "gore", "target_id": "b"}, [15, 1, 1])
	assert_eq(_dmg(r["events"]), 2, "kanec srazí jen Medium a menší")


func test_swarm() -> void:
	var eng := F.engine()
	var sw := F.monster("swarm_of_rats", "s", [2, 5])
	var st := F.start(eng, [sw, _foe([3, 5])], F.grid(20, 11, range(20).map(func(x): return [x, 4]) + range(20).map(func(x): return [x, 6])))
	var r := F.act(eng, st, "s", {"type": "attack", "attack_id": "bites", "target_id": "b"}, [15, 1, 1])
	assert_eq(_dmg(r["events"]), 2, "2d4")
	assert_true(F.act(eng, st, "s", {"type": "move", "to": [5, 5]})["ok"], "hejno projde nepřítelem")
	F.act(eng, st, "s", {"type": "end_turn"})
	F.act(eng, st, "b", {"type": "end_turn"})
	st.creature("s")["hp"] = 5
	r = F.act(eng, st, "s", {"type": "attack", "attack_id": "bites", "target_id": "b"}, [15, 1])
	assert_eq(_dmg(r["events"]), 1, "pod polovinou HP jen 1d4")
	var ctx := ResolutionContext.new()
	ctx.push_back([{"op": "heal.apply", "target": "s", "amount": 5}])
	eng._step_heal(st, ctx, {"target": "s", "amount": 5})
	assert_eq(int(st.creature("s")["hp"]), 5, "nedá se léčit")


func test_bloodied_fury_and_wild_forms() -> void:
	var eng := F.engine()
	var boar := F.monster("boar", "h", [2, 5])
	var st := F.start(eng, [boar, _foe([3, 5])], F.grid(20, 12))
	var atk := AttackAction.get_attack(st.creature("h"), "gore")
	assert_eq(AttackAction.attack_advantage(eng, st, st.creature("h"), st.creature("b"), atk)["mode"], "none")
	st.creature("h")["hp"] = 5
	assert_eq(AttackAction.attack_advantage(eng, st, st.creature("h"), st.creature("b"), atk)["mode"], "adv")
	var l2: Array = ClassActions.wild_forms(F.db(), 2).map(func(m): return str(m["id"]))
	assert_true(l2.size() >= 20, str(l2.size()))
	for f in ["rat", "riding_horse", "spider", "wolf"]:
		assert_has(l2, f, "podoby, které doporučují pravidla")
	for f in ["owl", "giant_bat", "crocodile", "swarm_of_rats"]:
		assert_not_has(l2, f)
	assert_has(ClassActions.wild_forms(F.db(), 4).map(func(m): return str(m["id"])), "crocodile")
