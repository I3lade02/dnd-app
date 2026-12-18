# validate_content.gd – CLI kontrola obsahu: godot --headless --path . --script res://tools/validate_content.gd
# Vypíše chyby v SRD datech a demo obsahu; exit code 1 při chybě.
extends SceneTree


func _initialize() -> void:
	var db := ContentDB.load_default()
	var errs := ContentValidator.validate_db(db)
	errs.append_array(ContentValidator.validate_demo(db))
	for e in errs:
		print("  CHYBA ", e)
	print("Obsah: %d chyb" % errs.size())
	quit(1 if errs.size() > 0 else 0)
