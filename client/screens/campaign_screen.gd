# campaign_screen.gd – přehled kampaně mimo souboj: postavy (výběr, tvorba, schvalování DM), souboje (encountery
# s obtížností a spuštěním), wiki, členové a pozvánky, odpočinky a XP. Vpravo log a chat.
class_name CampaignScreen
extends Control

signal send(t: String, p: Dictionary)
signal back
signal to_combat
signal new_character
signal show_sheet(char_id: String)
signal set_prefs(prefs: Dictionary)
signal edit_map(map_id: String)

var cs: ClientState
var db: ContentDB
var tabs: TabContainer
var log_panel: LogPanel
var _header: HBoxContainer
var _chars: VBoxContainer
var _fights: VBoxContainer
var _wiki: HBoxContainer
var _members: VBoxContainer
var _maps: VBoxContainer
var _wiki_sel := ""
var _start_sel: Dictionary = {}     # char_id -> bool (výběr postav do souboje)
var _pending_log: Array = []


func setup(state: ClientState, content: ContentDB) -> void:
	cs = state
	db = content
	_build()
	cs.changed.connect(refresh)
	cs.events_received.connect(func(evs):
		_pending_log.append_array(evs)
		_flush_log.call_deferred())
	log_panel.rebuild()
	refresh()


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	_header = HBoxContainer.new()
	root.add_child(UITheme.panel(_header))
	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(mid)
	tabs = TabContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(tabs)
	_chars = _tab("Postavy")
	_fights = _tab("Souboje")
	var wscroll := _tab("Wiki")
	_wiki = HBoxContainer.new()
	_wiki.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_wiki.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wscroll.add_child(_wiki)
	_maps = _tab("Mapy")
	_members = _tab("Členové")
	log_panel = LogPanel.new()
	log_panel.cs = cs
	log_panel.custom_minimum_size = Vector2(360, 0)
	log_panel.chat_send.connect(func(t): send.emit(Protocol.CHAT_SEND, {"text": t}))
	mid.add_child(UITheme.panel(log_panel))


func _tab(title: String) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.name = title
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 8)
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 12)
	m.add_child(v)
	sc.add_child(m)
	tabs.add_child(sc)
	return v


func _flush_log() -> void:
	if _pending_log.size() > 0:
		log_panel.add_events(_pending_log)
		_pending_log = []


func refresh() -> void:
	_flush_log()
	if cs.campaign.is_empty() or _header == null:
		return
	_refresh_header()
	_refresh_chars()
	_refresh_fights()
	_refresh_wiki()
	_refresh_maps()
	_refresh_members()


func _refresh_header() -> void:
	UITheme.clear(_header)
	_header.add_child(UITheme.button("« Kampaně", func(): back.emit()))
	_header.add_child(UITheme.title(str(cs.campaign.get("name", "")), 24))
	_header.add_child(UITheme.label("  %s" % ("DM" if cs.is_dm() else "hráč"), 15, UISkin.ACCENT))
	_header.add_child(UITheme.expand(Control.new()))
	if cs.in_combat() or cs.exploring():
		var b := UITheme.button("» Do souboje" if cs.in_combat() else "» Na mapu", func(): to_combat.emit())
		b.add_theme_color_override("font_color", UISkin.ACCENT)
		_header.add_child(b)
	# Předvolby hráče: fyzické kostky, příležitostné útoky
	var prefs: Dictionary = cs.you.get("prefs", {})
	var phys := CheckBox.new()
	phys.text = "Fyzické kostky"
	phys.tooltip_text = "Házíš vlastními kostkami a výsledek zadáš do aplikace."
	phys.button_pressed = bool(prefs.get("physical", false))
	phys.toggled.connect(func(v): set_prefs.emit({"physical": v}))
	_header.add_child(phys)
	var oa := OptionButton.new()
	oa.tooltip_text = "Příležitostné útoky: ptát se / vždy / nikdy"
	for it in [["ask", "PÚ: ptát se"], ["always", "PÚ: vždy"], ["never", "PÚ: nikdy"]]:
		oa.add_item(it[1])
		oa.set_item_metadata(oa.item_count - 1, it[0])
		if str(prefs.get("oa_pref", "ask")) == it[0]:
			oa.select(oa.item_count - 1)
	oa.item_selected.connect(func(i): set_prefs.emit({"oa_pref": oa.get_item_metadata(i)}))
	_header.add_child(oa)


