# world_map.gd – kreslení mapy světa (kap. 9): obrázek nebo terén po buňkách kreslený kódem (pláně, les, kopce, hory, voda,
# bažina, cesta; neznámé buňky jako tmavý pergamen), piny lokací s názvy, výběr a náhled štětce. Posun pravým
# tlačítkem / gestem, zoom kolečkem. Signály klik / tah / najetí na buňku – logiku řeší WorldView.
class_name WorldMap
extends Control

signal cell_pressed(cell: Vector2i, button: int)
signal cell_dragged(cell: Vector2i)
signal cell_released(cell: Vector2i)

const CELL := 30.0
const COLORS := {"p": Color(0.55, 0.62, 0.36), "f": Color(0.25, 0.42, 0.22), "h": Color(0.58, 0.52, 0.34),
	"m": Color(0.5, 0.48, 0.46), "w": Color(0.24, 0.42, 0.62), "s": Color(0.36, 0.42, 0.3), "r": Color(0.66, 0.56, 0.4),
	"?": Color(0.16, 0.15, 0.13)}
const PIN_COLORS := {"town": Color(0.95, 0.85, 0.45), "camp": Color(0.55, 0.85, 0.5), "dungeon": Color(0.85, 0.35, 0.3),
	"ruin": Color(0.75, 0.7, 0.65), "poi": Color(0.55, 0.75, 0.95), "danger": Color(0.95, 0.45, 0.2)}

var cell_size := Vector2.ONE * CELL
var world: Dictionary = {}:
	set(value):
		var next_size := scaled_cell_size(value)
		if cell_size != next_size or world.get("width") != value.get("width") or world.get("height") != value.get("height"):
			_centered = false
		world = value
		cell_size = next_size
var dm := false
var selected_pin := ""
var hover := Vector2i(-1, -1)
var party := Vector2i(-1, -1)      # kde je družina (cestování)
var goal := Vector2i(-1, -1)
var trail: Array = []              # kudy už šla
var plan: Array = []               # naplánovaná trasa (jen DM)
var brush := 0                 # poloměr štětce terénu (0 = 1 buňka), -1 = žádný náhled
var cam := Vector2(20, 20)
var zoom := 1.0
var touch := TouchNav.new()     # hráč na telefonu: posun a přiblížení prsty (DM prstem kreslí jako myší)
var _pan := false
var _painting := false
var _centered := false
var _moved := false            # uživatel si ji posunul nebo přiblížil
var _fog_rows: Array = []
var _fog_tex: ImageTexture


static func scaled_cell_size(data: Dictionary) -> Vector2:
	# Piny jsou v buňkách světa. Při jiném poměru stran podkladu mohou být buňky obdélníkové.
	if data.get("background") is Dictionary:
		var bg: Dictionary = data["background"]
		var px := Vector2(float(bg.get("width_px", 0)), float(bg.get("height_px", 0)))
		if px.x > 0 and px.y > 0:
			var step := px / Vector2(data["width"], data["height"])
			return CELL * step / maxf(step.x, step.y)
	return Vector2.ONE * CELL


func _ready() -> void:
	touch.on_tap = _touch_tap
	touch.on_pan = _touch_pan
	touch.on_zoom = _zoom_at
	visibility_changed.connect(touch.reset)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var ac := AssetCache.get_shared()
	ac.asset_ready.connect(func(_id): queue_redraw())
	ac.asset_progress.connect(func(_id, _got, _total): queue_redraw())
	ac.asset_failed.connect(func(_id, _message): queue_redraw())
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(func():
		if (not _centered or not _moved) and size.x > 10:
			center())      # dokud mapu nikdo neposunul, drží se celá ve výřezu


func center() -> void:
	var w := float(world.get("width", 0))
	var h := float(world.get("height", 0))
	if w <= 0 or size.x <= 10:
		return
	_centered = true
	var extent := Vector2(w, h) * cell_size
	zoom = clampf(minf(size.x / (extent.x + 40.0), size.y / (extent.y + 40.0)), 0.05, 2.0)
	cam = (size - extent * zoom) / 2.0
	queue_redraw()


func to_cell(p: Vector2) -> Vector2i:
	var c := (p - cam) / (cell_size * zoom)
	return Vector2i(floori(c.x), floori(c.y))


func cell_rect(c: Vector2i) -> Rect2:
	return Rect2(cam + Vector2(c) * cell_size * zoom, cell_size * zoom)


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < int(world.get("width", 0)) and c.y < int(world.get("height", 0))


func _touch_tap(at: Vector2) -> void:
	var c := to_cell(at)
	hover = c
	cell_pressed.emit(c, MOUSE_BUTTON_LEFT)
	cell_released.emit(c)
	queue_redraw()


