# grid_view.gd – mapa (souboj, průzkum, stůl, náhledy editorů): obrázek mapy zarovnaný k mřížce (nebo prázdná
# mapa barvou), terén, mřížka, zdi (DM barevně podle druhu, na prázdné mapě všem), ikony dveří, pasti (jen DM),
# mlha jako textura s měkkými okraji, overlaye (dosah pohybu, cesta s cenou, cíle, oblasti kouzel), tokeny
# a efekty. Kamera: posun pravým/prostředním tlačítkem, mezerníkem + tažením, WASD / šipky, gesty; zoom kolečkem
# nebo gestem na touchpadu.
class_name GridView
extends Control

signal cell_clicked(cell: Vector2i, button: int)
signal cell_hovered(cell: Vector2i)
signal door_clicked(door_id: String, button: int)

const CELL := UISkin.CELL
const MIN_ZOOM := 0.1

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
var touch := TouchNav.new()           # telefon a tablet: posun, přiblížení, klepnutí (editory vypínají)
var comfort_px := 0.0                 # nejmenší políčko při vystředění (telefon); 0 = vždy celá mapa
var focus_cid := ""                   # koho mapa ukáže, když se celá nevejde v rozumné velikosti
var whole_map := false                # hráč si na telefonu přepnul na celou mapu
var steered := false                  # hráč mapu posunul nebo přiblížil (obrazovka souboje nuluje každý tah)
var _cam_goal := Vector2.ZERO
var _cam_moving := false
var _fit_btn: Button = null
var show_grid := true                 # mřížka (hráč si ji může lokálně vypnout)
var show_walls := false               # DM: zdi barevně podle druhu
var player_view := false              # DM: „Pohled hráčů“ – mlha přesně jako u hráčů
var doors_clickable := false          # průzkum / souboj: klik na ikonu dveří = door_clicked
var clip_to_map := true               # obrázek jen pod mřížkou (editor při zarovnání ukáže celý)
var bg_override: Texture2D = null     # editor: nový obrázek před nahráním (zarovnání mřížky)
var _sight_key := ""
var _sight_val: Dictionary = {}
var _light_tex: ImageTexture = null
var _light_key := ""
var _light_lv := PackedByteArray()
static var _glow_tex: GradientTexture2D = null
var _fog_tex: ImageTexture = null
var _fog_key := ""


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_CLICK
	touch.on_tap = _tap
	touch.on_pan = _pan_by
	touch.on_zoom = _zoom_at
	visibility_changed.connect(touch.reset)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # obrázek mapy se při oddálení nemihotá
	var ac := AssetCache.get_shared()
	ac.asset_ready.connect(func(_id): queue_redraw())
	ac.asset_progress.connect(func(_id, _g, _t): queue_redraw())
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
	_cam_moving = false
	zoom = clampf(minf(size.x / (w * CELL + 40.0), size.y / (h * CELL + 40.0)), MIN_ZOOM, 1.3)
	var small := comfort_px > 0.0 and zoom * CELL < comfort_px
	if small and not whole_map and vis_pos.has(focus_cid):
		zoom = comfort_px / CELL
		cam = _cam_for(vis_pos[focus_cid])
	else:
		cam = (size - Vector2(w, h) * CELL * zoom) / 2.0
	_refresh_fit_button(small)
	queue_redraw()


func _cam_for(cell: Vector2) -> Vector2:
	# Kamera na políčko, ale ne dál za okraj mapy, než je nutné.
	var g := grid_data()
	var px := Vector2(int(g.get("w", 10)), int(g.get("h", 10))) * CELL * zoom
	var want := size / 2.0 - (cell + Vector2(0.5, 0.5)) * CELL * zoom
	for i in 2:
		want[i] = (size[i] - px[i]) / 2.0 if px[i] <= size[i] else clampf(want[i], size[i] - px[i] - 20.0, 20.0)
	return want


