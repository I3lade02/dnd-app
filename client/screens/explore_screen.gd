# explore_screen.gd – průzkum (kap. 7.2): mapa s mlhou a tokeny postav/NPC, volný pohyb bez tahů (klik = jdi,
# náhled cesty), dveře u postavy, log a chat. DM: přesun libovolného tokenu, štětec mlhy (odkrýt/zakrýt),
# oblasti s textem k přečtení („Poslat hráčům“) a poznámkou, rychlé NPC z tabulek, handouty, žádost o hod,
# zámek pohybu hráčů a spuštění souboje na této mapě (postavy zůstanou na svých místech).
class_name ExploreScreen
extends Control

signal send(t: String, p: Dictionary)
signal leave

var cs: ClientState
var grid: GridView
var log_panel: LogPanel
var player: EventPlayer
var dice: DicePopup
var side: VBoxContainer
var top: HFlowContainer
var toast: Label
var _toast_t := 0.0
var selected := ""            # vybraný token
var mode := ""                # "" | reveal | hide | place_npc
var brush := 1                # poloměr štětce (1 = jedno pole, 2 = 3×3)
var _area_sel := ""
var _npc: Dictionary = {}     # NPC čekající na umístění
var _paint: Dictionary = {}   # buňky štětce k odeslání
var _paint_t := 0.0
var _last_at := ""            # kde stála vybraná postava (telefon: posun mapy za ní)
var _pending_log: Array = []


func setup(state: ClientState) -> void:
	cs = state
	_build()
	cs.changed.connect(_on_changed)
	cs.events_received.connect(func(evs):
		_pending_log.append_array(evs)
		_flush_log.call_deferred())
	cs.server_error.connect(func(_c, m): show_toast(m, true))
	log_panel.rebuild()
	_on_changed()


var _mid: BoxContainer
var _left_panel: PanelContainer
var _log_box: PanelContainer
var _show_chat := false


func _layout() -> void:
	# Úzká obrazovka (telefon): mapa nahoře, nástroje pod ní; hody a chat přepíná tlačítko „Chat“ v horní liště.
	if _mid == null:
		return
	var compact := size.x < 1000.0
	if compact != _mid.vertical:
		_mid.vertical = compact
		_refresh_top()
	grid.set_comfort(44.0 if compact else 0.0)
	if compact:
		_mid.move_child(grid, 0)
		_left_panel.custom_minimum_size = Vector2(0, size.y * 0.4)
		_left_panel.visible = not _show_chat
		_log_box.visible = _show_chat
		_log_box.custom_minimum_size = Vector2(0, size.y * 0.4)
		log_panel.custom_minimum_size = Vector2(0, 0)
	else:
		_mid.move_child(grid, 1)
		_left_panel.custom_minimum_size = Vector2(320, 0)
		_left_panel.visible = true
		_log_box.visible = true
		_log_box.custom_minimum_size = Vector2(0, 0)
		log_panel.custom_minimum_size = Vector2(320, 0)

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	top = HFlowContainer.new()
	root.add_child(UITheme.bar(top, "Bar"))
	var mid := BoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 0)
	root.add_child(mid)
	var left_scroll := ScrollContainer.new()
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var left_panel := UITheme.bar(left_scroll, "Sidebar")
	left_panel.custom_minimum_size = Vector2(320, 0)
	mid.add_child(left_panel)
	_mid = mid
	_left_panel = left_panel
	side = VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override("separation", 6)
	left_scroll.add_child(side)
	grid = GridView.new()
	grid.cs = cs
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.cell_clicked.connect(_on_cell_clicked)
	grid.cell_hovered.connect(_on_cell_hovered)
	grid.doors_clickable = true
	grid.door_clicked.connect(_on_door_clicked)
	grid.extra_draw = _draw_extra
	mid.add_child(grid)
	log_panel = LogPanel.new()
	log_panel.cs = cs
	log_panel.custom_minimum_size = Vector2(320, 0)
	log_panel.chat_send.connect(func(t): send.emit(Protocol.CHAT_SEND, {"text": t}))
	_log_box = UITheme.bar(log_panel, "Drawer")
	mid.add_child(_log_box)
	resized.connect(_layout)
	_layout.call_deferred()
	dice = DicePopup.new()
	add_child(dice)
	dice.visible = false
	player = EventPlayer.new()
	player.grid = grid
	player.dice = dice
	player.cs = cs
	add_child(player)
	toast = UITheme.label("", 17)
	toast.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.add_theme_constant_override("outline_size", 6)
	toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	add_child(toast)


