# test_mastery.gd – všech 8 vlastností weapon mastery (2024).
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _setup(mastery: String, extra: Array = [], props: Array = []) -> Array:
	var eng := F.engine()
	var h := F.hero("hero", [1, 1])
	h["attacks"][0]["mastery"] = mastery
	if props.size() > 0:
		h["attacks"][0]["properties"] = props
	var cs: Array = [h, F.monster("goblin_warrior", "g", [2, 1])]
	cs.append_array(extra)
	var st := F.start(eng, cs, F.grid())
	return [eng, st]


func _hit(s: Array, forced: Array) -> Dictionary:
	return F.act(s[0], s[1], "hero", {"type": "attack", "attack_id": "longsword", "target_id": "g"}, forced)


func test_cleave() -> void:
	var s := _setup("cleave", [F.monster("goblin_warrior", "g2", [2, 2])])
	s[1].creature("g")["hp"] = 30
	_hit(s, [15, 4])
	var cl = s[0].flag_value(s[1], "hero", "cleave_ready", {})
	assert_eq(cl.get("target", ""), "g")
	var r := F.act(s[0], s[1], "hero", {"type": "attack", "mode": "cleave", "target_id": "g2"}, [15, 4])
	assert_true(r["ok"], r["reason"])
	assert_eq(F.find(r["events"], "damage_applied")[0]["data"]["amount"], 4, "bez modifikátoru vlastnosti")
	var r2 := F.act(s[0], s[1], "hero", {"type": "attack", "mode": "cleave", "target_id": "g2"})
	assert_false(r2["ok"], "jen jednou za tah")


func test_graze() -> void:
	var s := _setup("graze")
	var r := _hit(s, [3])
	assert_false(F.find(r["events"], "attack_resolved")[0]["data"]["hit"])
	assert_eq(F.find(r["events"], "damage_applied")[0]["data"]["amount"], 3, "Graze = modifikátor vlastnosti")


func test_nick() -> void:
	var eng := F.engine()
	var h := F.hero("hero", [1, 1])
	h["attacks"] = [
		{"id": "shortsword", "name": "Shortsword", "kind": "melee", "reach": 5, "to_hit": 5, "weapon_id": "shortsword",
		 "damage": [{"dice": "1d6", "bonus": 3, "type": "piercing"}], "properties": ["finesse", "light"], "mastery": "", "ability_mod": 3, "source": "weapon"},
		{"id": "scimitar", "name": "Scimitar", "kind": "melee", "reach": 5, "to_hit": 5, "weapon_id": "scimitar",
		 "damage": [{"dice": "1d6", "bonus": 3, "type": "slashing"}], "properties": ["finesse", "light"], "mastery": "nick", "ability_mod": 3, "source": "weapon"}]
	var st := F.start(eng, [h, F.monster("goblin_warrior", "g", [2, 1])], F.grid())
	st.creature("g")["hp"] = 50
	F.act(eng, st, "hero", {"type": "attack", "attack_id": "shortsword", "target_id": "g"}, [15, 2])
	var r := F.act(eng, st, "hero", {"type": "attack", "attack_id": "scimitar", "mode": "offhand", "target_id": "g"}, [15, 2])
	assert_true(r["ok"], r["reason"])
	assert_eq(st.creature("hero")["turn"]["bonus"], 1, "Nick: extra útok bez bonusové akce")
	assert_eq(F.find(r["events"], "damage_applied")[0]["data"]["amount"], 2, "lehká zbraň druhou rukou bez modifikátoru")


func test_light_offhand_uses_bonus_action() -> void:
	var eng := F.engine()
	var h := F.hero("hero", [1, 1])
	h["attacks"] = [
		{"id": "dagger", "name": "Dagger", "kind": "melee", "reach": 5, "to_hit": 5, "weapon_id": "dagger",
		 "damage": [{"dice": "1d4", "bonus": 3, "type": "piercing"}], "properties": ["finesse", "light"], "mastery": "", "ability_mod": 3, "source": "weapon"},
		{"id": "handaxe", "name": "Handaxe", "kind": "melee", "reach": 5, "to_hit": 5, "weapon_id": "handaxe",
		 "damage": [{"dice": "1d6", "bonus": 3, "type": "slashing"}], "properties": ["light"], "mastery": "", "ability_mod": 3, "source": "weapon"}]
	var st := F.start(eng, [h, F.monster("goblin_warrior", "g", [2, 1])], F.grid())
	st.creature("g")["hp"] = 50
	assert_false(F.act(eng, st, "hero", {"type": "attack", "attack_id": "handaxe", "mode": "offhand", "target_id": "g"})["ok"],
		"nejdřív útok akcí Attack")
	F.act(eng, st, "hero", {"type": "attack", "attack_id": "dagger", "target_id": "g"}, [15, 2])
	var r := F.act(eng, st, "hero", {"type": "attack", "attack_id": "handaxe", "mode": "offhand", "target_id": "g"}, [15, 2])
	assert_true(r["ok"], r["reason"])
	assert_eq(st.creature("hero")["turn"]["bonus"], 0)


func test_push() -> void:
	var s := _setup("push")
	_hit(s, [15, 1])
	assert_eq(s[1].creature("g")["pos"], [4, 1], "odstrčen o 10 stop")


func test_sap() -> void:
	var s := _setup("sap")
	s[1].creature("g")["hp"] = 30
	_hit(s, [15, 1])
	var g: Dictionary = s[1].creature("g")
	assert_true(Creature.has_effect(g, "dis_next_attack"))
	var h: Dictionary = s[1].creature("hero")
	assert_eq(AttackAction.attack_advantage(s[0], s[1], g, h, g["attacks"][0])["mode"], "dis")


func test_slow() -> void:
	var s := _setup("slow")
	s[1].creature("g")["hp"] = 30
	_hit(s, [15, 1])
	assert_eq(Creature.current_speed(s[1].creature("g")), 20)
	# Druhý zásah se Slow se neskládá.
	s[1].creature("hero")["turn"]["action"] = 1
	_hit(s, [15, 1])
	assert_eq(Creature.current_speed(s[1].creature("g")), 20)


func test_topple() -> void:
	var s := _setup("topple")
	s[1].creature("g")["hp"] = 30
	var r := _hit(s, [15, 1, 2])
	assert_eq(F.find(r["events"], "save_resolved")[0]["data"]["dc"], 13, "DC 8 + 3 + 2")
	assert_true(Conditions.has(s[1].creature("g"), "prone"))
	var s2 := _setup("topple")
	s2[1].creature("g")["hp"] = 30
	_hit(s2, [15, 1, 19])
	assert_false(Conditions.has(s2[1].creature("g"), "prone"))


func test_vex() -> void:
	var s := _setup("vex")
	s[1].creature("g")["hp"] = 30
	_hit(s, [15, 1])
	var h: Dictionary = s[1].creature("hero")
	assert_true(Creature.has_effect(h, "adv_next_attack_vs"))
	assert_eq(AttackAction.attack_advantage(s[0], s[1], h, s[1].creature("g"), h["attacks"][0])["mode"], "adv")


func test_monster_has_no_mastery() -> void:
	var m := F.monster("goblin_warrior", "g", [0, 0])
	for a in m["attacks"]:
		assert_eq(a["mastery"], "")
