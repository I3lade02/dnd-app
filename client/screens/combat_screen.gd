# combat_screen.gd – obrazovka souboje (DM i hráč): iniciativa nahoře, vlevo karta tvora + akce, uprostřed mapa,
# vpravo log a chat, dole nástroje DM. Interakce: pohyb (klik = náhled cesty a ceny, druhý klik = potvrzení,
# varování před příležitostným útokem), cílení útoků a kouzel, náhled oblasti, reakce a fyzické kostky.
class_name CombatScreen
extends Control

signal send(t: String, p: Dictionary)
signal leave

var cs: ClientState
var eng: RulesEngine
var grid: GridView
var dice: DicePopup
var player: EventPlayer
var log_panel: LogPanel
var init_bar: InitiativeBar
var actions: ActionPanel
var side: VBoxContainer
var info_box: VBoxContainer
var dm_bar: HFlowContainer
var reaction: ReactionDialog
var banner: Label
var toast: Label

var mode := ""                 # "", attack, spell, help, dm_move, dm_place
var mode_data: Dictionary = {}
var actor_id := ""
var pending_move := Vector2i(-1, -1)
var _banner_t := 0.0
var _toast_t := 0.0
var _last_turn_id := -1
var _last_cur_at := ""
var _last_prompt := ""
var _pending_log: Array = []
var _spell_box: Control = null


func setup(state: ClientState) -> void:
	cs = state
	eng = RulesEngine.new(ContentDB.load_default())
	_build()
	cs.changed.connect(_on_changed)
	cs.events_received.connect(_on_events)
	cs.prompt_received.connect(func(_p): _update_prompt())
	cs.server_error.connect(func(_c, m): show_toast(m, true))
	log_panel.rebuild()
	_on_changed()


var _mid: BoxContainer
var _left_panel: PanelContainer
var _log_box: PanelContainer
var _chat_toggle: Button
var _playback: Control
var _show_chat := false
var _init_scroll: ScrollContainer
var _end_btn: Button
var _touch_bar: PanelContainer
var _touch_row: HFlowContainer


func _compact() -> bool:
	return _mid != null and _mid.vertical


func _touch_ui() -> bool:
	# Telefon nebo dotyk: potvrzení a zrušení tlačítky nad mapou místo pravého tlačítka myši.
	return _compact() or grid.touch.used


func _layout() -> void:
	# Úzká obrazovka (telefon): mapa nahoře, ovládání pod ní, hody a chat místo ovládání po stisku „Chat“.
	if _mid == null:
		return
	var compact := size.x < 1000.0
	_mid.vertical = compact
	_chat_toggle.visible = compact
	_playback.visible = not compact
	grid.set_comfort(44.0 if compact else 0.0)
	_refresh_touch_bar()
	if compact:
		_mid.move_child(grid, 0)
		_left_panel.custom_minimum_size = Vector2(0, size.y * 0.42)
		_left_panel.size_flags_vertical = Control.SIZE_FILL
		_left_panel.visible = not _show_chat
		_log_box.visible = _show_chat
		_log_box.custom_minimum_size = Vector2(0, size.y * 0.42)
		log_panel.custom_minimum_size = Vector2(0, 0)
	else:
		_mid.move_child(grid, 1)
		_left_panel.custom_minimum_size = Vector2(350, 0)
		_left_panel.visible = true
		_log_box.visible = true
		_log_box.custom_minimum_size = Vector2(0, 0)
		log_panel.custom_minimum_size = Vector2(330, 0)

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	# Horní lišta
	var header := BoxContainer.new()
	var top := HBoxContainer.new()
	init_bar = InitiativeBar.new()
	init_bar.cs = cs
	init_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	init_bar.creature_clicked.connect(func(cid):
		_select(cid)
		if _compact():
			grid.focus_on(cid))
	init_bar.reorder.connect(func(o): send.emit("dm.reorder_initiative", {"order": o}))
	var scroll_init := ScrollContainer.new()
	scroll_init.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_init.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll_init.custom_minimum_size = Vector2(0, 46)
	scroll_init.add_child(init_bar)
	_init_scroll = scroll_init
	header.add_child(scroll_init)
	header.add_child(top)
	var layout_header := func(): header.vertical = size.x < 720
	resized.connect(layout_header)
	layout_header.call_deferred()
	_playback = UITheme.playback_controls()
	top.add_child(_playback)
	top.add_child(UITheme.ghost("‹ Kampaň", func(): leave.emit(), "Zpět na přehled kampaně (souboj běží dál)"))
	root.add_child(UITheme.bar(header, "Bar"))
	# Střed
	var mid := BoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 0)
	root.add_child(mid)
	var left_scroll := ScrollContainer.new()
	left_scroll.custom_minimum_size = Vector2(330, 0)
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var left_panel := UITheme.bar(left_scroll, "Sidebar")
	_mid = mid
	_left_panel = left_panel
	left_panel.custom_minimum_size = Vector2(350, 0)
	mid.add_child(left_panel)
	side = VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_scroll.add_child(side)
	info_box = VBoxContainer.new()
	side.add_child(info_box)
	side.add_child(HSeparator.new())
	actions = ActionPanel.new()
	actions.cs = cs
	actions.eng = eng
	actions.begin_attack.connect(_begin_attack)
	actions.begin_spell.connect(_begin_spell)
	actions.begin_help.connect(func(): _set_mode("help", {}))
	actions.begin_class.connect(func(a, targets):
		_set_mode("attack", {"action": a, "targets": targets, "attack_id": ""})
		_hint("Vyber cíl"))
	actions.do_action.connect(_do_action)
	actions.act_as.connect(func(cid):
		actor_id = cid
		grid.selected_cid = cid
		_set_mode("", {}))
	side.add_child(actions)
	grid = GridView.new()
	grid.cs = cs
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.cell_clicked.connect(_on_cell_clicked)
	grid.cell_hovered.connect(_on_cell_hovered)
	grid.doors_clickable = true
	grid.door_clicked.connect(_on_door_clicked)
	mid.add_child(grid)
	_touch_row = HFlowContainer.new()
	_touch_row.alignment = FlowContainer.ALIGNMENT_CENTER
	_touch_bar = UITheme.panel(_touch_row, 6)
	_touch_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 6)
	_touch_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_touch_bar.visible = false
	grid.add_child(_touch_bar)
	for t in DoorMenu.view_toggles(grid, cs.is_dm()):
		top.add_child(t)
		top.move_child(t, _playback.get_index())
	log_panel = LogPanel.new()
	log_panel.cs = cs
	log_panel.custom_minimum_size = Vector2(330, 0)
	log_panel.chat_send.connect(func(t): send.emit(Protocol.CHAT_SEND, {"text": t}))
	_log_box = UITheme.bar(log_panel, "Drawer")
	mid.add_child(_log_box)
	_chat_toggle = UITheme.chip("Chat", false, func(v):
		_show_chat = v
		_layout(), "Zobrazit hody a chat")
	top.add_child(_chat_toggle)
	# Telefon: konec tahu po ruce, v panelu akcí je až úplně dole
	_end_btn = UITheme.primary("Konec tahu", func(): _do_action({"type": "end_turn"}))
	_end_btn.visible = false
	top.add_child(_end_btn)
	resized.connect(_layout)
	_layout.call_deferred()
	# Spodní lišta DM
	dm_bar = HFlowContainer.new()
	dm_bar.add_theme_constant_override("h_separation", 4)
	dm_bar.add_theme_constant_override("v_separation", 4)
	root.add_child(UITheme.bar(dm_bar, "BarBottom"))
	# Překryvné prvky
	dice = DicePopup.new()
	add_child(dice)
	dice.visible = false
	player = EventPlayer.new()
	player.grid = grid
	player.dice = dice
	player.cs = cs
	player.banner.connect(func(t): show_banner(t))
	add_child(player)
	reaction = ReactionDialog.new()
	reaction.answered.connect(func(pid, payload):
		var p: Dictionary = payload.duplicate()
		p["prompt_id"] = pid
		send.emit(Protocol.REACTION_ANSWER, p))
	add_child(reaction)
	reaction.set_anchors_preset(Control.PRESET_CENTER)
	banner = UITheme.label("", 30, UISkin.ACCENT)
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner.position.y = 70
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_theme_constant_override("outline_size", 6)
	banner.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	add_child(banner)
	toast = UITheme.label("", 17)
	toast.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.add_theme_constant_override("outline_size", 6)
	toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	add_child(toast)


