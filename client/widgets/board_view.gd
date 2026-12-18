# board_view.gd – nástěnka (kap. 9): pověsti (píše DM, může je nechat skryté a zveřejnit třeba jako odměnu),
# návrhy výprav (píšou hráči: kam a proč; ostatní se přihlásí „Chci jít“), a downtime mezi sezeními (hráč pošle
# žádost za svou postavu, DM ji vyřídí textem a případně zlatem / XP / předmětem). Rozepsaný text se neztratí.
class_name BoardView
extends VBoxContainer

signal send(t: String, p: Dictionary)

var cs: ClientState
var _stale := false
var _resolve_open := ""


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
	var board: Dictionary = cs.campaign.get("board", {})
	var posts: Array = board.values()
	posts.sort_custom(func(a, b): return int(a.get("ts", 0)) > int(b.get("ts", 0)))
	# Pověsti
	add_child(UITheme.label("POVĚSTI", 13, UISkin.ACCENT))
	var rumors := posts.filter(func(p): return str(p.get("kind", "")) == "rumor")
	if rumors.is_empty():
		add_child(UITheme.label("Na nástěnce zatím nic není.", 14, UISkin.TEXT_DIM))
	for p in rumors:
		add_child(_post(p))
	if cs.is_dm():
		add_child(_new_post_box("rumor"))
	# Návrhy výprav
	add_child(UITheme.spacer(6))
	add_child(UITheme.label("NÁVRHY VÝPRAV", 13, UISkin.ACCENT))
	var props := posts.filter(func(p): return str(p.get("kind", "")) == "proposal")
	props.sort_custom(func(a, b): return (str(a.get("status", "open")) == "open") and str(b.get("status", "open")) != "open")
	if props.is_empty():
		add_child(UITheme.label("Kam vyrazit příště? Navrhni výpravu a ostatní se přidají.", 14, UISkin.TEXT_DIM))
	for p2 in props:
		add_child(_post(p2))
	add_child(_new_post_box("proposal"))
	# Downtime
	add_child(UITheme.spacer(6))
	add_child(UITheme.label("DOWNTIME (MEZI SEZENÍMI)", 13, UISkin.ACCENT))
	_downtime()


func _post(p: Dictionary) -> Control:
	var v := VBoxContainer.new()
	var me := cs.user_id()
	var mine := str(p.get("author", "")) == me
	var closed := str(p.get("status", "open")) == "closed"
	var head := HBoxContainer.new()
	var title := str(p.get("title", ""))
	head.add_child(UITheme.expand(UITheme.label(title + ("  (uzavřeno)" if closed else ""), 17, UISkin.TEXT_DIM if closed else UISkin.TEXT)))
	if str(p.get("kind", "")) == "rumor" and cs.is_dm():
		var pub := CheckBox.new()
		pub.text = "Zveřejněno"
		pub.button_pressed = bool(p.get("public", false))
		pub.toggled.connect(func(on): send.emit("wm.board_update", {"post_id": p["id"], "public": on}))
		head.add_child(pub)
	if mine or cs.is_dm():
		if str(p.get("kind", "")) == "proposal":
			head.add_child(UITheme.button("Otevřít" if closed else "Uzavřít", func():
				send.emit("wm.board_update", {"post_id": p["id"], "status": "open" if closed else "closed"})))
		head.add_child(UITheme.button("Smazat", func(): send.emit("wm.board_delete", {"post_id": p["id"]})))
	v.add_child(head)
	var meta := "od %s" % str(p.get("author_name", "")) if str(p.get("kind", "")) == "proposal" else "pověst"
	if str(p.get("reward", "")) != "":
		meta += " · odměna: " + str(p["reward"])
	v.add_child(UITheme.label(meta, 12, UISkin.TEXT_DIM))
	if str(p.get("text", "")) != "":
		var t := UITheme.label(str(p["text"]), 14)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(t)
	if cs.is_dm() and str(p.get("dm_note", "")) != "":
		var dn := UITheme.label("Poznámka DM: " + str(p["dm_note"]), 13, UISkin.ACCENT2)
		dn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(dn)
	if str(p.get("kind", "")) == "proposal":
		var who: Array = p.get("interested", []).map(func(u): return cs.member_name(str(u)))
		var row := HBoxContainer.new()
		row.add_child(UITheme.expand(UITheme.label("Chtějí jít (%d): %s" % [who.size(), ", ".join(who)], 13, UISkin.OK if who.size() > 0 else UISkin.TEXT_DIM)))
		if not closed and not cs.is_dm():
			var joined: bool = p.get("interested", []).has(me)
			row.add_child(UITheme.button("Nechci" if joined else "Chci jít", func():
				send.emit("wm.board_interest", {"post_id": p["id"], "on": not joined})))
		v.add_child(row)
	return UITheme.panel(v, 10)


