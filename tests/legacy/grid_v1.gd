# grid_v1.gd – původní mřížka (zdi jako buňky) jen pro srovnávací test převodu map v1 → v2. Nepoužívá se v aplikaci.
# (kopie rules/grid.gd z verze před mapami v2: pohyb, výhled, krytí a plošné oblasti nad buňkami)
#
# Data mřížky (v CombatState.data.grid):
#   {w, h, walls: [0/1 * w*h], difficult: [0/1 * w*h], doors: {id: {cell:[x,y], open, locked, secret}}}

extends RefCounted

const DIRS8 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
const EPS := 0.0005

# Typy podlahy, které jsou obtížným terénem.
const DIFFICULT_TILES := ["rubble", "water", "mud", "brush", "ice"]

var w: int = 1
var h: int = 1
var walls := PackedByteArray()
var difficult := PackedByteArray()
var doors: Dictionary = {}  # id -> {cell, open, locked, secret}
var door_cells: Dictionary = {}  # Vector2i -> id


static func from_data(d: Dictionary) -> RefCounted:
	var g = load("res://tests/legacy/grid_v1.gd").new()
	g.w = int(d.get("w", 1))
	g.h = int(d.get("h", 1))
	g.walls.resize(g.w * g.h)
	g.difficult.resize(g.w * g.h)
	var wl: Array = d.get("walls", [])
	var df: Array = d.get("difficult", [])
	for i in g.w * g.h:
		g.walls[i] = 1 if (i < wl.size() and int(wl[i]) != 0) else 0
		g.difficult[i] = 1 if (i < df.size() and int(df[i]) != 0) else 0
	g.doors = d.get("doors", {}).duplicate(true)
	for id in g.doors:
		var c: Array = g.doors[id].get("cell", [0, 0])
		g.door_cells[Vector2i(int(c[0]), int(c[1]))] = id
	return g


static func data_from_map(m: Dictionary) -> Dictionary:
	# Převod mapy z editoru (kap. 4.6) na data mřížky pro souboj.
	var mw := int(m.get("width", 1))
	var mh := int(m.get("height", 1))
	var layers: Dictionary = m.get("layers", {})
	var floor_l: Array = layers.get("floor", [])
	var walls_l: Array = layers.get("walls", [])
	var wl: Array = []
	var df: Array = []
	for y in mh:
		for x in mw:
			var wall := false
			if y < walls_l.size() and x < walls_l[y].size():
				wall = bool(walls_l[y][x])
			var tile := ""
			if y < floor_l.size() and x < floor_l[y].size():
				tile = str(floor_l[y][x])
			if tile == "" or tile == "void":
				wall = true
			wl.append(1 if wall else 0)
			df.append(1 if DIFFICULT_TILES.has(tile) else 0)
	var doors := {}
	for o in layers.get("objects", []):
		if o.get("kind", "") == "door":
			doors[o["id"]] = {"cell": o.get("cell", [0, 0]), "open": o.get("state", "closed") == "open",
				"locked": bool(o.get("locked", false)), "secret": bool(o.get("secret", false))}
	return {"w": mw, "h": mh, "walls": wl, "difficult": df, "doors": doors}


func to_data() -> Dictionary:
	var wl: Array = []
	var df: Array = []
	for i in w * h:
		wl.append(int(walls[i]))
		df.append(int(difficult[i]))
	return {"w": w, "h": h, "walls": wl, "difficult": df, "doors": doors.duplicate(true)}


# --- Základní dotazy ----------------------------------------------------------

func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h


func idx(c: Vector2i) -> int:
	return c.y * w + c.x


func is_wall(c: Vector2i) -> bool:
	if not in_bounds(c):
		return true
	return walls[idx(c)] != 0


func is_closed_door(c: Vector2i) -> bool:
	if not door_cells.has(c):
		return false
	return not bool(doors[door_cells[c]].get("open", false))


func is_blocked(c: Vector2i) -> bool:
	# Neprůchozí: zeď, okraj mapy nebo zavřené dveře.
	return is_wall(c) or is_closed_door(c)


func is_difficult(c: Vector2i) -> bool:
	return in_bounds(c) and difficult[idx(c)] != 0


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


# --- Výhled a krytí -----------------------------------------------------------