# --- Aktualizace -------------------------------------------------------------------------

func _on_changed() -> void:
	_flush_log()
	if cs.combat.is_empty():
		return
	var cur := cs.current_id()
	grid.focus_cid = cur if cs.can_control(cur) or cs.my_creature_ids().is_empty() else str(cs.my_creature_ids()[0])
	grid.sync_from_state()
	init_bar.rebuild()
	if cs.can_control(cur):
		# Kdo hraje za svého oře, zůstane u něj, dokud trvá jezdcův tah
		if not (cs.creature(actor_id).has("rider") and str(cs.creature(actor_id)["rider"]) == cur):
			actor_id = cur
	elif actor_id == "" or not cs.can_control(actor_id):
		var mine := cs.my_creature_ids()
		actor_id = mine[0] if mine.size() > 0 else ""
	if int(cs.combat.get("turn_id", 0)) != _last_turn_id:
		_last_turn_id = int(cs.combat.get("turn_id", 0))
		_set_mode("", {})
		_show_current_in_bar()
		grid.steered = false
		_last_cur_at = ""
		if cs.can_control(cur):
			grid.selected_cid = cur
			if not cs.is_dm() or cs.creature(cur).get("kind", "") != "pc":
				pass
	if grid.selected_cid == "" or cs.creature(grid.selected_cid).is_empty():
		grid.selected_cid = actor_id if actor_id != "" else cur
	# Telefon: mapa jede za tím, kdo hraje, i když popojde – dokud ji hráč v tomhle tahu sám neposune
	var cur_at := str(cs.creature(cur).get("pos", ""))
	if cur_at != _last_cur_at:
		_last_cur_at = cur_at
		if _compact() and not grid.steered:
			grid.focus_on(cur)
	_refresh_side()
	_refresh_overlays()
	_build_dm_bar()
	_update_prompt()
	_end_btn.visible = _compact() and not cs.is_dm() and cs.can_control(cur) and cs.prompt.is_empty()


func _show_current_in_bar() -> void:
	# Lišta iniciativy se posune na toho, kdo je na tahu (až po rozložení nových tlačítek).
	if not is_inside_tree():
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(init_bar.current_button) and init_bar.current_button.is_inside_tree():
		_init_scroll.ensure_control_visible(init_bar.current_button)


func _on_events(evs: Array) -> void:
	# Animace hned (tokeny se ještě nesmí posunout na novou pozici), log až po stavu ze serveru
	# (state.patch chodí hned za událostmi) – jinak by chyběla jména nově odhalených tvorů.
	_pending_log.append_array(evs)
	_flush_log.call_deferred()


func _flush_log() -> void:
	if _pending_log.size() > 0:
		log_panel.add_events(_pending_log)
		_pending_log = []


func _refresh_side() -> void:
	if _spell_box != null and is_instance_valid(_spell_box):
		_spell_box.queue_free()
		side.remove_child(_spell_box)
	_spell_box = null
	UITheme.clear(info_box)
	var sel := grid.selected_cid
	var c := cs.creature(sel)
	if not c.is_empty():
		info_box.add_child(_creature_card(c))
	actions.actor_id = actor_id if cs.current_id() == actor_id else (actor_id if actor_id != "" else "")
	actions.rebuild()
	if mode == "spell":
		_spell_mode_controls()