func _flush_log() -> void:
	if _pending_log.size() > 0:
		log_panel.add_events(_pending_log)
		_pending_log = []


func show_toast(t: String, err: bool = false) -> void:
	toast.text = t
	toast.add_theme_color_override("font_color", Color(1, 0.55, 0.5) if err else UISkin.TEXT)
	toast.modulate.a = 1.0
	_toast_t = 3.0
	UITheme.place_toast(toast, size, grid.get_rect().end.y + _mid.position.y - 60.0 if _mid.vertical else size.y - 80.0)


func _process(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t -= delta
		toast.modulate.a = clampf(_toast_t, 0.0, 1.0)
	if _paint.size() > 0:
		_paint_t -= delta
		if _paint_t <= 0.0 or not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_flush_paint()


# --- Aktualizace ---------------------------------------------------------------------------

func _on_changed() -> void:
	_flush_log()
	if not cs.exploring():
		return
	var toks: Dictionary = cs.explore.get("tokens", {})
	if selected != "" and not toks.has(selected):
		selected = ""
	if selected == "" and not cs.is_dm():
		var mine := cs.my_token_ids()
		if mine.size() > 0:
			selected = str(mine[0])
	grid.selected_cid = selected
	grid.focus_cid = selected if selected != "" or toks.is_empty() else str(toks.keys()[0])
	grid.source = cs.explore_view()
	grid.sync_from_state()
	# Telefon: mapa jede za vybranou postavou, když se pohnula
	var at := str(toks.get(selected, {}).get("pos", ""))
	if at != _last_at:
		_last_at = at
		if _mid.vertical and selected != "":
			grid.focus_on(selected)
	_refresh_top()
	_refresh_side()


func _map() -> Dictionary:
	return cs.campaign.get("maps", {}).get(str(cs.explore.get("map_id", "")), {})


func _refresh_top() -> void:
	UITheme.clear(top)
	top.add_child(UITheme.ghost("‹ Kampaň", func(): leave.emit(), "Zpět na přehled kampaně (průzkum běží dál)"))
	var title := UITheme.title("Průzkum: " + str(_map().get("name", "")), 22)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.custom_minimum_size = Vector2(200, 0)
	top.add_child(UITheme.expand(title))
	var narrow := _mid.vertical
	if not narrow:
		top.add_child(UITheme.playback_controls())
	for t in DoorMenu.view_toggles(grid, cs.is_dm()):
		top.add_child(t)
	if narrow:
		top.add_child(UITheme.chip("Chat", _show_chat, func(v):
			_show_chat = v
			_layout(), "Zobrazit hody a chat"))
	var locked := bool(cs.campaign.get("settings", {}).get("lock_player_movement", false))
	if cs.is_dm():
		var lk := CheckBox.new()
		lk.text = "Zamknout pohyb hráčů"
		lk.button_pressed = locked
		lk.toggled.connect(func(v): send.emit("dm.set_setting", {"key": "lock_player_movement", "value": v}))
		top.add_child(lk)
		top.add_child(UITheme.button("Spustit souboj…", _dlg_combat, "Encounter na této mapě – postavy zůstanou, kde stojí"))
		top.add_child(UITheme.danger("Ukončit průzkum", func(): send.emit("dm.explore_end", {})))
	elif locked:
		top.add_child(UITheme.label("DM zamkl pohyb", 15, UISkin.DANGER))


func _refresh_side() -> void:
	UITheme.clear(side)
	var toks: Dictionary = cs.explore.get("tokens", {})
	if cs.is_dm():
		_dm_side(toks)
		return
	side.add_child(UITheme.title("Tvoje postavy", 18))
	var mine := cs.my_token_ids()
	if mine.is_empty():
		side.add_child(UITheme.label("Nemáš na mapě žádnou postavu – sleduješ.", 14, UISkin.TEXT_DIM))
	for tid in mine:
		var b := UITheme.button(str(toks[tid].get("name", "")), func():
			selected = tid
			grid.selected_cid = tid
			grid.center_on(Vector2(toks[tid]["pos"][0], toks[tid]["pos"][1]))
			_refresh_side())
		if tid == selected:
			b.add_theme_color_override("font_color", UISkin.ACCENT)
		side.add_child(b)
	if selected != "" and mine.has(selected) and not toks[selected].has("companion") and not LightMap.is_plain(cs.explore.get("grid", {}).get("light")):
		var lrow := LightMenu.char_row(cs, ContentDB.load_default(), cs.campaign.get("characters", {}).get(str(toks[selected].get("char_id", "")), {}),
			func(t, p): send.emit(t, p))
		if lrow != null:
			side.add_child(lrow)
	var help := UITheme.label("Klikni na mapu – postava tam dojde. Klik na dveře vedle postavy je otevře / zavře. "
		+ ("Mapu posuneš prstem, přiblížíš dvěma." if _mid.vertical else "Pravé tlačítko / WASD = posun mapy, kolečko = zoom."),
		13, UISkin.TEXT_DIM)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(help)
	var others: Array = []
	for tid2 in toks:
		if not mine.has(tid2):
			others.append(str(toks[tid2].get("name", "")))
	if others.size() > 0:
		side.add_child(UITheme.label("Na mapě: " + ", ".join(others), 14))
	_handouts_box()


func _handouts_box() -> void:
	var hs: Array = cs.campaign.get("handouts", {}).values()
	if hs.is_empty():
		return
	hs.sort_custom(func(a, b): return int(a.get("ts", 0)) > int(b.get("ts", 0)))
	side.add_child(HSeparator.new())
	side.add_child(UITheme.title("Handouty", 18))
	for h in hs.slice(0, 6):
		var t := str(h.get("title", "")) if str(h.get("title", "")) != "" else "(bez názvu)"
		side.add_child(UITheme.button(t, func(): HandoutView.show_handout(self, h)))


func _dm_side(toks: Dictionary) -> void:
	side.add_child(UITheme.title("Nástroje DM", 18))
	var modes := HFlowContainer.new()
	for it in [["", "Vybrat / přesunout"], ["reveal", "Odkrýt štětcem"], ["hide", "Zakrýt štětcem"]]:
		var b := UITheme.button(it[1], func():
			mode = it[0]
			_npc = {}
			_update_mode_text()
			_refresh_side())
		if mode == it[0]:
			b.add_theme_color_override("font_color", UISkin.ACCENT)
		modes.add_child(b)
	side.add_child(modes)
	if mode in ["reveal", "hide"]:
		var bs := OptionButton.new()
		bs.add_item("Štětec 1 pole")
		bs.add_item("Štětec 3×3")
		bs.add_item("Štětec 5×5")
		bs.select(brush - 1)
		bs.item_selected.connect(func(i): brush = i + 1)
		side.add_child(bs)
	var fog: Dictionary = cs.campaign.get("fog", {}).get(str(cs.explore.get("map_id", "")), _map().get("fog", {}))
	var fogc := CheckBox.new()
	fogc.text = "Mlha zapnutá"
	fogc.button_pressed = bool(fog.get("enabled", false))
	fogc.toggled.connect(func(v): send.emit("dm.reveal_area", {"map_id": cs.explore["map_id"], "cells": [], "enabled": v}))
	side.add_child(UITheme.hbox([fogc, UITheme.button("Odkrýt vše", func():
		send.emit("dm.reveal_area", {"map_id": cs.explore["map_id"], "all": true})), UITheme.button("Zakrýt vše", func():
		send.emit("dm.hide_area", {"map_id": cs.explore["map_id"], "all": true}))]))
	var flow := HFlowContainer.new()
	flow.add_child(UITheme.button("Osvětlení…", func(): LightMenu.open_map(self, _map(), func(t, p): send.emit(t, p)), "Okolní světlo a zdroje na mapě"))
	flow.add_child(UITheme.button("Rychlé NPC…", _dlg_npc, "Jméno a povaha z tabulek"))
	flow.add_child(UITheme.button("Handout…", func(): HandoutView.open_send_dialog(self, cs, func(t, p): send.emit(t, p))))
	flow.add_child(UITheme.button("Žádost o hod…", func(): RollRequest.open_dm_dialog(self, cs, func(t, p): send.emit(t, p))))
	side.add_child(flow)
	# Vybraný token
	side.add_child(HSeparator.new())
	if selected != "" and toks.has(selected):
		var t: Dictionary = toks[selected]
		side.add_child(UITheme.label("Vybráno: " + str(t.get("name", "")), 16, UISkin.ACCENT))
		var row := HFlowContainer.new()
		row.add_child(UITheme.button("Odkrýt" if bool(t.get("hidden", false)) else "Skrýt", func():
			send.emit("dm.explore_token", {"token_id": selected, "hidden": not bool(t.get("hidden", false))})))
		if str(t.get("char_id", "")) == "":
			row.add_child(UITheme.button("Odebrat", func(): send.emit("dm.explore_remove", {"token_id": selected})))
			for sd in [["neutral", "Neutrální"], ["enemy", "Nepřítel"], ["party", "Spojenec"]]:
				if str(t.get("side", "neutral")) != sd[0]:
					row.add_child(UITheme.button(sd[1], func(): send.emit("dm.explore_token", {"token_id": selected, "side": sd[0]})))
		row.add_child(UITheme.button("Světlo…", func(): LightMenu.open_token(self, str(t.get("light", {}).get("kind", "")), func(k):
			send.emit("dm.light", {"token_id": selected, "kind": k})), "Co token nese"))
		row.add_child(UITheme.button("Zrušit výběr", func():
			selected = ""
			grid.selected_cid = ""
			grid.path = []
			_refresh_side()))
		side.add_child(row)
	else:
		side.add_child(UITheme.label("Klikni na token = výběr, pak na pole = přesun.", 13, UISkin.TEXT_DIM))
	# Oblasti mapy
	side.add_child(HSeparator.new())
	side.add_child(UITheme.title("Oblasti", 18))
	var rev := Visibility.revealed_set(fog)
	for a in _map().get("areas", []):
		var cells: Array = a.get("cells", [])
		var seen := cells.size() > 0 and cells.all(func(c): return rev.has(Vector2i(int(c[0]), int(c[1]))))
		var b2 := UITheme.button(("" if seen else "(skrytá) ") + str(a.get("name", a.get("id", ""))), func():
			_area_sel = "" if _area_sel == str(a.get("id", "")) else str(a.get("id", ""))
			_refresh_side())
		b2.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if _area_sel == str(a.get("id", "")):
			b2.add_theme_color_override("font_color", UISkin.ACCENT)
		side.add_child(b2)
		if _area_sel == str(a.get("id", "")):
			side.add_child(_area_panel(a, seen))
	grid.queue_redraw()
	_handouts_box()


func _area_panel(a: Dictionary, seen: bool) -> Control:
	var v := VBoxContainer.new()
	var ra := str(a.get("read_aloud", ""))
	if ra != "":
		var l := UITheme.label("„%s“" % ra, 14)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
		v.add_child(UITheme.button("Poslat hráčům", func():
			send.emit("dm.send_handout", {"title": str(a.get("name", "")), "text": ra, "to": "", "kind": "read_aloud"})
			show_toast("Text odeslán hráčům.")))
	var note := str(a.get("dm_note", ""))
	if note != "":
		var l2 := UITheme.label("Poznámka DM: " + note, 13, UISkin.TEXT_DIM)
		l2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l2)
	var mid := str(cs.explore.get("map_id", ""))
	v.add_child(UITheme.hbox([UITheme.button("Odkrýt oblast" if not seen else "Odkrýt znovu", func():
		send.emit("dm.reveal_area", {"map_id": mid, "area_id": a["id"]})), UITheme.button("Zakrýt", func():
		send.emit("dm.hide_area", {"map_id": mid, "area_id": a["id"]}))]))
	return UITheme.panel(v, 6)


