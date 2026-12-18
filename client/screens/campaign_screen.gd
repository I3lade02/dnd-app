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
signal edit_encounter(encounter_id: String)

var cs: ClientState
var db: ContentDB
var tabs: TabContainer
var log_panel: LogPanel
var _header: HBoxContainer
var _chars: VBoxContainer
var _fights: VBoxContainer
var _wiki: WikiView
var _members: VBoxContainer
var _maps: VBoxContainer
var _journal: JournalView
var _board: BoardView
var _schedule: ScheduleView
var _world: WorldView
var _homebrew: HomebrewView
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
	_wiki = WikiView.new()
	_wiki.cs = cs
	_wiki.db = db
	_wiki.send.connect(func(t, p): send.emit(t, p))
	wscroll.add_child(_wiki)
	_maps = _tab("Mapy")
	var jv := _tab("Deník")
	_journal = JournalView.new()
	_journal.cs = cs
	_journal.send.connect(func(t, p): send.emit(t, p))
	jv.add_child(_journal)
	_journal.open_wiki.connect(_open_wiki)
	var bv := _tab("Nástěnka")
	_board = BoardView.new()
	_board.cs = cs
	_board.send.connect(func(t, p): send.emit(t, p))
	bv.add_child(_board)
	var sv := _tab("Termíny")
	_schedule = ScheduleView.new()
	_schedule.cs = cs
	_schedule.send.connect(func(t, p): send.emit(t, p))
	sv.add_child(_schedule)
	_world = WorldView.new()
	_world.name = "Svět"
	_world.cs = cs
	_world.send.connect(func(t, p): send.emit(t, p))
	_world.open_wiki.connect(_open_wiki)
	var wm := MarginContainer.new()
	wm.name = "Svět"
	for side in ["left", "right", "top", "bottom"]:
		wm.add_theme_constant_override("margin_" + side, 8)
	wm.add_child(_world)
	tabs.add_child(wm)
	_homebrew = HomebrewView.new()
	_homebrew.cs = cs
	_homebrew.db = db
	_homebrew.send.connect(func(t, p): send.emit(t, p))
	var hm := MarginContainer.new()
	hm.name = "Homebrew"
	for side in ["left", "right", "top", "bottom"]:
		hm.add_theme_constant_override("margin_" + side, 8)
	hm.add_child(_homebrew)
	tabs.add_child(hm)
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
	_journal.refresh()
	_board.refresh()
	_schedule.refresh()
	_world.refresh()
	for i in tabs.get_tab_count():
		if tabs.get_tab_control(i).name == "Homebrew":
			tabs.set_tab_hidden(i, not cs.is_dm())
	if cs.is_dm():
		_homebrew.refresh()
	_refresh_members()


func _open_wiki(wiki_id: String) -> void:
	for i in tabs.get_tab_count():
		if tabs.get_tab_control(i).name == "Wiki":
			tabs.current_tab = i
	_wiki.select(wiki_id)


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
		r.add_child(UITheme.button("Udělit XP…", func(): _dlg_xp(others + mine, 0, [])))
		var last := _last_combat_end()
		if int(last.get("xp_total", 0)) > 0:
			var lb := UITheme.button("XP za poslední souboj (%d)…" % int(last["xp_total"]), func():
				_dlg_xp(others + mine, int(last["xp_total"]), last.get("participants", [])),
				"XP za poražená monstra rovným dílem mezi účastníky souboje (DM může upravit)")
			lb.add_theme_color_override("font_color", UISkin.ACCENT)
			r.add_child(lb)
		r.add_child(UITheme.button("Dát předmět…", func(): _dlg_item(others + mine)))
		_chars.add_child(r)


func _section(parent: Control, t: String) -> void:
	parent.add_child(UITheme.spacer(4))
	parent.add_child(UITheme.label(t.to_upper(), 13, UISkin.ACCENT))


