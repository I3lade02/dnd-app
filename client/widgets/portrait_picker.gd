# portrait_picker.gd – dialog pro výběr portrétu: mřížka kulatých náhledů s popisky (doporučené nahoře,
# pod tím ostatní). Volitelně položka „Automaticky“ (prázdné id = výchozí portrét). Vrací id přes on_pick.
class_name PortraitPicker
extends RefCounted


static func open(parent: Node, groups: Array, current: String, db: ContentDB, on_pick: Callable, allow_auto: bool = false) -> void:
	# groups: [[název skupiny, [id…]], …]
	var dlg := AcceptDialog.new()
	dlg.title = "Vybrat portrét"
	dlg.ok_button_text = "Zavřít"
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = UITheme.fit(760, 520)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	sc.add_child(v)
	dlg.add_child(sc)
	var pick := func(id: String):
		on_pick.call(id)
		dlg.queue_free()
	if allow_auto:
		v.add_child(UITheme.button("Automaticky (podle typu)" + (" (vybráno)" if current == "" else ""), pick.bind("")))
	for g in groups:
		var ids: Array = g[1]
		if ids.is_empty():
			continue
		v.add_child(UITheme.label(str(g[0]), 15, UISkin.TEXT_DIM))
		var grid := GridContainer.new()
		grid.columns = clampi(int((sc.custom_minimum_size.x - 12.0) / 124.0), 2, 6)
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 8)
		for id in ids:
			var cell := VBoxContainer.new()
			cell.custom_minimum_size = Vector2(116, 0)
			var b := Button.new()
			b.custom_minimum_size = Vector2(104, 104)
			b.tooltip_text = UISkin.portrait_label(str(id), db)
			b.pressed.connect(pick.bind(str(id)))
			if str(id) == current:
				b.add_theme_stylebox_override("normal", _selected_box())
			var pv := PortraitView.make(str(id), 92, UISkin.ACCENT if str(id) == current else Color(0.3, 0.3, 0.34))
			pv.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pv.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
			b.add_child(pv)
			cell.add_child(b)
			var l := UITheme.label(UISkin.portrait_label(str(id), db), 12, UISkin.TEXT_DIM)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size = Vector2(110, 0)
			cell.add_child(l)
			grid.add_child(cell)
		v.add_child(grid)
	dlg.confirmed.connect(dlg.queue_free)
	dlg.canceled.connect(dlg.queue_free)
	parent.add_child(dlg)
	dlg.popup_centered()


static func pc_groups(species: String, klass: String) -> Array:
	# Doporučené pro rasu a povolání, pak stejná rasa, pak ostatní postavy.
	var all := UISkin.portraits_with_prefix("pc_")
	var best := all.filter(func(id): return str(id).begins_with("pc_%s_%s_" % [species, CharacterBuilder.portrait_class(klass)]))
	var same := all.filter(func(id): return str(id).begins_with("pc_%s_" % species) and not best.has(id))
	var rest := all.filter(func(id): return not best.has(id) and not same.has(id))
	return [["Doporučené", best], ["Stejná rasa", same], ["Ostatní postavy", rest]]


static func all_groups() -> Array:
	return [["Monstra", UISkin.portraits_with_prefix("m_")], ["NPC", UISkin.portraits_with_prefix("npc_")],
		["Postavy", UISkin.portraits_with_prefix("pc_")]]


static func _selected_box() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.3, 0.24, 0.1)
	sb.set_corner_radius_all(6)
	sb.set_border_width_all(2)
	sb.border_color = UISkin.ACCENT
	return sb
