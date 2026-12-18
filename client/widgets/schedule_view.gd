# schedule_view.gd – plánovač sezení (kap. 9): kalendář na 5 týdnů dopředu. Klik na den přepíná moji dostupnost
# (nic → můžu → možná → nic). Den, kdy může DM a aspoň N hráčů, je zvýrazněný jako vhodný termín; DM ho potvrdí
# (čas, poznámka) → oznámení v kampani. Potvrzené termíny nahoře, DM je může zrušit.
class_name ScheduleView
extends VBoxContainer

signal send(t: String, p: Dictionary)

const DAYS := ["Po", "Út", "St", "Čt", "Pá", "So", "Ne"]
const MONTHS := ["ledna", "února", "března", "dubna", "května", "června", "července", "srpna", "září", "října",
	"listopadu", "prosince"]
const WEEKS := 5

var cs: ClientState


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)


static func date_str(unix: int) -> String:
	var d := Time.get_date_dict_from_unix_time(unix)
	return "%04d-%02d-%02d" % [int(d["year"]), int(d["month"]), int(d["day"])]


static func human_date(ds: String) -> String:
	var p := ds.split("-")
	if p.size() != 3:
		return ds
	var unix := Time.get_unix_time_from_datetime_dict({"year": int(p[0]), "month": int(p[1]), "day": int(p[2]), "hour": 12})
	var wd := int(Time.get_date_dict_from_unix_time(unix)["weekday"])   # 0 = neděle
	return "%s %d. %s" % [DAYS[(wd + 6) % 7], int(p[2]), MONTHS[clampi(int(p[1]) - 1, 0, 11)]]


func refresh() -> void:
	UITheme.clear(self)
	var sch: Dictionary = cs.campaign.get("schedule", {})
	var avail: Dictionary = sch.get("avail", {})
	var me := cs.user_id()
	var dm := str(cs.campaign.get("dm", ""))
	var need := int(sch.get("min_players", 2))
	add_child(UITheme.label("PLÁNOVAČ SEZENÍ", 13, UISkin.ACCENT))
	# Potvrzené termíny
	var planned: Array = sch.get("planned", {}).values()
	planned.sort_custom(func(a, b): return str(a.get("date", "")) < str(b.get("date", "")))
	var today := Time.get_date_string_from_system()
	for pl in planned:
		if str(pl.get("date", "")) < today:
			continue
		var row := HBoxContainer.new()
		row.add_child(UITheme.expand(UITheme.label("» Sezení: %s%s%s" % [human_date(str(pl["date"])), (" v " + str(pl["time"])) if str(pl.get("time", "")) != "" else "",
			(" – " + str(pl["note"])) if str(pl.get("note", "")) != "" else ""], 17, UISkin.OK)))
		if cs.is_dm():
			row.add_child(UITheme.button("Zrušit", func(): send.emit("wm.unplan", {"plan_id": pl["id"]})))
		add_child(row)
	# Nastavení DM
	var help := UITheme.label("Klikni na den: můžu (zelená) » možná (žlutá) » nevím. Žlutý rámeček = vhodný termín, zelený = potvrzený.", 14, UISkin.TEXT_DIM)
	help.autowrap_mode = TextServer.AUTOWRAP_OFF
	add_child(help)
	var info := HBoxContainer.new()
	info.add_child(UITheme.label("Vhodný termín = DM + aspoň", 14, UISkin.TEXT_DIM))
	if cs.is_dm():
		var sp := SpinBox.new()
		sp.min_value = 1
		sp.max_value = 12
		sp.value = need
		sp.value_changed.connect(func(v): send.emit("wm.schedule_setting", {"min_players": int(v)}))
		info.add_child(sp)
	else:
		info.add_child(UITheme.label(str(need), 14, UISkin.ACCENT))
	info.add_child(UITheme.label("hráči.", 14, UISkin.TEXT_DIM))
	add_child(info)
	# Kalendář: od pondělí tohoto týdne
	# Místní dnešek v poledne jako „unix“ (bez posunu časové zóny), od něj počítáme dny.
	var dd := Time.get_date_dict_from_system()
	var now := Time.get_unix_time_from_datetime_dict({"year": dd["year"], "month": dd["month"], "day": dd["day"], "hour": 12})
	var wd := int(Time.get_date_dict_from_unix_time(now)["weekday"])
	var start := now - ((wd + 6) % 7) * 86400
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	for dname in DAYS:
		var l := UITheme.label(dname, 13, UISkin.TEXT_DIM)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		grid.add_child(l)
	var good := {}
	for g in WestMarches.good_dates(cs.campaign):
		good[str(g["date"])] = true
	var planned_dates := {}
	for pl2 in planned:
		planned_dates[str(pl2.get("date", ""))] = true
	for i in WEEKS * 7:
		var ds := date_str(start + i * 86400)
		grid.add_child(_day_cell(ds, ds < today, avail, me, dm, good.has(ds), planned_dates.has(ds)))
	add_child(grid)
	# Seznam vhodných termínů
	var gd: Array = WestMarches.good_dates(cs.campaign).filter(func(x): return str(x["date"]) >= today)
	add_child(UITheme.label("VHODNÉ TERMÍNY", 13, UISkin.ACCENT))
	if gd.is_empty():
		add_child(UITheme.label("Zatím žádný den, kdy může DM a aspoň %d hráči." % need, 14, UISkin.TEXT_DIM))
	for g2 in gd:
		var r2 := HBoxContainer.new()
		r2.add_child(UITheme.label("%s – jistě %d, možná %d" % [human_date(str(g2["date"])), int(g2["players"]), int(g2["maybe"])], 15))
		r2.add_child(UITheme.label("(%s)" % ", ".join(_names_for(str(g2["date"]))), 13, UISkin.TEXT_DIM))
		if cs.is_dm() and not planned_dates.has(str(g2["date"])):
			r2.add_child(UITheme.button("Potvrdit termín…", func(): _plan_dialog(str(g2["date"]))))
		add_child(r2)
	if cs.is_dm():
		var ob := UITheme.button("Potvrdit jiný den…", func(): _plan_dialog(today))
		ob.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		add_child(ob)