func _char_card(ch: Dictionary, actions: Array, extra: String = "") -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var pv := PortraitView.make(CharacterBuilder.portrait_of(ch), 52, Color.from_string(str(ch.get("token_color", "#4a7fc0")),
		Color(0.3, 0.5, 0.8)), str(ch.get("name", "")))
	pv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(pv)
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
	var sf: Dictionary = ch.get("safety", {})
	if not sf.is_empty() and not bool(sf.get("safe", true)):
		info.add_child(UITheme.label("Mimo bezpečí%s" % ((": " + str(sf["where"])) if str(sf.get("where", "")) != "" else ""), 13, UISkin.DANGER))
	row.add_child(info)
	if cs.is_dm() and not sf.is_empty() and not bool(sf.get("safe", true)):
		var sb := UITheme.button("Vrátit do bezpečí", func(): send.emit("wm.safety", {"char_id": ch["id"], "safe": true}))
		sb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sb)
	for a in actions:
		var ab := UITheme.button(a[0], a[1])
		ab.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(ab)
	return UITheme.panel(row, 8)


func _dlg_reject(ch: Dictionary) -> void:
	var e := UITheme.line_edit("co upravit (uvidí hráč)")
	_dialog("Vrátit k úpravě", UITheme.vbox([UITheme.label("Postava %s" % str(ch.get("name", ""))), e]), "Odeslat", func():
		send.emit("dm.approve_character", {"char_id": ch["id"], "approved": false, "note": e.text}))


func _last_combat_end() -> Dictionary:
	for i in range(cs.log.size() - 1, -1, -1):
		var e: Dictionary = cs.log[i]
		if str(e.get("type", "")) == EventTypes.COMBAT_ENDED:
			return e.get("data", {})
		if str(e.get("type", "")) == Campaign.XP_AWARDED:
			return {}   # po souboji už DM XP rozdal
	return {}


func _dlg_xp(chars: Array, total: int, preselect: Array) -> void:
	# XP buď každé vybrané postavě stejně, nebo celkovou částku rovným dílem (XP za monstra po souboji).
	var sel := {}
	var flow := HFlowContainer.new()
	var share_l := UITheme.label("", 14, UISkin.ACCENT)
	var sp := SpinBox.new()
	sp.min_value = 0
	sp.max_value = 100000
	sp.step = 5
	sp.value = total if total > 0 else 100
	var split := CheckBox.new()
	split.text = "Rozdělit rovným dílem (částka = celkem)"
	split.button_pressed = total > 0
	var per := func() -> int:
		var n := 0
		for k in sel:
			if bool(sel[k]):
				n += 1
		if not split.button_pressed:
			return int(sp.value)
		return EncounterMath.xp_share(int(sp.value), n) if n > 0 else 0
	var upd := func():
		share_l.text = "Každá vybraná postava dostane %d XP." % per.call()
	for ch in chars:
		var chid := str(ch.get("id", ""))
		var cb := CheckBox.new()
		cb.text = str(ch.get("name", ""))
		sel[chid] = preselect.is_empty() or preselect.has(chid)
		cb.button_pressed = sel[chid]
		cb.toggled.connect(func(v):
			sel[chid] = v
			upd.call())
		flow.add_child(cb)
	sp.value_changed.connect(func(_v): upd.call())
	split.toggled.connect(func(_v): upd.call())
	upd.call()
	_dialog("Udělit XP", UITheme.vbox([UITheme.label("Komu:"), flow, UITheme.label("XP:"), sp, split, share_l]), "Udělit", func():
		var ids: Array = []
		for k in sel:
			if bool(sel[k]):
				ids.append(k)
		var amount: int = per.call()
		if ids.size() > 0 and amount > 0:
			send.emit("dm.award_xp", {"amount": amount, "char_ids": ids}))


func _dlg_item(chars: Array) -> void:
	var ob := OptionButton.new()
	for ch in chars:
		ob.add_item(str(ch.get("name", "")))
	var item := UITheme.line_edit("předmět (např. potion_of_healing nebo text)")
	var pick := OptionButton.new()
	pick.add_item("– vybrat z obsahu –")
	pick.set_item_metadata(0, "")
	for kind in [["weapons", "zbraň"], ["armor", "zbroj"], ["gear", "předmět"]]:
		for it in db.all(kind[0]):
			pick.add_item("%s (%s%s)" % [str(it.get("name", it["id"])), kind[1], ", homebrew" if bool(it.get("homebrew", false)) else ""])
			pick.set_item_metadata(pick.item_count - 1, str(it["id"]))
	pick.item_selected.connect(func(i):
		if str(pick.get_item_metadata(i)) != "":
			item.text = str(pick.get_item_metadata(i)))
	var qty := SpinBox.new()
	qty.min_value = 1
	qty.max_value = 99
	qty.value = 1
	var gold := SpinBox.new()
	gold.min_value = -10000
	gold.max_value = 10000
	gold.value = 0
	_dialog("Dát předmět", UITheme.vbox([UITheme.label("Komu:"), ob, UITheme.label("Předmět:"), pick, item, UITheme.label("Počet:"), qty,
		UITheme.label("Zlaťáky (GP):"), gold]), "Dát", func():
		if chars.is_empty():
			return
		send.emit("dm.give_item", {"char_id": chars[ob.selected]["id"], "item": item.text.strip_edges(), "qty": int(qty.value), "gold": int(gold.value)}))


