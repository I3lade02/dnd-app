# run_tests.gd – minimální test runner. Najde tests/test_*.gd, spustí všechny funkce test_*,
# vypíše výsledky a skončí s exit code 1 při selhání.
# Spuštění: "$GODOT" --headless --path . --script res://tests/run_tests.gd [-- --filter=attack --integration]
extends SceneTree


class ErrorCatcher extends Logger:
	# Zachytí runtime chyby skriptů (GDScript nemá výjimky), aby se test označil jako neúspěšný.
	var errors: Array = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		mutex.lock()
		errors.append("%s:%d %s %s %s" % [file, line, function, code, rationale])
		mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass

	func take() -> Array:
		mutex.lock()
		var e := errors.duplicate()
		errors.clear()
		mutex.unlock()
		return e


var catcher := ErrorCatcher.new()


func _initialize() -> void:
	OS.add_logger(catcher)
	var args := {}
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--"):
			var eq := s.find("=")
			if eq > 0:
				args[s.substr(2, eq - 2)] = s.substr(eq + 1)
			else:
				args[s.substr(2)] = true
	var filter: String = str(args.get("filter", ""))
	var files: Array = _find_tests("res://tests")
	if args.has("integration"):
		files.append_array(_find_tests("res://tests/integration"))
	files.sort()
	var total := 0
	var failed := 0
	var failed_names: Array = []
	var t0 := Time.get_ticks_msec()
	for path in files:
		if filter != "" and path.find(filter) < 0:
			continue
		var script: GDScript = load(path)
		if script == null or not script.can_instantiate():
			print("[CHYBA] nelze načíst ", path)
			failed += 1
			failed_names.append(path)
			continue
		var methods: Array = []
		for m in script.get_script_method_list():
			var mname: String = m["name"]
			if mname.begins_with("test_") and not methods.has(mname):
				methods.append(mname)
		for mname in methods:
			var inst = script.new()
			inst.current_test = "%s::%s" % [path.get_file(), mname]
			catcher.take()
			# Testy mohou být i asynchronní (await uvnitř) – await na běžnou funkci nic nedělá.
			await inst.call(mname)
			var errs: Array = catcher.take()
			total += 1
			if inst.failures.size() > 0 or errs.size() > 0:
				failed += 1
				failed_names.append(inst.current_test)
				print("  FAIL ", inst.current_test)
				for f in inst.failures:
					print("       - ", f)
				for e in errs:
					print("       ! ", e)
			else:
				print("  ok   ", inst.current_test)
	var dt := Time.get_ticks_msec() - t0
	load("res://tests/test_base.gd").remove_tmp()
	print("")
	print("Testy: %d, selhalo: %d (%.1f s)" % [total, failed, dt / 1000.0])
	if failed > 0:
		print("SELHALO:")
		for n in failed_names:
			print("  ", n)
	quit(1 if failed > 0 else 0)


func _find_tests(dir_path: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	for f in d.get_files():
		if f.begins_with("test_") and f.ends_with(".gd") and f != "test_base.gd":
			out.append(dir_path + "/" + f)
	return out
