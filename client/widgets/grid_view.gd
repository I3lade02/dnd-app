# grid_view.gd – mapa souboje kreslená kódem: dlaždice, zdi, dveře, pasti (jen DM), mlha, overlaye (dosah pohybu,
# cesta s cenou, cíle, oblasti kouzel), tokeny (kruh, iniciály, kroužek HP, stavy) a efekty (čísla zranění,
# bliknutí, otřes). Kamera: posun pravým tlačítkem / WASD / šipky, zoom kolečkem.
class_name GridView
extends Control

signal cell_clicked(cell: Vector2i, button: int)
signal cell_hovered(cell: Vector2i)

const CELL := UISkin.CELL

var cs: ClientState
var source: Dictionary = {}          # jiný zdroj než souboj: {grid, map_id, creatures} (průzkum, editor, stůl)
var map_override: Dictionary = {}    # mapa přímo (editor) místo cs.campaign.maps
var as_player := false               # kreslit jako hráč (režim stolu: bez pastí a poloprůhledné mlhy)
var show_dm_fog := true
var extra_draw: Callable             # dodatečné kreslení (editor: oblasti, spawny, výběr)
var cam := Vector2(40, 40)
var zoom := 0.9
var hover := Vector2i(-1, -1)
var selected_cid := ""
# Overlaye (nastavuje obrazovka souboje)
var move_cells: Dictionary = {}       # Vector2i -> cena ft
var path: Array = []                  # [Vector2i]
var path_cost := 0
var path_warn := ""                   # text varování (příležitostný útok)
var target_ids: Array = []            # platné cíle (zvýraznit)
var chosen_ids: Array = []            # vybrané cíle
var area: Array = []                  # [Vector2i]
var range_ft := 0                     # dosah útoku/kouzla od vybraného tvora (kružnice)
var dm_mode_text := ""
# Animace
var vis_pos: Dictionary = {}          # cid -> Vector2 (buňky, float)
var animating: Dictionary = {}        # cid -> počet čekajících přesunů
var floaters: Array = []              # {pos, text, color, t, dur}
var flashes: Dictionary = {}          # cid -> zbývající čas
var shakes: Dictionary = {}           # cid -> zbývající čas
var pending_deaths: Dictionary = {}   # až do přehrání události zůstává token barevný
var cam_shake := 0.0
# Efekty (M12): výpad útočníka, úhyb, umírání, částice, kruhy, střely, záblesk buněk a obrazovky.
var lunges: Dictionary = {}           # cid -> {t, dur, dir (jednotkový vektor)}
var dodges: Dictionary = {}           # cid -> {t, dur, dir}
var dying: Dictionary = {}            # cid -> uplynulý čas animace smrti
var particles: Array = []             # {p (svět px), v, t, dur, color, size, g}
var rings: Array = []                 # {p, t, dur, color, r0, r1}
var bolts: Array = []                 # {a, b, t, dur, color, w}
var cells_fx: Array = []              # {cells, t, dur, color}
var screen_flash := 0.0
const DIE_TIME := 0.6
var _dragging := false
var _drag_from := Vector2.ZERO
var _time := 0.0
var _centered_map := ""
var user_moved := false          # hráč posunul nebo přiblížil mapu – automaticky už necentrovat
var _grime: ImageTexture = null       # nepravidelné ztmavení přes mapu (rozbíjí opakování textur)
var _grime_key := ""


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_CLICK
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # textury povrchů se při oddálení nemihotají
	resized.connect(func():
		if _centered_map == "" and not view().is_empty():
			sync_from_state()
		elif _centered_map != "" and not user_moved:
			center_map())      # změna rozvržení (telefon, panel chatu): mapa zůstane vycentrovaná, dokud s ní hráč nehnul


# --- Souřadnice ------------------------------------------------------------------------

func world_to_screen(p: Vector2) -> Vector2:
	var shake := Vector2.ZERO
	if cam_shake > 0.0:
		shake = Vector2(sin(_time * 70.0), cos(_time * 53.0)) * 6.0 * cam_shake
	return p * zoom + cam + shake


func screen_to_cell(sp: Vector2) -> Vector2i:
	var w := (sp - cam) / zoom
	return Vector2i(floori(w.x / CELL), floori(w.y / CELL))


func cell_center(c: Vector2) -> Vector2:
	return (c + Vector2(0.5, 0.5)) * CELL


func view() -> Dictionary:
	if not source.is_empty():
		return source
	return cs.combat if cs != null else {}


func _cr(cid: String) -> Dictionary:
	return view().get("creatures", {}).get(cid, {})


func _dm() -> bool:
	return cs != null and cs.is_dm() and not as_player


func grid_data() -> Dictionary:
	return view().get("grid", {})


func map_data() -> Dictionary:
	if not map_override.is_empty():
		return map_override
	if cs == null:
		return {}
	return cs.campaign.get("maps", {}).get(str(view().get("map_id", "")), {})


func center_on(cell: Vector2) -> void:
	cam = size / 2.0 - (cell + Vector2(0.5, 0.5)) * CELL * zoom


func center_map() -> void:
	var g := grid_data()
	var w := int(g.get("w", 10))
	var h := int(g.get("h", 10))
	if size.x <= 10:
		return
	zoom = clampf(minf(size.x / (w * CELL + 40.0), size.y / (h * CELL + 40.0)), 0.35, 1.3)
	cam = (size - Vector2(w, h) * CELL * zoom) / 2.0


# --- Stav tokenů ---------------------------------------------------------------------------

func sync_from_state() -> void:
	# Tokeny, které se zrovna neanimují, skočí na pozici ze stavu.
	var crs: Dictionary = view().get("creatures", {})
	for cid in crs:
		if not animating.has(cid):
			var p: Array = crs[cid].get("pos", [0, 0])
			vis_pos[cid] = Vector2(p[0], p[1])
	for cid in vis_pos.keys():
		if not crs.has(cid):
			vis_pos.erase(cid)
	var mid := str(view().get("map_id", ""))
	if mid != _centered_map and size.x > 10:
		_centered_map = mid
		center_map()
	queue_redraw()


