# map_migration.gd – převod staré mapy z políček (v1: vrstvy floor/walls, dveře jako objekty na políčku) na mapu v2
# se zdmi jako úsečkami. Běží všude, kde se mapa načítá: načtení kampaně, přehrání událostí (staré MAP_SAVED
# a COMBAT_STARTED nesou v1 data), import JSON a demo data.
#
# - zeď = úsečka na společné hraně zdi a průchozího políčka (a na okraji mapy u průchozích políček),
#   navazující úsečky na jedné přímce se slučují; zdi-políčka navíc → region „blocked“,
# - dveře: políčko dveří je průchozí, úsečka dveří vede jeho středem napříč průchodem,
# - podlahy rubble, mud, brush, ice → „difficult“, water → „water“, ostatní se zahodí,
# - podklad žádný (prázdná mapa), vidění „manual“ (odkrývá DM), odkryté buňky zůstanou.
class_name MapMigration
extends RefCounted

const DIFFICULT_FLOORS := ["rubble", "mud", "brush", "ice"]


static func map_v1_to_v2(m: Dictionary) -> Dictionary:
	var w := int(m.get("width", 1))
	var h := int(m.get("height", 1))
	var layers: Dictionary = m.get("layers", {})
	var floor_l: Array = layers.get("floor", [])
	var walls_l: Array = layers.get("walls", [])
	var solid := PackedByteArray()
	solid.resize(w * h)
	var difficult := {}
	var water := {}
	for y in h:
		for x in w:
			var tile := ""
			if y < floor_l.size() and x < floor_l[y].size():
				tile = str(floor_l[y][x])
			var wall := tile == "" or tile == "void"
			if y < walls_l.size() and x < walls_l[y].size() and bool(walls_l[y][x]):
				wall = true
			solid[y * w + x] = 1 if wall else 0
			if DIFFICULT_FLOORS.has(tile):
				difficult[Vector2i(x, y)] = true
			elif tile == "water":
				water[Vector2i(x, y)] = true
	var doors: Array = []
	var objects: Array = []
	for o in layers.get("objects", []):
		if str(o.get("kind", "")) == "door":
			var st0 := str(o.get("state", "closed"))
			var state := "open" if st0 == "open" else ("locked" if bool(o.get("locked", false)) or st0 == "locked" else "closed")
			doors.append({"id": str(o.get("id", "")), "cell": o.get("cell", [0, 0]), "state": state, "secret": bool(o.get("secret", false))})
		else:
			objects.append(o.duplicate(true))
	var conv := _convert(w, h, solid, doors, difficult, water)
	var fog: Dictionary = m.get("fog", {})
	var out := MapData.blank(str(m.get("id", "")), str(m.get("name", "")), w, h)
	out["cell_ft"] = int(m.get("cell_ft", 5))
	out["walls"] = conv["walls"]
	out["regions"] = conv["regions"]
	out["areas"] = (m.get("areas", []) as Array).duplicate(true)
	out["spawns"] = (m.get("spawns", []) as Array).duplicate(true)
	out["objects"] = objects
	out["vision"] = {"mode": "manual", "enabled": bool(fog.get("enabled", false)),
		"revealed": (fog.get("revealed", []) as Array).duplicate(true), "explored": []}
	out["migrated_from"] = 1
	return out


static func normalize_grid(g: Dictionary) -> Dictionary:
	# Data mřížky souboje: v2 projdou, v1 ({w, h, walls: [0/1], difficult: [0/1], doors: {id: {cell, open…}}}) se převedou.
	if g.is_empty() or int(g.get("version", 1)) >= MapData.VERSION:
		return g
	return grid_v1_to_v2(g)


