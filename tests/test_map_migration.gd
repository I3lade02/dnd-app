# test_map_migration.gd – převod map v1 (zdi jako buňky, podlahy, dveře jako objekty) na v2 (úsečky):
# struktura, dveře, terén, idempotence, srovnání průchodnosti / výhledu / krytí se starou mřížkou
# (tests/legacy/grid_v1.gd) na demo mapě a načtení staré kampaně (události i snapshot) do v2.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")
const OldGrid = preload("res://tests/legacy/grid_v1.gd")
const V1_MAP := "res://tests/legacy/map_cave1_v1.json"


func _v1() -> Dictionary:
	return JsonUtil.load_file(V1_MAP, {})


func test_structure() -> void:
	var v1 := _v1()
	var m := MapData.normalize(v1)
	assert_eq(int(m["version"]), 2)
	assert_eq(MapData.cols(m), 24)
	assert_eq(MapData.rows(m), 16)
	assert_eq(m["background"], null)
	assert_eq(str(m["vision"]["mode"]), "manual", "převedená mapa má ruční mlhu")
	assert_eq(m["vision"]["revealed"].size(), v1["fog"]["revealed"].size(), "odkryté buňky zůstaly")
	for k in ["width", "height", "layers", "fog"]:
		assert_not_has(m, k)
	var door := MapData.find_wall(m["walls"], "door1")
	assert_eq(str(door["kind"]), "door")
	assert_eq(str(door["state"]), "closed")
	assert_eq(door["a"], [17.5, 4.0], "dveře vedou středem původního políčka napříč chodbou")
	assert_eq(door["b"], [17.5, 5.0])
	for o in m["objects"]:
		assert_ne(str(o["kind"]), "door", "dveře už nejsou objekt")
	var walls_v1 := 0
	for row in v1["layers"]["walls"]:
		for c in row:
			walls_v1 += 1 if c else 0
	assert_eq(m["regions"]["blocked"].size(), walls_v1, "buňky zdí jsou nepřístupné")
	assert_true(m["regions"]["difficult"].has([8, 3]), "suť je obtížný terén")
	assert_true(m["regions"]["water"].size() > 0, "voda")
	for wd in m["walls"]:
		var a: Array = wd["a"]
		var b: Array = wd["b"]
		assert_true(a[0] == b[0] or a[1] == b[1], "převedené zdi jsou svislé nebo vodorovné")
	assert_true(m["walls"].size() < 80, "sousední úseky jsou sloučené (%d)" % m["walls"].size())
	assert_eq(MapData.normalize(m), m, "převod je idempotentní")
	assert_eq(ContentValidator.validate_map(m), [], "převedená mapa projde validátorem")


func test_floors_doors_and_secret() -> void:
	var v1 := {"id": "m", "name": "M", "width": 5, "height": 3, "layers": {
		"floor": [["stone", "mud", "brush", "ice", "water"], ["grass", "void", "stone", "stone", "stone"], ["stone", "stone", "stone", "", "stone"]],
		"walls": [[false, false, false, false, false], [false, false, true, false, true], [false, false, true, false, true]],
		"objects": [{"id": "d1", "kind": "door", "cell": [3, 1], "state": "closed", "locked": true, "secret": true},
			{"id": "t1", "kind": "trap", "cell": [0, 0], "hidden": true}]}}
	var m := MapData.normalize(v1)
	var reg: Dictionary = m["regions"]
	for c in [[1, 0], [2, 0], [3, 0]]:
		assert_true(reg["difficult"].has(c), "bláto, křoví, led → obtížný terén %s" % str(c))
	assert_eq(reg["water"], [[4, 0]])
	assert_false(reg["difficult"].has([0, 1]), "tráva nic neznamená")
	assert_true(reg["blocked"].has([1, 1]), "prázdno/void = zeď")
	assert_true(reg["blocked"].has([3, 2]), "prázdná podlaha = zeď")
	var d := MapData.find_wall(m["walls"], "d1")
	assert_eq(str(d["kind"]), "secret_door")
	assert_eq(str(d["state"]), "locked")
	assert_eq(d["a"], [3.0, 1.5], "dveře mezi zdmi vlevo a vpravo vedou vodorovně")
	assert_eq(d["b"], [4.0, 1.5])
	assert_false(reg["blocked"].has([3, 1]), "políčko dveří je průchozí")
	assert_eq(m["objects"].size(), 1, "past zůstala")


func _grids(open_door: bool) -> Array:
	var v1 := _v1()
	if open_door:
		for o in v1["layers"]["objects"]:
			if o["kind"] == "door":
				o["state"] = "open"
	return [OldGrid.from_data(OldGrid.data_from_map(v1)), TacticalGrid.from_data(MapData.grid_data(MapData.normalize(v1)))]


