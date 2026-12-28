# light.gd – osvětlení mapy: okolní světlo (jasno / šero / tma), zdroje na mapě a světla nesená tvory (pochodeň,
# kouzlo Light…). Pro každé políčko dá úroveň 0 tma / 1 šero / 2 jasno; zdi a zavřené dveře světlo stíní.
# Prázdné pole = všude jasno (mapa bez osvětlení se chová jako dřív a nic nepočítá).
#
# Data v mapě i v mřížce souboje: light = {ambient: "sun"|"bright"|"dim"|"dark", sources: [{id, name, pos: [x, y], bright, dim, on, color, sun?}]}
# (bright a dim = dosah ve stopách od zdroje, dim je celkový; sun = sluneční světlo, vadí koboldům a nemrtvým). Hráč místo zdrojů dostane masky {lit, dim, glow}.
class_name LightMap
extends RefCounted

const DARK := 0
const DIM := 1
const BRIGHT := 2
const AMBIENT := {"sun": BRIGHT, "bright": BRIGHT, "dim": DIM, "dark": DARK}
const AMBIENT_NAMES := {"sun": "Slunce", "bright": "Jasno", "dim": "Šero", "dark": "Tma"}
const MAX_SOURCES := 200
# Světla, která jde nést nebo postavit: [název, jasno ft, šero ft (celkem), barva]
const SOURCES := {
	"candle": {"name": "Svíčka", "bright": 5, "dim": 10, "color": "#ffc27a"},
	"torch": {"name": "Pochodeň", "bright": 20, "dim": 40, "color": "#ffab57"},
	"lamp": {"name": "Lampa", "bright": 15, "dim": 45, "color": "#ffc27a"},
	"hooded_lantern": {"name": "Lucerna", "bright": 30, "dim": 60, "color": "#ffcf8f"},
	"light": {"name": "Kouzlo Light", "bright": 20, "dim": 40, "color": "#dfe9ff"},
	"daylight": {"name": "Kouzlo Daylight", "bright": 60, "dim": 120, "color": "#fff6d8", "sun": true},
	"campfire": {"name": "Oheň", "bright": 20, "dim": 40, "color": "#ff9448"},
	"brazier": {"name": "Ohniště / koš", "bright": 30, "dim": 60, "color": "#ff9448"},
}
const CARRIED := ["candle", "torch", "lamp", "hooded_lantern", "light", "daylight"]
const PLACED := ["torch", "candle", "lamp", "hooded_lantern", "campfire", "brazier", "light", "daylight"]

static var _cache: Dictionary = {}


static func default_light() -> Dictionary:
	return {"ambient": "bright", "sources": []}


static func normalize(l) -> Dictionary:
	# Osvětlení mapy z libovolného vstupu (editor, import, síť): jen známé klíče a rozumné hodnoty.
	var out := default_light()
	if not (l is Dictionary):
		return out
	if AMBIENT.has(str(l.get("ambient", ""))):
		out["ambient"] = str(l["ambient"])
	var ids := {}
	for s in l.get("sources", []) if l.get("sources") is Array else []:
		if not (s is Dictionary) or out["sources"].size() >= MAX_SOURCES:
			continue
		var p := MapData.pt(s.get("pos", [0, 0]))
		var id := str(s.get("id", "")).left(32)
		while id == "" or ids.has(id):
			id = "l%d" % (ids.size() + 1 + randi() % 100000)
		ids[id] = true
		var bright := clampi(int(s.get("bright", 20)), 0, 600)
		var col := str(s.get("color", ""))
		out["sources"].append({"id": id, "name": str(s.get("name", "")).left(40), "pos": [snappedf(p.x, 0.01), snappedf(p.y, 0.01)],
			"bright": bright, "dim": clampi(int(s.get("dim", bright * 2)), bright, 600), "on": bool(s.get("on", true)),
			"color": col if Color.html_is_valid(col) else "#ffab57"})
		if bool(s.get("sun", false)):
			out["sources"][-1]["sun"] = true
	return out


