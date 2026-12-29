# ui_mapgen.gd – namaluje vygenerované mapy do PNG (kontrola vzhledu generátoru).
# Spuštění: "$GODOT" --path . --resolution 800x600 --script res://tools/ui_mapgen.gd -- --out=/cesta [--kind=cave] [--size=medium] [--seed=3]
extends SceneTree


func _initialize() -> void:
	var o := {"out": "user://ui_mapgen", "kind": "", "size": "medium", "seed": "3"}
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=")
		if kv.size() == 2:
			o[kv[0]] = kv[1]
	DirAccess.make_dir_recursive_absolute(o["out"])
	await create_timer(0.3).timeout
	for kind in ([o["kind"]] if o["kind"] != "" else MapGen.KINDS.keys()):
		var t := Time.get_ticks_msec()
		var r := MapGen.make(kind, o["size"], int(o["seed"]))
		var rnd := RandomNumberGenerator.new()
		rnd.seed = int(o["seed"])
		MapGen.dress_all(r, rnd)
		var t2 := Time.get_ticks_msec()
		var img: Image = await MapPainter.paint(root, r)
		print("%s: místností %d, zdí %d, generování %d ms, malba %d ms, %s" % [kind, r["rooms"].size(), r["map"]["walls"].size(), t2 - t, Time.get_ticks_msec() - t2, img.get_size() if img != null else "nic"])
		if img != null:
			print("  webp %d kB" % (img.save_webp_to_buffer(true, 0.85).size() / 1024))
			img.save_png(str(o["out"]).path_join("%s_%s_%s.png" % [kind, o["size"], o["seed"]]))
	print("hotovo")
	quit()
