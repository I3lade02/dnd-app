# roll_request.gd – „Žádost o hod“: dialog DM (postava, dovednost/záchrana/vlastnost, skryté DC, výhoda) a panel
# hráče, kterému žádost přišla (hodit digitálně, nebo zadat výsledek fyzické kostky).
class_name RollRequest
extends RefCounted


static func key_options() -> Array:
	# [{id: "skill:perception", name}] – dovednosti, záchrany a vlastnosti
	var out: Array = []
	var sk: Array = Ability.SKILLS.keys()
	sk.sort()
	for s in sk:
		out.append({"id": "skill:" + s, "name": "%s (%s)" % [Ability.SKILL_NAMES[s], Ability.ABILITY_NAMES[Ability.SKILLS[s]]]})
	for a in Ability.ABILITIES:
		out.append({"id": "save:" + a, "name": "Záchrana: %s" % Ability.ABILITY_NAMES[a]})
	for a in Ability.ABILITIES:
		out.append({"id": "ability:" + a, "name": "Ověření: %s" % Ability.ABILITY_NAMES[a]})
	return out


static func label_of(kind: String, key: String) -> String:
	match kind:
		"skill": return str(Ability.SKILL_NAMES.get(key, key))
		"save": return "záchrana %s" % str(Ability.ABILITY_NAMES.get(key, key))
		_: return "ověření %s" % str(Ability.ABILITY_NAMES.get(key, key))


static func open_dm_dialog(parent: Control, cs: ClientState, send: Callable) -> void:
	var chars: Array = []
	for chid in cs.campaign.get("characters", {}):
		var ch: Dictionary = cs.campaign["characters"][chid]
		if bool(ch.get("approved", false)) and not bool(ch.get("dead", false)):
			chars.append(ch)
	chars.sort_custom(func(a, b): return str(a.get("owner_user_id", "")) > str(b.get("owner_user_id", "")))
	var who := OptionButton.new()
	for ch in chars:
		var owner := str(ch.get("owner_user_id", ""))
		who.add_item("%s%s" % [str(ch.get("name", "")), (" – " + cs.member_name(owner)) if owner != "" else " (volná, hodí DM)"])
	var what := OptionButton.new()
	var opts := key_options()
	for o in opts:
		what.add_item(o["name"])
	what.select(opts.map(func(o): return o["id"]).find("skill:perception"))
	var dc := SpinBox.new()
	dc.min_value = 1
	dc.max_value = 40
	dc.value = 12
	var adv := OptionButton.new()
	for a in ["bez výhody", "výhoda", "nevýhoda"]:
		adv.add_item(a)
	var lbl := UITheme.line_edit("popis pro hráče (nepovinné)")
	var box := UITheme.vbox([UITheme.label("Postava:"), who, UITheme.label("Hod:"), what, UITheme.label("DC (hráč ho neuvidí):"), dc,
		adv, lbl])
	var d := ConfirmationDialog.new()
	d.title = "Žádost o hod"
	d.ok_button_text = "Požádat"
	d.cancel_button_text = "Zrušit"
	d.add_child(box)
	d.confirmed.connect(func():
		if chars.is_empty():
			return
		var parts: PackedStringArray = str(opts[what.selected]["id"]).split(":")
		send.call("dm.request_roll", {"char_id": chars[who.selected]["id"], "kind": parts[0], "key": parts[1], "dc": int(dc.value),
			"label": lbl.text.strip_edges(), "adv": ["none", "adv", "dis"][adv.selected]}))
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	parent.add_child(d)
	d.popup_centered(Vector2i(420, 0))


static func build_player_panel(req: Dictionary, physical: bool, send: Callable) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.11, 0.1, 0.97)
	sb.border_color = UISkin.ACCENT2
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	p.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	v.add_child(UITheme.title("DM žádá o hod", 22))
	var t := "%s: %s" % [str(req.get("char_name", "")), label_of(str(req.get("kind", "")), str(req.get("key", "")))]
	if str(req.get("adv", "none")) == "adv":
		t += " (výhoda)"
	elif str(req.get("adv", "none")) == "dis":
		t += " (nevýhoda)"
	var l := UITheme.label(t, 17)
	v.add_child(l)
	if str(req.get("label", "")) != "":
		var l2 := UITheme.label(str(req["label"]), 14, UISkin.TEXT_DIM)
		l2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l2.custom_minimum_size = Vector2(380, 0)
		v.add_child(l2)
	var rid := str(req.get("id", ""))
	var roll_b := UITheme.button("Hodit (d20)", func(): send.call(Protocol.ROLL_REQUEST_ANSWER, {"req_id": rid}))
	roll_b.custom_minimum_size = Vector2(0, 40)
	v.add_child(roll_b)
	var sp := SpinBox.new()
	sp.min_value = 1
	sp.max_value = 20
	sp.value = 10
	sp.prefix = "d20:"
	var row := UITheme.hbox([UITheme.label("Fyzická kostka:", 14), sp, UITheme.button("Zadat", func():
		send.call(Protocol.ROLL_REQUEST_ANSWER, {"req_id": rid, "result": int(sp.value)}))])
	v.add_child(row)
	if physical:
		roll_b.text = "Hodit digitálně"
	return p
