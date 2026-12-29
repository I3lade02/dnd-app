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
signal new_adventure

var cs: ClientState
var db: ContentDB
var tabs: TabContainer
var log_panel: LogPanel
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
var _advs: AdventureView
var _start_sel: Dictionary = {}     # char_id -> bool (výběr postav do souboje)
var _pending_log: Array = []
# Postranní navigace: skupiny sekcí (popisek, [[text tlačítka, jméno záložky]])
const NAV := [
	["Hra", [["Postavy", "Postavy"], ["Výpravy", "Výpravy"], ["Souboje", "Souboje"], ["Mapy", "Mapy"]]],
	["Příběh", [["Svět", "Svět"], ["Wiki", "Wiki"], ["Deník", "Deník"]]],
	["Mezi sezeními", [["Nástěnka", "Nástěnka"], ["Termíny", "Termíny"]]],
	["Kampaň", [["Homebrew", "Homebrew"], ["Členové a nastavení", "Členové"]]],
]
const COMPACT_WIDTH := 1000.0
static var log_open := true          # panel hodů a chatu (pamatuje se mezi obrazovkami)
var _side: PanelContainer
var _side_top: VBoxContainer
var _side_bottom: VBoxContainer
var _side_key := ""
var _nav_buttons: Dictionary = {}    # jméno záložky -> Button
var _log_box: PanelContainer
var _compact_bar: PanelContainer
var _compact_pick: OptionButton
var _compact_log := false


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
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	# Úzké okno (telefon): místo postranní lišty horní lišta s výběrem sekce
	_compact_bar = PanelContainer.new()
	_compact_bar.theme_type_variation = "Bar"
	_compact_bar.visible = false
	root.add_child(_compact_bar)
	var mid := HBoxContainer.new()
	mid.add_theme_constant_override("separation", 0)
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(mid)
	# Postranní lišta: kampaň, probíhající hra, navigace, osobní nastavení
	_side = PanelContainer.new()
	_side.theme_type_variation = "Sidebar"
	_side.custom_minimum_size = Vector2(252, 0)
	mid.add_child(_side)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 2)
	_side.add_child(sv)
	_side_top = VBoxContainer.new()
	_side_top.add_theme_constant_override("separation", 10)
	sv.add_child(_side_top)
	var group := ButtonGroup.new()
	for g in NAV:
		var gl := UITheme.label(str(g[0]), UITheme.SIZE_CAPTION, UISkin.TEXT_DIM)
		gl.name = "nav_group_%s" % NpcGen.slug(str(g[0]))
		sv.add_child(UITheme.spacer(14))
		sv.add_child(UITheme.margin(gl, 14, 2))
		for item in g[1]:
			var b := UITheme.button(str(item[0]))
			b.theme_type_variation = "Nav"
			b.toggle_mode = true
			b.button_group = group
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			var tab_name: String = item[1]
			b.pressed.connect(func(): open_tab(tab_name))
			sv.add_child(b)
			_nav_buttons[tab_name] = b
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sv.add_child(fill)
	_side_bottom = VBoxContainer.new()
	_side_bottom.add_theme_constant_override("separation", 6)
	sv.add_child(_side_bottom)
	# Obsah sekcí (záložky bez lišty – přepíná je navigace)
	tabs = TabContainer.new()
	tabs.tabs_visible = false
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.tab_changed.connect(_on_tab_changed)
	mid.add_child(tabs)
	_chars = _tab("Postavy")
	_advs = AdventureView.new()
	_advs.cs = cs
	_advs.db = db
	_advs.send.connect(func(t, p): send.emit(t, p))
	_advs.new_adventure.connect(func(): new_adventure.emit())
	_advs.edit_map.connect(func(mid): edit_map.emit(mid))
	_advs.open_fights.connect(func(): open_tab("Souboje"))
	_advs.confirm.connect(_confirm)
	_tab("Výpravy").add_child(_advs)
	_fights = _tab("Souboje")
	var wscroll := _tab("Wiki", 1180)
	_wiki = WikiView.new()
	_wiki.cs = cs
	_wiki.db = db
	_wiki.send.connect(func(t, p): send.emit(t, p))
	wscroll.add_child(UITheme.page_header("Wiki", "Lidé, místa a tajemství kampaně. Hráči vidí jen to, co jim DM odkryje."))
	wscroll.add_child(_wiki)
	_maps = _tab("Mapy")
	var jv := _tab("Deník")
	_journal = JournalView.new()
	_journal.cs = cs
	_journal.send.connect(func(t, p): send.emit(t, p))
	jv.add_child(UITheme.page_header("Deník", "Co se na výpravách stalo a co družina ví."))
	jv.add_child(_journal)
	_journal.open_wiki.connect(_open_wiki)
	var bv := _tab("Nástěnka")
	_board = BoardView.new()
	_board.cs = cs
	_board.send.connect(func(t, p): send.emit(t, p))
	bv.add_child(UITheme.page_header("Nástěnka", "Pověsti, návrhy příštích výprav a činnosti mezi sezeními."))
	bv.add_child(_board)
	var sched := _tab("Termíny")
	_schedule = ScheduleView.new()
	_schedule.cs = cs
	_schedule.send.connect(func(t, p): send.emit(t, p))
	sched.add_child(UITheme.page_header("Termíny", "Kdy se sejdeme: každý označí dny, kdy může."))
	sched.add_child(_schedule)
	_world = WorldView.new()
	_world.name = "Svět"
	_world.cs = cs
	_world.send.connect(func(t, p): send.emit(t, p))
	_world.open_wiki.connect(_open_wiki)
	var wm := UITheme.margin(_world, 28, 20)
	wm.name = "Svět"
	tabs.add_child(wm)
	_homebrew = HomebrewView.new()
	_homebrew.cs = cs
	_homebrew.db = db
	_homebrew.send.connect(func(t, p): send.emit(t, p))
	var hm := UITheme.margin(_homebrew, 28, 20)
	hm.name = "Homebrew"
	tabs.add_child(hm)
	_members = _tab("Členové")
	# Hody a chat (zasouvací panel vpravo)
	log_panel = LogPanel.new()
	log_panel.cs = cs
	log_panel.chat_send.connect(func(t): send.emit(Protocol.CHAT_SEND, {"text": t}))
	_log_box = PanelContainer.new()
	_log_box.theme_type_variation = "Drawer"
	_log_box.custom_minimum_size = Vector2(340, 0)
	_log_box.add_child(log_panel)
	mid.add_child(_log_box)
	resized.connect(_layout)
	_on_tab_changed(0)
	_layout.call_deferred()


