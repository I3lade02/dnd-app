# encounter_editor.gd – encounter builder pro DM (kap. 7.1): výběr monster s filtrem podle CR a typu, rozmístění na
# mapu (klik = položit vybrané, tažení = přesun, pravé tlačítko = odebrat), pole pro družinu, živý výpočet obtížnosti
# (2024 rozpočet XP) pro postavy kampaně, poznámky (taktika, kdy utečou). Ukládá se přes dm.save_encounter.
class_name EncounterEditor
extends Control

signal save_encounter(en: Dictionary)
signal close

const CR_ORDER := ["0", "1/8", "1/4", "1/2", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16", "17"]

var cs: ClientState
var db: ContentDB
var en: Dictionary = {}
var grid: GridView
var left: VBoxContainer
var right: VBoxContainer
var status_l: Label
var map_ob: OptionButton
var name_e: LineEdit
var notes_e: TextEdit
var filter_e: LineEdit
var cr_min := 0
var cr_max := CR_ORDER.size() - 1
var to_place := ""            # monster_id čekající na umístění
var sel := -1                 # index vybraného monstra v en.monsters
var party_mode := false       # klikání nastavuje pole družiny
var party_sel: Dictionary = {}  # char_id -> bool
var manual_n := 4
var manual_lvl := 1
var dirty := false
var _drag := -1


func setup(state: ClientState, content: ContentDB, encounter_id: String) -> void:
	cs = state
	db = content
	var src: Dictionary = cs.campaign.get("encounters", {}).get(encounter_id, {})
	if src.is_empty():
		var maps: Dictionary = cs.campaign.get("maps", {})
		en = {"id": "enc_%d" % int(Time.get_unix_time_from_system()), "name": "Nový encounter",
			"map_id": str(maps.keys()[0]) if maps.size() > 0 else "", "monsters": [], "party_cells": [], "notes": ""}
	else:
		en = src.duplicate(true)
	for k in ["monsters", "party_cells"]:
		if not en.has(k):
			en[k] = []
	for chid in cs.campaign.get("characters", {}):
		var ch: Dictionary = cs.campaign["characters"][chid]
		party_sel[chid] = bool(ch.get("approved", false)) and not bool(ch.get("dead", false))
	_build()
	_rebuild_grid()
	_refresh_left()
	_refresh_right()
	dirty = false


func _ready() -> void:
	# Mapu vycentrovat až po usazení rozvržení (postranní panely mění šířku mřížky).
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(grid):
		grid.center_map()
		grid.queue_redraw()


func _exit_tree() -> void:
	if notes_e != null and notes_e.get_parent() == null:
		notes_e.free()


# --- UI ---------------------------------------------------------------------------------------

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	var top := HFlowContainer.new()
	top.add_theme_constant_override("h_separation", 6)
	top.add_child(UITheme.ghost("‹ Zpět", _on_close))
	top.add_child(UITheme.title("Encounter builder", 20))
	name_e = UITheme.line_edit("název encounteru")
	name_e.text = str(en.get("name", ""))
	name_e.custom_minimum_size = Vector2(240, 0)
	name_e.text_changed.connect(func(t):
		en["name"] = t
		dirty = true)
	top.add_child(name_e)
	top.add_child(UITheme.label("Mapa:", 14))
	map_ob = OptionButton.new()
	var maps: Dictionary = cs.campaign.get("maps", {})
	var i := 0
	for mid in maps:
		map_ob.add_item(str(maps[mid].get("name", mid)))
		map_ob.set_item_metadata(i, mid)
		if mid == str(en.get("map_id", "")):
			map_ob.select(i)
		i += 1
	map_ob.item_selected.connect(func(ix):
		en["map_id"] = str(map_ob.get_item_metadata(ix))
		dirty = true
		_rebuild_grid()
		grid.center_map())
	top.add_child(map_ob)
	var save_b := UITheme.button("Uložit", func():
		en["notes"] = notes_e.text
		save_encounter.emit(en.duplicate(true))
		dirty = false
		_status("Ukládám…"))
	save_b.theme_type_variation = "Primary"
	top.add_child(save_b)
	root.add_child(UITheme.bar(top, "Bar"))
	var mid := BoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(mid)
	left = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 4)
	var lsc := ScrollContainer.new()
	lsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lsc.add_child(left)
	var lp := UITheme.bar(lsc, "Sidebar")
	lp.custom_minimum_size = Vector2(290, 0)
	mid.add_child(lp)
	grid = GridView.new()
	grid.touch.enabled = false      # editor: prst kreslí a tahá jako myš
	grid.cs = cs
	grid.show_dm_fog = false
	grid.extra_draw = _draw_extra
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.cell_clicked.connect(_on_click)
	grid.cell_hovered.connect(_on_hover)
	grid.gui_input.connect(_on_grid_input)
	mid.add_child(grid)
	right = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	var rsc := ScrollContainer.new()
	rsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rsc.add_child(right)
	var rp := UITheme.bar(rsc, "Drawer")
	rp.custom_minimum_size = Vector2(320, 0)
	mid.add_child(rp)
	# Na telefonu je místo pod mapou vždy pro jeden z obou panelů.
	var panel := OptionButton.new()
	panel.add_item("Monstra")
	panel.add_item("Družina a obtížnost")
	panel.visible = false
	top.add_child(panel)
	var layout := func():
		var narrow := size.x < 1000
		panel.visible = narrow
		mid.vertical = narrow
		mid.move_child(grid, 0 if narrow else 1)
		lp.visible = not narrow or panel.selected == 0
		rp.visible = not narrow or panel.selected == 1
		lp.custom_minimum_size = Vector2(0, size.y * 0.4) if narrow else Vector2(290, 0)
		rp.custom_minimum_size = Vector2(0, size.y * 0.4) if narrow else Vector2(320, 0)
	panel.item_selected.connect(layout.unbind(1))
	resized.connect(layout)
	layout.call_deferred()
	notes_e = TextEdit.new()
	notes_e.text = str(en.get("notes", ""))
	notes_e.placeholder_text = "Taktika, kdy utečou, odměny…"
	notes_e.custom_minimum_size = Vector2(0, 110)
	notes_e.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	notes_e.text_changed.connect(func():
		en["notes"] = notes_e.text
		dirty = true)
	status_l = UITheme.label("Vyber monstrum a klikni na mapu. Táhni = přesun, pravé tlačítko = odebrat.", 14, UISkin.TEXT_DIM)
	root.add_child(UITheme.bar(status_l, "BarBottom"))