func _creature_card(c: Dictionary) -> Control:
	var v := VBoxContainer.new()
	var name_l := UITheme.label(str(c.get("name", "")), 20, UISkin.token_color(c).lightened(0.3))
	if UISkin.portrait_texture(str(c.get("portrait", ""))) != null:
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 10)
		head.add_child(PortraitView.make(str(c["portrait"]), 56, UISkin.token_color(c)))
		head.add_child(UITheme.expand(name_l))
		v.add_child(head)
	else:
		v.add_child(name_l)
	var line := ""
	if c.has("hp"):
		line = "HP %d/%d" % [int(c["hp"]), int(c.get("hp_max", 0))]
		if int(c.get("temp_hp", 0)) > 0:
			line += " (+%d)" % int(c["temp_hp"])
	elif c.has("hp_status"):
		line = "Stav: %s" % UISkin.HP_STATUS_NAMES.get(str(c["hp_status"]), "")
	if c.has("ac"):
		line += "   AC %d" % Creature.current_ac(c)
	if c.has("speed") and c.has("hp"):
		line += "   rychlost %d ft" % Creature.current_speed(c)
	v.add_child(UITheme.label(line, 15))
	if str(c.get("shape", "")) != "" and str(c.get("shape_orig", {}).get("name", "")) not in ["", str(c.get("name", ""))]:
		v.add_child(UITheme.label("Proměna, pravá podoba: %s" % str(c["shape_orig"]["name"]), 13, UISkin.ACCENT))
	if c.has("hp") and c.has("hp_max"):
		var bar := ProgressBar.new()
		bar.max_value = maxi(1, int(c["hp_max"]))
		bar.value = int(c["hp"])
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 8)
		var fill := StyleBoxFlat.new()
		fill.bg_color = UISkin.hp_color(float(c["hp"]) / maxf(1.0, float(c["hp_max"])))
		fill.set_corner_radius_all(3)
		bar.add_theme_stylebox_override("fill", fill)
		v.add_child(bar)
	var conds: Array = []
	for e in c.get("conditions", []):
		var lab := Conditions.label(str(e.get("id", "")))
		if str(e.get("id", "")) == "exhaustion":
			lab += " %d" % int(e.get("level", 1))
		conds.append(lab)
	for e in c.get("effects", []):
		if str(e.get("name", "")) != "" and not conds.has(str(e["name"])):      # Shield má víc účinků, jméno stačí jednou
			conds.append(str(e["name"]))
	if not c.get("concentration", {}).is_empty():
		conds.append("koncentrace: %s" % str(c["concentration"].get("name", c["concentration"].get("spell_id", ""))))
	if conds.size() > 0:
		v.add_child(UITheme.label(", ".join(conds), 13, Color(1, 0.82, 0.5)))
	if Creature.is_down(c) and c.get("kind", "") == "pc" and not Creature.is_dead(c):
		var dth: Dictionary = c.get("death", {})
		v.add_child(UITheme.label("Záchrany před smrtí: %d× úspěch, %d× neúspěch%s" % [int(dth.get("s", 0)), int(dth.get("f", 0)), "  (stabilní)" if bool(dth.get("stable", false)) else ""], 14, UISkin.DANGER))
	if not cs.is_dm() and str(c.get("controller", "")) == cs.user_id() and not LightMap.is_plain(cs.combat.get("grid", {}).get("light")):
		var lrow := LightMenu.char_row(cs, eng.content, cs.campaign.get("characters", {}).get(str(c.get("char_id", "")), {}), func(t, p): send.emit(t, p))
		if lrow != null:
			v.add_child(lrow)
	if cs.is_dm():
		var tr_lines: Array = []
		var tt_raw = c.get("traits_text", [])
		if tt_raw is Array:
			for t in tt_raw:
				tr_lines.append(("%s: %s" % [str(t.get("name", "")), str(t.get("text", t.get("desc", "")))]) if t is Dictionary else str(t))
		elif str(tt_raw) != "":
			tr_lines.append(str(tt_raw))
		if tr_lines.size() > 0:
			var tt := UITheme.label("\n".join(tr_lines).left(600), 12, UISkin.TEXT_DIM)
			tt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(tt)
	if cs.is_dm():
		var row := HFlowContainer.new()
		row.add_child(UITheme.button("HP", func(): _dlg_hp(c["id"]), "Nastavit HP"))
		row.add_child(UITheme.button("Stav", func(): _menu_conditions(c["id"]), "Přidat/odebrat stav"))
		row.add_child(UITheme.button("Přesunout", func(): _set_mode("dm_move", {"cid": c["id"]}), "Klikni na cílové pole"))
		row.add_child(UITheme.button("Odkrýt" if bool(c.get("hidden", false)) else "Skrýt", func():
			send.emit("dm.reveal_token", {"creature_id": c["id"], "hidden": not bool(c.get("hidden", false))})))
		row.add_child(UITheme.button("Světlo", func(): LightMenu.open_token(self, str(c.get("light", {}).get("kind", "")), func(k):
			send.emit("dm.light", {"creature_id": c["id"], "kind": k})), "Co tvor nese: pochodeň, lucerna…"))
		if c.get("kind", "") != "pc":
			if str(c.get("controller", "dm")) == "dm":
				row.add_child(UITheme.button("Autopilot…", func(): _menu_tactic(c), "Hraje ho appka, nebo ty? Na koho má jít?"))
			row.add_child(UITheme.button("Ovládá…", func(): _menu_control(c), "Na čí je straně a kdo za něj hraje (spojenec, okouzlené monstrum)"))
		if c.get("kind", "") == "pc":
			row.add_child(UITheme.button("Inspirace", func(): send.emit("dm.grant_inspiration", {"creature_id": c["id"]})))
		if Creature.has_effect(c, "readied"):
			row.add_child(UITheme.button("Spustit Ready", func(): send.emit("dm.trigger_ready", {"creature_id": c["id"]})))
		row.add_child(UITheme.button("Odebrat", func(): send.emit("dm.remove_combatant", {"creature_id": c["id"]})))
		v.add_child(row)
	return v


func _menu_tactic(c: Dictionary) -> void:
	# Kdo tvora hraje a podle jaké taktiky.
	var now := str(cs.combat.get("auto", {}).get("on", {}).get(c["id"], ""))
	var keys: Array = [""] + Autopilot.TACTICS.keys()
	var m := PopupMenu.new()
	for i in keys.size():
		m.add_radio_check_item("Hraje DM" if keys[i] == "" else "Appka: %s" % str(Autopilot.TACTICS[keys[i]]).to_lower(), i)
		m.set_item_checked(i, keys[i] == now)
	m.id_pressed.connect(func(i): send.emit("dm.set_autopilot", {"creature_ids": [c["id"]], "on": keys[i] != "", "tactic": keys[i]}))
	m.popup_hide.connect(func(): m.queue_free.call_deferred())
	add_child(m)
	m.popup(Rect2i(Vector2i(get_global_mouse_position()), Vector2i(10, 10)))


func _menu_autopilot() -> void:
	# Všechna monstra najednou, nebo jen vybraná.
	var auto: Dictionary = cs.combat.get("auto", {})
	var on: Dictionary = auto.get("on", {})
	var list: Array = cs.combat.get("order", []).filter(func(x): return str(cs.creature(x).get("kind", "")) != "pc" and str(cs.creature(x).get("controller", "dm")) == "dm" and not Creature.is_dead(cs.creature(x)))
	var m := PopupMenu.new()
	m.hide_on_checkable_item_selection = false
	m.add_check_item("Všechna monstra hraje appka", 900)
	m.set_item_checked(0, bool(auto.get("all", false)))
	m.set_item_tooltip(0, "Platí i pro další souboje kampaně")
	m.add_separator("jen tenhle souboj")
	for i in list.size():
		m.add_check_item(str(cs.creature(list[i]).get("name", "")), i)
		m.set_item_checked(m.get_item_index(i), on.has(list[i]))
	m.id_pressed.connect(func(id):
		var k := m.get_item_index(id)
		var v := not m.is_item_checked(k)
		m.set_item_checked(k, v)
		if id == 900:
			for j in list.size():
				m.set_item_checked(m.get_item_index(j), v)
			send.emit("dm.set_autopilot", {"all": true, "on": v})
		else:
			send.emit("dm.set_autopilot", {"creature_ids": [list[id]], "on": v}))
	m.popup_hide.connect(func(): m.queue_free.call_deferred())
	add_child(m)
	m.popup(Rect2i(Vector2i(get_global_mouse_position()), Vector2i(10, 10)))