func open_tab(tab_name: String) -> void:
	for i in tabs.get_tab_count():
		if tabs.get_tab_control(i).name == tab_name:
			tabs.current_tab = i
			return


func _on_tab_changed(i: int) -> void:
	var cur := str(tabs.get_tab_control(i).name) if i >= 0 and i < tabs.get_tab_count() else ""
	for k in _nav_buttons:
		(_nav_buttons[k] as Button).set_pressed_no_signal(k == cur)
	if _compact_pick != null:
		for j in _compact_pick.item_count:
			if str(_compact_pick.get_item_metadata(j)) == cur:
				_compact_pick.select(j)


func _layout() -> void:
	# Široké okno: lišta | obsah | hody a chat. Úzké: horní lišta, obsah nebo hody a chat přes celou šířku.
	var compact := size.x < COMPACT_WIDTH
	_side.visible = not compact
	_compact_bar.visible = compact
	if compact:
		tabs.visible = not _compact_log
		_log_box.visible = _compact_log
		_log_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _compact_log else Control.SIZE_FILL
	else:
		tabs.visible = true
		_log_box.visible = log_open
		_log_box.size_flags_horizontal = Control.SIZE_FILL


func _toggle_log(v: bool) -> void:
	if size.x < COMPACT_WIDTH:
		_compact_log = v
	else:
		log_open = v
	_layout()


func _tab(title: String, max_w: float = 980.0) -> VBoxContainer:
	# Stránka sekce: posuvná, s okraji a omezenou šířkou řádku.
	var sc := ScrollContainer.new()
	sc.name = title
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 12)
	var m := UITheme.margin(MaxWidth.wrap(v, max_w), 36, 28)
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(m)
	tabs.add_child(sc)
	return v


func _flush_log() -> void:
	if _pending_log.size() > 0:
		log_panel.add_events(_pending_log)
		_pending_log = []


func refresh() -> void:
	_flush_log()
	if cs.campaign.is_empty() or _side_top == null:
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
		if ["Homebrew", "Výpravy"].has(str(tabs.get_tab_control(i).name)):
			tabs.set_tab_hidden(i, not cs.is_dm())
	if cs.is_dm():
		_homebrew.refresh()
		_advs.refresh()
	_refresh_members()


func _open_wiki(wiki_id: String) -> void:
	for i in tabs.get_tab_count():
		if tabs.get_tab_control(i).name == "Wiki":
			tabs.current_tab = i
	_wiki.select(wiki_id)