func segment_blocked(p0: Vector2, p1: Vector2, extra_block: Dictionary = {}) -> bool:
	# Úsečka (v souřadnicích buněk, buňka (x,y) = čtverec [x,x+1]×[y,y+1]) je blokovaná, když protne
	# vnitřek zdi / zavřených dveří, nebo projde vrcholem mezi dvěma diagonálními zdmi.
	var minx := int(floor(minf(p0.x, p1.x))) - 1
	var maxx := int(floor(maxf(p0.x, p1.x))) + 1
	var miny := int(floor(minf(p0.y, p1.y))) - 1
	var maxy := int(floor(maxf(p0.y, p1.y))) + 1
	for y in range(miny, maxy + 1):
		for x in range(minx, maxx + 1):
			var c := Vector2i(x, y)
			var blocking := false
			if in_bounds(c):
				blocking = is_blocked(c) or extra_block.has(c)
			if not blocking:
				continue
			if _seg_hits_box(p0, p1, Vector2(x + EPS, y + EPS), Vector2(x + 1 - EPS, y + 1 - EPS)):
				return true
	# Úsečka po hraně mřížky ("šev") mezi dvěma blokujícími buňkami je blokovaná.
	if absf(p0.x - p1.x) < EPS and absf(p0.x - roundf(p0.x)) < EPS:
		var gx := int(roundf(p0.x))
		var y0 := minf(p0.y, p1.y)
		var y1 := maxf(p0.y, p1.y)
		for row in range(int(floor(y0)), int(ceil(y1))):
			if minf(y1, row + 1.0) - maxf(y0, float(row)) > 0.01:
				if _blk(Vector2i(gx - 1, row), extra_block) and _blk(Vector2i(gx, row), extra_block):
					return true
	if absf(p0.y - p1.y) < EPS and absf(p0.y - roundf(p0.y)) < EPS:
		var gy := int(roundf(p0.y))
		var x0 := minf(p0.x, p1.x)
		var x1 := maxf(p0.x, p1.x)
		for col in range(int(floor(x0)), int(ceil(x1))):
			if minf(x1, col + 1.0) - maxf(x0, float(col)) > 0.01:
				if _blk(Vector2i(col, gy - 1), extra_block) and _blk(Vector2i(col, gy), extra_block):
					return true
	# Průchod vrcholem mezi dvěma diagonálními zdmi (analyticky: průsečíky s celými x).
	var d := p1 - p0
	if absf(d.x) > EPS and absf(d.y) > EPS:
		var xa := minf(p0.x, p1.x)
		var xb := maxf(p0.x, p1.x)
		for ix in range(int(ceil(xa + EPS)), int(floor(xb - EPS)) + 1):
			var t := (float(ix) - p0.x) / d.x
			var yv := p0.y + d.y * t
			var iy := int(roundf(yv))
			if absf(yv - iy) > 0.001:
				continue
			var s1: Vector2i
			var s2: Vector2i
			if d.x * d.y > 0:
				s1 = Vector2i(ix, iy - 1)
				s2 = Vector2i(ix - 1, iy)
			else:
				s1 = Vector2i(ix - 1, iy - 1)
				s2 = Vector2i(ix, iy)
			if _blk(s1, extra_block) and _blk(s2, extra_block):
				return true
	return false


func _blk(c: Vector2i, extra_block: Dictionary) -> bool:
	return in_bounds(c) and (is_blocked(c) or extra_block.has(c))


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


static func center(c: Vector2i) -> Vector2:
	return Vector2(c.x + 0.5, c.y + 0.5)


func has_los(a: Vector2i, b: Vector2i) -> bool:
	# Výhled: čára ze středu buňky do středu buňky, blokuje ji zeď a zavřené dveře.
	if a == b:
		return true
	return not segment_blocked(center(a), center(b))