func _names_for(ds: String) -> Array:
	var out: Array = []
	var avail: Dictionary = cs.campaign.get("schedule", {}).get("avail", {})
	for uid in avail:
		if str(avail[uid].get(ds, "")) == "yes" and uid != str(cs.campaign.get("dm", "")):
			out.append(cs.member_name(uid))
	return out


func _day_cell(ds: String, past: bool, avail: Dictionary, me: String, dm: String, good: bool, planned: bool) -> Control:
	var mine := str(avail.get(me, {}).get(ds, ""))
	var yes: Array = []
	var maybe: Array = []
	for uid in avail:
		var v := str(avail[uid].get(ds, ""))
		if v == "yes":
			yes.append(cs.member_name(uid) + (" (DM)" if uid == dm else ""))
		elif v == "maybe":
			maybe.append(cs.member_name(uid))
	var b := Button.new()
	b.custom_minimum_size = Vector2(96, 58)
	b.clip_text = true
	var p := ds.split("-")
	b.text = "%d.%d.\n%s" % [int(p[2]), int(p[1]), ("√ %d" % yes.size() if yes.size() > 0 else "") + (("  ? %d" % maybe.size()) if maybe.size() > 0 else "")]
	b.tooltip_text = "Můžou: %s\nMožná: %s" % [", ".join(yes) if yes.size() > 0 else "–", ", ".join(maybe) if maybe.size() > 0 else "–"]
	var bg := UISkin.PANEL_LIGHT
	if mine == "yes":
		bg = Color(0.22, 0.42, 0.25)
	elif mine == "maybe":
		bg = Color(0.45, 0.4, 0.18)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg if not past else UISkin.PANEL
	sb.set_corner_radius_all(6)
	if good or planned:
		sb.border_color = UISkin.OK if planned else UISkin.ACCENT
		sb.set_border_width_all(3)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb)
	b.disabled = past
	b.pressed.connect(func():
		var nxt: String = {"": "yes", "yes": "maybe", "maybe": ""}[mine]
		send.emit("wm.availability", {"date": ds, "value": nxt}))
	return b


func _plan_dialog(date: String) -> void:
	var de := UITheme.line_edit("RRRR-MM-DD")
	de.text = date
	var te := UITheme.line_edit("čas, např. 18:00")
	var ne := UITheme.line_edit("poznámka (kde, co vzít…)")
	var v := UITheme.vbox([UITheme.label("Datum:"), de, UITheme.label("Čas:"), te, UITheme.label("Poznámka:"), ne])
	var d := ConfirmationDialog.new()
	d.title = "Potvrdit termín sezení"
	d.ok_button_text = "Potvrdit"
	d.cancel_button_text = "Zrušit"
	d.add_child(v)
	d.confirmed.connect(func(): send.emit("wm.plan", {"date": de.text.strip_edges(), "time": te.text.strip_edges(), "note": ne.text.strip_edges()}))
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered(Vector2i(380, 0))
