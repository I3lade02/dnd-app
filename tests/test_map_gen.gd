# test_map_gen.gd – generátor map: platné mapy, dosažitelné místnosti pravidly hry, stejné semínko = stejná mapa.
extends "res://tests/test_base.gd"


func _gen(kind: String, size: String, s: int) -> Dictionary:
	var r := MapGen.make(kind, size, s, {"id": "map_t", "name": "T"})
	var rnd := RandomNumberGenerator.new()
	rnd.seed = s
	MapGen.dress_all(r, rnd)
	return r


func test_maps_are_valid_and_connected() -> void:
	for kind in MapGen.KINDS:
		for size in MapGen.SIZES:
			for s in ([1, 2, 3, 4] if size != "large" else [5, 6]):
				var r := _gen(kind, size, s)
				var tag := "%s/%s/%d" % [kind, size, s]
				var errs := ContentValidator.validate_map(r["map"])
				assert_eq(errs, [], tag)
				assert_true(r["rooms"].size() >= 4, tag + " místností %d" % r["rooms"].size())
				# Dojde družina pravidly hry do každé místnosti? (dveře otevřené)
				var m: Dictionary = r["map"].duplicate(true)
				for wd in m["walls"]:
					if MapData.is_door(wd):
						wd["state"] = "open"
				var g := TacticalGrid.from_data(MapData.grid_data(m))
				var sp: Array = m["spawns"][0]["cell"]
				var can := g.reachable(Vector2i(int(sp[0]), int(sp[1])), 100000, 1, {}, false)
				for room in r["rooms"]:
					var ok: int = room["cells"].filter(func(c): return can.has(c)).size()
					assert_true(ok >= room["cells"].size() * 0.9, "%s místnost %d: dosažitelných %d z %d" % [tag, room["id"], ok, room["cells"].size()])
				assert_true(m["spawns"].size() >= 4, tag)
				assert_true(r["rooms"].filter(func(x): return x["role"] == "goal").size() == 1 and r["rooms"].filter(func(x): return x["role"] == "entry").size() == 1, tag)
				assert_true(m["walls"].size() < 1200, "%s zdí %d" % [tag, m["walls"].size()])


func test_same_seed_same_map() -> void:
	for kind in MapGen.KINDS:
		var a := _gen(kind, "medium", 77)
		assert_eq(JSON.stringify(a["map"]), JSON.stringify(_gen(kind, "medium", 77)["map"]), kind)
		assert_true(JSON.stringify(a["map"]) != JSON.stringify(_gen(kind, "medium", 78)["map"]), kind)


func test_monsters_and_party_have_room() -> void:
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 4
	for kind in MapGen.KINDS:
		var r := _gen(kind, "medium", 11)
		for room in r["rooms"]:
			if room["role"] == "entry":
				continue
			var sp := MapGen.spots(r, room["id"], [2, 1, 1, 1], rnd)
			assert_eq(sp.filter(func(x): return x != null).size(), 4, "%s %d" % [kind, room["id"]])
			var pc := MapGen.approach(r, room["id"], 6)
			assert_eq(pc.size(), 6, kind)
			assert_true(pc.all(func(c): return not sp.has(c)) or room["cells"].size() < 20, kind)


func test_secret_door_hides_a_leaf_room() -> void:
	var found := 0
	for s in 20:
		var r := _gen("dungeon", "medium", s)
		if r["rooms"].any(func(x): return x["role"] == "secret"):
			found += 1
			assert_true(r["map"]["walls"].any(func(wd): return wd["kind"] == "secret_door"), "semínko %d" % s)
	assert_true(found >= 8, "tajná komora v %d z 20" % found)