func float_text(cid: String, text: String, color: Color, big: bool = false) -> void:
	if Juice.speed() <= 0.0 or not vis_pos.has(cid):
		return
	var p: Vector2 = vis_pos.get(cid, Vector2.ZERO)
	var c := _cr(cid)
	var n := Creature.size_cells(c) if not c.is_empty() else 1
	# Rozestupy v pixelech obrazovky zůstávají čitelné i na oddálené mapě.
	for f in floaters:
		if f["cid"] == cid:
			f["lift"] += 32.0 if big else 24.0
	floaters.append({"pos": (p + Vector2(n / 2.0, 0.1)) * CELL, "text": text, "color": color, "lift": 0.0,
		"t": 0.0, "dur": 1.3, "big": big, "cid": cid, "dx": randf_range(-18.0, 18.0)})
	queue_redraw()


func flash(cid: String) -> void:
	flashes[cid] = 0.25
	shakes[cid] = 0.3
	queue_redraw()


func token_center(cid: String) -> Vector2:
	# Střed tokenu ve světových px (podle vizuální pozice, i během pohybu).
	var c := _cr(cid)
	var n := Creature.size_cells(c) if not c.is_empty() else 1
	var p: Vector2 = vis_pos.get(cid, Vector2.ZERO)
	if not vis_pos.has(cid) and not c.is_empty():
		p = Vector2(c.get("pos", [0, 0])[0], c.get("pos", [0, 0])[1])
	return (p + Vector2(n, n) / 2.0) * CELL


func _dir(from_cid: String, to_cid: String) -> Vector2:
	var d := token_center(to_cid) - token_center(from_cid)
	return d.normalized() if d.length() > 0.01 else Vector2.RIGHT


func lunge(cid: String, toward_cid: String, dur: float = 0.24) -> void:
	lunges[cid] = {"t": 0.0, "dur": dur, "dir": _dir(cid, toward_cid)}
	queue_redraw()


func dodge(cid: String, from_cid: String, dur: float = 0.3) -> void:
	dodges[cid] = {"t": 0.0, "dur": dur, "dir": _dir(from_cid, cid).orthogonal()}
	queue_redraw()


func die_anim(cid: String) -> void:
	dying[cid] = 0.0
	burst(cid, Color(0.6, 0.6, 0.62), 12, 90.0, -40.0)
	queue_redraw()


func burst(cid: String, color: Color, n: int = 14, spd: float = 220.0, gravity: float = 420.0, away_from: String = "") -> void:
	# Jiskry z tokenu (zásah); když je dán útočník, letí převážně od něj.
	var c := token_center(cid)
	var bias := Vector2.ZERO
	if vis_pos.has(away_from) and away_from != cid:
		bias = _dir(away_from, cid) * spd * 0.6
	for i in n:
		var a := randf() * TAU
		var v := Vector2(cos(a), sin(a)) * spd * randf_range(0.4, 1.0) + bias + Vector2(0, -spd * 0.3)
		particles.append({"p": c, "v": v, "t": 0.0, "dur": randf_range(0.35, 0.6), "color": color, "size": randf_range(2.5, 5.0), "g": gravity})
	queue_redraw()


func sparkle(cid: String, color: Color, n: int = 12) -> void:
	if not vis_pos.has(cid):
		return
	# Pomalé stoupající jiskřičky (léčení, posílení).
	var c := token_center(cid)
	for i in n:
		var off := Vector2(randf_range(-0.4, 0.4), randf_range(-0.1, 0.4)) * CELL
		particles.append({"p": c + off, "v": Vector2(randf_range(-12, 12), randf_range(-70, -40)), "t": -randf() * 0.25,
			"dur": randf_range(0.6, 0.9), "color": color, "size": randf_range(2.0, 3.5), "g": 0.0})
	queue_redraw()


func ring(cid: String, color: Color, r1: float = 1.2, dur: float = 0.45) -> void:
	if not vis_pos.has(cid):
		return
	rings.append({"p": token_center(cid), "t": 0.0, "dur": dur, "color": color, "r0": 0.3 * CELL, "r1": r1 * CELL})
	queue_redraw()


func bolt(from_cid: String, to_cid: String, color: Color, dur: float = 0.22, width: float = 3.0, arc: float = 0.0) -> void:
	bolts.append({"a": token_center(from_cid), "b": token_center(to_cid), "t": 0.0, "dur": dur, "color": color, "w": width,
		"bend": _dir(from_cid, to_cid).orthogonal() * arc * CELL})
	queue_redraw()


func area_flash(cells: Array, color: Color, dur: float = 0.5) -> void:
	if cells.is_empty():
		return
	cells_fx.append({"cells": cells, "t": 0.0, "dur": dur, "color": color})
	queue_redraw()


func fx_active() -> bool:
	return not (particles.is_empty() and rings.is_empty() and bolts.is_empty() and cells_fx.is_empty() and lunges.is_empty() \
		and dodges.is_empty() and dying.is_empty() and floaters.is_empty() and flashes.is_empty() and shakes.is_empty()) \
		or screen_flash > 0.0 or cam_shake > 0.0


func clear_fx() -> void:
	for collection in [animating, pending_deaths, particles, rings, bolts, cells_fx, lunges, dodges, dying, floaters, flashes, shakes]:
		collection.clear()
	cam_shake = 0.0
	screen_flash = 0.0
	queue_redraw()


# --- Vstup ---------------------------------------------------------------------------------

