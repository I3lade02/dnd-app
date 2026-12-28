# table_screen.gd – režim stolu (?view=table / --view=table): celá obrazovka s mapou z pohledu hráčů pro TV
# při hře naživo. Ukazuje souboj (s iniciativou a animacemi) nebo průzkum; texty k přečtení velkým písmem.
# Server posílá stejný filtrovaný pohled jako hráči bez postav (nic skrytého).
class_name TableScreen
extends Control

signal back

var cs: ClientState
var grid: GridView
var player: EventPlayer
var dice: DicePopup
var init_bar: InitiativeBar
var title_l: Label
var wait_l: Label
var read_panel: PanelContainer
var read_text: Label
var read_box: VBoxContainer
var _read_img: TextureRect = null
var _read_t := 0.0
var _mode := ""


func setup(state: ClientState) -> void:
	cs = state
	_build()
	cs.changed.connect(_on_changed)
	cs.live_events.connect(_on_events)
	_on_changed()


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var top := HBoxContainer.new()
	top.add_child(UITheme.ghost("‹ Kampaně", func(): back.emit(), "Zpět na seznam kampaní"))
	title_l = UITheme.title("", 26)
	title_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_l.custom_minimum_size.x = 200
	top.add_child(title_l)
	init_bar = InitiativeBar.new()
	init_bar.cs = cs
	init_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	init_bar.alignment = BoxContainer.ALIGNMENT_END
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = 42
	scroll.add_child(init_bar)
	top.add_child(scroll)
	top.add_child(UITheme.playback_controls())
	root.add_child(UITheme.bar(top, "Bar"))
	grid = GridView.new()
	grid.cs = cs
	grid.as_player = true
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(grid)
	wait_l = UITheme.title("Čeká se, až DM otevře mapu…", 30)
	wait_l.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	wait_l.grow_horizontal = Control.GROW_DIRECTION_BOTH
	wait_l.grow_vertical = Control.GROW_DIRECTION_BOTH
	wait_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(wait_l)
	dice = DicePopup.new()
	add_child(dice)
	dice.visible = false
	player = EventPlayer.new()
	player.grid = grid
	player.dice = dice
	player.cs = cs
	add_child(player)
	read_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.07, 0.06, 0.92)
	sb.border_color = UISkin.ACCENT
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 30
	sb.content_margin_right = 30
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	read_panel.add_theme_stylebox_override("panel", sb)
	read_text = Label.new()
	read_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	read_text.add_theme_font_size_override("font_size", 30)
	read_text.add_theme_color_override("font_color", Color(0.96, 0.92, 0.8))
	read_box = VBoxContainer.new()
	read_box.add_theme_constant_override("separation", 16)
	read_box.add_child(read_text)
	read_panel.add_child(read_box)
	read_panel.visible = false
	read_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(read_panel)


func _process(delta: float) -> void:
	if read_panel.visible:
		# Velikost až po rozložení textu (autowrap potřebuje šířku).
		read_panel.size = read_panel.get_combined_minimum_size()
		read_panel.position = Vector2((size.x - read_panel.size.x) / 2.0, size.y - read_panel.size.y - 40)
	if _read_t > 0.0:
		_read_t -= delta
		read_panel.modulate.a = clampf(_read_t, 0.0, 1.0)
		if _read_t <= 0.0:
			read_panel.visible = false


func _on_changed() -> void:
	var mode := "combat" if cs.in_combat() else ("explore" if cs.exploring() else "")
	if mode != _mode:
		_mode = mode
		player.clear()
	match mode:
		"combat":
			grid.source = {}
			var m: Dictionary = cs.campaign.get("maps", {}).get(str(cs.combat.get("map_id", "")), {})
			title_l.text = str(m.get("name", ""))
		"explore":
			grid.source = cs.explore_view()
			title_l.text = str(cs.campaign.get("maps", {}).get(str(cs.explore.get("map_id", "")), {}).get("name", ""))
		_:
			grid.source = {}
			title_l.text = str(cs.campaign.get("name", ""))
	wait_l.visible = mode == ""
	grid.visible = mode != ""
	init_bar.rebuild()
	if mode != "":
		grid.sync_from_state()


func _on_events(evs: Array) -> void:
	for e in evs:
		if e.get("type", "") == Exploration.HANDOUT_SENT:
			var h: Dictionary = e.get("data", {}).get("handout", {})
			if str(h.get("to", "")) == "":
				_show_read(h)


func _show_read(h: Dictionary) -> void:
	var t := str(h.get("text", ""))
	if str(h.get("title", "")) != "":
		t = str(h["title"]) + "\n\n" + t
	if _read_img != null and is_instance_valid(_read_img):
		_read_img.queue_free()
	_read_img = null
	if h.get("image") is Dictionary:
		_read_img = HandoutView.image_view(h["image"], Vector2(size.x * 0.7, size.y * 0.6))
		read_box.add_child(_read_img)
		read_box.move_child(_read_img, 0)
	read_text.text = t.strip_edges()
	read_text.custom_minimum_size = Vector2(minf(size.x * 0.7, 1100), 0)
	read_panel.visible = true
	read_panel.modulate.a = 1.0
	_read_t = (30.0 if _read_img != null else 12.0) + t.length() / 15.0
