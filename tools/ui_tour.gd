# ui_tour.gd – prohlídka všech obrazovek pro kontrolu vzhledu: přihlášení, seznam kampaní, všechny záložky
# kampaně, tvorba postavy, karta, editory, průzkum a souboj. Uloží screenshoty (lokální režim, DM).
# Spuštění (s oknem): "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_tour.gd -- --out=/cesta [--only=campaign]
extends SceneTree

var out_dir := "user://ui_tour"
var only := ""
var cm


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
		elif a.begins_with("--only="):
			only = a.substr(7)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var ClientMain = load("res://client/client_main.gd")
	cm = ClientMain.new()
	cm.local_data_dir = out_dir.path_join("demo_%d" % Time.get_ticks_usec())
	cm.args = {"server-url": "ws://127.0.0.1:1"}
	root.add_child(cm)
	await _wait(0.8)
	Juice.inst.anim_speed = 1.0
	await _shot("00_login")
	cm.start_local()
	await _wait(1.2)
	cm._show_list()
	await _wait(0.4)
	await _shot("01_list")
	cm.open_campaign("demo")
	await _wait(1.0)
	var scr = cm.screen
	if scr is CampaignScreen:
		var tabs: TabContainer = scr.tabs
		for i in tabs.get_tab_count():
			if tabs.is_tab_hidden(i):
				continue
			tabs.current_tab = i
			await _wait(0.3)
			await _shot("02_tab_%02d_%s" % [i, NpcGen.slug(tabs.get_tab_title(i))])
	else:
		for k in ["chars", "fights", "wiki", "maps", "journal", "board", "schedule", "world", "homebrew", "members"]:
			if scr.has_method("open_section"):
				scr.open_section(k)
				await _wait(0.3)
				await _shot("02_sec_" + k)
	cm._show_creator()
	await _wait(0.5)
	await _shot("03_creator")
	cm._show_campaign()
	await _wait(0.4)
	cm._show_sheet("ch_mara")
	await _wait(0.4)
	await _shot("04_sheet")
	cm._close_overlay()
	cm._show_encounter_editor("enc_goblins")
	await _wait(0.5)
	await _shot("05_encounter_editor")
	cm._show_editor("map_cave1")
	await _wait(0.5)
	await _shot("06_map_editor")
	cm._show_campaign()
	await _wait(0.3)
	cm.send("dm.explore_start", {"map_id": "map_cave1"})
	await _wait(1.5)
	await _shot("07_explore")
	cm.send("dm.explore_end", {})
	await _wait(0.8)
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin", "ch_pip", "ch_mara", "ch_elarin"], "reveal_hidden": false})
	await _wait(2.0)
	await _shot("08_combat")
	cm.conn.close()
	cm.queue_free()
	await process_frame
	AssetCache.shared = null
	await process_frame
	quit()


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	# Vykreslit i když okno není vidět (uspaný displej, zakryté okno) – jinak by se snímek neobnovil.
	RenderingServer.force_draw(false)
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("shot ", name)
