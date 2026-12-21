# test_walls_movement.gd – pohyb se zdmi jako úsečkami (mapy v2): krok přes zeď, šikmo přes roh a konec zdi,
# konec zdi na půlce hrany, dveře (zavřené/otevřené/zamčené), okno, závěs, bariéra, nepřístupné pole,
# velký tvor 2×2 a nucený pohyb o zeď.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _g(walls: Array, regions: Dictionary = {}) -> TacticalGrid:
	return TacticalGrid.from_data(F.grid2(12, 12, walls, regions))


func test_orthogonal_step_through_wall() -> void:
	var g := _g([[3, 0, 3, 12]])
	assert_false(g.can_step(Vector2i(2, 5), Vector2i(3, 5)), "přes zeď ne")
	assert_true(g.can_step(Vector2i(1, 5), Vector2i(2, 5)))
	assert_false(g.reachable(Vector2i(0, 5), 500, 1, {}, false).has(Vector2i(4, 5)), "zeď přes celou mapu nejde obejít")
	var g2 := _g([[3, 0, 3, 8]])
	var r := g2.reachable(Vector2i(2, 5), 500, 1, {}, false)
	assert_true(r.has(Vector2i(3, 5)), "kolem konce zdi to jde")
	assert_eq(int(r[Vector2i(3, 5)]["cost"]), 35, "oklika pod zdí (2,5)→(3,8)→(3,5)… = 7 kroků")


func test_diagonal_corner_and_wall_end() -> void:
	var g := _g([[3, 2, 3, 5]])
	assert_false(g.can_step(Vector2i(2, 4), Vector2i(3, 5)), "šikmo přes spodní konec zdi")
	assert_false(g.can_step(Vector2i(2, 1), Vector2i(3, 2)), "šikmo přes horní konec zdi")
	assert_true(g.can_step(Vector2i(2, 5), Vector2i(3, 5)), "pod koncem zdi volno")
	assert_true(g.can_step(Vector2i(2, 5), Vector2i(3, 6)), "šikmo kousek pod zdí")
	# Roh dvou zdí (L): šikmo přes roh ne, rovně podél zdí ano.
	var gl := _g([[3, 3, 3, 6], [3, 3, 6, 3]])
	assert_false(gl.can_step(Vector2i(2, 2), Vector2i(3, 3)), "dovnitř přes roh L")
	assert_true(gl.can_step(Vector2i(2, 2), Vector2i(3, 2)))


func test_wall_ending_mid_edge() -> void:
	var g := _g([[3, 2, 3, 4.5]])
	assert_false(g.can_step(Vector2i(2, 4), Vector2i(3, 4)), "konec zdi uprostřed hrany se nedá proklouznout")
	var g2 := _g([[3, 2, 3, 4.4]])
	assert_true(g2.can_step(Vector2i(2, 4), Vector2i(3, 4)), "zeď končí před středem hrany")


func test_doors_closed_open_locked() -> void:
	var walls := [[3, 0, 3, 5], [3, 6, 3, 12], [3, 5, 3, 6, "door", "closed", "d1"]]
	var g := _g(walls)
	assert_false(g.can_step(Vector2i(2, 5), Vector2i(3, 5)), "zavřené dveře")
	g.set_wall_state("d1", "open")
	assert_true(g.can_step(Vector2i(2, 5), Vector2i(3, 5)), "otevřené dveře")
	assert_true(g.has_los(Vector2i(2, 5), Vector2i(6, 5)), "otevřenými dveřmi je vidět")
	g.set_wall_state("d1", "locked")
	assert_false(g.can_step(Vector2i(2, 5), Vector2i(3, 5)), "zamčené dveře")
	assert_false(g.has_los(Vector2i(2, 5), Vector2i(6, 5)))
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [2, 5])], F.grid2(12, 12, walls))
	assert_true(MoveAction.plan_path(st, st.creature("hero"), {"to": [4, 5]}).has("error"))
	var r := F.act(eng, st, "hero", {"type": "door", "door_id": "d1"})
	assert_true(r["ok"], r["reason"])
	assert_eq(st.creature("hero")["turn"]["object"], 0, "volná interakce s předmětem")
	assert_eq(MoveAction.plan_path(st, st.creature("hero"), {"to": [4, 5]}).get("cost", -1), 10)
	var locked := [[3, 0, 3, 5], [3, 6, 3, 12], [3, 5, 3, 6, "door", "locked", "d1"]]
	var st2 := F.start(eng, [F.hero("hero", [2, 5])], F.grid2(12, 12, locked))
	var r2 := F.act(eng, st2, "hero", {"type": "door", "door_id": "d1"})
	assert_false(r2["ok"], "zamčené dveře hráč neotevře")
	assert_true(r2["reason"].contains("zamčené"), r2["reason"])
	var st3 := F.start(eng, [F.hero("hero", [0, 5])], F.grid2(12, 12, walls))
	assert_false(F.act(eng, st3, "hero", {"type": "door", "door_id": "d1"})["ok"], "dveře musí být na dosah")
	var st4 := F.start(eng, [F.hero("hero", [3, 4])], F.grid2(12, 12, walls))
	assert_true(F.act(eng, st4, "hero", {"type": "door", "door_id": "d1"})["ok"], "z políčka, jehož roh se dotýká dveří")
	var st5 := F.start(eng, [F.hero("hero", [4, 4])], F.grid2(12, 12, walls))
	assert_false(F.act(eng, st5, "hero", {"type": "door", "door_id": "d1"})["ok"], "o políčko dál už ne")


