# map_editor.gd – editor map pro DM (kap. 7.1): štětec po vrstvách (podlaha, zdi, dveře, dekorace), výplň
# obdélníkem, guma, undo/redo, dveře (zavřené / zamčené / skryté), pasti (skryté, poznámka), oblasti s textem
# k přečtení a poznámkou DM, spawn body, velikost mapy, export/import JSON. Ukládá se přes dm.save_map.
class_name MapEditor
extends Control

signal save_map(m: Dictionary)
signal close

const TILES := ["stone", "tiles", "dirt", "wood", "grass", "rubble", "water", "mud", "brush", "ice"]
const TILE_NAMES := {"stone": "kámen", "tiles": "dlažba", "dirt": "hlína", "wood": "dřevo", "grass": "tráva",
	"rubble": "suť (obtížný)", "water": "voda (obtížný)", "mud": "bláto (obtížný)", "brush": "křoví (obtížný)",
	"ice": "led (obtížný)"}
const DECOR := ["table", "chest", "barrel", "pillar", "statue", "fire", "stairs", "bed", "bones"]
const DECOR_NAMES := {"table": "stůl", "chest": "truhla", "barrel": "sud", "pillar": "sloup", "statue": "socha",
	"fire": "oheň", "stairs": "schody", "bed": "postel", "bones": "kosti"}
const TOOLS := [["floor", "Podlaha"], ["wall", "Zeď"], ["erase", "Guma"], ["door", "Dveře"], ["trap", "Past"],
	["decor", "Dekorace"], ["area", "Oblast"], ["spawn", "Spawn"], ["select", "Vybrat objekt"]]
const MAX_UNDO := 60

var cs: ClientState
var m: Dictionary = {}
var grid: GridView
var side: VBoxContainer
var name_e: LineEdit
var w_sp: SpinBox
var h_sp: SpinBox
var status_l: Label
var tool := "floor"
var tile := "stone"
var decor := "table"
var rect_mode := false
var sel_obj := ""             # id vybraného objektu (dveře, past, dekorace)
var sel_area := ""
var dirty := false
var _undo: Array = []
var _redo: Array = []
var _stroke := false
var _rect_from := Vector2i(-1, -1)
var _rect_to := Vector2i(-1, -1)


func setup(state: ClientState, map_id: String) -> void:
	cs = state
	var src: Dictionary = cs.campaign.get("maps", {}).get(map_id, {})
	m = src.duplicate(true) if not src.is_empty() else new_map(20, 14)
	_normalize()
	_build()
	_rebuild_grid()
	dirty = false
	_refresh_side()


static func new_map(w: int, h: int) -> Dictionary:
	var fl: Array = []
	var wl: Array = []
	for y in h:
		var rf: Array = []
		var rw: Array = []
		for x in w:
			var border := x == 0 or y == 0 or x == w - 1 or y == h - 1
			rf.append("rock" if border else "stone")
			rw.append(border)
		fl.append(rf)
		wl.append(rw)
	return {"id": "map_%d" % int(Time.get_unix_time_from_system()), "name": "Nová mapa", "width": w, "height": h, "cell_ft": 5,
		"layers": {"floor": fl, "walls": wl, "objects": []}, "areas": [], "spawns": [], "fog": {"enabled": true, "revealed": []}}


func _normalize() -> void:
	if not m.has("layers"):
		m["layers"] = {}
	for k in ["objects"]:
		if not m["layers"].has(k):
			m["layers"][k] = []
	for k2 in ["areas", "spawns"]:
		if not m.has(k2):
			m[k2] = []
	if not m.has("fog"):
		m["fog"] = {"enabled": false, "revealed": []}