func _refresh_header() -> void:
	# Postranní lišta (a kompaktní horní lišta) – přestaví se jen při změně toho, co ukazuje.
	var prefs: Dictionary = cs.you.get("prefs", {})
	var key := str([cs.campaign.get("name", ""), cs.is_dm(), cs.in_combat(), cs.combat.get("round", 0), cs.exploring(),
		cs.explore.get("map_id", ""), prefs.get("physical", false), prefs.get("oa_pref", "ask"), log_open, _compact_log])
	if key == _side_key:
		return
	_side_key = key
	UITheme.clear(_side_top)
	var back_b := UITheme.ghost("‹ Všechny kampaně", func(): back.emit())
	back_b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_side_top.add_child(back_b)
	var nm := UITheme.title(str(cs.campaign.get("name", "")), UITheme.SIZE_H2)
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_side_top.add_child(UITheme.margin(nm, 10, 0))
	_side_top.add_child(UITheme.margin(UITheme.badge("Vedeš jako DM" if cs.is_dm() else "Hraješ", UISkin.ACCENT if cs.is_dm() else UISkin.ACCENT2), 10, 0))
	var live := _live_box()
	if live != null:
		_side_top.add_child(UITheme.spacer(4))
		_side_top.add_child(live)
	for k in ["Homebrew", "Výpravy"]:
		_nav_buttons[k].visible = cs.is_dm()
	# Osobní nastavení hráče
	UITheme.clear(_side_bottom)
	_side_bottom.add_child(HSeparator.new())
	var phys := CheckButton.new()
	phys.text = "Fyzické kostky"
	phys.tooltip_text = "Házíš vlastními kostkami a výsledek zadáš do aplikace."
	phys.button_pressed = bool(prefs.get("physical", false))
	phys.toggled.connect(func(v): set_prefs.emit({"physical": v}))
	_side_bottom.add_child(phys)
	_side_bottom.add_child(UITheme.margin(UITheme.label("Příležitostné útoky", UITheme.SIZE_CAPTION, UISkin.TEXT_DIM), 4, 0))
	var oa := OptionButton.new()
	oa.tooltip_text = "Když nepřítel opouští tvůj dosah: zeptat se, zaútočit vždy, nebo nikdy"
	for it in [["ask", "Zeptat se"], ["always", "Útočit vždy"], ["never", "Nikdy"]]:
		oa.add_item(it[1])
		oa.set_item_metadata(oa.item_count - 1, it[0])
		if str(prefs.get("oa_pref", "ask")) == it[0]:
			oa.select(oa.item_count - 1)
	oa.item_selected.connect(func(i): set_prefs.emit({"oa_pref": oa.get_item_metadata(i)}))
	_side_bottom.add_child(oa)
	_side_bottom.add_child(UITheme.spacer(4))
	var lg := UITheme.chip("Hody a chat", log_open, func(v):
		_toggle_log(v)
		_refresh_header(), "Zobrazit nebo skrýt panel s hody a chatem")
	_side_bottom.add_child(lg)
	# Kompaktní lišta
	UITheme.clear(_compact_bar)
	var cb := HBoxContainer.new()
	cb.add_child(UITheme.ghost("‹ Kampaně", func(): back.emit()))
	_compact_pick = OptionButton.new()
	_compact_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for g in NAV:
		for item in g[1]:
			if ["Homebrew", "Výpravy"].has(str(item[1])) and not cs.is_dm():
				continue
			_compact_pick.add_item(str(item[0]))
			_compact_pick.set_item_metadata(_compact_pick.item_count - 1, item[1])
	_compact_pick.item_selected.connect(func(i):
		_compact_log = false
		_layout()
		open_tab(str(_compact_pick.get_item_metadata(i))))
	cb.add_child(_compact_pick)
	if cs.in_combat() or cs.exploring():
		cb.add_child(UITheme.primary("Do souboje" if cs.in_combat() else "Na mapu", func(): to_combat.emit()))
	cb.add_child(UITheme.chip("Chat", _compact_log, func(v):
		_toggle_log(v)
		_refresh_header()))
	_compact_bar.add_child(cb)
	_on_tab_changed(tabs.current_tab)


