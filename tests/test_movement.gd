# test_movement.gd – cena diagonál, obtížný terén, průchod spojenci, roh zdi, nepřátelé, plazení.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func test_diagonal_cost() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [0, 0])], F.grid())
	var plan := MoveAction.plan_path(st, st.creature("hero"), {"to": [6, 6]})
	assert_eq(plan.get("cost", -1), 30, "diagonála = 5 stop")
	var plan2 := MoveAction.plan_path(st, st.creature("hero"), {"to": [7, 0]})
	assert_true(plan2.has("error"), "35 stop je víc než rychlost 30")
	var r := F.act(eng, st, "hero", {"type": "move", "to": [6, 6]})
	assert_true(r["ok"], r["reason"])
	assert_eq(st.creature("hero")["pos"], [6, 6])
	assert_eq(st.creature("hero")["turn"]["move_left"], 0)


func test_difficult_terrain() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [0, 0])], F.grid(12, 12, [], [[1, 0], [2, 0]]))
	var plan := MoveAction.plan_path(st, st.creature("hero"), {"path": [[1, 0], [2, 0], [3, 0]]})
	assert_eq(plan.get("cost", -1), 25, "2× obtížný terén (10) + 5")
	var plan2 := MoveAction.plan_path(st, st.creature("hero"), {"to": [3, 0]})
	assert_eq(plan2.get("cost", -1), 15, "Dijkstra obejde suť diagonálou")


func test_allies_pass_enemies_block() -> void:
	var eng := F.engine()
	var ally := F.hero("ally", [1, 0])
	var st := F.start(eng, [F.hero("hero", [0, 0]), ally, F.monster("goblin_warrior", "g", [1, 2])], F.grid())
	var p := MoveAction.plan_path(st, st.creature("hero"), {"path": [[1, 0], [2, 0]]})
	assert_eq(p.get("cost", -1), 15, "prostor spojence = obtížný terén")
	var p2 := MoveAction.plan_path(st, st.creature("hero"), {"path": [[1, 0]]})
	assert_true(p2.has("error"), "nelze skončit v prostoru spojence")
	var p3 := MoveAction.plan_path(st, st.creature("hero"), {"path": [[0, 1], [1, 2], [2, 2]]})
	assert_true(p3.has("error"), "přes nepřítele nelze projít")


func test_corner_cutting() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [0, 0])], F.grid(12, 12, [[1, 0]]))
	var p := MoveAction.plan_path(st, st.creature("hero"), {"path": [[1, 1]]})
	assert_true(p.has("error"), "diagonála nesmí řezat roh zdi")
	var p2 := MoveAction.plan_path(st, st.creature("hero"), {"to": [2, 0]})
	assert_eq(p2.get("cost", -1), 20, "obejde zeď bez řezání rohů")


func test_prone_crawl_and_stand() -> void:
	var eng := F.engine()
	var h := F.hero("hero", [0, 0])
	h["conditions"] = [{"id": "prone", "source": "", "ends": {}}]
	var st := F.start(eng, [h], F.grid())
	var p := MoveAction.plan_path(st, st.creature("hero"), {"path": [[1, 0], [2, 0]]})
	assert_eq(p.get("cost", -1), 20, "plazení stojí 10 za buňku")
	var r := F.act(eng, st, "hero", {"type": "stand_up"})
	assert_true(r["ok"], r["reason"])
	assert_false(Conditions.has(st.creature("hero"), "prone"))
	assert_eq(st.creature("hero")["turn"]["move_left"], 15, "vstát stojí polovinu rychlosti")


func test_doors_block_until_opened() -> void:
	var eng := F.engine()
	var walls := [[3, 0], [3, 2], [3, 3], [3, 4], [3, 5], [3, 6], [3, 7], [3, 8], [3, 9], [3, 10], [3, 11]]
	var g := F.grid(12, 12, walls, [], {"d1": {"cell": [3, 1], "open": false, "locked": false, "secret": false}})
	var st := F.start(eng, [F.hero("hero", [2, 1])], g)
	assert_true(MoveAction.plan_path(st, st.creature("hero"), {"to": [4, 1]}).has("error"))
	var r := F.act(eng, st, "hero", {"type": "door", "door_id": "d1"})
	assert_true(r["ok"], r["reason"])
	assert_eq(st.creature("hero")["turn"]["object"], 0, "volná interakce s předmětem")
	assert_eq(st.creature("hero")["turn"]["action"], 1)
	assert_eq(MoveAction.plan_path(st, st.creature("hero"), {"to": [4, 1]}).get("cost", -1), 10)


func test_speed_zero_cannot_move() -> void:
	var eng := F.engine()
	var h := F.hero("hero", [0, 0])
	h["conditions"] = [{"id": "restrained", "source": "", "ends": {}}]
	var st := F.start(eng, [h], F.grid())
	assert_false(F.act(eng, st, "hero", {"type": "move", "to": [1, 0]})["ok"])


func test_large_creature_footprint() -> void:
	var eng := F.engine()
	var big := F.hero("big", [0, 0], {"size": "large"})
	var st := F.start(eng, [big], F.grid(12, 12, [[3, 1]]))
	var p := MoveAction.plan_path(st, st.creature("big"), {"path": [[1, 0], [2, 0]]})
	assert_true(p.has("error"), "2×2 tvor se nevejde vedle zdi (3,1)")
	var p2 := MoveAction.plan_path(st, st.creature("big"), {"path": [[1, 0]]})
	assert_eq(p2.get("cost", -1), 5)
