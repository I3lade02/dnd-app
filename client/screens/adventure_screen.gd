# adventure_screen.gd – generátor výprav pro DM: vlevo zadání (pro koho, téma, místo, délka, obtížnost), uprostřed namalovaná mapa
# s čísly místností, vpravo scénář, který jde celý přepsat. Příběh, mapu i souboje lze přehodit zvlášť. Uloží se přes dm.save_adventure.
class_name AdventureScreen
extends Control

signal save_adventure(pack: Dictionary)
signal close

const NARROW := 1100.0

var cs: ClientState
var db: ContentDB
var adv: Dictionary = {}
var image: Image = null
var opts := {"theme": "", "kind": "", "length": "standard", "difficulty": "normal", "ambient": ""}
var seeds := {}
var party_sel: Dictionary = {}      # char_id -> bool
var manual_n := 3
var manual_lvl := 1
var show_dm := true                 # nepřátelé a pasti v náhledu
var edits := {}                     # ručně přepsané texty příběhu (přežijí jinou mapu)
var busy := false
var _box: BoxContainer
var _left: VBoxContainer
var _right: VBoxContainer
var _scroll: ScrollContainer            # celá stránka (telefon)
var _right_scroll: ScrollContainer      # jen scénář (široké okno)
var _view: Control
var _status_l: Label
var _tex: ImageTexture = null
var _token := 0


func setup(state: ClientState, content: ContentDB) -> void:
	cs = state
	db = content
	var chars: Dictionary = cs.campaign.get("characters", {})
	var owned: Array = chars.keys().filter(func(id): return str(chars[id].get("owner_user_id", "")) != "")
	for id in chars:
		if bool(chars[id].get("approved", false)) and not bool(chars[id].get("dead", false)):
			party_sel[id] = owned.is_empty() or owned.has(id)
	roll_all()
	_build()


func _ready() -> void:
	resized.connect(_layout)
	_layout()
	await get_tree().process_frame
	generate()


func levels() -> Array:
	var out: Array = []
	for id in party_sel:
		if party_sel[id] and cs.campaign["characters"].has(id):
			out.append(CharacterBuilder.level_of(cs.campaign["characters"][id]))
	if out.is_empty():
		for _i in manual_n:
			out.append(manual_lvl)
	return out


func roll_all() -> void:
	seeds = {"story": randi() % 1000000, "map": randi() % 1000000, "fights": randi() % 1000000}
	edits = {}


# --- Generování ---------------------------------------------------------------------------

func generate(repaint: bool = true) -> void:
	var o := opts.duplicate()
	o["levels"] = levels()
	o["seeds"] = seeds
	if str(o["ambient"]) == "":
		o.erase("ambient")
	adv = AdventureGen.make(o, db)
	for k in edits:
		adv[k] = edits[k]
	_refresh_right()
	_token += 1
	var mine := _token
	if repaint:
		busy = true
		_status("Maluju mapu…")
		var img: Image = await MapPainter.paint(self, adv["gen"])
		if mine != _token or not is_inside_tree():
			return      # mezitím se vygenerovalo něco jiného
		busy = false
		image = img
		_tex = ImageTexture.create_from_image(img) if img != null else null
		_status("" if img != null else "Obrázek mapy se nepovedl, uloží se bez něj.")
	_view.queue_redraw()


func reroll(part: String) -> void:
	seeds[part] = randi() % 1000000
	if part == "story":
		edits = {}
		# Téma i místo zůstává, mění se jen zápletka
		opts["theme"] = str(adv["theme"])
		opts["kind"] = str(adv["kind"])
	elif str(opts["theme"]) == "":
		opts["theme"] = str(adv["theme"])
		opts["kind"] = str(adv["kind"])
	_refresh_left()
	generate(part != "fights")