static func grid_v1_to_v2(g: Dictionary) -> Dictionary:
	var w := int(g.get("w", 1))
	var h := int(g.get("h", 1))
	var wl: Array = g.get("walls", [])
	var df: Array = g.get("difficult", [])
	var solid := PackedByteArray()
	solid.resize(w * h)
	var difficult := {}
	for i in w * h:
		solid[i] = 1 if i < wl.size() and int(wl[i]) != 0 else 0
		if i < df.size() and int(df[i]) != 0:
			difficult[Vector2i(i % w, i / w)] = true
	var doors: Array = []
	var dd: Dictionary = g.get("doors", {})
	for id in dd:
		var d: Dictionary = dd[id]
		var state := "open" if bool(d.get("open", false)) else ("locked" if bool(d.get("locked", false)) else "closed")
		doors.append({"id": str(id), "cell": d.get("cell", [0, 0]), "state": state, "secret": bool(d.get("secret", false))})
	var conv := _convert(w, h, solid, doors, difficult, {})
	return {"version": MapData.VERSION, "w": w, "h": h, "walls": conv["walls"], "regions": conv["regions"]}


static func _convert(w: int, h: int, solid: PackedByteArray, doors: Array, difficult: Dictionary, water: Dictionary) -> Dictionary:
	# Políčka dveří jsou průchozí (dveře jsou úsečka).
	for d in doors:
		var c: Array = d.get("cell", [0, 0])
		var cx := int(c[0])
		var cy := int(c[1])
		if cx >= 0 and cy >= 0 and cx < w and cy < h:
			solid[cy * w + cx] = 0
	var is_solid := func(x: int, y: int) -> bool:
		return x >= 0 and y >= 0 and x < w and y < h and solid[y * w + x] != 0
	# Hrany mezi zdí a průchozím políčkem a okraj mapy u průchozích políček.
	var hor := {}   # Vector2i(x, y) -> hrana (x, y)–(x+1, y)
	var ver := {}   # Vector2i(x, y) -> hrana (x, y)–(x, y+1)
	for y in h:
		for x in w:
			if solid[y * w + x] != 0:
				continue
			if y == 0 or is_solid.call(x, y - 1):
				hor[Vector2i(x, y)] = true
			if y == h - 1 or is_solid.call(x, y + 1):
				hor[Vector2i(x, y + 1)] = true
			if x == 0 or is_solid.call(x - 1, y):
				ver[Vector2i(x, y)] = true
			if x == w - 1 or is_solid.call(x + 1, y):
				ver[Vector2i(x + 1, y)] = true
	var walls: Array = []
	var n := 0
	# Sloučení navazujících hran na jedné přímce.
	for y in h + 1:
		var x := 0
		while x <= w:
			if hor.has(Vector2i(x, y)):
				var x0 := x
				while hor.has(Vector2i(x, y)):
					x += 1
				n += 1
				walls.append({"id": "w%d" % n, "a": [float(x0), float(y)], "b": [float(x), float(y)], "kind": "wall"})
			else:
				x += 1
	for x in w + 1:
		var y := 0
		while y <= h:
			if ver.has(Vector2i(x, y)):
				var y0 := y
				while ver.has(Vector2i(x, y)):
					y += 1
				n += 1
				walls.append({"id": "w%d" % n, "a": [float(x), float(y0)], "b": [float(x), float(y)], "kind": "wall"})
			else:
				y += 1
	# Dveře středem políčka napříč průchodem: zdi vlevo/vpravo = průchod vede shora dolů → dveře vodorovně.
	for d in doors:
		var c2: Array = d.get("cell", [0, 0])
		var dx := int(c2[0])
		var dy := int(c2[1])
		var across: bool = is_solid.call(dx - 1, dy) or is_solid.call(dx + 1, dy)
		var a := [float(dx), dy + 0.5] if across else [dx + 0.5, float(dy)]
		var b := [float(dx + 1), dy + 0.5] if across else [dx + 0.5, float(dy + 1)]
		walls.append({"id": str(d.get("id", "door")), "a": a, "b": b, "kind": "secret_door" if bool(d.get("secret", false)) else "door",
			"state": str(d.get("state", "closed"))})
	var blocked := {}
	for y in h:
		for x in w:
			if solid[y * w + x] != 0:
				blocked[Vector2i(x, y)] = true
	var regions := MapData.empty_regions()
	regions["blocked"] = MapData.cells_to_array(blocked)
	regions["difficult"] = MapData.cells_to_array(difficult)
	regions["water"] = MapData.cells_to_array(water)
	return {"walls": walls, "regions": regions}
