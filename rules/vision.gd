# vision.gd – co družina na mapě vidí (zadání map, kap. 6). Režim „manual“: odkryté buňky od DM.
# Režim „dynamic“: polygon viditelnosti z každého tokenu družiny (paprsky k vrcholům úseček ±ε, aktivní množina
# úseček z úhlového průchodu), políčko je vidět, když jeho střed leží v polygonu a je na něm světlo, nebo ho token
# vidí darkvision (LightMap). Výsledky se cachují podle polohy tokenu a geometrie mapy.
class_name Vision
extends RefCounted

const EPS_ANG := 0.0002
const MAX_CACHE := 512

static var _cells_cache: Dictionary = {}    # "geom|x,y" -> PackedByteArray w*h
static var _grid_cache: Dictionary = {}     # klíč geometrie -> TacticalGrid
static var _sight_cache: Dictionary = {}    # mapa|tokeny|mlha|geometrie -> výsledek sight_for (jen ke čtení)
static var stats := {"computed": 0, "cached": 0}


# --- Polygon viditelnosti ---------------------------------------------------------------

static func polygon(g: TacticalGrid, o: Vector2, skipped: Array = []) -> PackedVector2Array:
	# Vrcholy polygonu (v jednotkách políček) seřazené podle úhlu od bodu o. Úsečky blokující výhled + okraj mapy.
	# skipped: sem se přidají úsečky ležící v přímce s okem ([a, b]) – políčka na nich rozhodne test čáry.
	var sa := PackedVector2Array()
	var sb := PackedVector2Array()
	for i in g.seg_a.size():
		if g.seg_flags[i] & MapData.SIGHT:
			sa.append(g.seg_a[i])
			sb.append(g.seg_b[i])
	var corners := [Vector2(0, 0), Vector2(g.w, 0), Vector2(g.w, g.h), Vector2(0, g.h)]
	for k in 4:
		sa.append(corners[k])
		sb.append(corners[(k + 1) % 4])
	var events: Array = []      # [úhel, druh (0 = konec, 1 = začátek), úsečka]
	var active := {}
	for i in sa.size():
		var pa: Vector2 = sa[i]
		var pb: Vector2 = sb[i]
		if TacticalGrid.seg_dist(o, pa, pb) < 1e-6:
			continue    # úsečka prochází přímo okem (např. dveře středem políčka, kde stojí token)
		var a1 := (pa - o).angle()
		var a2 := (pb - o).angle()
		var d := wrapf(a2 - a1, -PI, PI)
		if absf(d) < 1e-9:
			skipped.append([pa, pb])
			continue    # míří přímo na oko – nic nezakrývá
		var s := a1 if d > 0.0 else a2
		var e := a2 if d > 0.0 else a1
		if s > e:
			active[i] = true    # interval přes ±π: aktivní už na začátku průchodu
		events.append([s, 1, i])
		events.append([e, 0, i])
	events.sort()
	var pts := PackedVector2Array()
	var k := 0
	while k < events.size():
		var ang: float = events[k][0]
		var j := k
		while j < events.size() and float(events[j][0]) - ang < 1e-9:
			j += 1
		pts.append(_cast(o, ang - EPS_ANG, active, sa, sb))
		for q in range(k, j):
			if int(events[q][1]) == 1:
				active[int(events[q][2])] = true
			else:
				active.erase(int(events[q][2]))
		pts.append(_cast(o, ang + EPS_ANG, active, sa, sb))
		k = j
	return pts


static func _cast(o: Vector2, ang: float, active: Dictionary, sa: PackedVector2Array, sb: PackedVector2Array) -> Vector2:
	var r := Vector2.from_angle(ang)
	var best := INF
	for i in active:
		var p: Vector2 = sa[i]
		var sv: Vector2 = sb[i] - p
		var den := r.cross(sv)
		if absf(den) < 1e-12:
			continue
		var op := p - o
		var t := op.cross(sv) / den
		var u := op.cross(r) / den
		if t >= 0.0 and u >= -1e-6 and u <= 1.0 + 1e-6 and t < best:
			best = t
	if best == INF:
		best = 0.0
	return o + r * best


