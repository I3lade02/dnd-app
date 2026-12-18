# world_view.gd – záložka „Svět“ (kap. 9): mapa světa s piny lokací. DM: vytvoří / přegeneruje terén, maluje
# terén štětcem, přidává a upravuje piny (název, druh, odkaz do wiki, bezpečné místo, poznámka, odkrytí hráčům),
# změny uloží (wm.world_save); odkrytí pinu jde i hned (wm.pin_reveal). Hráč vidí odkryté piny a terén kolem nich,
# klik na pin ukáže detail a odkaz do wiki.
class_name WorldView
extends HBoxContainer

signal send(t: String, p: Dictionary)
signal open_wiki(wiki_id: String)

var cs: ClientState
var map: WorldMap
var side: VBoxContainer
var w: Dictionary = {}          # pracovní kopie (DM)
var tool := "select"            # select | pin | paint
var terrain := "f"
var brush_r := 0
var dirty := false
var _src_ver := ""


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)


func _ready() -> void:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size = Vector2(300, 0)
	side = VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override("separation", 6)
	sc.add_child(side)
	add_child(sc)
	map = WorldMap.new()
	map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map.custom_minimum_size = Vector2(400, 480)
	map.cell_pressed.connect(_on_press)
	map.cell_dragged.connect(_on_drag)
	add_child(map)
	refresh()


func refresh() -> void:
	if side == null:
		return
	var src: Dictionary = cs.campaign.get("world", {})
	var ver := str(hash(JSON.stringify(src)))
	# DM s neuloženými změnami: pracovní kopii nepřepisovat.
	if not (cs.is_dm() and dirty) and ver != _src_ver:
		w = src.duplicate(true)
		_src_ver = ver
		if not w.is_empty() and not w.has("pins"):
			w["pins"] = {}
	map.world = w
	map.dm = cs.is_dm()
	map.brush = brush_r if cs.is_dm() and tool == "paint" else -1
	if not map._centered:
		map.center()
	map.queue_redraw()
	_refresh_side()


func _refresh_side() -> void:
	UITheme.clear(side)
	side.add_child(UITheme.label("MAPA SVĚTA", 13, UISkin.ACCENT))
	if w.is_empty():
		if cs.is_dm():
			side.add_child(UITheme.label("Kampaň zatím nemá mapu světa.", 14, UISkin.TEXT_DIM))
			side.add_child(_new_world_box())
		else:
			side.add_child(UITheme.label("DM zatím mapu světa nevytvořil.", 14, UISkin.TEXT_DIM))
		return
	if cs.is_dm():
		_dm_tools()
	var pin: Dictionary = w.get("pins", {}).get(map.selected_pin, {})
	if not pin.is_empty():
		side.add_child(HSeparator.new())
		if cs.is_dm():
			_pin_editor(pin)
		else:
			_pin_info(pin)
	# Seznam lokací
	side.add_child(HSeparator.new())
	side.add_child(UITheme.label("LOKACE", 13, UISkin.ACCENT))
	var pins: Array = w.get("pins", {}).values()
	pins.sort_custom(func(a, b): return str(a.get("name", "")) < str(b.get("name", "")))
	for p in pins:
		var b := Button.new()
		b.text = "%s%s (%s)" % [str(p.get("name", "")), "" if bool(p.get("revealed", false)) or not cs.is_dm() else " •",
			str(WestMarches.PIN_KINDS.get(str(p.get("kind", "")), ""))]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func():
			map.selected_pin = str(p["id"])
			var c: Array = p.get("cell", [0, 0])
			map.cam = map.size / 2.0 - (Vector2(int(c[0]), int(c[1])) + Vector2(0.5, 0.5)) * WorldMap.CELL * map.zoom
			map.queue_redraw()
			_refresh_side())
		side.add_child(b)
	if pins.is_empty():
		side.add_child(UITheme.label("Zatím žádná známá místa.", 13, UISkin.TEXT_DIM))
	elif cs.is_dm():
		side.add_child(UITheme.label("• = hráči zatím neznají", 11, UISkin.TEXT_DIM))


func _new_world_box() -> Control:
	var v := VBoxContainer.new()
	var ws := _spin(8, 120, 40)
	var hs := _spin(8, 120, 26)
	v.add_child(UITheme.hbox([UITheme.label("Velikost", 13), ws, UITheme.label("×", 13), hs]))
	v.add_child(UITheme.button("Vytvořit mapu světa", func():
		w = WestMarches.default_world(randi() & 0x7fffffff, int(ws.value), int(hs.value))
		dirty = true
		map.world = w
		map._centered = false
		map.center()
		_refresh_side(), "Vygeneruje terén (pak ho můžeš přemalovat) a uloží až tlačítkem Uložit"))
	return v