# --- Postavy ---------------------------------------------------------------------------------

func _char_line(ch: Dictionary) -> String:
	var cls := db.klass(str(ch.get("class", "")))
	var sp := db.species_def(str(ch.get("species", "")))
	return "%s %s, úroveň %d" % [str(sp.get("name", ch.get("species", ""))), str(cls.get("name", ch.get("class", ""))), int(ch.get("level", 1))]


func _refresh_chars() -> void:
	UITheme.clear(_chars)
	var chars: Dictionary = cs.campaign.get("characters", {})
	var mine: Array = []
	var premade: Array = []
	var others: Array = []
	var pending: Array = []
	for chid in chars:
		var ch: Dictionary = chars[chid]
		var owner := str(ch.get("owner_user_id", ""))
		if not bool(ch.get("approved", false)):
			pending.append(ch)
		elif owner == cs.user_id():
			mine.append(ch)
		elif owner == "":
			premade.append(ch)
		else:
			others.append(ch)
	var row := HBoxContainer.new()
	row.add_child(UITheme.title("Postavy", 22))
	row.add_child(UITheme.expand(Control.new()))
	row.add_child(UITheme.button("+ Vytvořit postavu", func(): new_character.emit()))
	_chars.add_child(row)
	if not cs.is_dm():
		_section(_chars, "Moje postavy")
		if mine.is_empty():
			_chars.add_child(UITheme.label("Zatím nemáš postavu – vezmi si předpřipravenou, nebo si vytvoř vlastní (DM ji schválí).", 14, UISkin.TEXT_DIM))
		for ch in mine:
			_chars.add_child(_char_card(ch, [["Karta", func(): show_sheet.emit(ch["id"])], ["Pustit", func(): send.emit(Protocol.CHAR_RELEASE, {"char_id": ch["id"]})]]))
		var my_pending := pending.filter(func(c): return str(c.get("owner_user_id", "")) == cs.user_id())
		if my_pending.size() > 0:
			_section(_chars, "Čeká na schválení DM")
			for ch in my_pending:
				var note := str(ch.get("review_note", ""))
				_chars.add_child(_char_card(ch, [["Karta", func(): show_sheet.emit(ch["id"])]], ("Poznámka DM: " + note) if note != "" else ""))
	else:
		if pending.size() > 0:
			_section(_chars, "Ke schválení")
			for ch in pending:
				_chars.add_child(_char_card(ch, [["Karta", func(): show_sheet.emit(ch["id"])],
					["Schválit", func(): send.emit("dm.approve_character", {"char_id": ch["id"], "approved": true})],
					["Vrátit", func(): _dlg_reject(ch)]], "Hráč: %s" % cs.member_name(str(ch.get("owner_user_id", "")))))
		_section(_chars, "Postavy hráčů")
		for ch in others + mine:
			_chars.add_child(_char_card(ch, [["Karta", func(): show_sheet.emit(ch["id"])], ["Uvolnit", func(): send.emit(Protocol.CHAR_RELEASE, {"char_id": ch["id"]})]],
				"Hráč: %s" % cs.member_name(str(ch.get("owner_user_id", "")))))
	_section(_chars, "Předpřipravené postavy (volné)")
	for ch in premade:
		var acts: Array = [["Karta", func(): show_sheet.emit(ch["id"])]]
		if not cs.is_dm():
			acts.append(["Vzít si", func(): send.emit(Protocol.CHAR_CLAIM, {"char_id": ch["id"]})])
		_chars.add_child(_char_card(ch, acts))
	if not cs.is_dm() and others.size() > 0:
		_section(_chars, "Ostatní ve skupině")
		for ch in others:
			_chars.add_child(_char_card(ch, [], "Hráč: %s" % cs.member_name(str(ch.get("owner_user_id", "")))))
	if cs.is_dm():
		_section(_chars, "Hody, odpočinek a odměny")
		var ids: Array = []
		for ch in others + mine:
			ids.append(ch["id"])
		var r := HFlowContainer.new()
		r.add_child(UITheme.button("Krátký odpočinek", func(): send.emit("dm.short_rest", {"char_ids": ids}), "Postavy utratí kostky životů dle potřeby a obnoví zdroje"))
		r.add_child(UITheme.button("Dlouhý odpočinek", func(): send.emit("dm.long_rest", {"char_ids": ids})))
		r.add_child(UITheme.button("Žádost o hod…", func(): RollRequest.open_dm_dialog(self, cs, func(t, p): send.emit(t, p)),
			"Hráč hodí na dovednost / záchranu proti skrytému DC"))
		r.add_child(UITheme.button("Udělit XP…", func(): _dlg_xp(ids)))
		r.add_child(UITheme.button("Dát předmět…", func(): _dlg_item(others + mine)))
		_chars.add_child(r)