static func cells_in(poly: PackedVector2Array, o: Vector2, w: int, h: int, tie: Callable = Callable(), skipped: Array = []) -> PackedByteArray:
	# Políčka (střed) uvnitř hvězdicového polygonu: úhel středu → hrana polygonu (bsearch) → na které straně leží.
	# Nejednoznačné případy (střed přesně ve směru vrcholu zdi – „skok“ polygonu – nebo na zdi mířící na oko)
	# rozhodne tie(c) = stejný test čáry jako pravidla (has_los), aby výhled a zaměřování souhlasily.
	var out := PackedByteArray()
	out.resize(w * h)
	var n := poly.size()
	var oc := Vector2i(floori(o.x), floori(o.y))
	if oc.x >= 0 and oc.y >= 0 and oc.x < w and oc.y < h:
		out[oc.y * w + oc.x] = 1
	if n < 3:
		return out
	var angs := PackedFloat64Array()
	angs.resize(n)
	var minp := Vector2(INF, INF)
	var maxp := Vector2(-INF, -INF)
	for i in n:
		angs[i] = (poly[i] - o).angle()
		minp = minp.min(poly[i])
		maxp = maxp.max(poly[i])
	var y0 := maxi(0, floori(minp.y - 0.5))
	var y1 := mini(h - 1, ceili(maxp.y))
	var x0 := maxi(0, floori(minp.x - 0.5))
	var x1 := mini(w - 1, ceili(maxp.x))
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var c := Vector2(x + 0.5, y + 0.5)
			var v := c - o
			if v.length_squared() < 1e-12:
				continue
			var va := v.angle()
			var k := angs.bsearch(va)
			var ka := (k - 1 + n) % n
			var pa: Vector2 = poly[ka]
			var pb: Vector2 = poly[k % n]
			var e := pb - pa
			if tie.is_valid():
				var span := wrapf(angs[k % n] - angs[ka], 0.0, TAU)
				var amb := span <= EPS_ANG * 2.5 or absf(e.cross(c - pa)) < 1e-6 * maxf(e.length(), 1e-6)
				if not amb:
					for sk in skipped:
						# střed ve směru zdi mířící na oko (za ní nebo na ní)
						if absf(wrapf(va - (sk[0] - o).angle(), -PI, PI)) < 1e-7:
							amb = true
							break
				if amb:
					if bool(tie.call(c)):
						out[y * w + x] = 1
					continue
			# Střed je uvnitř, když leží na stejné straně hrany jako oko (nebo přímo na ní).
			var side_c := e.cross(c - pa)
			var side_o := e.cross(o - pa)
			if side_c * side_o >= -1e-9:
				out[y * w + x] = 1
	return out


# --- Políčka viditelná z tokenů (s cache) ----------------------------------------------

static func geom_key(g: TacticalGrid) -> String:
	return g.geom_key


static func visible_from(g: TacticalGrid, cell: Vector2i, n: int = 1) -> PackedByteArray:
	# Políčka viditelná ze středu tokenu (velký tvor: ze středu jeho čtverce).
	var key := "%s|%d,%d,%d" % [g.geom_key, cell.x, cell.y, n]
	if _cells_cache.has(key):
		stats["cached"] += 1
		return _cells_cache[key]
	stats["computed"] += 1
	var o := Vector2(cell) + Vector2(n, n) * 0.5
	var skipped: Array = []
	var poly := polygon(g, o, skipped)
	var cells := cells_in(poly, o, g.w, g.h, func(c: Vector2) -> bool: return not g.line_blocked(o, c, MapData.SIGHT), skipped)
	if _cells_cache.size() >= MAX_CACHE:
		_cells_cache.clear()
	_cells_cache[key] = cells
	return cells


static func grid_for(gd: Dictionary) -> TacticalGrid:
	# TacticalGrid z dat mřížky; stavba (prostorový index) se cachuje podle obsahu.
	var key := "%d|%d|%d|%d|%s" % [hash(gd.get("walls", [])), hash(gd.get("regions", {})), int(gd.get("w", 0)), int(gd.get("h", 0)),
		str(hash(gd.get("fog", {})))]
	if _grid_cache.has(key):
		return _grid_cache[key]
	var g := TacticalGrid.from_data(gd)
	if _grid_cache.size() > 16:
		_grid_cache.clear()
	_grid_cache[key] = g
	return g