func cover(a: Vector2i, b: Vector2i, creature_cells: Dictionary = {}) -> int:
	# Krytí cíle v buňce b proti útočníkovi v a:
	# 0 = žádné, 1 = poloviční (+2), 2 = tříčtvrtinové (+5), 3 = úplné (nelze zacílit).
	# Z rohu útočníkovy buňky (nejlepšího pro útočníka) vedeme čáry do 4 rohů cíle.
	if a == b:
		return 0
	var best := 5
	var a_corners := [Vector2(a.x, a.y), Vector2(a.x + 1, a.y), Vector2(a.x, a.y + 1), Vector2(a.x + 1, a.y + 1)]
	var b_corners := [Vector2(b.x, b.y), Vector2(b.x + 1, b.y), Vector2(b.x, b.y + 1), Vector2(b.x + 1, b.y + 1)]
	for ac in a_corners:
		var blocked := 0
		for bc in b_corners:
			if segment_blocked(ac, bc):
				blocked += 1
		best = mini(best, blocked)
	var result := 0
	if best >= 4:
		result = 3
	elif best == 3:
		result = 2
	elif best >= 1:
		result = 1
	# Tvorové mezi útočníkem a cílem dávají poloviční krytí.
	if result < 1 and not creature_cells.is_empty():
		if segment_blocked(center(a), center(b), creature_cells):
			result = 1
	return result


static func cover_bonus(level: int) -> int:
	match level:
		1:
			return 2
		2:
			return 5
	return 0


# --- Plošné oblasti -------------------------------------------------------------

func area_cells(shape: String, size_ft: int, origin_cell: Vector2i, aim_cell: Vector2i, from_self: bool) -> Array:
	# Buňka je zasažená, když její střed leží uvnitř tvaru.
	# from_self: kužel/přímka/krychle vychází od sesilatele (origin_cell = buňka sesilatele) směrem k aim_cell.
	var out: Array = []
	var L := size_ft / 5.0
	match shape:
		"sphere", "cylinder", "emanation":
			# Poloměr = size_ft, střed v buňce aim (ve v1 střed buňky).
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
			# Počátek na okraji buňky sesilatele ve směru míření.
			var k := 0.5 / maxf(absf(dir2.x), absf(dir2.y))
			var origin := o + dir2 * k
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
						if perp <= 0.5 + 0.01:
							out.append(cc)
	# Oblast nepřekročí zdi: buňka musí mít z počátku "výhled" (efekt nejde za roh/zeď).
	var filtered: Array = []
	var src := origin_cell if from_self else aim_cell
	for cc in out:
		if not is_blocked(cc) and has_los(src, cc):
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


# --- Pohyb (Dijkstra) -------------------------------------------------------------

func can_step(from: Vector2i, to: Vector2i, n: int) -> bool:
	# Krok o 1 buňku (i diagonálně) pro tvora o velikosti n×n. Diagonála nesmí řezat roh zdi.
	for dy in n:
		for dx in n:
			if is_blocked(Vector2i(to.x + dx, to.y + dy)):
				return false
	var d := to - from
	if d.x != 0 and d.y != 0:
		for dy in n:
			for dx in n:
				if is_blocked(Vector2i(from.x + d.x + dx, from.y + dy)) or is_blocked(Vector2i(from.x + dx, from.y + d.y + dy)):
					return false
	return true


func reachable(start: Vector2i, max_ft: int, n: int, occupancy: Dictionary, crawl: bool) -> Dictionary:
	# occupancy: Vector2i -> "block" (nepřítel), "pass" (lze projít jako obtížný terén, nelze zastavit).
	# Vrací {Vector2i: {"cost": ft, "prev": Vector2i, "stop": bool}} včetně startu.
	var dist := {start: {"cost": 0, "prev": start, "stop": true}}
	var frontier := [[0, start]]
	while frontier.size() > 0:
		# Najdi nejlevnější (mřížka je malá, lineární hledání stačí).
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
			if not can_step(cell, nxt, n):
				continue
			var occ := ""
			var stop := true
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
			var extra := 0
			var diff := false
			for dy in n:
				for dx in n:
					if is_difficult(Vector2i(nxt.x + dx, nxt.y + dy)):
						diff = true
			if diff or occ == "pass":
				extra += 5
			if crawl:
				extra += 5
			var nc: int = cost + 5 + extra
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


func step_cost(to: Vector2i, n: int, occupancy: Dictionary, crawl: bool) -> int:
	var extra := 0
	var diff := false
	var pass_through := false
	for dy in n:
		for dx in n:
			var c := Vector2i(to.x + dx, to.y + dy)
			if is_difficult(c):
				diff = true
			if occupancy.get(c, "") == "pass":
				pass_through = true
	if diff or pass_through:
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