# --- UI -----------------------------------------------------------------------------------

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	var top := HFlowContainer.new()
	top.add_theme_constant_override("h_separation", 8)
	top.add_child(UITheme.ghost("‹ Zpět", func(): close.emit()))
	top.add_child(UITheme.title("Nová výprava", 20))
	top.add_child(UITheme.primary("Uložit do kampaně", save, "Uloží mapu, souboje, záznamy do wiki a scénář"))
	_status_l = UITheme.label("", 14, UISkin.TEXT_DIM)
	top.add_child(_status_l)
	root.add_child(UITheme.bar(top, "Bar"))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(sc)
	_box = BoxContainer.new()
	_box.add_theme_constant_override("separation", 18)
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var m := UITheme.margin(_box, 18, 14)
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.add_child(m)
	_scroll = sc
	_left = VBoxContainer.new()
	_left.add_theme_constant_override("separation", 8)
	_box.add_child(_left)
	_view = Control.new()
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.clip_contents = true
	_view.draw.connect(_draw_view)
	_box.add_child(_view)
	_right = VBoxContainer.new()
	_right.add_theme_constant_override("separation", 8)
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_scroll = ScrollContainer.new()
	_right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var rm := UITheme.margin(_right, 0, 0)
	rm.add_theme_constant_override("margin_right", 14)
	rm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_scroll.add_child(rm)
	_box.add_child(_right_scroll)
	_refresh_left()


func _layout() -> void:
	if _box == null:
		return
	var narrow := size.x < NARROW
	_box.vertical = narrow
	_left.custom_minimum_size = Vector2(0 if narrow else 270, 0)
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if narrow else ScrollContainer.SCROLL_MODE_DISABLED
	_right_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if narrow else ScrollContainer.SCROLL_MODE_AUTO
	_view.custom_minimum_size = Vector2(0, minf(size.x * 0.74, 420.0) if narrow else 200.0)
	_view.size_flags_vertical = Control.SIZE_SHRINK_BEGIN if narrow else Control.SIZE_EXPAND_FILL
	_right_scroll.custom_minimum_size = Vector2(0 if narrow else clampf(size.x * 0.30, 360.0, 520.0), 0)
	_right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL if narrow else Control.SIZE_FILL


func _status(t: String) -> void:
	if _status_l != null:
		_status_l.text = t


func _pick_row(title: String, items: Array, current: String, on_pick: Callable) -> Control:
	# items = [[id, popisek]…]
	var ob := OptionButton.new()
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.clip_text = true
	for i in items.size():
		ob.add_item(str(items[i][1]))
		if str(items[i][0]) == current:
			ob.select(i)
	ob.item_selected.connect(func(i): on_pick.call(str(items[i][0])))
	return UITheme.vbox([UITheme.label(title, 13, UISkin.TEXT_DIM), ob], 2)


func _refresh_left() -> void:
	UITheme.clear(_left)
	_left.add_child(UITheme.subhead("Pro koho"))
	var chars: Dictionary = cs.campaign.get("characters", {})
	var flow := HFlowContainer.new()
	for id in party_sel:
		if not chars.has(id):
			continue
		flow.add_child(UITheme.chip("%s (%d)" % [str(chars[id].get("name", "")), CharacterBuilder.level_of(chars[id])], bool(party_sel[id]), func(v):
			party_sel[id] = v
			_refresh_left.call_deferred()
			generate(false)))
	_left.add_child(flow)
	if not party_sel.values().has(true):
		var row := HBoxContainer.new()
		for spec in [["hráčů", 1, 8, manual_n, func(v): manual_n = int(v)], ["úroveň", 1, CharacterBuilder.MAX_LEVEL, manual_lvl, func(v): manual_lvl = int(v)]]:
			var sp := SpinBox.new()
			sp.min_value = spec[1]
			sp.max_value = spec[2]
			sp.value = spec[3]
			sp.prefix = spec[0]
			sp.value_changed.connect(func(v):
				spec[4].call(v)
				generate(false))
			row.add_child(sp)
		_left.add_child(row)
	var lv := levels()
	var bud := EncounterMath.party_budget(lv)
	_left.add_child(UITheme.para("%d× postava, průměrná úroveň %d. Nejtěžší souboj do %d XP." % [lv.size(), AdventureGen.avg_level(lv), int(bud["high"])], UITheme.SIZE_SMALL))
	_left.add_child(UITheme.subhead("Zadání"))
	var themes: Array = [["", "Náhodné"]] + AdventureGen.themes_for(lv, db).map(func(t): return [t["id"], t["name"]])
	if not themes.any(func(t): return t[0] == opts["theme"]):
		opts["theme"] = ""
	_left.add_child(_pick_row("Téma", themes, opts["theme"], func(v): _set_opt("theme", v)))
	_left.add_child(_pick_row("Místo", [["", "Náhodné"]] + MapGen.KINDS.keys().map(func(k): return [k, MapGen.KINDS[k]]), opts["kind"], func(v): _set_opt("kind", v)))
	var d := AdventureGen.data()
	_left.add_child(_pick_row("Délka", d["length"].keys().map(func(k): return [k, d["length"][k]["name"]]), opts["length"], func(v): _set_opt("length", v)))
	_left.add_child(_pick_row("Obtížnost", d["difficulty"].keys().map(func(k): return [k, d["difficulty"][k]["name"]]), opts["difficulty"], func(v): _set_opt("difficulty", v)))
	_left.add_child(_pick_row("Světlo", [["", "Podle místa"], ["bright", "Jasno"], ["dim", "Šero"], ["dark", "Tma"]], opts["ambient"], func(v): _set_opt("ambient", v)))
	_left.add_child(UITheme.primary("Vygenerovat novou", func():
		roll_all()
		generate(), "Celá nová výprava podle zadání"))
	_left.add_child(UITheme.subhead("Přehodit jen část"))
	var rr := HFlowContainer.new()
	rr.add_child(UITheme.button("Příběh", func(): reroll("story")))
	rr.add_child(UITheme.button("Mapu", func(): reroll("map")))
	rr.add_child(UITheme.button("Souboje", func(): reroll("fights")))
	_left.add_child(rr)
	var cb := CheckBox.new()
	cb.text = "V náhledu nepřátelé a pasti"
	cb.button_pressed = show_dm
	cb.toggled.connect(func(v):
		show_dm = v
		_view.queue_redraw())
	_left.add_child(cb)


