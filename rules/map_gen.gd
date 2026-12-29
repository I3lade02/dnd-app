# map_gen.gd – generátor map: jeskyně, kobka, les, ruiny. Čistá pravidla bez oken; stejné semínko = stejná mapa.
# Postup: rozmístit místnosti → spojit je → vchod z okraje mapy → zdi, dveře, terén. Vybavení (dekorace a světla) přidává dress().
# Výsledek (Dictionary): {kind, size, seed, cols, rows, cells, owner, rooms, edges, map, loops, decor, trails, water, used}
#   map = mapa v2 (MapData) bez obrázku, rooms = [{id, center, cells, depth, role, open}], loops = obrysy podlahy pro malíře
#   (client/map_painter.gd), decor = [{t, pos, rot, s, room}] jen pro obrázek.
class_name MapGen
extends RefCounted

const KINDS := {"cave": "Jeskyně", "dungeon": "Kobka", "forest": "Les", "ruins": "Ruiny"}
const SIZES := {"small": [30, 22, 5], "medium": [38, 28, 7], "large": [50, 36, 10]}      # sloupce, řádky, místností
const SIZE_NAMES := {"small": "Malá", "medium": "Střední", "large": "Velká"}
const ROCK := 0
const FLOOR := 1
const PATH := 2
const DIRS := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]
# Rozměry místností [šířka od–do, výška od–do, mezera]
const ROOM_DIMS := {"cave": [7, 11, 6, 9, 1], "dungeon": [5, 9, 5, 8, 2], "forest": [8, 12, 7, 10, 1], "ruins": [6, 9, 5, 7, 3]}

# Vybavení místností: [druh, od, do, kde]. Kde: edge = u stěny, center = uprostřed, any = kdekoli.
const SETS := {
	"camp": [["campfire", 1, 1, "center"], ["bedroll", 2, 4, "any"], ["crate", 1, 3, "edge"], ["barrel", 0, 2, "edge"], ["sack", 0, 2, "edge"]],
	"storage": [["crate", 3, 6, "edge"], ["barrel", 2, 4, "edge"], ["sack", 1, 3, "edge"]],
	"crypt": [["coffin", 2, 4, "edge"], ["bones", 1, 3, "any"], ["candles", 1, 2, "edge"], ["urn", 1, 3, "edge"]],
	"shrine": [["altar", 1, 1, "center"], ["runes", 1, 1, "center"], ["candles", 2, 3, "any"], ["statue", 0, 2, "edge"]],
	"den": [["bones", 2, 5, "any"], ["nest", 1, 2, "edge"], ["rock", 1, 3, "edge"]],
	"webs": [["web", 2, 4, "edge"], ["cocoon", 1, 3, "any"], ["bones", 1, 2, "any"]],
	"mess": [["table", 1, 1, "center"], ["stool", 2, 4, "center"], ["barrel", 1, 3, "edge"], ["shelf", 0, 1, "edge"]],
	"study": [["shelf", 2, 4, "edge"], ["table", 1, 1, "center"], ["stool", 1, 1, "center"], ["papers", 1, 3, "any"], ["candles", 1, 1, "edge"]],
	"prison": [["cage", 1, 2, "edge"], ["chains", 1, 3, "edge"], ["bones", 0, 2, "any"], ["bucket", 1, 1, "edge"]],
	"throne": [["rug", 1, 1, "center"], ["throne", 1, 1, "edge"], ["brazier", 2, 2, "edge"], ["chest", 1, 1, "edge"]],
	"treasure": [["chest", 1, 2, "edge"], ["coins", 1, 2, "any"], ["urn", 1, 2, "edge"]],
	"rubble": [["rock", 3, 6, "any"], ["bones", 0, 1, "any"]],
	"mushrooms": [["mushroom", 3, 6, "edge"], ["rock", 1, 3, "edge"]],
	"glade": [["bush", 2, 5, "any"], ["log", 0, 2, "any"], ["stump", 0, 2, "any"], ["flowers", 1, 3, "any"]],
	"tents": [["campfire", 1, 1, "center"], ["tent", 1, 3, "any"], ["log", 1, 2, "center"], ["crate", 1, 2, "edge"]],
	"standing_stones": [["runes", 1, 1, "center"], ["menhir", 3, 5, "any"], ["flowers", 0, 2, "any"]],
	"graves": [["grave", 3, 6, "any"], ["bush", 1, 2, "edge"]],
	"courtyard": [["well", 1, 1, "center"], ["rock", 1, 3, "any"], ["bush", 1, 3, "edge"]],
	"workshop": [["table", 1, 1, "center"], ["shelf", 1, 2, "edge"], ["crate", 1, 2, "edge"], ["runes", 0, 1, "any"], ["brazier", 1, 1, "edge"]],
}
const DEFAULT_SETS := {"cave": ["den", "mushrooms", "rubble", "camp", "storage"], "dungeon": ["storage", "crypt", "mess", "study", "prison", "rubble"],
	"forest": ["glade", "glade", "tents", "standing_stones", "graves"], "ruins": ["rubble", "mess", "study", "storage", "courtyard"]}