func _status(t: String) -> void:
	status_l.text = t


static func cr_index(cr: String) -> int:
	var i := CR_ORDER.find(cr)
	return i if i >= 0 else CR_ORDER.size() - 1


func monster_list() -> Array:
	# Monstra podle filtru (název / typ, rozsah CR), seřazená podle CR a názvu.
	var q := filter_e.text.strip_edges().to_lower() if filter_e != null else ""
	var out: Array = []
	for m in db.all("monsters"):
		var ci := cr_index(str(m.get("cr", "0")))
		if ci < cr_min or ci > cr_max:
			continue
		if q != "" and not str(m.get("name", "")).to_lower().contains(q) and not str(m.get("type", "")).to_lower().contains(q):
			continue
		out.append(m)
	out.sort_custom(func(a, b):
		var ca := cr_index(str(a.get("cr", "0")))
		var cb := cr_index(str(b.get("cr", "0")))
		return ca < cb if ca != cb else str(a.get("name", "")) < str(b.get("name", "")))
	return out


func _refresh_left() -> void:
	UITheme.clear(left)
	left.add_child(UITheme.subhead("Monstra"))
	if filter_e == null:
		filter_e = UITheme.line_edit("hledat (název, typ)")
		filter_e.text_changed.connect(func(_t): _refresh_list())
	left.add_child(filter_e)
	var crs := HBoxContainer.new()
	crs.add_child(UITheme.label("CR od", 13))
	crs.add_child(_cr_ob(cr_min, func(i):
		cr_min = i
		_refresh_list()))
	crs.add_child(UITheme.label("do", 13))
	crs.add_child(_cr_ob(cr_max, func(i):
		cr_max = i
		_refresh_list()))
	left.add_child(crs)
	var list := VBoxContainer.new()
	list.name = "List"
	left.add_child(list)
	_refresh_list()