func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, 1.1)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, 1.0 / 1.1)
		elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed:
				_dragging = true
				_drag_from = mb.position
			else:
				if _dragging and mb.position.distance_to(_drag_from) < 4 and mb.button_index == MOUSE_BUTTON_RIGHT:
					cell_clicked.emit(screen_to_cell(mb.position), MOUSE_BUTTON_RIGHT)
				_dragging = false
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			grab_focus()
			cell_clicked.emit(screen_to_cell(mb.position), MOUSE_BUTTON_LEFT)
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		if _dragging:
			cam += mm.relative
			user_moved = true
			queue_redraw()
		var c := screen_to_cell(mm.position)
		if c != hover:
			hover = c
			cell_hovered.emit(c)
			queue_redraw()
	elif ev is InputEventMagnifyGesture:
		_zoom_at(get_local_mouse_position(), (ev as InputEventMagnifyGesture).factor)
	elif ev is InputEventPanGesture:
		cam -= (ev as InputEventPanGesture).delta * 12.0
		user_moved = true
		queue_redraw()


func _zoom_at(p: Vector2, f: float) -> void:
	var old := zoom
	zoom = clampf(zoom * f, 0.3, 2.5)
	user_moved = true
	cam = p - (p - cam) * (zoom / old)
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta * Juice.speed()
	var dirty := false
	if has_focus() or get_global_rect().has_point(get_global_mouse_position()):
		var v := Vector2.ZERO
		var focus_owner := get_viewport().gui_get_focus_owner()
		if not (focus_owner is LineEdit or focus_owner is TextEdit or focus_owner is SpinBox):
			if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
				v.y += 1
			if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
				v.y -= 1
			if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
				v.x += 1
			if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
				v.x -= 1
		if v != Vector2.ZERO:
			cam += v * 600.0 * delta
			user_moved = true
			dirty = true
	# Překreslit i poslední snímek po vypršení efektu, posun kamery má reálný čas.
	if fx_active():
		_tick_fx(delta * Juice.speed())
		dirty = true
	if dirty or not animating.is_empty() or (not target_ids.is_empty() and Juice.speed() > 0.0):
		queue_redraw()


func _tick_fx(delta: float) -> void:
	for f in floaters:
		f["t"] += delta
	floaters = floaters.filter(func(f): return f["t"] < f["dur"])
	for k in flashes.keys():
		flashes[k] -= delta
		if flashes[k] <= 0:
			flashes.erase(k)
	for k in shakes.keys():
		shakes[k] -= delta
		if shakes[k] <= 0:
			shakes.erase(k)
	if cam_shake > 0.0:
		cam_shake = maxf(0.0, cam_shake - delta * 2.5)
	for d in [lunges, dodges]:
		for k in d.keys():
			d[k]["t"] += delta
			if d[k]["t"] >= d[k]["dur"]:
				d.erase(k)
	for k in dying.keys():
		dying[k] += delta
		if dying[k] >= DIE_TIME:
			dying.erase(k)
	for p in particles:
		p["t"] += delta
		if p["t"] > 0.0:
			p["v"] = p["v"] * pow(0.97, delta * 60.0) + Vector2(0, p["g"] * delta)
			p["p"] += p["v"] * delta
	particles = particles.filter(func(p): return p["t"] < p["dur"])
	for arr in [rings, bolts, cells_fx]:
		for f in arr:
			f["t"] += delta
	rings = rings.filter(func(f): return f["t"] < f["dur"])
	bolts = bolts.filter(func(f): return f["t"] < f["dur"] + 0.12)
	cells_fx = cells_fx.filter(func(f): return f["t"] < f["dur"])
	screen_flash = maxf(0.0, screen_flash - delta * 3.0)


func _draw_fx(cz: float) -> void:
	for f in cells_fx:
		var k: float = f["t"] / f["dur"]
		var col: Color = f["color"]
		col.a *= 0.55 * (1.0 - k) * minf(1.0, f["t"] * 12.0)
		for c in f["cells"]:
			draw_rect(Rect2(world_to_screen(Vector2(float(c[0]), float(c[1])) * CELL), Vector2(cz, cz)), col)
	for f in rings:
		var k2: float = f["t"] / f["dur"]
		var col2: Color = f["color"]
		col2.a *= 1.0 - k2
		var e := 1.0 - pow(1.0 - k2, 2.0)
		draw_arc(world_to_screen(f["p"]), lerpf(f["r0"], f["r1"], e) * zoom, 0, TAU, 40, col2, maxf(1.0, 5.0 * (1.0 - k2)), true)
	for f in bolts:
		var k3 := clampf(f["t"] / f["dur"], 0.0, 1.0)
		var a := world_to_screen(f["a"])
		var b := world_to_screen(f["b"])
		var kt := maxf(0.0, k3 - 0.35)
		var bend: Vector2 = f["bend"] * zoom
		var head := a.lerp(b, k3) + bend * sin(PI * k3)
		var tail := a.lerp(b, kt) + bend * sin(PI * kt)
		var col3: Color = f["color"]
		if f["t"] > f["dur"]:
			col3.a *= 1.0 - (f["t"] - f["dur"]) / 0.12
		draw_line(tail, head, Color(col3, col3.a * 0.5), f["w"] * 2.2, true)
		draw_line(tail.lerp(head, 0.4), head, col3, f["w"], true)
		draw_circle(head, f["w"] * 1.4, Color(1, 1, 1, col3.a * 0.9))
	for p in particles:
		if p["t"] < 0.0:
			continue
		var k4: float = p["t"] / p["dur"]
		var col4: Color = p["color"]
		col4.a *= 1.0 - k4 * k4
		draw_circle(world_to_screen(p["p"]), maxf(0.8, p["size"] * zoom * (1.0 - k4 * 0.6)), col4)
	if screen_flash > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.3 * screen_flash))