const LIT := {"campfire": "campfire", "brazier": "brazier", "candles": "candle"}      # dekorace, které svítí
const LONG := ["table", "coffin", "altar", "bedroll", "log", "tent"]                     # zabírají dvě políčka
const AMBIENT := {"cave": "dark", "dungeon": "dark", "forest": "bright", "ruins": "bright"}

var kind := "cave"
var w := 0
var h := 0
var rng := RandomNumberGenerator.new()
var cells := PackedByteArray()
var owner := PackedInt32Array()      # místnost políčka, -1 = chodba nebo skála
var rooms: Array = []
var edges: Array = []                # [a, b] – které místnosti spolu sousedí
var openings := {}                   # hrana (Vector3i) → místnost, do které vede
var trails := {}                     # vyšlapané cesty (les, ruiny)
var walls: Array = []
var loops: Array = []
var water := {}
var difficult := {}
var solid := {}                      # políčko → "pillar" | "tree" | "boulder"
var entry_cells: Array = []


# --- Vstup --------------------------------------------------------------------------------

static func make(k: String, size: String, seed_value: int, opts: Dictionary = {}) -> Dictionary:
	var g: MapGen = null
	for attempt in 12:
		g = MapGen.new()
		if g._build(k if KINDS.has(k) else "cave", size if SIZES.has(size) else "medium", seed_value + attempt * 7919):
			break
	var r := g._result(opts)
	r["seed"] = seed_value
	r["size"] = size
	return r


func _build(k: String, size: String, s: int) -> bool:
	kind = k
	rng.seed = s
	w = int(SIZES[size][0])
	h = int(SIZES[size][1])
	cells.resize(w * h)
	cells.fill(PATH if kind == "ruins" else ROCK)
	owner.resize(w * h)
	owner.fill(-1)
	if not _place_rooms(int(SIZES[size][2])):
		return false
	_connect()
	_entry()
	_depths()
	_carve()
	if not _all_reachable():
		return false
	_roles()
	_features()
	_make_walls()
	return true


func at(c: Vector2i) -> int:
	return ROCK if not inside(c) else cells[c.y * w + c.x]


func own(c: Vector2i) -> int:
	return -1 if not inside(c) else owner[c.y * w + c.x]