func _cr_ob(cur: int, cb: Callable) -> OptionButton:
	var ob := OptionButton.new()
	for c in CR_ORDER:
		ob.add_item(c)
	ob.select(cur)
	ob.item_selected.connect(cb)
	return ob


func _refresh_list() -> void:
	var list: Node = left.get_node_or_null("List")
	if list == null:
		return
	UITheme.clear(list)
	for m in monster_list():
		var mid := str(m["id"])
		var b := Button.new()
		b.text = "%s   CR %s, %d XP%s" % [str(m.get("name", mid)), str(m.get("cr", "")), int(m.get("xp", 0)), ", homebrew" if bool(m.get("homebrew", false)) else ""]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.tooltip_text = "%s %s, AC %d, HP %d\n%s" % [str(m.get("size", "")), str(m.get("type", "")), int(m.get("ac", 0)),
			int(m.get("hp", {}).get("avg", 0)), ", ".join(m.get("actions", []).map(func(a): return str(a.get("name", ""))))]
		if to_place == mid:
			b.add_theme_color_override("font_color", UISkin.ACCENT)
		b.pressed.connect(func():
			to_place = "" if to_place == mid else mid
			party_mode = false
			sel = -1
			_status("Klikni na mapu: %s (pravé tlačítko na mapě = odebrat)" % str(m.get("name", "")) if to_place != "" else "")
			_refresh_list()
			_refresh_right())
		list.add_child(b)
	if list.get_child_count() == 0:
		list.add_child(UITheme.label("Nic neodpovídá filtru.", 13, UISkin.TEXT_DIM))


func party_levels() -> Array:
	var levels: Array = []
	var chars: Dictionary = cs.campaign.get("characters", {})
	for chid in party_sel:
		if bool(party_sel[chid]) and chars.has(chid):
			levels.append(CharacterBuilder.level_of(chars[chid]))
	if levels.is_empty():
		for i in manual_n:
			levels.append(manual_lvl)
	return levels


func difficulty() -> Dictionary:
	var xps: Array = []
	for mon in en["monsters"]:
		xps.append(int(db.monster(str(mon.get("monster_id", ""))).get("xp", 0)))
	return EncounterMath.difficulty(party_levels(), xps)


const DIFF_COLORS := {"none": Color(0.66, 0.65, 0.62), "low": Color(0.42, 0.78, 0.45), "moderate": Color(0.89, 0.67, 0.27),
	"high": Color(1, 0.55, 0.3), "beyond": Color(0.86, 0.3, 0.27)}


