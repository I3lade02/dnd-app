# travel_panel.gd – cestování v sekci Svět: čas, počasí, kde je družina, tempo, trasa k cíli, etapa cesty, tábor a setkání.
# DM ovládá, hráči vidí čas, počasí a zásoby. Výpočty jsou v rules/travel.gd, hody dělá server.
class_name TravelPanel
extends VBoxContainer

signal send(t: String, p: Dictionary)
signal pick(tool: String)                 # "party" = postavit družinu, "goal" = vybrat cíl
signal ambush(event: Dictionary)
signal dialog(title: String, content: Control, ok_text: String, cb: Callable)

var cs: ClientState
var db: ContentDB
var goal := Vector2i(-1, -1)
var tool := ""
var foragers := {}
var hours := 8
var settings_open := false


func _init() -> void:
	add_theme_constant_override("separation", 6)


func travel() -> Dictionary:
	var t := Travel.blank()
	t.merge(cs.campaign.get("travel", {}), true)
	return t


func clock() -> int:
	return int(cs.campaign.get("clock", Lasting.START))


func party() -> Array:
	return TradeCommands.party(cs.campaign).map(func(id): return cs.campaign["characters"][id])


func route() -> Dictionary:
	var t := travel()
	if goal.x < 0 or (t["pos"] as Array).size() < 2:
		return {}
	return Travel.route(cs.campaign.get("world", {}), TacticalGrid.v2i(t["pos"]), goal, str(t["pace"]), bool(t["boat"]), float(t["miles"]))


func refresh() -> void:
	UITheme.clear(self)
	var t := travel()
	var w: Dictionary = t["weather"]
	var dm := cs.is_dm()
	var placed: bool = (t["pos"] as Array).size() == 2
	if goal.x < 0 and (t.get("goal", []) as Array).size() == 2:
		goal = TacticalGrid.v2i(t["goal"])
	if placed and goal == TacticalGrid.v2i(t["pos"]):
		goal = Vector2i(-1, -1)
	add_child(UITheme.subhead("Cestování"))
	add_child(UITheme.label("%s, %s" % [Lasting.clock_text(clock()), Lasting.part_of_day(clock())], UITheme.SIZE_BODY, UISkin.ACCENT))
	if not w.is_empty():
		add_child(UITheme.para(_big(Travel.weather_text(w)), UITheme.SIZE_SMALL, UISkin.TEXT))
		for e in Travel.weather_effects(w):
			add_child(UITheme.para(e, UITheme.SIZE_CAPTION))
	if placed:
		add_child(UITheme.para("Zásoby: %d dní jídla pro celou družinu." % int(Travel.rations(party()) / maxi(1, party().size())), UITheme.SIZE_SMALL))
	if not dm:
		if placed:
			add_child(UITheme.para("Tempo %s: %s." % [str(Travel.PACES[t["pace"]]).to_lower(), Travel.PACE_NOTE[t["pace"]]], UITheme.SIZE_CAPTION))
		return
	var row := _flow([_btn("Posunout čas…", _time_dialog)])
	if not placed:
		add_child(UITheme.para("Postav družinu na mapu a appka pohlídá cestu, počasí, jídlo i setkání.", UITheme.SIZE_SMALL))
		row.add_child(UITheme.primary("Klikni, kde družina stojí" if tool == "party" else "Postavit družinu", func(): _tool("party")))
		add_child(row)
		return
	add_child(row)
	var rep: Dictionary = t["report"]
	if not rep.is_empty():
		_report(rep)
	# Trasa
	var r := route()
	if goal.x < 0:
		add_child(UITheme.para("Klikni na cíl na mapě." if tool == "goal" else "Kam se jde?", UITheme.SIZE_SMALL))
		add_child(_flow([UITheme.primary("Vybrat cíl na mapě", func(): _tool("goal"))]))
	elif r.is_empty():
		add_child(UITheme.para("Tam cesta nevede. Přes vodu je potřeba loď.", UITheme.SIZE_SMALL, UISkin.DANGER))
		add_child(_flow([_btn("Jiný cíl", func(): _tool("goal"))]))
	else:
		add_child(UITheme.para("Cíl %s: %d mil, %d h chůze%s." % [_place(goal), roundi(r["miles"]), roundi(r["hours"]), ", asi na %d dní" % ceili(float(r["hours"]) / 8.0) if float(r["hours"]) > 32.0 else (", asi na %d dny" % ceili(float(r["hours"]) / 8.0) if float(r["hours"]) > 8.0 else "")], UITheme.SIZE_SMALL, UISkin.TEXT))
		var hs := SpinBox.new()
		hs.min_value = 1
		hs.max_value = 16
		hs.value = hours
		hs.suffix = "h"
		hs.value_changed.connect(func(v): hours = int(v))
		add_child(_flow([UITheme.label("Jít nejvýš", UITheme.SIZE_SMALL), hs]))
		var left := 8.0 - float(t["stage"])
		if left < float(hours):
			add_child(UITheme.para("Dnes už šli %s. Za každou hodinu nad osm hází na CON, jinak vyčerpání." % Lasting.span_text(roundi(float(t["stage"]) * 60)), UITheme.SIZE_CAPTION))
		if str(t["pace"]) != "fast":
			var ff := _flow([UITheme.label("Jídlo shání", UITheme.SIZE_SMALL)])
			for ch in party():
				ff.add_child(UITheme.chip(str(ch["name"]), bool(foragers.get(ch["id"], false)), func(v): foragers[ch["id"]] = v))
			add_child(ff)
		add_child(_flow([UITheme.primary("Vyrazit", func():
				send.emit("dm.travel_go", {"to": [goal.x, goal.y], "amount": hours, "char_ids": foragers.keys().filter(func(k): return bool(foragers[k]))})),
			_btn("Jiný cíl", func(): _tool("goal"))]))
	add_child(_flow([_btn("Utábořit se", func(): send.emit("dm.travel_camp", {}), "Dlouhý odpočinek: hlídky, jídlo a osm hodin času"), _btn("Přesunout družinu", func(): _tool("party"), "Kliknutím na mapu, bez cesty a bez času"),
		UITheme.chip("Nastavení cesty", settings_open, func(v):
			settings_open = v
			refresh())]))
	if settings_open:
		_settings(t)


