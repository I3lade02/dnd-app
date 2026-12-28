# map_editor.gd – editor map v2 pro DM (zadání map, kap. 7.2). Nástroje v pořadí práce:
# podklad (obrázek / UVTT / prázdná mapa / výměna obrázku), zarovnání mřížky, zdi (lomená čára, místnost,
# úpravy bodů), dveře, terén štětcem, oblasti, pasti a dekorace, spawny, výhled s testovacím okem.
# Zpět / znovu, uložení přes dm.save_map, export a import balíčku .zip (map.json + obrázek).
# Mapa se posouvá pravým tlačítkem, mezerníkem + tažením nebo dvěma prsty, přibližuje kolečkem / gestem.
class_name MapEditor
extends Control

signal save_map(m: Dictionary)
signal close

const TOOLS := [["bg", "Podklad"], ["grid", "Mřížka"], ["walls", "Zdi"], ["doors", "Dveře"], ["terrain", "Terén"],
	["areas", "Oblasti"], ["traps", "Pasti"], ["spawns", "Spawny"], ["light", "Světla"], ["vision", "Výhled"]]
const WALL_NAMES := {"wall": "zeď", "window": "okno", "curtain": "závěs", "barrier": "bariéra (jen pohyb)",
	"door": "dveře", "secret_door": "tajné dveře"}
const DRAW_KINDS := ["wall", "window", "curtain", "barrier"]
const REGION_NAMES := {"difficult": "Obtížný terén", "water": "Voda", "blocked": "Nepřístupné", "hazard": "Nebezpečí"}
const DOOR_STATE_NAMES := {"closed": "Zavřené", "open": "Otevřené", "locked": "Zamčené"}
const DECOR := ["table", "chest", "barrel", "pillar", "statue", "fire", "stairs", "bed", "bones"]
const DECOR_NAMES := {"table": "stůl", "chest": "truhla", "barrel": "sud", "pillar": "sloup", "statue": "socha",
	"fire": "oheň", "stairs": "schody", "bed": "postel", "bones": "kosti"}
const MAX_UNDO := 60
const PICK_PX := 10.0
const IMPORT_ACCEPT := "image/*,.dd2vtt,.uvtt,.df2vtt,.json,.zip"
const IMPORT_FILTERS := ["*.png, *.jpg, *.jpeg, *.webp ; Obrázky", "*.dd2vtt, *.uvtt, *.df2vtt, *.json ; Universal VTT", "*.zip ; Balíček mapy"]

var cs: ClientState
var m: Dictionary = {}
var grid: GridView
var side: VBoxContainer
var tool_bar: HFlowContainer
var name_e: LineEdit
var status_l: Label
var size_l: Label
var tool := "walls"
var dirty := false
var busy := ""                       # probíhající operace (nahrávání) – ukládání čeká
var _undo: Array = []
var _redo: Array = []
var _undo_tag := ""
var _undo_at := 0
var _cursor := Vector2(-1, -1)       # přichycený bod pod myší (políčka)
var _mouse_in := false
# Zdi
var wall_mode := "line"              # line | room | edit
var wall_kind := "wall"
var _poly: Array = []                # body rozpracované lomené čáry (Vector2)
var _room_from = null                # Vector2 | null
var sel_wall := ""
var _drag_vertex = null              # Vector2 | null – tažený bod
var _drag_refs: Array = []           # [[index zdi, "a"|"b"], …] – všechny konce v taženém bodě
# Dveře
var _door_from = null
# Terén, oblasti
var brush_kind := "difficult"
var brush_size := 1
var brush_erase := false
var _painting := false
var _reg: Dictionary = {}            # druh -> {Vector2i: true} během tahu štětcem
var sel_area := ""
# Pasti a dekorace
var sel_obj := ""
var obj_kind := "trap"
var decor := "chest"
# Světla
var light_kind := "torch"
var sel_light := ""
var _drag_light := false
# Výhled
var eye := Vector2i(-1, -1)
var _eye_poly := PackedVector2Array()
var _eye_cells := PackedByteArray()
# Mřížka a podklad
var align_n := 3
var align_m := 3
var _align_from = null               # Vector2 (px obrázku) | null
var _align_to := Vector2.ZERO
var big_images := false
var pending_image: Image = null      # nový obrázek čekající na zarovnání (ještě nenahraný)
var pending_keep := false            # výměna obrázku: velikost mapy a zdi zůstanou
var _prev_background = null          # podklad před nahráním nového (pro „Zrušit“)
var _prev_grid: Dictionary = {}
var blank_color := Color(MapData.BLANK_COLOR)


func setup(state: ClientState, map_id: String) -> void:
	cs = state
	var src: Dictionary = cs.campaign.get("maps", {}).get(map_id, {}) if map_id != "" else {}
	if src.is_empty():
		m = new_map(24, 16)
	else:
		m = MapData.normalize(src.duplicate(true))
	blank_color = Color.html(str(m.get("blank", {}).get("color", MapData.BLANK_COLOR)))
	_build()
	_refresh_view()
	dirty = false
	_refresh_side()
	_update_status()


static func new_map(c: int, r: int) -> Dictionary:
	return MapData.blank("map_%d" % int(Time.get_unix_time_from_system()), "Nová mapa", c, r)


# --- Stavba UI --------------------------------------------------------------------------

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	var top := HFlowContainer.new()
	top.add_theme_constant_override("h_separation", 6)
	top.add_child(UITheme.ghost("‹ Zpět", _on_close))
	top.add_child(UITheme.title("Editor map", 20))
	name_e = UITheme.line_edit("název mapy")
	name_e.text = str(m.get("name", ""))
	name_e.custom_minimum_size = Vector2(220, 0)
	name_e.text_changed.connect(func(t):
		m["name"] = t
		dirty = true)
	top.add_child(name_e)
	top.add_child(UITheme.button("Krok zpět", undo, "Ctrl+Z"))
	top.add_child(UITheme.button("Znovu", redo, "Ctrl+Y"))
	top.add_child(UITheme.button("Export .zip", export_zip, "Stáhnout mapu i s obrázkem jako balíček"))
	top.add_child(UITheme.button("Import .zip", func(): FilePicker.open(self, ".zip", PackedStringArray(["*.zip ; Balíček mapy"]), import_file),
		"Nahrát balíček mapy (.zip) – nahradí obsah editoru"))
	grid = GridView.new()
	grid.touch.enabled = false      # editor: prst kreslí a tahá jako myš
	grid.cs = cs
	grid.show_dm_fog = false
	grid.show_walls = true
	grid.clip_to_map = false
	grid.map_override = m
	grid.extra_draw = _draw_extra
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.gui_input.connect(_on_grid_input)
	grid.cell_clicked.connect(_on_cell_clicked)
	grid.mouse_entered.connect(func(): _mouse_in = true)
	grid.mouse_exited.connect(func():
		_mouse_in = false
		grid.queue_redraw())
	for t in DoorMenu.view_toggles(grid, true, false):
		top.add_child(t)
	top.add_child(UITheme.primary("Uložit", save, "Ctrl+S"))
	root.add_child(UITheme.bar(top, "Bar"))
	var mid := BoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(mid)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var lp := UITheme.bar(sc, "Sidebar")
	lp.custom_minimum_size = Vector2(320, 0)
	mid.add_child(lp)
	var sv := VBoxContainer.new()
	sv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sv.add_theme_constant_override("separation", 8)
	sc.add_child(sv)
	tool_bar = HFlowContainer.new()
	tool_bar.add_theme_constant_override("h_separation", 4)
	tool_bar.add_theme_constant_override("v_separation", 4)
	sv.add_child(tool_bar)
	sv.add_child(HSeparator.new())
	side = VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override("separation", 6)
	sv.add_child(side)
	mid.add_child(grid)
	var layout := func():
		var narrow := size.x < 820
		mid.vertical = narrow
		mid.move_child(grid, 0 if narrow else 1)
		lp.custom_minimum_size = Vector2(0, size.y * 0.4) if narrow else Vector2(320, 0)
	resized.connect(layout)
	layout.call_deferred()
	var bottom := HBoxContainer.new()
	status_l = UITheme.label("", 14, UISkin.TEXT_DIM)
	status_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_l.clip_text = true
	size_l = UITheme.label("", 14, UISkin.TEXT_DIM)
	bottom.add_child(status_l)
	bottom.add_child(size_l)
	root.add_child(UITheme.bar(bottom, "BarBottom"))


func _status(t: String) -> void:
	status_l.text = t


func _update_status() -> void:
	size_l.text = MapData.size_text(m) + ("  · neuloženo" if dirty else "")


func set_tool(t: String) -> void:
	tool = t
	_poly.clear()
	_room_from = null
	_door_from = null
	_align_from = null
	_painting = false
	if t != "vision":
		eye = Vector2i(-1, -1)
	_refresh_side()
	grid.queue_redraw()


func _refresh_side() -> void:
	UITheme.clear(tool_bar)
	for t in TOOLS:
		tool_bar.add_child(UITheme.chip(t[1], tool == t[0], func(_v): set_tool(t[0])))
	UITheme.clear(side)
	match tool:
		"bg":
			_panel_bg()
		"grid":
			_panel_grid()
		"walls":
			_panel_walls()
		"doors":
			_panel_doors()
		"terrain":
			_panel_terrain()
		"areas":
			_panel_areas()
		"traps":
			_panel_traps()
		"spawns":
			_panel_spawns()
		"light":
			_panel_light()
		"vision":
			_panel_vision()