func _new_post_box(kind: String) -> Control:
	var v := VBoxContainer.new()
	var title := UITheme.line_edit("kam? (např. Stará strážní věž)" if kind == "proposal" else "pověst (např. V lese u Lomné prý řádí vlci)")
	var text := TextEdit.new()
	text.placeholder_text = "proč tam jít, co víme, kdo by měl jít…" if kind == "proposal" else "podrobnosti pověsti"
	text.custom_minimum_size = Vector2(0, 60)
	text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	v.add_child(title)
	v.add_child(text)
	var row := HBoxContainer.new()
	var reward: LineEdit
	var hidden: CheckBox
	if kind == "rumor":
		reward = UITheme.line_edit("odměna (nepovinné)")
		hidden = CheckBox.new()
		hidden.text = "Zatím skrytá"
		row.add_child(UITheme.expand(reward))
		row.add_child(hidden)
	row.add_child(UITheme.button("Přidat pověst" if kind == "rumor" else "Navrhnout výpravu", func():
		if title.text.strip_edges() == "":
			return
		var p := {"kind": kind, "title": title.text.strip_edges(), "text": text.text.strip_edges()}
		if kind == "rumor":
			p["public"] = not hidden.button_pressed
			p["reward"] = reward.text.strip_edges()
		title.text = ""
		text.text = ""
		send.emit("wm.board_post", p)))
	v.add_child(row)
	return UITheme.panel(v, 8)


func _downtime() -> void:
	var reqs: Array = cs.campaign.get("downtime", {}).values()
	reqs.sort_custom(func(a, b): return int(a.get("ts", 0)) > int(b.get("ts", 0)))
	if not cs.is_dm():
		var mine: Array = []
		for chid in cs.campaign.get("characters", {}):
			var ch: Dictionary = cs.campaign["characters"][chid]
			if str(ch.get("owner_user_id", "")) == cs.user_id() and not bool(ch.get("dead", false)):
				mine.append(ch)
		if mine.is_empty():
			add_child(UITheme.label("Nejdřív si vezmi nebo vytvoř postavu.", 14, UISkin.TEXT_DIM))
		else:
			add_child(_downtime_form(mine))
	var pending := reqs.filter(func(r): return str(r.get("status", "")) == "pending")
	var done := reqs.filter(func(r): return str(r.get("status", "")) != "pending")
	if cs.is_dm() and pending.is_empty():
		add_child(UITheme.label("Žádné čekající žádosti.", 14, UISkin.TEXT_DIM))
	for r in pending + done.slice(0, 20):
		add_child(_request(r))


