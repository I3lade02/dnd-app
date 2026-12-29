# initiative_bar.gd – pořadí iniciativy nahoře: jméno + hodnota, aktivní zvýrazněný, mrtví šedě.
# DM může vybraného posunout šipkami (dm.reorder_initiative).
class_name InitiativeBar
extends HBoxContainer

signal creature_clicked(cid: String)
signal reorder(order: Array)

var cs: ClientState
var selected := ""
var current_button: Button = null       # kdo je na tahu (obrazovka k němu lištu posune)


func _ready() -> void:
	add_theme_constant_override("separation", 6)


func rebuild() -> void:
	UITheme.clear(self)
	current_button = null
	if cs == null or not cs.in_combat():
		return
	var rl := UITheme.title("Kolo %d" % int(cs.combat.get("round", 0)), UITheme.SIZE_H3)
	rl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(UITheme.margin(rl, 6, 0))
	var order: Array = cs.combat.get("order", [])
	for cid in order:
		var c := cs.creature(cid)
		if c.is_empty():
			continue
		var b := Button.new()
		var init = cs.combat.get("initiative", {}).get(cid, {})
		var total := int(init.get("total", 0)) if init is Dictionary else int(init)
		var nm := str(c.get("name", cid))
		var current: bool = cid == cs.current_id()
		var auto: bool = cs.combat.get("auto", {}).get("on", {}).has(cid) and not Creature.is_dead(c)
		b.text = "%s  %d%s" % [nm, total, "  auto" if auto else ""]
		b.tooltip_text = "%s – iniciativa %d%s" % [nm, total, " (na tahu)" if current else ""]
		b.add_theme_font_size_override("font_size", UITheme.SIZE_SMALL)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.custom_minimum_size = Vector2(0, 40)
		var col := UISkin.token_color(c)
		var dead := Creature.is_dead(c)
		var sb := StyleBoxFlat.new()
		sb.bg_color = UISkin.PANEL_LIGHT.lightened(0.06) if current else UISkin.PANEL_LIGHT.darkened(0.15)
		sb.border_color = UISkin.ACCENT if current else col.darkened(0.1)
		sb.set_border_width_all(2 if current else 0)
		sb.border_width_bottom = 3 if not current else 2
		sb.set_corner_radius_all(UITheme.RADIUS)
		sb.anti_aliasing = true
		var has_por := UISkin.portrait_texture(str(c.get("portrait", ""))) != null
		sb.content_margin_left = 40 if has_por else 12
		sb.content_margin_right = 12
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4
		if dead:
			sb.bg_color = Color(UISkin.PANEL_LIGHT, 0.5)
			sb.border_color = UISkin.LINE
			b.add_theme_color_override("font_color", UISkin.TEXT_DIM.darkened(0.3))
		else:
			b.add_theme_color_override("font_color", UISkin.TEXT if current else UISkin.TEXT_DIM.lightened(0.2))
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		if current:
			current_button = b
			b.add_theme_font_override("font", UITheme.heading_font())
		if bool(c.get("hidden", false)):
			sb.bg_color.a = 0.45
		if cid == selected:
			sb.border_color = Color.WHITE if not current else UISkin.ACCENT
			sb.set_border_width_all(2)
		if has_por:
			var pv := PortraitView.make(str(c["portrait"]), 28, col)
			pv.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pv.position = Vector2(7, 6)
			pv.size = Vector2(28, 28)
			pv.modulate = Color(0.45, 0.45, 0.45) if dead else Color.WHITE
			b.add_child(pv)
		var sb_h := sb.duplicate() as StyleBoxFlat
		sb_h.bg_color = sb.bg_color.lightened(0.06)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb_h)
		b.add_theme_stylebox_override("pressed", sb_h)
		b.pressed.connect(func():
			selected = cid
			creature_clicked.emit(cid)
			rebuild())
		add_child(b)
	if cs.is_dm() and selected != "" and order.has(selected):
		add_child(UITheme.ghost("‹ Dřív", func(): _move(-1), "Posunout vybraného tvora v pořadí dřív"))
		add_child(UITheme.ghost("Později ›", func(): _move(1), "Posunout vybraného tvora v pořadí později"))


func _move(dir: int) -> void:
	var order: Array = cs.combat.get("order", []).duplicate()
	var i := order.find(selected)
	var j := i + dir
	if i < 0 or j < 0 or j >= order.size():
		return
	order[i] = order[j]
	order[j] = selected
	reorder.emit(order)