func _help(t: String) -> Label:
	var l := UITheme.label(t, 13, UISkin.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _spin(a: float, b: float, v: float, step: float = 1.0, cb: Callable = Callable()) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = a
	s.max_value = b
	s.step = step
	s.value = v
	s.custom_minimum_size = Vector2(84, 0)
	if cb.is_valid():
		s.value_changed.connect(cb)
	return s


func _choice(items: Array, current: String, names: Dictionary, cb: Callable) -> HFlowContainer:
	# Řada přepínacích čipů (jeden vybraný).
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 4)
	f.add_theme_constant_override("v_separation", 4)
	for it in items:
		f.add_child(UITheme.chip(str(names.get(it, it)), str(it) == current, func(_v): cb.call(it)))
	return f


# --- Panely nástrojů ------------------------------------------------------------------------

func _panel_bg() -> void:
	side.add_child(UITheme.subhead("Podklad"))
	var bg = m.get("background")
	var isz := image_size()
	if pending_image != null:
		side.add_child(_help("Nový obrázek %d × %d px čeká na zarovnání mřížky (nástroj Mřížka → Použít obrázek)." % [isz.x, isz.y]))
	elif bg is Dictionary:
		side.add_child(_help("Obrázek %d × %d px, políčko %.1f px." % [isz.x, isz.y, float(m["grid"].get("cell_px", 64.0))]))
	else:
		side.add_child(_help("Prázdná mapa – podlahu kreslí barva, zdi a terén kód (vidí je i hráči)."))
	side.add_child(UITheme.primary("Nahrát obrázek nebo UVTT…", func(): pick_file(false),
		"Obrázek mapy (PNG, JPEG, WebP) nebo export Universal VTT (.dd2vtt, .uvtt) se zdmi a dveřmi"))
	if bg is Dictionary:
		side.add_child(UITheme.button("Vyměnit obrázek (zdi zůstanou)…", func(): pick_file(true)))
	var big := CheckBox.new()
	big.text = "Velké obrázky (až 6144 px)"
	big.tooltip_text = "Ostřejší, ale pomalejší stahování a víc paměti – slabší telefony a tablety to nemusí zvládnout."
	big.button_pressed = big_images
	big.toggled.connect(func(v):
		big_images = v
		_refresh_side())
	side.add_child(big)
	if big_images:
		side.add_child(_help("Pozor: obrázky nad 4096 px nemusí slabší zařízení hráčů zobrazit."))
	side.add_child(HSeparator.new())
	side.add_child(UITheme.label("Prázdná mapa", 15))
	var cw := _spin(1, MapData.MAX_CELLS, MapData.cols(m))
	var rw := _spin(1, MapData.MAX_CELLS, MapData.rows(m))
	var cp := ColorPickerButton.new()
	cp.color = blank_color
	cp.custom_minimum_size = Vector2(44, 30)
	cp.edit_alpha = false
	cp.color_changed.connect(func(c): blank_color = c)
	side.add_child(UITheme.hbox([cw, UITheme.label("×", 14), rw, cp], 6))
	side.add_child(UITheme.button("Použít prázdnou mapu", func(): use_blank(int(cw.value), int(rw.value), blank_color),
		"Odstraní obrázek, zdi a terén zůstanou"))
	side.add_child(_help("Licence: battlemapy stažené z webu bývají jen pro osobní použití – nesdílej je dál."))


func _panel_grid() -> void:
	side.add_child(UITheme.subhead("Mřížka"))
	var g: Dictionary = m["grid"]
	side.add_child(UITheme.label(MapData.size_text(m), 15, UISkin.ACCENT))
	if pending_image != null:
		side.add_child(_help("Zarovnej mřížku s obrázkem a potvrď. Obrázek se pak zmenší (nejvýš 100 px na políčko) a nahraje."))
		side.add_child(UITheme.hbox([UITheme.primary("Použít obrázek", func(): apply_pending_image()), UITheme.button("Zrušit", cancel_pending_image)], 6))
	if not (m.get("background") is Dictionary):
		side.add_child(_help("Prázdná mapa nemá co zarovnávat – změň jen velikost."))
	else:
		side.add_child(_help("Táhni v obrázku přes %d × %d políček (od rohu k rohu). Šipky posunou mřížku o 1 px (Shift o 0,1 px), +/− změní velikost políčka o 0,1 px." % [align_n, align_m]))
		var nn := _spin(1, 30, align_n, 1, func(v):
			align_n = int(v)
			grid.queue_redraw())
		var mm := _spin(1, 30, align_m, 1, func(v):
			align_m = int(v)
			grid.queue_redraw())
		side.add_child(UITheme.hbox([UITheme.label("Tah přes", 14), nn, UITheme.label("×", 14), mm], 6))
		var cpx := _spin(4, 2000, float(g.get("cell_px", 64.0)), 0.01, func(v): set_grid(v, MapData.pt(m["grid"]["offset_px"])))
		side.add_child(UITheme.hbox([UITheme.label("Políčko (px)", 14), cpx], 6))
		var off := MapData.pt(g.get("offset_px", [0, 0]))
		var ox := _spin(-2000, 2000, off.x, 0.01, func(v): set_grid(float(m["grid"]["cell_px"]), Vector2(v, MapData.pt(m["grid"]["offset_px"]).y)))
		var oy := _spin(-2000, 2000, off.y, 0.01, func(v): set_grid(float(m["grid"]["cell_px"]), Vector2(MapData.pt(m["grid"]["offset_px"]).x, v)))
		side.add_child(UITheme.hbox([UITheme.label("Posun", 14), ox, oy], 6))
		side.add_child(UITheme.label("Obrázek bez mřížky", 15))
		var cc := _spin(1, MapData.MAX_CELLS, MapData.cols(m))
		var rr := _spin(1, MapData.MAX_CELLS, MapData.rows(m))
		side.add_child(UITheme.hbox([cc, UITheme.label("×", 14), rr, UITheme.button("Rozpočítat", func(): grid_by_counts(int(cc.value), int(rr.value)),
			"Políčka se rozpočítají přes celý obrázek")], 6))
	side.add_child(HSeparator.new())
	side.add_child(UITheme.label("Velikost mapy (políčka)", 15))
	var sw := _spin(1, MapData.MAX_CELLS, MapData.cols(m))
	var sh := _spin(1, MapData.MAX_CELLS, MapData.rows(m))
	side.add_child(UITheme.hbox([sw, UITheme.label("×", 14), sh, UITheme.button("Změnit", func(): resize_map(int(sw.value), int(sh.value)),
		"Zdi a terén mimo novou velikost se smažou")], 6))
	if m.get("background") is Dictionary:
		side.add_child(UITheme.button("Podle obrázku", func():
			var isz := image_size()
			var fc := MapImport.fit_counts(isz.x, isz.y, float(m["grid"]["cell_px"]), MapData.pt(m["grid"]["offset_px"]))
			resize_map(fc.x, fc.y), "Tolik celých políček, kolik se do obrázku vejde"))
	side.add_child(HSeparator.new())
	var show := CheckBox.new()
	show.text = "Kreslit mřížku přes obrázek"
	show.button_pressed = bool(g.get("show", true))
	show.toggled.connect(func(v):
		_push_undo()
		m["grid"]["show"] = v
		_changed())
	side.add_child(show)
	var op := HSlider.new()
	op.min_value = 0.0
	op.max_value = 1.0
	op.step = 0.05
	op.value = float(g.get("opacity", 0.3))
	op.custom_minimum_size = Vector2(140, 0)
	op.value_changed.connect(func(v):
		_push_undo("opacity")
		m["grid"]["opacity"] = v
		_changed())
	var gc := ColorPickerButton.new()
	gc.color = Color.html(str(g.get("color", "#000000")))
	gc.custom_minimum_size = Vector2(44, 28)
	gc.edit_alpha = false
	gc.color_changed.connect(func(c):
		_push_undo("gcolor")
		m["grid"]["color"] = "#" + c.to_html(false)
		_changed())
	side.add_child(UITheme.hbox([UITheme.label("Průhlednost", 14), op, gc], 6))


func _panel_walls() -> void:
	side.add_child(UITheme.subhead("Zdi"))
	side.add_child(_choice(["line", "room", "edit"], wall_mode, {"line": "Kreslit", "room": "Místnost", "edit": "Upravit"}, func(v):
		wall_mode = v
		_poly.clear()
		_room_from = null
		_refresh_side()
		grid.queue_redraw()))
	match wall_mode:
		"line":
			side.add_child(_help("Klikej body zdi. Pravé tlačítko nebo Esc čáru ukončí, klik na první bod ji uzavře. Body se přichytávají k rohům políček, se Shiftem k polovinám, s Altem volně."))
		"room":
			side.add_child(_help("Táhni od rohu k rohu – vzniknou 4 zdi místnosti."))
		"edit":
			side.add_child(_help("Táhni bod – spojené zdi se posunou s ním. Klik na zeď ji vybere (Delete smaže)."))
	if wall_mode != "edit":
		side.add_child(UITheme.label("Druh nové zdi", 14))
		side.add_child(_choice(DRAW_KINDS, wall_kind, WALL_NAMES, func(v):
			wall_kind = v
			_refresh_side()))
	side.add_child(_help("Zdí: %d" % (m["walls"] as Array).size()))
	_selected_wall_panel()


func _selected_wall_panel() -> void:
	var wd := MapData.find_wall(m["walls"], sel_wall)
	if wd.is_empty():
		sel_wall = ""
		return
	side.add_child(HSeparator.new())
	var a := MapData.pt(wd["a"])
	var b := MapData.pt(wd["b"])
	side.add_child(UITheme.label("Vybráno: %s (%.1f políčka)" % [WALL_NAMES.get(str(wd.get("kind", "wall")), ""), a.distance_to(b)], 15, UISkin.ACCENT))
	side.add_child(_choice(MapData.WALL_KINDS, str(wd.get("kind", "wall")), WALL_NAMES, func(v): set_wall_kind(sel_wall, v)))
	if MapData.is_door(wd):
		side.add_child(_choice(MapData.DOOR_STATES, str(wd.get("state", "closed")), DOOR_STATE_NAMES, func(v): set_door_state(sel_wall, v)))
	side.add_child(UITheme.hbox([UITheme.button("Rozdělit v půlce", func(): split_wall(sel_wall)),
		UITheme.button("Smazat", func(): delete_wall(sel_wall), "Delete")], 6))