func _section(parent: Control, t: String) -> void:
	parent.add_child(UITheme.spacer(4))
	parent.add_child(UITheme.label(t.to_upper(), 13, UISkin.ACCENT))


func _char_card(ch: Dictionary, actions: Array, extra: String = "") -> Control:
	var row := HBoxContainer.new()
	var sw := ColorRect.new()
	sw.color = Color.from_string(str(ch.get("token_color", "#4a7fc0")), Color(0.3, 0.5, 0.8))
	sw.custom_minimum_size = Vector2(10, 0)
	row.add_child(sw)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hp = ch.get("hp", {})
	var hp_t := ""
	if hp is Dictionary and hp.has("max"):
		hp_t = "   HP %d/%d" % [int(hp.get("current", 0)), int(hp.get("max", 0))]
	info.add_child(UITheme.label(str(ch.get("name", "")) + ("  †" if bool(ch.get("dead", false)) else ""), 18))
	info.add_child(UITheme.label(_char_line(ch) + hp_t + ("   XP %d" % int(ch.get("xp", 0)) if ch.has("xp") else ""), 13, UISkin.TEXT_DIM))
	if str(ch.get("description", "")) != "":
		var d := UITheme.label(str(ch["description"]), 13)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(d)
	if extra != "":
		info.add_child(UITheme.label(extra, 13, UISkin.ACCENT2))
	row.add_child(info)
	for a in actions:
		row.add_child(UITheme.button(a[0], a[1]))
	return UITheme.panel(row, 8)


func _dlg_reject(ch: Dictionary) -> void:
	var e := UITheme.line_edit("co upravit (uvidí hráč)")
	_dialog("Vrátit k úpravě", UITheme.vbox([UITheme.label("Postava %s" % str(ch.get("name", ""))), e]), "Odeslat", func():
		send.emit("dm.approve_character", {"char_id": ch["id"], "approved": false, "note": e.text}))


func _dlg_xp(ids: Array) -> void:
	var sp := SpinBox.new()
	sp.min_value = 0
	sp.max_value = 100000
	sp.step = 25
	sp.value = 100
	_dialog("Udělit XP", UITheme.vbox([UITheme.label("XP pro každou postavu hráče:"), sp]), "Udělit", func():
		send.emit("dm.award_xp", {"amount": int(sp.value), "char_ids": ids}))


func _dlg_item(chars: Array) -> void:
	var ob := OptionButton.new()
	for ch in chars:
		ob.add_item(str(ch.get("name", "")))
	var item := UITheme.line_edit("předmět (např. potion_of_healing nebo text)")
	var qty := SpinBox.new()
	qty.min_value = 1
	qty.max_value = 99
	qty.value = 1
	var gold := SpinBox.new()
	gold.min_value = -10000
	gold.max_value = 10000
	gold.value = 0
	_dialog("Dát předmět", UITheme.vbox([UITheme.label("Komu:"), ob, UITheme.label("Předmět:"), item, UITheme.label("Počet:"), qty,
		UITheme.label("Zlaťáky (GP):"), gold]), "Dát", func():
		if chars.is_empty():
			return
		send.emit("dm.give_item", {"char_id": chars[ob.selected]["id"], "item": item.text.strip_edges(), "qty": int(qty.value), "gold": int(gold.value)}))


func _dialog(title: String, content: Control, ok_text: String, on_ok: Callable) -> void:
	var d := ConfirmationDialog.new()
	d.title = title
	d.ok_button_text = ok_text
	d.cancel_button_text = "Zrušit"
	d.add_child(content)
	d.confirmed.connect(on_ok)
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered(Vector2i(440, 0))