func test_window_curtain_barrier() -> void:
	for kind in ["window", "barrier", "wall"]:
		var g := _g([[3, 0, 3, 12, kind]])
		assert_false(g.can_step(Vector2i(2, 5), Vector2i(3, 5)), "%s blokuje pohyb" % kind)
	var gc := _g([[3, 0, 3, 12, "curtain"]])
	assert_true(gc.can_step(Vector2i(2, 5), Vector2i(3, 5)), "závěsem se projde")
	assert_eq(int(gc.reachable(Vector2i(2, 5), 30, 1, {}, false)[Vector2i(4, 5)]["cost"]), 10)


func test_blocked_cell() -> void:
	var g := _g([], {"blocked": [[5, 5]], "difficult": [[2, 2]], "water": [[3, 3]], "hazard": [[4, 4]]})
	assert_true(g.is_blocked(Vector2i(5, 5)))
	assert_false(g.can_step(Vector2i(4, 5), Vector2i(5, 5)), "na nepřístupné pole se nevstoupí")
	assert_false(g.can_step(Vector2i(4, 5), Vector2i(5, 4)), "šikmo kolem rohu sloupu ne")
	assert_true(g.can_step(Vector2i(4, 4), Vector2i(5, 4)))
	assert_false(g.has_los(Vector2i(4, 5), Vector2i(6, 5)), "sloup blokuje výhled")
	assert_true(g.is_difficult(Vector2i(2, 2)) and g.is_difficult(Vector2i(3, 3)), "voda je obtížný terén")
	assert_false(g.is_difficult(Vector2i(4, 4)), "nebezpečí pravidla nemění")
	assert_eq(g.step_cost(Vector2i(3, 3), 1, {}, false), 10)


func test_large_creature() -> void:
	var g := _g([[2, 1, 2, 2]])
	assert_false(g.can_step(Vector2i(0, 0), Vector2i(1, 0), 2), "spodní políčko velkého tvora narazí do zdi")
	assert_true(g.can_step(Vector2i(0, 0), Vector2i(0, 1), 2))
	var gb := _g([], {"blocked": [[3, 1]]})
	assert_false(gb.can_step(Vector2i(1, 0), Vector2i(2, 0), 2), "cílová políčka nesmí být nepřístupná")
	var eng := F.engine()
	var big := F.hero("big", [0, 0], {"size": "large"})
	var st := F.start(eng, [big], F.grid2(12, 12, [[2, 1, 2, 2]]))
	assert_true(MoveAction.plan_path(st, st.creature("big"), {"path": [[1, 0]]}).has("error"))
	assert_eq(MoveAction.plan_path(st, st.creature("big"), {"path": [[0, 1]]}).get("cost", -1), 5)


func test_forced_movement_stops_at_wall() -> void:
	var eng := F.engine()
	var cs: Array = [F.premade("ch_elarin", "eln", [1, 1], "u2"), F.monster("goblin_warrior", "g", [2, 1])]
	var st := F.start(eng, cs, F.grid2(12, 12, [[4, 0, 4, 5]]))
	st.creature("g")["hp"] = 40
	var r := F.act(eng, st, "eln", {"type": "cast", "spell_id": "thunderwave", "point": [2, 1]}, [3, 3, 2])
	assert_true(r["ok"], r["reason"])
	assert_eq(st.creature("g")["pos"], [3, 1], "odhození se zastaví před zdí")