func _update_mode_text() -> void:
	grid.touch.enabled = not (mode in ["reveal", "hide"])      # štětcem mlhy se kreslí i prstem
	match mode:
		"reveal":
			grid.dm_mode_text = "Štětec: odkrývání mlhy (táhni levým tlačítkem)"
		"hide":
			grid.dm_mode_text = "Štětec: zakrývání mlhy (táhni levým tlačítkem)"
		"place_npc":
			grid.dm_mode_text = "Klikni na pole, kam postavit: " + str(_npc.get("name", ""))
		_:
			grid.dm_mode_text = ""
	grid.queue_redraw()


func _draw_extra(gv: GridView) -> void:
	# Vybraná oblast (DM): jemná výplň a obrys buněk.
	if _area_sel == "" or not cs.is_dm():
		return
	for a in _map().get("areas", []):
		if str(a.get("id", "")) != _area_sel:
			continue
		for c in a.get("cells", []):
			var r := gv.cell_rect(Vector2i(int(c[0]), int(c[1])))
			gv.draw_rect(r, Color(0.45, 0.8, 1.0, 0.14))
			gv.draw_rect(r.grow(-1), Color(0.45, 0.8, 1.0, 0.35), false, 1.0)


# --- Mapa: klikání --------------------------------------------------------------------------

