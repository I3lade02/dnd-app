# test_character_builder.gd – předpřipravené postavy projdou validací a mají správné odvozené hodnoty;
# neplatné volby validace zachytí.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _premade(id: String) -> Dictionary:
	for ch in JsonUtil.load_file("res://data/demo/premade.json", []):
		if ch["id"] == id:
			return ch
	return {}


func test_all_premades_valid() -> void:
	for ch in JsonUtil.load_file("res://data/demo/premade.json", []):
		var errs := CharacterBuilder.validate(ch, F.db())
		assert_eq(errs.size(), 0, "%s: %s" % [ch["name"], str(errs)])


func test_thorin_fighter() -> void:
	var b := CharacterBuilder.build(_premade("ch_thorin"), F.db())
	assert_true(b["ok"], str(b["errors"]))
	var d := CharacterBuilder.derive(b["character"], F.db())
	assert_eq(d["abilities"]["str"], 17)
	assert_eq(d["hp_max"], 10 + 2 + 1, "d10 + Con 2 + Dwarven Toughness")
	assert_eq(d["ac"], 16, "Chain Mail")
	assert_eq(d["speed"], 30)
	assert_eq(d["saves"]["str"], 5)
	assert_eq(d["skills"]["athletics"], 5, "Soldier")
	var gs := {}
	for a in d["attacks"]:
		if a["id"] == "greatsword":
			gs = a
	assert_eq(gs["to_hit"], 5)
	assert_eq(gs["damage"][0]["dice"], "2d6")
	assert_eq(gs["mastery"], "graze")
	assert_true(gs["gwf"])
	assert_has(d["features"], "second_wind")
	assert_has(d["resist"], "poison")


func test_pip_rogue() -> void:
	var b := CharacterBuilder.build(_premade("ch_pip"), F.db())
	assert_true(b["ok"], str(b["errors"]))
	var d := CharacterBuilder.derive(b["character"], F.db())
	assert_eq(d["abilities"]["dex"], 17)
	assert_eq(d["ac"], 14, "Leather 11 + 3")
	assert_eq(d["skills"]["stealth"], 3 + 4, "Expertise")
	assert_eq(d["initiative"], 3 + 2, "Alert")
	assert_eq(d["sneak_dice"], "1d6")
	assert_eq(d["size"], "small")
	assert_eq(d["hp_max"], 8 + 2)


func test_mara_cleric() -> void:
	var b := CharacterBuilder.build(_premade("ch_mara"), F.db())
	assert_true(b["ok"], str(b["errors"]))
	var c: Dictionary = b["character"]
	var d := CharacterBuilder.derive(c, F.db())
	assert_eq(d["ac"], 13 + 0 + 2, "Chain Shirt + Shield")
	assert_eq(d["spellcasting"]["dc"], 13)
	assert_eq(d["slots"]["1"]["max"], 2)
	assert_has(d["spells"], "shield_of_faith")
	assert_eq(d["free_casts"]["shield_of_faith"]["max"], 1)
	assert_true(c["heroic_inspiration"], "Human: Resourceful")
	assert_has(d["skill_prof"], "athletics", "Skilled")


func test_elarin_wizard() -> void:
	var b := CharacterBuilder.build(_premade("ch_elarin"), F.db())
	assert_true(b["ok"], str(b["errors"]))
	var d := CharacterBuilder.derive(b["character"], F.db())
	assert_eq(d["hp_max"], 6 + 2)
	assert_eq(d["ac"], 12)
	assert_eq(d["ac_mage_armor"], 15)
	assert_eq(d["skills"]["perception"], 1 + 2, "Keen Senses")


func test_invalid_choices_rejected() -> void:
	var ch := _premade("ch_thorin").duplicate(true)
	ch["base_abilities"]["str"] = 16
	assert_true(CharacterBuilder.validate(ch, F.db()).size() > 0, "není standardní sada")
	var ch2 := _premade("ch_thorin").duplicate(true)
	ch2["background_bonus"] = {"str": 2, "wis": 1}
	assert_true(CharacterBuilder.validate(ch2, F.db()).size() > 0, "Wis není u Soldier")
	var ch3 := _premade("ch_thorin").duplicate(true)
	ch3["skills"] = ["athletics", "perception"]
	assert_true(CharacterBuilder.validate(ch3, F.db()).size() > 0, "athletics už dává Soldier")
	var ch4 := _premade("ch_elarin").duplicate(true)
	ch4["prepared"] = ["cure_wounds", "shield", "burning_hands", "mage_armor"]
	assert_true(CharacterBuilder.validate(ch4, F.db()).size() > 0, "kouzlo mimo knihu")
	var ch5 := _premade("ch_pip").duplicate(true)
	ch5["name"] = "  "
	assert_true(CharacterBuilder.validate(ch5, F.db()).size() > 0)


func test_point_buy() -> void:
	assert_eq(CharacterBuilder.point_buy_cost({"str": 15, "dex": 15, "con": 15, "int": 8, "wis": 8, "cha": 8}), 27)
	assert_eq(CharacterBuilder.point_buy_cost({"str": 8, "dex": 8, "con": 8, "int": 8, "wis": 8, "cha": 8}), 0)
	var ch := _premade("ch_thorin").duplicate(true)
	ch["ability_method"] = "point_buy"
	ch["base_abilities"] = {"str": 15, "dex": 14, "con": 14, "int": 8, "wis": 10, "cha": 8}
	assert_eq(CharacterBuilder.validate(ch, F.db()).size(), 0)
	ch["base_abilities"]["cha"] = 15
	assert_true(CharacterBuilder.validate(ch, F.db()).size() > 0)


func test_to_creature_and_sync_back() -> void:
	var b := CharacterBuilder.build(_premade("ch_thorin"), F.db())
	var c: Dictionary = b["character"]
	c["owner_user_id"] = "hrac1"
	var cr := CharacterBuilder.to_creature(c, F.db(), "pc1")
	assert_eq(cr["controller"], "hrac1")
	assert_eq(cr["hp"], 13)
	assert_eq(cr["resources"]["second_wind"]["max"], 2)
	cr["hp"] = 3
	cr["resources"]["second_wind"]["current"] = 1
	var back := CharacterBuilder.sync_from_creature(c, cr)
	assert_eq(back["hp"]["current"], 3)
	assert_eq(back["resources"]["second_wind"]["current"], 1)
	var cr2 := CharacterBuilder.to_creature(back, F.db(), "pc1")
	assert_eq(cr2["hp"], 3)
	assert_eq(cr2["resources"]["second_wind"]["current"], 1)