func focus_on(cid: String) -> void:
	# Plynule přejede na tvora (telefon: kdo je na tahu). Hráčův posun prstem jízdu zruší.
	if not vis_pos.has(cid) or whole_map or touch.busy():
		return
	var p: Array = view().get("creatures", {}).get(cid, {}).get("pos", [vis_pos[cid].x, vis_pos[cid].y])
	_cam_goal = _cam_for(Vector2(p[0], p[1]))      # cíl pohybu, ne kde je token uprostřed animace
	_cam_moving = true


func set_comfort(px: float) -> void:
	if comfort_px == px:
		return
	comfort_px = px
	if _centered_map != "" and not user_moved:
		center_map()


func _refresh_fit_button(needed: bool) -> void:
	# Telefon: přepínač „celá mapa / zblízka“ v rohu mapy.
	if _fit_btn == null:
		if not needed:
			return
		_fit_btn = UITheme.button("Celá mapa", func():
			whole_map = not whole_map
			user_moved = false
			_fit_btn.text = "Zblízka" if whole_map else "Celá mapa"
			center_map(), "Přepnout mezi celou mapou a pohledem zblízka")
		_fit_btn.add_theme_font_size_override("font_size", 14)
		_fit_btn.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 6)
		_fit_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		add_child(_fit_btn)
	_fit_btn.visible = needed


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
	var g := token_place(_cr(cid), cid)
	return Vector2(g.x, g.y) * CELL


func token_place(c: Dictionary, cid: String) -> Vector3:
	# (střed x, střed y, poloměr) v políčkách. Jezdec sedí v pravém horním rohu svého oře a jede s ním i během animace.
	var at: Array = c.get("pos", [0, 0])
	var own: Vector2 = vis_pos.get(cid, Vector2(at[0], at[1]))
	var n := Creature.size_cells(c) if not c.is_empty() else 1
	if c.has("mount") and not _cr(str(c["mount"])).is_empty():
		var p: Vector2 = vis_pos.get(str(c["mount"]), own)
		var k := 1.0 if n > 1 else 0.55
		return Vector3(p.x + n - 0.5 * k, p.y + 0.5 * k, 0.4 * k)
	return Vector3(own.x + n / 2.0, own.y + n / 2.0, n * 0.4)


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

func _tap(at: Vector2) -> void:
	if is_inside_tree():
		grab_focus()
	var c := screen_to_cell(at)
	hover = c
	cell_hovered.emit(c)
	_click(at)
	queue_redraw()


func _pan_by(d: Vector2) -> void:
	cam += d
	user_moved = true
	steered = true
	_cam_moving = false
	queue_redraw()


func _click(at: Vector2) -> void:
	if doors_clickable:
		var did := door_at(at)
		if did != "":
			door_clicked.emit(did, MOUSE_BUTTON_LEFT)
			return
	cell_clicked.emit(screen_to_cell(at), MOUSE_BUTTON_LEFT)


func _gui_input(ev: InputEvent) -> void:
	if touch.handle(ev):
		return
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
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and Input.is_key_pressed(KEY_SPACE):
			_dragging = true
			_drag_from = mb.position
		elif mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and _dragging:
			_dragging = false
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			grab_focus()
			_click(mb.position)
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		if _dragging:
			_pan_by(mm.relative)
		var c := screen_to_cell(mm.position)
		if c != hover:
			hover = c
			cell_hovered.emit(c)
			queue_redraw()
	elif ev is InputEventMagnifyGesture:
		_zoom_at(get_local_mouse_position(), (ev as InputEventMagnifyGesture).factor)
	elif ev is InputEventPanGesture:
		_pan_by(-(ev as InputEventPanGesture).delta * 12.0)