func _set_opt(k: String, v: String) -> void:
	opts[k] = v
	if k == "theme" and v != "" and str(opts["kind"]) != "" and not (AdventureGen.theme(v)["maps"] as Array).has(opts["kind"]):
		opts["kind"] = ""      # téma se na zvolené místo nehodí
		_refresh_left.call_deferred()
	edits = {}
	generate()


func _draw_view() -> void:
	var r := Rect2(Vector2.ZERO, _view.size)
	_view.draw_rect(r, Color(0.07, 0.065, 0.06))
	if adv.is_empty():
		return
	var cols := float(adv["gen"]["cols"])
	var rows := float(adv["gen"]["rows"])
	var k := minf(r.size.x / cols, r.size.y / rows)
	var off := (r.size - Vector2(cols, rows) * k) / 2.0
	if _tex != null and not busy:
		_view.draw_texture_rect(_tex, Rect2(off, Vector2(cols, rows) * k), false)
	var font := UITheme.body_font()
	if show_dm:
		for o in adv["gen"]["map"]["objects"]:
			var c := off + (Vector2(o["cell"][0], o["cell"][1]) + Vector2(0.5, 0.5)) * k
			for s in [Vector2(1, 1), Vector2(1, -1)]:
				_view.draw_line(c - s * k * 0.3, c + s * k * 0.3, Color(1, 0.35, 0.25), 2.5, true)
		for f in adv["fights"]:
			for m in f["monsters"]:
				var n := Creature.size_cells({"size": str(db.monster(m["monster_id"]).get("size", "medium"))})
				var c := off + (Vector2(m["cell"][0], m["cell"][1]) + Vector2(n, n) * 0.5) * k
				_view.draw_circle(c, k * 0.42 * n, Color(0.12, 0.05, 0.05, 0.8))
				_view.draw_arc(c, k * 0.42 * n, 0, TAU, 24, Color(0.90, 0.30, 0.25) if not bool(m["hidden"]) else Color(0.75, 0.55, 0.85), 2.0, true)
	for room in adv["rooms"]:
		var g: Dictionary = adv["gen"]["rooms"][int(room["room"])]
		var c := off + (Vector2(g["center"]) + Vector2(0.5, 0.5)) * k
		var col: Color = {"goal": UISkin.DANGER, "entry": UISkin.OK, "secret": Color(0.70, 0.55, 0.85), "fight": Color(0.95, 0.60, 0.35)}.get(str(room["role"]), UISkin.ACCENT)
		var rad := clampf(k * 0.75, 10.0, 17.0)
		_view.draw_circle(c, rad, Color(0.08, 0.07, 0.06, 0.88))
		_view.draw_arc(c, rad, 0, TAU, 28, col, 2.0, true)
		var t := str(int(room["n"]))
		var fs := int(rad * 1.15)
		var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		_view.draw_string(font, c + Vector2(-w / 2.0, fs * 0.36), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


# --- Scénář (vše jde přepsat) ---------------------------------------------------------------

func _area(text: String, on_change: Callable, h: float = 78.0) -> TextEdit:
	var te := TextEdit.new()
	te.text = text
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.scroll_fit_content_height = true
	te.custom_minimum_size = Vector2(0, h)
	te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	te.text_changed.connect(func(): on_change.call(te.text))
	return te


func _field(title: String, key: String) -> void:
	_right.add_child(UITheme.label(title, 13, UISkin.TEXT_DIM))
	_right.add_child(_area(str(adv[key]), func(t):
		adv[key] = t
		edits[key] = t, 40.0))


func _refresh_right() -> void:
	UITheme.clear(_right)
	var le := UITheme.line_edit("název výpravy")
	le.text = str(adv["title"])
	le.text_changed.connect(func(t):
		adv["title"] = t
		edits["title"] = t)
	_right.add_child(le)
	var tags := HFlowContainer.new()
	for t in [adv["theme_name"], adv["kind_name"], AdventureGen.data()["difficulty"][adv["difficulty"]]["name"]]:
		tags.add_child(UITheme.badge(str(t)))
	_right.add_child(tags)
	_field("Úvod pro hráče", "hook")
	_field("Úkol", "goal")
	_field("Zvrat (jen DM)", "twist")
	_field("Hlavní nepřítel (jen DM)", "boss_text")
	_right.add_child(UITheme.para("Zadavatel: %s, %s." % [adv["npc"]["name"], NpcGen.describe(adv["npc"])], UITheme.SIZE_SMALL))
	_right.add_child(UITheme.para("Odměna: %s." % AdventureGen.reward_text(adv, db), UITheme.SIZE_SMALL))
	_right.add_child(UITheme.subhead("Místnosti"))
	for room in adv["rooms"]:
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 4)
		var nm := UITheme.line_edit("název místnosti")
		nm.text = str(room["name"])
		nm.text_changed.connect(func(t): room["name"] = t)
		var fight: Array = adv["fights"].filter(func(f): return int(f["n"]) == int(room["n"]))
		var head := UITheme.hbox([UITheme.title(str(int(room["n"])), UITheme.SIZE_H3), UITheme.expand(nm)])
		if fight.size() > 0:
			head.add_child(UITheme.badge(str(fight[0]["label"]).get_slice(" (", 0), {"Low": UISkin.OK, "Moderate": UISkin.ACCENT}.get(str(fight[0]["label"]).get_slice(" (", 0), UISkin.DANGER)))
		v.add_child(head)
		v.add_child(_area(str(room["read_aloud"]), func(t): room["read_aloud"] = t, 40.0))
		v.add_child(UITheme.label("Jen DM", 12, UISkin.TEXT_DIM))
		v.add_child(_area(str(room["dm_note"]), func(t): room["dm_note"] = t, 40.0))
		var p := PanelContainer.new()
		p.theme_type_variation = "Row"
		p.add_child(v)
		_right.add_child(p)