func inside(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h


# --- Místnosti ----------------------------------------------------------------------------

func _place_rooms(n: int) -> bool:
	var d: Array = ROOM_DIMS[kind]
	var want := n + rng.randi_range(-1, 1)
	var left := 4 if kind == "ruins" else 1      # u ruin je vlevo příjezd
	for _try in 900:
		if rooms.size() >= want:
			break
		var big := rooms.is_empty()      # první místnost bývá největší (doupě hlavního nepřítele)
		var rw := int(d[1]) if big else rng.randi_range(int(d[0]), int(d[1]))
		var rh := int(d[3]) if big else rng.randi_range(int(d[2]), int(d[3]))
		if w - rw - 1 - left < 1 or h - rh - 2 < 1:
			continue
		var x := rng.randi_range(left if not big else maxi(left, w / 2), w - rw - 1)
		var r := Rect2i(x, rng.randi_range(1, h - rh - 1), rw, rh)
		var free := r.grow(int(d[4]))
		if rooms.any(func(o): return (o["rect"] as Rect2i).intersects(free)):
			continue
		_add_room(r, "blob" if ["cave", "forest"].has(kind) else ("round" if kind == "dungeon" and not big and rng.randf() < 0.2 and rw >= 6 and rh >= 6 else "rect"))
	if kind == "ruins":
		# Volná prostranství bez zdí: příjezd u okraje a nádvoří
		var ey := clampi(int(rooms[0]["center"].y) if rooms.size() > 0 else h / 2, 4, h - 6) + rng.randi_range(-3, 3)
		_add_room(Rect2i(0, clampi(ey - 2, 0, h - 5), 4, 5), "rect", true)
	return rooms.size() >= maxi(4, n - 2)


func _add_room(r: Rect2i, shape: String, open: bool = false) -> void:
	var id := rooms.size()
	var cs: Array = []
	var c := Vector2(r.position) + Vector2(r.size) / 2.0
	var ph := [rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU]
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var q := (Vector2(x + 0.5, y + 0.5) - c) / (Vector2(r.size) / 2.0)
			var a := q.angle()
			var lim := 9.0
			if shape == "round":
				lim = 1.02
			elif shape == "blob":
				lim = 0.9 + 0.12 * sin(2.0 * a + ph[0]) + 0.09 * sin(3.0 * a + ph[1]) + 0.05 * sin(5.0 * a + ph[2])
			if q.length() <= lim:
				cs.append(Vector2i(x, y))
	var mid := Vector2i(r.position + r.size / 2)
	if shape == "blob":
		cs = _component(cs, mid)
	for p in cs:
		cells[p.y * w + p.x] = FLOOR
		owner[p.y * w + p.x] = id
	rooms.append({"id": id, "rect": r, "center": mid, "cells": cs, "shape": shape, "open": open, "depth": 0, "role": ""})


static func _component(cs: Array, start: Vector2i) -> Array:
	var left := {}
	for c in cs:
		left[c] = true
	var out: Array = []
	var todo: Array = [start]
	left[start] = true
	while todo.size() > 0:
		var c: Vector2i = todo.pop_back()
		if not left.has(c):
			continue
		left.erase(c)
		out.append(c)
		for d in DIRS:
			if left.has(c + d):
				todo.append(c + d)
	out.sort()
	return out


# --- Spojení ------------------------------------------------------------------------------

func _connect() -> void:
	# Nejkratší kostra + pár spojek navíc, ať mapa není jen strom.
	var inn: Array = [0]
	while inn.size() < rooms.size():
		var best: Array = []
		var bd := INF
		for a in inn:
			for b in rooms.size():
				if inn.has(b):
					continue
				var d := Vector2(rooms[a]["center"]).distance_to(Vector2(rooms[b]["center"]))
				if d < bd:
					bd = d
					best = [a, b]
		edges.append(best)
		inn.append(best[1])
	var more: Array = []
	for a in rooms.size():
		for b in range(a + 1, rooms.size()):
			if not edges.has([a, b]) and not edges.has([b, a]):
				more.append([Vector2(rooms[a]["center"]).distance_to(Vector2(rooms[b]["center"])), a, b])
	more.sort()
	for i in mini(more.size(), maxi(1, rooms.size() / 4)):
		if float(more[i][0]) < w * 0.45 and rng.randf() < 0.75:
			edges.append([more[i][1], more[i][2]])


func degree(id: int) -> int:
	return edges.filter(func(e): return e.has(id)).size()


func _entry() -> void:
	# Vchod: místnost nejblíž levému okraji (u ruin příjezd), od ní rovná cesta ven z mapy.
	var e := rooms.size() - 1
	if kind != "ruins":
		e = 0
		for r in rooms:
			if int(r["rect"].position.x) < int(rooms[e]["rect"].position.x):
				e = int(r["id"])
	rooms[e]["role"] = "entry"
	if kind == "ruins":
		entry_cells = rooms[e]["cells"].filter(func(c): return c.x <= 2)
		return
	var c: Vector2i = rooms[e]["center"]
	var wide := 3 if kind == "forest" else 2
	var last := -1
	for x in range(c.x, -1, -1):
		for k in wide:
			var p := Vector2i(x, c.y + k)
			if at(p) == ROCK:
				cells[p.y * w + p.x] = PATH
				if x <= 4:
					entry_cells.append(p)
			trails[p] = true
			if last != own(p) and x < c.x and own(p + Vector2i(1, 0)) != own(p):
				openings[_edge(p, p + Vector2i(1, 0))] = e
	if entry_cells.size() < 6:
		for p in rooms[e]["cells"]:
			if p.x <= int(rooms[e]["rect"].position.x) + 2 and not entry_cells.has(p):
				entry_cells.append(p)


func _depths() -> void:
	var e := entry_id()
	var seen := {e: 0}
	var todo: Array = [e]
	while todo.size() > 0:
		var a: int = todo.pop_front()
		for ed in edges:
			if ed.has(a):
				var b: int = ed[1] if ed[0] == a else ed[0]
				if not seen.has(b):
					seen[b] = int(seen[a]) + 1
					todo.append(b)
	for r in rooms:
		r["depth"] = int(seen.get(r["id"], 0))


func entry_id() -> int:
	for r in rooms:
		if r["role"] == "entry":
			return int(r["id"])
	return 0


func _carve() -> void:
	if kind == "dungeon":
		for e in edges:
			_carve_l(int(e[0]), int(e[1]))
		return
	var ag := AStarGrid2D.new()
	ag.region = Rect2i(1, 1, w - 2, h - 2)
	ag.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	ag.update()
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			ag.set_point_weight_scale(Vector2i(x, y), 1.0 + rng.randf() * 3.0)
			if kind == "ruins" and owner[y * w + x] >= 0 and not bool(rooms[owner[y * w + x]]["open"]):
				ag.set_point_weight_scale(Vector2i(x, y), 9.0)
	for e in edges:
		var a := Vector2i(rooms[e[0]]["center"]).clamp(Vector2i(1, 1), Vector2i(w - 2, h - 2))
		var b := Vector2i(rooms[e[1]]["center"]).clamp(Vector2i(1, 1), Vector2i(w - 2, h - 2))
		var path := ag.get_id_path(a, b)
		for i in path.size():
			var p: Vector2i = path[i]
			var fat := 1 if kind == "ruins" else (2 if kind == "cave" or rng.randf() < 0.5 else 3)
			for dy in fat:
				for dx in fat:
					var q := p + Vector2i(dx, dy)
					if q.x < 1 or q.y < 1 or q.x > w - 2 or q.y > h - 2:
						continue
					if at(q) == ROCK:
						cells[q.y * w + q.x] = PATH
					if kind != "cave" and own(q) == -1:
						trails[q] = true
			if kind == "ruins" and i > 0:
				_open_between(path[i - 1], p)


func _carve_l(a: int, b: int) -> void:
	# Chodba do L, 2 políčka široká. Z obou možností ta, která méně překáží jiným místnostem.
	var p: Vector2i = rooms[a]["center"]
	var q: Vector2i = rooms[b]["center"]
	var opts: Array = []
	for first in [0, 1]:
		var path: Array = [p]
		var c := p
		for leg in 2:
			var horiz: bool = (leg == 0) == (first == 0)
			while (c.x != q.x) if horiz else (c.y != q.y):
				c += Vector2i(signi(q.x - c.x), 0) if horiz else Vector2i(0, signi(q.y - c.y))
				path.append(c)
		var bad := 0.0
		for c2 in path:
			var o := own(c2)
			if o >= 0 and o != a and o != b:
				bad += 3.0
			elif o == -1 and DIRS.any(func(d): return own(c2 + d) >= 0 and own(c2 + d) != a and own(c2 + d) != b):
				bad += 1.0
		opts.append([bad + rng.randf() * 0.5, path])
	opts.sort_custom(func(x, y): return x[0] < y[0])
	var way: Array = opts[0][1]
	for c in way:
		for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			var t: Vector2i = c + d
			if t.x < 1 or t.y < 1 or t.x > w - 2 or t.y > h - 2:
				continue
			if at(t) == ROCK:
				cells[t.y * w + t.x] = PATH
	for i in range(1, way.size()):
		_open_between(way[i - 1], way[i])


func _open_between(a: Vector2i, b: Vector2i) -> void:
	# Přechod místnost ↔ chodba na cestě = průchod (i druhý pruh chodby).
	if own(a) == own(b):
		return
	var side := Vector2i(0, 1) if a.y == b.y else Vector2i(1, 0)
	for k in ([0, 1] if kind == "dungeon" else [0]):
		var a2 := a + side * int(k)
		var b2 := b + side * int(k)
		if at(a2) != ROCK and at(b2) != ROCK and own(a2) == own(a) and own(b2) == own(b):
			openings[_edge(a2, b2)] = own(a) if own(a) >= 0 else own(b)


static func _edge(a: Vector2i, b: Vector2i) -> Vector3i:
	# Hrana mezi sousedními políčky: (x, y, 0) = svislá vpravo od (x, y), (x, y, 1) = vodorovná pod (x, y).
	return Vector3i(mini(a.x, b.x), a.y, 0) if a.y == b.y else Vector3i(a.x, mini(a.y, b.y), 1)


func _passable(a: Vector2i, b: Vector2i) -> bool:
	if at(a) == ROCK or at(b) == ROCK or solid.has(b):
		return false
	return not has_wall(a, b)


func has_wall(a: Vector2i, b: Vector2i) -> bool:
	# Zeď mezi dvěma políčky podlahy (kobka a ruiny): na hranici místnosti, kde není průchod.
	if not ["dungeon", "ruins"].has(kind) or own(a) == own(b) or openings.has(_edge(a, b)):
		return false
	for o in [own(a), own(b)]:
		if o >= 0 and not bool(rooms[o]["open"]):
			return true
	return false


func reach(from: Array) -> Dictionary:
	# Dosažitelná políčka a vzdálenost od začátku (dveře se berou jako průchod).
	var out := {}
	var todo: Array = []
	for c in from:
		if at(c) != ROCK:
			out[c] = 0
			todo.append(c)
	var i := 0
	while i < todo.size():
		var c: Vector2i = todo[i]
		i += 1
		for d in DIRS:
			var n: Vector2i = c + d
			if not out.has(n) and _passable(c, n):
				out[n] = int(out[c]) + 1
				todo.append(n)
	return out


func _all_reachable() -> bool:
	var r := reach(entry_cells)
	return entry_cells.size() >= 4 and rooms.all(func(x): return x["cells"].any(func(c): return r.has(c)))


func _roles() -> void:
	# Cíl = nejhlubší a nejprostornější místnost, tajná komora = slepá větev (jen kobka a jeskyně).
	var best := -1
	var score := -1.0
	for r in rooms:
		var s: float = int(r["depth"]) * 3.0 + r["cells"].size() / 12.0
		if r["role"] == "" and s > score:
			score = s
			best = int(r["id"])
	rooms[best]["role"] = "goal"
	if kind == "dungeon":
		for r in rooms:
			if r["role"] == "" and degree(int(r["id"])) == 1 and rng.randf() < 0.8:
				r["role"] = "secret"
				break


# --- Terén --------------------------------------------------------------------------------

func _features() -> void:
	var clear := {}      # u průchodů a vchodu nic nepřekáží
	for e in openings:
		for c in [Vector2i(e.x, e.y), Vector2i(e.x + 1, e.y) if e.z == 0 else Vector2i(e.x, e.y + 1)]:
			clear[c] = true
			for d in DIRS:
				clear[c + d] = true
	for c in entry_cells:
		clear[c] = true
	# Voda: tůň v jeskyni, zatopený kout v kobce, potok lesem
	if kind == "forest":
		if rng.randf() < 0.6:
			_stream()
	elif kind != "ruins" and rng.randf() < (0.6 if kind == "cave" else 0.3):
		var pool: Array = rooms.filter(func(r): return not ["entry", "secret"].has(r["role"]) and r["cells"].size() >= 24)
		if pool.size() > 0:
			var r: Dictionary = pool[rng.randi() % pool.size()]
			var at0: Vector2i = r["cells"][rng.randi() % r["cells"].size()]
			for c in _patch(at0, rng.randi_range(8, 16), r["cells"]):
				if not clear.has(c):
					water[c] = true
	# Suť, kořeny, křoví
	for r in rooms:
		if r["role"] != "entry" and rng.randf() < (0.7 if kind != "dungeon" else 0.4):
			var edge: Array = r["cells"].filter(func(c): return DIRS.any(func(d): return own(c + d) != int(r["id"])))
			if edge.size() > 0:
				for c in _patch(edge[rng.randi() % edge.size()], rng.randi_range(3, 7), r["cells"]):
					if not clear.has(c) and not water.has(c):
						difficult[c] = true
	# Sloupy, stromy, balvany: políčko plné, výhled a pohyb blokuje malý obrys uprostřed
	if kind == "dungeon":
		for r in rooms:
			var q: Rect2i = r["rect"]
			if r["shape"] == "rect" and q.size.x >= 7 and q.size.y >= 7 and rng.randf() < 0.7:
				for c in [q.position + Vector2i(2, 2), Vector2i(q.end.x - 3, q.position.y + 2), Vector2i(q.position.x + 2, q.end.y - 3), q.end - Vector2i(3, 3)]:
					_solid(c, "pillar", clear)
	else:
		var n: int = {"cave": 5, "forest": 14, "ruins": 26}[kind] * w / 38
		for _i in n * 6:
			if n <= 0:
				break
			var c := Vector2i(rng.randi_range(1, w - 2), rng.randi_range(1, h - 2))
			var inroom := own(c) >= 0 and not bool(rooms[own(c)]["open"])
			if trails.has(c) or (kind == "ruins" and inroom) or (kind == "cave" and own(c) < 0):
				continue
			if _solid(c, "boulder" if kind == "cave" or rng.randf() < 0.2 else "tree", clear):
				n -= 1


func _solid(c: Vector2i, what: String, clear: Dictionary) -> bool:
	# Kolem musí zůstat volno, ať se nikde nezavře cesta.
	if at(c) == ROCK or clear.has(c) or water.has(c) or solid.has(c):
		return false
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var n := c + Vector2i(dx, dy)
			if at(n) == ROCK or solid.has(n) or (n != c and own(n) != own(c)):
				return false
	solid[c] = what
	difficult.erase(c)
	return true


func _patch(start: Vector2i, n: int, allowed: Array) -> Array:
	var ok := {}
	for c in allowed:
		ok[c] = true
	var out: Array = []
	var edge: Array = [start]
	while edge.size() > 0 and out.size() < n:
		var i := rng.randi() % edge.size()
		var c: Vector2i = edge[i]
		edge.remove_at(i)
		if out.has(c) or not ok.has(c):
			continue
		out.append(c)
		for d in DIRS:
			edge.append(c + d)
	return out


func _stream() -> void:
	# Potok shora dolů; na cestách je brod.
	var x := rng.randf_range(w * 0.35, w * 0.65)
	var ph := rng.randf() * TAU
	for y in h:
		var cx := x + sin(y * 0.33 + ph) * 3.0 + sin(y * 0.8 + ph * 2.0) * 0.8
		for k in 2:
			var c := Vector2i(int(cx) + k, y)
			if inside(c) and not trails.has(c):
				water[c] = true


# --- Zdi ----------------------------------------------------------------------------------

func _make_walls() -> void:
	if ["cave", "forest"].has(kind):
		loops = _contours()
		for lp in loops:
			for i in lp.size():
				var a: Vector2 = lp[i]
				var b: Vector2 = lp[(i + 1) % lp.size()]
				if (a.x <= 0.0 and b.x <= 0.0) or (a.y <= 0.0 and b.y <= 0.0) or (a.x >= w and b.x >= w) or (a.y >= h and b.y >= h):
					continue      # okraj mapy zeď nepotřebuje
				_wall(a, b)
	else:
		_edge_walls()
	for c in solid:
		var m := Vector2(c) + Vector2(0.5, 0.5)
		var r: float = {"pillar": 0.36, "tree": 0.26, "boulder": 0.4}[solid[c]]
		var pts: Array = []
		for i in (4 if solid[c] == "pillar" else 5):
			var n := 4.0 if solid[c] == "pillar" else 5.0
			pts.append(m + Vector2.from_angle(TAU * i / n + PI / 4.0) * r)
		for i in pts.size():
			_wall(pts[i], pts[(i + 1) % pts.size()])


func _wall(a: Vector2, b: Vector2, k: String = "wall", state: String = "") -> void:
	var d := {"id": "w%d" % (walls.size() + 1), "a": [snappedf(a.x, 0.01), snappedf(a.y, 0.01)], "b": [snappedf(b.x, 0.01), snappedf(b.y, 0.01)], "kind": k}
	if state != "":
		d["state"] = state
	walls.append(d)


func _edge_walls() -> void:
	# Kobka a ruiny: zdi přesně po hranách políček. Sousední hrany se spojí do jedné úsečky.
	var solid_e := {}
	var doors := {}      # hrana → [druh, stav]
	var main := _main_rooms()
	for y in h:
		for x in w:
			var c := Vector2i(x, y)
			for k in 2:
				var n := c + (Vector2i(1, 0) if k == 0 else Vector2i(0, 1))
				if not inside(n):
					continue
				if (at(c) == ROCK) != (at(n) == ROCK) or (at(c) != ROCK and has_wall(c, n)):
					solid_e[Vector3i(x, y, k)] = true
	if kind == "ruins":
		# Rozpadlé kusy zdí: průchod se sutí
		for e in solid_e.keys():
			if rng.randf() < 0.2:
				solid_e.erase(e)
				openings[e] = -2
				var inner := Vector2i(e.x, e.y)
				if own(inner) < 0:
					inner += Vector2i(1, 0) if e.z == 0 else Vector2i(0, 1)
				if rng.randf() < 0.6 and not solid.has(inner):
					difficult[inner] = true
			elif rng.randf() < 0.1:
				solid_e.erase(e)
				doors[e] = ["window", ""]
	var done := {}
	for e in openings:
		var room := int(openings[e])
		if room < 0 or done.has(e):
			continue
		var group: Array = [e]
		var step := Vector3i(0, 1, 0) if e.z == 0 else Vector3i(1, 0, 0)
		for s in [1, -1]:
			var e2: Vector3i = e + step * int(s)
			if openings.get(e2, -1) == room:
				group.append(e2)
		for g in group:
			done[g] = true
		var secret: bool = str(rooms[room]["role"]) == "secret"
		var p := 0.75 if kind == "dungeon" else 0.45
		if str(rooms[room]["role"]) == "entry" or bool(rooms[room]["open"]):
			p = 0.0
		if secret:
			for g in group:
				doors[g] = ["secret_door", "closed"]
		elif rng.randf() < p:
			var st := "locked" if not main.has(room) and rng.randf() < 0.3 else ("open" if rng.randf() < 0.15 else "closed")
			for g in group:
				doors[g] = ["door", st]
	for item in [[solid_e, true], [doors, false]]:
		var src: Dictionary = item[0]
		var used := {}
		var keys: Array = src.keys()
		keys.sort()
		for e in keys:
			if used.has(e):
				continue
			var step := Vector3i(0, 1, 0) if e.z == 0 else Vector3i(1, 0, 0)
			var end: Vector3i = e
			used[e] = true
			while src.has(end + step) and not used.has(end + step) and str(src[end + step]) == str(src[e]) and (bool(item[1]) or end == e):
				end += step
				used[end] = true
			var a := Vector2(e.x + 1, e.y) if e.z == 0 else Vector2(e.x, e.y + 1)
			var b := Vector2(end.x + 1, end.y + 1) if e.z == 0 else Vector2(end.x + 1, end.y + 1)
			if bool(item[1]):
				_wall(a, b)
			else:
				_wall(a, b, str(src[e][0]), str(src[e][1]))


func _main_rooms() -> Dictionary:
	# Místnosti na cestě k cíli: tam se nezamyká, ať výprava neuvázne.
	var out := {}
	for r in rooms:
		if r["role"] == "goal":
			var cur := int(r["id"])
			while true:
				out[cur] = true
				var next := -1
				for e in edges:
					if e.has(cur):
						var o: int = e[1] if e[0] == cur else e[0]
						if int(rooms[o]["depth"]) == int(rooms[cur]["depth"]) - 1:
							next = o
				if next < 0:
					break
				cur = next
	return out


func _contours() -> Array:
	# Obrysy podlahy proti skále: smyčky z hran políček, zjemněné a roztřesené, ať nejsou vidět schody.
	var from := {}      # bod → [další body] (podlaha je vlevo)
	for y in h:
		for x in w:
			if at(Vector2i(x, y)) == ROCK:
				continue
			for i in 4:
				if at(Vector2i(x, y) + DIRS[i]) != ROCK:
					continue
				var a: Vector2i = [Vector2i(x + 1, y + 1), Vector2i(x, y + 1), Vector2i(x, y), Vector2i(x + 1, y)][i]
				var b: Vector2i = [Vector2i(x + 1, y), Vector2i(x + 1, y + 1), Vector2i(x, y + 1), Vector2i(x, y)][i]
				if not from.has(a):
					from[a] = []
				from[a].append(b)
	var out: Array = []
	var starts: Array = from.keys()
	starts.sort()
	for s in starts:
		while from.has(s) and from[s].size() > 0:
			var lp: Array = [s]
			var prev: Vector2i = s
			var cur: Vector2i = from[s].pop_back()
			while cur != s:
				lp.append(cur)
				var nexts: Array = from[cur]
				var pick := 0
				if nexts.size() > 1:
					# Šachovnicové pole: zahnout tak, aby se smyčky nekřížily.
					var dir := cur - prev
					for i in nexts.size():
						var nd: Vector2i = nexts[i] - cur
						if dir.x * nd.y - dir.y * nd.x > 0:
							pick = i
				prev = cur
				cur = nexts[pick]
				from[prev].remove_at(pick)
			out.append(_soften(lp))
	return out


func _soften(lp: Array) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := lp.size()
	for i in n:
		var p := Vector2(lp[i])
		var a := Vector2(lp[(i + n - 1) % n])
		var b := Vector2(lp[(i + 1) % n])
		var q := p * 0.5 + (a + b) * 0.25
		if n > 4:
			q += Vector2(rng.randf_range(-0.1, 0.1), rng.randf_range(-0.1, 0.1))
		# Bod na okraji mapy tam musí zůstat
		if p.x <= 0.0 or p.x >= w:
			q.x = p.x
		if p.y <= 0.0 or p.y >= h:
			q.y = p.y
		pts.append(q)
	# Zjednodušení: vynech body skoro na přímce (méně úseček = rychlejší výhled)
	var out := PackedVector2Array()
	for i in pts.size():
		var a: Vector2 = out[out.size() - 1] if out.size() > 0 else pts[pts.size() - 1]
		var b: Vector2 = pts[(i + 1) % pts.size()]
		var on_edge := pts[i].x <= 0.0 or pts[i].y <= 0.0 or pts[i].x >= w or pts[i].y >= h
		if not on_edge and a.distance_to(b) < 2.6 and Geometry2D.get_closest_point_to_segment(pts[i], a, b).distance_to(pts[i]) < 0.09:
			continue
		out.append(pts[i])
	return out if out.size() >= 3 else pts


# --- Výsledek -----------------------------------------------------------------------------

func _result(opts: Dictionary) -> Dictionary:
	var m := MapData.blank(str(opts.get("id", "map_gen")), str(opts.get("name", KINDS[kind])), w, h, {"cave": "#2b2723", "dungeon": "#26262b", "forest": "#22301f", "ruins": "#4a5238"}[kind])
	m["grid"]["opacity"] = 0.22
	m["walls"] = walls
	var blocked := {}
	for y in h:
		for x in w:
			if cells[y * w + x] == ROCK:
				blocked[Vector2i(x, y)] = true
	for c in solid:
		blocked[c] = true
	var wet := {}
	for c in water:
		if not blocked.has(c):
			wet[c] = true
	m["regions"] = {"difficult": MapData.cells_to_array(difficult), "water": MapData.cells_to_array(wet), "blocked": MapData.cells_to_array(blocked), "hazard": []}
	m["light"] = {"ambient": str(opts.get("ambient", AMBIENT[kind])), "sources": []}
	var r0 := reach(entry_cells)
	entry_cells.sort_custom(func(a, b): return [a.x, a.y] > [b.x, b.y])
	var i := 0
	for c in entry_cells.slice(0, 8):
		i += 1
		m["spawns"].append({"id": "sp%d" % i, "label": "Vstup družiny", "cell": [c.x, c.y]})
	var used := {}
	for e in openings:
		for c in [Vector2i(e.x, e.y), Vector2i(e.x + 1, e.y) if e.z == 0 else Vector2i(e.x, e.y + 1)]:
			used[c] = true
	for c in solid:
		used[c] = true
	for c in water:
		used[c] = true
	for r in rooms:
		r["cells"] = r["cells"].filter(func(c): return r0.has(c) and not solid.has(c))
	return {"kind": kind, "cols": w, "rows": h, "cells": cells, "owner": owner, "rooms": rooms, "edges": edges, "map": m, "loops": loops,
		"solid": solid, "decor": [], "trails": trails, "water": water, "difficult": difficult, "used": used, "dist": r0, "entry_cells": entry_cells}


# --- Vybavení -----------------------------------------------------------------------------

static func dress_all(r: Dictionary, rnd: RandomNumberGenerator) -> void:
	for room in r["rooms"]:
		var sets: Array = DEFAULT_SETS[r["kind"]]
		var pick := str(sets[rnd.randi() % sets.size()])
		match str(room["role"]):
			"entry":
				pick = "glade" if r["kind"] == "forest" else ("rubble" if r["kind"] != "ruins" else "")
			"secret":
				pick = "treasure"
			"goal":
				pick = {"cave": "den", "dungeon": "throne", "forest": "tents", "ruins": "shrine"}[r["kind"]]
		dress(r, int(room["id"]), pick, rnd)


static func dress(r: Dictionary, room_id: int, set_name: String, rnd: RandomNumberGenerator) -> void:
	# Přidá do místnosti dekorace (pro obrázek) a světla (pro pravidla).
	for item in SETS.get(set_name, []):
		for _i in rnd.randi_range(int(item[1]), int(item[2])):
			_put(r, room_id, str(item[0]), str(item[3]), rnd)


static func _put(r: Dictionary, room_id: int, what: String, where: String, rnd: RandomNumberGenerator) -> bool:
	var room: Dictionary = r["rooms"][room_id]
	var used: Dictionary = r["used"]
	var own_cells := {}
	for c in room["cells"]:
		own_cells[c] = true
	var free: Array = room["cells"].filter(func(c): return not used.has(c))
	if free.is_empty():
		return false
	var walls_at := func(c: Vector2i) -> Array: return DIRS.filter(func(d): return not own_cells.has(c + d))
	var cell := Vector2i.ZERO
	var rot := rnd.randf() * TAU
	if where == "edge":
		var e: Array = free.filter(func(c): return walls_at.call(c).size() > 0)
		if e.is_empty():
			return false
		cell = e[rnd.randi() % e.size()]
		var ds: Array = walls_at.call(cell)
		rot = Vector2(ds[rnd.randi() % ds.size()]).angle() + PI / 2.0      # zády ke zdi
	elif where == "center":
		var mid := Vector2(room["center"])
		free.sort_custom(func(a, b): return Vector2(a).distance_squared_to(mid) < Vector2(b).distance_squared_to(mid))
		cell = free[0] if ["campfire", "altar", "table", "well", "rug", "runes"].has(what) else free[mini(rnd.randi_range(0, 5), free.size() - 1)]
		rot = [0.0, PI / 2.0][rnd.randi() % 2]
	else:
		cell = free[rnd.randi() % free.size()]
	var pos := Vector2(cell) + Vector2(0.5, 0.5)
	used[cell] = true
	if LONG.has(what):
		var side: Vector2i = Vector2i(Vector2.from_angle(rot).round()) if where != "any" else DIRS[rnd.randi() % 2]
		if side == Vector2i.ZERO or absi(side.x) + absi(side.y) != 1:
			side = Vector2i(1, 0)
		for s in [side, -side]:
			if own_cells.has(cell + s) and not used.has(cell + s):
				used[cell + s] = true
				pos += Vector2(s) * 0.5
				rot = Vector2(s).angle()
				break
	elif where == "any":
		pos += Vector2(rnd.randf_range(-0.2, 0.2), rnd.randf_range(-0.2, 0.2))
	r["decor"].append({"t": what, "pos": pos, "rot": rot, "s": rnd.randf_range(0.9, 1.1), "room": room_id, "n": rnd.randi()})
	if LIT.has(what):
		add_light(r, str(LIT[what]), pos)
	return true


static func add_light(r: Dictionary, kind_id: String, pos: Vector2) -> void:
	var l: Dictionary = LightMap.SOURCES[kind_id]
	var src: Array = r["map"]["light"]["sources"]
	src.append({"id": "l%d" % (src.size() + 1), "name": l["name"], "pos": [snappedf(pos.x, 0.01), snappedf(pos.y, 0.01)], "bright": l["bright"], "dim": l["dim"],
		"on": true, "color": l["color"]})


static func add_torches(r: Dictionary, room_id: int, n: int, rnd: RandomNumberGenerator) -> void:
	for _i in n:
		if _put(r, room_id, "torch", "edge", rnd):
			add_light(r, "torch", r["decor"][-1]["pos"])


# --- Místa pro tvory ----------------------------------------------------------------------

static func spots(r: Dictionary, room_id: int, sizes: Array, rnd: RandomNumberGenerator, far: bool = true) -> Array:
	# Volná místa v místnosti pro tvory daných velikostí (v políčkách); far = dál od vchodu. → [Vector2i | null]
	var room: Dictionary = r["rooms"][room_id]
	var own_cells := {}
	for c in room["cells"]:
		if not r["water"].has(c):
			own_cells[c] = true
	var list: Array = own_cells.keys()
	var dist: Dictionary = r["dist"]
	var key := {}
	for c in list:
		key[c] = (-float(dist.get(c, 0)) if far else 0.0) + rnd.randf() * 6.0
	list.sort_custom(func(a, b): return key[a] < key[b])
	var taken := {}
	var out: Array = []
	for n in sizes:
		var hit = null
		for c in list:
			var ok := true
			for dy in int(n):
				for dx in int(n):
					var q: Vector2i = c + Vector2i(dx, dy)
					if not own_cells.has(q) or taken.has(q):
						ok = false
			if ok:
				hit = c
				break
		if hit != null:
			for dy in int(n):
				for dx in int(n):
					taken[hit + Vector2i(dx, dy)] = true
		out.append(hit)
	return out


static func approach(r: Dictionary, room_id: int, n: int) -> Array:
	# Políčka před místností ze strany vchodu: odtud družina vstupuje do boje.
	var dist: Dictionary = r["dist"]
	var own_cells := {}
	var near := 1 << 30
	for c in r["rooms"][room_id]["cells"]:
		own_cells[c] = true
		near = mini(near, int(dist.get(c, 1 << 30)))
	var out: Array = dist.keys().filter(func(c): return not own_cells.has(c) and int(dist[c]) < near and int(dist[c]) >= near - 9 and not r["water"].has(c))
	out.sort_custom(func(a, b): return [-int(dist[a]), a.x, a.y] < [-int(dist[b]), b.x, b.y])
	if out.size() < n:
		var inner: Array = own_cells.keys()
		inner.sort_custom(func(a, b): return [int(dist.get(a, 0)), a.x, a.y] < [int(dist.get(b, 0)), b.x, b.y])
		for c in inner:
			if out.size() >= n:
				break
			out.append(c)
	return out.slice(0, n)