func _menu_control(c: Dictionary) -> void:
	var opts: Array = [["Nepřítel (DM)", "enemy", "dm"], ["Neutrální (DM)", "neutral", "dm"], ["Spojenec (DM)", "party", "dm"]]
	for uid in cs.campaign.get("members", {}):
		if uid != cs.user_id():
			opts.append(["Spojenec – hraje %s" % cs.member_name(uid), "party", str(uid)])
	var m := PopupMenu.new()
	for i in opts.size():
		m.add_radio_check_item(opts[i][0], i)
		m.set_item_checked(i, str(c.get("side", "")) == opts[i][1] and str(c.get("controller", "dm")) == opts[i][2])
	m.id_pressed.connect(func(i): send.emit("dm.set_control", {"creature_id": c["id"], "side": opts[i][1], "controller": opts[i][2]}))
	m.popup_hide.connect(func(): m.queue_free.call_deferred())
	add_child(m)
	m.popup(Rect2i(Vector2i(get_global_mouse_position()), Vector2i(10, 10)))


func _refresh_overlays() -> void:
	grid.move_cells = {}
	grid.path = []
	grid.path_warn = ""
	grid.target_ids = []
	grid.area = []
	grid.range_ft = 0
	grid.dm_mode_text = ""
	var st := cs.combat_state()
	var actor := st.creature(_mover(st) if mode == "" else actor_id)
	var my_turn := actor_id != "" and st.acts_now(actor_id) and cs.prompt.is_empty()
	match mode:
		"":
			if my_turn and int(actor.get("turn", {}).get("move_left", 0)) > 0 and Creature.is_active(actor):
				grid.move_cells = MoveAction.reachable_cells(st, actor)
				if pending_move.x >= 0:
					_preview_path(pending_move)
		"attack", "help":
			grid.target_ids = mode_data.get("targets", [])
			grid.selected_cid = actor_id
			var atk := Creature.find_attack(actor, str(mode_data.get("attack_id", "")))
			if not atk.is_empty():
				grid.range_ft = int(atk.get("reach", 5)) if atk.get("kind", "") == "melee" else int(atk.get("range", [0, 0])[1])
			elif ClassActions.has(str(mode_data.get("action", {}).get("type", ""))):
				grid.range_ft = int(ClassActions.DEFS[mode_data["action"]["type"]].get("range", 5))
			else:
				grid.range_ft = Creature.reach_ft(actor) if mode == "attack" else 5
		"spell":
			grid.target_ids = mode_data.get("targets", [])
			grid.chosen_ids = mode_data.get("chosen", [])
			grid.selected_cid = actor_id
			var sp: Dictionary = eng.content.spell(str(mode_data.get("spell_id", "")))
			grid.range_ft = MagicAction.range_ft(sp, actor, mode_data.get("action", {}))
		"dm_move":
			if not _touch_ui():
				grid.dm_mode_text = "DM: klikni na pole, kam přesunout %s (pravé tlačítko = zrušit)" % EventFormat.name_of(cs, str(mode_data.get("cid", "")))
		"dm_place":
			if not _touch_ui():
				grid.dm_mode_text = "DM: klikni na pole pro %s (pravé tlačítko = zrušit)" % str(mode_data.get("name", ""))
	if mode != "spell":
		grid.chosen_ids = []
	elif mode_data.has("aim"):
		_on_cell_hovered(mode_data["aim"])
	_refresh_touch_bar()
	grid.queue_redraw()


func _mover(st: CombatState) -> String:
	# Kým hýbe klik na mapu: jezdec v sedle vede svého oře.
	var m := str(st.creature(actor_id).get("mount", ""))
	return m if m != "" and Riding.acts_with_rider(st, st.creature(m)) else actor_id


func _refresh_touch_bar() -> void:
	# Pruh dole na mapě: co se právě vybírá, potvrzení a zrušení (jen dotyk a úzká obrazovka).
	if _touch_bar == null:
		return
	UITheme.clear(_touch_row)
	var text := ""
	var ok_text := ""
	var ok := Callable()
	match mode:
		"":
			if pending_move.x >= 0 and grid.path.size() > 0:
				text = "Pohyb %d ft" % grid.path_cost
				if grid.path_warn != "":
					text += " – " + grid.path_warn
				ok_text = "Jít"
				var to := pending_move
				ok = func(): _move_to(to)
		"attack", "help":
			text = "Klepni na cíl"
		"spell":
			if mode_data.has("aim"):
				text = "Sem?"
				ok_text = "Seslat"
				var aim: Vector2i = mode_data["aim"]
				ok = func(): _cast_at(aim)
			elif bool(mode_data.get("area", false)):
				text = "Klepni, kam kouzlo míří"
			else:
				var n: int = mode_data.get("chosen", []).size()
				text = "Klepni na cíl (%d / %d)" % [n, int(mode_data.get("max", 1))]
				if n > 0:
					ok_text = "Seslat"
					ok = func(): _cast_now()
		"dm_move":
			text = "Klepni, kam přesunout: %s" % EventFormat.name_of(cs, str(mode_data.get("cid", "")))
		"dm_place":
			text = "Klepni, kam postavit: %s" % str(mode_data.get("name", ""))
	_touch_bar.visible = text != "" and _touch_ui()
	if not _touch_bar.visible:
		return
	var l := UITheme.label(text, 15)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF if text.length() < 34 else TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if l.autowrap_mode != TextServer.AUTOWRAP_OFF:
		l.custom_minimum_size = Vector2(minf(grid.size.x - 40.0, 420.0), 0)
	_touch_row.add_child(l)
	if ok.is_valid():
		_touch_row.add_child(UITheme.primary(ok_text, ok))
	_touch_row.add_child(UITheme.button("Zrušit", func(): _set_mode("", {})))


func _hint(t: String) -> void:
	# Nápověda k cílení; při dotyku ji nahrazuje pruh s tlačítky.
	if not _touch_ui():
		show_toast(t + " (pravé tlačítko = zrušit)")


func _set_mode(m: String, data: Dictionary) -> void:
	mode = m
	mode_data = data
	pending_move = Vector2i(-1, -1)
	_refresh_overlays()
	if is_inside_tree():
		_refresh_side()


# --- Akce hráče --------------------------------------------------------------------------

func _on_door_clicked(did: String, _button: int) -> void:
	# DM: nabídka nad dveřmi. Hráč na tahu: otevřít/zavřít jako volná interakce (server ověří dosah a zámek).
	var wd := MapData.find_wall(cs.combat.get("grid", {}).get("walls", []), did)
	if wd.is_empty():
		return
	if cs.is_dm():
		DoorMenu.open(self, wd, func(p: Dictionary):
			var q := p.duplicate()
			q["door_id"] = did
			q["map_id"] = str(cs.combat.get("map_id", ""))
			send.emit("dm.door", q))
		return
	if actor_id == "" or not cs.my_creature_ids().has(actor_id):
		show_toast("Dveře otevřeš, až budeš na tahu.", true)
		return
	_act({"type": "door", "door_id": did})


func _act(action: Dictionary, who: String = "") -> void:
	send.emit(Protocol.ACTION_REQUEST, {"actor_id": who if who != "" else actor_id, "action": action})
	if str(action.get("type", "")) == "cast":
		actions.metamagic = ""      # platí jen na jedno kouzlo
		actions.empowered = false
	_set_mode("", {})