# --- Kreslení ------------------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), UISkin.BG)
	if view().is_empty():
		return
	var g := grid_data()
	var w := int(g.get("w", 0))
	var h := int(g.get("h", 0))
	if w == 0:
		return
	var m := map_data()
	var floor_l: Array = m.get("layers", {}).get("floor", [])
	var walls: Array = g.get("walls", [])
	var diff: Array = g.get("difficult", [])
	var fog_mask: Array = g.get("fog_mask", [])
	var cz := CELL * zoom
	var font := ThemeDB.fallback_font
	# Viditelný výřez
	var c0 := screen_to_cell(Vector2.ZERO)
	var c1 := screen_to_cell(size)
	var x0 := clampi(c0.x - 1, 0, w)
	var x1 := clampi(c1.x + 2, 0, w)
	var y0 := clampi(c0.y - 1, 0, h)
	var y1 := clampi(c1.y + 2, 0, h)
	var textured := false
	for y in range(y0, y1):
		for x in range(x0, x1):
			var i := y * w + x
			var r := Rect2(world_to_screen(Vector2(x, y) * CELL), Vector2(cz, cz))
			var unknown := fog_mask.size() > i and int(fog_mask[i]) == 0
			if unknown:
				draw_rect(r, UISkin.FLOOR["unknown"])
				continue
			var tile := _tile_at(floor_l, x, y)
			if walls.size() > i and int(walls[i]) == 1 and tile != "unknown":
				var wt := UISkin.wall_texture(tile)
				if wt != null:
					_draw_tiled(wt, r, x, y, UISkin.tile_tint("rock" if tile == "rock" else "wall"))
					textured = true
				else:
					draw_rect(r, UISkin.WALL)
					draw_rect(r.grow(-cz * 0.08), UISkin.WALL_EDGE.darkened(0.25), false, maxf(1.0, cz * 0.03))
				continue
			var tex := UISkin.tile_texture(tile)
			if tex != null:
				_draw_tiled(tex, r, x, y, UISkin.tile_tint(tile))
				textured = true
			else:
				var col := UISkin.floor_color(tile)
				if (x + y) % 2 == 0:
					col = col.lightened(0.04)
				draw_rect(r, col)
			if tile == "water":
				# Jemné vlnky přes texturu – voda „žije“.
				for k in 2:
					var yy := r.position.y + r.size.y * (0.35 + k * 0.3) + sin(_time * 2.0 + x + k) * 2.0
					draw_line(Vector2(r.position.x + cz * 0.15, yy), Vector2(r.position.x + cz * 0.85, yy),
						Color(0.7, 0.88, 1.0, 0.16 if tex != null else 0.35), maxf(1.0, cz * 0.03))
			elif tex == null and (tile == "rubble" or (diff.size() > i and int(diff[i]) == 1)):
				# Šrafování obtížného terénu jen bez textury – s texturou je obtížnost vidět na povrchu.
				var step := cz / 4.0
				for k in 4:
					var a := r.position + Vector2(k * step, 0)
					draw_line(a, a + Vector2(step, step * 1.0), Color(0.2, 0.13, 0.07, 0.55), maxf(1.0, cz * 0.03))
				draw_circle(r.position + Vector2(cz * 0.3, cz * 0.65), cz * 0.07, Color(0.3, 0.24, 0.18))
				draw_circle(r.position + Vector2(cz * 0.7, cz * 0.4), cz * 0.05, Color(0.3, 0.24, 0.18))
	if textured:
		_draw_grime(w, h, cz, str(view().get("map_id", m.get("id", ""))))
		_draw_wall_edges(walls, fog_mask, w, h, x0, x1, y0, y1, cz)
	# Mřížka
	var gl := UISkin.GRID_LINE_TEX if textured else UISkin.GRID_LINE
	for x in range(x0, x1 + 1):
		draw_line(world_to_screen(Vector2(x * CELL, y0 * CELL)), world_to_screen(Vector2(x * CELL, y1 * CELL)), gl, 1.0)
	for y in range(y0, y1 + 1):
		draw_line(world_to_screen(Vector2(x0 * CELL, y * CELL)), world_to_screen(Vector2(x1 * CELL, y * CELL)), gl, 1.0)
	# Dveře
	for did in g.get("doors", {}):
		var d: Dictionary = g["doors"][did]
		var dc: Array = d.get("cell", [0, 0])
		var r2 := Rect2(world_to_screen(Vector2(dc[0], dc[1]) * CELL), Vector2(cz, cz))
		var opened := bool(d.get("open", false))
		var wood := UISkin.tile_texture("wood")
		if wood == null:
			if opened:
				draw_rect(r2.grow(-cz * 0.1), UISkin.DOOR, false, maxf(2.0, cz * 0.06))
			else:
				draw_rect(r2.grow(-cz * 0.12), UISkin.DOOR)
				draw_rect(r2.grow(-cz * 0.12), UISkin.DOOR.darkened(0.4), false, 2.0)
				if bool(d.get("locked", false)):
					draw_circle(r2.get_center(), cz * 0.1, Color(0.85, 0.75, 0.3))
		else:
			# Zdi vlevo/vpravo = dveře leží vodorovně přes průchod, jinak svisle.
			var dx := int(dc[0])
			var dy := int(dc[1])
			var across := _wall_at(walls, fog_mask, w, h, dx - 1, dy) == 1 or _wall_at(walls, fog_mask, w, h, dx + 1, dy) == 1
			_draw_door(r2, cz, wood, across, opened, bool(d.get("locked", false)))
		if bool(d.get("secret", false)) and _dm():
			_dashed_rect(r2.grow(-cz * 0.05), Color(0.9, 0.9, 0.5, 0.9))
	# Dekorace (neblokují pohyb)
	for o in m.get("layers", {}).get("objects", []):
		if str(o.get("kind", "")) == "decor":
			var oc: Array = o.get("cell", [0, 0])
			var ox := int(oc[0])
			var oy := int(oc[1])
			if ox < x0 or ox >= x1 or oy < y0 or oy >= y1:
				continue
			if fog_mask.size() > oy * w + ox and int(fog_mask[oy * w + ox]) == 0:
				continue
			_draw_decor(str(o.get("deco", "")), Rect2(world_to_screen(Vector2(ox, oy) * CELL), Vector2(cz, cz)), bool(o.get("hidden", false)))
	# Pasti a skryté objekty (jen DM – hráči je nedostanou)
	if _dm():
		for o in m.get("layers", {}).get("objects", []):
			if str(o.get("kind", "")) == "trap":
				var tc: Array = o.get("cell", [0, 0])
				var r3 := Rect2(world_to_screen(Vector2(tc[0], tc[1]) * CELL), Vector2(cz, cz)).grow(-cz * 0.25)
				draw_line(r3.position, r3.end, Color(1, 0.25, 0.2, 0.8), 3.0)
				draw_line(Vector2(r3.position.x, r3.end.y), Vector2(r3.end.x, r3.position.y), Color(1, 0.25, 0.2, 0.8), 3.0)
	# Overlaye
	for c in move_cells:
		draw_rect(Rect2(world_to_screen(Vector2(c) * CELL), Vector2(cz, cz)), UISkin.OVERLAY_MOVE)
	for c in area:
		draw_rect(Rect2(world_to_screen(Vector2(c) * CELL), Vector2(cz, cz)), UISkin.OVERLAY_AREA)
	if range_ft > 0 and selected_cid != "" and vis_pos.has(selected_cid):
		var sc := Creature.size_cells(_cr(selected_cid))
		var center := world_to_screen((vis_pos[selected_cid] + Vector2(sc, sc) / 2.0) * CELL)
		var rad := (range_ft / 5.0 + sc / 2.0) * cz
		draw_arc(center, rad, 0, TAU, 96, UISkin.OVERLAY_RANGE, 2.0)
	if path.size() > 0:
		var pts := PackedVector2Array()
		var sel_n := Creature.size_cells(_cr(selected_cid)) if selected_cid != "" else 1
		if selected_cid != "" and vis_pos.has(selected_cid):
			pts.append(world_to_screen((vis_pos[selected_cid] + Vector2(sel_n, sel_n) / 2.0) * CELL))
		for p in path:
			pts.append(world_to_screen((Vector2(p) + Vector2(sel_n, sel_n) / 2.0) * CELL))
		if pts.size() >= 2:
			draw_polyline(pts, UISkin.OVERLAY_PATH, maxf(2.0, cz * 0.06), true)
		var last: Vector2 = pts[pts.size() - 1]
		draw_circle(last, cz * 0.12, UISkin.OVERLAY_PATH)
		var label := "%d ft" % path_cost
		if path_warn != "":
			label += "  ! " + path_warn
		_text(last + Vector2(cz * 0.2, -cz * 0.25), label, 15, Color.WHITE if path_warn == "" else Color(1, 0.6, 0.4), true)
	# Hover
	if hover.x >= 0 and hover.y >= 0 and hover.x < w and hover.y < h:
		draw_rect(Rect2(world_to_screen(Vector2(hover) * CELL), Vector2(cz, cz)), Color(1, 1, 1, 0.5), false, 1.5)
	# Tokeny (mrtví pod živými)
	var crs: Dictionary = view().get("creatures", {})
	var ids: Array = crs.keys()
	ids.sort_custom(func(a, b): return int(Creature.is_dead(crs[a])) > int(Creature.is_dead(crs[b])))
	for cid in ids:
		_draw_token(crs[cid], font, cz)
	# Mlha pro DM (poloprůhledně) – hráči mají neznámé buňky už černé.
	if _dm() and show_dm_fog:
		var fog: Dictionary = cs.campaign.get("fog", {}).get(str(view().get("map_id", "")), m.get("fog", {}))
		if bool(fog.get("enabled", false)):
			var rev := {}
			for c2 in fog.get("revealed", []):
				rev[Vector2i(int(c2[0]), int(c2[1]))] = true
			for y in range(y0, y1):
				for x in range(x0, x1):
					if not rev.has(Vector2i(x, y)):
						draw_rect(Rect2(world_to_screen(Vector2(x, y) * CELL), Vector2(cz, cz)), Color(0, 0, 0, 0.45))
	_draw_fx(cz)
	# Plovoucí texty: vyskočí (zvětšení a doskočení), stoupají se zpomalením, mírně se stáčí do strany, pak zmizí.
	for f in floaters:
		var k: float = f["t"] / f["dur"]
		var rise := 1.0 - pow(1.0 - k, 2.5)
		var pos := world_to_screen(f["pos"]) + Vector2(f["dx"] * rise, -55.0 * rise - 10 - f["lift"])
		var col: Color = f["color"]
		col.a = 1.0 - maxf(0.0, (k - 0.65) / 0.35)
		var pop := 1.0 + 0.6 * exp(-f["t"] * 14.0) * cos(f["t"] * 22.0) if f["t"] < 0.4 else 1.0
		var base := 30 if f["big"] else 22
		_text(pos, f["text"], int(base * maxf(0.6, pop)), col, true, true)
	if extra_draw.is_valid():
		extra_draw.call(self)
	if dm_mode_text != "":
		_text(Vector2(12, size.y - 16), dm_mode_text, 16, UISkin.ACCENT, true)