# --- Souboje --------------------------------------------------------------------------------

func _refresh_fights() -> void:
	UITheme.clear(_fights)
	_fights.add_child(UITheme.title("Souboje", 22))
	if cs.in_combat():
		_fights.add_child(UITheme.label("Právě probíhá souboj (kolo %d)." % int(cs.combat.get("round", 1)), 16, UISkin.ACCENT))
		_fights.add_child(UITheme.button("Do souboje", func(): to_combat.emit()))
	if not cs.is_dm():
		if not cs.in_combat():
			_fights.add_child(UITheme.label("Čeká se, až DM spustí souboj. Mezitím si vyber postavu.", 15, UISkin.TEXT_DIM))
		return
	# Výběr postav do souboje
	var chars: Dictionary = cs.campaign.get("characters", {})
	_section(_fights, "Účastníci (postavy)")
	var flow := HFlowContainer.new()
	var levels: Array = []
	for chid in chars:
		var ch: Dictionary = chars[chid]
		if not bool(ch.get("approved", false)) or bool(ch.get("dead", false)):
			continue
		var owned := str(ch.get("owner_user_id", "")) != ""
		if not _start_sel.has(chid):
			_start_sel[chid] = owned
		var cb := CheckBox.new()
		cb.text = "%s%s" % [str(ch.get("name", "")), "" if owned else " (volná)"]
		cb.button_pressed = bool(_start_sel[chid])
		cb.toggled.connect(func(v):
			_start_sel[chid] = v
			_refresh_fights())
		flow.add_child(cb)
		if bool(_start_sel[chid]):
			levels.append(int(ch.get("level", 1)))
	_fights.add_child(flow)
	_fights.add_child(UITheme.label("Volné (předpřipravené) postavy ovládá DM. Hráči si postavu vezmou v záložce Postavy.", 12, UISkin.TEXT_DIM))
	var reveal := CheckBox.new()
	reveal.text = "Skrytá monstra začínají skrytá"
	reveal.button_pressed = true
	_section(_fights, "Encountery")
	_fights.add_child(reveal)
	var encs: Dictionary = cs.campaign.get("encounters", {})
	for eid in encs:
		var en: Dictionary = encs[eid]
		var xps: Array = []
		var names: Array = []
		for m in en.get("monsters", []):
			var md := db.monster(str(m.get("monster_id", "")))
			xps.append(int(md.get("xp", 0)))
			names.append(str(m.get("name", md.get("name", ""))) + (" (skrytý)" if bool(m.get("hidden", false)) else ""))
		var diff := EncounterMath.difficulty(levels, xps)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(UITheme.label(str(en.get("name", eid)), 18))
		var col: Color = {"none": UISkin.TEXT_DIM, "low": UISkin.OK, "moderate": UISkin.ACCENT, "high": Color(1, 0.55, 0.3), "beyond": UISkin.DANGER}.get(diff["category"], UISkin.TEXT)
		v.add_child(UITheme.label("Obtížnost: %s (%d XP, rozpočet skupiny %s)" % [diff["label"], int(diff["xp"]), str(diff.get("budget", {}))], 13, col))
		var ml := UITheme.label(", ".join(names), 13, UISkin.TEXT_DIM)
		ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(ml)
		if str(en.get("notes", "")) != "":
			var nl := UITheme.label("Poznámky: " + str(en["notes"]), 13)
			nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(nl)
		var row := HBoxContainer.new()
		row.add_child(v)
		var start := UITheme.button("» Spustit souboj", func():
			var ids: Array = []
			for k in _start_sel:
				if bool(_start_sel[k]) and chars.has(k):
					ids.append(k)
			send.emit("dm.start_combat", {"encounter_id": eid, "character_ids": ids, "reveal_hidden": not reveal.button_pressed}))
		start.disabled = cs.in_combat()
		row.add_child(start)
		_fights.add_child(UITheme.panel(row, 10))


# --- Wiki ------------------------------------------------------------------------------------