func _refresh_right() -> void:
	if notes_e.get_parent() != null:
		notes_e.get_parent().remove_child(notes_e)   # pole poznámek se znovu použije – nesmí se uvolnit
	UITheme.clear(right)
	# Obtížnost
	var d := difficulty()
	var b: Dictionary = d["budget"]
	right.add_child(UITheme.subhead("Obtížnost"))
	right.add_child(UITheme.label(str(d["label"]), 24, DIFF_COLORS.get(d["category"], UISkin.TEXT)))
	right.add_child(UITheme.label("XP monster: %d" % int(d["xp"]), 15))
	var bar := _budget_bar(int(d["xp"]), b)
	right.add_child(bar)
	right.add_child(UITheme.label("Rozpočet: Low %d, Moderate %d, High %d" % [int(b.get("low", 0)), int(b.get("moderate", 0)), int(b.get("high", 0))], 12, UISkin.TEXT_DIM))
	var lv := party_levels()
	right.add_child(UITheme.label("Družina: %d postav (úrovně %s)" % [lv.size(), ", ".join(lv.map(func(x): return str(x)))], 13, UISkin.TEXT_DIM))
	if lv.size() > 0 and int(d["xp"]) > 0:
		right.add_child(UITheme.label("XP na postavu po vítězství: %d" % EncounterMath.xp_share(int(d["xp"]), lv.size()), 13, UISkin.TEXT_DIM))
	# Družina
	right.add_child(UITheme.subhead("Postavy"))
	var chars: Dictionary = cs.campaign.get("characters", {})
	var flow := HFlowContainer.new()
	for chid in chars:
		var cb := CheckBox.new()
		cb.text = "%s (%d)" % [str(chars[chid].get("name", "")), CharacterBuilder.level_of(chars[chid])]
		cb.button_pressed = bool(party_sel.get(chid, false))
		cb.toggled.connect(func(v):
			party_sel[chid] = v
			_refresh_right())
		flow.add_child(cb)
	right.add_child(flow)
	var any := false
	for k in party_sel:
		any = any or bool(party_sel[k])
	if not any:
		var mrow := HBoxContainer.new()
		mrow.add_child(UITheme.label("Ručně:", 13))
		var sn := SpinBox.new()
		sn.min_value = 1
		sn.max_value = 8
		sn.value = manual_n
		sn.value_changed.connect(func(v):
			manual_n = int(v)
			_refresh_right())
		mrow.add_child(sn)
		mrow.add_child(UITheme.label("postav úrovně", 13))
		var sl := SpinBox.new()
		sl.min_value = 1
		sl.max_value = 5
		sl.value = manual_lvl
		sl.value_changed.connect(func(v):
			manual_lvl = int(v)
			_refresh_right())
		mrow.add_child(sl)
		right.add_child(mrow)
	var pb := UITheme.button("Pole družiny: %s" % ("klikej na mapu (hotovo)" if party_mode else "upravit (%d)" % en["party_cells"].size()), func():
		party_mode = not party_mode
		to_place = ""
		sel = -1
		_status("Klikni na pole, kde začínají postavy (znovu = odebrat)." if party_mode else "")
		_refresh_list()
		_refresh_right())
	right.add_child(pb)
	# Monstra v encounteru
	right.add_child(UITheme.subhead("V encounteru (%d)" % en["monsters"].size()))
	for i in en["monsters"].size():
		var mon: Dictionary = en["monsters"][i]
		var row := HBoxContainer.new()
		var nb := Button.new()
		nb.text = "%s%s" % [str(mon.get("name", "")), "  (skrytý)" if bool(mon.get("hidden", false)) else ""]
		nb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if i == sel:
			nb.add_theme_color_override("font_color", UISkin.ACCENT)
		nb.pressed.connect(func():
			sel = i
			to_place = ""
			party_mode = false
			_refresh_list()
			_refresh_right()
			grid.queue_redraw())
		row.add_child(nb)
		row.add_child(UITheme.button("×", func(): _remove(i), "Odebrat"))
		right.add_child(row)
	if sel >= 0 and sel < en["monsters"].size():
		var mon2: Dictionary = en["monsters"][sel]
		var ne := UITheme.line_edit("jméno")
		ne.text = str(mon2.get("name", ""))
		ne.text_submitted.connect(func(t):
			mon2["name"] = t.strip_edges() if t.strip_edges() != "" else mon2["name"]
			dirty = true
			_rebuild_grid()
			_refresh_right())
		ne.focus_exited.connect(func():
			if ne.text.strip_edges() != "" and ne.text != str(mon2.get("name", "")):
				mon2["name"] = ne.text.strip_edges()
				dirty = true
				_rebuild_grid())
		right.add_child(UITheme.hbox([UITheme.label("Jméno:", 13), UITheme.expand(ne)]))
		var hc := CheckBox.new()
		hc.text = "Skrytý (hráči ho uvidí až po odhalení)"
		hc.button_pressed = bool(mon2.get("hidden", false))
		hc.toggled.connect(func(v):
			mon2["hidden"] = v
			dirty = true
			_rebuild_grid()
			_refresh_right())
		right.add_child(hc)
	right.add_child(UITheme.subhead("Poznámky"))
	right.add_child(notes_e)


