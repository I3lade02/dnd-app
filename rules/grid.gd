# grid.gd – pravidla na mřížce (1 políčko = 5 stop) se zdmi jako úsečkami (mapy v2): vzdálenosti, pohyb
# (Dijkstra s pravidly 2024), výhled, krytí a plošné oblasti. Čistá logika bez Nodů – běží i na headless serveru.
#
# Souřadnice úseček jsou v jednotkách mřížky: roh políčka (x, y) = bod (x, y), střed = (x + 0.5, y + 0.5).
# Data (CombatState.data.grid, průzkum, editor):
#   {version: 2, w, h, walls: [{id, a, b, kind, state}], regions: {difficult, water, blocked, hazard}}
# Stará data (v1: zdi jako políčka) převede MapMigration.normalize_grid.
#
# Co blokuje (MapData.wall_flags): pohyb – krok střed→střed sousedního políčka nesmí protnout ani se DOTKNOUT
# úsečky s MOVE (nedá se proklouznout rohem); výhled a krytí – čára nesmí protnout úsečku s SIGHT / COVER
# a nesmí projít bodem, kde se stýkají úsečky z obou stran čáry (škvíra mezi dvěma zdmi).
class_name TacticalGrid
extends RefCounted

const DIRS8 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
const EPS := 0.005      # rohy políček pro krytí se posunou o kousek dovnitř (čára „po hraně“ není nejednoznačná)
const TOL := 0.000001   # tolerance geometrických testů (v jednotkách mřížky)
const MARGIN := 0.0001  # okraj políčka při zařazování úseček do prostorového indexu
const R_DIFFICULT := 1
const R_WATER := 2
const R_BLOCKED := 4
const R_HAZARD := 8
const R_OVERGROWN := 16      # jen ze zóny Plant Growth: každé políčko stojí čtyřnásobek
const REGION_BITS := {"difficult": R_DIFFICULT, "water": R_WATER, "blocked": R_BLOCKED, "hazard": R_HAZARD}

var w: int = 1
var h: int = 1
var regions := PackedByteArray()      # bitové příznaky terénu po políčkách
var walls: Array = []                 # zdi z dat (slovníky se stavem dveří)
var wall_index: Dictionary = {}       # id -> index do walls
var geom_key := ""                    # otisk geometrie (zdi včetně stavu dveří, terén) – klíč cache výhledu
# Úsečky pro dotazy: zdi + hrany nepřístupných políček.
var seg_a := PackedVector2Array()
var seg_b := PackedVector2Array()
var seg_flags := PackedInt32Array()
var seg_wall := PackedInt32Array()    # index do walls, nebo -1 (hrana nepřístupného políčka)
var cell_segs: Array = []             # w*h -> PackedInt32Array indexů úseček, které se políčka dotýkají
var _stamp := PackedInt32Array()
var _query: int = 0
var _steps := PackedByteArray()       # cache kroků (w*h*8): 0 = nespočteno, 1 = volno, 2 = blokováno


static func from_data(d: Dictionary) -> TacticalGrid:
	var g := TacticalGrid.new()
	var dd := MapMigration.normalize_grid(d)
	g.w = maxi(1, int(dd.get("w", 1)))
	g.h = maxi(1, int(dd.get("h", 1)))
	g.regions.resize(g.w * g.h)
	var reg: Dictionary = dd.get("regions", {})
	for kind in REGION_BITS:
		for c in reg.get(kind, []):
			if c is Array and c.size() == 2:
				var v := Vector2i(int(c[0]), int(c[1]))
				if g.in_bounds(v):
					g.regions[g.idx(v)] |= REGION_BITS[kind]
	var fog = d.get("fog")
	if fog is Dictionary and bool(fog.get("active", false)) and fog.has("explored"):
		# Mřížka hráče: neprozkoumaná políčka jsou pro náhled cesty nepřístupná (server vidí celou mapu sám).
		var ex := CellMask.decode_bits(str(fog.get("explored", "")), g.w, g.h)
		var vi := CellMask.decode_bits(str(fog.get("visible", "")), g.w, g.h)
		for i in g.w * g.h:
			if ex[i] == 0 and vi[i] == 0:
				g.regions[i] |= R_BLOCKED
	g.walls = (dd.get("walls", []) as Array).duplicate(true)
	g._build()
	return g