func _tile_at(floor_l: Array, x: int, y: int) -> String:
	if y < floor_l.size() and x < floor_l[y].size():
		return str(floor_l[y][x])
	return "stone"


func _draw_tiled(tex: Texture2D, r: Rect2, x: int, y: int, tint: Color) -> void:
	# Políčko kreslí výseč textury podle své polohy – sousední políčka na sebe plynule navazují.
	var span := UISkin.TILE_SPAN
	var px := tex.get_width() / float(span)
	draw_texture_rect_region(tex, r, Rect2((x % span) * px, (y % span) * px, px, px), tint)


func _draw_door(r: Rect2, cz: float, wood: Texture2D, across: bool, opened: bool, locked: bool) -> void:
	# Dřevěné křídlo osazené ve zdi (s kováním); otevřené je vyklopené o 90° podél pantu.
	var thick := cz * 0.24
	var length := cz * 1.02
	var c := r.get_center()
	var rot := 0.0 if across else PI / 2.0
	if opened:
		# Pant v levém/horním rohu průchodu, křídlo kolmo do místnosti.
		c = r.position + (Vector2(thick * 0.5, cz * 0.5) if across else Vector2(cz * 0.5, thick * 0.5))
		rot += PI / 2.0
		length = cz * 0.92
	draw_set_transform(c, rot, Vector2.ONE)
	var slab := Rect2(Vector2(-length / 2.0, -thick / 2.0), Vector2(length, thick))
	draw_rect(Rect2(slab.position + Vector2(2, 3), slab.size), Color(0, 0, 0, 0.45))
	var tw := float(wood.get_width())
	draw_texture_rect_region(wood, slab, Rect2(0, 0, tw * 0.5, tw * 0.5 * thick / length), Color(0.95, 0.85, 0.75))
	draw_rect(slab, Color(0.16, 0.09, 0.04), false, maxf(1.5, cz * 0.03))
	var band := Color(0.12, 0.12, 0.13, 0.9)
	for f in [0.22, 0.78]:
		var bx: float = slab.position.x + length * float(f)
		draw_line(Vector2(bx, slab.position.y), Vector2(bx, slab.end.y), band, maxf(2.0, cz * 0.05))
	if locked and not opened:
		draw_circle(Vector2.ZERO, cz * 0.085, Color(0.2, 0.17, 0.1))
		draw_circle(Vector2.ZERO, cz * 0.065, Color(0.86, 0.72, 0.3))
		draw_rect(Rect2(Vector2(-cz * 0.012, -cz * 0.01), Vector2(cz * 0.024, cz * 0.045)), Color(0.15, 0.12, 0.08))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _wall_at(walls: Array, fog_mask: Array, w: int, h: int, x: int, y: int) -> int:
	# 1 = zeď, 0 = známá podlaha, -1 = mimo mapu nebo neznámé (mlha hráče).
	if x < 0 or y < 0 or x >= w or y >= h:
		return -1
	var i := y * w + x
	if fog_mask.size() > i and int(fog_mask[i]) == 0:
		return -1
	return 1 if walls.size() > i and int(walls[i]) == 1 else 0