func _panel_doors() -> void:
	side.add_child(UITheme.subhead("Dveře"))
	side.add_child(_help("Klikni na zeď – dveře vzniknou mezi nejbližšími body přichycení (zeď se rozdělí). Nebo táhni z bodu do bodu. Klik na dveře je vybere."))
	var n := 0
	for wd in m["walls"]:
		if MapData.is_door(wd):
			n += 1
	side.add_child(_help("Dveří: %d" % n))
	var wd2 := MapData.find_wall(m["walls"], sel_wall)
	if wd2.is_empty() or not MapData.is_door(wd2):
		return
	side.add_child(HSeparator.new())
	side.add_child(UITheme.label("Vybrané dveře", 15, UISkin.ACCENT))
	side.add_child(_choice(MapData.DOOR_STATES, str(wd2.get("state", "closed")), DOOR_STATE_NAMES, func(v): set_door_state(sel_wall, v)))
	var sec := CheckBox.new()
	sec.text = "Tajné (hráči vidí zeď, dokud je DM neodhalí)"
	sec.button_pressed = str(wd2.get("kind", "")) == "secret_door"
	sec.toggled.connect(func(v): set_wall_kind(sel_wall, "secret_door" if v else "door"))
	side.add_child(sec)
	side.add_child(UITheme.hbox([UITheme.button("Zpět na zeď", func(): set_wall_kind(sel_wall, "wall")),
		UITheme.button("Smazat", func(): delete_wall(sel_wall), "Delete")], 6))


func _panel_terrain() -> void:
	side.add_child(UITheme.subhead("Terén"))
	side.add_child(_choice(MapData.REGION_KINDS, "" if brush_erase else brush_kind, REGION_NAMES, func(v):
		brush_kind = v
		brush_erase = false
		_refresh_side()))
	side.add_child(UITheme.chip("Guma", brush_erase, func(v):
		brush_erase = v
		_refresh_side()))
	side.add_child(UITheme.label("Štětec", 14))
	side.add_child(_choice(["1", "3", "5"], str(brush_size), {"1": "1 políčko", "3": "3 × 3", "5": "5 × 5"}, func(v):
		brush_size = int(v)
		_refresh_side()))
	var reg: Dictionary = m["regions"]
	side.add_child(_help("Obtížný %d · voda %d · nepřístupné %d · nebezpečí %d políček. Nebezpečí vidí jen DM." % [
		(reg["difficult"] as Array).size(), (reg["water"] as Array).size(), (reg["blocked"] as Array).size(), (reg["hazard"] as Array).size()]))


func _panel_areas() -> void:
	side.add_child(UITheme.subhead("Oblasti"))
	side.add_child(_help("Vyber oblast a malováním do mapy jí přidáš políčka (s Gumou je odebereš). Při průzkumu DM jedním klikem odkryje celou oblast a přečte text."))
	for a in m["areas"]:
		var aid := str(a.get("id", ""))
		side.add_child(UITheme.chip("%s (%d polí)" % [str(a.get("name", aid)), (a.get("cells", []) as Array).size()], aid == sel_area, func(_v):
			sel_area = aid
			_refresh_side()
			grid.queue_redraw()))
	side.add_child(UITheme.button("+ Nová oblast", func():
		_push_undo()
		var aid2 := "area_%d" % (Time.get_ticks_msec() % 1000000)
		m["areas"].append({"id": aid2, "name": "Oblast %d" % (m["areas"].size() + 1), "cells": [], "read_aloud": "", "dm_note": ""})
		sel_area = aid2
		_changed()
		_refresh_side()))
	var a2 := _area(sel_area)
	if a2.is_empty():
		return
	side.add_child(UITheme.chip("Guma", brush_erase, func(v):
		brush_erase = v
		_refresh_side()))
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
		_changed()
		_refresh_side())]), 6))


func _panel_traps() -> void:
	side.add_child(UITheme.subhead("Pasti a dekorace"))
	side.add_child(_choice(["trap", "decor"], obj_kind, {"trap": "Past", "decor": "Dekorace"}, func(v):
		obj_kind = v
		_refresh_side()))
	if obj_kind == "decor":
		var ob := OptionButton.new()
		for i in DECOR.size():
			ob.add_item(str(DECOR_NAMES[DECOR[i]]))
			if DECOR[i] == decor:
				ob.select(i)
		ob.item_selected.connect(func(i): decor = DECOR[i])
		side.add_child(ob)
		side.add_child(_help("Dekorace jsou hlavně pro prázdnou mapu (na obrázku bývají nakreslené) a neblokují pohyb."))
	else:
		side.add_child(_help("Klik na políčko = nová skrytá past (hráči ji nevidí). Klik na past = vlastnosti."))
	var o := _obj(sel_obj)
	if o.is_empty():
		sel_obj = ""
		return
	side.add_child(HSeparator.new())
	var kind := str(o.get("kind", ""))
	side.add_child(UITheme.label("Vybráno: %s (%d, %d)" % [{"trap": "past", "decor": "dekorace"}.get(kind, kind), int(o["cell"][0]), int(o["cell"][1])], 15, UISkin.ACCENT))
	var hid := CheckBox.new()
	hid.text = "Skrytá" if kind == "trap" else "Skrytá (jen DM)"
	hid.button_pressed = bool(o.get("hidden", kind == "trap"))
	hid.toggled.connect(func(v):
		_push_undo()
		o["hidden"] = v
		_changed())
	side.add_child(hid)
	if kind == "trap":
		var te := TextEdit.new()
		te.placeholder_text = "Poznámka: např. DC 13 Dex, 2d6 bodné"
		te.text = str(o.get("note", ""))
		te.custom_minimum_size = Vector2(0, 70)
		te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		te.text_changed.connect(func():
			o["note"] = te.text
			dirty = true)
		side.add_child(te)
	side.add_child(UITheme.button("Smazat", func(): delete_object(sel_obj), "Delete"))


func _panel_spawns() -> void:
	side.add_child(UITheme.subhead("Spawny"))
	side.add_child(_help("Klik = přidat / odebrat spawn bod (kde se na začátku průzkumu objeví postavy). Spawnů: %d" % (m["spawns"] as Array).size()))


func _light(id: String) -> Dictionary:
	for l in m["light"]["sources"]:
		if str(l["id"]) == id:
			return l
	return {}


func _light_near(sp: Vector2) -> String:
	var best := ""
	var bd := maxf(PICK_PX, GridView.CELL * grid.zoom * 0.35)
	for l in m["light"]["sources"]:
		var d := _sp(MapData.pt(l["pos"])).distance_to(sp)
		if d < bd:
			bd = d
			best = str(l["id"])
	return best


func add_light(p: Vector2) -> void:
	# Nové světlo do středu políčka (se Shiftem přesně pod kurzor).
	if p.x < 0 or p.y < 0 or p.x >= _cols() or p.y >= _rows():
		return
	if m["light"]["sources"].size() >= LightMap.MAX_SOURCES:
		_status("Víc světel už mapa neunese (%d)." % LightMap.MAX_SOURCES)
		return
	_push_undo()
	var at := p if Input.is_key_pressed(KEY_SHIFT) else p.floor() + Vector2(0.5, 0.5)
	var used := {}
	for l in m["light"]["sources"]:
		used[str(l["id"])] = true
	var n := 1
	while used.has("l%d" % n):
		n += 1
	var s: Dictionary = LightMap.SOURCES[light_kind]
	m["light"]["sources"].append({"id": "l%d" % n, "name": s["name"], "pos": [snappedf(at.x, 0.01), snappedf(at.y, 0.01)],
		"bright": s["bright"], "dim": s["dim"], "on": true, "color": s["color"]}.merged({"sun": true} if s.has("sun") else {}))
	sel_light = "l%d" % n
	_changed()


func delete_light(id: String) -> void:
	if _light(id).is_empty():
		return
	_push_undo()
	m["light"]["sources"] = (m["light"]["sources"] as Array).filter(func(l): return str(l["id"]) != id)
	sel_light = ""
	_changed()
	_refresh_side()