func _move_to(cell: Vector2i) -> void:
	_act({"type": "move", "to": [cell.x, cell.y]}, _mover(cs.combat_state()))


func _do_action(action: Dictionary) -> void:
	if action.get("type", "") == "end_turn":
		if cs.can_control(cs.current_id()):
			_act(action, cs.current_id())      # tah končí jezdec, i když je zrovna vybraný oř
		return
	_act(action)


func _begin_attack(attack_id: String, amode: String, variant: String, extra: Dictionary) -> void:
	var base := {"type": "attack", "attack_id": attack_id, "mode": amode, "variant": variant}
	base.merge(extra, true)
	if variant == "damage" and actions.riders_on.size() > 0:
		base["riders"] = actions.riders_on.duplicate()
	var targets := actions.targets_for(cs.combat_state(), base)
	if targets.is_empty():
		show_toast("Žádný platný cíl.", true)
		return
	_set_mode("attack", {"action": base, "targets": targets, "attack_id": attack_id})
	_hint("Vyber cíl")


func _begin_spell(spell_id: String, slot: int, free: bool, repeat: bool = false, dtype: String = "", option: String = "") -> void:
	var sid := spell_id.trim_prefix("di:")      # "di:" = Divine Intervention
	var sp: Dictionary = eng.content.spell(sid)
	var actor := cs.combat_state().creature(actor_id)
	var base := {"type": "cast", "spell_id": sid, "slot_level": slot, "free": free}
	if repeat:
		# Běžící kouzlo (Spiritual Weapon, přesun Hex…) se opakuje bez slotu.
		base = {"type": "cast", "spell_id": sid, "repeat": true}
	elif sid != spell_id:
		base = {"type": "cast", "spell_id": sid, "slot_level": slot, "intervention": true}
	elif actions.metamagic != "":
		base["metamagic"] = actions.metamagic
	if actions.empowered and not repeat:
		base["empowered"] = true
	var choices: Array = sp.get("choose_type", [])
	if choices.size() > 0 and dtype == "" and not repeat and str(actor.get("breath_type", "")) == "":
		_choose(choices.map(func(t): return {"id": str(t), "name": "Zranění: %s" % str(EventFormat.DMG_CS.get(str(t), t))}), func(t): _begin_spell(spell_id, slot, free, repeat, t))
		return
	if MagicAction.has_mm(base.get("metamagic", ""), "transmuted") and dtype == "":
		var to := MagicAction.transmute_options(sp)
		if to.size() > 0:
			_choose(to.map(func(t): return {"id": str(t), "name": "Změnit na: %s" % str(EventFormat.DMG_CS.get(str(t), t))}), func(t): _begin_spell(spell_id, slot, free, repeat, t))
			return
	var opts := MagicAction.options(sp)
	if opts.size() > 0 and option == "" and (not repeat or bool(sp.get("repeat", {}).get("choose", false))):
		_choose(opts, func(o): _begin_spell(spell_id, slot, free, repeat, dtype, o))
		return
	if dtype != "":
		base["damage_type"] = dtype
	if option != "":
		base["option"] = option
	var tmode := str(sp.get("target", {}).get("mode", "creature"))
	if tmode == "self":
		var a := base.duplicate()
		a["targets"] = [actor_id]
		_act(a)
		return
	if tmode == "area" and str(sp.get("target", {}).get("origin", "point")) == "self" and str(sp["target"].get("shape", "")) == "emanation":
		var a0 := base.duplicate()
		a0["point"] = cs.combat_state().creature(actor_id).get("pos", [0, 0])
		_act(a0)
		return
	if tmode == "area":
		_set_mode("spell", {"action": base, "spell_id": sid, "area": true, "targets": []})
		_hint("Zamiř oblast kouzla a klikni")
		return
	if tmode == "point":
		_set_mode("spell", {"action": base, "spell_id": sid, "area": true, "point": true, "targets": []})
		_hint("Klikni na volné pole v dosahu %d ft" % int(sp.get("target", {}).get("range_ft", sp.get("range_ft", 0))))
		return
	var targets := actions.targets_for(cs.combat_state(), base, "targets")
	if targets.is_empty():
		show_toast("Žádný platný cíl.", true)
		return
	var maxn := MagicAction.darts(sp, maxi(slot, int(sp.get("level", 0))))
	var is_mm := maxn > 0
	if not is_mm:
		maxn = MagicAction.max_targets(sp, maxi(slot, int(sp.get("level", 0))), actor, base)
	_set_mode("spell", {"action": base, "spell_id": sid, "targets": targets, "chosen": [], "max": maxn, "mm": is_mm})
	if not _touch_ui():
		show_toast("Vyber %s (max %d)" % ["cíle šipek" if is_mm else "cíl", maxn])


func _choose(opts: Array, cb: Callable) -> void:
	# Volba při seslání: typ zranění, dovednost, vlastnost…
	var m := PopupMenu.new()
	for i in opts.size():
		m.add_item(str(opts[i]["name"]), i)
	m.id_pressed.connect(func(i): cb.call(str(opts[i]["id"])))
	m.popup_hide.connect(m.queue_free)
	add_child(m)
	m.popup(Rect2i(get_global_mouse_position(), Vector2i(10, 10)))


func _spell_mode_controls() -> void:
	var sp: Dictionary = eng.content.spell(str(mode_data.get("spell_id", "")))
	var box := VBoxContainer.new()
	box.add_child(UITheme.label("Sesílá se: %s" % str(sp.get("name", "")), 15, Color(0.8, 0.65, 1.0)))
	if not bool(mode_data.get("area", false)):
		var chosen: Array = mode_data.get("chosen", [])
		box.add_child(UITheme.label("Vybráno: %d / %d" % [chosen.size(), int(mode_data.get("max", 1))], 14))
		var row := HBoxContainer.new()
		var cast_b := UITheme.button("Seslat", func(): _cast_now())
		cast_b.disabled = chosen.is_empty()
		row.add_child(cast_b)
		row.add_child(UITheme.button("Zrušit", func(): _set_mode("", {})))
		box.add_child(row)
	else:
		box.add_child(UITheme.button("Zrušit", func(): _set_mode("", {})))
	side.add_child(box)
	side.move_child(box, 2)
	_spell_box = box


func _cast_at(cell: Vector2i) -> void:
	var a: Dictionary = mode_data["action"].duplicate()
	a["point"] = [cell.x, cell.y]
	_act(a)


func _cast_now() -> void:
	var a: Dictionary = mode_data.get("action", {}).duplicate()
	a["targets"] = mode_data.get("chosen", [])
	_act(a)


# --- Klikání na mapu ------------------------------------------------------------------------

