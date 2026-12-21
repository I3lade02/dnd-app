# test_content.gd – validace obsahu SRD a demo kampaně (povinná pole, odkazy, demo mapa a encounter).
extends "res://tests/test_base.gd"


func test_srd_content_valid() -> void:
	var errs := ContentValidator.validate_db(ContentDB.load_default())
	assert_eq(errs.size(), 0, "\n".join(errs))


func test_demo_content_valid() -> void:
	var errs := ContentValidator.validate_demo(ContentDB.load_default())
	assert_eq(errs.size(), 0, "\n".join(errs))


func test_content_counts() -> void:
	var db := ContentDB.load_default()
	assert_eq(db.all("weapons").size(), 38)
	assert_eq(db.all("conditions").size(), 15)
	assert_eq(db.all("skills").size(), 18)
	assert_eq(db.all("classes").size(), 4)
	assert_eq(db.all("species").size(), 5)
	assert_eq(db.all("backgrounds").size(), 4)
	for sid in ["fire_bolt", "ray_of_frost", "shocking_grasp", "sacred_flame", "spare_the_dying", "guidance",
			"magic_missile", "shield", "burning_hands", "thunderwave", "mage_armor", "cure_wounds", "healing_word",
			"bless", "guiding_bolt", "shield_of_faith"]:
		assert_false(db.spell(sid).is_empty(), "kouzlo %s" % sid)
	for mid in ["goblin_warrior", "wolf", "skeleton", "zombie", "bandit"]:
		assert_false(db.monster(mid).is_empty(), "monstrum %s" % mid)


func test_demo_map_grid() -> void:
	var m := MapData.normalize(JsonUtil.load_file("res://data/demo/map_cave1.json", {}))
	var g := TacticalGrid.from_data(MapData.grid_data(m))
	assert_eq(g.w, 24)
	assert_eq(g.h, 16)
	assert_true(g.is_difficult(Vector2i(8, 3)), "suť")
	assert_eq(str(g.door("door1").get("state", "")), "closed")
	assert_false(g.is_blocked(Vector2i(1, 7)), "vstup")
	# Z chodby se dá dojít k dveřím.
	var r := g.reachable(Vector2i(1, 7), 500, 1, {}, false)
	assert_true(r.has(Vector2i(16, 4)))
	assert_false(r.has(Vector2i(18, 4)), "zavřené dveře")
