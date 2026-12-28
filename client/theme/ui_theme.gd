# ui_theme.gd – téma UI vytvořené v kódu (paleta „Stůl“ v UISkin). Bez cizích fontů: jediné písmo je vestavěný
# Open Sans SemiBold z Godotu (podporuje českou diakritiku); hierarchii nese velikost, tloušťka (embolden)
# a prostrkání. Varianty tlačítek: výchozí (vedlejší akce), Primary (jedna hlavní akce na obrazovce, pergamen),
# Danger (mazání, ukončení), Ghost (nenápadné), Nav (postranní navigace), Chip (přepínače a filtry).
class_name UITheme
extends RefCounted

# Typografická stupnice (logické px při základu 1600×900)
const SIZE_CAPTION := 13
const SIZE_SMALL := 14
const SIZE_BODY := 16
const SIZE_H3 := 19
const SIZE_H2 := 24
const SIZE_H1 := 32
const SIZE_DISPLAY := 52

const RADIUS := 8          # tlačítka, pole
const RADIUS_CARD := 12    # karty, panely
const RADIUS_DIALOG := 14

static var _body_font: FontVariation
static var _heading_font: FontVariation


static func body_font() -> Font:
	if _body_font == null:
		_body_font = FontVariation.new()
		_body_font.base_font = ThemeDB.fallback_font
		_body_font.variation_embolden = -0.18
	return _body_font


static func heading_font() -> Font:
	if _heading_font == null:
		_heading_font = FontVariation.new()
		_heading_font.base_font = ThemeDB.fallback_font
		_heading_font.variation_embolden = 0.55
		_heading_font.spacing_glyph = 0
	return _heading_font


