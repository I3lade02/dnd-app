# test_vision.gd – výhled (zadání map, kap. 6): polygon viditelnosti, políčka ve výhledu přes zdi, dveře, okna
# a závěsy, sdílený výhled družiny, cache, a měření výkonu (60×60, 300 úseček, 6 tokenů < 100 ms).
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _vis(g: TacticalGrid, c: Vector2i) -> PackedByteArray:
	return Vision.visible_from(g, c)


func _has(m: PackedByteArray, g: TacticalGrid, c: Vector2i) -> bool:
	return m[c.y * g.w + c.x] == 1


func test_open_room_sees_everything() -> void:
	var g := TacticalGrid.from_data(F.grid2(10, 8, []))
	var m := _vis(g, Vector2i(3, 3))
	for y in 8:
		for x in 10:
			assert_true(_has(m, g, Vector2i(x, y)), "prázdná mapa: vidět všude (%d,%d)" % [x, y])


func test_wall_blocks_and_matches_los() -> void:
	# Polygon dává stejný výsledek jako čára výhledu ze středu do středu (has_los) – kontrola na několika mapách.
	var maps := [
		[[5, 0, 5, 6]],
		[[3, 2, 7, 2], [7, 2, 7, 6]],
		[[2, 3, 4, 3], [5, 3, 8, 3], [4, 5, 4, 8]],
		[[4, 4, 6, 6], [6, 1, 8, 3]],
	]
	for walls in maps:
		var g := TacticalGrid.from_data(F.grid2(10, 9, walls))
		for o in [Vector2i(1, 1), Vector2i(6, 4), Vector2i(2, 7)]:
			var m := _vis(g, o)
			var bad := []
			for y in 9:
				for x in 10:
					var c := Vector2i(x, y)
					if _has(m, g, c) != g.has_los(o, c):
						bad.append(c)
			assert_eq(bad, [], "výhled z %s se shoduje s has_los (zdi %s)" % [o, str(walls)])


func test_doors_windows_curtains() -> void:
	var walls := [[5, 0, 5, 4], [5, 5, 5, 10], [5, 4, 5, 5, "door", "closed", "d1"]]
	var g := TacticalGrid.from_data(F.grid2(10, 10, walls))
	assert_false(_has(_vis(g, Vector2i(2, 4)), g, Vector2i(8, 4)), "zavřené dveře")
	g.set_wall_state("d1", "open")
	assert_true(_has(_vis(g, Vector2i(2, 4)), g, Vector2i(8, 4)), "otevřené dveře")
	var gw := TacticalGrid.from_data(F.grid2(10, 10, [[5, 0, 5, 10, "window"]]))
	assert_true(_has(_vis(gw, Vector2i(2, 4)), gw, Vector2i(8, 4)), "oknem je vidět")
	var gc := TacticalGrid.from_data(F.grid2(10, 10, [[5, 0, 5, 10, "curtain"]]))
	assert_false(_has(_vis(gc, Vector2i(2, 4)), gc, Vector2i(8, 4)), "přes závěs ne")
	var gb := TacticalGrid.from_data(F.grid2(10, 10, [], {"blocked": [[5, 4]]}))
	var mb := _vis(gb, Vector2i(2, 4))
	assert_false(_has(mb, gb, Vector2i(8, 4)), "sloup stíní")
	assert_true(_has(mb, gb, Vector2i(8, 1)))


func test_party_sight_dynamic() -> void:
	var m := MapData.blank("mv", "Chodby", 12, 6)
	m["walls"] = [{"id": "w1", "a": [6, 0], "b": [6, 6], "kind": "wall"}]
	m["vision"] = MapData.default_vision("dynamic")
	var s := {"maps": {"mv": m}, "fog": {}, "settings": {}, "characters": {"c1": {"owner_user_id": "u1"}, "c2": {"owner_user_id": "u2"}},
		"explore": {"map_id": "mv", "tokens": {
			"pc_c1": {"id": "pc_c1", "char_id": "c1", "side": "party", "pos": [1, 2]},
			"pc_c2": {"id": "pc_c2", "char_id": "c2", "side": "party", "pos": [9, 2]},
			"npc": {"id": "npc", "side": "enemy", "pos": [3, 3]}}}}
	var sg := Vision.sight_for(s, "mv", "u1")
	assert_true(Visibility.fog_active(sg))
	assert_true(sg["visible"].has(Vector2i(4, 4)), "levá místnost vidí c1")
	assert_true(sg["visible"].has(Vector2i(10, 4)), "pravou vidí c2 – výhled družiny je společný")
	s["settings"]["vision_own_only"] = true
	var s1 := Vision.sight_for(s, "mv", "u1")
	assert_true(s1["visible"].has(Vector2i(4, 4)))
	assert_false(s1["visible"].has(Vector2i(10, 4)), "každý jen očima svých postav")
	assert_true(Vision.sight_for(s, "mv", "")["visible"].has(Vector2i(10, 4)), "DM vidí očima celé družiny")
	m["vision"]["mode"] = "manual"
	m["vision"]["revealed"] = [[0, 0]]
	var sm := Vision.sight_for(s, "mv", "u1")
	assert_eq(sm["visible"].keys(), [Vector2i(0, 0)], "ruční režim = jen odkryté")