static func is_plain(l) -> bool:
	# Osvětlení, které nemění, co je vidět (jasno i slunce) – úrovně se nepočítají.
	return not (l is Dictionary) or (int(AMBIENT.get(str(l.get("ambient", "bright")), BRIGHT)) == BRIGHT and not l.has("lit"))


static func matters(l) -> bool:
	# Má se osvětlení přidat do dat mřížky souboje? Slunce ano: nemění výhled, ale vadí citlivým tvorům.
	return not is_plain(l) or (l is Dictionary and (str(l.get("ambient", "")) == "sun" or l.get("sources", []).any(func(s): return bool(s.get("sun", false)))))


# --- Nesená světla ------------------------------------------------------------------------

static func carried(kind: String) -> Dictionary:
	if not SOURCES.has(kind):
		return {}
	var s: Dictionary = SOURCES[kind]
	var out := {"kind": kind, "name": s["name"], "bright": s["bright"], "dim": s["dim"], "color": s["color"]}
	if s.has("sun"):
		out["sun"] = true
	return out


static func of_creature(c: Dictionary) -> Vector2i:
	# (jasno, šero) ve stopách: nejsilnější z neseného světla a efektů kouzel.
	var l = c.get("light")
	var out := Vector2i(int(l.get("bright", 0)), int(l.get("dim", 0))) if l is Dictionary else Vector2i.ZERO
	for e in c.get("effects", []):
		if str(e.get("kind", "")) == "light":
			out.x = maxi(out.x, int(e.get("bright", 0)))
			out.y = maxi(out.y, int(e.get("dim", 0)))
	return out


static func carriers(creatures: Array) -> Array:
	# [[políčko, velikost, jasno, šero], …] – skrytí tvorové (hidden) světlem polohu neprozradí.
	var out: Array = []
	for c in creatures:
		if bool(c.get("hidden", false)):
			continue
		var r := of_creature(c)
		if r.y > 0:
			out.append([Creature.pos(c), Creature.size_cells(c), r.x, r.y])
	return out


static func sun_carriers(creatures: Array) -> Array:
	# Totéž co carriers, ale jen sluneční světlo (kouzlo Daylight): [[políčko, velikost, jasno, šero], …].
	var out: Array = []
	for c in creatures:
		var ls: Array = c.get("effects", []).filter(func(e): return str(e.get("kind", "")) == "light")
		if c.get("light") is Dictionary:
			ls.append(c["light"])
		for l in ls:
			if bool(l.get("sun", false)):
				out.append([Creature.pos(c), Creature.size_cells(c), int(l.get("bright", 0)), int(l.get("dim", 0))])
	return out


# --- Výpočet -------------------------------------------------------------------------------

static func in_sun(gd: Dictionary, g: TacticalGrid, carr: Array, cells: Array) -> bool:
	# Svítí na některé z políček slunce? Celá mapa pod sluncem, nebo jasný okruh slunečního zdroje (zdi stíní).
	var l = gd.get("light")
	if l is Dictionary and str(l.get("ambient", "")) == "sun":
		return true
	var srcs: Array = (l.get("sources", []) as Array).filter(func(s): return bool(s.get("sun", false)) and bool(s.get("on", true))) if l is Dictionary else []
	if srcs.is_empty() and carr.is_empty():
		return false
	var out := PackedByteArray()
	out.resize(g.w * g.h)
	for s in srcs:
		var p := MapData.pt(s.get("pos", [0, 0]))
		_add(g, out, Vector2i(floori(p.x), floori(p.y)), 1, p, int(s.get("bright", 0)), int(s.get("dim", 0)))
	for c in carr:
		_add(g, out, c[0], int(c[1]), Vector2(c[0]) + Vector2(c[1], c[1]) * 0.5, int(c[2]), int(c[3]))
	return cells.any(func(c): return g.in_bounds(c) and out[g.idx(c)] == BRIGHT)