func _touch_pan(d: Vector2) -> void:
	_moved = true
	cam += d
	queue_redraw()


func _gui_input(ev: InputEvent) -> void:
	touch.enabled = not dm
	if touch.handle(ev):
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, 1.1)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, 1.0 / 1.1)
		elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_pan = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			var c := to_cell(mb.position)
			if mb.pressed:
				_painting = true
				cell_pressed.emit(c, MOUSE_BUTTON_LEFT)
			else:
				_painting = false
				cell_released.emit(c)
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		if _pan:
			_moved = true
			cam += mm.relative
			queue_redraw()
		var c2 := to_cell(mm.position)
		if c2 != hover:
			hover = c2
			if _painting:
				cell_dragged.emit(c2)
			queue_redraw()
	elif ev is InputEventMagnifyGesture:
		_zoom_at(get_local_mouse_position(), (ev as InputEventMagnifyGesture).factor)
	elif ev is InputEventPanGesture:
		_moved = true
		cam -= (ev as InputEventPanGesture).delta * 12.0
		queue_redraw()


func _zoom_at(p: Vector2, f: float) -> void:
	_moved = true
	var nz := clampf(zoom * f, 0.05, 3.0)
	cam = p - (p - cam) * (nz / zoom)
	zoom = nz
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.08, 0.09))
	var rows: Array = world.get("terrain", [])
	var s := minf(cell_size.x, cell_size.y) * zoom
	var bounds := Rect2(cam, Vector2(world.get("width", 0), world.get("height", 0)) * cell_size * zoom)
	var has_image := world.get("background") is Dictionary
	if has_image:
		_draw_image(bounds, rows)
	else:
		for y in rows.size():
			var r: String = str(rows[y])
			for x in r.length():
				var rect := cell_rect(Vector2i(x, y))
				if rect.end.x < 0 or rect.end.y < 0 or rect.position.x > size.x or rect.position.y > size.y:
					continue
				_draw_cell(r[x], rect, x, y, s)
	# Okraj mapy
	if rows.size() > 0:
		draw_rect(bounds, Color(0, 0, 0, 0.6), false, 2.0)
	# Piny
	var font := get_theme_default_font()
	for pid in world.get("pins", {}):
		var pin: Dictionary = world["pins"][pid]
		var c: Array = pin.get("cell", [0, 0])
		var rc := cell_rect(Vector2i(int(c[0]), int(c[1])))
		var ctr := rc.get_center()
		var col: Color = PIN_COLORS.get(str(pin.get("kind", "poi")), Color.WHITE)
		if dm and not bool(pin.get("revealed", false)):
			col.a = 0.55
		var rad := maxf(5.0, s * 0.32)
		draw_circle(ctr + Vector2(1.5, 2), rad, Color(0, 0, 0, 0.45))
		draw_circle(ctr, rad, col)
		draw_arc(ctr, rad, 0, TAU, 20, Color(0.1, 0.08, 0.05), 2.0)
		if bool(pin.get("safe", false)):
			draw_rect(Rect2(ctr - Vector2(rad, rad) * 0.45, Vector2(rad, rad) * 0.9), Color(0.1, 0.08, 0.05))
		if pid == selected_pin:
			draw_arc(ctr, rad + 4, 0, TAU, 24, Color.WHITE, 2.5)
		var name := str(pin.get("name", "")) + ("  (skrytý)" if dm and not bool(pin.get("revealed", false)) else "")
		var fs := int(clampf(13.0 * zoom, 10, 20))
		var tw := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var tp := ctr + Vector2(-tw / 2.0, rad + fs + 2)
		draw_rect(Rect2(tp - Vector2(3, fs), Vector2(tw + 6, fs + 5)), Color(0, 0, 0, 0.55))
		draw_string(font, tp, name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 0.97, 0.9))
	_draw_travel(s)
	# Náhled štětce
	if brush >= 0 and in_bounds(hover):
		for dy in range(-brush, brush + 1):
			for dx in range(-brush, brush + 1):
				var hc := hover + Vector2i(dx, dy)
				if in_bounds(hc):
					draw_rect(cell_rect(hc), Color(1, 1, 1, 0.5), false, 1.5)


