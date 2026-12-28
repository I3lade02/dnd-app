# map_data.gd – mapa v2: podkladový obrázek (nebo prázdná barva), mřížka jen pro pravidla, zdi jako úsečky
# v jednotkách mřížky (roh políčka (x, y) = bod (x, y)), terén po políčkách. Sdílí server, klient i testy.
#
# {id, name, version: 2, cell_ft,
#  background: null | {asset_id, mime, width_px, height_px},  blank: {color},
#  grid: {cols, rows, cell_px, offset_px: [x, y], show, opacity, color},
#  walls: [{id, a: [x, y], b: [x, y], kind, state}],          # kind viz WALL_KINDS, state u dveří
#  regions: {difficult: [[x, y]…], water, blocked, hazard},
#  areas, spawns, objects (pasti, dekorace),
#  light: {ambient: bright|dim|dark, sources: [{id, name, pos, bright, dim, on, color}]},   # viz LightMap
#  vision: {mode: dynamic|manual, enabled, explored: [[x, y]…], revealed: [[x, y]…]}}
class_name MapData
extends RefCounted

const VERSION := 2
const MAX_CELLS := 120
const WALL_KINDS := ["wall", "door", "secret_door", "window", "curtain", "barrier"]
const DOOR_KINDS := ["door", "secret_door"]
const DOOR_STATES := ["closed", "open", "locked"]
const REGION_KINDS := ["difficult", "water", "blocked", "hazard"]
const BLANK_COLOR := "#3a332c"
const MAX_WALLS := 5000
# Co úsečka blokuje (bitové příznaky).
const MOVE := 1
const SIGHT := 2
const COVER := 4
const ALL := 7


static func wall_flags(w: Dictionary) -> int:
	# Kap. 3.1: zeď blokuje vše, otevřené dveře nic, okno pohyb a krytí, závěs jen výhled, bariéra jen pohyb.
	match str(w.get("kind", "wall")):
		"door", "secret_door":
			return 0 if str(w.get("state", "closed")) == "open" else ALL
		"window":
			return MOVE | COVER
		"curtain":
			return SIGHT
		"barrier":
			return MOVE
	return ALL


static func is_door(w: Dictionary) -> bool:
	return DOOR_KINDS.has(str(w.get("kind", "")))


static func is_v2(m: Dictionary) -> bool:
	return int(m.get("version", 1)) >= VERSION


static func cols(m: Dictionary) -> int:
	return int(m.get("grid", {}).get("cols", m.get("width", 1)))


static func rows(m: Dictionary) -> int:
	return int(m.get("grid", {}).get("rows", m.get("height", 1)))


static func default_grid(c: int, r: int) -> Dictionary:
	return {"cols": c, "rows": r, "cell_px": 64.0, "offset_px": [0.0, 0.0], "show": true, "opacity": 0.3, "color": "#000000"}


static func default_vision(mode: String = "dynamic") -> Dictionary:
	return {"mode": mode, "enabled": true, "explored": [], "revealed": []}


static func blank(id: String, name: String, c: int, r: int, color: String = BLANK_COLOR) -> Dictionary:
	return {"id": id, "name": name, "version": VERSION, "cell_ft": 5, "background": null, "blank": {"color": color},
		"grid": default_grid(c, r), "walls": [], "regions": empty_regions(), "areas": [], "spawns": [], "objects": [],
		"light": LightMap.default_light(), "vision": default_vision()}


static func empty_regions() -> Dictionary:
	return {"difficult": [], "water": [], "blocked": [], "hazard": []}


static func normalize(m: Dictionary) -> Dictionary:
	# Mapa v libovolné verzi → v2 s doplněnými klíči. Staré mapy (políčka) převede MapMigration.
	if m.is_empty():
		return m
	if not is_v2(m):
		return MapMigration.map_v1_to_v2(m)
	var out := m.duplicate(true)
	var c := cols(out)
	var r := rows(out)
	var g: Dictionary = default_grid(c, r)
	g.merge(out.get("grid", {}), true)
	out["grid"] = g
	if not out.has("background"):
		out["background"] = null
	if not out.has("blank"):
		out["blank"] = {"color": BLANK_COLOR}
	for k in ["walls", "areas", "spawns", "objects"]:
		if not (out.get(k) is Array):
			out[k] = []
	var reg: Dictionary = empty_regions()
	if out.get("regions") is Dictionary:
		for k in REGION_KINDS:
			if out["regions"].get(k) is Array:
				reg[k] = out["regions"][k]
	out["regions"] = reg
	out["light"] = LightMap.normalize(out.get("light"))
	var vis: Dictionary = default_vision()
	if out.get("vision") is Dictionary:
		vis.merge(out["vision"], true)
	out["vision"] = vis
	out.erase("width")
	out.erase("height")
	out.erase("layers")
	out.erase("fog")
	return out


static func grid_data(m: Dictionary) -> Dictionary:
	# Data mřížky pro pravidla (souboj, průzkum): rozměr, zdi se stavem dveří a terén.
	var n := normalize(m) if not is_v2(m) else m
	var out := {"version": VERSION, "w": cols(n), "h": rows(n), "walls": (n.get("walls", []) as Array).duplicate(true),
		"regions": (n.get("regions", empty_regions()) as Dictionary).duplicate(true)}
	if not LightMap.is_plain(n.get("light")):
		out["light"] = (n["light"] as Dictionary).duplicate(true)
	return out


static func find_wall(walls: Array, id: String) -> Dictionary:
	for w in walls:
		if str(w.get("id", "")) == id:
			return w
	return {}


static func new_wall_id(walls: Array, prefix: String = "w") -> String:
	var used := {}
	for w in walls:
		used[str(w.get("id", ""))] = true
	var i := walls.size() + 1
	while used.has("%s%d" % [prefix, i]):
		i += 1
	return "%s%d" % [prefix, i]


static func region_set(regions: Dictionary, kind: String) -> Dictionary:
	var out := {}
	for c in regions.get(kind, []):
		if c is Array and c.size() == 2:
			out[Vector2i(int(c[0]), int(c[1]))] = true
	return out


static func cells_to_array(cells: Dictionary) -> Array:
	var out: Array = []
	for v in cells:
		out.append([v.x, v.y])
	out.sort()
	return out


static func pt(a) -> Vector2:
	if a is Vector2:
		return a
	if a is Array and a.size() >= 2:
		return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO


static func size_text(m: Dictionary) -> String:
	# „24 × 16 políček (120 × 80 stop)“
	var ft := int(m.get("cell_ft", 5))
	return "%d × %d políček (%d × %d stop)" % [cols(m), rows(m), cols(m) * ft, rows(m) * ft]
