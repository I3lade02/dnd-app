# ui_theme.gd – téma UI vytvořené v kódu (tmavé panely, zlaté akcenty, velikosti písma). Bez cizích fontů:
# používá výchozí font Godotu (podporuje českou diakritiku).
class_name UITheme
extends RefCounted


static func _box(bg: Color, border: Color = Color(0, 0, 0, 0), radius: int = 6, bw: int = 0, pad: int = 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = maxi(4, pad - 3)
	s.content_margin_bottom = maxi(4, pad - 3)
	return s


static func build() -> Theme:
	var t := Theme.new()
	t.default_font_size = 15
	# Tlačítka
	t.set_stylebox("normal", "Button", _box(Color(0.22, 0.23, 0.28), Color(0.32, 0.33, 0.4), 6, 1))
	t.set_stylebox("hover", "Button", _box(Color(0.28, 0.29, 0.35), UISkin.ACCENT.darkened(0.2), 6, 1))
	t.set_stylebox("pressed", "Button", _box(Color(0.36, 0.3, 0.18), UISkin.ACCENT, 6, 1))
	t.set_stylebox("disabled", "Button", _box(Color(0.16, 0.16, 0.19), Color(0.22, 0.22, 0.26), 6, 1))
	t.set_stylebox("focus", "Button", _box(Color(0, 0, 0, 0), UISkin.ACCENT.darkened(0.3), 6, 1))
	t.set_color("font_color", "Button", UISkin.TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(0.45, 0.45, 0.47))
	# Panely
	t.set_stylebox("panel", "PanelContainer", _box(UISkin.PANEL, Color(0.24, 0.25, 0.3), 8, 1, 10))
	t.set_stylebox("panel", "Panel", _box(UISkin.PANEL, Color(0.24, 0.25, 0.3), 8, 1))
	t.set_stylebox("panel", "PopupPanel", _box(UISkin.PANEL_LIGHT, UISkin.ACCENT.darkened(0.3), 8, 1, 12))
	t.set_stylebox("panel", "PopupMenu", _box(UISkin.PANEL_LIGHT, UISkin.ACCENT.darkened(0.3), 6, 1, 6))
	t.set_stylebox("panel", "AcceptDialog", _box(UISkin.PANEL_LIGHT, UISkin.ACCENT.darkened(0.3), 8, 1, 12))
	# Vstupy
	t.set_stylebox("normal", "LineEdit", _box(Color(0.1, 0.11, 0.13), Color(0.3, 0.31, 0.36), 5, 1))
	t.set_stylebox("focus", "LineEdit", _box(Color(0.1, 0.11, 0.13), UISkin.ACCENT, 5, 1))
	t.set_color("font_color", "LineEdit", UISkin.TEXT)
	t.set_stylebox("normal", "TextEdit", _box(Color(0.1, 0.11, 0.13), Color(0.3, 0.31, 0.36), 5, 1))
	t.set_stylebox("normal", "OptionButton", _box(Color(0.22, 0.23, 0.28), Color(0.32, 0.33, 0.4), 6, 1))
	t.set_stylebox("hover", "OptionButton", _box(Color(0.28, 0.29, 0.35), UISkin.ACCENT.darkened(0.2), 6, 1))
	t.set_stylebox("normal", "SpinBox", _box(Color(0.1, 0.11, 0.13), Color(0.3, 0.31, 0.36), 5, 1))
	t.set_color("font_color", "Label", UISkin.TEXT)
	t.set_color("default_color", "RichTextLabel", UISkin.TEXT)
	t.set_stylebox("normal", "RichTextLabel", _box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0, 2))
	t.set_stylebox("panel", "TabContainer", _box(UISkin.PANEL, Color(0.24, 0.25, 0.3), 6, 1))
	t.set_stylebox("tab_selected", "TabContainer", _box(Color(0.25, 0.22, 0.16), UISkin.ACCENT, 5, 1))
	t.set_stylebox("tab_unselected", "TabContainer", _box(Color(0.17, 0.18, 0.21), Color(0.25, 0.26, 0.3), 5, 1))
	t.set_stylebox("tab_hovered", "TabContainer", _box(Color(0.22, 0.22, 0.26), UISkin.ACCENT.darkened(0.3), 5, 1))
	t.set_stylebox("normal", "ItemList", _box(Color(0.1, 0.11, 0.13), Color(0.25, 0.26, 0.3), 5, 1))
	t.set_stylebox("panel", "ItemList", _box(Color(0.1, 0.11, 0.13), Color(0.25, 0.26, 0.3), 5, 1))
	t.set_stylebox("fill", "ProgressBar", _box(UISkin.ACCENT, Color(0, 0, 0, 0), 4, 0, 0))
	t.set_stylebox("background", "ProgressBar", _box(Color(0.1, 0.1, 0.12), Color(0, 0, 0, 0), 4, 0, 0))
	t.set_stylebox("panel", "TooltipPanel", _box(Color(0.08, 0.08, 0.1, 0.96), UISkin.ACCENT.darkened(0.3), 5, 1))
	t.set_color("font_color", "TooltipLabel", UISkin.TEXT)
	t.set_constant("separation", "VBoxContainer", 6)
	t.set_constant("separation", "HBoxContainer", 6)
	return t


static func title(text: String, size: int = 26) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", UISkin.ACCENT)
	return l


static func label(text: String, size: int = 15, color: Color = UISkin.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	# Krátké popisky (tlačítkové lišty, hlavičky) se nezalamují – v HBoxu by se jinak lámaly po písmenech.
	if text.length() > 40:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, cb: Callable = Callable(), tooltip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tooltip
	if cb.is_valid():
		b.pressed.connect(cb)
	return b


static func playback_controls() -> HBoxContainer:
	var speed := button(Juice.speed_label(), Callable(), TranslationServer.translate("Rychlost animací (1×, 2×, vypnuto)"))
	speed.pressed.connect(func():
		Juice.cycle_speed()
		speed.text = Juice.speed_label())
	var on := TranslationServer.translate("Zvuk zap")
	var off := TranslationServer.translate("Zvuk vyp")
	var sound := button(on if Juice.sound_on() else off, Callable(), TranslationServer.translate("Zapnout nebo vypnout zvukové efekty"))
	sound.pressed.connect(func(): sound.text = on if Juice.toggle_sound() else off)
	return hbox([speed, sound])


static func hbox(children: Array = [], sep: int = 6) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	for c in children:
		h.add_child(c)
	return h


static func vbox(children: Array = [], sep: int = 6) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	for c in children:
		v.add_child(c)
	return v


static func panel(child: Control, pad: int = 10) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_child(child)
	return p


static func line_edit(placeholder: String = "", secret: bool = false) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.secret = secret
	e.custom_minimum_size = Vector2(220, 34)
	return e


static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


static func spacer(h: int = 8) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


static func expand(c: Control) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


static func editing_inside(node: Control) -> bool:
	# Píše uživatel právě do textového pole uvnitř node? (Pak se panel nepřestavuje, aby se neztratil text.)
	if not node.is_inside_tree():
		return false
	var f := node.get_viewport().gui_get_focus_owner()
	return f != null and (f is TextEdit or f is LineEdit) and node.is_ancestor_of(f) and not f.has_meta("search")


static func can_rebuild_now(node: Control) -> bool:
	# Odloženou přestavbu panelu provést až ve chvíli, kdy uživatel nepíše a nedrží tlačítko myši (jinak by se
	# ztratilo kliknutí na tlačítko, které se mezitím přestavbou zničí).
	return not editing_inside(node) and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