# --- Stavba UI --------------------------------------------------------------------------------

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 4)
	add_child(root)
	var top := HFlowContainer.new()
	top.add_theme_constant_override("h_separation", 6)
	top.add_child(UITheme.button("« Zpět", _on_close))
	top.add_child(UITheme.title("Editor map", 20))
	name_e = UITheme.line_edit("název mapy")
	name_e.text = str(m.get("name", ""))
	name_e.custom_minimum_size = Vector2(220, 0)
	name_e.text_changed.connect(func(t):
		m["name"] = t
		dirty = true)
	top.add_child(name_e)
	w_sp = _spin(4, 120, int(m.get("width", 20)))
	h_sp = _spin(4, 120, int(m.get("height", 14)))
	top.add_child(UITheme.label("Velikost:", 14))
	top.add_child(w_sp)
	top.add_child(UITheme.label("×", 14))
	top.add_child(h_sp)
	top.add_child(UITheme.button("Změnit", func(): _resize(int(w_sp.value), int(h_sp.value)), "Změnit velikost (ořízne nebo doplní skálu)"))
	var fogc := CheckBox.new()
	fogc.text = "Mlha"
	fogc.tooltip_text = "Na začátku hry je mapa zakrytá a DM ji odkrývá."
	fogc.button_pressed = bool(m.get("fog", {}).get("enabled", false))
	fogc.toggled.connect(func(v):
		m["fog"]["enabled"] = v
		dirty = true)
	top.add_child(fogc)
	top.add_child(UITheme.button("Zpět (Ctrl+Z)", undo))
	top.add_child(UITheme.button("Znovu (Ctrl+Y)", redo))
	top.add_child(UITheme.button("Kopírovat JSON", func():
		DisplayServer.clipboard_set(JSON.stringify(_export(), "  "))
		_status("JSON zkopírován do schránky.")))
	top.add_child(UITheme.button("Vložit JSON…", _dlg_import))
	var save_b := UITheme.button("Uložit", func():
		save_map.emit(_export())
		dirty = false
		_status("Ukládám…"))
	save_b.add_theme_color_override("font_color", UISkin.ACCENT)
	top.add_child(save_b)
	root.add_child(UITheme.panel(top, 6))
	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(mid)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var lp := UITheme.panel(sc)
	lp.custom_minimum_size = Vector2(300, 0)
	mid.add_child(lp)
	side = VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override("separation", 6)
	sc.add_child(side)
	grid = GridView.new()
	grid.cs = cs
	grid.show_dm_fog = false
	grid.map_override = m
	grid.extra_draw = _draw_extra
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.cell_clicked.connect(_on_click)
	grid.cell_hovered.connect(_on_hover)
	mid.add_child(grid)
	status_l = UITheme.label("", 14, UISkin.TEXT_DIM)
	root.add_child(UITheme.panel(status_l, 4))


func _spin(a: int, b: int, v: int) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = a
	s.max_value = b
	s.value = v
	return s


func _status(t: String) -> void:
	status_l.text = t


func _refresh_side() -> void:
	UITheme.clear(side)
	side.add_child(UITheme.label("NÁSTROJ", 13, UISkin.ACCENT))
	var tf := HFlowContainer.new()
	for t in TOOLS:
		var b := UITheme.button(t[1], func():
			tool = t[0]
			_rect_from = Vector2i(-1, -1)
			_refresh_side())
		if tool == t[0]:
			b.add_theme_color_override("font_color", UISkin.ACCENT)
		tf.add_child(b)
	side.add_child(tf)
	if tool in ["floor", "wall", "erase", "area"]:
		var rc := CheckBox.new()
		rc.text = "Obdélník (táhni od rohu k rohu)"
		rc.button_pressed = rect_mode
		rc.toggled.connect(func(v): rect_mode = v)
		side.add_child(rc)
	match tool:
		"floor":
			side.add_child(UITheme.label("Dlaždice:", 14))
			var pf := VBoxContainer.new()
			for tl in TILES:
				var b2 := Button.new()
				b2.text = "  " + str(TILE_NAMES[tl])
				b2.alignment = HORIZONTAL_ALIGNMENT_LEFT
				b2.icon = _swatch(UISkin.floor_color(tl))
				b2.pressed.connect(func():
					tile = tl
					_refresh_side())
				if tile == tl:
					b2.add_theme_color_override("font_color", UISkin.ACCENT)
				pf.add_child(b2)
			side.add_child(pf)
		"wall":
			side.add_child(_help("Klik / tah = zeď. Guma ji odstraní."))
		"erase":
			side.add_child(_help("Smaže zeď (vrátí podlahu) i objekt na poli, spawn a buňku z vybrané oblasti."))
		"door":
			side.add_child(_help("Klik na pole = nové dveře (zavřené). Klik na dveře = výběr a vlastnosti."))
		"trap":
			side.add_child(_help("Klik na pole = nová skrytá past. Hráči ji nevidí."))
		"decor":
			var ob := OptionButton.new()
			for i in DECOR.size():
				ob.add_item(str(DECOR_NAMES[DECOR[i]]))
				if DECOR[i] == decor:
					ob.select(i)
			ob.item_selected.connect(func(i): decor = DECOR[i])
			side.add_child(ob)
			side.add_child(_help("Klik na pole = položit dekoraci (neblokuje pohyb)."))
		"spawn":
			side.add_child(_help("Klik = přidat / odebrat spawn bod (kde se objeví postavy). Spawnů: %d" % m["spawns"].size()))
		"area":
			_area_tools()
		"select":
			side.add_child(_help("Klik na dveře, past nebo dekoraci = vlastnosti."))
	if sel_obj != "":
		_object_panel()