func _report(rep: Dictionary) -> void:
	var p := PanelContainer.new()
	p.theme_type_variation = "Row"
	var v := UITheme.vbox([], 4)
	if rep.has("miles"):
		v.add_child(UITheme.label("Ušli %d mil za %s%s" % [roundi(float(rep["miles"])), Lasting.span_text(roundi(float(rep["hours"]) * 60)), " a jsou v cíli" if bool(rep.get("arrived", false)) else ""], UITheme.SIZE_SMALL))
	for l in rep.get("lines", []):
		v.add_child(UITheme.para(str(l), UITheme.SIZE_CAPTION))
	var ev: Dictionary = rep.get("event", {})
	if not ev.is_empty():
		v.add_child(HSeparator.new())
		if str(ev["kind"]) == "event":
			v.add_child(UITheme.para(str(ev["text"]), UITheme.SIZE_SMALL, UISkin.TEXT))
			v.add_child(_flow([_btn("Poslat hráčům", func(): send.emit("dm.send_handout", {"title": "Na cestě", "text": str(ev["text"]), "kind": "read_aloud"})), UITheme.ghost("Hotovo", _clear_event)]))
		else:
			v.add_child(UITheme.para("Setkání %s: %s, asi %d stop od družiny." % ["v noci" if bool(ev.get("night", false)) else "na cestě", ", ".join(AdventureGen.names_of(ev["monsters"].map(func(m): return {"monster_id": m, "name": str(db.monster(m).get("name", m))}), db)), int(ev["dist_ft"])], UITheme.SIZE_SMALL, UISkin.ACCENT))
			v.add_child(_flow([UITheme.primary("Připravit souboj", func(): ambush.emit(ev), "Vygeneruje mapu okolí a postaví na ni nepřátele"), UITheme.ghost("Vyhnuli se", _clear_event)]))
	p.add_child(v)
	add_child(p)


