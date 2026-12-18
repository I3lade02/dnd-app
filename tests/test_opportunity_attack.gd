# test_opportunity_attack.gd – příležitostný útok se spouští při opuštění dosahu, Disengage ho ruší,
# nucený pohyb ne, preference "nikdy"/"vždy", pozastavení a pokračování pohybu.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _setup() -> Array:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [1, 1]), F.monster("goblin_warrior", "g", [2, 1])], F.grid())
	return [eng, st]


func test_triggers_and_resumes() -> void:
	var s := _setup()
	var r := F.act(s[0], s[1], "hero", {"type": "move", "to": [1, 5]})
	assert_true(r["ok"], r["reason"])
	var pending: ResolutionContext = r["pending"]
	assert_true(pending != null, "pohyb se pozastaví kvůli reakci")
	assert_eq(pending.prompt.get("kind", ""), "opportunity_attack")
	assert_eq(pending.prompt.get("to", ""), "dm")
	# Hrdina zatím stojí na místě, kde opouští dosah (ještě v dosahu).
	assert_true(s[1].gap_ft(s[1].creature("hero"), s[1].creature("g")) <= 5)
	var r2 := F.answer(s[0], s[1], pending, {"choice": "yes"}, [15, 4])
	assert_eq(r2["pending"], null)
	assert_eq(F.find(r2["events"], "attack_resolved").size(), 1)
	assert_eq(s[1].creature("hero")["hp"], 14, "scimitar 4+2 = 6")
	assert_eq(s[1].creature("hero")["pos"], [1, 5], "pohyb pokračuje")
	assert_eq(s[1].creature("g")["turn"].get("reaction", 1), 0, "reakce spotřebována")


func test_declined() -> void:
	var s := _setup()
	var r := F.act(s[0], s[1], "hero", {"type": "move", "to": [1, 5]})
	var r2 := F.answer(s[0], s[1], r["pending"], {"choice": "no"})
	assert_eq(F.find(r2["events"], "attack_resolved").size(), 0)
	assert_eq(s[1].creature("hero")["pos"], [1, 5])


func test_disengage_prevents() -> void:
	var s := _setup()
	assert_true(F.act(s[0], s[1], "hero", {"type": "disengage"})["ok"])
	var r := F.act(s[0], s[1], "hero", {"type": "move", "to": [1, 5]})
	assert_eq(r["pending"], null)
	assert_eq(s[1].creature("hero")["pos"], [1, 5])


func test_moving_within_reach_no_trigger() -> void:
	var s := _setup()
	var r := F.act(s[0], s[1], "hero", {"type": "move", "to": [1, 2]})
	assert_eq(r["pending"], null, "stále v dosahu goblina")


func test_forced_movement_no_trigger() -> void:
	var eng := F.engine()
	var h := F.hero("hero", [1, 1])
	h["attacks"][0]["mastery"] = "push"
	var st := F.start(eng, [h, F.monster("goblin_warrior", "g", [2, 1])], F.grid())
	var r := F.act(eng, st, "hero", {"type": "attack", "attack_id": "longsword", "target_id": "g"}, [15, 1])
	assert_eq(r["pending"], null, "odstrčený goblin nevyvolá příležitostný útok")
	assert_eq(st.creature("g")["pos"], [4, 1])


func test_preferences_never_and_always() -> void:
	var s := _setup()
	s[1].data["oa_pref"]["dm"] = "never"
	var r := F.act(s[0], s[1], "hero", {"type": "move", "to": [1, 5]})
	assert_eq(r["pending"], null)
	var s2 := _setup()
	s2[1].data["oa_pref"]["dm"] = "always"
	var r2 := F.act(s2[0], s2[1], "hero", {"type": "move", "to": [1, 5]}, [15, 4])
	assert_eq(r2["pending"], null)
	assert_eq(F.find(r2["events"], "attack_resolved").size(), 1)


func test_no_reaction_no_trigger() -> void:
	var s := _setup()
	s[1].creature("g")["turn"]["reaction"] = 0
	var r := F.act(s[0], s[1], "hero", {"type": "move", "to": [1, 5]})
	assert_eq(r["pending"], null)


func test_mover_drops_stops_movement() -> void:
	var s := _setup()
	s[1].creature("hero")["hp"] = 3
	var r := F.act(s[0], s[1], "hero", {"type": "move", "to": [1, 5]})
	var r2 := F.answer(s[0], s[1], r["pending"], {"choice": "yes"}, [15, 6])
	assert_eq(s[1].creature("hero")["hp"], 0)
	assert_ne(s[1].creature("hero")["pos"], [1, 5], "padlý tvor nepokračuje")


func test_shocking_grasp_effect_blocks_oa() -> void:
	var s := _setup()
	var g: Dictionary = s[1].creature("g")
	g["effects"].append({"eid": 99, "kind": "no_opportunity_attacks", "ends": {}})
	var r := F.act(s[0], s[1], "hero", {"type": "move", "to": [1, 5]})
	assert_eq(r["pending"], null)