func _dm_tools() -> void:
	var tf := HFlowContainer.new()
	for t in [["select", "Vybrat"], ["pin", "+ Pin"], ["paint", "Terén"]]:
		var b := UITheme.button(t[1], func():
			tool = t[0]
			map.brush = brush_r if tool == "paint" else -1
			_refresh_side())
		if tool == t[0]:
			b.add_theme_color_override("font_color", UISkin.ACCENT)
		tf.add_child(b)
	side.add_child(tf)
	if tool == "paint":
		var pf := HFlowContainer.new()
		for k in WestMarches.TERRAINS:
			var b2 := Button.new()
			b2.text = str(WestMarches.TERRAINS[k])
			b2.icon = _swatch(WorldMap.COLORS[k])
			if terrain == k:
				b2.add_theme_color_override("font_color", UISkin.ACCENT)
			b2.pressed.connect(func():
				terrain = k
				_refresh_side())
			pf.add_child(b2)
		side.add_child(pf)
		var bs := OptionButton.new()
		for it in [["1 buňka", 0], ["3×3", 1], ["5×5", 2]]:
			bs.add_item(it[0])
		bs.select(brush_r)
		bs.item_selected.connect(func(i):
			brush_r = i
			map.brush = i)
		side.add_child(UITheme.hbox([UITheme.label("Štětec:", 13), bs]))
	elif tool == "pin":
		side.add_child(UITheme.label("Klikni na mapu, kam pin umístit.", 13, UISkin.TEXT_DIM))
	var row := HFlowContainer.new()
	var save := UITheme.button("Uložit%s" % (" *" if dirty else ""), func():
		send.emit("wm.world_save", {"world": w})
		dirty = false
		_refresh_side())
	if dirty:
		save.add_theme_color_override("font_color", UISkin.ACCENT)
	row.add_child(save)
	if dirty:
		row.add_child(UITheme.button("Zahodit změny", func():
			dirty = false
			_src_ver = ""
			refresh()))
	row.add_child(UITheme.button("Nový terén…", func(): _regen_dialog()))
	side.add_child(row)


func _regen_dialog() -> void:
	var d := ConfirmationDialog.new()
	d.title = "Nový terén"
	d.dialog_text = "Vygenerovat nový terén? Piny zůstanou, ruční úpravy terénu se ztratí."
	d.ok_button_text = "Vygenerovat"
	d.cancel_button_text = "Zrušit"
	d.confirmed.connect(func():
		var nw := WestMarches.default_world(randi() & 0x7fffffff, int(w.get("width", 40)), int(w.get("height", 26)))
		w["terrain"] = nw["terrain"]
		w["seed"] = nw["seed"]
		dirty = true
		map.queue_redraw()
		_refresh_side())
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered()


