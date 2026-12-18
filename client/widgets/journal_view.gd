# journal_view.gd – záložka „Deník“ (kap. 7.4, 8): sezení kampaně. DM sezení zahájí (cíl, postavy) a ukončí; server
# z logu složí automatické shrnutí. DM dopíše vyprávění → recap, který vidí všichni (hlavně ti, co chyběli).
# Hráč vidí ukončená sezení se shrnutím a recapem. Při psaní recapu se záložka nepřestavuje (neztratí text).
class_name JournalView
extends VBoxContainer

signal send(t: String, p: Dictionary)

var cs: ClientState
var _drafts: Dictionary = {}     # session_id -> rozepsaný recap
var _open: Dictionary = {}       # session_id -> rozbaleno
var _stale := false


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)


func refresh() -> void:
	var f := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if f != null and f is TextEdit and is_ancestor_of(f):
		_stale = true
		return
	_stale = false
	UITheme.clear(self)
	var sessions: Dictionary = cs.campaign.get("sessions", {})
	var active := str(cs.campaign.get("active_session", ""))
	var chars: Dictionary = cs.campaign.get("characters", {})
	add_child(UITheme.label("DENÍK VÝPRAV", 13, UISkin.ACCENT))
	if cs.is_dm():
		if active == "":
			add_child(_start_box(chars))
		else:
			var row := HBoxContainer.new()
			row.add_child(UITheme.label("Probíhá sezení %s." % str(sessions.get(active, {}).get("date", "")), 15, UISkin.OK))
			row.add_child(UITheme.button("Ukončit sezení", func(): send.emit("dm.session_end", {}),
				"Server složí automatické shrnutí z logu; pak můžeš dopsat recap."))
			add_child(row)
	elif active != "":
		add_child(UITheme.label("Probíhá sezení – cíl: %s" % str(sessions.get(active, {}).get("goal", "")), 15, UISkin.OK))
	var ids: Array = sessions.keys()
	ids.sort_custom(func(a, b): return int(sessions[a].get("seq_start", 0)) > int(sessions[b].get("seq_start", 0)))
	if ids.is_empty():
		add_child(UITheme.label("Zatím žádné sezení." + (" Zahaj první výše." if cs.is_dm() else ""), 14, UISkin.TEXT_DIM))
	for sid in ids:
		add_child(_session_panel(sessions[sid], chars, sid == active))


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
		te.focus_exited.connect(func():
			if _stale:
				refresh.call_deferred())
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