func _token_at(c: Vector2i) -> String:
	var toks: Dictionary = cs.explore.get("tokens", {})
	for tid in toks:
		var p: Array = toks[tid].get("pos", [0, 0])
		if Vector2i(int(p[0]), int(p[1])) == c:
			return str(tid)
	return ""


func _on_cell_clicked(c: Vector2i, button: int) -> void:
	if button == MOUSE_BUTTON_RIGHT:
		if mode != "":
			mode = ""
			_npc = {}
			_update_mode_text()
			_refresh_side()
		grid.path = []
		return
	if cs.is_dm() and mode in ["reveal", "hide"]:
		_paint_at(c)
		return
	if cs.is_dm() and mode == "place_npc":
		send.emit("dm.explore_token", {"name": str(_npc.get("name", "NPC")), "cell": [c.x, c.y], "hidden": bool(_npc.get("hidden", false)),
			"portrait": str(_npc.get("portrait", ""))})
		mode = ""
		_npc = {}
		_update_mode_text()
		_refresh_side()
		return
	var tid := _token_at(c)
	if tid != "" and (cs.is_dm() or cs.my_token_ids().has(tid)):
		selected = tid
		grid.selected_cid = tid
		grid.path = []
		_refresh_side()
		return
	if selected == "":
		return
	grid.path = []
	send.emit(Protocol.EXPLORE_MOVE, {"token_id": selected, "to": [c.x, c.y]})


