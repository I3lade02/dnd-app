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
	assert_eq(db.all("classes").size(), 12)
	assert_eq(db.all("species").size(), 9)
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
	assert_true(g.is_difficult(Vector2i(8, 5)), "suť")
	assert_eq(str(g.door("door1").get("state", "")), "closed")
	assert_false(g.is_blocked(Vector2i(1, 7)), "vstup")
	# Z chodby se dá dojít k dveřím.
	var r := g.reachable(Vector2i(1, 7), 500, 1, {}, false)
	assert_true(r.has(Vector2i(19, 7)))
	assert_false(r.has(Vector2i(20, 7)), "zavřené dveře")
	assert_false(g.has_los(Vector2i(19, 7), Vector2i(21, 7)))
	g.set_wall_state("door1", "open")
	assert_true(g.has_los(Vector2i(19, 7), Vector2i(21, 7)))
	var opened := g.reachable(Vector2i(1, 7), 500, 1, {}, false)
	for y in g.h:
		for x in g.w:
			var cell := Vector2i(x, y)
			assert_eq(opened.has(cell), not g.is_blocked(cell), "dostupnost %s po otevření" % cell)
	for spawn in m["spawns"]:
		assert_true(r.has(TacticalGrid.v2i(spawn["cell"])), "spawn ve vstupní chodbě")
	for area in m["areas"]:
		assert_false(area["cells"].is_empty())
		for cell in area["cells"]:
			assert_true(opened.has(TacticalGrid.v2i(cell)), "nepřístupné pole v oblasti " + area["name"])
	assert_true(g.is_water(Vector2i(12, 12)))
	for encounter in JsonUtil.load_file("res://data/demo/encounters.json", []):
		for item in encounter["monsters"]:
			assert_true(r.has(TacticalGrid.v2i(item["cell"])), "hlídka na dosažitelném poli")
		for cell in encounter["party_cells"]:
			assert_true(r.has(TacticalGrid.v2i(cell)), "družina na dosažitelném poli")