static func data_from_map(m: Dictionary) -> Dictionary:
	return MapData.grid_data(m)


func to_data() -> Dictionary:
	var reg := MapData.empty_regions()
	for kind in REGION_BITS:
		var bit: int = REGION_BITS[kind]
		for i in w * h:
			if regions[i] & bit:
				reg[kind].append([i % w, i / w])
	return {"version": MapData.VERSION, "w": w, "h": h, "walls": walls.duplicate(true), "regions": reg}


func _build() -> void:
	geom_key = "%d:%d:%d:%d" % [hash(walls), hash(regions), w, h]
	seg_a = PackedVector2Array()
	seg_b = PackedVector2Array()
	seg_flags = PackedInt32Array()
	seg_wall = PackedInt32Array()
	wall_index.clear()
	for i in walls.size():
		var wd: Dictionary = walls[i]
		wall_index[str(wd.get("id", ""))] = i
		var a := MapData.pt(wd.get("a", [0, 0]))
		var b := MapData.pt(wd.get("b", [0, 0]))
		if a.distance_to(b) < TOL:
			continue
		seg_a.append(a)
		seg_b.append(b)
		seg_flags.append(MapData.wall_flags(wd))
		seg_wall.append(i)
	# Nepřístupná políčka: hrany k přístupným sousedům blokují vše.
	for y in h:
		for x in w:
			if not (regions[y * w + x] & R_BLOCKED):
				continue
			if y > 0 and not (regions[(y - 1) * w + x] & R_BLOCKED):
				_add_internal(Vector2(x, y), Vector2(x + 1, y))
			if y < h - 1 and not (regions[(y + 1) * w + x] & R_BLOCKED):
				_add_internal(Vector2(x, y + 1), Vector2(x + 1, y + 1))
			if x > 0 and not (regions[y * w + x - 1] & R_BLOCKED):
				_add_internal(Vector2(x, y), Vector2(x, y + 1))
			if x < w - 1 and not (regions[y * w + x + 1] & R_BLOCKED):
				_add_internal(Vector2(x + 1, y), Vector2(x + 1, y + 1))
	cell_segs = []
	cell_segs.resize(w * h)
	for i in w * h:
		cell_segs[i] = PackedInt32Array()
	for s in seg_a.size():
		for ci in _cells_on_line(seg_a[s], seg_b[s]):
			var arr: PackedInt32Array = cell_segs[ci]
			arr.append(s)
			cell_segs[ci] = arr
	_stamp = PackedInt32Array()
	_stamp.resize(seg_a.size())
	_steps = PackedByteArray()
	_steps.resize(w * h * 8)


func _add_internal(a: Vector2, b: Vector2) -> void:
	seg_a.append(a)
	seg_b.append(b)
	seg_flags.append(MapData.ALL)
	seg_wall.append(-1)


func _cells_on_line(a: Vector2, b: Vector2) -> PackedInt32Array:
	# Všechna políčka (uzavřené čtverce s malým okrajem), kterými úsečka prochází nebo se jich dotýká.
	var out := PackedInt32Array()
	var ylo := maxi(floori(minf(a.y, b.y) - MARGIN), 0)
	var yhi := mini(floori(maxf(a.y, b.y) + MARGIN), h - 1)
	var dy := b.y - a.y
	for y in range(ylo, yhi + 1):
		var xa: float
		var xb: float
		if absf(dy) < 1e-12:
			xa = minf(a.x, b.x)
			xb = maxf(a.x, b.x)
		else:
			var t0 := clampf((float(y) - MARGIN - a.y) / dy, 0.0, 1.0)
			var t1 := clampf((float(y + 1) + MARGIN - a.y) / dy, 0.0, 1.0)
			var x0 := a.x + (b.x - a.x) * t0
			var x1 := a.x + (b.x - a.x) * t1
			xa = minf(x0, x1)
			xb = maxf(x0, x1)
		var xlo := maxi(floori(xa - MARGIN), 0)
		var xhi := mini(floori(xb + MARGIN), w - 1)
		for x in range(xlo, xhi + 1):
			out.append(y * w + x)
	return out