func _pin_editor(pin: Dictionary) -> void:
	var pid := str(pin.get("id", ""))
	side.add_child(UITheme.label("PIN", 13, UISkin.ACCENT))
	var ne := UITheme.line_edit("název")
	ne.text = str(pin.get("name", ""))
	ne.text_changed.connect(func(t):
		pin["name"] = t
		_mark())
	side.add_child(ne)
	var kb := OptionButton.new()
	for k in WestMarches.PIN_KINDS:
		kb.add_item(str(WestMarches.PIN_KINDS[k]))
		kb.set_item_metadata(kb.item_count - 1, k)
		if str(pin.get("kind", "poi")) == k:
			kb.select(kb.item_count - 1)
	kb.item_selected.connect(func(i):
		pin["kind"] = kb.get_item_metadata(i)
		_mark())
	side.add_child(UITheme.hbox([UITheme.label("Druh:", 13), kb]))
	var wb := OptionButton.new()
	wb.add_item("– bez odkazu do wiki –")
	wb.set_item_metadata(0, "")
	var wiki: Dictionary = cs.campaign.get("wiki", {})
	var ids: Array = wiki.keys()
	ids.sort_custom(func(a, b): return str(wiki[a].get("title", "")) < str(wiki[b].get("title", "")))
	for wid in ids:
		wb.add_item(str(wiki[wid].get("title", wid)))
		wb.set_item_metadata(wb.item_count - 1, wid)
		if str(pin.get("wiki_id", "")) == wid:
			wb.select(wb.item_count - 1)
	wb.item_selected.connect(func(i):
		pin["wiki_id"] = str(wb.get_item_metadata(i))
		_mark())
	side.add_child(UITheme.hbox([UITheme.label("Wiki:", 13), wb]))
	var safe := CheckBox.new()
	safe.text = "Bezpečné místo (osada, tábor)"
	safe.button_pressed = bool(pin.get("safe", false))
	safe.toggled.connect(func(v):
		pin["safe"] = v
		_mark())
	side.add_child(safe)
	var rev := CheckBox.new()
	rev.text = "Hráči ho znají (odkryto)"
	rev.button_pressed = bool(pin.get("revealed", false))
	rev.toggled.connect(func(v):
		pin["revealed"] = v
		# Uložený pin se odkryje hned (bez čekání na Uložit).
		if cs.campaign.get("world", {}).get("pins", {}).has(pid):
			send.emit("wm.pin_reveal", {"pin_id": pid, "revealed": v})
		else:
			_mark()
		map.queue_redraw())
	side.add_child(rev)
	var note := TextEdit.new()
	note.text = str(pin.get("dm_note", ""))
	note.placeholder_text = "poznámka DM"
	note.custom_minimum_size = Vector2(0, 60)
	note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	note.text_changed.connect(func():
		pin["dm_note"] = note.text
		dirty = true)
	side.add_child(note)
	var row := HBoxContainer.new()
	if str(pin.get("wiki_id", "")) != "":
		row.add_child(UITheme.button("Otevřít ve wiki", func(): open_wiki.emit(str(pin["wiki_id"]))))
	row.add_child(UITheme.button("Smazat pin", func():
		w["pins"].erase(pid)
		map.selected_pin = ""
		_mark()
		_refresh_side()))
	side.add_child(row)


func _pin_info(pin: Dictionary) -> void:
	side.add_child(UITheme.title(str(pin.get("name", "")), 20))
	side.add_child(UITheme.label(str(WestMarches.PIN_KINDS.get(str(pin.get("kind", "")), "")) + ("  · bezpečné místo" if bool(pin.get("safe", false)) else ""), 13, UISkin.TEXT_DIM))
	if str(pin.get("wiki_id", "")) != "":
		side.add_child(UITheme.button("Co o tom víme (wiki)", func(): open_wiki.emit(str(pin["wiki_id"]))))


func _mark() -> void:
	dirty = true
	map.queue_redraw()


func _on_press(cell: Vector2i, _button: int) -> void:
	if not map.in_bounds(cell):
		return
	if not cs.is_dm() or tool == "select":
		map.selected_pin = _pin_at(cell)
		map.queue_redraw()
		_refresh_side()
		return
	if tool == "pin":
		if _pin_at(cell) != "":
			map.selected_pin = _pin_at(cell)
		else:
			var pid := "pin_%d_%d" % [int(Time.get_unix_time_from_system()), randi() % 1000]
			w["pins"][pid] = {"id": pid, "name": "Nové místo", "kind": "poi", "cell": [cell.x, cell.y], "wiki_id": "",
				"revealed": false, "safe": false, "dm_note": ""}
			map.selected_pin = pid
			tool = "select"
			_mark()
		_refresh_side()
		return
	if tool == "paint":
		_paint(cell)


func _on_drag(cell: Vector2i) -> void:
	if cs.is_dm() and tool == "paint":
		_paint(cell)


func _paint(cell: Vector2i) -> void:
	var rows: Array = w.get("terrain", [])
	for dy in range(-brush_r, brush_r + 1):
		for dx in range(-brush_r, brush_r + 1):
			var c := cell + Vector2i(dx, dy)
			if map.in_bounds(c):
				var r: String = rows[c.y]
				rows[c.y] = r.substr(0, c.x) + terrain + r.substr(c.x + 1)
	if not dirty:
		dirty = true
		_refresh_side()
	map.queue_redraw()


func _pin_at(cell: Vector2i) -> String:
	for pid in w.get("pins", {}):
		var c: Array = w["pins"][pid].get("cell", [-1, -1])
		if int(c[0]) == cell.x and int(c[1]) == cell.y:
			return pid
	return ""


func _spin(a: int, b: int, v: int) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = a
	s.max_value = b
	s.value = v
	return s


static func _swatch(c: Color) -> Texture2D:
	var img := Image.create(14, 14, false, Image.FORMAT_RGBA8)
	img.fill(c)
	return ImageTexture.create_from_image(img)
