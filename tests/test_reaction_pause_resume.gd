# test_reaction_pause_resume.gd – pozastavení řešení kvůli reakci/fyzické kostce, serializace kontextu,
# pokračování a timeout (= odpověď "ne").
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func test_context_serializes_and_resumes() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [1, 1]), F.monster("goblin_warrior", "g", [2, 1])], F.grid())
	var r := F.act(eng, st, "hero", {"type": "move", "to": [1, 6]})
	var p: ResolutionContext = r["pending"]
	assert_true(p != null)
	# Přes JSON (jako uložení na disk)
	var copy := ResolutionContext.from_dict(JsonUtil.parse(JsonUtil.stringify(p.to_dict())))
	assert_eq(copy.prompt.get("prompt_id", ""), p.prompt.get("prompt_id", "x"))
	var r2 := F.answer(eng, st, copy, {"choice": "no"})
	assert_eq(r2["pending"], null)
	assert_eq(st.creature("hero")["pos"], [1, 6])


func test_timeout_answer_means_no() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [1, 1]), F.monster("goblin_warrior", "g", [2, 1])], F.grid())
	var r := F.act(eng, st, "hero", {"type": "move", "to": [1, 6]})
	assert_eq(int(r["pending"].prompt.get("timeout", 0)), 30)
	var r2 := F.answer(eng, st, r["pending"], {"choice": "no", "timeout": true})
	assert_eq(F.find(r2["events"], "attack_resolved").size(), 0)


func test_physical_dice_prompt() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [1, 1]), F.monster("goblin_warrior", "g", [2, 1])], F.grid())
	st.data["physical"]["u_hero"] = true
	var r := F.act(eng, st, "hero", {"type": "attack", "attack_id": "longsword", "target_id": "g"})
	var p: ResolutionContext = r["pending"]
	assert_true(p != null)
	assert_eq(p.prompt["kind"], "physical_roll")
	assert_eq(p.prompt["to"], "u_hero")
	var r2 := F.answer(eng, st, p, {"choice": "roll", "results": [17]})
	assert_true(r2["pending"] != null, "teď zranění")
	assert_eq(r2["pending"].prompt["kind"], "physical_roll")
	var r3 := F.answer(eng, st, r2["pending"], {"choice": "roll", "results": [5]})
	assert_eq(r3["pending"], null)
	assert_eq(st.creature("g")["hp"], 2, "5 + 3 = 8")
	var rolls := F.find(r2["events"], "roll")
	assert_true(rolls.size() >= 1 and bool(rolls[0]["data"].get("physical", false)))


func test_physical_digital_fallback_and_clamp() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [1, 1]), F.monster("goblin_warrior", "g", [2, 1])], F.grid())
	st.data["physical"]["u_hero"] = true
	var r := F.act(eng, st, "hero", {"type": "attack", "attack_id": "longsword", "target_id": "g"})
	var r2 := F.answer(eng, st, r["pending"], {"choice": "roll", "results": [55]})
	var roll: Dictionary = F.find(r2["events"], "roll")[0]["data"]
	assert_between(int(roll["results"][0]), 1, 20, "nesmyslná hodnota se ořízne")
	var r3 := F.answer(eng, st, r2["pending"], {"choice": "roll", "digital": true}, [8])
	assert_eq(r3["pending"], null)


func test_events_not_duplicated_on_resume() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [1, 1]), F.monster("goblin_warrior", "g", [2, 1])], F.grid())
	var r := F.act(eng, st, "hero", {"type": "move", "to": [1, 6]})
	var r2 := F.answer(eng, st, r["pending"], {"choice": "no"})
	var moves := F.find(r["events"], "moved").size() + F.find(r2["events"], "moved").size()
	assert_true(moves >= 1)
	var cells: Array = []
	for e in F.find(r["events"], "moved") + F.find(r2["events"], "moved"):
		cells.append_array(e["data"]["path"])
	var uniq := {}
	for c in cells:
		assert_false(uniq.has(str(c)), "buňka %s v cestě dvakrát" % str(c))
		uniq[str(c)] = true
