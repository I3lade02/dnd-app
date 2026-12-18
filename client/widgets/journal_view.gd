# journal_view.gd – záložka „Deník“ (kap. 7.4, 8): sezení kampaně. DM sezení zahájí (cíl, postavy) a ukončí; server
# z logu složí automatické shrnutí. DM dopíše vyprávění → recap, který vidí všichni (hlavně ti, co chyběli).
# Hráč vidí ukončená sezení se shrnutím a recapem. Při psaní recapu se záložka nepřestavuje (neztratí text).
# M10: příští potvrzený termín, při ukončení „návrat do bezpečí“ (kdo zůstal venku) a „Co družina ví“ (wiki).
class_name JournalView
extends VBoxContainer

signal send(t: String, p: Dictionary)
signal open_wiki(wiki_id: String)

var cs: ClientState
var _drafts: Dictionary = {}     # session_id -> rozepsaný recap
var _open: Dictionary = {}       # session_id -> rozbaleno
var _stale := false


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)


func _process(_d: float) -> void:
	if _stale and UITheme.can_rebuild_now(self):
		refresh()


func refresh() -> void:
	if UITheme.editing_inside(self):
		_stale = true
		return
	_stale = false
	UITheme.clear(self)
	var sessions: Dictionary = cs.campaign.get("sessions", {})
	var active := str(cs.campaign.get("active_session", ""))
	var chars: Dictionary = cs.campaign.get("characters", {})
	add_child(UITheme.label("DENÍK VÝPRAV", 13, UISkin.ACCENT))
	var today := Time.get_date_string_from_system()
	var planned: Array = cs.campaign.get("schedule", {}).get("planned", {}).values().filter(func(pl): return str(pl.get("date", "")) >= today)
	planned.sort_custom(func(a, b): return str(a.get("date", "")) < str(b.get("date", "")))
	if planned.size() > 0:
		var pl: Dictionary = planned[0]
		add_child(UITheme.label("Příští sezení: %s%s" % [ScheduleView.human_date(str(pl["date"])),
			(" v " + str(pl["time"])) if str(pl.get("time", "")) != "" else ""], 15, UISkin.ACCENT2))
	if cs.is_dm():
		if active == "":
			add_child(_start_box(chars))
		else:
			var row := HBoxContainer.new()
			row.add_child(UITheme.label("Probíhá sezení %s." % str(sessions.get(active, {}).get("date", "")), 15, UISkin.OK))
			row.add_child(UITheme.button("Ukončit sezení…", func(): _end_dialog(sessions.get(active, {}), chars),
				"Označíš, kdo se vrátil do bezpečí; server složí automatické shrnutí z logu, pak můžeš dopsat recap."))
			add_child(row)
	elif active != "":
		add_child(UITheme.label("Probíhá sezení – cíl: %s" % str(sessions.get(active, {}).get("goal", "")), 15, UISkin.OK))
	var ids: Array = sessions.keys()
	ids.sort_custom(func(a, b): return int(sessions[a].get("seq_start", 0)) > int(sessions[b].get("seq_start", 0)))
	if ids.is_empty():
		add_child(UITheme.label("Zatím žádné sezení." + (" Zahaj první výše." if cs.is_dm() else ""), 14, UISkin.TEXT_DIM))
	for sid in ids:
		add_child(_session_panel(sessions[sid], chars, sid == active))
	_known()


func _known() -> void:
	# Co družina ví: záznamy wiki, které hráči znají (úkoly první), klik otevře wiki.
	var wiki: Dictionary = cs.campaign.get("wiki", {})
	var known: Array = wiki.values().filter(func(w): return not cs.is_dm() or bool(w.get("players_know", false)))
	add_child(UITheme.spacer(6))
	add_child(UITheme.label("CO DRUŽINA VÍ", 13, UISkin.ACCENT))
	if known.is_empty():
		add_child(UITheme.label("Zatím nic – DM odkrývá záznamy wiki během hry.", 14, UISkin.TEXT_DIM))
		return
	var order: Array = WikiView.KIND_ORDER
	known.sort_custom(func(a, b):
		var ia := order.find(str(a.get("kind", "note")))
		var ib := order.find(str(b.get("kind", "note")))
		return ia < ib if ia != ib else str(a.get("title", "")) < str(b.get("title", "")))
	var flow := HFlowContainer.new()
	var last := ""
	for w in known:
		var k := str(w.get("kind", "note"))
		if k != last:
			last = k
			if flow.get_child_count() > 0:
				add_child(flow)
			flow = HFlowContainer.new()
			add_child(UITheme.label(str(WikiView.KIND_NAMES.get(k, k)), 13, UISkin.TEXT_DIM))
		var b := UITheme.button(str(w.get("title", "")), func(): open_wiki.emit(str(w["id"])))
		flow.add_child(b)
	if flow.get_child_count() > 0:
		add_child(flow)