func _budget_bar(xp: int, b: Dictionary) -> Control:
	# Vodorovný pruh: zóny Low / Moderate / High / nad a značka aktuálního XP.
	var c := Control.new()
	c.custom_minimum_size = Vector2(280, 18)
	c.draw.connect(func():
		var w := c.size.x
		var hi := maxf(1.0, float(b.get("high", 1)) * 1.25)
		var zones := [[0.0, float(b.get("low", 0)), DIFF_COLORS["low"]], [float(b.get("low", 0)), float(b.get("moderate", 0)), DIFF_COLORS["moderate"]],
			[float(b.get("moderate", 0)), float(b.get("high", 0)), DIFF_COLORS["high"]], [float(b.get("high", 0)), hi, DIFF_COLORS["beyond"]]]
		for z in zones:
			var x0: float = w * float(z[0]) / hi
			var x1: float = w * float(z[1]) / hi
			var col: Color = z[2]
			c.draw_rect(Rect2(x0, 4, maxf(0.0, x1 - x0), 10), Color(col.r, col.g, col.b, 0.45))
		var xm := clampf(w * float(xp) / hi, 0.0, w - 2.0)
		c.draw_rect(Rect2(xm - 1, 0, 3, 18), Color.WHITE))
	return c


# --- Mapa ------------------------------------------------------------------------------------

func _map() -> Dictionary:
	return cs.campaign.get("maps", {}).get(str(en.get("map_id", "")), {})


func _rebuild_grid() -> void:
	var m := _map()
	grid.map_override = m
	var creatures := {}
	for i in en["monsters"].size():
		var mon: Dictionary = en["monsters"][i]
		var cr := db.monster_to_creature(str(mon.get("monster_id", "")), "e%d" % i, str(mon.get("name", "")))
		if cr.is_empty():
			continue
		cr["pos"] = mon.get("cell", [0, 0]).duplicate()
		cr["hidden"] = bool(mon.get("hidden", false))
		creatures[cr["id"]] = cr
	grid.source = {"map_id": str(m.get("id", "")), "grid": MapData.grid_data(MapData.normalize(m)) if not m.is_empty() else {}, "creatures": creatures}
	grid.map_override = MapData.normalize(m) if not m.is_empty() else {}
	grid.sync_from_state()
	grid.queue_redraw()


func _cells_of(mid: String, at: Vector2i) -> Array:
	return Creature.footprint({"size": str(db.monster(mid).get("size", "medium"))}, at)


func _cell_free(cell: Vector2i, ignore: int = -1, mid: String = "") -> bool:
	# Volné = celý footprint monstra (Large 2×2…) leží na mapě, mimo zdi a mimo ostatní monstra.
	var m := _map()
	if m.is_empty():
		return false
	if mid == "":
		mid = to_place if ignore < 0 else str(en["monsters"][ignore].get("monster_id", ""))
	# Zakázaná jsou jen nepřístupná políčka a políčka mimo mapu (zadání map 7.4).
	var tg := TacticalGrid.from_data(MapData.grid_data(MapData.normalize(m)))
	for c in _cells_of(mid, cell):
		if tg.is_blocked(c):
			return false
		if _monster_at(c, ignore) >= 0:
			return false
	return true


func _monster_at(cell: Vector2i, ignore: int = -1) -> int:
	for i in en["monsters"].size():
		if i == ignore:
			continue
		var c: Array = en["monsters"][i].get("cell", [-1, -1])
		if _cells_of(str(en["monsters"][i].get("monster_id", "")), Vector2i(int(c[0]), int(c[1]))).has(cell):
			return i
	return -1


func unique_name(base: String) -> String:
	var n := 1
	for mon in en["monsters"]:
		if str(mon.get("name", "")).begins_with(base):
			n += 1
	return base if n == 1 and not _name_used(base) else "%s %d" % [base, n]