func _candidates(p: Vector2, q: Vector2, mask: int) -> PackedInt32Array:
	_query += 1
	if _query > 2000000000:
		_query = 1
		_stamp.fill(0)
	var out := PackedInt32Array()
	for ci in _cells_on_line(p, q):
		for s in cell_segs[ci]:
			if _stamp[s] != _query:
				_stamp[s] = _query
				if seg_flags[s] & mask:
					out.append(s)
	return out


# --- Geometrie ---------------------------------------------------------------------------------

static func _side(o: Vector2, r: Vector2, rl: float, c: Vector2) -> int:
	# Na které straně přímky o + t·r leží bod c (1 / -1), 0 = na přímce (v toleranci).
	var d := (r.x * (c.y - o.y) - r.y * (c.x - o.x)) / rl
	if d > TOL:
		return 1
	if d < -TOL:
		return -1
	return 0


func touches(p: Vector2, q: Vector2, mask: int = MapData.MOVE) -> bool:
	# Protíná úsečka p→q některou úsečku s příznakem, nebo se jí dotýká (i koncovým bodem)?
	var r := q - p
	var rl := r.length()
	if rl < TOL:
		return false
	for s in _candidates(p, q, mask):
		var c := seg_a[s]
		var d := seg_b[s]
		var sv := d - c
		var sl := sv.length()
		var o1 := _side(p, r, rl, c)
		var o2 := _side(p, r, rl, d)
		if o1 == o2 and o1 != 0:
			continue
		var o3 := _side(c, sv, sl, p)
		var o4 := _side(c, sv, sl, q)
		if o3 == o4 and o3 != 0:
			continue
		if o1 == 0 and o2 == 0:
			var tc := (c - p).dot(r) / (rl * rl)
			var td := (d - p).dot(r) / (rl * rl)
			if maxf(tc, td) >= -TOL and minf(tc, td) <= 1.0 + TOL:
				return true
			continue
		return true
	return false


func line_blocked(p: Vector2, q: Vector2, mask: int = MapData.SIGHT) -> bool:
	# Výhled / krytí: čára je blokovaná, když protne úsečku s příznakem, vede po ní, nebo projde bodem, kde se
	# úsečky stýkají z obou stran čáry. Dotyk jen z jedné strany (roh, konec zdi) a koncové body čáry neblokují.
	var r := q - p
	var rl := r.length()
	if rl < TOL:
		return false
	var touch := {}
	for s in _candidates(p, q, mask):
		var c := seg_a[s]
		var d := seg_b[s]
		var sv := d - c
		var sl := sv.length()
		var o1 := _side(p, r, rl, c)
		var o2 := _side(p, r, rl, d)
		if o1 == o2 and o1 != 0:
			continue
		var o3 := _side(c, sv, sl, p)
		var o4 := _side(c, sv, sl, q)
		if o3 == o4 and o3 != 0:
			continue
		if o1 == 0 and o2 == 0:
			var tc := clampf((c - p).dot(r) / (rl * rl), 0.0, 1.0)
			var td := clampf((d - p).dot(r) / (rl * rl), 0.0, 1.0)
			if absf(td - tc) * rl > 0.001:
				return true
			continue
		if o3 == 0 or o4 == 0:
			continue
		if o1 == 0 or o2 == 0:
			var v := c if o1 == 0 else d
			var other := o2 if o1 == 0 else o1
			var key := Vector2i(roundi(v.x * 1000.0), roundi(v.y * 1000.0))
			var bits: int = int(touch.get(key, 0)) | (1 if other > 0 else 2)
			if bits == 3:
				return true
			touch[key] = bits
			continue
		return true
	return false