func _on_door_clicked(did: String, _button: int) -> void:
	# Ikona dveří: DM dostane nabídku (otevřít, zamknout, odhalit tajné), hráč je přepne – server ověří, že
	# u nich stojí jeho postava a že nejsou zamčené (jinak přijde chyba jako toast).
	var wd := MapData.find_wall(cs.explore.get("grid", {}).get("walls", []), did)
	if wd.is_empty():
		return
	var mid := str(cs.explore.get("map_id", ""))
	if cs.is_dm():
		DoorMenu.open(self, wd, func(p: Dictionary):
			var q := p.duplicate()
			q["door_id"] = did
			q["map_id"] = mid
			send.emit("dm.door", q))
		return
	if str(wd.get("state", "closed")) == "locked":
		show_toast("Dveře jsou zamčené.", true)
		return
	send.emit(Protocol.EXPLORE_DOOR, {"door_id": did, "open": str(wd.get("state", "closed")) != "open"})


func _on_cell_hovered(c: Vector2i) -> void:
	if cs.is_dm() and mode in ["reveal", "hide"]:
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_paint_at(c)
		return
	# Oblast pod kurzorem (DM) a náhled cesty vybraného tokenu
	if cs.is_dm() and mode == "":
		var an := ""
		for a in _map().get("areas", []):
			for ac in a.get("cells", []):
				if int(ac[0]) == c.x and int(ac[1]) == c.y:
					an = str(a.get("name", ""))
		grid.dm_mode_text = an
	grid.path = []
	if selected == "" or mode != "":
		grid.queue_redraw()
		return
	var tok: Dictionary = cs.explore.get("tokens", {}).get(selected, {})
	if tok.is_empty() or _token_at(c) != "":
		grid.queue_redraw()
		return
	var tg := TacticalGrid.from_data(cs.explore.get("grid", {}))
	var occ := {}
	for tid in cs.explore.get("tokens", {}):
		if tid != selected:
			var p: Array = cs.explore["tokens"][tid].get("pos", [0, 0])
			occ[Vector2i(int(p[0]), int(p[1]))] = true
	var fp: Array = tok.get("pos", [0, 0])
	var res := Exploration.bfs(tg, Vector2i(int(fp[0]), int(fp[1])), c, occ, {}, false)
	if res["ok"]:
		for pc in res["path"]:
			grid.path.append(Vector2i(int(pc[0]), int(pc[1])))
		grid.path_cost = res["path"].size() * 5
		grid.path_warn = ""
	grid.queue_redraw()


func _paint_at(c: Vector2i) -> void:
	var r := brush - 1
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			_paint[Vector2i(c.x + dx, c.y + dy)] = true
	if _paint_t <= 0.0:
		_paint_t = 0.25