func test_cache() -> void:
	Vision.clear_cache()
	var g := TacticalGrid.from_data(F.grid2(20, 20, [[10, 0, 10, 15]]))
	var c0: int = Vision.stats["computed"]
	Vision.visible_from(g, Vector2i(3, 3))
	Vision.visible_from(g, Vector2i(3, 3))
	assert_eq(int(Vision.stats["computed"]) - c0, 1, "stejná poloha a geometrie = z cache")
	g.set_wall_state("x", "open")
	Vision.visible_from(g, Vector2i(4, 3))
	assert_eq(int(Vision.stats["computed"]) - c0, 2)


static func perf_map() -> Dictionary:
	# 60×60, ~300 úseček: místnosti 10×10 s průchody (dveře) a pár sloupů.
	var walls: Array = []
	var id := 0
	for ry in 6:
		for rx in 6:
			var x0 := rx * 10
			var y0 := ry * 10
			# horní a levá stěna místnosti se dvěma úseky a dveřmi uprostřed
			for seg in [[x0, y0, x0 + 4, y0], [x0 + 5, y0, x0 + 10, y0], [x0, y0, x0, y0 + 4], [x0, y0 + 5, x0, y0 + 10]]:
				if (seg[0] == 0 and seg[2] == 0) or (seg[1] == 0 and seg[3] == 0):
					continue
				id += 1
				walls.append({"id": "w%d" % id, "a": [seg[0], seg[1]], "b": [seg[2], seg[3]], "kind": "wall"})
			id += 1
			walls.append({"id": "d%d" % id, "a": [x0 + 4, y0], "b": [x0 + 5, y0], "kind": "door", "state": "open" if (rx + ry) % 2 == 0 else "closed"})
			id += 1
			walls.append({"id": "d%d" % id, "a": [x0, y0 + 4], "b": [x0, y0 + 5], "kind": "door", "state": "open" if (rx + ry) % 3 != 0 else "closed"})
			# sloup (4 úsečky) a šikmá zídka
			for k in 4:
				var pts := [[x0 + 6, y0 + 6], [x0 + 7, y0 + 6], [x0 + 7, y0 + 7], [x0 + 6, y0 + 7]]
				id += 1
				walls.append({"id": "p%d" % id, "a": pts[k], "b": pts[(k + 1) % 4], "kind": "wall"})
			id += 1
			walls.append({"id": "s%d" % id, "a": [x0 + 2, y0 + 7], "b": [x0 + 4, y0 + 9], "kind": "wall"})
	return {"version": 2, "w": 60, "h": 60, "walls": walls, "regions": MapData.empty_regions()}


func test_performance_60x60() -> void:
	var gd := perf_map()
	var g := TacticalGrid.from_data(gd)
	var nseg := 0
	for i in g.seg_flags.size():
		if g.seg_flags[i] & MapData.SIGHT:
			nseg += 1
	assert_true(gd["walls"].size() >= 250, "mapa má %d zdí" % gd["walls"].size())
	Vision.clear_cache()
	var viewers := [[Vector2i(3, 3), 1], [Vector2i(15, 12), 1], [Vector2i(33, 27), 1], [Vector2i(48, 41), 1], [Vector2i(22, 55), 1], [Vector2i(55, 8), 2]]
	var t0 := Time.get_ticks_usec()
	var mask := Vision.visible_mask(g, viewers)
	var dt := (Time.get_ticks_usec() - t0) / 1000.0
	var t1 := Time.get_ticks_usec()
	Vision.visible_mask(g, viewers)
	var dt2 := (Time.get_ticks_usec() - t1) / 1000.0
	var seen := 0
	for b in mask:
		seen += b
	print("    výhled 60×60, %d zdí (%d úseček blokujících výhled), 6 tokenů: %.1f ms, z cache %.2f ms, vidět %d políček" % [gd["walls"].size(), nseg, dt, dt2, seen])
	assert_true(dt < 100.0, "přepočet 6 tokenů pod 100 ms (%.1f ms)" % dt)
	assert_true(dt2 < 5.0, "z cache okamžitě (%.2f ms)" % dt2)


# --- Server: průzkum s dynamickým výhledem --------------------------------------------