func _panel_light() -> void:
	side.add_child(UITheme.subhead("Osvětlení"))
	side.add_child(_choice(LightMap.AMBIENT.keys(), str(m["light"]["ambient"]), LightMap.AMBIENT_NAMES, func(a):
		_push_undo()
		m["light"]["ambient"] = a
		_changed()
		_refresh_side()))
	side.add_child(_help({"sun": "Slunce: jako jasno, ale kobold, spektra a další tvorové citliví na slunce mají nevýhodu na útoky.",
		"bright": "Jasno: všichni vidí všude, světla na mapě nic nemění.",
		"dim": "Šero: vidět je všude, ale nejasně. Hodí se na soumrak nebo les.",
		"dark": "Tma: vidí jen ten, kdo má darkvision nebo světlo. Postavy si můžou rozsvítit pochodeň."}[str(m["light"]["ambient"])]))
	if not LightMap.is_plain(m["light"]) and str(m["vision"].get("mode", "dynamic")) != "dynamic":
		side.add_child(_help("Pozor: mapa má ruční mlhu. Tma pak mění jen pravidla a vzhled, hráčům nic neskryje (nástroj Výhled → Dynamický)."))
	side.add_child(HSeparator.new())
	side.add_child(UITheme.label("Přidat světlo", 15))
	var names := {}
	for k in LightMap.PLACED:
		names[k] = LightMap.SOURCES[k]["name"]
	side.add_child(_choice(LightMap.PLACED, light_kind, names, func(k):
		light_kind = k
		sel_light = ""
		_refresh_side()))
	side.add_child(_help("Klik do mapy = nové světlo, klik na světlo = výběr, tažení = posun, Delete = smazat. Zdi a zavřené dveře stíní."))
	var l := _light(sel_light)
	if l.is_empty():
		side.add_child(_help("Světel na mapě: %d" % (m["light"]["sources"] as Array).size()))
		return
	side.add_child(HSeparator.new())
	side.add_child(UITheme.label("Vybrané světlo", 15))
	var ne := UITheme.line_edit("název")
	ne.text = str(l["name"])
	ne.text_changed.connect(func(t):
		l["name"] = t.left(40)
		dirty = true)
	side.add_child(ne)
	side.add_child(UITheme.hbox([UITheme.label("Jasno", 14), _spin(0, 600, int(l["bright"]), 5, func(v):
		_push_undo("light_r")
		l["bright"] = int(v)
		l["dim"] = maxi(int(l["dim"]), int(v))
		_changed()), UITheme.label("Šero do", 14), _spin(0, 600, int(l["dim"]), 5, func(v):
		_push_undo("light_r")
		l["dim"] = maxi(int(l["bright"]), int(v))
		_changed()), UITheme.label("stop", 14)], 6))
	var on := CheckBox.new()
	on.text = "Svítí"
	on.button_pressed = bool(l["on"])
	on.toggled.connect(func(v):
		_push_undo()
		l["on"] = v
		_changed())
	var cp := ColorPickerButton.new()
	cp.color = Color.html(str(l["color"]))
	cp.custom_minimum_size = Vector2(44, 30)
	cp.edit_alpha = false
	cp.color_changed.connect(func(c):
		l["color"] = "#" + c.to_html(false)
		dirty = true
		_refresh_view())
	side.add_child(UITheme.hbox([on, cp, UITheme.button("Smazat", func(): delete_light(sel_light), "Delete")], 8))


func _panel_vision() -> void:
	side.add_child(UITheme.subhead("Výhled a mlha"))
	var v: Dictionary = m["vision"]
	side.add_child(_choice(["dynamic", "manual"], str(v.get("mode", "dynamic")), {"dynamic": "Dynamický", "manual": "Ruční"}, func(mode):
		_push_undo()
		m["vision"]["mode"] = mode
		_changed()
		_refresh_side()))
	if str(v.get("mode", "dynamic")) == "dynamic":
		side.add_child(_help("Hráči vidí, kam dohlédnou jejich tokeny (zdi a zavřené dveře stíní). Prošlá místa zůstanou ztmavená."))
	else:
		side.add_child(_help("Mapa je zakrytá a DM ji při hře odkrývá štětcem nebo po oblastech."))
	var en := CheckBox.new()
	en.text = "Mlha zapnutá"
	en.button_pressed = bool(v.get("enabled", true))
	en.toggled.connect(func(x):
		_push_undo()
		m["vision"]["enabled"] = x
		_changed())
	side.add_child(en)
	side.add_child(HSeparator.new())
	side.add_child(UITheme.label("Testovací oko", 15))
	side.add_child(_help("Klikni do mapy – ukáže, co je z políčka vidět (jen zdi a dveře, bez světla a tmy)."))
	if eye.x >= 0:
		var seen := 0
		for b in _eye_cells:
			seen += b
		side.add_child(_help("Z (%d, %d) je vidět %d políček." % [eye.x, eye.y, seen]))
		side.add_child(UITheme.button("Zrušit oko", func(): set_eye(Vector2i(-1, -1))))


# --- Data a pomocné funkce -------------------------------------------------------------------

func _cols() -> int:
	return MapData.cols(m)


func _rows() -> int:
	return MapData.rows(m)