# --- Uložení ------------------------------------------------------------------------------

func save() -> void:
	if busy or adv.is_empty():
		return
	if str(adv["title"]).strip_edges() == "":
		_status("Výprava potřebuje název.")
		return
	busy = true
	var pack := AdventureGen.package(adv, "%d_%03d" % [int(Time.get_unix_time_from_system()), randi() % 1000], db)
	if image == null:
		save_adventure.emit(pack)
		return
	_status("Nahrávám mapu…")
	await get_tree().process_frame
	var grid: Dictionary = pack["map"]["grid"]
	grid["cell_px"] = float(image.get_width()) / float(adv["gen"]["cols"])
	var res := MapImport.finalize(image, grid)
	AssetCache.get_shared().upload(str(cs.campaign.get("id", "")), res["bytes"], func(ok: bool, id_or_msg: String, _info: Dictionary):
		if not ok:
			failed("Nahrání mapy selhalo: " + id_or_msg)
			return
		pack["map"]["background"] = {"asset_id": id_or_msg, "mime": str(res["mime"]), "width_px": int(res["width"]), "height_px": int(res["height"])}
		pack["map"]["grid"]["cell_px"] = res["grid"]["cell_px"]
		pack["map"]["grid"]["offset_px"] = res["grid"]["offset_px"]
		save_adventure.emit(pack))


func failed(msg: String) -> void:
	busy = false
	_status(msg)