func _zoom_at(p: Vector2, f: float) -> void:
	var old := zoom
	zoom = clampf(zoom * f, MIN_ZOOM, 2.5)
	user_moved = true
	steered = true
	_cam_moving = false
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
			_cam_moving = false
			dirty = true
	if _cam_moving:
		cam = cam.lerp(_cam_goal, 1.0 - exp(-9.0 * delta)) if Juice.speed() > 0.0 else _cam_goal
		if cam.distance_to(_cam_goal) < 0.5:
			cam = _cam_goal
			_cam_moving = false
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
	var cz := CELL * zoom
	var font := ThemeDB.fallback_font
	# Viditelný výřez
	var c0 := screen_to_cell(Vector2.ZERO)
	var c1 := screen_to_cell(size)
	var x0 := clampi(c0.x - 1, 0, w)
	var x1 := clampi(c1.x + 2, 0, w)
	var y0 := clampi(c0.y - 1, 0, h)
	var y1 := clampi(c1.y + 2, 0, h)
	var blank := not (m.get("background") is Dictionary)
	_draw_ground(m, w, h, cz)
	_draw_regions(g, blank, x0, x1, y0, y1, cz)
	_draw_grid_lines(m, w, h, x0, x1, y0, y1, cz)
	if blank:
		_draw_walls_blank(g, cz)
	elif _dm() and show_walls:
		_draw_walls_dm(g, cz)
	# Dekorace (neblokují pohyb)
	var sight := _sight()
	for o in m.get("objects", []):
		if str(o.get("kind", "")) == "decor":
			var oc: Array = o.get("cell", [0, 0])
			var ox := int(oc[0])
			var oy := int(oc[1])
			if ox < x0 or ox >= x1 or oy < y0 or oy >= y1:
				continue
			if _fog_hides(sight, ox, oy, w):
				continue
			_draw_decor(str(o.get("deco", "")), Rect2(world_to_screen(Vector2(ox, oy) * CELL), Vector2(cz, cz)), bool(o.get("hidden", false)))
	# Pasti a skryté objekty (jen DM – hráči je nedostanou)
	if _dm():
		for o in m.get("objects", []):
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
	_draw_zones(cz)
	# Osvětlení a mlha (pod tokeny, ať jsou vlastní postavy vždy čitelné) a ikony dveří nad ní
	_draw_light(g, w, h, cz)
	_draw_fog(sight, w, h)
	_draw_door_icons(g, blank, cz)
	# Tokeny (mrtví pod živými)
	var crs: Dictionary = view().get("creatures", {})
	var ids: Array = crs.keys()
	var layer := func(c: Dictionary) -> int: return 0 if Creature.is_dead(c) else (2 if c.has("mount") else 1)      # mrtví, živí, jezdci nahoře
	ids.sort_custom(func(a, b): return layer.call(crs[a]) < layer.call(crs[b]))
	for cid in ids:
		_draw_token(crs[cid], font, cz)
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


# --- Podklad, terén, mřížka ------------------------------------------------------------

func map_rect_screen(w: int, h: int) -> Rect2:
	return Rect2(world_to_screen(Vector2.ZERO), Vector2(w, h) * CELL * zoom)


func _draw_ground(m: Dictionary, w: int, h: int, _cz: float) -> void:
	# Obrázek mapy (asset) zarovnaný k mřížce: měřítko CELL / cell_px, posun −offset_px. Bez obrázku plná barva.
	var mr := map_rect_screen(w, h)
	var blank_col := Color.html(str(m.get("blank", {}).get("color", MapData.BLANK_COLOR)))
	var bg = m.get("background")
	if not (bg is Dictionary):
		draw_rect(mr, blank_col)
		return
	var tex: Texture2D = bg_override if bg_override != null else AssetCache.get_shared().texture(str(bg.get("asset_id", "")))
	if tex == null:
		draw_rect(mr, blank_col.darkened(0.3))
		var pr := AssetCache.get_shared().progress_of(str(bg.get("asset_id", "")))
		_text(mr.get_center(), "Načítám obrázek mapy… %d %%" % int(pr * 100.0), 18, UISkin.TEXT_DIM, true, true)
		return
	var gr: Dictionary = m.get("grid", {})
	var cpx := maxf(1.0, float(gr.get("cell_px", 64.0)))
	var off := Vector2(float(gr.get("offset_px", [0, 0])[0]), float(gr.get("offset_px", [0, 0])[1]))
	var sc := float(CELL) / cpx
	var tsz := Vector2(tex.get_width(), tex.get_height())
	draw_rect(mr, blank_col.darkened(0.4))
	if not clip_to_map:
		# Editor (zarovnání mřížky): celý obrázek.
		draw_texture_rect(tex, Rect2(world_to_screen(-off * sc), tsz * sc * zoom), false)
		return
	# Jinde jen část obrázku pod mřížkou – okraj mimo mapu by hráčům mohl něco prozradit.
	var src := Rect2(off, Vector2(w, h) * cpx).intersection(Rect2(Vector2.ZERO, tsz))
	if src.size.x <= 0.0 or src.size.y <= 0.0:
		return
	var dst := Rect2(world_to_screen((src.position - off) * sc), src.size * sc * zoom)
	draw_texture_rect_region(tex, dst, src)


