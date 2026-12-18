# initiative_bar.gd – pořadí iniciativy nahoře: jméno + hodnota, aktivní zvýrazněný, mrtví šedě.
# DM může vybraného posunout šipkami (dm.reorder_initiative).
class_name InitiativeBar
extends HBoxContainer

signal creature_clicked(cid: String)
signal reorder(order: Array)

var cs: ClientState
var selected := ""


func _ready() -> void:
	add_theme_constant_override("separation", 4)


func rebuild() -> void:
	UITheme.clear(self)
	if cs == null or not cs.in_combat():
		return
	var rl := UITheme.label("Kolo %d" % int(cs.combat.get("round", 0)), 16, UISkin.ACCENT)
	add_child(rl)
	var order: Array = cs.combat.get("order", [])
	for cid in order:
		var c := cs.creature(cid)
		if c.is_empty():
			continue
		var b := Button.new()
		var init = cs.combat.get("initiative", {}).get(cid, {})
		var total := int(init.get("total", 0)) if init is Dictionary else int(init)
		var nm := str(c.get("name", cid))
		b.text = "%s %d" % [nm, total]
		b.add_theme_font_size_override("font_size", 13)
		var col := UISkin.token_color(c)
		var sb := StyleBoxFlat.new()
		sb.bg_color = col.darkened(0.55)
		sb.border_color = UISkin.ACCENT if cid == cs.current_id() else col.darkened(0.2)
		sb.set_border_width_all(3 if cid == cs.current_id() else 1)
		sb.set_corner_radius_all(5)
		var has_por := UISkin.portrait_texture(str(c.get("portrait", ""))) != null
		sb.content_margin_left = 30 if has_por else 8
		sb.content_margin_right = 8
		sb.content_margin_top = 3
		sb.content_margin_bottom = 3
		if Creature.is_dead(c):
			sb.bg_color = Color(0.15, 0.15, 0.16)
			b.add_theme_color_override("font_color", Color(0.45, 0.45, 0.45))
		if bool(c.get("hidden", false)):
			sb.bg_color.a = 0.5
		if cid == selected:
			sb.border_color = Color.WHITE
		if has_por:
			var pv := PortraitView.make(str(c["portrait"]), 22, col)
			pv.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pv.position = Vector2(4, 2)
			pv.size = Vector2(22, 22)
			pv.modulate = Color(0.5, 0.5, 0.5) if Creature.is_dead(c) else Color.WHITE
			b.add_child(pv)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.add_theme_stylebox_override("pressed", sb)
		b.pressed.connect(func():
			selected = cid
			creature_clicked.emit(cid)
			rebuild())
		add_child(b)
	if cs.is_dm() and selected != "" and order.has(selected):
		add_child(UITheme.button("«", func(): _move(-1), "Posunout dřív"))
		add_child(UITheme.button("»", func(): _move(1), "Posunout později"))


func _move(dir: int) -> void:
	var order: Array = cs.combat.get("order", []).duplicate()
	var i := order.find(selected)
	var j := i + dir
	if i < 0 or j < 0 or j >= order.size():
		return
	order[i] = order[j]
	order[j] = selected
	reorder.emit(order)
