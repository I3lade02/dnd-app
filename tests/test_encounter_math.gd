# test_encounter_math.gd – XP rozpočty a obtížnost encounterů (SRD 5.2.1).
extends "res://tests/test_base.gd"


func test_budgets() -> void:
	var b := EncounterMath.party_budget([1, 1, 1, 1])
	assert_eq(b["low"], 200)
	assert_eq(b["moderate"], 300)
	assert_eq(b["high"], 400)
	var b2 := EncounterMath.party_budget([3, 3, 2])
	assert_eq(b2["high"], 400 + 400 + 200)


func test_demo_encounter_is_moderate() -> void:
	# 4 goblin warriors (CR 1/4 = 50 XP) + wolf (CR 1/4 = 50 XP) = 250 XP pro 4 postavy 1. úrovně.
	var d := EncounterMath.difficulty([1, 1, 1, 1], [50, 50, 50, 50, 50])
	assert_eq(d["xp"], 250)
	assert_eq(d["category"], "moderate")


func test_categories() -> void:
	assert_eq(EncounterMath.difficulty([1, 1], [50])["category"], "low")
	assert_eq(EncounterMath.difficulty([1, 1], [100, 50])["category"], "moderate")
	assert_eq(EncounterMath.difficulty([1, 1], [200])["category"], "high")
	assert_eq(EncounterMath.difficulty([1, 1], [450])["category"], "beyond")
	assert_eq(EncounterMath.difficulty([1], [])["category"], "none")


func test_xp_share() -> void:
	assert_eq(EncounterMath.xp_share(250, 4), 62)
	assert_eq(EncounterMath.xp_share(0, 4), 0)
	assert_eq(EncounterMath.xp_share(100, 0), 0)