static func _box(bg: Color, border: Color = Color(0, 0, 0, 0), radius: int = RADIUS, bw: int = 0, pad: int = 12, pad_v: int = -1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.anti_aliasing = true
	s.content_margin_left = pad
	s.content_margin_right = pad
	var pv := pad_v if pad_v >= 0 else maxi(5, pad - 4)
	s.content_margin_top = pv
	s.content_margin_bottom = pv
	return s


static func _focus_ring(radius: int = RADIUS) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.border_color = UISkin.ACCENT
	s.set_border_width_all(2)
	s.set_corner_radius_all(radius + 2)
	s.set_expand_margin_all(2)
	return s


static func _empty() -> StyleBoxEmpty:
	return StyleBoxEmpty.new()


static func _button_kind(t: Theme, kind: String, normal: StyleBoxFlat, hover: StyleBoxFlat, pressed: StyleBoxFlat,
		disabled: StyleBoxFlat, fg: Color, fg_hover: Color, fg_disabled: Color) -> void:
	t.set_stylebox("normal", kind, normal)
	t.set_stylebox("hover", kind, hover)
	t.set_stylebox("pressed", kind, pressed)
	t.set_stylebox("hover_pressed", kind, pressed)
	t.set_stylebox("disabled", kind, disabled)
	t.set_stylebox("focus", kind, _focus_ring(int(normal.corner_radius_top_left)))
	t.set_color("font_color", kind, fg)
	t.set_color("font_hover_color", kind, fg_hover)
	t.set_color("font_pressed_color", kind, fg_hover)
	t.set_color("font_hover_pressed_color", kind, fg_hover)
	t.set_color("font_focus_color", kind, fg)
	t.set_color("font_disabled_color", kind, fg_disabled)


static func _svg(body: String, w: int = 18, h: int = 18, opacity: float = 1.0) -> Texture2D:
	# Ikona z SVG (ostrá při každém měřítku UI – DPITexture se překreslí podle zvětšení).
	var src := "<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 %d %d'><g opacity='%.2f'>%s</g></svg>" % [w, h, w, h, opacity, body]
	return DPITexture.create_from_string(src)


static func _icons(t: Theme) -> void:
	var amber := "#" + UISkin.ACCENT.to_html(false)
	var ink := "#" + UISkin.INK.to_html(false)
	var sunken := "#" + UISkin.SUNKEN.to_html(false)
	var edge := "#7a6e62"
	var box_off := "<rect x='1.5' y='1.5' width='15' height='15' rx='4' fill='%s' stroke='%s' stroke-width='1.5'/>" % [sunken, edge]
	var box_on := "<rect x='1' y='1' width='16' height='16' rx='4' fill='%s'/><path d='M5 9.3l2.7 2.6L13 6.4' fill='none' stroke='%s' stroke-width='2.2' stroke-linecap='round' stroke-linejoin='round'/>" % [amber, ink]
	var rad_off := "<circle cx='9' cy='9' r='7.25' fill='%s' stroke='%s' stroke-width='1.5'/>" % [sunken, edge]
	var rad_on := "<circle cx='9' cy='9' r='8' fill='%s'/><circle cx='9' cy='9' r='3.2' fill='%s'/>" % [amber, ink]
	for kind in ["CheckBox"]:
		t.set_icon("unchecked", kind, _svg(box_off))
		t.set_icon("checked", kind, _svg(box_on))
		t.set_icon("unchecked_disabled", kind, _svg(box_off, 18, 18, 0.4))
		t.set_icon("checked_disabled", kind, _svg(box_on, 18, 18, 0.4))
		t.set_icon("radio_unchecked", kind, _svg(rad_off))
		t.set_icon("radio_checked", kind, _svg(rad_on))
		t.set_icon("radio_unchecked_disabled", kind, _svg(rad_off, 18, 18, 0.4))
		t.set_icon("radio_checked_disabled", kind, _svg(rad_on, 18, 18, 0.4))
	var sw_off := "<rect x='1' y='1' width='36' height='20' rx='10' fill='#3a322b' stroke='%s' stroke-width='1'/><circle cx='11' cy='11' r='7' fill='#a69b8c'/>" % edge
	var sw_on := "<rect x='1' y='1' width='36' height='20' rx='10' fill='%s'/><circle cx='27' cy='11' r='7' fill='%s'/>" % [amber, ink]
	for nm in ["unchecked", "unchecked_mirrored"]:
		t.set_icon(nm, "CheckButton", _svg(sw_off, 38, 22))
		t.set_icon(nm + "_disabled" if not nm.ends_with("mirrored") else "unchecked_disabled_mirrored", "CheckButton", _svg(sw_off, 38, 22, 0.4))
	for nm in ["checked", "checked_mirrored"]:
		t.set_icon(nm, "CheckButton", _svg(sw_on, 38, 22))
		t.set_icon(nm + "_disabled" if not nm.ends_with("mirrored") else "checked_disabled_mirrored", "CheckButton", _svg(sw_on, 38, 22, 0.4))
	var chevron := "<path d='M3 5l4 4 4-4' fill='none' stroke='#a69b8c' stroke-width='1.7' stroke-linecap='round' stroke-linejoin='round'/>"
	t.set_icon("arrow", "OptionButton", _svg(chevron, 14, 14))
	t.set_constant("arrow_margin", "OptionButton", 10)


static func build() -> Theme:
	var t := Theme.new()
	t.default_font = body_font()
	t.default_font_size = SIZE_BODY
	var dim_off := UISkin.TEXT_DIM.darkened(0.3)
	var clear_c := Color(0, 0, 0, 0)
	# Tlačítka – výchozí: vedlejší akce, plná tmavá plocha bez okraje
	_button_kind(t, "Button", _box(UISkin.PANEL_LIGHT, clear_c, RADIUS, 0, 14, 8),
		_box(UISkin.PANEL_LIGHT.lightened(0.08), clear_c, RADIUS, 0, 14, 8), _box(UISkin.PANEL_LIGHT.lightened(0.14), clear_c, RADIUS, 0, 14, 8),
		_box(UISkin.PANEL_LIGHT.darkened(0.25), clear_c, RADIUS, 0, 14, 8), UISkin.TEXT, Color.WHITE, dim_off)
	# Primary – pergamen, tmavé písmo
	t.set_type_variation("Primary", "Button")
	_button_kind(t, "Primary", _box(UISkin.PARCHMENT, clear_c, RADIUS, 0, 18, 9),
		_box(UISkin.PARCHMENT.lightened(0.35), clear_c, RADIUS, 0, 18, 9),
		_box(UISkin.PARCHMENT.darkened(0.12), clear_c, RADIUS, 0, 18, 9),
		_box(UISkin.PANEL_LIGHT.darkened(0.25), clear_c, RADIUS, 0, 18, 9), UISkin.INK, UISkin.INK, dim_off)
	t.set_font("font", "Primary", heading_font())
	# Danger – červený obrys
	t.set_type_variation("Danger", "Button")
	_button_kind(t, "Danger", _box(clear_c, UISkin.DANGER.darkened(0.25), RADIUS, 1, 14, 7),
		_box(Color(UISkin.DANGER, 0.14), UISkin.DANGER, RADIUS, 1, 14, 7),
		_box(Color(UISkin.DANGER, 0.24), UISkin.DANGER, RADIUS, 1, 14, 7),
		_box(clear_c, UISkin.LINE, RADIUS, 1, 14, 7), UISkin.DANGER.lightened(0.1), UISkin.DANGER.lightened(0.3), dim_off)
	# Ghost – jen text, plocha až při najetí
	t.set_type_variation("Ghost", "Button")
	_button_kind(t, "Ghost", _box(clear_c, clear_c, RADIUS, 0, 10, 6),
		_box(UISkin.PANEL_LIGHT, clear_c, RADIUS, 0, 10, 6), _box(UISkin.PANEL_LIGHT.lightened(0.08), clear_c, RADIUS, 0, 10, 6),
		_box(clear_c, clear_c, RADIUS, 0, 10, 6), UISkin.TEXT_DIM, UISkin.TEXT, dim_off)
	# Nav – položka postranní navigace (přepínací); vybraná má jantarovou linku vlevo
	t.set_type_variation("Nav", "Button")
	var nav_sel := _box(UISkin.PANEL_LIGHT, UISkin.ACCENT, RADIUS, 0, 14, 9)
	nav_sel.border_width_left = 3
	_button_kind(t, "Nav", _box(clear_c, clear_c, RADIUS, 0, 14, 9),
		_box(Color(UISkin.PANEL_LIGHT, 0.6), clear_c, RADIUS, 0, 14, 9), nav_sel,
		_box(clear_c, clear_c, RADIUS, 0, 14, 9), UISkin.TEXT_DIM, UISkin.TEXT, dim_off)
	t.set_color("font_pressed_color", "Nav", UISkin.TEXT)
	t.set_color("font_hover_pressed_color", "Nav", UISkin.TEXT)
	t.set_constant("h_separation", "Nav", 10)
	# Chip – zaoblený přepínač (filtry, výběr postav)
	t.set_type_variation("Chip", "Button")
	_button_kind(t, "Chip", _box(clear_c, UISkin.LINE, 99, 1, 12, 4),
		_box(Color(UISkin.PANEL_LIGHT, 0.7), UISkin.LINE.lightened(0.15), 99, 1, 12, 4),
		_box(Color(UISkin.ACCENT, 0.16), UISkin.ACCENT.darkened(0.15), 99, 1, 12, 4),
		_box(clear_c, UISkin.LINE.darkened(0.2), 99, 1, 12, 4), UISkin.TEXT_DIM, UISkin.TEXT, dim_off)
	t.set_color("font_pressed_color", "Chip", UISkin.ACCENT.lightened(0.25))
	t.set_color("font_hover_pressed_color", "Chip", UISkin.ACCENT.lightened(0.35))
	t.set_font_size("font_size", "Chip", SIZE_SMALL)
	# Zaškrtávátka bez plochy (jinak by převzala styl tlačítka)
	for kind in ["CheckBox", "CheckButton"]:
		for st in ["normal", "pressed", "hover_pressed", "disabled"]:
			t.set_stylebox(st, kind, _box(clear_c, clear_c, RADIUS, 0, 4, 4))
		t.set_stylebox("hover", kind, _box(Color(UISkin.PANEL_LIGHT, 0.5), clear_c, RADIUS, 0, 4, 4))
		t.set_stylebox("focus", kind, _focus_ring())
		t.set_color("font_color", kind, UISkin.TEXT)
		t.set_color("font_hover_color", kind, Color.WHITE)
		t.set_color("font_pressed_color", kind, UISkin.TEXT)
		t.set_color("font_hover_pressed_color", kind, Color.WHITE)
		t.set_color("font_focus_color", kind, UISkin.TEXT)
		t.set_color("font_disabled_color", kind, dim_off)
		t.set_constant("h_separation", kind, 8)
	_icons(t)
	# Panely a karty
	t.set_stylebox("panel", "PanelContainer", _box(UISkin.PANEL, UISkin.LINE, RADIUS_CARD, 1, 16, 12))
	t.set_stylebox("panel", "Panel", _box(UISkin.PANEL, UISkin.LINE, RADIUS_CARD, 1))
	t.set_type_variation("Sidebar", "PanelContainer")
	var side := _box(UISkin.PANEL, UISkin.LINE, 0, 0, 14, 16)
	side.border_width_right = 1
	t.set_stylebox("panel", "Sidebar", side)
	t.set_type_variation("Drawer", "PanelContainer")
	var drawer := _box(UISkin.PANEL, UISkin.LINE, 0, 0, 14, 14)
	drawer.border_width_left = 1
	t.set_stylebox("panel", "Drawer", drawer)
	t.set_type_variation("Card", "PanelContainer")
	t.set_stylebox("panel", "Card", _box(UISkin.PANEL, UISkin.LINE, RADIUS_CARD, 1, 12, 12))
	t.set_type_variation("Row", "PanelContainer")
	t.set_stylebox("panel", "Row", _box(UISkin.PANEL, UISkin.LINE, RADIUS_CARD, 1, 18, 14))
	t.set_type_variation("Flat", "PanelContainer")
	t.set_stylebox("panel", "Flat", _box(clear_c, clear_c, 0, 0, 0, 0))
	t.set_type_variation("Bar", "PanelContainer")
	var bar := _box(UISkin.PANEL, UISkin.LINE, 0, 0, 12, 8)
	bar.border_width_bottom = 1
	t.set_stylebox("panel", "Bar", bar)
	t.set_type_variation("BarBottom", "PanelContainer")
	var barb := _box(UISkin.PANEL, UISkin.LINE, 0, 0, 12, 8)
	barb.border_width_top = 1
	t.set_stylebox("panel", "BarBottom", barb)
	t.set_type_variation("Live", "PanelContainer")
	t.set_stylebox("panel", "Live", _box(Color(UISkin.ACCENT, 0.1), Color(UISkin.ACCENT, 0.5), RADIUS_CARD, 1, 12, 10))
	# Okna a vyskakovací nabídky
	var win := _box(UISkin.PANEL, UISkin.LINE, RADIUS_DIALOG, 1, 20, 16)
	win.expand_margin_top = 40
	win.shadow_color = Color(0, 0, 0, 0.45)
	win.shadow_size = 24
	t.set_stylebox("embedded_border", "Window", win)
	t.set_stylebox("embedded_unfocused_border", "Window", win)
	t.set_constant("title_height", "Window", 40)
	t.set_color("title_color", "Window", UISkin.TEXT)
	t.set_font("title_font", "Window", heading_font())
	t.set_font_size("title_font_size", "Window", SIZE_H3)
	t.set_stylebox("panel", "AcceptDialog", _box(UISkin.PANEL, clear_c, RADIUS_DIALOG, 0, 20, 14))
	t.set_constant("buttons_separation", "AcceptDialog", 10)
	t.set_stylebox("panel", "PopupPanel", _box(UISkin.PANEL, UISkin.LINE, RADIUS_CARD, 1, 16, 14))
	t.set_stylebox("panel", "PopupMenu", _box(UISkin.PANEL, UISkin.LINE, RADIUS, 1, 6, 6))
	t.set_stylebox("hover", "PopupMenu", _box(UISkin.PANEL_LIGHT, clear_c, 6, 0, 8, 4))
	t.set_color("font_color", "PopupMenu", UISkin.TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_color("font_disabled_color", "PopupMenu", dim_off)
	t.set_color("font_separator_color", "PopupMenu", UISkin.TEXT_DIM)
	t.set_constant("v_separation", "PopupMenu", 8)
	# Vstupy
	var field := _box(UISkin.SUNKEN, UISkin.LINE, RADIUS, 1, 12, 8)
	var field_focus := _box(UISkin.SUNKEN, UISkin.ACCENT.darkened(0.1), RADIUS, 1, 12, 8)
	for kind in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", kind, field)
		t.set_stylebox("focus", kind, field_focus)
		t.set_stylebox("read_only", kind, _box(Color(UISkin.SUNKEN, 0.5), UISkin.LINE, RADIUS, 1, 12, 8))
		t.set_color("font_color", kind, UISkin.TEXT)
		t.set_color("font_placeholder_color", kind, Color(UISkin.TEXT_DIM, 0.6))
		t.set_color("caret_color", kind, UISkin.ACCENT)
		t.set_color("selection_color", kind, Color(UISkin.ACCENT, 0.3))
		t.set_color("font_selected_color", kind, Color.WHITE)
	t.set_color("background_color", "TextEdit", UISkin.SUNKEN)
	_button_kind(t, "OptionButton", _box(UISkin.SUNKEN, UISkin.LINE, RADIUS, 1, 12, 7),
		_box(UISkin.SUNKEN.lightened(0.04), UISkin.LINE.lightened(0.2), RADIUS, 1, 12, 7),
		_box(UISkin.SUNKEN.lightened(0.06), UISkin.ACCENT.darkened(0.1), RADIUS, 1, 12, 7),
		_box(Color(UISkin.SUNKEN, 0.5), UISkin.LINE, RADIUS, 1, 12, 7), UISkin.TEXT, Color.WHITE, dim_off)
	t.set_stylebox("normal", "MenuButton", _box(clear_c, clear_c, RADIUS, 0, 10, 6))
	t.set_stylebox("hover", "MenuButton", _box(UISkin.PANEL_LIGHT, clear_c, RADIUS, 0, 10, 6))
	t.set_stylebox("pressed", "MenuButton", _box(UISkin.PANEL_LIGHT, clear_c, RADIUS, 0, 10, 6))
	t.set_color("font_color", "MenuButton", UISkin.TEXT)
	t.set_color("font_hover_color", "MenuButton", Color.WHITE)
	# Text
	t.set_color("font_color", "Label", UISkin.TEXT)
	t.set_constant("line_spacing", "Label", 3)
	t.set_color("default_color", "RichTextLabel", UISkin.TEXT)
	t.set_constant("line_separation", "RichTextLabel", 3)
	t.set_stylebox("normal", "RichTextLabel", _box(clear_c, clear_c, 0, 0, 2))
	t.set_font("bold_font", "RichTextLabel", heading_font())
	# Záložky – podtržení místo krabiček
	var tab_sel := _box(clear_c, UISkin.ACCENT, 0, 0, 12, 8)
	tab_sel.border_width_bottom = 2
	t.set_stylebox("tab_selected", "TabContainer", tab_sel)
	t.set_stylebox("tab_unselected", "TabContainer", _box(clear_c, clear_c, 0, 0, 12, 8))
	t.set_stylebox("tab_hovered", "TabContainer", _box(clear_c, clear_c, 0, 0, 12, 8))
	t.set_stylebox("tab_focus", "TabContainer", _focus_ring(4))
	t.set_stylebox("panel", "TabContainer", _box(clear_c, clear_c, 0, 0, 0, 0))
	t.set_stylebox("tabbar_background", "TabContainer", _empty())
	t.set_color("font_selected_color", "TabContainer", UISkin.TEXT)
	t.set_color("font_unselected_color", "TabContainer", UISkin.TEXT_DIM)
	t.set_color("font_hovered_color", "TabContainer", UISkin.TEXT)
	# Seznamy
	t.set_stylebox("panel", "ItemList", _box(UISkin.SUNKEN, UISkin.LINE, RADIUS, 1, 6, 6))
	t.set_stylebox("selected", "ItemList", _box(UISkin.PANEL_LIGHT, clear_c, 6, 0, 6, 4))
	t.set_stylebox("selected_focus", "ItemList", _box(UISkin.PANEL_LIGHT, UISkin.ACCENT, 6, 1, 6, 4))
	t.set_stylebox("hovered", "ItemList", _box(Color(UISkin.PANEL_LIGHT, 0.6), clear_c, 6, 0, 6, 4))
	t.set_color("font_color", "ItemList", UISkin.TEXT)
	t.set_color("font_selected_color", "ItemList", Color.WHITE)
	# Průběh, posuvníky, oddělovače, nápověda
	t.set_stylebox("fill", "ProgressBar", _box(UISkin.ACCENT, clear_c, 4, 0, 0, 0))
	t.set_stylebox("background", "ProgressBar", _box(UISkin.SUNKEN, clear_c, 4, 0, 0, 0))
	for sb in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", sb, _box(clear_c, clear_c, 4, 0, 3, 3))
		t.set_stylebox("grabber", sb, _box(UISkin.LINE, clear_c, 4, 0, 3, 3))
		t.set_stylebox("grabber_highlight", sb, _box(UISkin.LINE.lightened(0.2), clear_c, 4, 0, 3, 3))
		t.set_stylebox("grabber_pressed", sb, _box(UISkin.TEXT_DIM, clear_c, 4, 0, 3, 3))
	var hs := StyleBoxLine.new()
	hs.color = UISkin.LINE
	hs.thickness = 1
	t.set_stylebox("separator", "HSeparator", hs)
	t.set_constant("separation", "HSeparator", 17)
	var vs := StyleBoxLine.new()
	vs.color = UISkin.LINE
	vs.vertical = true
	t.set_stylebox("separator", "VSeparator", vs)
	t.set_stylebox("panel", "TooltipPanel", _box(UISkin.PANEL_LIGHT, UISkin.LINE, RADIUS, 1, 10, 7))
	t.set_color("font_color", "TooltipLabel", UISkin.TEXT)
	t.set_font_size("font_size", "TooltipLabel", SIZE_SMALL)
	t.set_constant("separation", "VBoxContainer", 8)
	t.set_constant("separation", "HBoxContainer", 8)
	t.set_constant("h_separation", "HFlowContainer", 8)
	t.set_constant("v_separation", "HFlowContainer", 8)
	return t


# --- Texty --------------------------------------------------------------------------------------

static func title(text: String, size: int = SIZE_H1) -> Label:
	# Nadpis: silnější řez, pergamenová barva (zlatá zůstává jen pro „teď / vybrané“).
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", heading_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", UISkin.TEXT)
	return l


static func subhead(text: String) -> Label:
	# Nadpis skupiny v hustém panelu (souboj, editory, karta): menší, tlumený, normální velikost písmen.
	var l := title(text, SIZE_BODY - 1)
	l.add_theme_color_override("font_color", UISkin.TEXT_DIM.lightened(0.15))
	return l


static func section_title(text: String, note: String = "") -> Control:
	# Nadpis části stránky: větší písmo, normální velikost písmen; volitelně jednořádkové vysvětlení pod ním.
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.add_child(spacer(10))
	v.add_child(title(text, SIZE_H3))
	if note != "":
		v.add_child(para(note, SIZE_SMALL))
	return v


static func page_header(text: String, note: String = "", actions: Array = []) -> Control:
	# Hlavička stránky: velký nadpis, krátký popis, akce vpravo (hlavní akce poslední).
	var h := HFlowContainer.new()
	h.add_theme_constant_override("h_separation", 10)
	h.add_theme_constant_override("v_separation", 12)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.custom_minimum_size = Vector2(260, 0)
	v.add_child(title(text, SIZE_H1))
	if note != "":
		v.add_child(para(note, SIZE_BODY))
	h.add_child(v)
	for a in actions:
		(a as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(a)
	return h


static func label(text: String, size: int = SIZE_BODY, color: Color = UISkin.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	# Krátké popisky (tlačítkové lišty, hlavičky) se nezalamují – v HBoxu by se jinak lámaly po písmenech.
	if text.length() > 40:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func para(text: String, size: int = SIZE_BODY, color: Color = UISkin.TEXT_DIM, width: int = 0) -> Label:
	# Odstavec, který se vždy zalamuje (volitelně s pevnou šířkou pro dialogy).
	var l := label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if width > 0:
		l.custom_minimum_size = Vector2(width, 0)
	return l


static func badge(text: String, color: Color = UISkin.TEXT_DIM) -> PanelContainer:
	# Malý štítek (role, stav): barevný text na průsvitné ploše téže barvy.
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(Color(color, 0.14), Color(0, 0, 0, 0), 99, 0, 9, 2))
	p.add_child(label(text, SIZE_CAPTION, color.lightened(0.1)))
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return p


static func empty_state(text: String, action_text: String = "", cb: Callable = Callable()) -> Control:
	# Prázdná sekce: co tu bude a jak začít.
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(Color(0, 0, 0, 0), UISkin.LINE, RADIUS_CARD, 1, 20, 18))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.add_child(para(text, SIZE_BODY))
	if action_text != "":
		var b := primary(action_text, cb)
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		v.add_child(b)
	p.add_child(v)
	return p


# --- Tlačítka -----------------------------------------------------------------------------------

static func button(text: String, cb: Callable = Callable(), tooltip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tooltip
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if cb.is_valid():
		b.pressed.connect(cb)
	return b


static func primary(text: String, cb: Callable = Callable(), tooltip: String = "") -> Button:
	var b := button(text, cb, tooltip)
	b.theme_type_variation = "Primary"
	return b


static func danger(text: String, cb: Callable = Callable(), tooltip: String = "") -> Button:
	var b := button(text, cb, tooltip)
	b.theme_type_variation = "Danger"
	return b


static func ghost(text: String, cb: Callable = Callable(), tooltip: String = "") -> Button:
	var b := button(text, cb, tooltip)
	b.theme_type_variation = "Ghost"
	return b


static func chip(text: String, pressed: bool = false, on_toggle: Callable = Callable(), tooltip: String = "") -> Button:
	var b := button(text, Callable(), tooltip)
	b.theme_type_variation = "Chip"
	b.toggle_mode = true
	b.button_pressed = pressed
	if on_toggle.is_valid():
		b.toggled.connect(on_toggle)
	return b


static func playback_controls() -> HBoxContainer:
	var speed := ghost(Juice.speed_label(), Callable(), TranslationServer.translate("Rychlost animací (1×, 2×, vypnuto)"))
	speed.pressed.connect(func():
		Juice.cycle_speed()
		speed.text = Juice.speed_label())
	var on := TranslationServer.translate("Zvuk zap")
	var off := TranslationServer.translate("Zvuk vyp")
	var sound := ghost(on if Juice.sound_on() else off, Callable(), TranslationServer.translate("Zapnout nebo vypnout zvukové efekty"))
	sound.pressed.connect(func(): sound.text = on if Juice.toggle_sound() else off)
	return hbox([speed, sound], 4)


# --- Rozvržení ----------------------------------------------------------------------------------

static func hbox(children: Array = [], sep: int = 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	for c in children:
		h.add_child(c)
	return h


static func vbox(children: Array = [], sep: int = 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	for c in children:
		v.add_child(c)
	return v


static func panel(child: Control, pad: int = -1) -> PanelContainer:
	var p := PanelContainer.new()
	if pad >= 0:
		p.add_theme_stylebox_override("panel", _box(UISkin.PANEL, UISkin.LINE, RADIUS_CARD, 1, pad + 4, pad))
	p.add_child(child)
	return p


static func bar(child: Control, variation: String) -> PanelContainer:
	# Panel přes celou šířku/výšku obrazovky (Bar = horní lišta, BarBottom, Sidebar = vlevo, Drawer = vpravo).
	var p := PanelContainer.new()
	p.theme_type_variation = variation
	p.add_child(child)
	return p


static func margin(child: Control, h: int = 16, v: int = -1) -> MarginContainer:
	var m := MarginContainer.new()
	var vv := v if v >= 0 else h
	m.add_theme_constant_override("margin_left", h)
	m.add_theme_constant_override("margin_right", h)
	m.add_theme_constant_override("margin_top", vv)
	m.add_theme_constant_override("margin_bottom", vv)
	m.add_child(child)
	return m


static func line_edit(placeholder: String = "", secret: bool = false) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.secret = secret
	e.custom_minimum_size = Vector2(220, 38)
	return e


static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


static func spacer(h: int = 8) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


static func screen_size() -> Vector2:
	# Velikost okna v jednotkách UI (pro dialogy a karty, které se na telefonu musí zmenšit).
	var t := Engine.get_main_loop() as SceneTree
	return t.root.get_visible_rect().size if t != null and t.root != null else Vector2(1600, 900)


static func fit(w: float, h: float = 0.0, margin: float = 28.0) -> Vector2:
	# Požadovaný rozměr, nejvýš ale to, co se vejde na obrazovku.
	var s := screen_size()
	return Vector2(minf(w, s.x - margin), minf(h, s.y - margin - 60.0) if h > 0.0 else 0.0)


static func place_toast(l: Label, area: Vector2, y: float) -> void:
	# Hláška uprostřed ve výšce y; delší než obrazovka se zalomí.
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.custom_minimum_size = Vector2.ZERO
	l.reset_size()
	if l.size.x > area.x - 32.0:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(area.x - 32.0, 0)
		l.reset_size()
	l.position = Vector2((area.x - l.size.x) / 2.0, y)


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
