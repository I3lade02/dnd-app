# ui_portraits.gd – UI test s okny pro portréty: monstra různých velikostí v souboji a výběr portrétu u nového druhu.
# Spuštění: "$GODOT" --path . --resolution 1600x900 --script res://tools/ui_portraits.gd -- --out=/cesta
extends SceneTree

const MONS := ["owlbear", "troll", "red_dragon_wyrmling", "imp", "giant_spider", "shadow", "fire_elemental", "manticore", "goblin_boss", "scorpion", "giant_scorpion", "knight"]

var out_dir := "user://ui_portraits"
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
	cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_mara", "ch_thorin"], "reveal_hidden": true})
	await _wait(1.0)
	for i in MONS.size():
		cm.send("dm.add_combatant", {"monster_id": MONS[i], "cell": [6 + (i % 6) * 2, 3 + (i / 6) * 4]})
		await _wait(0.15)
	await _wait(1.0)
	await _shot("r1_combat")
	cm.send("dm.end_combat", {})
	await _wait(0.6)
	PortraitPicker.open(cm.ui, PortraitPicker.pc_groups("tiefling", "warlock"), "", cm.db, func(_id): pass, true)
	await _wait(0.8)
	await _shot("r2_picker")
	print("hotovo")
	quit()


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	root.get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