func _downtime_form(chars: Array) -> Control:
	var v := VBoxContainer.new()
	var row := HBoxContainer.new()
	var ob := OptionButton.new()
	for ch in chars:
		ob.add_item(str(ch.get("name", "")))
		ob.set_item_metadata(ob.item_count - 1, str(ch["id"]))
	var kb := OptionButton.new()
	for k in WestMarches.DOWNTIME_KINDS:
		kb.add_item(str(WestMarches.DOWNTIME_KINDS[k]))
		kb.set_item_metadata(kb.item_count - 1, k)
	row.add_child(ob)
	row.add_child(kb)
	v.add_child(row)
	var text := TextEdit.new()
	text.placeholder_text = "Co postava mezi sezeními dělá? (např. kupuje lano a lektvar, píše dopis Vojtovi, pátrá po věži…)"
	text.custom_minimum_size = Vector2(0, 70)
	text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	v.add_child(text)
	v.add_child(UITheme.button("Poslat DM", func():
		if text.text.strip_edges() == "":
			return
		send.emit("wm.downtime_request", {"char_id": ob.get_item_metadata(ob.selected), "kind": kb.get_item_metadata(kb.selected),
			"text": text.text.strip_edges()})
		text.text = ""))
	return UITheme.panel(v, 8)


func _request(r: Dictionary) -> Control:
	var v := VBoxContainer.new()
	var st := str(r.get("status", "pending"))
	var st_txt: String = {"pending": "čeká na DM", "done": "vyřízeno", "rejected": "zamítnuto"}.get(st, st)
	var col: Color = {"pending": UISkin.ACCENT, "done": UISkin.OK, "rejected": UISkin.DANGER}.get(st, UISkin.TEXT)
	v.add_child(UITheme.hbox([UITheme.label("%s – %s" % [str(r.get("char_name", "")), str(WestMarches.DOWNTIME_KINDS.get(str(r.get("kind", "")), ""))], 16),
		UITheme.label("(%s)" % st_txt, 13, col)]))
	var t := UITheme.label(str(r.get("text", "")), 14)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(t)
	if str(r.get("response", "")) != "":
		var rl := UITheme.label("DM: " + str(r["response"]), 14, UISkin.ACCENT2)
		rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(rl)
	var chg: Dictionary = r.get("changes", {})
	var parts: Array = []
	if int(chg.get("gold", 0)) != 0:
		parts.append("%+d zl" % int(chg["gold"]))
	if int(chg.get("xp", 0)) != 0:
		parts.append("%+d XP" % int(chg["xp"]))
	if str(chg.get("item", "")) != "":
		parts.append("%s ×%d" % [str(chg.get("item_name", chg["item"])), int(chg.get("qty", 1))])
	if parts.size() > 0:
		v.add_child(UITheme.label("Změny: " + ", ".join(parts), 13, UISkin.OK))
	if cs.is_dm() and st == "pending":
		v.add_child(_resolve_form(r))
	return UITheme.panel(v, 10)


func _resolve_form(r: Dictionary) -> Control:
	var v := VBoxContainer.new()
	var resp := TextEdit.new()
	resp.placeholder_text = "Odpověď hráči (co se stalo)…"
	resp.custom_minimum_size = Vector2(0, 60)
	resp.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	v.add_child(resp)
	var row := HBoxContainer.new()
	var gold := _spin(-10000, 10000, 0)
	var xp := _spin(-10000, 10000, 0)
	var item := UITheme.line_edit("předmět (id nebo název)")
	var qty := _spin(-99, 99, 1)
	row.add_child(UITheme.label("Zlato", 13))
	row.add_child(gold)
	row.add_child(UITheme.label("XP", 13))
	row.add_child(xp)
	row.add_child(UITheme.expand(item))
	row.add_child(UITheme.label("×", 13))
	row.add_child(qty)
	v.add_child(row)
	var row2 := HBoxContainer.new()
	row2.add_child(UITheme.button("Vyřídit", func():
		send.emit("wm.downtime_resolve", {"req_id": r["id"], "status": "done", "response": resp.text.strip_edges(),
			"gold": int(gold.value), "xp": int(xp.value), "item": item.text.strip_edges(), "qty": int(qty.value)})))
	row2.add_child(UITheme.button("Zamítnout", func():
		send.emit("wm.downtime_resolve", {"req_id": r["id"], "status": "rejected", "response": resp.text.strip_edges()})))
	v.add_child(row2)
	return v


func _spin(a: int, b: int, val: int) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = a
	s.max_value = b
	s.value = val
	s.custom_minimum_size = Vector2(90, 0)
	return s