func _on_cell_hovered(cell: Vector2i) -> void:
	if mode == "spell" and bool(mode_data.get("point", false)):
		grid.area = [[cell.x, cell.y]]
		grid.queue_redraw()
	elif mode == "spell" and bool(mode_data.get("area", false)):
		var st := cs.combat_state()
		var actor := st.creature(actor_id)
		var sp: Dictionary = eng.content.spell(str(mode_data.get("spell_id", "")))
		if not actor.is_empty():
			grid.area = MagicAction.area_cells_for(st, actor, sp, [cell.x, cell.y], int(mode_data["action"].get("slot_level", 0)), str(mode_data["action"].get("option", "")))
			grid.queue_redraw()
	elif mode == "" and grid.move_cells.size() > 0:
		_preview_path(pending_move if pending_move.x >= 0 else cell)


func _preview_path(cell: Vector2i) -> void:
	var st := cs.combat_state()
	var actor := st.creature(_mover(st))
	grid.path = []
	grid.path_warn = ""
	if actor.is_empty() or not grid.move_cells.has(cell):
		grid.queue_redraw()
		return
	var plan := MoveAction.plan_path(st, actor, {"to": [cell.x, cell.y]})
	if plan.has("error"):
		grid.queue_redraw()
		return
	var cells: Array = []
	for p in plan.get("path", []):
		cells.append(TacticalGrid.v2i(p))
	grid.path = cells
	grid.path_cost = int(plan.get("cost", 0))
	# Varování: opustí dosah nepřítele?
	var warn: Array = []
	var from := Creature.pos(actor)
	if not Creature.has_effect(actor, "disengage"):
		for nxt in cells:
			for r in MoveAction.oa_candidates(eng, st, actor, from, nxt, []):
				if not warn.has(str(r.get("name", ""))):
					warn.append(str(r.get("name", "")))
			from = nxt
	grid.path_warn = ("příležitostný útok: " + ", ".join(warn)) if warn.size() > 0 else ""
	var zw := Zones.path_warning(st, actor, cells)
	if zw.size() > 0:
		grid.path_warn += (", " if grid.path_warn != "" else "") + "oblast: " + ", ".join(zw)
	grid.queue_redraw()


func _pick_pair(ids: Array, cb: Callable) -> void:
	var m := PopupMenu.new()
	for i in ids.size():
		m.add_item(str(cs.creature(ids[i]).get("name", "")), i)
	m.id_pressed.connect(func(i): cb.call(str(ids[i])))
	m.popup_hide.connect(func(): m.queue_free.call_deferred())
	add_child(m)
	m.popup(Rect2i(Vector2i(get_global_mouse_position()), Vector2i(10, 10)))


func _on_cell_clicked(cell: Vector2i, button: int, pick: String = "") -> void:
	if button == MOUSE_BUTTON_RIGHT:
		if mode != "" or pending_move.x >= 0:
			_set_mode("", {})
		return
	var st := cs.combat_state()
	var clicked := st.creature_at(cell)
	# Jezdec sdílí prostor s ořem: když jde vybrat oba, zeptá se appka, koho myslíš.
	var top := str(st.creature(clicked).get("rider", ""))
	if top != "" and not st.creature(top).is_empty():
		if mode in ["attack", "spell", "help"] and not bool(mode_data.get("area", false)):
			var can: Array = [top, clicked].filter(func(x): return mode == "help" or mode_data.get("targets", []).has(x))
			if can.size() > 1 and pick == "":
				_pick_pair(can, func(id): _on_cell_clicked(cell, button, id))
				return
			clicked = pick if pick != "" else (str(can[0]) if can.size() == 1 else clicked)
		elif mode == "" and grid.selected_cid == clicked:
			clicked = top      # druhý klik na totéž místo vybere jezdce
	match mode:
		"attack":
			if clicked != "" and mode_data.get("targets", []).has(clicked):
				var a: Dictionary = mode_data["action"].duplicate()
				a["target_id"] = clicked
				_act(a)
			elif clicked != "":
				var a2: Dictionary = mode_data["action"].duplicate()
				a2["target_id"] = clicked
				var v := eng.validate(st, {"user_id": cs.user_id(), "is_dm": cs.is_dm()}, actor_id, a2)
				show_toast(str(v.get("reason", "Neplatný cíl.")), true)
			return
		"help":
			if clicked != "":
				_act({"type": "help", "mode": "attack", "target_id": clicked})
			return
		"spell":
			if bool(mode_data.get("area", false)):
				# Prst nemá náhled pod kurzorem: první klepnutí zamíří, druhé na totéž pole (nebo „Seslat“) kouzlo sešle
				if grid.touch.used and mode_data.get("aim") != cell:
					mode_data["aim"] = cell
					_refresh_overlays()
				else:
					_cast_at(cell)
				return
			if clicked != "" and mode_data.get("targets", []).has(clicked):
				var chosen: Array = mode_data.get("chosen", [])
				# Šipky a paprsky smí mířit víckrát na týž cíl.
				var is_mm := bool(mode_data.get("mm", false)) \
					or bool(eng.content.spell(str(mode_data.get("spell_id", ""))).get("target", {}).get("allow_repeat", false))
				if not is_mm and chosen.has(clicked):
					chosen.erase(clicked)
				else:
					chosen.append(clicked)
				mode_data["chosen"] = chosen
				if chosen.size() >= int(mode_data.get("max", 1)):
					_cast_now()
					return
				_refresh_overlays()
				_refresh_side()
			elif clicked != "":
				show_toast("Neplatný cíl kouzla.", true)
			return
		"dm_move":
			send.emit("dm.move_token", {"creature_id": str(mode_data.get("cid", "")), "to": [cell.x, cell.y]})
			_set_mode("", {})
			return
		"dm_place":
			send.emit("dm.add_combatant", {"monster_id": str(mode_data.get("monster_id", "")), "cell": [cell.x, cell.y],
				"hidden": bool(mode_data.get("hidden", false))})
			_set_mode("", {})
			return
	# Výchozí režim: pohyb nebo výběr tvora
	if grid.move_cells.has(cell) and clicked == "":
		if pending_move == cell:
			_move_to(cell)
			return
		pending_move = cell
		_preview_path(cell)
		_refresh_touch_bar()
		if not _touch_ui():
			show_toast("Klikni znovu pro potvrzení pohybu (%d ft)." % grid.path_cost)
		return
	if clicked != "":
		_select(clicked)


func _select(cid: String) -> void:
	grid.selected_cid = cid
	if cs.can_control(cid) and (cs.current_id() == cid or actor_id == ""):
		actor_id = cid
	_refresh_side()
	_refresh_overlays()


# --- Výzvy ---------------------------------------------------------------------------------

func _update_prompt() -> void:
	var p := cs.prompt
	if p.is_empty():
		reaction.visible = false
		_last_prompt = ""
		return
	var pid := str(p.get("prompt_id", ""))
	if pid == _last_prompt and reaction.visible:
		return
	_last_prompt = pid
	reaction.show_prompt(p, func(cid): return EventFormat.name_of(cs, cid), cs.is_dm())
	place_prompt()


