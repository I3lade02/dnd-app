# json_util.gd – načítání/ukládání JSON a JSON Lines, normalizace čísel (JSON vrací float → celá čísla na int),
# atomický zápis (zapiš do .tmp, pak přejmenuj).
class_name JsonUtil
extends RefCounted


static func normalize(v):
	match typeof(v):
		TYPE_FLOAT:
			if is_finite(v) and v == floor(v) and absf(v) < 9.0e15:
				return int(v)
			return v
		TYPE_DICTIONARY:
			var out := {}
			for k in v:
				out[k] = normalize(v[k])
			return out
		TYPE_ARRAY:
			var arr: Array = []
			for x in v:
				arr.append(normalize(x))
			return arr
	return v


static func parse(text: String):
	var j := JSON.new()
	if j.parse(text) != OK:
		return null
	return normalize(j.data)


static func stringify(v, indent: String = "") -> String:
	return JSON.stringify(v, indent, false)


static func load_file(path: String, default_value = null):
	if not FileAccess.file_exists(path):
		return default_value
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return default_value
	var txt := f.get_as_text()
	f.close()
	var v = parse(txt)
	return default_value if v == null else v


static func save_file_atomic(path: String, v, indent: String = "") -> bool:
	return save_text_atomic(path, stringify(v, indent))


static func save_text_atomic(path: String, text: String) -> bool:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("Nelze zapsat " + tmp)
		return false
	f.store_string(text)
	f.close()
	# Přejmenování přes existující soubor je atomické – starý se předem nemaže, aby po výpadku proudu nezmizel.
	if DirAccess.rename_absolute(tmp, path) == OK:
		return true
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)   # systém, který přes existující soubor přejmenovat neumí
	return DirAccess.rename_absolute(tmp, path) == OK


static func repair_lines(path: String) -> void:
	# Po pádu uprostřed zápisu může poslední řádek zůstat bez konce – další událost by se k němu přilepila.
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ_WRITE)
	if f == null or f.get_length() == 0:
		return
	f.seek(f.get_length() - 1)
	if f.get_8() != 10:
		f.seek_end()
		f.store_8(10)
	f.close()


static func append_line(path: String, v) -> bool:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f: FileAccess
	if FileAccess.file_exists(path):
		f = FileAccess.open(path, FileAccess.READ_WRITE)
		if f == null:
			return false
		f.seek_end()
	else:
		f = FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			return false
	f.store_line(stringify(v))
	f.close()
	return true


static func load_lines(path: String) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line == "":
			continue
		var v = parse(line)
		if v != null:
			out.append(v)
	f.close()
	return out