func _flush_paint() -> void:
	var cells: Array = []
	for v in _paint:
		cells.append([v.x, v.y])
	_paint = {}
	_paint_t = 0.0
	if cells.is_empty():
		return
	send.emit("dm.reveal_area" if mode == "reveal" else "dm.hide_area", {"map_id": str(cs.explore.get("map_id", "")), "cells": cells})


# --- Dialogy DM --------------------------------------------------------------------------------

func _dlg_npc() -> void:
	var n := NpcGen.npc()
	var name_e := UITheme.line_edit("jméno")
	name_e.text = str(n["name"])
	var desc := UITheme.label(NpcGen.describe(n), 15)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(380, 0)
	var hid := CheckBox.new()
	hid.text = "Skrytý (hráči ho neuvidí)"
	var pv := PortraitView.make(str(n.get("portrait", "")), 72, UISkin.NEUTRAL, str(n["name"]))
	var reroll := UITheme.button("Jiné", func():
		n = NpcGen.npc()
		name_e.text = str(n["name"])
		desc.text = NpcGen.describe(n)
		pv.fallback_name = str(n["name"])
		pv.set_portrait(str(n.get("portrait", ""))))
	var pick := UITheme.button("Portrét…", func():
		PortraitPicker.open(self, [["NPC", UISkin.portraits_with_prefix("npc_")], ["Postavy", UISkin.portraits_with_prefix("pc_")],
			["Monstra", UISkin.portraits_with_prefix("m_")]], str(n.get("portrait", "")), null, func(id):
				n["portrait"] = id
				pv.set_portrait(id), true), "Vybrat jiný portrét")
	var box := UITheme.vbox([UITheme.hbox([pv, UITheme.vbox([UITheme.hbox([UITheme.expand(name_e), reroll]), desc])]), UITheme.hbox([hid, pick])])
	var d := ConfirmationDialog.new()
	d.title = "Rychlé NPC"
	d.ok_button_text = "Postavit na mapu"
	d.cancel_button_text = "Zavřít"
	d.add_button("Uložit do wiki", true, "wiki")
	d.add_child(box)
	d.confirmed.connect(func():
		_npc = {"name": name_e.text.strip_edges(), "hidden": hid.button_pressed, "portrait": str(n.get("portrait", ""))}
		mode = "place_npc"
		_update_mode_text()
		_refresh_side())
	d.custom_action.connect(func(act):
		if act == "wiki":
			var o := {"id": "npc_%d" % int(Time.get_unix_time_from_system()), "kind": "npc", "title": name_e.text.strip_edges(),
				"body": NpcGen.describe(n), "players_know": false, "tags": ["npc"]}
			send.emit("dm.save_wiki", {"obj": o})
			show_toast("NPC uloženo do wiki."))
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered(Vector2i(440, 0))


func _dlg_combat() -> void:
	var mid := str(cs.explore.get("map_id", ""))
	var encs: Array = []
	for eid in cs.campaign.get("encounters", {}):
		var e: Dictionary = cs.campaign["encounters"][eid]
		if str(e.get("map_id", "")) == mid:
			encs.append(e)
	if encs.is_empty():
		show_toast("Na této mapě není žádný encounter.", true)
		return
	var ob := OptionButton.new()
	for e in encs:
		ob.add_item(str(e.get("name", e.get("id", ""))))
	var hid := CheckBox.new()
	hid.text = "Skrytá monstra začínají skrytá"
	hid.button_pressed = true
	var ids: Array = []
	for tid in cs.explore.get("tokens", {}):
		var chid := str(cs.explore["tokens"][tid].get("char_id", ""))
		if chid != "":
			ids.append(chid)
	var d := ConfirmationDialog.new()
	d.title = "Spustit souboj"
	d.ok_button_text = "Spustit"
	d.cancel_button_text = "Zrušit"
	d.add_child(UITheme.vbox([UITheme.label("Encounter:"), ob, hid, UITheme.label("Postavy na mapě: %d" % ids.size(), 14, UISkin.TEXT_DIM)]))
	d.confirmed.connect(func():
		send.emit("dm.start_combat", {"encounter_id": encs[ob.selected]["id"], "character_ids": ids, "reveal_hidden": not hid.button_pressed}))
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered(Vector2i(400, 0))