func _live_box() -> Control:
	# Probíhající souboj nebo průzkum: nejdůležitější akce celé kampaně, proto nahoře v liště.
	if not (cs.in_combat() or cs.exploring()):
		return null
	var p := PanelContainer.new()
	p.theme_type_variation = "Live"
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	if cs.in_combat():
		v.add_child(UITheme.title("Probíhá souboj", UITheme.SIZE_BODY))
		v.add_child(UITheme.label("Kolo %d" % int(cs.combat.get("round", 1)), UITheme.SIZE_SMALL, UISkin.TEXT_DIM))
		v.add_child(UITheme.primary("Vrátit se do souboje", func(): to_combat.emit()))
	else:
		var m0: Dictionary = cs.campaign.get("maps", {}).get(str(cs.explore.get("map_id", "")), {})
		v.add_child(UITheme.title("Probíhá průzkum", UITheme.SIZE_BODY))
		v.add_child(UITheme.label(str(m0.get("name", "")), UITheme.SIZE_SMALL, UISkin.TEXT_DIM))
		v.add_child(UITheme.primary("Vrátit se na mapu", func(): to_combat.emit()))
	p.add_child(v)
	return p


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
	var note := "Schvaluj nové postavy, rozdávej odměny a vyhlašuj odpočinek." if cs.is_dm() \
		else "Vezmi si připravenou postavu, nebo si vytvoř vlastní – DM ji schválí."
	_chars.add_child(UITheme.page_header("Postavy", note, [UITheme.primary("Nová postava", func(): new_character.emit())]))
	if not cs.is_dm():
		_section(_chars, "Moje postava")
		if mine.is_empty():
			_chars.add_child(UITheme.empty_state("Zatím nemáš postavu. Vyber si některou z připravených níže, nebo si vytvoř vlastní.",
				"Vytvořit postavu", func(): new_character.emit()))
		_chars.add_child(_card_grid(mine.map(func(ch): return _char_card(ch, [["Karta", func(): show_sheet.emit(ch["id"])],
			["Pustit", func(): send.emit(Protocol.CHAR_RELEASE, {"char_id": ch["id"]})]]))))
		var my_pending := pending.filter(func(c): return str(c.get("owner_user_id", "")) == cs.user_id())
		if my_pending.size() > 0:
			_section(_chars, "Čeká na schválení", "DM si postavu prohlédne a schválí, nebo ji vrátí s poznámkou.")
			_chars.add_child(_card_grid(my_pending.map(func(ch):
				var rn := str(ch.get("review_note", ""))
				return _char_card(ch, [["Karta", func(): show_sheet.emit(ch["id"])]], ("Poznámka DM: " + rn) if rn != "" else ""))))
	else:
		if pending.size() > 0:
			_section(_chars, "Ke schválení", "Nové postavy od hráčů. Schval je, nebo je vrať s poznámkou, co upravit.")
			_chars.add_child(_card_grid(pending.map(func(ch): return _char_card(ch, [["Karta", func(): show_sheet.emit(ch["id"])],
				["Schválit", func(): send.emit("dm.approve_character", {"char_id": ch["id"], "approved": true})],
				["Vrátit", func(): _dlg_reject(ch)]], "Hráč: %s" % cs.member_name(str(ch.get("owner_user_id", "")))))))
		_section(_chars, "Postavy hráčů")
		if (others + mine).is_empty():
			_chars.add_child(UITheme.para("Zatím si žádný hráč postavu nevzal. Pozvi hráče v sekci Členové a nastavení."))
		_chars.add_child(_card_grid((others + mine).map(func(ch): return _char_card(ch, [["Karta", func(): show_sheet.emit(ch["id"])],
			["Uvolnit", func(): send.emit(Protocol.CHAR_RELEASE, {"char_id": ch["id"]})]],
			"Hráč: %s" % cs.member_name(str(ch.get("owner_user_id", "")))))))
	if premade.size() > 0:
		_section(_chars, "Připravené postavy", "Volné postavy, které si může vzít kterýkoli hráč." if not cs.is_dm()
			else "Volné postavy. Dokud si je nikdo nevezme, ovládáš je v souboji ty.")
		_chars.add_child(_card_grid(premade.map(func(ch):
			var acts: Array = [["Karta", func(): show_sheet.emit(ch["id"])]]
			if not cs.is_dm():
				acts.append(["Vzít si", func(): send.emit(Protocol.CHAR_CLAIM, {"char_id": ch["id"]})])
			return _char_card(ch, acts))))
	if not cs.is_dm() and others.size() > 0:
		_section(_chars, "Ostatní ve skupině")
		_chars.add_child(_card_grid(others.map(func(ch): return _char_card(ch, [], "Hráč: %s" % cs.member_name(str(ch.get("owner_user_id", "")))))))
	if cs.is_dm():
		_section(_chars, "Odpočinek a odměny", "Platí pro postavy hráčů.")
		var ids: Array = []
		for ch in others + mine:
			ids.append(ch["id"])
		var r := HFlowContainer.new()
		var last := _last_combat_end()
		if int(last.get("xp_total", 0)) > 0:
			r.add_child(UITheme.primary("Rozdělit XP za souboj (%d)…" % int(last["xp_total"]), func():
				_dlg_xp(others + mine, int(last["xp_total"]), last.get("participants", [])),
				"XP za poražená monstra rovným dílem mezi účastníky souboje (můžeš upravit)"))
		r.add_child(UITheme.button("Krátký odpočinek", func(): send.emit("dm.short_rest", {"char_ids": ids}), "Postavy utratí kostky životů dle potřeby a obnoví zdroje"))
		r.add_child(UITheme.button("Dlouhý odpočinek", func(): send.emit("dm.long_rest", {"char_ids": ids})))
		r.add_child(UITheme.button("Žádost o hod…", func(): RollRequest.open_dm_dialog(self, cs, func(t, p): send.emit(t, p)),
			"Hráč hodí na dovednost / záchranu proti skrytému DC"))
		r.add_child(UITheme.button("Udělit XP…", func(): _dlg_xp(others + mine, 0, [])))
		r.add_child(UITheme.button("Dát předmět…", func(): _dlg_item(others + mine)))
		_chars.add_child(r)