static func seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-12:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func _seg_hits_box(p0: Vector2, p1: Vector2, bmin: Vector2, bmax: Vector2) -> bool:
	# Liang–Barsky ořez úsečky obdélníkem.
	var t0 := 0.0
	var t1 := 1.0
	var d := p1 - p0
	var p := [-d.x, d.x, -d.y, d.y]
	var q := [p0.x - bmin.x, bmax.x - p0.x, p0.y - bmin.y, bmax.y - p0.y]
	for i in 4:
		if absf(p[i]) < 1e-9:
			if q[i] < 0:
				return false
		else:
			var r: float = q[i] / p[i]
			if p[i] < 0:
				t0 = maxf(t0, r)
			else:
				t1 = minf(t1, r)
			if t0 > t1:
				return false
	return true


func _crosses_cells(p: Vector2, q: Vector2, cells: Dictionary) -> bool:
	# Prochází čára vnitřkem některého z políček (tvorové na spojnici dávají krytí)?
	if cells.is_empty():
		return false
	for ci in _cells_on_line(p, q):
		var c := Vector2i(ci % w, ci / w)
		if cells.has(c) and _seg_hits_box(p, q, Vector2(c.x + EPS, c.y + EPS), Vector2(c.x + 1 - EPS, c.y + 1 - EPS)):
			return true
	return false


# --- Základní dotazy ----------------------------------------------------------------------------

func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h


func idx(c: Vector2i) -> int:
	return c.y * w + c.x


func region_bits(c: Vector2i) -> int:
	return regions[idx(c)] if in_bounds(c) else R_BLOCKED


func is_blocked(c: Vector2i) -> bool:
	# Nepřístupné políčko (sloup, skála) nebo mimo mapu. Zdi a dveře jsou na hranách, ne na políčkách.
	return not in_bounds(c) or (regions[idx(c)] & R_BLOCKED) != 0


func is_wall(c: Vector2i) -> bool:
	return is_blocked(c)


func is_difficult(c: Vector2i) -> bool:
	return in_bounds(c) and (regions[idx(c)] & (R_DIFFICULT | R_WATER)) != 0


func is_overgrown(c: Vector2i) -> bool:
	return in_bounds(c) and (regions[idx(c)] & R_OVERGROWN) != 0


func is_water(c: Vector2i) -> bool:
	return in_bounds(c) and (regions[idx(c)] & R_WATER) != 0