func _in(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < _cols() and c.y < _rows()


func _area(aid: String) -> Dictionary:
	for a in m["areas"]:
		if str(a.get("id", "")) == aid:
			return a
	return {}


func _obj(oid: String) -> Dictionary:
	for o in m["objects"]:
		if str(o.get("id", "")) == oid:
			return o
	return {}


func _obj_at(c: Vector2i) -> Dictionary:
	for o in m["objects"]:
		var oc: Array = o.get("cell", [0, 0])
		if int(oc[0]) == c.x and int(oc[1]) == c.y:
			return o
	return {}


func _new_obj_id(prefix: String) -> String:
	var ids := {}
	for o in m["objects"]:
		ids[str(o.get("id", ""))] = true
	var n := 1
	while ids.has("%s%d" % [prefix, n]):
		n += 1
	return "%s%d" % [prefix, n]


func image_size() -> Vector2i:
	if pending_image != null:
		return pending_image.get_size()
	var bg = m.get("background")
	if not (bg is Dictionary):
		return Vector2i.ZERO
	var tex := AssetCache.get_shared().texture(str(bg.get("asset_id", "")))
	if tex != null:
		return Vector2i(tex.get_width(), tex.get_height())
	return Vector2i(int(bg.get("width_px", 0)), int(bg.get("height_px", 0)))


func _refresh_view() -> void:
	grid.map_override = m
	grid.source = {"map_id": str(m.get("id", "")), "grid": MapData.grid_data(m), "creatures": {}}
	grid.queue_redraw()


func _changed() -> void:
	dirty = true
	if eye.x >= 0:
		_compute_eye()
	_refresh_view()
	_update_status()


func _push_undo(tag: String = "") -> void:
	# Tag sloučí rychle po sobě jdoucí drobné změny (šipky, posuvník) do jednoho kroku zpět.
	var now := Time.get_ticks_msec()
	if tag != "" and tag == _undo_tag and now - _undo_at < 1000:
		_undo_at = now
		return
	_undo_tag = tag
	_undo_at = now
	_undo.append(m.duplicate(true))
	if _undo.size() > MAX_UNDO:
		_undo.pop_front()
	_redo.clear()


func undo() -> void:
	if not _poly.is_empty():
		_poly.pop_back()
		if _poly.size() <= 1:
			_poly.clear()
	if _undo.is_empty():
		grid.queue_redraw()
		return
	_redo.append(m.duplicate(true))
	m = _undo.pop_back()
	_undo_tag = ""
	_after_history()


func redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(m.duplicate(true))
	m = _redo.pop_back()
	_undo_tag = ""
	_after_history()


func _after_history() -> void:
	name_e.text = str(m.get("name", ""))
	if MapData.find_wall(m["walls"], sel_wall).is_empty():
		sel_wall = ""
	if _obj(sel_obj).is_empty():
		sel_obj = ""
	if not (m.get("background") is Dictionary) or str(m["background"].get("asset_id", "x")) != "":
		pending_image = null
		grid.bg_override = null
	_changed()
	_refresh_side()


func export_map() -> Dictionary:
	var out: Dictionary = m.duplicate(true)
	out["name"] = name_e.text.strip_edges() if name_e.text.strip_edges() != "" else "Mapa"
	out["blank"] = {"color": "#" + blank_color.to_html(false)}
	return out


func _export() -> Dictionary:
	return export_map()


func save() -> void:
	if pending_image != null:
		_status("Nejdřív dokonči obrázek: Mřížka → Použít obrázek (nebo Zrušit).")
		return
	if busy != "":
		_status("Počkej, %s" % busy)
		return
	var out := export_map()
	var errs := ContentValidator.validate_map(out)
	if errs.size() > 0:
		_status("Mapu nejde uložit: " + "; ".join(errs.slice(0, 3)))
		return
	save_map.emit(out)
	dirty = false
	_update_status()
	_status("Ukládám…")


# --- Úpravy mapy (volá je UI i nástroje snímků) ---------------------------------------------------

func use_blank(c: int, r: int, col: Color) -> void:
	_push_undo()
	pending_image = null
	grid.bg_override = null
	m["background"] = null
	blank_color = col
	m["blank"] = {"color": "#" + col.to_html(false)}
	_resize_data(c, r)
	_changed()
	grid.center_map()
	_refresh_side()


func resize_map(c: int, r: int) -> void:
	if c == _cols() and r == _rows():
		return
	_push_undo()
	_resize_data(c, r)
	_changed()
	grid.center_map()
	_refresh_side()


func _resize_data(c: int, r: int) -> void:
	c = clampi(c, 1, MapData.MAX_CELLS)
	r = clampi(r, 1, MapData.MAX_CELLS)
	m["grid"]["cols"] = c
	m["grid"]["rows"] = r
	var lim := Vector2(c, r)
	m["walls"] = (m["walls"] as Array).filter(func(wd):
		var a := MapData.pt(wd["a"])
		var b := MapData.pt(wd["b"])
		return a.x <= lim.x and a.y <= lim.y and b.x <= lim.x and b.y <= lim.y)
	var inside := func(cell) -> bool: return int(cell[0]) < c and int(cell[1]) < r
	for k in MapData.REGION_KINDS:
		m["regions"][k] = (m["regions"][k] as Array).filter(inside)
	m["objects"] = (m["objects"] as Array).filter(func(o): return inside.call(o.get("cell", [0, 0])))
	m["spawns"] = (m["spawns"] as Array).filter(func(s): return inside.call(s.get("cell", [0, 0])))
	m["light"]["sources"] = (m["light"]["sources"] as Array).filter(func(l): return inside.call([floori(l["pos"][0]), floori(l["pos"][1])]))
	for a in m["areas"]:
		a["cells"] = (a.get("cells", []) as Array).filter(inside)
	for k2 in ["revealed", "explored"]:
		m["vision"][k2] = (m["vision"].get(k2, []) as Array).filter(inside)


func set_grid(cell_px: float, off: Vector2) -> void:
	_push_undo("grid")
	m["grid"]["cell_px"] = snappedf(clampf(cell_px, 4.0, 2000.0), 0.001)
	m["grid"]["offset_px"] = [snappedf(off.x, 0.001), snappedf(off.y, 0.001)]
	_changed()


func grid_by_counts(c: int, r: int) -> void:
	var isz := image_size()
	if isz.x <= 0:
		return
	var g := MapImport.grid_from_counts(isz.x, isz.y, c, r)
	_push_undo()
	m["grid"]["cell_px"] = g["cell_px"]
	m["grid"]["offset_px"] = g["offset_px"]
	_resize_data(c, r)
	_changed()
	grid.center_map()
	_refresh_side()


func align_drag(p0: Vector2, p1: Vector2) -> void:
	# Tah přes align_n × align_m políček v pixelech obrázku.
	var g := MapImport.grid_from_drag(p0, p1, align_n, align_m)
	if g.is_empty():
		return
	_push_undo()
	m["grid"]["cell_px"] = g["cell_px"]
	m["grid"]["offset_px"] = g["offset_px"]
	if pending_image != null and not pending_keep:
		var isz := image_size()
		var fc := MapImport.fit_counts(isz.x, isz.y, float(g["cell_px"]), MapData.pt(g["offset_px"]))
		_resize_data(fc.x, fc.y)
	_changed()
	_refresh_side()


func add_wall(a: Vector2, b: Vector2, kind: String = "wall", state: String = "") -> String:
	if a.distance_to(b) < 0.01:
		return ""
	var walls: Array = m["walls"]
	if walls.size() >= MapData.MAX_WALLS:
		_status("Mapa už má nejvíc zdí (%d)." % MapData.MAX_WALLS)
		return ""
	for wd in walls:
		var wa := MapData.pt(wd["a"])
		var wb := MapData.pt(wd["b"])
		if (wa.is_equal_approx(a) and wb.is_equal_approx(b)) or (wa.is_equal_approx(b) and wb.is_equal_approx(a)):
			return ""
	var door := MapData.DOOR_KINDS.has(kind)
	var wd2 := {"id": MapData.new_wall_id(walls, "d" if door else "w"), "a": [snappedf(a.x, 0.001), snappedf(a.y, 0.001)],
		"b": [snappedf(b.x, 0.001), snappedf(b.y, 0.001)], "kind": kind}
	if door:
		wd2["state"] = state if state != "" else "closed"
	walls.append(wd2)
	return str(wd2["id"])


func add_room(a: Vector2, b: Vector2, kind: String = "wall") -> void:
	var r := Rect2(a, b - a).abs()
	if r.size.x < 0.01 or r.size.y < 0.01:
		return
	_push_undo()
	var p := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		add_wall(p[i], p[(i + 1) % 4], kind)
	_changed()
	_refresh_side()


func delete_wall(id: String) -> void:
	if MapData.find_wall(m["walls"], id).is_empty():
		return
	_push_undo()
	m["walls"] = (m["walls"] as Array).filter(func(wd): return str(wd.get("id", "")) != id)
	if sel_wall == id:
		sel_wall = ""
	_changed()
	_refresh_side()


func delete_object(id: String) -> void:
	if _obj(id).is_empty():
		return
	_push_undo()
	m["objects"] = (m["objects"] as Array).filter(func(x): return str(x.get("id", "")) != id)
	if sel_obj == id:
		sel_obj = ""
	_changed()
	_refresh_side()


func set_wall_kind(id: String, kind: String) -> void:
	var wd := MapData.find_wall(m["walls"], id)
	if wd.is_empty():
		return
	_push_undo()
	wd["kind"] = kind
	if MapData.is_door(wd):
		if not wd.has("state"):
			wd["state"] = "closed"
	else:
		wd.erase("state")
	_changed()
	_refresh_side()


func set_door_state(id: String, st: String) -> void:
	var wd := MapData.find_wall(m["walls"], id)
	if wd.is_empty():
		return
	_push_undo()
	wd["state"] = st
	_changed()
	_refresh_side()


func split_wall(id: String) -> void:
	var wd := MapData.find_wall(m["walls"], id)
	if wd.is_empty():
		return
	_push_undo()
	var a := MapData.pt(wd["a"])
	var b := MapData.pt(wd["b"])
	var mid := (a + b) / 2.0
	var half := (mid * 2.0).round() / 2.0
	if half.distance_to(mid) < 0.3 and half.distance_to(a) > 0.01 and half.distance_to(b) > 0.01 and absf((half - a).cross(b - a)) < 1e-6:
		mid = half
	wd["b"] = [snappedf(mid.x, 0.001), snappedf(mid.y, 0.001)]
	add_wall(mid, b, str(wd.get("kind", "wall")), str(wd.get("state", "")))
	_changed()
	_refresh_side()


func place_door_on_wall(id: String, click: Vector2) -> String:
	# Dveře mezi nejbližšími body přichycení na zdi (průsečíky s čarami mřížky); zeď se rozdělí.
	var wd := MapData.find_wall(m["walls"], id)
	if wd.is_empty() or MapData.is_door(wd):
		return ""
	var a := MapData.pt(wd["a"])
	var b := MapData.pt(wd["b"])
	var span := door_span(a, b, click)
	if span.is_empty():
		return ""
	var p0: Vector2 = span[0]
	var p1: Vector2 = span[1]
	_push_undo()
	var kind := str(wd.get("kind", "wall"))
	(m["walls"] as Array).erase(wd)
	if p0.distance_to(a) > 0.01:
		add_wall(a, p0, kind)
	var did := add_wall(p0, p1, "door", "closed")
	if p1.distance_to(b) > 0.01:
		add_wall(p1, b, kind)
	sel_wall = did
	_changed()
	_refresh_side()
	return did


static func door_span(a: Vector2, b: Vector2, click: Vector2) -> Array:
	# Úsek zdi a–b pro dveře u bodu click: mezi sousedními průsečíky s čarami mřížky (aspoň 0,5 políčka).
	var d := b - a
	var ln := d.length()
	if ln < 0.05:
		return []
	var t := clampf((click - a).dot(d) / (ln * ln), 0.0, 1.0)
	var ts: Array = [0.0, 1.0]
	if absf(d.x) > 1e-6:
		for x in range(ceili(minf(a.x, b.x)), floori(maxf(a.x, b.x)) + 1):
			ts.append((x - a.x) / d.x)
	if absf(d.y) > 1e-6:
		for y in range(ceili(minf(a.y, b.y)), floori(maxf(a.y, b.y)) + 1):
			ts.append((y - a.y) / d.y)
	ts.sort()
	var u: Array = []
	for v in ts:
		var cv := clampf(float(v), 0.0, 1.0)
		if u.is_empty() or cv - float(u[u.size() - 1]) > 1e-4:
			u.append(cv)
	var i := 0
	while i < u.size() - 2 and t > float(u[i + 1]):
		i += 1
	var j := mini(i + 1, u.size() - 1)
	# Krátký kousek (šikmá zeď u rohu políčka) se protáhne na sousední bod.
	while (float(u[j]) - float(u[i])) * ln < 0.5 and (i > 0 or j < u.size() - 1):
		if j < u.size() - 1:
			j += 1
		else:
			i -= 1
	return [a + d * float(u[i]), a + d * float(u[j])]


func paint_terrain(c: Vector2i) -> void:
	if _reg.is_empty():
		_begin_regions()
	var r := (brush_size - 1) / 2
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			var v := Vector2i(x, y)
			if not _in(v):
				continue
			if brush_erase:
				for k in MapData.REGION_KINDS:
					_reg[k].erase(v)
			else:
				_reg[brush_kind][v] = true
	for k2 in MapData.REGION_KINDS:
		m["regions"][k2] = MapData.cells_to_array(_reg[k2])


func _begin_regions() -> void:
	_reg = {}
	for k in MapData.REGION_KINDS:
		_reg[k] = MapData.region_set(m["regions"], k)


func paint_area(c: Vector2i) -> void:
	var a := _area(sel_area)
	if a.is_empty() or not _in(c):
		return
	var cells: Array = a.get("cells", [])
	for i in cells.size():
		if int(cells[i][0]) == c.x and int(cells[i][1]) == c.y:
			if brush_erase:
				cells.remove_at(i)
			return
	if not brush_erase:
		cells.append([c.x, c.y])
	a["cells"] = cells


func place_object(c: Vector2i) -> void:
	if not _in(c):
		return
	var o := _obj_at(c)
	if not o.is_empty():
		sel_obj = str(o.get("id", ""))
		_refresh_side()
		grid.queue_redraw()
		return
	_push_undo()
	var no := {}
	if obj_kind == "trap":
		no = {"id": _new_obj_id("trap"), "kind": "trap", "cell": [c.x, c.y], "hidden": true, "note": ""}
	else:
		no = {"id": _new_obj_id("decor"), "kind": "decor", "deco": decor, "cell": [c.x, c.y], "hidden": false}
	m["objects"].append(no)
	sel_obj = str(no["id"])
	_changed()
	_refresh_side()


func toggle_spawn(c: Vector2i) -> void:
	if not _in(c):
		return
	_push_undo()
	var before: int = m["spawns"].size()
	m["spawns"] = (m["spawns"] as Array).filter(func(s): return not (int(s["cell"][0]) == c.x and int(s["cell"][1]) == c.y))
	if m["spawns"].size() == before:
		var ids := {}
		for s in m["spawns"]:
			ids[str(s.get("id", ""))] = true
		var n := 1
		while ids.has("sp%d" % n):
			n += 1
		m["spawns"].append({"id": "sp%d" % n, "cell": [c.x, c.y], "label": "vstup party"})
	_changed()
	_refresh_side()


func set_eye(c: Vector2i) -> void:
	eye = c
	if c.x >= 0:
		_compute_eye()
	_refresh_side()
	grid.queue_redraw()


func _compute_eye() -> void:
	if not _in(eye):
		eye = Vector2i(-1, -1)
		return
	var g := TacticalGrid.from_data(MapData.grid_data(m))
	var o := Vector2(eye) + Vector2(0.5, 0.5)
	_eye_poly = Vision.polygon(g, o)
	_eye_cells = Vision.visible_from(g, eye)


# --- Podklad: nahrání a zarovnání --------------------------------------------------------------

func pick_file(keep_walls: bool) -> void:
	FilePicker.open(self, IMPORT_ACCEPT, PackedStringArray(IMPORT_FILTERS), func(fname: String, bytes: PackedByteArray):
		if keep_walls and MapImport.kind_of(fname, bytes) == "image":
			load_image_bytes(bytes, true)
		else:
			import_file(fname, bytes))


func import_file(fname: String, bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		_status("Soubor je prázdný nebo nejde přečíst.")
		return
	_status("Zpracovávám %s…" % fname)
	await get_tree().process_frame
	match MapImport.kind_of(fname, bytes):
		"image":
			load_image_bytes(bytes, false)
		"uvtt":
			import_uvtt(bytes.get_string_from_utf8())
		"zip":
			import_zip(bytes)
		_:
			_status("Neznámý soubor: podporované jsou obrázky (PNG, JPEG, WebP), Universal VTT (.dd2vtt, .uvtt) a balíček .zip.")


func load_image_bytes(bytes: PackedByteArray, keep: bool) -> bool:
	var img := MapImport.load_image(bytes)
	if img == null:
		_status("Obrázek nejde načíst (podporované jsou PNG, JPEG a WebP).")
		return false
	_begin_pending(img, keep)
	if not keep:
		# Odhad: obrázek přes současnou šířku mapy; DM pak zarovná tahem přes políčka.
		var cpx := maxf(8.0, float(img.get_width()) / maxi(1, _cols()))
		m["grid"]["cell_px"] = snappedf(cpx, 0.01)
		m["grid"]["offset_px"] = [0.0, 0.0]
		var fc := MapImport.fit_counts(img.get_width(), img.get_height(), cpx, Vector2.ZERO)
		_resize_data(fc.x, fc.y)
	_changed()
	grid.center_map()
	set_tool("grid")
	_status("Obrázek %d × %d px načten. Zarovnej mřížku a potvrď „Použít obrázek“." % [img.get_width(), img.get_height()])
	return true


func _begin_pending(img: Image, keep: bool) -> void:
	_push_undo()
	if pending_image == null:
		_prev_background = m.get("background")
		_prev_grid = (m["grid"] as Dictionary).duplicate(true)
	pending_image = img
	pending_keep = keep
	var tex_img := img.duplicate() as Image
	tex_img.generate_mipmaps()
	grid.bg_override = ImageTexture.create_from_image(tex_img)
	m["background"] = {"asset_id": "", "pending": true}


func cancel_pending_image() -> void:
	if pending_image == null:
		return
	pending_image = null
	grid.bg_override = null
	m["background"] = _prev_background
	if not _prev_grid.is_empty():
		m["grid"] = _prev_grid.duplicate(true)
	_changed()
	_refresh_side()
	_status("Nový obrázek zahozen.")


func apply_pending_image(done: Callable = Callable()) -> void:
	# Zmenšit (max. 100 px/políčko, 4096 px), převést do WebP a nahrát na server; pak je podklad mapy.
	if pending_image == null:
		return
	busy = "nahrávám obrázek…"
	_status("Připravuji obrázek…")
	await get_tree().process_frame
	var res := MapImport.finalize(pending_image, m["grid"], big_images)
	var bytes: PackedByteArray = res["bytes"]
	_status("Nahrávám obrázek (%d kB)…" % (bytes.size() / 1024))
	var ac := AssetCache.get_shared()
	var on_prog := func(sent: int, total: int):
		_status("Nahrávám obrázek… %d %%" % int(100.0 * sent / maxi(1, total)))
	ac.upload_progress.connect(on_prog)
	ac.upload(str(cs.campaign.get("id", "")), bytes, func(ok: bool, id_or_msg: String, _info: Dictionary):
		if ac.upload_progress.is_connected(on_prog):
			ac.upload_progress.disconnect(on_prog)
		busy = ""
		if not ok:
			_status("Nahrání selhalo: " + id_or_msg)
			if done.is_valid():
				done.call(false)
			return
		_push_undo()
		pending_image = null
		grid.bg_override = null
		m["background"] = {"asset_id": id_or_msg, "mime": str(res["mime"]), "width_px": int(res["width"]), "height_px": int(res["height"])}
		m["grid"]["cell_px"] = res["grid"]["cell_px"]
		m["grid"]["offset_px"] = res["grid"]["offset_px"]
		_changed()
		_refresh_side()
		_status("Obrázek nahrán (%d × %d px, políčko %.1f px). Teď obkresli zdi a dveře." % [int(res["width"]), int(res["height"]), float(res["grid"]["cell_px"])])
		if done.is_valid():
			done.call(true))


func import_uvtt(text: String) -> bool:
	var r := MapImport.parse_uvtt(text)
	if not bool(r.get("ok", false)):
		_status(str(r.get("error", "Soubor nejde načíst.")))
		return false
	var img := MapImport.load_image(r["image_bytes"])
	if img == null:
		_status("Obrázek v souboru nejde načíst.")
		return false
	_begin_pending(img, true)
	m["grid"]["cell_px"] = r["cell_px"]
	m["grid"]["offset_px"] = r["offset_px"]
	m["grid"]["cols"] = r["cols"]
	m["grid"]["rows"] = r["rows"]
	m["walls"] = r["walls"]
	m["light"] = r["light"]
	m["regions"] = MapData.empty_regions()
	for k in ["revealed", "explored"]:
		m["vision"][k] = []
	_resize_data(int(r["cols"]), int(r["rows"]))
	sel_wall = ""
	_changed()
	grid.center_map()
	set_tool("grid")
	var msg := "Universal VTT: %d × %d políček, %d zdí a dveří (z toho %d dveří). Zkontroluj mřížku a potvrď „Použít obrázek“." % [
		int(r["cols"]), int(r["rows"]), (r["walls"] as Array).size(), int(r["doors"])]
	var nl: int = r["light"]["sources"].size()
	if nl > 0:
		msg += " Světel: %d, okolí: %s (nástroj Světla)." % [nl, str(LightMap.AMBIENT_NAMES[r["light"]["ambient"]]).to_lower()]
	if (r["ignored"] as Array).size() > 0:
		msg += " Přeskočeno: " + ", ".join(r["ignored"]) + "."
	_status(msg)
	return true


func import_zip(bytes: PackedByteArray) -> void:
	var r := MapImport.import_zip(bytes)
	if not bool(r.get("ok", false)):
		_status(str(r.get("error", "Balíček nejde načíst.")))
		return
	var nm := MapData.normalize(r["map"])
	nm["background"] = null
	var errs := ContentValidator.validate_map(nm)
	if errs.size() > 0:
		_status("Neplatná mapa v balíčku: " + "; ".join(errs.slice(0, 3)))
		return
	_push_undo()
	nm["id"] = str(m.get("id", ""))
	m = nm
	pending_image = null
	grid.bg_override = null
	name_e.text = str(m.get("name", ""))
	blank_color = Color.html(str(m.get("blank", {}).get("color", MapData.BLANK_COLOR)))
	sel_wall = ""
	sel_obj = ""
	sel_area = ""
	var ib: PackedByteArray = r.get("image_bytes", PackedByteArray())
	_changed()
	grid.center_map()
	_refresh_side()
	if ib.is_empty():
		_status("Balíček načten (bez obrázku).")
		return
	busy = "nahrávám obrázek…"
	AssetCache.get_shared().upload(str(cs.campaign.get("id", "")), ib, func(ok: bool, id_or_msg: String, info: Dictionary):
		busy = ""
		if not ok:
			_status("Balíček načten, ale obrázek se nenahrál: " + id_or_msg)
			return
		m["background"] = {"asset_id": id_or_msg, "mime": str(info.get("mime", AssetStore.sniff_mime(ib))),
			"width_px": int(info["width_px"]), "height_px": int(info["height_px"])}
		_changed()
		_status("Balíček načten i s obrázkem."))


func export_zip() -> void:
	var out := export_map()
	var ib := PackedByteArray()
	var bg = out.get("background")
	if bg is Dictionary and str(bg.get("asset_id", "")) != "":
		var p := AssetCache.get_shared().local_path(str(bg["asset_id"]))
		if p != "":
			ib = FileAccess.get_file_as_bytes(p)
	var bytes := MapImport.export_zip(out, ib)
	if bytes.is_empty():
		_status("Balíček nejde vytvořit.")
		return
	var fname := str(out.get("name", "mapa")).validate_filename().replace(" ", "_") + ".zip"
	FilePicker.save(self, fname, bytes, "application/zip", func(ok, msg):
		_status(("Uloženo: " + str(msg)) if ok else str(msg)))


# --- Vstup z mapy -------------------------------------------------------------------------------

func _wp(sp: Vector2) -> Vector2:
	return (sp - grid.cam) / grid.zoom / float(GridView.CELL)


func _sp(p: Vector2) -> Vector2:
	return grid.world_to_screen(p * GridView.CELL)


func _img_px(sp: Vector2) -> Vector2:
	return _wp(sp) * float(m["grid"].get("cell_px", 64.0)) + MapData.pt(m["grid"].get("offset_px", [0, 0]))


func _snap(p: Vector2) -> Vector2:
	var out: Vector2
	if Input.is_key_pressed(KEY_ALT):
		out = (p * 100.0).round() / 100.0
	else:
		var step := 0.5 if Input.is_key_pressed(KEY_SHIFT) else 1.0
		out = (p / step).round() * step
	var v = _vertex_near(_sp(p), PICK_PX)
	if v != null and _sp(v).distance_to(_sp(p)) < _sp(out).distance_to(_sp(p)):
		out = v
	return out.clamp(Vector2.ZERO, Vector2(_cols(), _rows()))


func _vertex_near(sp: Vector2, px: float):
	var best = null
	var bd := px
	for wd in m["walls"]:
		for k in ["a", "b"]:
			var p := MapData.pt(wd[k])
			var d := _sp(p).distance_to(sp)
			if d < bd:
				bd = d
				best = p
	return best


func _wall_near(sp: Vector2, px: float, doors_only: bool = false, no_doors: bool = false) -> String:
	var best := ""
	var bd := px
	for wd in m["walls"]:
		var door := MapData.is_door(wd)
		if (doors_only and not door) or (no_doors and door):
			continue
		var d := TacticalGrid.seg_dist(sp, _sp(MapData.pt(wd["a"])), _sp(MapData.pt(wd["b"])))
		if d < bd:
			bd = d
			best = str(wd.get("id", ""))
	return best


func _cell_at(sp: Vector2) -> Vector2i:
	var p := _wp(sp)
	return Vector2i(floori(p.x), floori(p.y))


func _on_grid_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed and Input.is_key_pressed(KEY_SPACE):
			return
		if not mb.pressed and grid._dragging:
			return
		grid.grab_focus()
		if mb.pressed:
			press(mb.position)
		else:
			release(mb.position)
		grid.accept_event()
	elif ev is InputEventMouseMotion:
		motion((ev as InputEventMouseMotion).position)
	elif ev is InputEventKey and ev.pressed:
		if _key(ev as InputEventKey):
			grid.accept_event()


func _on_cell_clicked(_c: Vector2i, button: int) -> void:
	# Pravé tlačítko (bez tažení): ukončí čáru, zruší rozpracované.
	if button == MOUSE_BUTTON_RIGHT:
		_finish()


func _finish() -> void:
	_poly.clear()
	_room_from = null
	_door_from = null
	_align_from = null
	grid.queue_redraw()


func press(sp: Vector2) -> void:
	var p := _wp(sp)
	var c := _cell_at(sp)
	match tool:
		"grid":
			if m.get("background") is Dictionary:
				_align_from = _img_px(sp)
				_align_to = _align_from
		"walls":
			var s := _snap(p)
			match wall_mode:
				"line":
					_line_click(s)
				"room":
					_room_from = s
				"edit":
					var v = _vertex_near(sp, PICK_PX)
					if v != null:
						_push_undo()
						_drag_vertex = v
						_drag_refs.clear()
						var walls: Array = m["walls"]
						for i in walls.size():
							for k in ["a", "b"]:
								if MapData.pt(walls[i][k]).distance_to(v) < 1e-4:
									_drag_refs.append([i, k])
					else:
						sel_wall = _wall_near(sp, PICK_PX)
						_refresh_side()
		"doors":
			var did := _wall_near(sp, PICK_PX, true)
			if did != "":
				sel_wall = did
				_refresh_side()
			else:
				var wid := _wall_near(sp, PICK_PX, false, true)
				if wid != "":
					place_door_on_wall(wid, p)
				else:
					_door_from = _snap(p)
		"terrain":
			_push_undo()
			_begin_regions()
			_painting = true
			paint_terrain(c)
			_refresh_view()
		"areas":
			if _area(sel_area).is_empty():
				_status("Nejdřív vyber nebo vytvoř oblast.")
				return
			_push_undo()
			_painting = true
			paint_area(c)
		"traps":
			place_object(c)
		"spawns":
			toggle_spawn(c)
		"light":
			var lid := _light_near(sp)
			if lid != "":
				_push_undo()
				sel_light = lid
				_drag_light = true
			else:
				add_light(p)
			_refresh_side()
		"vision":
			if _in(c):
				set_eye(c)
	grid.queue_redraw()


func _line_click(s: Vector2) -> void:
	# Lomená čára: každý další bod přidá zeď; klik na první bod čáru uzavře, na poslední ji ukončí.
	if _poly.is_empty():
		_poly.append(s)
		return
	var last: Vector2 = _poly[_poly.size() - 1]
	if s.distance_to(last) < 1e-4:
		_poly.clear()
		return
	_push_undo()
	add_wall(last, s, wall_kind)
	_changed()
	if _poly.size() >= 2 and s.distance_to(_poly[0]) < 1e-4:
		_poly.clear()
	else:
		_poly.append(s)
	_refresh_side()


func motion(sp: Vector2) -> void:
	var p := _wp(sp)
	_mouse_in = true
	_cursor = _snap(p) if tool in ["walls", "doors"] else p
	var c := _cell_at(sp)
	var held := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	match tool:
		"grid":
			if _align_from != null and held:
				_align_to = _img_px(sp)
		"walls":
			if _drag_vertex != null and held:
				var np := _snap(p)
				var walls: Array = m["walls"]
				for r in _drag_refs:
					walls[r[0]][r[1]] = [snappedf(np.x, 0.001), snappedf(np.y, 0.001)]
				_drag_vertex = np
				_refresh_view()
		"terrain":
			if _painting and held:
				paint_terrain(c)
				_refresh_view()
		"areas":
			if _painting and held:
				paint_area(c)
		"light":
			if _drag_light and held:
				var l := _light(sel_light)
				if not l.is_empty():
					var np2 := p if Input.is_key_pressed(KEY_SHIFT) else (p * 2.0).round() / 2.0
					np2 = np2.clamp(Vector2(0.01, 0.01), Vector2(_cols() - 0.01, _rows() - 0.01))
					l["pos"] = [snappedf(np2.x, 0.01), snappedf(np2.y, 0.01)]
					_changed()
	if _in(c) and busy == "":
		var info := "(%d, %d)" % [c.x, c.y]
		for a in m["areas"]:
			for ac in a.get("cells", []):
				if int(ac[0]) == c.x and int(ac[1]) == c.y:
					info += " · " + str(a.get("name", ""))
		if tool == "grid" and m.get("background") is Dictionary:
			var ip := _img_px(sp)
			info += " · obrázek %d, %d px" % [roundi(ip.x), roundi(ip.y)]
		size_l.tooltip_text = info
	grid.queue_redraw()


func release(sp: Vector2) -> void:
	var p := _wp(sp)
	match tool:
		"grid":
			if _align_from != null:
				var to := _img_px(sp)
				if to.distance_to(_align_from) > 6.0:
					align_drag(_align_from, to)
				_align_from = null
		"walls":
			if wall_mode == "room" and _room_from != null:
				add_room(_room_from, _snap(p), wall_kind)
				_room_from = null
			if _drag_vertex != null:
				_drag_vertex = null
				_drag_refs.clear()
				m["walls"] = (m["walls"] as Array).filter(func(wd): return MapData.pt(wd["a"]).distance_to(MapData.pt(wd["b"])) > 0.01)
				_changed()
		"doors":
			if _door_from != null:
				var e := _snap(p)
				if e.distance_to(_door_from) > 0.2:
					_push_undo()
					sel_wall = add_wall(_door_from, e, "door", "closed")
					_changed()
					_refresh_side()
				_door_from = null
		"light":
			_drag_light = false
		"terrain", "areas":
			if _painting:
				_painting = false
				_reg = {}
				_changed()
				_refresh_side()
	grid.queue_redraw()


func _key(k: InputEventKey) -> bool:
	var ctrl := k.ctrl_pressed or k.meta_pressed
	if ctrl and k.keycode == KEY_Z:
		if k.shift_pressed:
			redo()
		else:
			undo()
		return true
	if ctrl and k.keycode == KEY_Y:
		redo()
		return true
	if ctrl and k.keycode == KEY_S:
		save()
		return true
	match k.keycode:
		KEY_ESCAPE:
			if not _poly.is_empty() or _room_from != null or _door_from != null or _align_from != null:
				_finish()
			else:
				sel_wall = ""
				sel_obj = ""
				set_eye(Vector2i(-1, -1))
			return true
		KEY_DELETE, KEY_BACKSPACE:
			if tool == "light":
				delete_light(sel_light)
				return true
			if sel_wall != "":
				delete_wall(sel_wall)
				return true
			if sel_obj != "":
				delete_object(sel_obj)
				return true
	if tool == "grid" and m.get("background") is Dictionary:
		var step := 0.1 if k.shift_pressed else 1.0
		var off := MapData.pt(m["grid"]["offset_px"])
		var cpx := float(m["grid"]["cell_px"])
		match k.keycode:
			KEY_LEFT:
				set_grid(cpx, off + Vector2(-step, 0))
			KEY_RIGHT:
				set_grid(cpx, off + Vector2(step, 0))
			KEY_UP:
				set_grid(cpx, off + Vector2(0, -step))
			KEY_DOWN:
				set_grid(cpx, off + Vector2(0, step))
			KEY_PLUS, KEY_EQUAL, KEY_KP_ADD:
				set_grid(cpx + 0.1, off)
			KEY_MINUS, KEY_KP_SUBTRACT:
				set_grid(cpx - 0.1, off)
			_:
				return false
		_refresh_side()
		return true
	return false


func _unhandled_key_input(ev: InputEvent) -> void:
	var k := ev as InputEventKey
	if k == null or not k.pressed:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	var ctrl := k.ctrl_pressed or k.meta_pressed
	if (ctrl and k.keycode in [KEY_Z, KEY_Y, KEY_S]) or k.keycode == KEY_ESCAPE:
		_key(k)
		get_viewport().set_input_as_handled()


# --- Kreslení nad mapou -------------------------------------------------------------------------

func _draw_extra(gv: GridView) -> void:
	var cz := GridView.CELL * gv.zoom
	# Oblasti, spawny, výběr objektu
	for a in m["areas"]:
		var sel := str(a.get("id", "")) == sel_area
		if not sel and tool != "areas":
			continue
		var col := Color(0.4, 0.8, 1.0, 0.85) if sel else Color(0.4, 0.8, 1.0, 0.35)
		var cells: Array = a.get("cells", [])
		for c in cells:
			gv.draw_rect(gv.cell_rect(Vector2i(int(c[0]), int(c[1]))), Color(col.r, col.g, col.b, 0.22 if sel else 0.08))
		if cells.size() > 0:
			var c0: Array = cells[0]
			gv.text_at(gv.cell_rect(Vector2i(int(c0[0]), int(c0[1]))).position + Vector2(2, 14), str(a.get("name", "")), 13, col)
	for s in m["spawns"]:
		var r2 := gv.cell_rect(Vector2i(int(s["cell"][0]), int(s["cell"][1])))
		gv.draw_circle(r2.get_center(), r2.size.x * 0.22, Color(0.3, 0.9, 0.4, 0.85))
		gv.text_at(r2.get_center() + Vector2(-4, 5), "S", 13, Color.BLACK)
	if sel_obj != "":
		var o := _obj(sel_obj)
		if not o.is_empty():
			gv.draw_rect(gv.cell_rect(Vector2i(int(o["cell"][0]), int(o["cell"][1]))), Color(1, 0.85, 0.3), false, 3.0)
	match tool:
		"grid":
			_draw_alignment(gv)
		"walls", "doors":
			_draw_wall_tools(gv, cz)
		"terrain", "areas":
			if _mouse_in:
				var c := Vector2i(floori(_cursor.x), floori(_cursor.y))
				var r := (brush_size - 1) / 2 if tool == "terrain" else 0
				var rr := Rect2(_sp(Vector2(c.x - r, c.y - r)), Vector2(r * 2 + 1, r * 2 + 1) * cz)
				gv.draw_rect(rr, Color(1, 1, 1, 0.8) if not brush_erase else Color(1, 0.4, 0.4, 0.8), false, 2.0)
		"light":
			for l in m["light"]["sources"]:
				var lp := _sp(MapData.pt(l["pos"]))
				var lc := Color.html(str(l["color"]))
				gv.draw_circle(lp, maxf(6.0, cz * 0.2), Color(0, 0, 0, 0.7))
				gv.draw_circle(lp, maxf(4.0, cz * 0.14), lc if bool(l["on"]) else Color(0.4, 0.4, 0.4))
				if str(l["id"]) == sel_light:
					gv.draw_arc(lp, maxf(9.0, cz * 0.3), 0, TAU, 32, Color(1, 0.85, 0.3), 2.0)
					gv.draw_arc(lp, (int(l["bright"]) / 5.0 + 0.5) * cz, 0, TAU, 72, Color(lc, 0.7), 1.5)
					gv.draw_arc(lp, (int(l["dim"]) / 5.0 + 0.5) * cz, 0, TAU, 72, Color(lc, 0.35), 1.5)
		"vision":
			_draw_eye(gv, cz)
	# Okraj mapy (editor ukazuje i obrázek mimo mřížku)
	gv.draw_rect(Rect2(_sp(Vector2.ZERO), Vector2(_cols(), _rows()) * cz), Color(1.0, 0.72, 0.3, 0.9), false, 2.0)


func _draw_alignment(gv: GridView) -> void:
	if not (m.get("background") is Dictionary):
		return
	var isz := image_size()
	var cpx := float(m["grid"].get("cell_px", 64.0))
	var off := MapData.pt(m["grid"].get("offset_px", [0, 0]))
	if isz.x <= 0 or cpx < 2.0:
		return
	# Čáry mřížky přes celý obrázek (i mimo mapu), aby šlo porovnat s mřížkou v obrázku.
	var k0 := Vector2i(floori(-off.x / cpx), floori(-off.y / cpx))
	var k1 := Vector2i(ceili((isz.x - off.x) / cpx), ceili((isz.y - off.y) / cpx))
	var top := _sp(Vector2(k0.x, k0.y))
	var bot := _sp(Vector2(k1.x, k1.y))
	var col := Color(0.2, 0.95, 1.0, 0.55)
	if k1.x - k0.x < 400 and k1.y - k0.y < 400:
		for x in range(k0.x, k1.x + 1):
			var sx := _sp(Vector2(x, 0)).x
			gv.draw_line(Vector2(sx, top.y), Vector2(sx, bot.y), col, 1.0)
		for y in range(k0.y, k1.y + 1):
			var sy := _sp(Vector2(0, y)).y
			gv.draw_line(Vector2(top.x, sy), Vector2(bot.x, sy), col, 1.0)
	# Rozpracovaný tah: obdélník rozdělený na N × M
	if _align_from != null:
		var a := _sp((_align_from - off) / cpx)
		var b := _sp((_align_to - off) / cpx)
		var r := Rect2(a, b - a).abs()
		gv.draw_rect(r, Color(1, 0.85, 0.2, 0.12))
		for i in range(1, align_n):
			var x2 := r.position.x + r.size.x * i / align_n
			gv.draw_line(Vector2(x2, r.position.y), Vector2(x2, r.end.y), Color(1, 0.85, 0.2, 0.8), 1.0)
		for j in range(1, align_m):
			var y2 := r.position.y + r.size.y * j / align_m
			gv.draw_line(Vector2(r.position.x, y2), Vector2(r.end.x, y2), Color(1, 0.85, 0.2, 0.8), 1.0)
		gv.draw_rect(r, Color(1, 0.85, 0.2), false, 2.0)
		var pxc := ((r.size.x / align_n + r.size.y / align_m) / 2.0) / gv.zoom / GridView.CELL * cpx
		gv.text_at(r.end + Vector2(6, 0), "%d × %d políček · %.1f px" % [align_n, align_m, pxc], 14, Color(1, 0.9, 0.4))


func _draw_wall_tools(gv: GridView, cz: float) -> void:
	var lw := maxf(2.0, cz * 0.06)
	# Vybraná zeď / dveře
	var wd := MapData.find_wall(m["walls"], sel_wall)
	if not wd.is_empty():
		gv.draw_line(_sp(MapData.pt(wd["a"])), _sp(MapData.pt(wd["b"])), Color(1, 0.9, 0.2), lw + 4.0, true)
	if tool == "walls" and wall_mode == "edit":
		for w2 in m["walls"]:
			for k in ["a", "b"]:
				var p := _sp(MapData.pt(w2[k]))
				gv.draw_rect(Rect2(p - Vector2(4, 4), Vector2(8, 8)), Color(1, 1, 1, 0.9), false, 1.5)
	# Rozpracovaná lomená čára
	if tool == "walls" and _poly.size() > 0:
		var col: Color = GridView.WALL_COLORS.get(wall_kind, Color.WHITE)
		for i in range(_poly.size() - 1):
			gv.draw_line(_sp(_poly[i]), _sp(_poly[i + 1]), col, lw, true)
		if _mouse_in:
			gv.draw_dashed_line(_sp(_poly[_poly.size() - 1]), _sp(_cursor), col, lw * 0.7, 8.0)
		gv.draw_circle(_sp(_poly[0]), maxf(5.0, cz * 0.08), Color(1, 1, 1, 0.8))
	if tool == "walls" and _room_from != null and _mouse_in:
		var r := Rect2(_sp(_room_from), _sp(_cursor) - _sp(_room_from)).abs()
		gv.draw_rect(r, GridView.WALL_COLORS.get(wall_kind, Color.WHITE), false, lw)
	if tool == "doors" and _door_from != null and _mouse_in:
		gv.draw_line(_sp(_door_from), _sp(_cursor), GridView.WALL_COLORS["door"], lw, true)
	if tool == "doors" and _door_from == null and _mouse_in:
		# Náhled: kde by na zdi pod kurzorem vznikly dveře
		var wid := _wall_near(gv.get_local_mouse_position(), PICK_PX, false, true)
		if wid != "":
			var w3 := MapData.find_wall(m["walls"], wid)
			var span := door_span(MapData.pt(w3["a"]), MapData.pt(w3["b"]), _wp(gv.get_local_mouse_position()))
			if span.size() == 2:
				gv.draw_line(_sp(span[0]), _sp(span[1]), Color(1, 0.6, 0.2, 0.75), lw + 4.0, true)
	# Kurzor přichycení
	if _mouse_in and (tool == "doors" or wall_mode != "edit" or _drag_vertex != null):
		gv.draw_circle(_sp(_cursor), maxf(3.5, cz * 0.06), Color(1, 1, 1, 0.9))


func _draw_eye(gv: GridView, cz: float) -> void:
	if eye.x < 0:
		return
	var w := _cols()
	for i in _eye_cells.size():
		if _eye_cells[i] == 0:
			gv.draw_rect(Rect2(_sp(Vector2(i % w, i / w)), Vector2(cz, cz)), Color(0, 0, 0, 0.45))
	if _eye_poly.size() >= 3:
		var sp := PackedVector2Array()
		for p in _eye_poly:
			sp.append(_sp(p))
		sp.append(sp[0])
		gv.draw_polyline(sp, Color(1, 0.9, 0.3, 0.9), 2.0, true)
	var c := _sp(Vector2(eye) + Vector2(0.5, 0.5))
	gv.draw_circle(c, cz * 0.28, Color(1, 0.9, 0.3))
	gv.draw_circle(c, cz * 0.12, Color(0.1, 0.1, 0.1))


# --- Odchod ---------------------------------------------------------------------------------------

func _on_close() -> void:
	if not dirty and pending_image == null:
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