func _name_used(nm: String) -> bool:
	for mon in en["monsters"]:
		if str(mon.get("name", "")) == nm:
			return true
	return false


func place(mid: String, cell: Vector2i) -> bool:
	if not _cell_free(cell, -1, mid):
		return false
	var md := db.monster(mid)
	en["monsters"].append({"monster_id": mid, "cell": [cell.x, cell.y], "name": unique_name(str(md.get("name", mid))), "hidden": false})
	dirty = true
	_rebuild_grid()
	_refresh_right()
	return true


func _remove(i: int) -> void:
	en["monsters"].remove_at(i)
	sel = -1
	dirty = true
	_rebuild_grid()
	_refresh_right()


func _on_click(cell: Vector2i, button: int) -> void:
	if button == MOUSE_BUTTON_RIGHT:
		var r := _monster_at(cell)
		if r >= 0:
			_remove(r)
		return
	if party_mode:
		var pc: Array = en["party_cells"]
		var found := -1
		for i in pc.size():
			if int(pc[i][0]) == cell.x and int(pc[i][1]) == cell.y:
				found = i
		if found >= 0:
			pc.remove_at(found)
		elif _cell_free(cell, -1, "bandit"):
			pc.append([cell.x, cell.y])
		dirty = true
		grid.queue_redraw()
		_refresh_right()
		return
	if to_place != "":
		if not place(to_place, cell):
			_status("Sem nelze (zeď, mimo mapu, nebo obsazeno).")
		return
	var hit := _monster_at(cell)
	sel = hit
	_refresh_right()
	grid.queue_redraw()


func _on_grid_input(ev: InputEvent) -> void:
	# Tažení položeného monstra na jiné pole.
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed and to_place == "" and not party_mode:
			_drag = _monster_at(grid.screen_to_cell(ev.position))
		elif not ev.pressed and _drag >= 0:
			var to := grid.screen_to_cell(ev.position)
			var cur: Array = en["monsters"][_drag]["cell"]
			if (to.x != int(cur[0]) or to.y != int(cur[1])) and _cell_free(to, _drag):
				en["monsters"][_drag]["cell"] = [to.x, to.y]
				dirty = true
				sel = _drag
				_rebuild_grid()
				_refresh_right()
			_drag = -1


func _on_hover(_cell: Vector2i) -> void:
	grid.queue_redraw()


func _draw_extra(gv: GridView) -> void:
	for pc in en["party_cells"]:
		var r := gv.cell_rect(Vector2i(int(pc[0]), int(pc[1])))
		gv.draw_rect(r.grow(-6), Color(0.36, 0.62, 0.92, 0.35))
		gv.text_at(r.get_center() + Vector2(-4, 5), "P", 13, Color(0.8, 0.9, 1.0))
	if sel >= 0 and sel < en["monsters"].size():
		var c: Array = en["monsters"][sel]["cell"]
		gv.draw_rect(gv.cell_rect(Vector2i(int(c[0]), int(c[1]))), Color(1, 0.85, 0.3), false, 3.0)
	if to_place != "" and gv.hover.x >= 0:
		var ok := _cell_free(gv.hover)
		gv.draw_rect(gv.cell_rect(gv.hover), Color(0.4, 1.0, 0.5, 0.3) if ok else Color(1, 0.3, 0.3, 0.3))
	if _drag >= 0 and gv.hover.x >= 0:
		gv.draw_rect(gv.cell_rect(gv.hover), Color(1, 0.85, 0.3, 0.3))


func _on_close() -> void:
	if not dirty:
		close.emit()
		return
	var d := ConfirmationDialog.new()
	d.title = "Neuložené změny"
	d.dialog_text = "Encounter má neuložené změny. Odejít bez uložení?"
	d.ok_button_text = "Odejít"
	d.cancel_button_text = "Zůstat"
	d.confirmed.connect(func(): close.emit())
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered()
