# ui_handout.gd – UI test s okny pro handout s obrázkem: dialog DM, okno u hráče a režim stolu.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_handout.gd -- --out=/cesta
extends SceneTree

var out_dir := "user://ui_handout"
var cm


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out_dir)
	cm = load("res://client/client_main.gd").new()
	cm.local_data_dir = out_dir.path_join("demo_%d" % Time.get_ticks_usec())
	cm.args = {"local": true}
	root.add_child(cm)
	await _wait(1.0)
	var cs: ClientState = cm.cs
	HandoutView.open_send_dialog(cm.ui, cs, func(t, p): cm.send(t, p), "Mapa k pokladu", "Na zadní straně je škrábanice: „Pod třetím kamenem.“")
	var d: ConfirmationDialog = cm.ui.get_child(cm.ui.get_child_count() - 1)
	(d.get_meta("load_image") as Callable).call("mapa.png", _picture().save_png_to_buffer())
	await _wait(0.8)
	await _shot("h1_send")
	d.get_ok_button().pressed.emit()
	await _wait(0.6)
	var hs: Array = cs.campaign.get("handouts", {}).values()
	print("handoutů: ", hs.size(), " obrázek: ", hs.back().get("image", {}) if hs.size() > 0 else {})
	HandoutView.show_handout(cm.ui, hs.back())
	await _wait(0.5)
	await _shot("h2_player")
	for n in cm.ui.get_children():
		if n is AcceptDialog:
			n.queue_free()
	var ts := TableScreen.new()
	ts.cs = cs
	ts.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cm.ui.add_child(ts)
	await _wait(0.2)
	ts._show_read(hs.back())
	await _wait(0.4)
	await _shot("h3_table")
	print("hotovo")
	quit()


func _picture() -> Image:
	# Vlastní jednoduchá „mapa k pokladu“ (žádný cizí obrázek).
	var img := Image.create(1200, 800, false, Image.FORMAT_RGB8)
	img.fill(Color("d9c79a"))
	img.fill_rect(Rect2i(150, 180, 420, 300), Color("8fae7a"))
	img.fill_rect(Rect2i(640, 380, 380, 260), Color("7d9cb5"))
	for i in 14:
		img.fill_rect(Rect2i(200 + i * 55, 560 - i * 22, 30, 8), Color("7a3b2a"))
	img.fill_rect(Rect2i(960, 230, 70, 14), Color("a0281e"))
	img.fill_rect(Rect2i(988, 202, 14, 70), Color("a0281e"))
	return img


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