static func dist_cells(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


static func dist_ft(a: Vector2i, b: Vector2i) -> int:
	return dist_cells(a, b) * 5


static func rect_gap(a_pos: Vector2i, a_n: int, b_pos: Vector2i, b_n: int) -> int:
	# Chebyshevova vzdálenost (v buňkách) mezi dvěma čtvercovými půdorysy; sousedící = 1.
	var gx := 0
	if b_pos.x > a_pos.x + a_n - 1:
		gx = b_pos.x - (a_pos.x + a_n - 1)
	elif a_pos.x > b_pos.x + b_n - 1:
		gx = a_pos.x - (b_pos.x + b_n - 1)
	var gy := 0
	if b_pos.y > a_pos.y + a_n - 1:
		gy = b_pos.y - (a_pos.y + a_n - 1)
	elif a_pos.y > b_pos.y + b_n - 1:
		gy = a_pos.y - (b_pos.y + b_n - 1)
	return maxi(gx, gy)


static func center(c: Vector2i) -> Vector2:
	return Vector2(c.x + 0.5, c.y + 0.5)


# --- Dveře -----------------------------------------------------------------------------------

func doors() -> Array:
	var out: Array = []
	for wd in walls:
		if MapData.is_door(wd):
			out.append(wd)
	return out


func door(id: String) -> Dictionary:
	if not wall_index.has(id):
		return {}
	var wd: Dictionary = walls[wall_index[id]]
	return wd if MapData.is_door(wd) else {}


func set_wall_state(id: String, state: String) -> void:
	# Změna stavu dveří bez přestavby indexu.
	if not wall_index.has(id):
		return
	var i: int = wall_index[id]
	walls[i]["state"] = state
	for s in seg_wall.size():
		if seg_wall[s] == i:
			seg_flags[s] = MapData.wall_flags(walls[i])
	_steps.fill(0)
	geom_key = "%d:%d:%d:%d" % [hash(walls), hash(regions), w, h]


func door_near(cells: Array, id: String) -> bool:
	# Dveře jsou na dosah, když střed některého políčka tvora je do 1 políčka od úsečky dveří
	# (políčko u dveří z obou stran, i šikmo u konce dveří).
	var d := door(id)
	if d.is_empty():
		return false
	var a := MapData.pt(d.get("a", [0, 0]))
	var b := MapData.pt(d.get("b", [0, 0]))
	for c in cells:
		if seg_dist(center(c), a, b) <= 1.0 + 0.0001:
			return true
	return false


# --- Výhled a krytí -----------------------------------------------------------------------------

func has_los(a: Vector2i, b: Vector2i) -> bool:
	# Výhled: čára ze středu políčka do středu políčka nesmí protnout úsečku, která blokuje výhled.
	if a == b:
		return true
	return not line_blocked(center(a), center(b), MapData.SIGHT)


func _corners(c: Vector2i) -> Array:
	return [Vector2(c.x + EPS, c.y + EPS), Vector2(c.x + 1 - EPS, c.y + EPS), Vector2(c.x + EPS, c.y + 1 - EPS),
		Vector2(c.x + 1 - EPS, c.y + 1 - EPS)]


func wall_cover(a: Vector2i, b: Vector2i) -> int:
	# Krytí od zdí: z nejlepšího rohu útočníka čáry do 4 rohů cíle; 1–2 blokované = ½, 3 = ¾, 4 = úplné.
	if a == b:
		return 0
	var best := 5
	var bcs := _corners(b)
	for ac in _corners(a):
		var blocked := 0
		for bc in bcs:
			if line_blocked(ac, bc, MapData.COVER):
				blocked += 1
		best = mini(best, blocked)
		if best == 0:
			break
	if best >= 4:
		return 3
	if best == 3:
		return 2
	if best >= 1:
		return 1
	return 0


func cover(a: Vector2i, b: Vector2i, creature_cells: Dictionary = {}) -> int:
	# 0 = žádné, 1 = poloviční (+2), 2 = tříčtvrtinové (+5), 3 = úplné (nelze zacílit).
	# Tvorové mezi útočníkem a cílem dávají poloviční krytí.
	var result := wall_cover(a, b)
	if result < 1 and not creature_cells.is_empty():
		if _crosses_cells(center(a), center(b), creature_cells):
			result = 1
	return result


static func cover_bonus(level: int) -> int:
	match level:
		1:
			return 2
		2:
			return 5
	return 0


# --- Plošné oblasti -------------------------------------------------------------------------------

func area_cells(shape: String, size_ft: int, origin_cell: Vector2i, aim_cell: Vector2i, from_self: bool, width_ft: int = 5) -> Array:
	# Políčko patří do oblasti, když jeho střed leží v tvaru A čára z počátku oblasti do středu políčka
	# neprotne úsečku, která dává krytí (zdi zastaví Burning Hands i Thunderwave).
	var out: Array = []
	var L := size_ft / 5.0
	var src := center(aim_cell if not from_self else origin_cell)
	match shape:
		"sphere", "cylinder", "emanation":
			var c := center(aim_cell if not from_self else origin_cell)
			for y in range(int(c.y - L) - 1, int(c.y + L) + 2):
				for x in range(int(c.x - L) - 1, int(c.x + L) + 2):
					var cc := Vector2i(x, y)
					if in_bounds(cc) and center(cc).distance_to(c) <= L + 0.01:
						if not (shape == "emanation" and cc == origin_cell):
							out.append(cc)
		"cube":
			if from_self:
				var dir := _dir8(origin_cell, aim_cell)
				var n := int(round(L))
				var x0: int
				var y0: int
				if dir.x > 0:
					x0 = origin_cell.x + 1
				elif dir.x < 0:
					x0 = origin_cell.x - n
				else:
					x0 = origin_cell.x - int(floor((n - 1) / 2.0))
				if dir.y > 0:
					y0 = origin_cell.y + 1
				elif dir.y < 0:
					y0 = origin_cell.y - n
				else:
					y0 = origin_cell.y - int(floor((n - 1) / 2.0))
				for y in range(y0, y0 + n):
					for x in range(x0, x0 + n):
						if in_bounds(Vector2i(x, y)):
							out.append(Vector2i(x, y))
			else:
				var n2 := int(round(L))
				for y in range(aim_cell.y, aim_cell.y + n2):
					for x in range(aim_cell.x, aim_cell.x + n2):
						if in_bounds(Vector2i(x, y)):
							out.append(Vector2i(x, y))
		"cone", "line":
			var o := center(origin_cell)
			var dvec := center(aim_cell) - o
			if dvec.length() < 0.01:
				dvec = Vector2(1, 0)
			var dir2 := dvec.normalized()
			# Počátek na okraji buňky sesilatele ve směru míření (pro test zdí kousek uvnitř buňky).
			var k := 0.5 / maxf(absf(dir2.x), absf(dir2.y))
			var origin := o + dir2 * k
			src = o + dir2 * (k - 0.02)
			for y in range(origin_cell.y - int(L) - 2, origin_cell.y + int(L) + 3):
				for x in range(origin_cell.x - int(L) - 2, origin_cell.x + int(L) + 3):
					var cc := Vector2i(x, y)
					if not in_bounds(cc) or cc == origin_cell:
						continue
					var rel := center(cc) - origin
					var t := rel.dot(dir2)
					if t <= 0.0 or t > L + 0.01:
						continue
					var perp := absf(rel.x * dir2.y - rel.y * dir2.x)
					if shape == "cone":
						if perp <= t / 2.0 + 0.01:
							out.append(cc)
					else:
						# Sudá šířka (Gust of Wind, 10 stop) je posunutá o půl políčka na jednu stranu.
						var w2 := width_ft / 10.0
						if width_ft <= 5:
							if perp <= 0.5 + 0.01:
								out.append(cc)
						elif absf(rel.x * dir2.y - rel.y * dir2.x - (0.5 if width_ft % 10 == 0 else 0.0)) <= w2 - 0.01:
							out.append(cc)
	var filtered: Array = []
	for cc in out:
		if not is_blocked(cc) and (center(cc).distance_to(src) < 0.01 or not line_blocked(src, center(cc), MapData.COVER)):
			filtered.append(cc)
	return filtered


static func _dir8(from: Vector2i, to: Vector2i) -> Vector2i:
	var d := to - from
	if d == Vector2i.ZERO:
		return Vector2i(1, 0)
	var ax := absf(d.x)
	var ay := absf(d.y)
	if ax > 2.0 * ay:
		return Vector2i(signi(d.x), 0)
	if ay > 2.0 * ax:
		return Vector2i(0, signi(d.y))
	return Vector2i(signi(d.x), signi(d.y))


static func push_dir(from: Vector2i, to: Vector2i) -> Vector2i:
	return _dir8(from, to)


# --- Pohyb (Dijkstra) -------------------------------------------------------------------------------

func _step_free(c: Vector2i, d: Vector2i) -> bool:
	# Krok o 1 políčko (i šikmo): čára střed→střed se nesmí dotknout úsečky blokující pohyb.
	if not in_bounds(c):
		return not touches(center(c), center(c + d), MapData.MOVE)
	var di := DIRS8.find(d)
	if di < 0:
		return false
	var k := idx(c) * 8 + di
	if _steps[k] == 0:
		_steps[k] = 2 if touches(center(c), center(c + d), MapData.MOVE) else 1
	return _steps[k] == 1


func can_step(from: Vector2i, to: Vector2i, n: int = 1) -> bool:
	# Krok tvora n×n: všechna cílová políčka přístupná a krok povolený pro každé jeho políčko.
	var d := to - from
	if absi(d.x) > 1 or absi(d.y) > 1 or d == Vector2i.ZERO:
		return false
	for dy in n:
		for dx in n:
			if is_blocked(Vector2i(to.x + dx, to.y + dy)):
				return false
	for dy in n:
		for dx in n:
			if not _step_free(Vector2i(from.x + dx, from.y + dy), d):
				return false
	return true


func ghost_step(to: Vector2i, n: int) -> bool:
	# Nehmotný tvor (Specter, Wraith) projde zdí i skálou, jen nesmí ven z mapy.
	return in_bounds(to) and in_bounds(Vector2i(to.x + n - 1, to.y + n - 1))


func in_solid(cell: Vector2i, n: int) -> bool:
	for dy in n:
		for dx in n:
			if is_blocked(Vector2i(cell.x + dx, cell.y + dy)):
				return true
	return false


func reachable(start: Vector2i, max_ft: int, n: int, occupancy: Dictionary, crawl: bool, ghost: bool = false) -> Dictionary:
	# occupancy: Vector2i -> "block" (nepřítel), "pass" (lze projít jako obtížný terén, nelze zastavit).
	# Vrací {Vector2i: {"cost": ft, "prev": Vector2i, "stop": bool}} včetně startu.
	var dist := {start: {"cost": 0, "prev": start, "stop": true}}
	var frontier := [[0, start]]
	while frontier.size() > 0:
		var bi := 0
		for i in frontier.size():
			if frontier[i][0] < frontier[bi][0]:
				bi = i
		var cur: Array = frontier[bi]
		frontier.remove_at(bi)
		var cost: int = cur[0]
		var cell: Vector2i = cur[1]
		if cost > int(dist[cell]["cost"]):
			continue
		for d in DIRS8:
			var nxt: Vector2i = cell + d
			var free := can_step(cell, nxt, n)
			if not free and not (ghost and ghost_step(nxt, n)):
				continue
			var occ := ""
			var stop := not ghost or not in_solid(nxt, n)
			for dy in n:
				for dx in n:
					var o: String = occupancy.get(Vector2i(nxt.x + dx, nxt.y + dy), "")
					if o == "block":
						occ = "block"
					elif o == "pass" and occ != "block":
						occ = "pass"
			if occ == "block":
				continue
			if occ == "pass":
				stop = false
			var nc: int = cost + step_cost(nxt, n, occupancy, crawl, not free)
			if nc > max_ft:
				continue
			if not dist.has(nxt) or nc < int(dist[nxt]["cost"]):
				dist[nxt] = {"cost": nc, "prev": cell, "stop": stop}
				frontier.append([nc, nxt])
	return dist


static func path_to(reach: Dictionary, target: Vector2i) -> Array:
	# Cesta ze startu do cíle (bez startovní buňky), nebo [] když cíl není dosažitelný.
	if not reach.has(target):
		return []
	var path: Array = []
	var cur := target
	var guard := 0
	while guard < 10000:
		guard += 1
		var prev: Vector2i = reach[cur]["prev"]
		if prev == cur:
			break
		path.push_front(cur)
		cur = prev
	return path


func step_cost(to: Vector2i, n: int, occupancy: Dictionary, crawl: bool, through_wall: bool = false) -> int:
	var extra := 0
	var diff := through_wall      # skrz zeď jen nehmotný tvor, jako obtížným terénem
	var pass_through := false
	var thick := false
	for dy in n:
		for dx in n:
			var c := Vector2i(to.x + dx, to.y + dy)
			if is_difficult(c):
				diff = true
			if is_overgrown(c):
				thick = true
			if occupancy.get(c, "") == "pass":
				pass_through = true
	if thick:
		extra += 15
	elif diff or pass_through:
		extra += 5
	if crawl:
		extra += 5
	return 5 + extra


static func v2i(a) -> Vector2i:
	if a is Vector2i:
		return a
	return Vector2i(int(a[0]), int(a[1]))


static func arr(v: Vector2i) -> Array:
	return [v.x, v.y]