func _draw_wall_edges(walls: Array, fog_mask: Array, w: int, h: int, x0: int, x1: int, y0: int, y1: int, cz: float) -> void:
	# Zdi dostanou „výšku“: stín padající na sousední podlahu a světlou hranu horní plochy.
	var depth := cz * 0.3
	var clear := Color(UISkin.WALL_SHADOW, 0.0)
	# Pro každý směr (nahoru, vpravo, dolů, vlevo): soused a rohy sdílené hrany v jednotkách políčka.
	var dirs := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	var edge_a := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	var edge_b := [Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(0, 0)]
	for y in range(y0, y1):
		for x in range(x0, x1):
			if _wall_at(walls, fog_mask, w, h, x, y) != 0:
				continue
			var o := world_to_screen(Vector2(x, y) * CELL)
			for k in 4:
				var d: Vector2i = dirs[k]
				if _wall_at(walls, fog_mask, w, h, x + d.x, y + d.y) != 1:
					continue
				var a: Vector2 = o + edge_a[k] * cz
				var b: Vector2 = o + edge_b[k] * cz
				var inward := Vector2(-d.x, -d.y) * depth
				draw_polygon(PackedVector2Array([a, b, b + inward, a + inward]),
					PackedColorArray([UISkin.WALL_SHADOW, UISkin.WALL_SHADOW, clear, clear]))
				# Hrana zdi: tmavá linka na rozhraní a světlý okraj na horní ploše zdi.
				draw_line(a, b, Color(0, 0, 0, 0.55), maxf(1.5, cz * 0.035))
				var lip := Vector2(d.x, d.y) * maxf(1.5, cz * 0.035)
				draw_line(a + lip, b + lip, UISkin.WALL_RIM, maxf(1.0, cz * 0.03))


func _draw_grime(w: int, h: int, cz: float, map_id: String) -> void:
	# Nepravidelné ztmavení (šum) přes celou mapu, plynule rozmazané – textury se pak neopakují tak nápadně.
	var key := "%s:%d:%d" % [map_id, w, h]
	if key != _grime_key or _grime == null:
		_grime_key = key
		var px := 4
		var img := Image.create(w * px, h * px, false, Image.FORMAT_RGBA8)
		var noise := FastNoiseLite.new()
		noise.seed = abs(hash(map_id)) % 100000
		noise.frequency = 0.045
		noise.fractal_octaves = 3
		for yy in h * px:
			for xx in w * px:
				var n := (noise.get_noise_2d(xx, yy) + 1.0) * 0.5
				img.set_pixel(xx, yy, Color(0, 0, 0, clampf(pow(n, 1.6) * UISkin.GRIME * 1.6, 0.0, UISkin.GRIME)))
		_grime = ImageTexture.create_from_image(img)
	draw_texture_rect(_grime, Rect2(world_to_screen(Vector2.ZERO), Vector2(w, h) * cz), false)