func place_prompt() -> void:
	reaction.reset_size()
	var at := (size - reaction.size) / 2.0 + Vector2(0, 120)
	reaction.position = Vector2(at.x, clampf(at.y, 8.0, maxf(8.0, size.y - reaction.size.y - 8.0)))


# --- DM lišta -------------------------------------------------------------------------------

func _build_dm_bar() -> void:
	UITheme.clear(dm_bar)
	dm_bar.get_parent().visible = cs.is_dm()
	if not cs.is_dm():
		return
	var add := func(text: String, cb: Callable, tip: String = ""):
		var b := UITheme.button(text, cb, tip)
		b.add_theme_font_size_override("font_size", 14)
		dm_bar.add_child(b)
	var auto: Dictionary = cs.combat.get("auto", {})
	var cur := cs.creature(cs.current_id())
	if str(auto.get("playing", "")) != "":
		dm_bar.add_child(UITheme.badge("Hraje appka", UISkin.OK))
		add.call("Převzít tah", func(): send.emit("dm.autoplay", {"on": false}), "Zbytek tohohle tahu odehraješ sám")
	elif not cur.is_empty() and str(cur.get("controller", "dm")) == "dm" and not Creature.is_down(cur):
		dm_bar.add_child(UITheme.primary("Zahraj za mě", func(): send.emit("dm.autoplay", {"on": true}), "Appka dohraje tenhle tah: dojde k cíli a zaútočí"))
	add.call("Autopilot", _menu_autopilot, "Která monstra hraje appka sama a jak")
	add.call("Skrytý hod", _dlg_hidden_roll, "Hod za plentou – hráči uvidí jen, že DM hází")
	add.call("Žádost o hod", func(): RollRequest.open_dm_dialog(self, cs, func(t, p): send.emit(t, p)),
		"Hráč hodí na dovednost / záchranu proti skrytému DC")
	add.call("Přidat monstrum", _menu_add_monster, "Vybrat monstrum a kliknout na mapu")
	add.call("Upravit hod", _dlg_edit_roll, "Změnit výsledek posledního hodu (akce se přehraje znovu)")
	add.call("Vrátit akci", func(): send.emit("dm.undo", {}), "Vrátit poslední akci (přehraje log bez ní)")
	add.call("Ukončit tah", func(): send.emit("dm.end_turn", {}), "Ukončit tah tvora na tahu")
	add.call("Mlha", _menu_fog, "Odkrýt / zakrýt části mapy")
	add.call("Světlo", func(): LightMenu.open_map(self, cs.campaign.get("maps", {}).get(str(cs.combat.get("map_id", "")), {}), func(t, p): send.emit(t, p)),
		"Okolní světlo a zdroje na mapě")
	if not cs.combat.get("zones", {}).is_empty():
		add.call("Zrušit oblast", _menu_zones, "Odstranit z mapy oblast kouzla")
	add.call("Nastavení", _menu_settings, "Hody monster, timeout reakcí, kostky hráčů")
	var end := UITheme.danger("Ukončit souboj", func(): _confirm("Opravdu ukončit souboj? HP a zdroje postav se uloží.", func(): send.emit("dm.end_combat", {})))
	dm_bar.add_child(end)


func _confirm(text: String, cb: Callable) -> void:
	var d := ConfirmationDialog.new()
	d.dialog_text = text
	d.ok_button_text = "Ano"
	d.cancel_button_text = "Ne"
	d.confirmed.connect(cb)
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	add_child(d)
	d.popup_centered()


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
	d.popup_centered(Vector2i(420, 0))


func _dlg_hp(cid: String) -> void:
	var c := cs.creature(cid)
	var sp := SpinBox.new()
	sp.min_value = 0
	sp.max_value = 999
	sp.value = int(c.get("hp", 0))
	var tsp := SpinBox.new()
	tsp.min_value = 0
	tsp.max_value = 999
	tsp.value = int(c.get("temp_hp", 0))
	var box := UITheme.vbox([UITheme.label("%s – HP (max %d)" % [str(c.get("name", "")), int(c.get("hp_max", 0))]), sp,
		UITheme.label("Dočasné HP"), tsp])
	_dialog("Upravit HP", box, "Uložit", func():
		if int(sp.value) != int(c.get("hp", 0)):
			send.emit("dm.set_hp", {"creature_id": cid, "hp": int(sp.value)})
		if int(tsp.value) != int(c.get("temp_hp", 0)):
			send.emit("dm.set_temp_hp", {"creature_id": cid, "temp_hp": int(tsp.value)}))


func _menu_conditions(cid: String) -> void:
	var c := cs.creature(cid)
	var m := PopupMenu.new()
	for i in Conditions.ALL.size():
		var cond: String = Conditions.ALL[i]
		var has := Conditions.has(c, cond)
		m.add_check_item(Conditions.label(cond) + ("  (odebrat)" if has else ""), i)
		m.set_item_checked(i, has)
	m.id_pressed.connect(func(id):
		var cond2: String = Conditions.ALL[id]
		send.emit("dm.remove_condition" if Conditions.has(c, cond2) else "dm.add_condition", {"creature_id": cid, "condition": cond2})
		m.queue_free())
	add_child(m)
	m.popup(Rect2i(get_global_mouse_position(), Vector2i(10, 10)))


func _menu_add_monster() -> void:
	# Monster je přes dvě stě: seznam s hledáním podle názvu, druhu nebo CR („cr 5“).
	var find := UITheme.line_edit("hledat: název, druh nebo cr 5")
	find.clear_button_enabled = true
	var list := ItemList.new()
	list.custom_minimum_size = Vector2(0, minf(420.0, UITheme.screen_size().y - 260.0))
	var hidden := CheckBox.new()
	hidden.text = "přidat skrytě"
	var mons: Array = eng.content.all("monsters").filter(func(x): return not bool(x.get("summon", false)))
	mons.sort_custom(func(a, b): return [Ability.cr_value(a.get("cr", "0")), str(a.get("name", ""))] < [Ability.cr_value(b.get("cr", "0")), str(b.get("name", ""))])
	var fill := func(q: String) -> void:
		list.clear()
		q = q.strip_edges().to_lower()
		for x in mons:
			if q == "" or (q.begins_with("cr ") and str(x.get("cr", "")) == q.substr(3).strip_edges()) or str(x.get("name", "")).to_lower().contains(q) or str(x.get("type", "")).to_lower().contains(q):
				var k := list.add_item("%s   CR %s, %s" % [str(x.get("name", "")), str(x.get("cr", "")), str(x.get("type", ""))])
				list.set_item_metadata(k, x["id"])
		if list.item_count > 0:
			list.select(0)
	find.text_changed.connect(fill)
	fill.call("")
	var place := func() -> void:
		if not list.get_selected_items().is_empty():
			var id := str(list.get_item_metadata(list.get_selected_items()[0]))
			_set_mode("dm_place", {"monster_id": id, "name": str(eng.content.monster(id).get("name", id)), "hidden": hidden.button_pressed})
	_dialog("Přidat monstrum", UITheme.vbox([find, list, hidden]), "Umístit na mapu", place)
	var dlg := list.get_window() as ConfirmationDialog
	list.item_activated.connect(func(_i):
		place.call()
		dlg.queue_free())
	find.call_deferred("grab_focus")