func _card_grid(cards: Array) -> Control:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 14)
	f.add_theme_constant_override("v_separation", 14)
	for c in cards:
		f.add_child(c)
	return f


func _section(parent: Control, t: String, note: String = "") -> void:
	parent.add_child(UITheme.section_title(t, note))


func _char_card(ch: Dictionary, actions: Array, extra: String = "") -> Control:
	# Karta postavy: velký portrét (kliknutím karta postavy), jméno, druh a povolání, životy, akce.
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(212, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)
	var pv := PortraitView.make_card(CharacterBuilder.portrait_of(ch), 188, 210, str(ch.get("name", "")))
	pv.dim = bool(ch.get("dead", false))
	pv.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	pv.tooltip_text = "Otevřít kartu postavy"
	pv.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			show_sheet.emit(ch["id"]))
	v.add_child(pv)
	var name_row := HBoxContainer.new()
	var sw := ColorRect.new()
	sw.color = Color.from_string(str(ch.get("token_color", "#4a7fc0")), UISkin.ACCENT2)
	sw.custom_minimum_size = Vector2(4, 0)
	name_row.add_child(sw)
	var nl := UITheme.title(str(ch.get("name", "")) + (" †" if bool(ch.get("dead", false)) else ""), UITheme.SIZE_H3)
	nl.clip_text = true
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(nl)
	v.add_child(name_row)
	v.add_child(UITheme.label(_char_line(ch), UITheme.SIZE_SMALL, UISkin.TEXT_DIM))
	var hp = ch.get("hp", {})
	if hp is Dictionary and hp.has("max"):
		v.add_child(_hp_bar(int(hp.get("current", 0)), int(hp.get("max", 0)), int(ch.get("xp", 0)) if ch.has("xp") else -1))
	if str(ch.get("description", "")) != "":
		var d := UITheme.para(str(ch["description"]), UITheme.SIZE_SMALL, UISkin.TEXT)
		d.max_lines_visible = 3
		d.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		d.custom_minimum_size = Vector2(188, 66)
		v.add_child(d)
	if extra != "":
		v.add_child(UITheme.para(extra, UITheme.SIZE_SMALL, UISkin.ACCENT2))
	var sf: Dictionary = ch.get("safety", {})
	if not sf.is_empty() and not bool(sf.get("safe", true)):
		v.add_child(UITheme.para("Mimo bezpečí%s" % ((": " + str(sf["where"])) if str(sf.get("where", "")) != "" else ""), UITheme.SIZE_SMALL, UISkin.DANGER))
		if cs.is_dm():
			v.add_child(UITheme.button("Vrátit do bezpečí", func(): send.emit("wm.safety", {"char_id": ch["id"], "safe": true})))
	if actions.size() > 0:
		var fl := HFlowContainer.new()
		fl.add_theme_constant_override("h_separation", 6)
		for a in actions:
			var t := str(a[0])
			var ab: Button
			if t in ["Vzít si", "Schválit"]:
				ab = UITheme.primary(t, a[1])
			elif t in ["Pustit", "Uvolnit", "Vrátit"]:
				ab = UITheme.ghost(t, a[1])
			else:
				ab = UITheme.button(t, a[1])
			fl.add_child(ab)
		v.add_child(UITheme.spacer(2))
		v.add_child(fl)
	return card