var inbox: Dictionary = {}


func _core() -> ServerCore:
	var dir := OS.get_user_data_dir().path_join("test_vis_%d" % Time.get_ticks_usec())
	inbox = {}
	var c := ServerCore.new(dir, true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	c.log_enabled = false
	return c


func _msg(core: ServerCore, conn: int, t: String, p: Dictionary) -> void:
	core.handle(conn, {"t": t, "p": p, "id": "q"})


func _events_of(conn: int, type: String) -> Array:
	var out: Array = []
	for m in inbox.get(conn, []):
		if m.get("t", "") == Protocol.EVENTS:
			for ev in m["p"]["events"]:
				if str(ev.get("type", "")) == type:
					out.append(ev)
	return out


func _last_patch(conn: int) -> Dictionary:
	var l: Array = inbox.get(conn, [])
	for i in range(l.size() - 1, -1, -1):
		if l[i].get("t", "") == Protocol.STATE_PATCH:
			return l[i]["p"]
	return {}


func test_server_explore_dynamic_fog() -> void:
	Vision.clear_cache()
	var core := _core()
	for i in 2:
		core.connect_client(i + 1)
	_msg(core, 1, Protocol.AUTH_DEV, {"username": "dm"})
	_msg(core, 2, Protocol.AUTH_DEV, {"username": "hrac1"})
	for i in 2:
		_msg(core, i + 1, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(core, 2, Protocol.CHAR_CLAIM, {"char_id": "ch_pip"})
	var camp := core.get_campaign("demo")
	camp.state["maps"]["map_cave1"]["vision"] = MapData.default_vision("dynamic")
	camp.state["fog"].erase("map_cave1")
	_msg(core, 1, "dm.explore_start", {"map_id": "map_cave1", "char_ids": ["ch_pip"]})
	var ex: Array = camp.state["fog"].get("map_cave1", {}).get("explored", [])
	assert_true(ex.size() > 10, "družina po startu prozkoumala, co vidí (%d políček)" % ex.size())
	assert_false(ex.has([20, 4]), "za zavřenými dveřmi nic")
	assert_eq(_events_of(2, Campaign.FOG_REVEALED).size(), 1, "hráč dostal fog_revealed")
	# NPC v mlze hráč nedostane, NPC na očích ano
	_msg(core, 1, "dm.explore_token", {"name": "Goblin", "cell": [20, 4], "side": "enemy"})
	_msg(core, 1, "dm.explore_token", {"name": "Netopýr", "cell": [3, 7], "side": "enemy"})
	var setev := _events_of(2, Exploration.TOKEN_SET)
	assert_eq(setev.size(), 1, "jen viditelné NPC")
	assert_eq(str(setev[0]["data"]["token"]["name"]), "Netopýr")
	var toks: Dictionary = _last_patch(2)["explore"]["tokens"]
	var names := []
	for t in toks.values():
		names.append(str(t.get("name", "")))
	assert_false(names.has("Goblin"))
	assert_true(names.has("Netopýr"))
	# DM otevře dveře → družina uvidí dál a goblina
	var before: int = camp.state["fog"]["map_cave1"]["explored"].size()
	_msg(core, 1, "dm.door", {"door_id": "door1", "map_id": "map_cave1", "state": "open"})
	_msg(core, 2, Protocol.EXPLORE_MOVE, {"token_id": "pc_ch_pip", "to": [16, 4]})
	assert_eq(camp.state["explore"]["tokens"]["pc_ch_pip"]["pos"], [16, 4])
	var after: int = camp.state["fog"]["map_cave1"]["explored"].size()
	assert_true(after > before, "pohyb odkryl další políčka (%d → %d)" % [before, after])
	var names2 := []
	for t in _last_patch(2)["explore"]["tokens"].values():
		names2.append(str(t.get("name", "")))
	assert_true(names2.has("Goblin"), "goblin je teď na očích")
	# Prozkoumané se nevrací: odejde zpět, buňky zůstávají prozkoumané, ale goblin zmizí z výhledu.
	_msg(core, 1, "dm.door", {"door_id": "door1", "map_id": "map_cave1", "state": "closed"})
	_msg(core, 2, Protocol.EXPLORE_MOVE, {"token_id": "pc_ch_pip", "to": [10, 8]})
	assert_eq(camp.state["fog"]["map_cave1"]["explored"].size() >= after, true)
	var names3 := []
	for t in _last_patch(2)["explore"]["tokens"].values():
		names3.append(str(t.get("name", "")))
	assert_false(names3.has("Goblin"), "mimo výhled zase zmizí")
	var fogp: Dictionary = _last_patch(2)["explore"]["grid"]["fog"]
	assert_eq(str(fogp.get("mode", "")), "dynamic")
