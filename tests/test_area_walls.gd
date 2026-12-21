# test_area_walls.gd – plošná kouzla se zastaví o zeď (Burning Hands, Thunderwave), okno je také zastaví,
# závěs ne.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _wiz(walls: Array, extra: Array = []) -> Array:
	var eng := F.engine()
	var cs: Array = [F.premade("ch_elarin", "eln", [1, 1], "u2"), F.monster("goblin_warrior", "g", [2, 1])]
	cs.append_array(extra)
	var st := F.start(eng, cs, F.grid2(12, 12, walls))
	return [eng, st]


func test_cone_stops_at_wall() -> void:
	var g := TacticalGrid.from_data(F.grid2(20, 20, [[7, 0, 7, 20]]))
	var cone := g.area_cells("cone", 15, Vector2i(5, 5), Vector2i(8, 5), true)
	assert_true(cone.has(Vector2i(6, 5)), "před zdí")
	assert_false(cone.has(Vector2i(7, 5)) or cone.has(Vector2i(8, 5)), "za zdí ne")
	var gc := TacticalGrid.from_data(F.grid2(20, 20, [[7, 0, 7, 20, "curtain"]]))
	assert_true(gc.area_cells("cone", 15, Vector2i(5, 5), Vector2i(8, 5), true).has(Vector2i(7, 5)), "závěs oblast nezastaví")
	var gw := TacticalGrid.from_data(F.grid2(20, 20, [[7, 0, 7, 20, "window"]]))
	assert_false(gw.area_cells("cone", 15, Vector2i(5, 5), Vector2i(8, 5), true).has(Vector2i(7, 5)), "okno ano")


func test_sphere_stops_at_wall() -> void:
	var g := TacticalGrid.from_data(F.grid2(20, 20, [[10, 0, 10, 20]]))
	var s := g.area_cells("sphere", 15, Vector2i(0, 0), Vector2i(8, 8), false)
	assert_true(s.has(Vector2i(9, 8)))
	assert_false(s.has(Vector2i(10, 8)), "koule nepřeleze zeď")


func test_burning_hands_blocked() -> void:
	var s := _wiz([[3, 0, 3, 12]], [F.monster("goblin_warrior", "g2", [3, 1])])
	var r := F.act(s[0], s[1], "eln", {"type": "cast", "spell_id": "burning_hands", "point": [3, 1]}, [4, 4, 4, 2, 2])
	assert_true(r["ok"], r["reason"])
	var hit := {}
	for d in F.find(r["events"], "damage_applied"):
		hit[d["data"]["target_id"]] = true
	assert_true(hit.has("g"), "goblin před zdí hoří")
	assert_false(hit.has("g2"), "goblin za zdí ne")


func test_thunderwave_blocked() -> void:
	var s := _wiz([[0, 2, 6, 2]], [F.monster("goblin_warrior", "g2", [2, 2])])
	s[1].creature("g")["hp"] = 40
	var r := F.act(s[0], s[1], "eln", {"type": "cast", "spell_id": "thunderwave", "point": [2, 1]}, [3, 3, 2, 2])
	assert_true(r["ok"], r["reason"])
	var hit := {}
	for d in F.find(r["events"], "damage_applied"):
		hit[d["data"]["target_id"]] = true
	assert_true(hit.has("g"))
	assert_false(hit.has("g2"), "zeď pod krychlí vlnu zastaví")