func _refresh_wiki() -> void:
	UITheme.clear(_wiki)
	var wiki = cs.campaign.get("wiki", {})
	var items: Array = []
	if wiki is Dictionary:
		items = wiki.values()
	elif wiki is Array:
		items = wiki
	items.sort_custom(func(a, b): return str(a.get("title", "")) < str(b.get("title", "")))
	var list := VBoxContainer.new()
	list.custom_minimum_size = Vector2(230, 0)
	for w in items:
		var b := Button.new()
		b.text = ("(tajné) " if not bool(w.get("players_know", false)) else "") + str(w.get("title", w.get("id", "")))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func():
			_wiki_sel = str(w.get("id", ""))
			_refresh_wiki())
		list.add_child(b)
	if cs.is_dm():
		list.add_child(UITheme.button("+ Nový záznam", func():
			_wiki_sel = "__new"
			_refresh_wiki()))
	# Handouty (hráč: co dostal, DM: co poslal)
	var hs: Array = cs.campaign.get("handouts", {}).values()
	hs.sort_custom(func(a, b): return int(a.get("ts", 0)) > int(b.get("ts", 0)))
	if hs.size() > 0 or cs.is_dm():
		list.add_child(HSeparator.new())
		list.add_child(UITheme.label("HANDOUTY", 13, UISkin.ACCENT))
	for h in hs:
		var hb := Button.new()
		hb.text = (str(h.get("title", "")) if str(h.get("title", "")) != "" else "(bez názvu)") + \
			((" » " + cs.member_name(str(h["to"]))) if cs.is_dm() and str(h.get("to", "")) != "" else "")
		hb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		hb.pressed.connect(func(): HandoutView.show_handout(self, h))
		list.add_child(hb)
	if cs.is_dm():
		list.add_child(UITheme.button("Poslat handout…", func(): HandoutView.open_send_dialog(self, cs, func(t, p): send.emit(t, p))))
	_wiki.add_child(list)
	var detail := VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wiki.add_child(detail)
	var sel := {}
	for w in items:
		if str(w.get("id", "")) == _wiki_sel:
			sel = w
	if _wiki_sel == "__new":
		sel = {"id": "w_%d" % (Time.get_unix_time_from_system() as int), "kind": "note", "title": "", "body": "", "players_know": false}
	if sel.is_empty():
		detail.add_child(UITheme.label("Vyber záznam vlevo.", 14, UISkin.TEXT_DIM))
		return
	if not cs.is_dm():
		detail.add_child(UITheme.title(str(sel.get("title", "")), 22))
		var body := UITheme.label(str(sel.get("body", "")), 15)
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail.add_child(body)
		return
	var t := UITheme.line_edit("název")
	t.text = str(sel.get("title", ""))
	var body2 := TextEdit.new()
	body2.text = str(sel.get("body", ""))
	body2.custom_minimum_size = Vector2(0, 260)
	body2.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	var pk := CheckBox.new()
	pk.text = "Hráči tento záznam znají"
	pk.button_pressed = bool(sel.get("players_know", false))
	detail.add_child(t)
	detail.add_child(body2)
	detail.add_child(pk)
	detail.add_child(UITheme.button("Uložit", func():
		var o: Dictionary = sel.duplicate(true)
		o["title"] = t.text
		o["body"] = body2.text
		o["players_know"] = pk.button_pressed
		_wiki_sel = str(o["id"])
		send.emit("dm.save_wiki", {"obj": o})))


# --- Mapy -----------------------------------------------------------------------------------