func _help(t: String) -> Label:
	var l := UITheme.label(t, 13, UISkin.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _swatch(c: Color) -> Texture2D:
	var img := Image.create(18, 18, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return ImageTexture.create_from_image(img)


func _area_tools() -> void:
	side.add_child(_help("Vyber oblast a malováním do mapy jí přidáš pole (Guma je odebere)."))
	for a in m["areas"]:
		var aid := str(a.get("id", ""))
		var b := UITheme.button("%s (%d polí)" % [str(a.get("name", aid)), a.get("cells", []).size()], func():
			sel_area = aid
			_refresh_side()
			grid.queue_redraw())
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if aid == sel_area:
			b.add_theme_color_override("font_color", UISkin.ACCENT)
		side.add_child(b)
	side.add_child(UITheme.button("+ Nová oblast", func():
		_push_undo()
		var aid2 := "area_%d" % (Time.get_ticks_msec() % 1000000)
		m["areas"].append({"id": aid2, "name": "Oblast %d" % (m["areas"].size() + 1), "cells": [], "read_aloud": "", "dm_note": ""})
		sel_area = aid2
		_refresh_side()))
	var a2 := _area(sel_area)
	if a2.is_empty():
		return
	var n := UITheme.line_edit("název oblasti")
	n.text = str(a2.get("name", ""))
	n.text_changed.connect(func(t):
		a2["name"] = t
		dirty = true
		grid.queue_redraw())
	var ra := TextEdit.new()
	ra.placeholder_text = "Text k přečtení hráčům"
	ra.text = str(a2.get("read_aloud", ""))
	ra.custom_minimum_size = Vector2(0, 110)
	ra.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	ra.text_changed.connect(func():
		a2["read_aloud"] = ra.text
		dirty = true)
	var note := TextEdit.new()
	note.placeholder_text = "Poznámka pro DM"
	note.text = str(a2.get("dm_note", ""))
	note.custom_minimum_size = Vector2(0, 80)
	note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	note.text_changed.connect(func():
		a2["dm_note"] = note.text
		dirty = true)
	side.add_child(UITheme.panel(UITheme.vbox([n, ra, note, UITheme.button("Smazat oblast", func():
		_push_undo()
		m["areas"] = m["areas"].filter(func(x): return str(x.get("id", "")) != sel_area)
		sel_area = ""
		_refresh_side()
		grid.queue_redraw())]), 6))


func _object_panel() -> void:
	var o := _obj(sel_obj)
	if o.is_empty():
		sel_obj = ""
		return
	side.add_child(HSeparator.new())
	var kind := str(o.get("kind", ""))
	side.add_child(UITheme.label("Vybráno: %s (%d, %d)" % [{"door": "dveře", "trap": "past", "decor": "dekorace"}.get(kind, kind),
		int(o["cell"][0]), int(o["cell"][1])], 15, UISkin.ACCENT))
	var mk := func(text: String, key: String, def: bool) -> CheckBox:
		var c := CheckBox.new()
		c.text = text
		c.button_pressed = bool(o.get(key, def))
		c.toggled.connect(func(v):
			_push_undo()
			o[key] = v
			_rebuild_grid())
		return c
	match kind:
		"door":
			var oc := CheckBox.new()
			oc.text = "Otevřené"
			oc.button_pressed = str(o.get("state", "closed")) == "open"
			oc.toggled.connect(func(v):
				_push_undo()
				o["state"] = "open" if v else "closed"
				_rebuild_grid())
			side.add_child(oc)
			side.add_child(mk.call("Zamčené", "locked", false))
			side.add_child(mk.call("Skryté (hráči vidí zeď)", "secret", false))
		"trap":
			side.add_child(mk.call("Skrytá", "hidden", true))
			var te := TextEdit.new()
			te.placeholder_text = "Poznámka: např. DC 13 Dex, 2d6 bodné"
			te.text = str(o.get("note", ""))
			te.custom_minimum_size = Vector2(0, 70)
			te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			te.text_changed.connect(func():
				o["note"] = te.text
				dirty = true)
			side.add_child(te)
		"decor":
			side.add_child(UITheme.label(str(DECOR_NAMES.get(str(o.get("deco", "")), "")), 14))
			side.add_child(mk.call("Skrytá (jen DM)", "hidden", false))
	side.add_child(UITheme.button("Smazat objekt", func():
		_push_undo()
		m["layers"]["objects"] = m["layers"]["objects"].filter(func(x): return str(x.get("id", "")) != sel_obj)
		sel_obj = ""
		_rebuild_grid()
		_refresh_side()))


# --- Data mapy ----------------------------------------------------------------------------------

func _w() -> int:
	return int(m.get("width", 1))


func _h() -> int:
	return int(m.get("height", 1))


func _in(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < _w() and c.y < _h()


func _area(aid: String) -> Dictionary:
	for a in m["areas"]:
		if str(a.get("id", "")) == aid:
			return a
	return {}


func _obj(oid: String) -> Dictionary:
	for o in m["layers"]["objects"]:
		if str(o.get("id", "")) == oid:
			return o
	return {}


func _obj_at(c: Vector2i) -> Dictionary:
	for o in m["layers"]["objects"]:
		var oc: Array = o.get("cell", [0, 0])
		if int(oc[0]) == c.x and int(oc[1]) == c.y:
			return o
	return {}


func _new_id(prefix: String) -> String:
	var n := 1
	var ids := {}
	for o in m["layers"]["objects"]:
		ids[str(o.get("id", ""))] = true
	while ids.has("%s%d" % [prefix, n]):
		n += 1
	return "%s%d" % [prefix, n]


func _export() -> Dictionary:
	var out: Dictionary = m.duplicate(true)
	out["name"] = name_e.text.strip_edges() if name_e.text.strip_edges() != "" else "Mapa"
	return out


func _rebuild_grid() -> void:
	dirty = true
	grid.map_override = m
	grid.source = {"map_id": str(m.get("id", "")), "grid": TacticalGrid.data_from_map(m), "creatures": {}}
	grid.sync_from_state()
	grid.queue_redraw()


func _push_undo() -> void:
	_undo.append(m.duplicate(true))
	if _undo.size() > MAX_UNDO:
		_undo.pop_front()
	_redo.clear()


func undo() -> void:
	if _undo.is_empty():
		return
	_redo.append(m.duplicate(true))
	m = _undo.pop_back()
	_after_history()


func redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(m.duplicate(true))
	m = _redo.pop_back()
	_after_history()


func _after_history() -> void:
	name_e.text = str(m.get("name", ""))
	w_sp.value = _w()
	h_sp.value = _h()
	if _obj(sel_obj).is_empty():
		sel_obj = ""
	_rebuild_grid()
	_refresh_side()


func _resize(nw: int, nh: int) -> void:
	if nw == _w() and nh == _h():
		return
	_push_undo()
	var fl: Array = m["layers"]["floor"]
	var wl: Array = m["layers"]["walls"]
	var nfl: Array = []
	var nwl: Array = []
	for y in nh:
		var rf: Array = []
		var rw: Array = []
		for x in nw:
			if y < fl.size() and x < fl[y].size():
				rf.append(fl[y][x])
				rw.append(bool(wl[y][x]) if y < wl.size() and x < wl[y].size() else false)
			else:
				rf.append("rock")
				rw.append(true)
		nfl.append(rf)
		nwl.append(rw)
	m["layers"]["floor"] = nfl
	m["layers"]["walls"] = nwl
	m["width"] = nw
	m["height"] = nh
	var inside := func(c) -> bool: return int(c[0]) < nw and int(c[1]) < nh
	m["layers"]["objects"] = m["layers"]["objects"].filter(func(o): return inside.call(o.get("cell", [0, 0])))
	m["spawns"] = m["spawns"].filter(func(s): return inside.call(s.get("cell", [0, 0])))
	for a in m["areas"]:
		a["cells"] = a.get("cells", []).filter(func(c): return inside.call(c))
	if m.has("fog"):
		m["fog"]["revealed"] = m["fog"].get("revealed", []).filter(func(c): return inside.call(c))
	_rebuild_grid()
	grid.center_map()
	_refresh_side()


# --- Kreslení do mapy ---------------------------------------------------------------------------

func _paint(c: Vector2i) -> void:
	if not _in(c):
		return
	match tool:
		"floor":
			m["layers"]["floor"][c.y][c.x] = tile
			m["layers"]["walls"][c.y][c.x] = false
		"wall":
			m["layers"]["floor"][c.y][c.x] = "rock"
			m["layers"]["walls"][c.y][c.x] = true
			var o := _obj_at(c)
			if not o.is_empty():
				m["layers"]["objects"].erase(o)
		"erase":
			if bool(m["layers"]["walls"][c.y][c.x]):
				m["layers"]["walls"][c.y][c.x] = false
				m["layers"]["floor"][c.y][c.x] = "stone"
			var o2 := _obj_at(c)
			if not o2.is_empty():
				m["layers"]["objects"].erase(o2)
				if str(o2.get("id", "")) == sel_obj:
					sel_obj = ""
			m["spawns"] = m["spawns"].filter(func(s): return not (int(s["cell"][0]) == c.x and int(s["cell"][1]) == c.y))
			var a := _area(sel_area)
			if not a.is_empty():
				a["cells"] = a["cells"].filter(func(ac): return not (int(ac[0]) == c.x and int(ac[1]) == c.y))
		"area":
			var a2 := _area(sel_area)
			if a2.is_empty():
				return
			for ac2 in a2["cells"]:
				if int(ac2[0]) == c.x and int(ac2[1]) == c.y:
					return
			a2["cells"].append([c.x, c.y])


func _on_click(c: Vector2i, button: int) -> void:
	if button != MOUSE_BUTTON_LEFT:
		_rect_from = Vector2i(-1, -1)
		grid.queue_redraw()
		return
	if not _in(c):
		return
	match tool:
		"floor", "wall", "erase", "area":
			if tool == "area" and _area(sel_area).is_empty():
				_status("Nejdřív vyber nebo vytvoř oblast.")
				return
			_push_undo()
			_stroke = true
			if rect_mode:
				_rect_from = c
				_rect_to = c
			else:
				_paint(c)
				_rebuild_grid()
		"door", "trap", "decor":
			var o := _obj_at(c)
			if not o.is_empty():
				sel_obj = str(o.get("id", ""))
				_refresh_side()
				return
			if bool(m["layers"]["walls"][c.y][c.x]) and tool != "door":
				_status("Na zeď nejde nic položit.")
				return
			_push_undo()
			var no := {}
			match tool:
				"door":
					no = {"id": _new_id("door"), "kind": "door", "cell": [c.x, c.y], "state": "closed", "locked": false, "secret": false}
					m["layers"]["walls"][c.y][c.x] = false
					if str(m["layers"]["floor"][c.y][c.x]) == "rock":
						m["layers"]["floor"][c.y][c.x] = "stone"
				"trap":
					no = {"id": _new_id("trap"), "kind": "trap", "cell": [c.x, c.y], "hidden": true, "note": ""}
				"decor":
					no = {"id": _new_id("decor"), "kind": "decor", "deco": decor, "cell": [c.x, c.y], "hidden": false}
			m["layers"]["objects"].append(no)
			sel_obj = str(no["id"])
			_rebuild_grid()
			_refresh_side()
		"spawn":
			_push_undo()
			var before: int = m["spawns"].size()
			m["spawns"] = m["spawns"].filter(func(s): return not (int(s["cell"][0]) == c.x and int(s["cell"][1]) == c.y))
			if m["spawns"].size() == before:
				var n := 1
				var ids := {}
				for s in m["spawns"]:
					ids[str(s.get("id", ""))] = true
				while ids.has("sp%d" % n):
					n += 1
				m["spawns"].append({"id": "sp%d" % n, "cell": [c.x, c.y], "label": "vstup party"})
			_rebuild_grid()
			_refresh_side()
		"select":
			var o2 := _obj_at(c)
			sel_obj = str(o2.get("id", "")) if not o2.is_empty() else ""
			_refresh_side()


func _on_hover(c: Vector2i) -> void:
	if _in(c):
		var info := "(%d, %d) %s" % [c.x, c.y, "zeď" if bool(m["layers"]["walls"][c.y][c.x]) else str(TILE_NAMES.get(str(m["layers"]["floor"][c.y][c.x]), m["layers"]["floor"][c.y][c.x]))]
		for a in m["areas"]:
			for ac in a.get("cells", []):
				if int(ac[0]) == c.x and int(ac[1]) == c.y:
					info += " · " + str(a.get("name", ""))
		_status(info + ("  · neuloženo" if dirty else ""))
	if not _stroke or not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	if rect_mode:
		_rect_to = c
		grid.queue_redraw()
	else:
		_paint(c)
		_rebuild_grid()


func _process(_delta: float) -> void:
	if _stroke and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_stroke = false
		if rect_mode and _rect_from.x >= 0:
			var a := Vector2i(mini(_rect_from.x, _rect_to.x), mini(_rect_from.y, _rect_to.y))
			var b := Vector2i(maxi(_rect_from.x, _rect_to.x), maxi(_rect_from.y, _rect_to.y))
			for y in range(a.y, b.y + 1):
				for x in range(a.x, b.x + 1):
					_paint(Vector2i(x, y))
			_rect_from = Vector2i(-1, -1)
			_rebuild_grid()
			_refresh_side()
		elif tool == "area":
			_refresh_side()


func _unhandled_key_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or not k.pressed:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	if (k.ctrl_pressed or k.meta_pressed) and k.keycode == KEY_Z:
		if k.shift_pressed:
			redo()
		else:
			undo()
	elif (k.ctrl_pressed or k.meta_pressed) and k.keycode == KEY_Y:
		redo()


func _draw_extra(gv: GridView) -> void:
	# Oblasti (obrys a název), spawny, náhled obdélníku.
	for a in m["areas"]:
		var sel := str(a.get("id", "")) == sel_area
		var col := Color(0.4, 0.8, 1.0, 0.85) if sel else Color(0.4, 0.8, 1.0, 0.3)
		var cells: Array = a.get("cells", [])
		for c in cells:
			var r := gv.cell_rect(Vector2i(int(c[0]), int(c[1])))
			gv.draw_rect(r, Color(col.r, col.g, col.b, 0.18 if sel else 0.07))
		if cells.size() > 0 and (sel or tool == "area"):
			var c0: Array = cells[0]
			gv.text_at(gv.cell_rect(Vector2i(int(c0[0]), int(c0[1]))).position + Vector2(2, 14), str(a.get("name", "")), 13, col)
	for s in m["spawns"]:
		var r2 := gv.cell_rect(Vector2i(int(s["cell"][0]), int(s["cell"][1])))
		gv.draw_circle(r2.get_center(), r2.size.x * 0.22, Color(0.3, 0.9, 0.4, 0.8))
		gv.text_at(r2.get_center() + Vector2(-4, 5), "S", 13, Color.BLACK)
	if sel_obj != "":
		var o := _obj(sel_obj)
		if not o.is_empty():
			gv.draw_rect(gv.cell_rect(Vector2i(int(o["cell"][0]), int(o["cell"][1]))), Color(1, 0.85, 0.3), false, 3.0)
	if _stroke and rect_mode and _rect_from.x >= 0:
		var a2 := Vector2i(mini(_rect_from.x, _rect_to.x), mini(_rect_from.y, _rect_to.y))
		var b2 := Vector2i(maxi(_rect_from.x, _rect_to.x), maxi(_rect_from.y, _rect_to.y))
		var r3 := gv.cell_rect(a2).merge(gv.cell_rect(b2))
		gv.draw_rect(r3, Color(1, 1, 1, 0.12))
		gv.draw_rect(r3, Color(1, 1, 1, 0.8), false, 2.0)


# --- Dialogy ------------------------------------------------------------------------------------

func _dlg_import() -> void:
	var te := TextEdit.new()
	te.custom_minimum_size = Vector2(520, 300)
	te.placeholder_text = "Vlož JSON mapy"
	var d := ConfirmationDialog.new()
	d.title = "Vložit JSON mapy"
	d.ok_button_text = "Načíst do editoru"
	d.cancel_button_text = "Zrušit"
	d.add_child(te)
	d.confirmed.connect(func():
		var parsed = JSON.parse_string(te.text)
		if not (parsed is Dictionary) or ContentValidator.validate_map(parsed).size() > 0:
			_status("Neplatný JSON mapy: " + ("; ".join(ContentValidator.validate_map(parsed)) if parsed is Dictionary else "nejde přečíst"))
			return
		_push_undo()
		var keep_id := str(m.get("id", ""))
		m = parsed
		m["id"] = str(parsed.get("id", keep_id))
		_normalize()
		_after_history()
		grid.center_map())
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered(Vector2i(560, 0))


func _on_close() -> void:
	if not dirty:
		close.emit()
		return
	var d := ConfirmationDialog.new()
	d.title = "Neuložené změny"
	d.dialog_text = "Mapa má neuložené změny. Odejít bez uložení?"
	d.ok_button_text = "Odejít"
	d.cancel_button_text = "Zůstat"
	d.confirmed.connect(func(): close.emit())
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered()
