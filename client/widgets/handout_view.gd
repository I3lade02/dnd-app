# handout_view.gd – handouty: okno s textem a obrázkem pro hráče (dopis, mapa k pokladu, podoba NPC, text k přečtení)
# a dialog DM pro odeslání všem nebo jen jednomu hráči (šeptání). Obrázek se před nahráním zmenší.
class_name HandoutView
extends RefCounted

const MAX_IMAGE_PX := 1600


static func show_handout(parent: Node, h: Dictionary) -> void:
	var d := AcceptDialog.new()
	d.title = "Text k přečtení" if str(h.get("kind", "")) == "read_aloud" else "Handout"
	d.ok_button_text = "Zavřít"
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	if str(h.get("title", "")) != "":
		v.add_child(UITheme.title(str(h["title"]), 22))
	var width := UITheme.fit(460, 0, 60).x
	if h.get("image") is Dictionary:
		var im := image_view(h["image"], Vector2(UITheme.fit(900, 0, 60).x,
			UITheme.screen_size().y * (0.55 if str(h.get("text", "")) != "" else 0.72)))
		width = maxf(width, im.custom_minimum_size.x)
		v.add_child(im)
	var body := RichTextLabel.new()
	body.bbcode_enabled = false
	body.text = str(h.get("text", ""))
	body.fit_content = true
	body.scroll_active = false
	body.custom_minimum_size = Vector2(width, 0)
	body.visible = body.text != ""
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
	d.popup_centered(Vector2i(int(UITheme.fit(width + 60).x), 0))


static func image_view(image: Dictionary, max_size: Vector2) -> TextureRect:
	# Obrázek handoutu v poměru stran; dokud se stahuje, je místo prázdné.
	var id := str(image.get("asset_id", ""))
	var px := Vector2(maxf(1.0, float(image.get("width_px", 1))), maxf(1.0, float(image.get("height_px", 1))))
	var k := minf(max_size.x / px.x, max_size.y / px.y)
	var tr := TextureRect.new()
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = (px * minf(k, 2.0)).floor()
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var ac := AssetCache.get_shared()
	tr.texture = ac.texture(id)
	if tr.texture == null:
		var on_ready := func(aid: String):
			if aid == id:
				tr.texture = ac.texture(id)
		ac.asset_ready.connect(on_ready)
		tr.tree_exiting.connect(func(): ac.asset_ready.disconnect(on_ready))
	return tr


static func shrink(img: Image) -> PackedByteArray:
	# Zmenší na MAX_IMAGE_PX a uloží jako WebP (handout nemusí mít rozlišení bitevní mapy).
	var out := img.duplicate() as Image
	if out.is_compressed():
		out.decompress()
	var k := float(MAX_IMAGE_PX) / maxi(out.get_width(), out.get_height())
	if k < 1.0:
		out.resize(maxi(1, roundi(out.get_width() * k)), maxi(1, roundi(out.get_height() * k)), Image.INTERPOLATE_LANCZOS)
	return out.save_webp_to_buffer(true, 0.85)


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
	body.placeholder_text = "Text (u obrázku nemusí být)"
	body.custom_minimum_size = Vector2(UITheme.fit(440, 0, 60).x, 170)
	body.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	var ra := CheckBox.new()
	ra.text = "Text k přečtení (zvýrazněný)"
	var d := ConfirmationDialog.new()
	d.title = "Poslat handout"
	d.ok_button_text = "Poslat"
	d.cancel_button_text = "Zrušit"
	# Obrázek: vybere se ze souboru, zmenší a nahraje hned; pošle se až jeho id.
	var pic := {"id": ""}
	var thumb := TextureRect.new()
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.custom_minimum_size = Vector2(UITheme.fit(440, 0, 60).x, 150)
	thumb.visible = false
	var info := UITheme.expand(UITheme.label("PNG, JPEG nebo WebP", 13, UISkin.TEXT_DIM))
	var refresh := func():
		d.get_ok_button().disabled = pic.has("busy") or (str(pic["id"]) == "" and body.text.strip_edges() == "")
	var loaded := func(_name: String, bytes: PackedByteArray):
		if not is_instance_valid(d) or pic.has("busy"):
			return
		var img := MapImport.load_image(bytes)
		if img == null:
			info.text = "Obrázek nejde načíst. Vyber PNG, JPEG nebo WebP."
			return
		if AssetCache.get_shared().is_uploading():
			info.text = "Počkej na dokončení předchozího nahrávání."
			return
		pic["busy"] = true
		pic["id"] = ""
		info.text = "Nahrávám obrázek…"
		thumb.texture = ImageTexture.create_from_image(img)
		thumb.visible = true
		refresh.call()
		AssetCache.get_shared().upload(str(cs.campaign.get("id", "")), shrink(img), func(ok: bool, id_or_msg: String, _i: Dictionary):
			pic.erase("busy")
			if not is_instance_valid(d):
				return
			pic["id"] = id_or_msg if ok else ""
			info.text = "Obrázek je nahraný." if ok else id_or_msg
			thumb.visible = ok
			refresh.call())
	var pick := UITheme.button("Přidat obrázek…", func():
		FilePicker.open(d, "image/png,image/jpeg,image/webp", PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; Obrázky"]), loaded))
	d.set_meta("load_image", loaded)      # UI test předá soubor bez dialogu
	d.add_child(UITheme.vbox([UITheme.label("Komu:"), to, t, body, UITheme.hbox([pick, info]), thumb, ra]))
	body.text_changed.connect(refresh)
	d.confirmed.connect(func():
		send.call("dm.send_handout", {"title": t.text.strip_edges(), "text": body.text, "to": str(to.get_item_metadata(to.selected)),
			"kind": "read_aloud" if ra.button_pressed else "handout", "asset_id": str(pic["id"])}))
	d.confirmed.connect(d.queue_free)
	d.canceled.connect(d.queue_free)
	parent.add_child(d)
	refresh.call()
	d.popup_centered(Vector2i(480, 0))