func test_same_movement_and_sight_as_v1() -> void:
	for open_door in [false, true]:
		var gs := _grids(open_door)
		var og = gs[0]
		var ng: TacticalGrid = gs[1]
		var door := Vector2i(17, 4)
		var free: Array = []
		for y in og.h:
			for x in og.w:
				var c := Vector2i(x, y)
				if c == door:
					continue
				assert_eq(og.is_blocked(c), ng.is_blocked(c), "nepřístupné pole %s" % str(c))
				if not og.is_blocked(c):
					free.append(c)
		var bad := 0
		for c in free:
			for d in TacticalGrid.DIRS8:
				var t: Vector2i = c + d
				if not og.in_bounds(t):
					continue
				# Zavřené dveře: v1 blokovaly celé políčko, v2 jen úsečka jeho středem – kroky u dveří se nesrovnávají.
				if not open_door and ((c - door).abs().x <= 1 and (c - door).abs().y <= 1 or (t - door).abs().x <= 1 and (t - door).abs().y <= 1):
					continue
				if og.can_step(c, t, 1) != ng.can_step(c, t, 1):
					bad += 1
		assert_eq(bad, 0, "stejné kroky (dveře otevřené: %s)" % str(open_door))
		var los_bad := 0
		var cov_diff := 0
		var cov_bad := 0
		var pairs := 0
		for ai in free.size():
			# Kvůli času testů jen každé páté výchozí pole (výhled ke všem polím, krytí ke každému druhému).
			# Celou mapu (všechny dvojice) prošel jednorázový běh – čísla v DECISIONS.md.
			if ai % 5 != 2:
				continue
			var a: Vector2i = free[ai]
			for bi in free.size():
				var b: Vector2i = free[bi]
				if a == b:
					continue
				if not open_door and OldGrid._seg_hits_box(OldGrid.center(a), OldGrid.center(b), Vector2(door) - Vector2(0.01, 0.01), Vector2(door) + Vector2(1.01, 1.01)):
					continue
				if og.has_los(a, b) != ng.has_los(a, b):
					los_bad += 1
				if bi % 2 == 1:
					continue
				pairs += 1
				var oc: int = og.cover(a, b)
				var nc: int = ng.cover(a, b)
				if oc != nc:
					cov_diff += 1
					if nc < oc:
						cov_bad += 1
		assert_eq(los_bad, 0, "stejný výhled")
		# Krytí: rohy jsou ve v2 posunuté o EPS dovnitř (zadání kap. 5). Čáry, které ve v1 vedly přesně přes vrchol
		# zdi (šikmo jednopolíčkovou mezerou), teď zeď o kousek protnou → krytí může jen stoupnout, a to u malé
		# části dvojic (naměřeno: zavřené dveře 222/34728, otevřené 1513/37442 – viz DECISIONS.md).
		assert_eq(cov_bad, 0, "krytí nikdy neklesne")
		assert_true(cov_diff * 100 < pairs * 5, "krytí se liší u %d z %d dvojic (méně než 5 %%)" % [cov_diff, pairs])


func test_old_grid_in_combat_events() -> void:
	# Starý souboj: COMBAT_STARTED s mřížkou v1 a DOOR_CHANGED {open} – obojí funguje nad v2.
	var v1 := _v1()
	var g1 := OldGrid.data_from_map(v1)
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [16, 4])], g1)
	assert_eq(int(st.data["grid"]["version"]), 2, "mřížka souboje se převede")
	assert_false(st.grid().can_step(Vector2i(17, 4), Vector2i(18, 4)), "zavřené dveře")
	EventApplier.apply(st, {"type": EventTypes.DOOR_CHANGED, "data": {"door_id": "door1", "open": true}})
	assert_eq(str(st.grid().door("door1")["state"]), "open")
	assert_true(st.grid().can_step(Vector2i(17, 4), Vector2i(18, 4)))
	EventApplier.apply(st, {"type": EventTypes.DOOR_CHANGED, "data": {"door_id": "door1", "open": false, "locked": true}})
	assert_eq(str(st.grid().door("door1")["state"]), "locked")


func test_old_campaign_loads_as_v2() -> void:
	var dir := "user://test_map_migration_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var v1 := _v1()
	var evs := [
		{"seq": 1, "type": Campaign.CAMPAIGN_CREATED, "data": {"state": Campaign.empty_state("stara", "Stará", "u1", "DM")}, "vis": "all"},
		{"seq": 2, "type": Campaign.MAP_SAVED, "data": {"map": v1}, "vis": "dm"},
		{"seq": 3, "type": Campaign.FOG_CHANGED, "data": {"map_id": "map_cave1", "enabled": true, "revealed": [[1, 7]]}, "vis": "dm"},
		{"seq": 4, "type": Campaign.DOOR_TOGGLED, "data": {"door_id": "door1", "open": true}, "vis": "all"},
	]
	var f := FileAccess.open(dir.path_join("events.jsonl"), FileAccess.WRITE)
	for e in evs:
		f.store_line(JSON.stringify(e))
	f.close()
	var camp := Campaign.new("stara", dir)
	camp.persist = false
	camp.load_from_disk()
	var m: Dictionary = camp.state["maps"]["map_cave1"]
	assert_eq(int(m["version"]), 2)
	assert_eq(str(MapData.find_wall(m["walls"], "door1")["state"]), "closed", "stará událost dveří bez mapy se ignoruje")
	var fog := Visibility.fog_of(camp.state, "map_cave1")
	assert_true(Visibility.fog_active(fog))
	# Snapshot se starou mapou (bez událostí) – převede se při načtení.
	var dir2 := dir + "_snap"
	DirAccess.make_dir_recursive_absolute(dir2)
	var st0 := Campaign.empty_state("s", "S", "u1", "DM")
	st0["maps"] = {"map_cave1": v1}
	JsonUtil.save_file_atomic(dir2.path_join("snapshot.json"), {"seq": 1, "state": st0, "combat": {}})
	var c2 := Campaign.new("s", dir2)
	c2.persist = false
	c2.load_from_disk()
	assert_eq(int(c2.state["maps"]["map_cave1"]["version"]), 2)