func _draw_regions(g: Dictionary, blank: bool, x0: int, x1: int, y0: int, y1: int, cz: float) -> void:
	# Prázdná mapa: terén kreslí kód (nepřístupné tmavě, obtížný šrafy, voda modře). Na obrázku jen DM se „Zdmi“.
	var reg: Dictionary = g.get("regions", {})
	if not blank and not (_dm() and show_walls):
		return
	var lw := maxf(1.0, cz * 0.03)
	for c in reg.get("blocked", []):
		var x := int(c[0])
		var y := int(c[1])
		if x < x0 or x >= x1 or y < y0 or y >= y1:
			continue
		draw_rect(Rect2(world_to_screen(Vector2(x, y) * CELL), Vector2(cz, cz)), Color(0.09, 0.08, 0.07, 0.92 if blank else 0.45))
	for c in reg.get("water", []):
		var r2 := Rect2(world_to_screen(Vector2(int(c[0]), int(c[1])) * CELL), Vector2(cz, cz))
		draw_rect(r2, Color(0.25, 0.45, 0.7, 0.45 if blank else 0.3))
		for k in 2:
			var yy := r2.position.y + r2.size.y * (0.35 + k * 0.3) + sin(_time * 2.0 + float(c[0]) + k) * 2.0
			draw_line(Vector2(r2.position.x + cz * 0.15, yy), Vector2(r2.position.x + cz * 0.85, yy), Color(0.75, 0.9, 1.0, 0.35), lw)
	for c in reg.get("difficult", []):
		var r3 := Rect2(world_to_screen(Vector2(int(c[0]), int(c[1])) * CELL), Vector2(cz, cz))
		var step := cz / 4.0
		for k in 4:
			var a := r3.position + Vector2(k * step, 0)
			draw_line(a, a + Vector2(step, step), Color(0.85, 0.65, 0.35, 0.5), lw)
	if _dm():
		for c in reg.get("hazard", []):
			var r4 := Rect2(world_to_screen(Vector2(int(c[0]), int(c[1])) * CELL), Vector2(cz, cz))
			draw_rect(r4.grow(-cz * 0.08), Color(1.0, 0.3, 0.2, 0.55), false, maxf(1.5, cz * 0.04))
			_text(r4.get_center() + Vector2(0, cz * 0.12), "!", int(clampf(cz * 0.4, 10, 28)), Color(1.0, 0.45, 0.3), true, true)


func _draw_grid_lines(m: Dictionary, _w: int, _h: int, x0: int, x1: int, y0: int, y1: int, _cz: float) -> void:
	var gr: Dictionary = m.get("grid", {})
	if not show_grid or not bool(gr.get("show", true)):
		return
	var col := Color.html(str(gr.get("color", "#000000")))
	col.a = clampf(float(gr.get("opacity", 0.3)), 0.0, 1.0)
	if not (m.get("background") is Dictionary):
		col.a = maxf(col.a, 0.18)
	for x in range(x0, x1 + 1):
		draw_line(world_to_screen(Vector2(x * CELL, y0 * CELL)), world_to_screen(Vector2(x * CELL, y1 * CELL)), col, 1.0)
	for y in range(y0, y1 + 1):
		draw_line(world_to_screen(Vector2(x0 * CELL, y * CELL)), world_to_screen(Vector2(x1 * CELL, y * CELL)), col, 1.0)