func _refresh_maps() -> void:
	UITheme.clear(_maps)
	_maps.add_child(UITheme.title("Mapy", 22))
	var maps: Array = cs.campaign.get("maps", {}).values()
	maps.sort_custom(func(a, b): return str(a.get("name", "")) < str(b.get("name", "")))
	var cur := str(cs.explore.get("map_id", ""))
	if cur != "":
		var m0: Dictionary = cs.campaign.get("maps", {}).get(cur, {})
		_maps.add_child(UITheme.hbox([UITheme.label("Probíhá průzkum: " + str(m0.get("name", cur)), 16, UISkin.ACCENT),
			UITheme.button("» Na mapu", func(): to_combat.emit())]))
	if not cs.is_dm():
		if cur == "":
			_maps.add_child(UITheme.label("Až DM otevře mapu k průzkumu, objeví se tady.", 15, UISkin.TEXT_DIM))
		return
	for m in maps:
		var mid := str(m.get("id", ""))
		var row := HBoxContainer.new()
		var info := UITheme.vbox([UITheme.label(str(m.get("name", mid)), 17),
			UITheme.label("%d × %d polí, oblastí: %d" % [int(m.get("width", 0)), int(m.get("height", 0)), m.get("areas", []).size()], 13, UISkin.TEXT_DIM)], 2)
		row.add_child(UITheme.expand(info))
		if mid == cur:
			row.add_child(UITheme.button("Ukončit průzkum", func(): send.emit("dm.explore_end", {})))
		else:
			row.add_child(UITheme.button("Průzkum zde", func(): send.emit("dm.explore_start", {"map_id": mid}),
				"Otevře mapu hráčům: postavy hráčů se objeví na spawn bodech a mohou chodit"))
		row.add_child(UITheme.button("Upravit", func(): edit_map.emit(mid)))
		row.add_child(UITheme.button("Kopírovat JSON", func():
			DisplayServer.clipboard_set(JSON.stringify(m, "  "))
			_status("JSON mapy zkopírován do schránky."), "Export mapy (JSON do schránky)"))
		_maps.add_child(UITheme.panel(row, 8))
	var actions := HBoxContainer.new()
	actions.add_child(UITheme.button("+ Nová mapa", func(): edit_map.emit("")))
	actions.add_child(UITheme.button("Importovat JSON…", _dlg_import_map))
	_maps.add_child(actions)


func _status(t: String) -> void:
	var l := UITheme.label(t, 14, UISkin.OK)
	_maps.add_child(l)


func _dlg_import_map() -> void:
	var te := TextEdit.new()
	te.custom_minimum_size = Vector2(520, 300)
	te.placeholder_text = "Vlož JSON mapy (formát jako „Kopírovat JSON“)"
	_dialog("Importovat mapu", te, "Importovat", func():
		var parsed = JSON.parse_string(te.text)
		if not (parsed is Dictionary) or str(parsed.get("id", "")) == "":
			_status("Neplatný JSON mapy.")
			return
		send.emit("dm.save_map", {"map": parsed}))


# --- Členové --------------------------------------------------------------------------------

func _refresh_members() -> void:
	UITheme.clear(_members)
	_members.add_child(UITheme.title("Členové", 22))
	var mem: Dictionary = cs.campaign.get("members", {})
	for uid in mem:
		var m: Dictionary = mem[uid]
		_members.add_child(UITheme.label("%s – %s" % [str(m.get("name", uid)), "DM" if str(m.get("role", "")) == "dm" else "hráč"], 16))
	if not cs.is_dm():
		return
	_section(_members, "Pozvánky")
	var inv: Dictionary = cs.campaign.get("invites", {})
	for code in inv:
		if not bool(inv[code].get("active", false)):
			continue
		var row := HBoxContainer.new()
		var l := UITheme.label(code, 22, UISkin.ACCENT)
		row.add_child(l)
		row.add_child(UITheme.button("Kopírovat", func(): DisplayServer.clipboard_set(code)))
		row.add_child(UITheme.button("Zrušit", func(): send.emit("dm.revoke_invite", {"code": code})))
		_members.add_child(row)
	_members.add_child(UITheme.button("+ Nová pozvánka", func(): send.emit("dm.create_invite", {})))
	_members.add_child(UITheme.label("Hráč se připojí kódem v seznamu kampaní.", 13, UISkin.TEXT_DIM))
	_section(_members, "Nastavení kampaně")
	var st: Dictionary = cs.campaign.get("settings", {})
	for k in [["monster_rolls_public", "Hody monster jsou veřejné"], ["knockout_monsters", "Monstra na 0 HP jen omráčit"],
			["lock_player_movement", "Zamknout pohyb hráčů mimo souboj"], ["publish_dc_results", "Zveřejňovat DC záchran"]]:
		var cb := CheckBox.new()
		cb.text = k[1]
		cb.button_pressed = bool(st.get(k[0], false))
		cb.toggled.connect(func(v): send.emit("dm.set_setting", {"key": k[0], "value": v}))
		_members.add_child(cb)