func _draw_token(c: Dictionary, font: Font, cz: float) -> void:
	var cid := str(c.get("id", ""))
	var n := Creature.size_cells(c)
	var p: Vector2 = vis_pos.get(cid, Vector2(c.get("pos", [0, 0])[0], c.get("pos", [0, 0])[1]))
	var center := world_to_screen((p + Vector2(n, n) / 2.0) * CELL)
	if shakes.has(cid):
		var sk := clampf(shakes[cid] / 0.3, 0.0, 1.0)
		center += Vector2(sin(_time * 80.0) * 7.0, cos(_time * 63.0) * 2.0) * sk
	if lunges.has(cid):
		var lk: float = lunges[cid]["t"] / lunges[cid]["dur"]
		# Krátké nadechnutí dozadu, pak prudký výpad a návrat.
		var amt := -0.08 * sin(lk * PI * 3.0) if lk < 0.33 else sin((lk - 0.33) / 0.67 * PI) * 0.42
		center += (lunges[cid]["dir"] as Vector2) * amt * cz
	if dodges.has(cid):
		var dk2: float = dodges[cid]["t"] / dodges[cid]["dur"]
		center += (dodges[cid]["dir"] as Vector2) * sin(dk2 * PI) * 0.28 * cz
	var dead := Creature.is_dead(c) and not pending_deaths.has(cid)
	var die_k := 1.0 if dead else 0.0
	if dying.has(cid):
		die_k = clampf(dying[cid] / DIE_TIME, 0.0, 1.0)
		dead = true
	var rad := n * cz * 0.4 * lerpf(1.0, 0.78, die_k)
	var col := UISkin.token_color(c)
	if dead:
		col = col.lerp(Color(0.35, 0.35, 0.37), die_k)
	if flashes.has(cid):
		var fk := clampf(flashes[cid] / 0.25, 0, 1)
		col = col.lerp(Color.WHITE, fk)
		rad *= 1.0 + 0.1 * fk
	var hidden := bool(c.get("hidden", false))
	if hidden:
		col.a = 0.45
	if Conditions.has(c, "invisible"):
		col.a = minf(col.a, 0.6)
	# Stín, okraj v barvě strany a portrét (chybí-li obrázek, jen barevné kolečko s iniciálami)
	var ptex := UISkin.portrait_texture(str(c.get("portrait", "")))
	draw_circle(center + Vector2(2, 3), rad, Color(0, 0, 0, 0.35))
	draw_circle(center, rad, col)
	if ptex != null:
		var pm := Color.WHITE.lerp(Color(0.36, 0.36, 0.4), die_k if dead else 0.0)
		pm.a = col.a
		UISkin.draw_portrait_circle(self, ptex, center, rad * 0.84, pm)
		if flashes.has(cid):
			draw_circle(center, rad * 0.84, Color(1, 1, 1, 0.8 * clampf(flashes[cid] / 0.25, 0, 1)))
	# Kroužek HP
	if not dead:
		var frac := -1.0
		var ring_col := Color(0.4, 0.4, 0.4)
		if c.has("hp") and c.has("hp_max"):
			frac = clampf(float(c["hp"]) / maxf(1.0, float(c["hp_max"])), 0.0, 1.0)
			ring_col = UISkin.hp_color(frac)
		elif c.has("hp_status"):
			ring_col = UISkin.HP_STATUS_COLORS.get(str(c["hp_status"]), ring_col)
			frac = 1.0
		draw_arc(center, rad + 3.0, 0, TAU, 48, Color(0, 0, 0, 0.6), 5.0)
		if frac > 0.0:
			draw_arc(center, rad + 3.0, -PI / 2, -PI / 2 + TAU * frac, 48, ring_col, 4.0)
	# Aktivní / vybraný / cíl
	if cs != null and cid == cs.current_id():
		draw_arc(center, rad + 8.0, 0, TAU, 48, UISkin.ACCENT, 3.0)
	if cid == selected_cid:
		draw_arc(center, rad + 12.0, 0, TAU, 48, Color(1, 1, 1, 0.85), 2.0)
	if target_ids.has(cid):
		var pulse := 0.6 + 0.4 * sin(_time * 6.0) if Juice.speed() > 0.0 else 1.0
		var hostile := Creature.is_hostile(_cr(selected_cid), c) if selected_cid != "" else true
		var tcol := Color(1, 0.3, 0.25, pulse) if hostile else Color(1, 0.85, 0.35, pulse)
		draw_arc(center, rad + 8.0, 0, TAU, 48, tcol, 3.0)
	if chosen_ids.has(cid):
		draw_arc(center, rad + 13.0, 0, TAU, 48, Color(1, 0.5, 0.2), 3.0)
		var cnt := chosen_ids.count(cid)
		if cnt > 1:
			_text(center + Vector2(rad, -rad), "×%d" % cnt, 16, Color(1, 0.7, 0.3), true)
	if hidden:
		_text(center + Vector2(-rad, -rad - 4), "skrytý", 12, Color(0.9, 0.9, 0.6), true)
	# Iniciály (bez portrétu), s portrétem jen číslo u „Goblin 2“ – ať jdou stejná monstra rozlišit
	if ptex == null:
		var fs := int(clampf(rad * 0.75, 9, 40))
		var txt := UISkin.initials(str(c.get("name", "?")))
		var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		draw_string(font, center + Vector2(-tw.x / 2.0, fs * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.95 if not dead else 0.5))
	else:
		var words := str(c.get("name", "")).strip_edges().split(" ", false)
		if words.size() >= 2 and words[words.size() - 1].is_valid_int():
			var num := words[words.size() - 1]
			var br := clampf(rad * 0.34, 7.0, 16.0)
			var bc := center + Vector2(rad * 0.72, rad * 0.72)
			draw_circle(bc, br, Color(0.07, 0.07, 0.09, 0.92 * col.a))
			draw_arc(bc, br, 0, TAU, 24, Color(col, col.a), 1.5, true)
			var bfs := int(br * 1.25)
			var bw := font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs).x
			draw_string(font, bc + Vector2(-bw / 2.0, bfs * 0.36), num, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs, Color(1, 1, 1, col.a))
	if dead:
		var xa := 0.7 * die_k
		draw_line(center + Vector2(-rad * 0.6, -rad * 0.6), center + Vector2(rad * 0.6, rad * 0.6), Color(0.1, 0.1, 0.1, xa), 3.0)
		draw_line(center + Vector2(-rad * 0.6, rad * 0.6), center + Vector2(rad * 0.6, -rad * 0.6), Color(0.1, 0.1, 0.1, xa), 3.0)
		return
	# Stavy pod tokenem
	var conds: Array = c.get("conditions", [])
	var icons: Array = []
	for e in conds:
		icons.append(str(Conditions.INFO.get(str(e.get("id", "")), {}).get("icon", "?")))
	if not c.get("concentration", {}).is_empty():
		icons.append("C")
	if icons.size() > 0:
		var s := " ".join(icons)
		var fs2 := int(clampf(cz * 0.2, 9, 16))
		var sw := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2)
		var bp := center + Vector2(-sw.x / 2.0 - 3, rad + 4)
		draw_rect(Rect2(bp, Vector2(sw.x + 6, fs2 + 4)), Color(0, 0, 0, 0.7))
		draw_string(font, bp + Vector2(3, fs2), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, Color(1, 0.85, 0.5))


