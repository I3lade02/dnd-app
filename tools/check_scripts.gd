# check_scripts.gd – načte všechny .gd skripty v projektu a ohlásí chyby kompilace.
# Spuštění: "$GODOT" --headless --path . --script res://tools/check_scripts.gd
extends SceneTree

func _initialize() -> void:
	var bad := 0
	var files: Array = []
	for d in ["res://rules", "res://rules/actions", "res://net", "res://server", "res://client", "res://client/screens", "res://client/widgets", "res://client/theme", "res://tests", "res://tests/integration", "res://tools"]:
		var da := DirAccess.open(d)
		if da == null:
			continue
		for f in da.get_files():
			if f.ends_with(".gd"):
				files.append(d + "/" + f)
	for p in files:
		var s: GDScript = load(p)
		if s == null or not s.can_instantiate():
			print("FAIL ", p)
			bad += 1
	print("checked %d scripts, %d failed" % [files.size(), bad])
	quit(1 if bad > 0 else 0)