func _end_dialog(ss: Dictionary, chars: Dictionary) -> void:
	# Návrat do bezpečí: výchozí = všichni se vrátili s ostatními; DM odškrtne, kdo zůstal venku a kde.
	var v := VBoxContainer.new()
	v.add_child(UITheme.label("Kdo se vrátil do bezpečí?", 15))
	var rows := {}
	for chid in ss.get("characters", []):
		var ch: Dictionary = chars.get(str(chid), {})
		if ch.is_empty():
			continue
		var cb := CheckBox.new()
		cb.text = str(ch.get("name", ""))
		cb.button_pressed = true
		var where := UITheme.line_edit("kde zůstal(a)?")
		where.editable = false
		cb.toggled.connect(func(on): where.editable = not on)
		v.add_child(UITheme.hbox([cb, UITheme.expand(where)]))
		rows[str(chid)] = [cb, where]
	var hint := UITheme.label("Postava mimo bezpečí bude označená; o tom, co se s ní stane, rozhodneš ty.", 12, UISkin.TEXT_DIM)
	hint.custom_minimum_size = Vector2(420, 0)
	v.add_child(hint)
	var d := ConfirmationDialog.new()
	d.title = "Ukončit sezení"
	d.ok_button_text = "Ukončit sezení"
	d.cancel_button_text = "Zpět"
	d.add_child(v)
	d.confirmed.connect(func():
		var safety := {}
		for chid in rows:
			safety[chid] = {"safe": rows[chid][0].button_pressed, "where": rows[chid][1].text.strip_edges()}
		send.emit("dm.session_end", {"safety": safety}))
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered(Vector2i(460, 0))


func _start_box(chars: Dictionary) -> Control:
	var v := VBoxContainer.new()
	var goal := UITheme.line_edit("cíl výpravy (např. Prozkoumat goblinní doupě)")
	v.add_child(goal)
	var sel := {}
	var flow := HFlowContainer.new()
	for chid in chars:
		var ch: Dictionary = chars[chid]
		if not bool(ch.get("approved", false)) or bool(ch.get("dead", false)):
			continue
		var cb := CheckBox.new()
		cb.text = str(ch.get("name", ""))
		cb.button_pressed = str(ch.get("owner_user_id", "")) != ""
		sel[chid] = cb.button_pressed
		cb.toggled.connect(func(on): sel[chid] = on)
		flow.add_child(cb)
	v.add_child(flow)
	var b := UITheme.button("» Zahájit sezení", func():
		var ids: Array = []
		for k in sel:
			if bool(sel[k]):
				ids.append(k)
		send.emit("dm.session_start", {"goal": goal.text.strip_edges(), "character_ids": ids}))
	b.add_theme_color_override("font_color", UISkin.ACCENT)
	v.add_child(b)
	return UITheme.panel(v, 10)


func _session_panel(ss: Dictionary, chars: Dictionary, is_active: bool) -> Control:
	var sid := str(ss.get("id", ""))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var head := HBoxContainer.new()
	var title := "Sezení %d · %s" % [int(ss.get("number", 0)), str(ss.get("date", ""))]
	head.add_child(UITheme.expand(UITheme.label(title, 18)))
	var opened := bool(_open.get(sid, is_active or not ss.has("dm_summary") or _open.is_empty()))
	head.add_child(UITheme.button("Sbalit" if opened else "Rozbalit", func():
		_open[sid] = not opened
		refresh()))
	v.add_child(head)
	if str(ss.get("goal", "")) != "":
		v.add_child(UITheme.label("Cíl: " + str(ss["goal"]), 14, UISkin.TEXT_DIM))
	if not opened:
		return UITheme.panel(v, 10)
	# Recap (vyprávění DM)
	var recap := str(ss.get("dm_summary", ""))
	if cs.is_dm() and not is_active:
		v.add_child(UITheme.label("Recap (vidí všichni):", 13, UISkin.ACCENT))
		var te := TextEdit.new()
		te.text = str(_drafts.get(sid, recap))
		te.placeholder_text = "Co se stalo, vlastními slovy… (shrnutí níže můžeš použít jako základ)"
		te.custom_minimum_size = Vector2(0, 120)
		te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		te.text_changed.connect(func(): _drafts[sid] = te.text)
		v.add_child(te)
		var row := HBoxContainer.new()
		row.add_child(UITheme.button("Uložit recap", func():
			_drafts.erase(sid)
			send.emit("dm.session_recap", {"session_id": sid, "text": te.text})))
		row.add_child(UITheme.button("Vložit shrnutí", func():
			te.text = (te.text + "\n\n" if te.text.strip_edges() != "" else "") + SessionLog.summary_text(ss, chars)
			_drafts[sid] = te.text, "Vloží automatické shrnutí do recapu k úpravě"))
		v.add_child(row)
	elif recap != "":
		var rl := UITheme.label(recap, 15)
		rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(rl)
	# Automatické shrnutí
	var sm: Dictionary = ss.get("auto_summary", ss.get("live_summary", {}))
	if not sm.is_empty():
		var tmp := ss.duplicate()
		tmp["auto_summary"] = sm
		v.add_child(UITheme.label("Shrnutí z logu%s:" % (" (průběžné)" if is_active else ""), 13, UISkin.ACCENT))
		var txt := SessionLog.summary_text(tmp, chars)
		var sl := UITheme.label(txt if txt != "" else "(nic se nezaznamenalo)", 13, UISkin.TEXT_DIM)
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(sl)
	elif is_active:
		var names: Array = []
		for chid in ss.get("characters", []):
			names.append(str(chars.get(chid, {}).get("name", chid)))
		v.add_child(UITheme.label("Výprava: " + ", ".join(names), 13, UISkin.TEXT_DIM))
	return UITheme.panel(v, 10)