func _confirm(text: String, on_ok: Callable) -> void:
	var l := UITheme.label(text, 15)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(380, 0)
	_dialog("Potvrzení", l, "Ano", on_ok)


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
	var erow := HBoxContainer.new()
	erow.add_child(reveal)
	erow.add_child(UITheme.button("+ Nový encounter", func(): edit_encounter.emit(""), "Encounter builder: monstra, rozmístění, obtížnost"))
	_fights.add_child(erow)
	var encs: Dictionary = cs.campaign.get("encounters", {})
	for eid in encs:
		var en: Dictionary = encs[eid]
		var xps: Array = []
		var names: Array = []
		for m in en.get("monsters", []):
			var md := db.monster(str(m.get("monster_id", "")))
			xps.append(int(md.get("xp", 0)))
			names.append(str(m.get("name", md.get("name", ""))) + (" (skrytý)" if bool(m.get("hidden", false)) else ""))
		var lv2: Array = levels.duplicate()
		var assumed := false
		if lv2.is_empty():
			# Nikdo nevybrán → obtížnost pro všechny schválené postavy (jinak by rozpočet byl 0).
			assumed = true
			for chid in chars:
				if bool(chars[chid].get("approved", false)) and not bool(chars[chid].get("dead", false)):
					lv2.append(CharacterBuilder.level_of(chars[chid]))
		var diff := EncounterMath.difficulty(lv2, xps)
		var bud: Dictionary = diff.get("budget", {})
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(UITheme.label(str(en.get("name", eid)), 18))
		var col: Color = {"none": UISkin.TEXT_DIM, "low": UISkin.OK, "moderate": UISkin.ACCENT, "high": Color(1, 0.55, 0.3), "beyond": UISkin.DANGER}.get(diff["category"], UISkin.TEXT)
		v.add_child(UITheme.label("Obtížnost: %s – %d XP (rozpočet %s: Low %d · Moderate %d · High %d)" % [diff["label"], int(diff["xp"]),
			"všech postav" if assumed else "vybraných", int(bud.get("low", 0)), int(bud.get("moderate", 0)), int(bud.get("high", 0))], 13, col))
		var ml := UITheme.label(", ".join(names), 13, UISkin.TEXT_DIM)
		ml.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(ml)
		if str(en.get("notes", "")) != "":
			var nl := UITheme.label("Poznámky: " + str(en["notes"]), 13)
			nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(nl)
		var row := HBoxContainer.new()
		row.add_child(v)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		var start := UITheme.button("» Spustit souboj", func():
			var ids: Array = []
			for k in _start_sel:
				if bool(_start_sel[k]) and chars.has(k):
					ids.append(k)
			send.emit("dm.start_combat", {"encounter_id": eid, "character_ids": ids, "reveal_hidden": not reveal.button_pressed}))
		start.disabled = cs.in_combat()
		row.add_child(start)
		row.add_child(UITheme.button("Upravit", func(): edit_encounter.emit(eid)))
		row.add_child(UITheme.button("Smazat", func(): _confirm("Smazat encounter %s?" % str(en.get("name", eid)), func():
			send.emit("dm.delete_encounter", {"encounter_id": eid}))))
		for bc in row.get_children():
			if bc is Button:
				bc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_fights.add_child(UITheme.panel(row, 10))


# --- Wiki ------------------------------------------------------------------------------------

func _refresh_wiki() -> void:
	_wiki.refresh()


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
			["lock_player_movement", "Zamknout pohyb hráčů mimo souboj"], ["publish_dc_results", tr("Ukázat hráči úspěch při žádosti o hod")]]:
		var cb := CheckBox.new()
		cb.text = k[1]
		cb.button_pressed = bool(st.get(k[0], false))
		cb.toggled.connect(func(v): send.emit("dm.set_setting", {"key": k[0], "value": v}))
		_members.add_child(cb)