static func clear_cache() -> void:
	_cells_cache.clear()
	_grid_cache.clear()
	_sight_cache.clear()
	LightMap._cache.clear()


static func party_viewers(s: Dictionary, map_id: String, user_id: String, cd: Dictionary) -> Array:
	# [[buňka, velikost, darkvision ft], …] – tokeny družiny na mapě (souboj na mapě má přednost před průzkumem).
	# Nastavení kampaně „Každý vidí jen očima svých postav“: hráč jen svými postavami (DM vždy celou družinou).
	var own_only := bool(s.get("settings", {}).get("vision_own_only", false)) and user_id != ""
	var out: Array = []
	if not cd.is_empty() and str(cd.get("map_id", "")) == map_id and str(cd.get("status", "active")) != "ended":
		for cid in cd.get("creatures", {}):
			var c: Dictionary = cd["creatures"][cid]
			if str(c.get("side", "")) != "party" or Creature.is_dead(c):
				continue
			if own_only and str(c.get("controller", "")) != user_id and str(c.get("owner_user_id", "")) != user_id:
				continue
			out.append([Creature.pos(c), Creature.size_cells(c), maxi(Creature.darkvision(c), int(c.get("blindsight", 0))),
				Creature.has_feature(c, "devils_sight") or int(c.get("truesight", 0)) > 0, int(c.get("blindsight", 0))])
		return out
	var ex: Dictionary = s.get("explore", {})
	if str(ex.get("map_id", "")) != map_id:
		return out
	for tid in ex.get("tokens", {}):
		var t: Dictionary = ex["tokens"][tid]
		if str(t.get("side", "")) != "party":
			continue
		var ch: Dictionary = s.get("characters", {}).get(str(t.get("char_id", "")), {})
		if own_only and str(ch.get("owner_user_id", "")) != user_id:
			continue
		var p: Array = t.get("pos", [0, 0])
		var dv := CharacterBuilder.darkvision_of(ch) if not ch.is_empty() and not t.has("companion") else int(t.get("darkvision", 0))
		out.append([Vector2i(int(p[0]), int(p[1])), Creature.size_cells(t), dv])
	return out


static func light_carriers(s: Dictionary, map_id: String, cd: Dictionary) -> Array:
	# Světla nesená tvory na mapě (souboj má přednost před průzkumem) – viz LightMap.carriers.
	if not cd.is_empty() and str(cd.get("map_id", "")) == map_id and str(cd.get("status", "active")) != "ended":
		return LightMap.carriers(cd.get("creatures", {}).values())
	var ex: Dictionary = s.get("explore", {})
	if str(ex.get("map_id", "")) != map_id:
		return []
	return LightMap.carriers(ex.get("tokens", {}).values().map(func(t): return with_light(s, t)))


static func _obscuring(map_id: String, cd: Dictionary) -> Array:
	# Oblasti kouzel na mapě souboje, přes které není vidět.
	if cd.is_empty() or str(cd.get("map_id", "")) != map_id:
		return []
	return cd.get("zones", {}).values().filter(func(z): return str(z.get("obscure", "")) != "")


static func with_light(s: Dictionary, t: Dictionary) -> Dictionary:
	# Token průzkumu i s neseným světlem: postava ho má na kartě, NPC přímo na tokenu.
	var ch: Dictionary = s.get("characters", {}).get(str(t.get("char_id", "")), {})
	var own := not ch.is_empty() and not t.has("companion")       # společník nenese pochodeň svého pána
	var l := LightMap.carried(str(ch.get("light", "")) if own else str(t.get("light_kind", "")))
	if l.is_empty():
		return t
	var out := t.duplicate()
	out["light"] = l
	return out


static func visible_mask(g: TacticalGrid, viewers: Array, lv: PackedByteArray = PackedByteArray(), zones: Array = []) -> PackedByteArray:
	# Políčka, která vidí aspoň jeden z tokenů. lv = osvětlení (prázdné = všude jasno), zones = oblasti kouzel (mlha, magická tma).
	var out := PackedByteArray()
	out.resize(g.w * g.h)
	for v in viewers:
		var m := visible_from(g, v[0], int(v[1]))
		if not zones.is_empty():
			m = Zones.filter_mask(m, g.w, zones, v[0], int(v[1]), v.size() > 3 and bool(v[3]), int(v[4]) if v.size() > 4 else 0)
		if lv.is_empty():
			for i in m.size():
				if m[i] == 1:
					out[i] = 1
			continue
		var o: Vector2i = v[0]
		var n := int(v[1])
		var dv := int(v[2]) if v.size() > 2 else 0
		for i in m.size():
			if m[i] == 0 or out[i] == 1:
				continue
			if lv[i] > LightMap.DARK:
				out[i] = 1
				continue
			var c := Vector2i(i % g.w, i / g.w)
			if TacticalGrid.rect_gap(o, n, c, 1) * 5 <= dv or (c.x >= o.x and c.y >= o.y and c.x < o.x + n and c.y < o.y + n):
				out[i] = 1
	return out


