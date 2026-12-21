# test_los_cover.gd – výhled, krytí ½ / ¾ / úplné, krytí tvory, plošné oblasti.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func test_line_of_sight() -> void:
	var g := TacticalGrid.from_data(F.grid(12, 12, [[5, 5]]))
	assert_false(g.has_los(Vector2i(4, 5), Vector2i(6, 5)), "zeď mezi")
	assert_true(g.has_los(Vector2i(4, 4), Vector2i(6, 4)))
	assert_true(g.has_los(Vector2i(0, 0), Vector2i(11, 1)))
	assert_false(g.has_los(Vector2i(0, 0), Vector2i(11, 11)), "diagonála přes střed zdi")


func test_diagonal_wall_blocks_sight() -> void:
	var g := TacticalGrid.from_data(F.grid(12, 12, [[1, 0], [0, 1]]))
	assert_false(g.has_los(Vector2i(0, 0), Vector2i(2, 2)), "skrz diagonální mezeru mezi zdmi se nevidí")


func test_cover_levels() -> void:
	var g0 := TacticalGrid.from_data(F.grid(12, 12))
	assert_eq(g0.cover(Vector2i(0, 5), Vector2i(6, 5)), 0, "bez krytí")
	var g1 := TacticalGrid.from_data(F.grid(12, 12, [[5, 5]]))
	assert_eq(g1.cover(Vector2i(2, 0), Vector2i(6, 5)), 1, "sloup před cílem při pohledu šikmo = poloviční krytí")
	assert_eq(g1.cover(Vector2i(0, 3), Vector2i(6, 5)), 2, "sloup před cílem z dálky = ¾ krytí")
	# Rohy políček jsou posunuté o kousek dovnitř: sloup přesně v řadě mezi útočníkem a cílem zakryje všechny čáry.
	assert_eq(g1.cover(Vector2i(0, 5), Vector2i(6, 5)), 3, "sloup přímo v řadě = úplné krytí")
	var col: Array = []
	for y in range(2, 9):
		col.append([5, y])
	var g2 := TacticalGrid.from_data(F.grid(12, 12, col))
	assert_eq(g2.cover(Vector2i(0, 5), Vector2i(6, 5)), 3, "za zdí = úplné krytí")
	# ¾: cíl za rohem zdi (vidí jen malý kus)
	var l_wall: Array = [[5, 3], [5, 4], [5, 5], [6, 5], [7, 5]]
	var g3 := TacticalGrid.from_data(F.grid(12, 12, l_wall))
	var c3 := g3.cover(Vector2i(2, 7), Vector2i(6, 4))
	assert_true(c3 >= 2, "cíl schovaný za rohem má aspoň ¾ krytí (je %d)" % c3)


func test_creature_gives_half_cover() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("a", [0, 5]), F.hero("b", [3, 5]), F.monster("goblin_warrior", "t", [6, 5])], F.grid())
	assert_eq(st.cover_between(st.creature("a"), st.creature("t")), 1)
	assert_eq(TacticalGrid.cover_bonus(1), 2)
	assert_eq(TacticalGrid.cover_bonus(2), 5)


func test_total_cover_prevents_attack() -> void:
	var eng := F.engine()
	var col: Array = []
	for y in range(0, 12):
		col.append([5, y])
	var st := F.start(eng, [F.hero("a", [0, 5]), F.monster("goblin_warrior", "t", [8, 5])], F.grid(12, 12, col))
	var r := F.act(eng, st, "a", {"type": "attack", "attack_id": "longbow", "target_id": "t"})
	assert_false(r["ok"])


func test_area_shapes() -> void:
	var g := TacticalGrid.from_data(F.grid(20, 20))
	var cube := g.area_cells("cube", 15, Vector2i(5, 5), Vector2i(6, 5), true)
	assert_eq(cube.size(), 9, "krychle 15 stop = 3×3")
	assert_true(cube.has(Vector2i(6, 4)) and cube.has(Vector2i(8, 6)))
	assert_false(cube.has(Vector2i(5, 5)), "sesilatel není v krychli")
	var cone := g.area_cells("cone", 15, Vector2i(5, 5), Vector2i(8, 5), true)
	assert_true(cone.has(Vector2i(6, 5)) and cone.has(Vector2i(8, 5)))
	assert_true(cone.has(Vector2i(8, 4)) and cone.has(Vector2i(8, 6)), "kužel se rozšiřuje")
	assert_false(cone.has(Vector2i(5, 5)))
	assert_false(cone.has(Vector2i(4, 5)), "kužel nemíří dozadu")
	var sphere := g.area_cells("sphere", 10, Vector2i(0, 0), Vector2i(10, 10), false)
	assert_true(sphere.has(Vector2i(10, 10)) and sphere.has(Vector2i(12, 10)) and sphere.has(Vector2i(10, 8)))
	assert_false(sphere.has(Vector2i(13, 10)))
	var line := g.area_cells("line", 30, Vector2i(2, 2), Vector2i(10, 2), true)
	assert_eq(line.size(), 6)
	var gw := TacticalGrid.from_data(F.grid(20, 20, [[7, 5]]))
	var cone2 := gw.area_cells("cone", 15, Vector2i(5, 5), Vector2i(8, 5), true)
	assert_false(cone2.has(Vector2i(8, 5)), "oblast nejde skrz zeď")
