# test_touch.gd – dotykové ovládání mapy (telefon): klepnutí, posun, přiblížení dvěma prsty a vystředění na postavu.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")

var clicks: Array = []


func _grid(w: float = 400.0, h: float = 400.0) -> GridView:
	var cs := ClientState.new()
	cs.combat = {"map_id": "m", "grid": {"w": 30, "h": 30}, "creatures": {"a": F.hero("a", [25, 25])}}
	var g := GridView.new()
	g.cs = cs
	g.size = Vector2(w, h)
	g._ready()
	clicks = []
	g.cell_clicked.connect(func(c, b): clicks.append([c, b]))
	return g


func _touch(g: GridView, i: int, at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = at
	e.pressed = down
	g._gui_input(e)


func _drag(g: GridView, i: int, at: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i
	e.position = at
	g._gui_input(e)


func test_tap_clicks_on_release() -> void:
	var g := _grid()
	g.sync_from_state()
	var at := g.world_to_screen((Vector2(3, 4) + Vector2(0.5, 0.5)) * GridView.CELL)
	_touch(g, 0, at, true)
	assert_eq(clicks.size(), 0, "položení prstu ještě neklikne")
	_touch(g, 0, at + Vector2(3, 2), false)
	assert_eq(clicks, [[Vector2i(3, 4), MOUSE_BUTTON_LEFT]])
	assert_true(g.touch.used)
	g.free()


func test_emulated_mouse_is_ignored_real_mouse_works() -> void:
	var g := _grid()
	g.sync_from_state()
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = g.world_to_screen(Vector2(1.5, 1.5) * GridView.CELL)
	mb.device = InputEvent.DEVICE_ID_EMULATION
	g._gui_input(mb)
	assert_eq(clicks.size(), 0, "myš dopočítaná z dotyku neklikne podruhé")
	g.free()


func test_drag_pans_and_does_not_click() -> void:
	var g := _grid()
	g.sync_from_state()
	var cam := g.cam
	_touch(g, 0, Vector2(200, 200), true)
	_drag(g, 0, Vector2(205, 200))
	assert_eq(g.cam, cam, "drobné chvění prstu mapou nehne")
	_drag(g, 0, Vector2(240, 230))
	assert_eq(g.cam, cam + Vector2(40, 30))
	_touch(g, 0, Vector2(240, 230), false)
	assert_eq(clicks.size(), 0)
	assert_true(g.user_moved)
	g.free()


func test_pinch_zooms_around_the_fingers() -> void:
	var g := _grid()
	g.sync_from_state()
	var z := g.zoom
	_touch(g, 0, Vector2(150, 200), true)
	_touch(g, 7, Vector2(250, 200), true)
	var under := g.screen_to_cell(Vector2(200, 200))
	_drag(g, 0, Vector2(100, 200))
	_drag(g, 7, Vector2(300, 200))
	assert_true(absf(g.zoom / z - 2.0) < 0.01, "dvojnásobná vzdálenost prstů = dvojnásobné přiblížení (%.3f)" % (g.zoom / z))
	assert_eq(g.screen_to_cell(Vector2(200, 200)), under, "střed mezi prsty zůstal na místě")
	_touch(g, 0, Vector2(100, 200), false)
	_touch(g, 7, Vector2(300, 200), false)
	assert_eq(clicks.size(), 0, "zvednutí prstů po přiblížení neklikne")
	g.free()


func test_phone_starts_close_to_own_token() -> void:
	var g := _grid()
	g.comfort_px = 44.0
	g.focus_cid = "a"
	g.sync_from_state()
	assert_true(g.zoom * GridView.CELL >= 43.9, "políčko má aspoň 44 bodů")
	var p := g.world_to_screen(Vector2(25.5, 25.5) * GridView.CELL)
	assert_true(Rect2(Vector2.ZERO, g.size).has_point(p), "vlastní postava je vidět")
	g.whole_map = true
	g.center_map()
	assert_true(30.0 * GridView.CELL * g.zoom <= 400.0, "celá mapa se vejde")
	g.free()


func test_small_map_needs_no_switch() -> void:
	var g := _grid(1200.0, 1200.0)
	g.cs.combat["grid"] = {"w": 10, "h": 10}
	g.cs.combat["creatures"]["a"]["pos"] = [2, 2]
	g.comfort_px = 44.0
	g.focus_cid = "a"
	g.sync_from_state()
	assert_true(g._fit_btn == null)
	g.free()


func test_disabled_in_editors() -> void:
	var t := TouchNav.new()
	t.enabled = false
	var e := InputEventScreenTouch.new()
	e.pressed = true
	assert_false(t.handle(e))
	var m := InputEventMouseButton.new()
	m.device = InputEvent.DEVICE_ID_EMULATION
	assert_false(t.handle(m), "editor dostane i myš dopočítanou z dotyku")