static func levels(gd: Dictionary, g: TacticalGrid, carr: Array) -> PackedByteArray:
	var l = gd.get("light")
	if is_plain(l):
		return PackedByteArray()
	var key: String
	if l.has("lit"):
		key = "m|%d|%d|%d|%d" % [str(l["lit"]).hash(), str(l.get("dim", "")).hash(), g.w, g.h]
	else:
		key = "%s|%d|%d" % [g.geom_key, hash(l), hash(carr)]
	if _cache.has(key):
		return _cache[key]
	var out := PackedByteArray()
	out.resize(g.w * g.h)
	if l.has("lit"):
		var lit := CellMask.decode_bits(str(l["lit"]), g.w, g.h)
		var dm := CellMask.decode_bits(str(l.get("dim", "")), g.w, g.h)
		for i in out.size():
			out[i] = BRIGHT if lit[i] else (DIM if dm[i] else DARK)
	else:
		out.fill(int(AMBIENT.get(str(l.get("ambient", "bright")), BRIGHT)))
		for s in l.get("sources", []):
			if bool(s.get("on", true)):
				var p := MapData.pt(s.get("pos", [0, 0]))
				_add(g, out, Vector2i(floori(p.x), floori(p.y)), 1, p, int(s.get("bright", 0)), int(s.get("dim", 0)))
		for c in carr:
			var n := int(c[1])
			_add(g, out, c[0], n, Vector2(c[0]) + Vector2(n, n) * 0.5, int(c[2]), int(c[3]))
	if _cache.size() > 64:
		_cache.clear()
	_cache[key] = out
	return out


static func _add(g: TacticalGrid, out: PackedByteArray, cell: Vector2i, n: int, at: Vector2, bright_ft: int, dim_ft: int) -> void:
	if not g.in_bounds(cell) or dim_ft <= 0:
		return
	var seen := Vision.visible_from(g, cell, n)
	# Dosah se měří od okraje políčka se zdrojem (kruh): 20 stop = 4 políčka kolem něj.
	var rb := bright_ft / 5.0 + n * 0.5 if bright_ft > 0 else 0.0
	var rd := dim_ft / 5.0 + n * 0.5
	for y in range(maxi(0, floori(at.y - rd)), mini(g.h, ceili(at.y + rd) + 1)):
		for x in range(maxi(0, floori(at.x - rd)), mini(g.w, ceili(at.x + rd) + 1)):
			var i := y * g.w + x
			if out[i] == BRIGHT or seen[i] == 0:
				continue
			var d := Vector2(x + 0.5, y + 0.5).distance_to(at)
			if d <= rb:
				out[i] = BRIGHT
			elif d <= rd:
				out[i] = DIM


static func seen_at(level: int, dist_ft: int, darkvision: int) -> bool:
	# Uvidí tvor s darkvision políčko s touto úrovní světla?
	return level > DARK or dist_ft <= darkvision


static func player_masks(lv: PackedByteArray, visible: Dictionary, all: bool, l: Dictionary, w: int, h: int) -> Dictionary:
	# Osvětlení pro hráče: jen políčka, která právě vidí (jinak by masky prozradily pohyb cizích pochodní).
	var lit := {}
	var dim := {}
	for i in lv.size():
		var c := Vector2i(i % w, i / w)
		if all or visible.has(c):
			if lv[i] == BRIGHT:
				lit[c] = true
			elif lv[i] == DIM:
				dim[c] = true
	var glow: Array = []
	for s in l.get("sources", []):
		var p := MapData.pt(s.get("pos", [0, 0]))
		if bool(s.get("on", true)) and (all or visible.has(Vector2i(floori(p.x), floori(p.y)))):
			glow.append([p.x, p.y, int(s.get("dim", 0)), str(s.get("color", "#ffab57"))])
	return {"lit": CellMask.encode(lit, w, h), "dim": CellMask.encode(dim, w, h), "glow": glow}
