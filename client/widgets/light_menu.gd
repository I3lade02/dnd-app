# light_menu.gd – ovládání světla ve hře: řádek čipů „Světlo“ pro postavu (hráč i DM), nabídka světla pro libovolný
# token a nabídka DM pro osvětlení mapy (okolní světlo a zapínání zdrojů). Posílá char.light / dm.light.
class_name LightMenu
extends RefCounted


static func char_row(cs: ClientState, db: ContentDB, ch: Dictionary, send: Callable) -> Control:
	# Světla, která postava může nést; vybrané svítí. Null, když nemá co rozsvítit.
	var kinds := CharacterBuilder.light_kinds(ch, db)
	var cur := str(ch.get("light", ""))
	if kinds.is_empty() and cur == "":
		return null
	var row := HFlowContainer.new()
	row.add_child(UITheme.label("Světlo:", 13, UISkin.TEXT_DIM))
	if cur != "" and not kinds.has(cur):
		kinds.append(cur)
	for k in kinds:
		var s: Dictionary = LightMap.SOURCES[k]
		var chip := UITheme.chip(str(s["name"]), cur == k, func(on):
			send.call(Protocol.CHAR_LIGHT, {"char_id": str(ch.get("id", "")), "kind": k if on else ""}),
			"Jasno %d stop, šero do %d stop" % [int(s["bright"]), int(s["dim"])])
		chip.add_theme_font_size_override("font_size", 13)
		row.add_child(chip)
	return row


static func _popup(owner: Control, m: PopupMenu) -> void:
	m.popup_hide.connect(func(): m.queue_free.call_deferred() if is_instance_valid(m) else null)
	owner.add_child(m)
	m.popup(Rect2i(owner.get_global_mouse_position(), Vector2i(10, 10)))


static func open_token(owner: Control, current: String, on_pick: Callable) -> void:
	# DM: jaké světlo nese token (tvor, NPC).
	var m := PopupMenu.new()
	m.add_radio_check_item("Bez světla", 0)
	m.set_item_checked(0, current == "")
	for i in LightMap.CARRIED.size():
		var k: String = LightMap.CARRIED[i]
		var s: Dictionary = LightMap.SOURCES[k]
		m.add_radio_check_item("%s (%d / %d stop)" % [str(s["name"]), int(s["bright"]), int(s["dim"])], i + 1)
		m.set_item_checked(i + 1, current == k)
	m.id_pressed.connect(func(id): on_pick.call("" if id == 0 else LightMap.CARRIED[id - 1]))
	_popup(owner, m)


static func open_map(owner: Control, map: Dictionary, send: Callable) -> void:
	# DM: okolní světlo a zdroje mapy.
	var l := LightMap.normalize(map.get("light"))
	var mid := str(map.get("id", ""))
	var m := PopupMenu.new()
	m.add_separator("Okolní světlo")
	var amb: Array = LightMap.AMBIENT.keys()
	for i in amb.size():
		m.add_radio_check_item(str(LightMap.AMBIENT_NAMES[amb[i]]), i)
		m.set_item_checked(m.get_item_index(i), l["ambient"] == amb[i])
	if l["sources"].size() > 0:
		m.add_separator("Světla na mapě" + (" (projeví se v šeru a tmě)" if l["ambient"] == "bright" else ""))
	for i in mini(l["sources"].size(), 40):
		var s: Dictionary = l["sources"][i]
		m.add_check_item("%s (%d, %d)" % [str(s["name"]) if str(s["name"]) != "" else "Světlo", floori(s["pos"][0]), floori(s["pos"][1])], 100 + i)
		m.set_item_checked(m.get_item_index(100 + i), bool(s["on"]))
	m.id_pressed.connect(func(id):
		if id < 100:
			send.call("dm.light", {"map_id": mid, "ambient": amb[id]})
		else:
			send.call("dm.light", {"map_id": mid, "source_id": l["sources"][id - 100]["id"], "on": not bool(l["sources"][id - 100]["on"])}))
	_popup(owner, m)
