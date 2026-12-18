# handout_view.gd – handouty: okno s textem pro hráče (dopis, text k přečtení) a dialog DM pro odeslání
# všem nebo jen jednomu hráči (šeptání).
class_name HandoutView
extends RefCounted


static func show_handout(parent: Node, h: Dictionary) -> void:
	var d := AcceptDialog.new()
	d.title = "Text k přečtení" if str(h.get("kind", "")) == "read_aloud" else "Handout"
	d.ok_button_text = "Zavřít"
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	if str(h.get("title", "")) != "":
		v.add_child(UITheme.title(str(h["title"]), 22))
	var body := RichTextLabel.new()
	body.bbcode_enabled = false
	body.text = str(h.get("text", ""))
	body.fit_content = true
	body.scroll_active = false
	body.custom_minimum_size = Vector2(460, 0)
	body.add_theme_font_size_override("normal_font_size", 18)
	if str(h.get("kind", "")) == "read_aloud":
		body.add_theme_color_override("default_color", Color(0.95, 0.9, 0.75))
	v.add_child(body)
	if str(h.get("to", "")) != "":
		v.add_child(UITheme.label("(jen pro tebe)", 13, UISkin.TEXT_DIM))
	d.add_child(v)
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	parent.add_child(d)
	d.popup_centered(Vector2i(520, 0))


static func open_send_dialog(parent: Node, cs: ClientState, send: Callable, title: String = "", text: String = "") -> void:
	var to := OptionButton.new()
	to.add_item("Všem hráčům")
	to.set_item_metadata(0, "")
	for uid in cs.campaign.get("members", {}):
		if uid == cs.user_id():
			continue
		to.add_item("Jen: " + cs.member_name(uid))
		to.set_item_metadata(to.item_count - 1, uid)
	var t := UITheme.line_edit("nadpis (např. Dopis od starosty)")
	t.text = title
	var body := TextEdit.new()
	body.text = text
	body.custom_minimum_size = Vector2(440, 200)
	body.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	var ra := CheckBox.new()
	ra.text = "Text k přečtení (zvýrazněný)"
	var d := ConfirmationDialog.new()
	d.title = "Poslat handout"
	d.ok_button_text = "Poslat"
	d.cancel_button_text = "Zrušit"
	d.add_child(UITheme.vbox([UITheme.label("Komu:"), to, t, body, ra]))
	d.confirmed.connect(func():
		if body.text.strip_edges() == "":
			return
		send.call("dm.send_handout", {"title": t.text.strip_edges(), "text": body.text, "to": str(to.get_item_metadata(to.selected)),
			"kind": "read_aloud" if ra.button_pressed else "handout"}))
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	parent.add_child(d)
	d.popup_centered(Vector2i(480, 0))