# --- Zdi a dveře -----------------------------------------------------------------------

const WALL_COLORS := {"wall": Color("38d6e8"), "door": Color("f39a32"), "secret_door": Color("b77cf2"),
	"window": Color("9fd4ff"), "curtain": Color("7fd67a"), "barrier": Color("a7a7a7")}


func wall_screen(wd: Dictionary) -> Array:
	return [world_to_screen(MapData.pt(wd.get("a", [0, 0])) * CELL), world_to_screen(MapData.pt(wd.get("b", [0, 0])) * CELL)]


func _draw_walls_dm(g: Dictionary, cz: float) -> void:
	# DM s přepínačem „Zdi“: barevně podle druhu (zeď azurová, dveře oranžové, tajné fialové, okno světle modré
	# čárkovaně, závěs zelený čárkovaně, bariéra šedá čárkovaně) a body na koncích.
	var lw := maxf(2.0, cz * 0.06)
	for wd in g.get("walls", []):
		var kind := str(wd.get("kind", "wall"))
		var ab := wall_screen(wd)
		var col: Color = WALL_COLORS.get(kind, Color.WHITE)
		if MapData.is_door(wd) and str(wd.get("state", "closed")) == "open":
			col.a = 0.55
		if kind in ["window", "curtain", "barrier"]:
			draw_dashed_line(ab[0], ab[1], col, lw, maxf(6.0, cz * 0.18))
		else:
			draw_line(ab[0], ab[1], Color(0, 0, 0, 0.55), lw + 2.0, true)
			draw_line(ab[0], ab[1], col, lw, true)
		for p in ab:
			draw_circle(p, maxf(2.5, cz * 0.05), col)


func _draw_walls_blank(g: Dictionary, cz: float) -> void:
	# Prázdná mapa (i pro hráče): zdi tmavé silné čáry, okna a závěsy tenčí; dveře kreslí _draw_door_icons.
	var lw := maxf(3.0, cz * 0.12)
	var dark := Color(0.06, 0.05, 0.05)
	for wd in g.get("walls", []):
		if MapData.is_door(wd):
			continue
		var ab := wall_screen(wd)
		match str(wd.get("kind", "wall")):
			"window":
				draw_line(ab[0], ab[1], dark, lw * 0.5, true)
				draw_line(ab[0], ab[1], Color(0.62, 0.8, 0.95), lw * 0.25, true)
			"curtain":
				draw_dashed_line(ab[0], ab[1], Color(0.55, 0.25, 0.25), lw * 0.5, maxf(5.0, cz * 0.12))
			"barrier":
				draw_dashed_line(ab[0], ab[1], Color(0.7, 0.7, 0.7, 0.8), lw * 0.3, maxf(4.0, cz * 0.1))
			_:
				draw_line(ab[0], ab[1], dark, lw, true)
				draw_circle(ab[0], lw * 0.5, dark)
				draw_circle(ab[1], lw * 0.5, dark)
	if _dm() and show_walls:
		_draw_walls_dm(g, cz)


func door_icon_radius() -> float:
	return maxf(9.0, CELL * zoom * 0.2)