func _draw_travel(s: float) -> void:
	for c in trail:
		draw_circle(cell_rect(TacticalGrid.v2i(c)).get_center(), maxf(1.5, s * 0.07), Color(0.95, 0.9, 0.75, 0.75))
	if party.x < 0:
		return
	var from := cell_rect(party).get_center()
	for c in plan:
		var to := cell_rect(c).get_center()
		draw_dashed_line(from, to, Color(1, 0.85, 0.45, 0.95), maxf(1.5, s * 0.08), maxf(3.0, s * 0.2))
		from = to
	if goal.x >= 0:
		draw_arc(cell_rect(goal).get_center(), maxf(7.0, s * 0.42), 0, TAU, 24, Color(1, 0.85, 0.45), 2.5)
	var at := cell_rect(party).get_center()
	var r := maxf(6.0, s * 0.3)
	draw_circle(at + Vector2(1.5, 2), r, Color(0, 0, 0, 0.5))
	draw_circle(at, r, UISkin.ACCENT2)
	draw_arc(at, r, 0, TAU, 20, Color.WHITE, 2.0)
	# Praporek, ať je družina k poznání mezi špendlíky
	draw_line(at + Vector2(-r * 0.3, r * 0.45), at + Vector2(-r * 0.3, -r * 0.55), Color.WHITE, maxf(1.5, r * 0.16))
	draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.3, -r * 0.55), at + Vector2(r * 0.5, -r * 0.25), at + Vector2(-r * 0.3, r * 0.05)]), Color.WHITE)


func _draw_image(bounds: Rect2, rows: Array) -> void:
	var ac := AssetCache.get_shared()
	var aid := str(world["background"]["asset_id"])
	var tex := ac.texture(aid)
	if tex == null:
		var msg := "Načítám mapu… %d %%" % int(ac.progress_of(aid) * 100) if ac.is_downloading(aid) else "Obrázek mapy není dostupný."
		draw_string(get_theme_default_font(), bounds.get_center() - Vector2(102, 0), msg)
		return
	draw_texture_rect(tex, bounds, false)
	if dm:
		return
	# Jeden pixel na buňku jako v GridView. Odkrytí určuje stejná maska jako u původního terénu.
	if _fog_tex == null or _fog_rows != rows:
		_fog_rows = rows.duplicate()
		var img := Image.create(int(world["width"]), int(world["height"]), false, Image.FORMAT_RGBA8)
		for y in rows.size():
			var row := str(rows[y])
			for x in row.length():
				img.set_pixel(x, y, UISkin.BG if row[x] == "?" else Color(UISkin.BG, 0.0))
		_fog_tex = ImageTexture.create_from_image(img)
	draw_texture_rect(_fog_tex, bounds, false)


func _draw_cell(t: String, r: Rect2, x: int, y: int, s: float) -> void:
	var col: Color = COLORS.get(t, Color.MAGENTA)
	# Jemná variace barvy podle polohy (bez textur).
	var n := float(((x * 73856093) ^ (y * 19349663)) & 255) / 255.0
	draw_rect(r, col.lightened((n - 0.5) * 0.08))
	var c := r.get_center()
	var k := s / 30.0
	match t:
		"f":
			for o in [Vector2(-7, 4), Vector2(6, 2), Vector2(0, -6)]:
				var p: Vector2 = c + o * k
				draw_colored_polygon(PackedVector2Array([p + Vector2(0, -7) * k, p + Vector2(-5, 4) * k, p + Vector2(5, 4) * k]), Color(0.14, 0.3, 0.15))
		"h":
			draw_arc(c + Vector2(-4, 6) * k, 8 * k, PI * 1.1, PI * 1.9, 8, Color(0.42, 0.37, 0.22), 2.0)
			draw_arc(c + Vector2(6, 2) * k, 6 * k, PI * 1.1, PI * 1.9, 8, Color(0.42, 0.37, 0.22), 2.0)
		"m":
			draw_colored_polygon(PackedVector2Array([c + Vector2(-11, 9) * k, c + Vector2(0, -10) * k, c + Vector2(11, 9) * k]), Color(0.36, 0.34, 0.33))
			draw_colored_polygon(PackedVector2Array([c + Vector2(-3, -5) * k, c + Vector2(0, -10) * k, c + Vector2(3, -5) * k]), Color(0.92, 0.92, 0.95))
		"w":
			for i in 2:
				var yy := c.y + (i * 8 - 4) * k
				draw_line(Vector2(r.position.x + 5 * k, yy), Vector2(c.x, yy - 2 * k), Color(0.45, 0.62, 0.8), 1.5)
				draw_line(Vector2(c.x, yy - 2 * k), Vector2(r.end.x - 5 * k, yy), Color(0.45, 0.62, 0.8), 1.5)
		"s":
			for o2 in [Vector2(-6, -4), Vector2(5, 3), Vector2(-2, 7), Vector2(7, -6)]:
				draw_circle(c + o2 * k, 1.8 * k, Color(0.22, 0.3, 0.2))
		"r":
			draw_rect(Rect2(r.position + Vector2(0, r.size.y * 0.4), Vector2(r.size.x, r.size.y * 0.2)), Color(0.5, 0.4, 0.28))
		"?":
			if (x + y) % 3 == 0:
				draw_circle(c, 1.2 * k, Color(0.25, 0.23, 0.2))
