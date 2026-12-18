# test_dice.gd – notace kostek, výhoda/nevýhoda, kritické zdvojení, determinismus seedu.
extends "res://tests/test_base.gd"


func test_parse_notation() -> void:
	var p := Dice.parse("2d6+3")
	assert_eq(p["terms"].size(), 1)
	assert_eq(p["terms"][0]["count"], 2)
	assert_eq(p["terms"][0]["sides"], 6)
	assert_eq(p["mod"], 3)
	var q := Dice.parse("1d8+1d4-1")
	assert_eq(q["terms"].size(), 2)
	assert_eq(q["mod"], -1)
	assert_eq(Dice.parse("5")["mod"], 5)
	assert_eq(Dice.parse("d20")["terms"][0]["count"], 1)


func test_roll_range_and_seed() -> void:
	var a := Dice.new(42)
	var b := Dice.new(42)
	for i in 50:
		var x := a.roll_die(20)
		assert_between(x, 1, 20)
		assert_eq(x, b.roll_die(20), "stejný seed")


func test_forced_results() -> void:
	var d := Dice.new(1)
	d.force([6, 6, 1])
	var r := d.roll_expr("3d6+2")
	assert_eq(r["total"], 15)


func test_advantage_disadvantage() -> void:
	assert_eq(Dice.combine_adv(true, false), "adv")
	assert_eq(Dice.combine_adv(false, true), "dis")
	assert_eq(Dice.combine_adv(true, true), "none", "výhoda + nevýhoda se ruší")
	assert_eq(Dice.pick_d20([4, 17], "adv"), 17)
	assert_eq(Dice.pick_d20([4, 17], "dis"), 4)
	var d := Dice.new(3)
	d.force([3, 18])
	var r := d.d20("adv")
	assert_eq(r["kept"], 18)
	assert_eq(r["results"].size(), 2)


func test_crit_doubles_dice_not_modifier() -> void:
	assert_eq(Dice.sides_list("2d6+3", true).size(), 4)
	var d := Dice.new(1)
	d.force([1, 2, 3, 4])
	var r := d.roll_expr("2d6+3", true)
	assert_eq(r["total"], 1 + 2 + 3 + 4 + 3, "kritický zásah zdvojí kostky, ne modifikátor")


func test_average_and_4d6() -> void:
	assert_eq(Dice.average("2d8+2"), 11)
	assert_eq(Dice.average("3d6"), 10)
	var d := Dice.new(5)
	d.force([1, 6, 6, 6])
	var rolls := Dice.ability_rolls_4d6(d)
	assert_eq(rolls.size(), 6)
	assert_eq(rolls[0]["total"], 18, "zahodí nejnižší")