func _draw_door_icons(g: Dictionary, blank: bool, cz: float) -> void:
	# Ikona dveří ve středu úsečky: zavřené = plné křídlo, otevřené = obrys, zamčené = zámek. Hráč vidí jen dveře
	# u prozkoumaných políček (server mu jiné nepošle); tajné vidí jen DM (fialový okraj).
	var r := door_icon_radius()
	for wd in g.get("walls", []):
		if not MapData.is_door(wd):
			continue
		var ab := wall_screen(wd)
		var c: Vector2 = (ab[0] + ab[1]) / 2.0
		var along: Vector2 = (ab[1] - ab[0]).normalized() if ab[0].distance_to(ab[1]) > 0.1 else Vector2.RIGHT
		var st := str(wd.get("state", "closed"))
		var secret := str(wd.get("kind", "")) == "secret_door"
		var col := Color(0.55, 0.36, 0.17)
		if blank:
			# Na prázdné mapě křídlo přes celý průchod (jako na papírové mapě).
			var half: float = ab[0].distance_to(ab[1]) / 2.0
			var nrm := along.orthogonal()
			var t := maxf(3.0, cz * 0.1)
			if st == "open":
				draw_line(ab[0], ab[0] + nrm * half * 1.6, Color(col, 0.9), t * 0.6, true)
			else:
				var poly := PackedVector2Array([ab[0] - nrm * t, ab[1] - nrm * t, ab[1] + nrm * t, ab[0] + nrm * t])
				draw_colored_polygon(poly, col)
				draw_polyline(PackedVector2Array([poly[0], poly[1], poly[2], poly[3], poly[0]]), Color(0.15, 0.08, 0.03), 1.5)
		draw_set_transform(c, along.angle(), Vector2.ONE)
		var box := Rect2(Vector2(-r, -r * 0.62), Vector2(r * 2.0, r * 1.24))
		draw_rect(box.grow(1.5), Color(0, 0, 0, 0.6))
		if st == "open":
			draw_rect(box, Color(0.12, 0.1, 0.08, 0.85))
			draw_rect(box, col.lightened(0.25), false, 2.0)
			draw_line(Vector2(-r * 0.7, 0), Vector2(r * 0.7, 0), col.lightened(0.25), 1.5)
		else:
			draw_rect(box, col)
			draw_line(Vector2(0, -r * 0.62), Vector2(0, r * 0.62), Color(0.2, 0.12, 0.05), 1.5)
			if st == "locked":
				draw_circle(Vector2.ZERO, r * 0.34, Color(0.2, 0.15, 0.08))
				draw_circle(Vector2.ZERO, r * 0.25, Color(0.9, 0.75, 0.3))
		if secret:
			draw_rect(box.grow(3.0), WALL_COLORS["secret_door"], false, 2.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func door_at(sp: Vector2) -> String:
	# Id dveří pod kurzorem (ikona ve středu úsečky) nebo "".
	var best := ""
	var bd := door_icon_radius() * 1.25
	for wd in grid_data().get("walls", []):
		if not MapData.is_door(wd):
			continue
		var ab := wall_screen(wd)
		var d: float = sp.distance_to((ab[0] + ab[1]) / 2.0)
		if d < bd:
			bd = d
			best = str(wd.get("id", ""))
	return best


# --- Mlha -------------------------------------------------------------------------------

func _sight() -> Dictionary:
	# {active, visible: PackedByteArray w*h (1 = vidí teď), explored: PackedByteArray} nebo {active: false}.
	var g := grid_data()
	var w := int(g.get("w", 0))
	var h := int(g.get("h", 0))
	var f = g.get("fog")
	if f is Dictionary:
		# Hráč (a stůl): masky od serveru
		var key := "p|%d|%d|%d|%d" % [w, h, str(f.get("explored", "")).hash(), str(f.get("visible", "")).hash()]
		if key != _sight_key:
			_sight_key = key
			_sight_val = {"active": bool(f.get("active", false)), "visible": CellMask.decode_bits(str(f.get("visible", "")), w, h),
				"explored": CellMask.decode_bits(str(f.get("explored", "")), w, h)}
		return _sight_val
	if cs == null or not cs.is_dm():
		return {"active": false}
	var mid := str(view().get("map_id", ""))
	var key2 := "d|%s|%d|%d|%d" % [mid, cs.seq, w, h]
	if key2 != _sight_key:
		_sight_key = key2
		var cmb: Dictionary = cs.combat if str(cs.combat.get("map_id", "")) == mid else {}
		# Průzkum přichází ve stavu zvlášť (cs.explore) – bez něj by výhled neměl čí oči použít.
		var s: Dictionary = cs.campaign.duplicate(false)
		s["explore"] = cs.explore
		var sg := Vision.sight_for(s, mid, "", cmb)
		var vis := PackedByteArray()
		vis.resize(w * h)
		var exp := PackedByteArray()
		exp.resize(w * h)
		for c in sg.get("visible", {}):
			if c.x >= 0 and c.y >= 0 and c.x < w and c.y < h:
				vis[c.y * w + c.x] = 1
		for c in sg.get("explored", {}):
			if c.x >= 0 and c.y >= 0 and c.x < w and c.y < h:
				exp[c.y * w + c.x] = 1
		_sight_val = {"active": Visibility.fog_active(sg), "visible": vis, "explored": exp}
	return _sight_val


func _draw_zones(cz: float) -> void:
	# Oblasti kouzel: barevná výplň s obrysem (mlha a tma hustší), název u levého horního rohu.
	for z in view().get("zones", {}).values():
		var col := Color.html(str(z.get("color", "#8899aa"))) if Color.html_is_valid(str(z.get("color", ""))) else Color.GRAY
		var a := {"heavy": 0.62, "dark": 0.86}.get(str(z.get("obscure", "")), 0.26) as float
		if _dm() and not player_view:
			a *= 0.6
		var cells := Zones.cell_set(z)
		var tl := Vector2i(1 << 20, 1 << 20)
		for c in cells:
			var r := cell_rect(c)
			draw_rect(r, Color(col, a))
			for d in [[Vector2i(0, -1), r.position, r.position + Vector2(cz, 0)], [Vector2i(0, 1), r.position + Vector2(0, cz), r.end],
					[Vector2i(-1, 0), r.position, r.position + Vector2(0, cz)], [Vector2i(1, 0), r.position + Vector2(cz, 0), r.end]]:
				if not cells.has(c + d[0]):
					draw_line(d[1], d[2], Color(col.lightened(0.35), 0.75), 2.0)
			if c.y < tl.y or (c.y == tl.y and c.x < tl.x):
				tl = c
		if cells.size() > 0:
			_text(cell_rect(tl).position + Vector2(4, 14), str(z.get("name", "")), 13, Color(1, 1, 1, 0.85), true)


func _draw_light(g: Dictionary, w: int, h: int, cz: float) -> void:
	# Šero a tma jako jemný tmavý závoj (1 pixel = políčko, lineární filtr), nad ním teplá záře zdrojů.
	# Hráč: tmavá políčka v dohledu = vidí je darkvision (chladný šedý nádech). DM vidí vše, jen slabší.
	var l = g.get("light")
	if LightMap.is_plain(l):
		return
	var crs: Array = view().get("creatures", {}).values()
	var tg := Vision.grid_for(g)
	var carr := LightMap.carriers(crs)
	var dm := _dm() and not player_view
	var key := "%d|%d|%s|%d|%d" % [hash(l), hash(carr), tg.geom_key, w, int(dm)]
	if key != _light_key or _light_tex == null:
		_light_key = key
		_light_lv = LightMap.levels(g, tg, carr)
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var cols := [Color(0.05, 0.07, 0.15, 0.42 if dm else 0.58), Color(0.04, 0.05, 0.12, 0.2 if dm else 0.3), Color(0.04, 0.05, 0.12, 0.0)]
		for i in _light_lv.size():
			img.set_pixel(i % w, i / w, cols[_light_lv[i]])
		_light_tex = ImageTexture.create_from_image(img)
	draw_texture_rect(_light_tex, map_rect_screen(w, h), false)
	if _glow_tex == null:
		_glow_tex = GradientTexture2D.new()
		var gr := Gradient.new()
		gr.set_color(0, Color(1, 1, 1, 0.85))
		gr.set_color(1, Color(1, 1, 1, 0))
		gr.add_point(0.35, Color(1, 1, 1, 0.38))
		_glow_tex.gradient = gr
		_glow_tex.fill = GradientTexture2D.FILL_RADIAL
		_glow_tex.fill_from = Vector2(0.5, 0.5)
		_glow_tex.fill_to = Vector2(1.0, 0.5)
		_glow_tex.width = 128
		_glow_tex.height = 128
	for s in l.get("glow", []):
		_glow(Vector2(float(s[0]), float(s[1])), float(s[2]), Color.html(str(s[3])), cz)
	for s in l.get("sources", []):
		if bool(s.get("on", true)):
			_glow(MapData.pt(s.get("pos", [0, 0])), float(s.get("dim", 0)), Color.html(str(s.get("color", "#ffab57"))), cz)
	for c in crs:
		var r := LightMap.of_creature(c)
		if r.y > 0:
			var n := Creature.size_cells(c)
			var p: Vector2 = vis_pos.get(str(c.get("id", "")), Vector2(Creature.pos(c)))
			var lc = c.get("light")
			_glow(p + Vector2(n, n) * 0.5, r.y, Color.html(str(lc.get("color", "#ffab57"))) if lc is Dictionary and lc.has("color") else Color("#dfe9ff"), cz)


func _glow(at: Vector2, dim_ft: float, col: Color, cz: float) -> void:
	# Záře jen u zdroje (třetina dosahu) – nesmí prosvítat daleko za zdi.
	var r := maxf(0.9, dim_ft / 5.0 * 0.3) * cz
	var flick := 1.0 + 0.04 * sin(_time * 7.0 + at.x * 3.0) + 0.03 * sin(_time * 11.3 + at.y * 5.0)
	var c := world_to_screen(at * CELL)
	draw_texture_rect(_glow_tex, Rect2(c - Vector2(r, r) * flick, Vector2(r, r) * 2.0 * flick), false, Color(col, 0.22))


func _fog_hides(sight: Dictionary, x: int, y: int, w: int) -> bool:
	if not bool(sight.get("active", false)) or _dm():
		return false
	var ex: PackedByteArray = sight.get("explored", PackedByteArray())
	return ex.size() > y * w + x and ex[y * w + x] == 0


func _draw_fog(sight: Dictionary, w: int, h: int) -> void:
	# Mlha jako obrázek w×h (1 pixel = políčko) s lineárním filtrem → měkké okraje.
	# Hráč: neprozkoumané = barva stolu, prozkoumané mimo dohled = 55 % tma, v dohledu čisto.
	# DM: neprozkoumané jen lehce ztmavené; „Pohled hráčů“ ukáže přesně, co vidí hráči.
	if not bool(sight.get("active", false)):
		return
	var dm_tint := _dm() and not player_view
	if dm_tint and not show_dm_fog:
		return
	var key := "%s|%d|%d|%s" % [_sight_key, w, h, str(dm_tint)]
	if key != _fog_key or _fog_tex == null:
		_fog_key = key
		var vis: PackedByteArray = sight.get("visible", PackedByteArray())
		var exp: PackedByteArray = sight.get("explored", PackedByteArray())
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var table := UISkin.BG
		for y in h:
			for x in w:
				var i := y * w + x
				var v := vis.size() > i and vis[i] == 1
				var e := exp.size() > i and exp[i] == 1
				var col := Color(0, 0, 0, 0)
				if dm_tint:
					if not e and not v:
						col = Color(0.02, 0.02, 0.06, 0.42)
					elif not v:
						col = Color(0, 0, 0, 0.18)
				else:
					if not e and not v:
						col = Color(table, 1.0)
					elif not v:
						col = Color(0, 0, 0, 0.55)
				img.set_pixel(x, y, col)
		_fog_tex = ImageTexture.create_from_image(img)
	draw_texture_rect(_fog_tex, map_rect_screen(w, h), false)


func _draw_token(c: Dictionary, font: Font, cz: float) -> void:
	var cid := str(c.get("id", ""))
	var place := token_place(c, cid)
	var center := world_to_screen(Vector2(place.x, place.y) * CELL)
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
	var rad := place.z * cz * lerpf(1.0, 0.78, die_k)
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
	if Creature.has_effect(c, "banished"):
		col.a = 0.2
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