static func sight_for(s: Dictionary, map_id: String, user_id: String, cd: Dictionary = {}) -> Dictionary:
	# {active, mode, visible: {Vector2i: true}, explored: {Vector2i: true}} – co hráč (user_id) nebo družina vidí.
	# Výsledek se cachuje (stejné tokeny, mlha a geometrie) – volající ho nesmí měnit.
	var fog := Visibility.fog_of(s, map_id)
	var m: Dictionary = s.get("maps", {}).get(map_id, {})
	if m.is_empty():
		return Visibility.sight_of(fog)
	var gd: Dictionary = cd.get("grid", {}) if not cd.is_empty() and str(cd.get("map_id", "")) == map_id else MapData.grid_data(m)
	var lit := not LightMap.is_plain(gd.get("light"))
	var carr := light_carriers(s, map_id, cd) if lit else []
	if str(fog.get("mode", "manual")) != "dynamic":
		var ms := Visibility.sight_of(fog)
		if lit:
			ms["levels"] = LightMap.levels(gd, grid_for(gd), carr)
		return ms
	var viewers := party_viewers(s, map_id, user_id, cd)
	var zones := _obscuring(map_id, cd)
	var key := "%s|%d|%d|%d|%d|%d|%d|%d|%d" % [map_id, hash(viewers), hash(fog), hash(gd.get("walls", [])), hash(gd.get("regions", {})),
		int(gd.get("w", 0)), int(gd.get("h", 0)), hash([gd["light"], carr]) if lit else 0, hash(zones) if zones.size() > 0 else 0]
	if _sight_cache.has(key):
		return _sight_cache[key]
	var sight := Visibility.sight_of(fog)
	var g := grid_for(gd)
	var lv := LightMap.levels(gd, g, carr) if lit else PackedByteArray()
	if lit:
		sight["levels"] = lv
	var mask := visible_mask(g, viewers, lv, zones)
	var vis: Dictionary = sight.get("visible", {}).duplicate()
	var exp: Dictionary = sight.get("explored", {})
	for i in mask.size():
		if mask[i] == 1:
			var c := Vector2i(i % g.w, i / g.w)
			vis[c] = true
			exp[c] = true
	sight["visible"] = vis
	sight["explored"] = exp
	if _sight_cache.size() > 64:
		_sight_cache.clear()
	_sight_cache[key] = sight
	return sight


static func newly_seen(s: Dictionary, map_id: String, cd: Dictionary = {}) -> Array:
	# Políčka, která družina právě vidí a ještě nemá prozkoumaná ([[x, y]…]) – pro událost fog_revealed.
	var fog := Visibility.fog_of(s, map_id)
	if str(fog.get("mode", "manual")) != "dynamic" or not bool(fog.get("enabled", true)):
		return []
	var m: Dictionary = s.get("maps", {}).get(map_id, {})
	if m.is_empty():
		return []
	var viewers := party_viewers(s, map_id, "", cd)
	if viewers.is_empty():
		return []
	var gd: Dictionary = cd.get("grid", {}) if not cd.is_empty() and str(cd.get("map_id", "")) == map_id else MapData.grid_data(m)
	var g := grid_for(gd)
	var mask := visible_mask(g, viewers, LightMap.levels(gd, g, light_carriers(s, map_id, cd)), _obscuring(map_id, cd))
	var known := Visibility.sight_of(fog).get("explored", {}) as Dictionary
	var out: Array = []
	for i in mask.size():
		if mask[i] == 1:
			var c := Vector2i(i % g.w, i / g.w)
			if not known.has(c):
				out.append([c.x, c.y])
	return out