func _draw_decor(kind: String, r: Rect2, hidden: bool) -> void:
	var c := r.get_center()
	var s := r.size.x
	var a := 0.5 if hidden else 1.0
	var wood := Color(0.55, 0.38, 0.2, a)
	var dark := Color(0.2, 0.13, 0.07, a)
	var lw := maxf(1.0, s * 0.04)
	match kind:
		"table":
			var t := Rect2(r.position + Vector2(s * 0.12, s * 0.25), Vector2(s * 0.76, s * 0.5))
			draw_rect(t, wood)
			draw_rect(t, dark, false, lw)
		"chest":
			var t2 := Rect2(r.position + Vector2(s * 0.2, s * 0.3), Vector2(s * 0.6, s * 0.42))
			draw_rect(t2, Color(0.45, 0.28, 0.12, a))
			draw_rect(Rect2(t2.position + Vector2(0, t2.size.y * 0.35), Vector2(t2.size.x, s * 0.06)), Color(0.85, 0.7, 0.3, a))
			draw_rect(t2, dark, false, lw)
		"barrel":
			draw_circle(c, s * 0.3, wood)
			draw_arc(c, s * 0.3, 0, TAU, 24, dark, lw)
			draw_arc(c, s * 0.18, 0, TAU, 24, dark, lw)
		"pillar":
			draw_circle(c + Vector2(2, 3), s * 0.33, Color(0, 0, 0, 0.3 * a))
			draw_circle(c, s * 0.33, Color(0.6, 0.6, 0.62, a))
			draw_arc(c, s * 0.33, 0, TAU, 24, Color(0.3, 0.3, 0.33, a), lw)
		"statue":
			var pts := PackedVector2Array([c + Vector2(0, -s * 0.35), c + Vector2(s * 0.3, 0), c + Vector2(0, s * 0.35), c + Vector2(-s * 0.3, 0)])
			draw_colored_polygon(pts, Color(0.7, 0.72, 0.75, a))
			draw_circle(c, s * 0.1, Color(0.45, 0.47, 0.5, a))
		"fire":
			var fl := 0.85 + 0.15 * sin(_time * 9.0 + r.position.x)
			draw_circle(c, s * 0.3 * fl, Color(0.95, 0.45, 0.1, 0.8 * a))
			draw_circle(c, s * 0.16 * fl, Color(1.0, 0.85, 0.3, a))
		"stairs":
			for k in 4:
				var yy := r.position.y + s * (0.2 + k * 0.18)
				draw_line(Vector2(r.position.x + s * 0.15, yy), Vector2(r.end.x - s * 0.15, yy), Color(0.85, 0.82, 0.75, a), lw * 1.5)
		"bed":
			var t3 := Rect2(r.position + Vector2(s * 0.22, s * 0.1), Vector2(s * 0.56, s * 0.8))
			draw_rect(t3, Color(0.55, 0.2, 0.2, a))
			draw_rect(Rect2(t3.position, Vector2(t3.size.x, s * 0.2)), Color(0.9, 0.88, 0.82, a))
		"bones":
			draw_line(c + Vector2(-s * 0.25, -s * 0.15), c + Vector2(s * 0.25, s * 0.15), Color(0.9, 0.88, 0.8, a), lw * 2.0)
			draw_line(c + Vector2(-s * 0.2, s * 0.2), c + Vector2(s * 0.15, -s * 0.2), Color(0.9, 0.88, 0.8, a), lw * 2.0)
			draw_circle(c + Vector2(s * 0.22, -s * 0.22), s * 0.08, Color(0.9, 0.88, 0.8, a))
		_:
			draw_circle(c, s * 0.2, Color(0.7, 0.7, 0.7, a))


func text_at(pos: Vector2, text: String, fs: int, col: Color) -> void:
	_text(pos, text, fs, col, true)


func cell_rect(c: Vector2i) -> Rect2:
	return Rect2(world_to_screen(Vector2(c) * CELL), Vector2(CELL * zoom, CELL * zoom))


func _text(pos: Vector2, text: String, fs: int, col: Color, outline: bool = false, centered: bool = false) -> void:
	var font := ThemeDB.fallback_font
	var p := pos
	if centered:
		p.x -= font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x / 2.0
	if outline:
		draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, col.a * 0.85))
	draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _dashed_rect(r: Rect2, col: Color) -> void:
	var pts := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y), r.position]
	for i in 4:
		draw_dashed_line(pts[i], pts[i + 1], col, 2.0, 6.0)
