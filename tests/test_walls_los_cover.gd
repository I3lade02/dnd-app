# test_walls_los_cover.gd – výhled a krytí přes úsečky: ½ / ¾ / úplné, čára po hraně, škvíra mezi zdmi,
# okno (vidíš, úplné krytí), závěs (nevidíš, bez krytí), útok na blízko přes okno, příležitostný útok přes zeď.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _g(walls: Array, regions: Dictionary = {}) -> TacticalGrid:
	return TacticalGrid.from_data(F.grid2(12, 12, walls, regions))


func test_los_through_segments() -> void:
	var g := _g([[5, 3, 5, 7]])
	assert_false(g.has_los(Vector2i(3, 5), Vector2i(7, 5)), "zeď mezi")
	assert_true(g.has_los(Vector2i(3, 1), Vector2i(7, 1)), "nad zdí volno")
	assert_true(g.has_los(Vector2i(3, 5), Vector2i(4, 9)))
	# Čára přesně přes konec zdi (jen z jedné strany) neblokuje, škvíra mezi dvěma zdmi ano.
	var g1 := _g([[2, 0, 2, 2]])
	assert_true(g1.has_los(Vector2i(0, 3), Vector2i(4, 1)), "kolem konce zdi")
	assert_false(g1.has_los(Vector2i(0, 1), Vector2i(4, 1)), "přes zeď ne")
	var gap := _g([[1, 1, 1, 0], [1, 1, 2, 1], [1, 1, 0, 1], [1, 1, 1, 2]])
	assert_false(gap.has_los(Vector2i(0, 0), Vector2i(2, 2)), "kříž zdí: šikmo středem ne")
	var corner := _g([[1, 1, 2, 1], [1, 1, 1, 0]])
	assert_true(corner.has_los(Vector2i(0, 0), Vector2i(2, 2)), "roh jedné zdi (obě ramena na jedné straně) nebrání")
	var diag := _g([[1, 1, 2, 1], [1, 1, 1, 0], [1, 1, 0, 1], [1, 1, 1, 2]])
	assert_false(diag.has_los(Vector2i(0, 0), Vector2i(2, 2)), "dvě zdi šikmo proti sobě – škvírou se nevidí")


func test_cover_levels() -> void:
	var g0 := _g([])
	assert_eq(g0.cover(Vector2i(0, 5), Vector2i(6, 5)), 0, "bez krytí")
	# Zeď přes celou šířku cíle = úplné krytí
	var g3 := _g([[5, 2, 5, 9]])
	assert_eq(g3.cover(Vector2i(0, 5), Vector2i(6, 5)), 3)
	# Nízká zídka jen na polovině hrany cíle: z boku ½
	var gh := _g([[6, 5, 6, 5.5]])
	var c := gh.cover(Vector2i(0, 5), Vector2i(6, 5))
	assert_true(c == 1 or c == 2, "kus zdi u cíle = ½ nebo ¾ (je %d)" % c)
	# Roh zdi zakrývá cíl ze tří čtvrtin
	var gl := _g([[5, 3, 5, 6], [5, 6, 8, 6]])
	assert_true(gl.cover(Vector2i(2, 7), Vector2i(6, 4)) >= 2, "cíl za rohem má aspoň ¾ krytí")
	# Čára po hraně: zeď ležící na hraně řady útočníka i cíle nezakrývá (rohy jsou posunuté dovnitř).
	var ge := _g([[0, 5, 12, 5]])
	assert_eq(ge.cover(Vector2i(0, 5), Vector2i(6, 5)), 0, "zeď po horní hraně řady")


func test_window_and_curtain() -> void:
	var gw := _g([[5, 0, 5, 12, "window"]])
	assert_true(gw.has_los(Vector2i(3, 5), Vector2i(7, 5)), "oknem je vidět")
	assert_eq(gw.cover(Vector2i(4, 5), Vector2i(5, 5)), 3, "okno = úplné krytí i u souseda")
	var gc := _g([[5, 0, 5, 12, "curtain"]])
	assert_false(gc.has_los(Vector2i(3, 5), Vector2i(7, 5)), "přes závěs není vidět")
	assert_eq(gc.cover(Vector2i(4, 5), Vector2i(5, 5)), 0, "závěs nekryje")
	var gb := _g([[5, 0, 5, 12, "barrier"]])
	assert_true(gb.has_los(Vector2i(3, 5), Vector2i(7, 5)))
	assert_eq(gb.cover(Vector2i(4, 5), Vector2i(5, 5)), 0, "bariéra jen zakáže pohyb")


func test_melee_through_window_forbidden() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [4, 5]), F.monster("goblin_warrior", "g", [5, 5])], F.grid2(12, 12, [[5, 0, 5, 12, "window"]]))
	var r := F.act(eng, st, "hero", {"type": "attack", "attack_id": "longsword", "target_id": "g"})
	assert_false(r["ok"], "přes okno se na blízko neútočí")
	var st2 := F.start(eng, [F.hero("hero", [4, 5]), F.monster("goblin_warrior", "g", [5, 5])], F.grid2(12, 12, [[5, 0, 5, 12, "curtain"]]))
	var r2 := F.act(eng, st2, "hero", {"type": "attack", "attack_id": "longsword", "target_id": "g"}, [15, 4])
	assert_true(r2["ok"], "přes závěs ano (%s)" % r2["reason"])


func test_no_opportunity_attack_through_wall() -> void:
	var eng := F.engine()
	# Goblin je za oknem: hrdina odchází z jeho dosahu, ale přes okno se útočit nedá → žádná výzva.
	var st := F.start(eng, [F.hero("hero", [4, 5]), F.monster("goblin_warrior", "g", [5, 5])], F.grid2(12, 12, [[5, 0, 5, 12, "window"]]))
	var r := F.act(eng, st, "hero", {"type": "move", "to": [1, 5]})
	assert_true(r["ok"], r["reason"])
	assert_eq(r["pending"], null, "příležitostný útok přes okno se nespustí")
	assert_eq(st.creature("hero")["pos"], [1, 5])
	# Bez zdi se spustí.
	var st2 := F.start(eng, [F.hero("hero", [4, 5]), F.monster("goblin_warrior", "g", [5, 5])], F.grid2(12, 12, []))
	var r2 := F.act(eng, st2, "hero", {"type": "move", "to": [1, 5]})
	assert_true(r2["pending"] != null, "bez zdi výzva přijde")