func _dlg_hidden_roll() -> void:
	var e := UITheme.line_edit("např. 1d20+3")
	e.text = "1d20"
	var l := UITheme.line_edit("popis (jen pro DM)")
	_dialog("Skrytý hod", UITheme.vbox([UITheme.label("Kostky:"), e, UITheme.label("Popis:"), l]), "Hodit", func():
		send.emit("dm.hidden_roll", {"dice": e.text.strip_edges(), "label": l.text.strip_edges()}))


func _dlg_edit_roll() -> void:
	var last := {}
	for i in range(cs.log.size() - 1, -1, -1):
		var ev: Dictionary = cs.log[i]
		if ev.get("type", "") == "roll" and ev.get("data", {}).has("results"):
			last = ev
			break
	if last.is_empty():
		show_toast("Žádný hod k úpravě.", true)
		return
	var d: Dictionary = last["data"]
	var res: Array = d.get("results", [])
	var spins: Array = []
	var row := HBoxContainer.new()
	for v in res:
		var sp := SpinBox.new()
		sp.min_value = 1
		sp.max_value = 100
		sp.value = int(v)
		spins.append(sp)
		row.add_child(sp)
	var info := "%s: %s %s = %d" % [EventFormat.name_of(cs, str(d.get("roller_id", ""))), EventFormat.ROLL_KIND.get(str(d.get("kind", "")), ""), str(d.get("dice", "")), int(d.get("total", 0))]
	_dialog("Upravit poslední hod", UITheme.vbox([UITheme.label(info), row, UITheme.label("Akce se vrátí a přehraje s novými hodnotami.", 12, UISkin.TEXT_DIM)]), "Uložit", func():
		var nr: Array = []
		for sp2 in spins:
			nr.append(int(sp2.value))
		send.emit("dm.edit_roll", {"roll_id": str(d.get("roll_id", "")), "results": nr}))


func _menu_fog() -> void:
	var m := PopupMenu.new()
	var map: Dictionary = cs.campaign.get("maps", {}).get(str(cs.combat.get("map_id", "")), {})
	m.add_item("Odkrýt celou mapu", 0)
	m.add_item("Zakrýt celou mapu", 1)
	var areas: Array = map.get("areas", [])
	if areas.size() > 0:
		m.add_separator()
	for i in areas.size():
		m.add_item("Odkrýt: %s" % str(areas[i].get("name", "")), 100 + i)
	m.id_pressed.connect(func(id):
		var mid := str(cs.combat.get("map_id", ""))
		if id == 0:
			send.emit("dm.reveal_area", {"map_id": mid, "all": true})
		elif id == 1:
			send.emit("dm.hide_area", {"map_id": mid, "all": true})
		else:
			send.emit("dm.reveal_area", {"map_id": mid, "area_id": str(areas[id - 100].get("id", ""))})
		m.queue_free())
	add_child(m)
	m.popup(Rect2i(get_global_mouse_position(), Vector2i(10, 10)))


func _menu_zones() -> void:
	var m := PopupMenu.new()
	var zs: Array = cs.combat.get("zones", {}).values()
	for i in zs.size():
		m.add_item("%s (%s)" % [str(zs[i]["name"]), EventFormat.name_of(cs, str(zs[i].get("source_id", "")))], i)
	m.id_pressed.connect(func(i): send.emit("dm.remove_zone", {"zone_id": zs[i]["id"]}))
	m.popup_hide.connect(func(): m.queue_free.call_deferred() if is_instance_valid(m) else null)
	add_child(m)
	m.popup(Rect2i(get_global_mouse_position(), Vector2i(10, 10)))


func _menu_settings() -> void:
	var st: Dictionary = cs.combat.get("settings", {})
	var m := PopupMenu.new()
	m.add_check_item("Hody monster veřejně", 0)
	m.set_item_checked(0, bool(st.get("monster_rolls_public", false)))
	m.add_check_item("Monstra na 0 HP jen omráčit", 1)
	m.set_item_checked(1, bool(st.get("knockout_monsters", false)))
	m.add_check_item("Silný vítr (střelba s nevýhodou)", 2)
	m.set_item_checked(m.get_item_index(2), bool(st.get("strong_wind", false)))
	m.add_separator()
	for i in [15, 30, 60]:
		m.add_radio_check_item("Timeout reakcí %d s" % i, 10 + i)
		m.set_item_checked(m.get_item_index(10 + i), int(st.get("reaction_timeout", 30)) == i)
	m.add_separator()
	var users: Array = []
	for uid in cs.campaign.get("members", {}):
		if uid != cs.user_id():
			users.append(uid)
	for i in users.size():
		m.add_item("Vynutit digitální kostky: %s" % cs.member_name(users[i]), 200 + i)
	m.id_pressed.connect(func(id):
		if id == 0:
			send.emit("dm.set_setting", {"key": "monster_rolls_public", "value": not bool(st.get("monster_rolls_public", false))})
		elif id == 1:
			send.emit("dm.set_setting", {"key": "knockout_monsters", "value": not bool(st.get("knockout_monsters", false))})
		elif id == 2:
			send.emit("dm.set_setting", {"key": "strong_wind", "value": not bool(st.get("strong_wind", false))})
		elif id >= 200:
			send.emit("dm.force_digital", {"user_id": users[id - 200]})
		elif id > 10:
			send.emit("dm.set_reaction_timeout", {"seconds": id - 10})
		m.queue_free())
	add_child(m)
	m.popup(Rect2i(get_global_mouse_position(), Vector2i(10, 10)))


# --- Drobnosti -------------------------------------------------------------------------------

func show_banner(t: String) -> void:
	banner.text = t
	banner.modulate.a = 1.0
	_banner_t = 1.6
	banner.reset_size()
	banner.position = Vector2((size.x - banner.size.x) / 2.0, _mid.position.y + 44.0 if _compact() else 70.0)


func show_toast(t: String, err: bool = false) -> void:
	toast.text = t
	toast.add_theme_color_override("font_color", Color(1, 0.55, 0.5) if err else UISkin.TEXT)
	toast.modulate.a = 1.0
	_toast_t = 3.0
	UITheme.place_toast(toast, size, grid.get_rect().end.y + grid.get_parent().position.y - 90.0 if _compact() else size.y - 120.0)


func _process(delta: float) -> void:
	if _banner_t > 0:
		_banner_t -= delta
		banner.modulate.a = clampf(_banner_t / 0.5, 0, 1)
	if _toast_t > 0:
		_toast_t -= delta
		toast.modulate.a = clampf(_toast_t / 0.6, 0, 1)


func _unhandled_key_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and (ev as InputEventKey).keycode == KEY_ESCAPE:
		_set_mode("", {})