func _clear_event() -> void:
	send.emit("dm.set_travel", {"travel": {"clear": "event"}})


func _settings(t: Dictionary) -> void:
	for spec in [["Tempo", "pace", Travel.PACES], ["Podnebí", "climate", Travel.CLIMATES], ["Období", "season", Travel.SEASONS]]:
		var ob := OptionButton.new()
		for k in spec[2]:
			ob.add_item(str(spec[2][k]))
			ob.set_item_metadata(ob.item_count - 1, k)
			if k == str(t[spec[1]]):
				ob.select(ob.item_count - 1)
		ob.item_selected.connect(func(i): send.emit("dm.set_travel", {"travel": {spec[1]: ob.get_item_metadata(i)}}))
		add_child(_flow([UITheme.label(spec[0], UITheme.SIZE_SMALL), ob]))
	add_child(UITheme.para(_big(Travel.PACE_NOTE[t["pace"]]) + ". Hory a bažina jdou jen pomalu, les a kopce nejvýš normálně.", UITheme.SIZE_CAPTION))
	var sp := SpinBox.new()
	sp.min_value = 0.5
	sp.max_value = 60
	sp.step = 0.5
	sp.value = float(t["miles"])
	sp.suffix = "mil"
	sp.value_changed.connect(func(v): send.emit("dm.set_travel", {"travel": {"miles": v}}))
	add_child(_flow([UITheme.label("Jedno políčko", UITheme.SIZE_SMALL), sp]))
	var boat := CheckBox.new()
	boat.text = "Mají loď"
	boat.button_pressed = bool(t["boat"])
	boat.toggled.connect(func(v): send.emit("dm.set_travel", {"travel": {"boat": v}}))
	add_child(_flow([boat, _btn("Jiné počasí", func(): send.emit("dm.roll_weather", {}))]))


func _time_dialog() -> void:
	var n := SpinBox.new()
	n.min_value = 1
	n.max_value = 999
	n.value = 1
	var unit := OptionButton.new()
	for u in [["hodin", 60], ["minut", 1], ["dní", 1440]]:
		unit.add_item(str(u[0]))
		unit.set_item_metadata(unit.item_count - 1, u[1])
	var why := UITheme.line_edit("co se mezitím dělo (uvidí hráči, nemusíš psát)")
	dialog.emit("Posunout čas", UITheme.vbox([_flow([n, unit]), why, UITheme.para("Kouzla a účinky, kterým mezitím vyprší čas, skončí samy.", UITheme.SIZE_CAPTION, UISkin.TEXT_DIM, 340)]), "Posunout", func():
		send.emit("dm.pass_time", {"amount": int(n.value) * int(unit.get_selected_metadata()), "text": why.text.strip_edges()}))


func _place(c: Vector2i) -> String:
	for p in cs.campaign.get("world", {}).get("pins", {}).values():
		if TacticalGrid.v2i(p.get("cell", [-1, -1])) == c:
			return str(p["name"])
	return str(Travel.terrain(Travel.terrain_at(cs.campaign.get("world", {}), c.x, c.y))["name"])


func _tool(t: String) -> void:
	tool = "" if tool == t else t
	pick.emit(tool)
	refresh()


func picked(cell: Vector2i) -> void:
	# Kliknutí na mapu, když je zapnutý nástroj.
	if tool == "party":
		send.emit("dm.set_travel", {"cell": [cell.x, cell.y], "travel": {}})
		goal = Vector2i(-1, -1)
	elif tool == "goal":
		goal = cell
	tool = ""
	pick.emit("")
	refresh()


func _big(s: String) -> String:
	return s.left(1).to_upper() + s.substr(1)


func _btn(text: String, cb: Callable, tip: String = "") -> Button:
	return UITheme.button(text, cb, tip)


func _flow(children: Array) -> HFlowContainer:
	var h := HFlowContainer.new()
	h.add_theme_constant_override("h_separation", 6)
	h.add_theme_constant_override("v_separation", 6)
	for c in children:
		h.add_child(c)
	return h