func _hp_bar(cur: int, mx: int, xp: int) -> Control:
	# Životy jako tenký pruh s číslem (barva podle zdraví), vedle XP.
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3)
	var row := HBoxContainer.new()
	row.add_child(UITheme.expand(UITheme.label("HP %d / %d" % [cur, mx], UITheme.SIZE_SMALL)))
	if xp >= 0:
		row.add_child(UITheme.label("XP %d" % xp, UITheme.SIZE_SMALL, UISkin.TEXT_DIM))
	v.add_child(row)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 5)
	bar.max_value = maxi(1, mx)
	bar.value = clampi(cur, 0, maxi(1, mx))
	var frac := float(cur) / maxf(1.0, float(mx))
	var col: Color = UISkin.HP_STATUS_COLORS["unhurt"] if frac >= 0.999 else (UISkin.HP_STATUS_COLORS["hurt"] if frac > 0.5 else UISkin.HP_STATUS_COLORS["bloodied"])
	var fill := StyleBoxFlat.new()
	fill.bg_color = col
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill", fill)
	v.add_child(bar)
	return v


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
			var rar := str(Items.RARITY.get(str(it.get("rarity", "")), ""))
			pick.add_item("%s (%s%s%s)" % [str(it.get("name", it["id"])), rar + " " if rar != "" else "", kind[1], ", homebrew" if bool(it.get("homebrew", false)) else ""])
			pick.set_item_metadata(pick.item_count - 1, str(it["id"]))
	for sp in db.all("spells"):
		if Items.scroll_ok(sp) and int(sp["level"]) <= 3:
			pick.add_item("Svitek: %s (%d. kruh)" % [str(sp["name"]), int(sp["level"])])
			pick.set_item_metadata(pick.item_count - 1, "scroll:" + str(sp["id"]))
	# Kouzelná úprava zbraně nebo zbroje („+1“, Flame Tongue, mithral…) podle vybraného základu.
	var magic := OptionButton.new()
	var tip := UITheme.label("", 13, UISkin.TEXT_DIM)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size = Vector2(380, 0)
	var fill := func():
		var base_id := str(pick.get_item_metadata(pick.selected))
		magic.clear()
		magic.add_item("obyčejný")
		magic.set_item_metadata(0, "")
		for pair in [["weapons", Items.WEAPON_MODS], ["armor", Items.ARMOR_MODS]]:
			var b := db.get_def(pair[0], base_id)
			for k in pair[1]:
				if not b.is_empty() and Items.variant_fits(b, k, pair[0]):
					magic.add_item(str(pair[1][k]["name"]) % str(b.get("name", base_id)))
					magic.set_item_metadata(magic.item_count - 1, "+" + str(k))
		magic.disabled = magic.item_count <= 1
	var apply := func():
		var id0 := str(pick.get_item_metadata(pick.selected))
		if id0 != "":
			item.text = id0 + (str(magic.get_item_metadata(magic.selected)) if magic.selected >= 0 else "")
			tip.text = Items.describe(db, item.text)
	fill.call()
	pick.item_selected.connect(func(_i):
		fill.call()
		apply.call())
	magic.item_selected.connect(func(_i): apply.call())
	var qty := SpinBox.new()
	qty.min_value = 1
	qty.max_value = 99
	qty.value = 1
	var gold := SpinBox.new()
	gold.min_value = -10000
	gold.max_value = 10000
	gold.value = 0
	_dialog("Dát předmět", UITheme.vbox([UITheme.label("Komu:"), ob, UITheme.label("Předmět:"), pick, magic, item, tip, UITheme.label("Počet:"), qty,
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
	var dm := cs.is_dm()
	_fights.add_child(UITheme.page_header("Souboje", "Vyber, kdo bojuje, a spusť připravený encounter." if dm
		else "Souboj spouští DM. Až začne, otevře se ti sám.", [UITheme.button("Nový encounter", func(): edit_encounter.emit(""),
		"Monstra, rozmístění na mapě a obtížnost")] if dm else []))
	if cs.in_combat():
		var lp := PanelContainer.new()
		lp.theme_type_variation = "Live"
		lp.add_child(UITheme.hbox([UITheme.expand(UITheme.vbox([UITheme.title("Probíhá souboj", UITheme.SIZE_H3),
			UITheme.label("Kolo %d" % int(cs.combat.get("round", 1)), UITheme.SIZE_SMALL, UISkin.TEXT_DIM)], 2)),
			UITheme.primary("Vrátit se do souboje", func(): to_combat.emit())]))
		_fights.add_child(lp)
	if not dm:
		if not cs.in_combat():
			_fights.add_child(UITheme.empty_state("Teď neprobíhá žádný souboj. Mezitím si vyber postavu v sekci Postavy."))
		return
	# Výběr postav do souboje
	var chars: Dictionary = cs.campaign.get("characters", {})
	_section(_fights, "Kdo bojuje", "Volné (připravené) postavy v souboji ovládáš ty.")
	var flow := HFlowContainer.new()
	var levels: Array = []
	for chid in chars:
		var ch: Dictionary = chars[chid]
		if not bool(ch.get("approved", false)) or bool(ch.get("dead", false)):
			continue
		var owned := str(ch.get("owner_user_id", "")) != ""
		if not _start_sel.has(chid):
			_start_sel[chid] = owned
		flow.add_child(UITheme.chip("%s%s" % [str(ch.get("name", "")), "" if owned else " (volná)"], bool(_start_sel[chid]), func(v):
			_start_sel[chid] = v
			_refresh_fights.call_deferred()))
		if bool(_start_sel[chid]):
			levels.append(int(ch.get("level", 1)))
	_fights.add_child(flow)
	var reveal := CheckBox.new()
	reveal.text = "Skrytá monstra začínají skrytá"
	reveal.button_pressed = true
	_section(_fights, "Připravené encountery")
	_fights.add_child(reveal)
	var encs: Dictionary = cs.campaign.get("encounters", {})
	if encs.is_empty():
		_fights.add_child(UITheme.empty_state("Zatím tu není žádný encounter. Poskládej monstra, rozmísti je na mapě a uvidíš obtížnost.",
			"Nový encounter", func(): edit_encounter.emit("")))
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
		v.add_theme_constant_override("separation", 4)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.custom_minimum_size = Vector2(280, 0)
		var col: Color = {"none": UISkin.TEXT_DIM, "low": UISkin.OK, "moderate": UISkin.ACCENT, "high": Color(1, 0.55, 0.3), "beyond": UISkin.DANGER}.get(diff["category"], UISkin.TEXT)
		var badge := UITheme.badge("%s, %d XP" % [diff["label"], int(diff["xp"])], col)
		badge.tooltip_text = "Rozpočet %s: Low %d, Moderate %d, High %d" % ["všech postav" if assumed else "vybraných postav",
			int(bud.get("low", 0)), int(bud.get("moderate", 0)), int(bud.get("high", 0))]
		badge.mouse_filter = Control.MOUSE_FILTER_STOP
		v.add_child(UITheme.hbox([UITheme.title(str(en.get("name", eid)), UITheme.SIZE_H3), badge], 10))
		v.add_child(UITheme.para(", ".join(names), UITheme.SIZE_SMALL))
		if str(en.get("notes", "")) != "":
			v.add_child(UITheme.para(str(en["notes"]), UITheme.SIZE_SMALL, UISkin.TEXT))
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 8)
		row.add_theme_constant_override("v_separation", 10)
		row.add_child(v)
		var start := UITheme.primary("Spustit souboj", func():
			var ids: Array = []
			for k in _start_sel:
				if bool(_start_sel[k]) and chars.has(k):
					ids.append(k)
			send.emit("dm.start_combat", {"encounter_id": eid, "character_ids": ids, "reveal_hidden": not reveal.button_pressed}))
		start.disabled = cs.in_combat()
		if cs.in_combat():
			start.tooltip_text = "Nejdřív ukonči probíhající souboj."
		row.add_child(UITheme.ghost("Smazat", func(): _confirm("Smazat encounter %s?" % str(en.get("name", eid)), func():
			send.emit("dm.delete_encounter", {"encounter_id": eid}))))
		row.add_child(UITheme.button("Upravit", func(): edit_encounter.emit(eid)))
		row.add_child(start)
		for bc in row.get_children():
			if bc is Button:
				bc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var rp := PanelContainer.new()
		rp.theme_type_variation = "Row"
		rp.add_child(row)
		_fights.add_child(rp)


# --- Wiki ------------------------------------------------------------------------------------

func _refresh_wiki() -> void:
	_wiki.refresh()


# --- Mapy -----------------------------------------------------------------------------------

func _refresh_maps() -> void:
	UITheme.clear(_maps)
	var dm := cs.is_dm()
	_maps.add_child(UITheme.page_header("Mapy", "Prostředí pro průzkum a souboje. Průzkum otevře mapu hráčům." if dm
		else "Až DM otevře mapu k průzkumu, objeví se tady.", [UITheme.ghost("Importovat JSON…", _dlg_import_map),
		UITheme.primary("Nová mapa", func(): edit_map.emit(""))] if dm else []))
	var maps: Array = cs.campaign.get("maps", {}).values()
	maps.sort_custom(func(a, b): return str(a.get("name", "")) < str(b.get("name", "")))
	var cur := str(cs.explore.get("map_id", ""))
	if cur != "":
		var m0: Dictionary = cs.campaign.get("maps", {}).get(cur, {})
		var lp := PanelContainer.new()
		lp.theme_type_variation = "Live"
		lp.add_child(UITheme.hbox([UITheme.expand(UITheme.vbox([UITheme.title("Probíhá průzkum", UITheme.SIZE_H3),
			UITheme.label(str(m0.get("name", cur)), UITheme.SIZE_SMALL, UISkin.TEXT_DIM)], 2)),
			UITheme.primary("Vrátit se na mapu", func(): to_combat.emit())]))
		_maps.add_child(lp)
	if not dm:
		if cur == "":
			_maps.add_child(UITheme.empty_state("Teď se nic neprozkoumává."))
		return
	if maps.is_empty():
		_maps.add_child(UITheme.empty_state("Kampaň zatím nemá žádnou mapu. Nahraj obrázek nebo Universal VTT, případně začni s prázdnou mapou.",
			"Nová mapa", func(): edit_map.emit("")))
	for m in maps:
		var mid := str(m.get("id", ""))
		var row := HFlowContainer.new()
		row.add_theme_constant_override("h_separation", 8)
		row.add_theme_constant_override("v_separation", 10)
		var info := UITheme.vbox([UITheme.title(str(m.get("name", mid)), UITheme.SIZE_H3),
			UITheme.label("%s, oblastí: %d%s" % [MapData.size_text(MapData.normalize(m)), m.get("areas", []).size(),
				"" if not (m.get("background") is Dictionary) else ", s obrázkem"],
			UITheme.SIZE_SMALL, UISkin.TEXT_DIM)], 2)
		info.custom_minimum_size = Vector2(240, 0)
		row.add_child(UITheme.expand(info))
		row.add_child(UITheme.ghost("Kopírovat JSON", func():
			DisplayServer.clipboard_set(JSON.stringify(m, "  "))
			_status("JSON mapy zkopírován do schránky."), "Export mapy (JSON do schránky)"))
		row.add_child(UITheme.button("Upravit", func(): edit_map.emit(mid)))
		if mid != cur:
			row.add_child(UITheme.ghost("Smazat", func(): _confirm("Smazat mapu „%s“?" % str(m.get("name", mid)), func(): send.emit("dm.delete_map", {"map_id": mid}))))
		if mid == cur:
			row.add_child(UITheme.danger("Ukončit průzkum", func(): send.emit("dm.explore_end", {})))
		else:
			var go := UITheme.primary("Začít průzkum", func(): send.emit("dm.explore_start", {"map_id": mid}),
				"Otevře mapu hráčům: postavy hráčů se objeví na místech pro družinu a mohou chodit")
			go.disabled = cur != "" or cs.in_combat()
			row.add_child(go)
		for bc in row.get_children():
			if bc is Button:
				bc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var rp := PanelContainer.new()
		rp.theme_type_variation = "Row"
		rp.add_child(row)
		_maps.add_child(rp)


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
	_members.add_child(UITheme.page_header("Členové a nastavení", "Kdo hraje, pozvánky pro nové hráče a pravidla kampaně." if cs.is_dm()
		else "Kdo hraje v této kampani."))
	var mem: Dictionary = cs.campaign.get("members", {})
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 0)
	for uid in mem:
		var m: Dictionary = mem[uid]
		var is_dm_m := str(m.get("role", "")) == "dm"
		var row := HBoxContainer.new()
		row.add_child(UITheme.expand(UITheme.label(str(m.get("name", uid)), UITheme.SIZE_BODY)))
		row.add_child(UITheme.badge("DM" if is_dm_m else "Hráč", UISkin.ACCENT if is_dm_m else UISkin.ACCENT2))
		list.add_child(UITheme.margin(row, 4, 8))
		list.add_child(HSeparator.new())
	_members.add_child(list)
	if not cs.is_dm():
		return
	_section(_members, "Pozvánky", "Hráč zadá kód v seznamu kampaní a připojí se.")
	var inv: Dictionary = cs.campaign.get("invites", {})
	for code in inv:
		if not bool(inv[code].get("active", false)):
			continue
		var row := HBoxContainer.new()
		var l := UITheme.title(code, UITheme.SIZE_H2)
		l.add_theme_color_override("font_color", UISkin.ACCENT)
		row.add_child(UITheme.expand(l))
		row.add_child(UITheme.ghost("Zrušit", func(): send.emit("dm.revoke_invite", {"code": code})))
		row.add_child(UITheme.button("Kopírovat kód", func(): DisplayServer.clipboard_set(code)))
		var rp := PanelContainer.new()
		rp.theme_type_variation = "Row"
		rp.add_child(row)
		_members.add_child(rp)
	var nb := UITheme.button("Nová pozvánka", func(): send.emit("dm.create_invite", {}))
	nb.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_members.add_child(nb)
	_section(_members, "Pravidla kampaně")
	var st: Dictionary = cs.campaign.get("settings", {})
	for k in [["monster_rolls_public", "Hody monster vidí i hráči"], ["knockout_monsters", "Monstra na 0 HP jen omráčit"],
			["lock_player_movement", "Zamknout pohyb hráčů mimo souboj"], ["publish_dc_results", tr("Ukázat hráči úspěch při žádosti o hod")],
			["vision_own_only", "Každý vidí jen očima svých postav"]]:
		var cb := CheckButton.new()
		cb.text = k[1]
		cb.button_pressed = bool(st.get(k[0], false))
		cb.toggled.connect(func(v): send.emit("dm.set_setting", {"key": k[0], "value": v}))
		_members.add_child(cb)


