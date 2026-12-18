# test_ability.gd – modifikátory vlastností, proficiency bonus, XP a úrovně.
extends "res://tests/test_base.gd"


func test_modifiers() -> void:
	assert_eq(Ability.mod(10), 0)
	assert_eq(Ability.mod(11), 0)
	assert_eq(Ability.mod(12), 1)
	assert_eq(Ability.mod(9), -1)
	assert_eq(Ability.mod(8), -1)
	assert_eq(Ability.mod(1), -5)
	assert_eq(Ability.mod(20), 5)
	assert_eq(Ability.mod(17), 3)


func test_proficiency_bonus() -> void:
	assert_eq(Ability.prof_bonus(1), 2)
	assert_eq(Ability.prof_bonus(4), 2)
	assert_eq(Ability.prof_bonus(5), 3)
	assert_eq(Ability.prof_bonus(9), 4)
	assert_eq(Ability.prof_bonus(13), 5)
	assert_eq(Ability.prof_bonus(17), 6)
	assert_eq(Ability.prof_bonus(20), 6)


func test_xp_levels_and_cr() -> void:
	assert_eq(Ability.level_for_xp(0), 1)
	assert_eq(Ability.level_for_xp(300), 2)
	assert_eq(Ability.level_for_xp(899), 2)
	assert_eq(Ability.level_for_xp(900), 3)
	assert_eq(Ability.level_for_xp(2700), 4)
	assert_eq(Ability.level_for_xp(6500), 5)
	assert_eq(Ability.xp_for_cr("1/4"), 50)
	assert_eq(Ability.xp_for_cr("1/8"), 25)
	assert_eq(Ability.xp_for_cr("2"), 450)
	assert_eq(Ability.cr_value("1/2"), 0.5)
	assert_eq(Ability.size_cells("large"), 2)
	assert_eq(Ability.passive(3), 13)
