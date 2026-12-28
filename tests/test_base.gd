# test_base.gd – základ pro testy: assert funkce, které zaznamenávají selhání (žádné výjimky v GDScriptu).
# Každý test soubor: `extends "res://tests/test_base.gd"` a funkce `func test_neco() -> void`.
extends RefCounted

var failures: Array = []
var current_test: String = ""


static var _tmp_root := ""
static var _tmp_n := 0


static func tmp_dir(name: String) -> String:
	# Vlastní dočasná složka: jméno se nikdy nezopakuje a po testech ji runner celou smaže.
	if _tmp_root == "":
		_tmp_root = OS.get_user_data_dir().path_join("test_run_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()])
	_tmp_n += 1
	return _tmp_root.path_join("%s_%d" % [name, _tmp_n])


static func remove_tmp() -> void:
	if _tmp_root != "" and _tmp_root.get_file().begins_with("test_run_"):
		_remove(_tmp_root)
	_tmp_root = ""


static func _remove(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	d.include_hidden = true
	for f in d.get_files():
		d.remove(f)
	for s in d.get_directories():
		if d.is_link(s):
			d.remove(s)
		else:
			_remove(path.path_join(s))
	DirAccess.remove_absolute(path)


func fail(msg: String) -> void:
	failures.append("%s: %s" % [current_test, msg])


func assert_true(cond: bool, msg: String = "očekáváno true") -> void:
	if not cond:
		fail(msg)


func assert_false(cond: bool, msg: String = "očekáváno false") -> void:
	if cond:
		fail(msg)


func assert_eq(actual, expected, msg: String = "") -> void:
	if not _eq(actual, expected):
		fail("%s očekáváno <%s>, dostal <%s>" % [msg, str(expected), str(actual)])


func assert_ne(actual, expected, msg: String = "") -> void:
	if _eq(actual, expected):
		fail("%s neočekáváno <%s>" % [msg, str(actual)])


func assert_has(container, item, msg: String = "") -> void:
	if not container.has(item):
		fail("%s <%s> neobsahuje <%s>" % [msg, str(container), str(item)])


func assert_not_has(container, item, msg: String = "") -> void:
	if container.has(item):
		fail("%s <%s> nemá obsahovat <%s>" % [msg, str(container), str(item)])


func assert_between(v, lo, hi, msg: String = "") -> void:
	if v < lo or v > hi:
		fail("%s %s není v intervalu [%s, %s]" % [msg, str(v), str(lo), str(hi)])


func _eq(a, b) -> bool:
	# Čísla porovnáváme bez ohledu na int/float (JSON vrací float).
	if (typeof(a) == TYPE_INT or typeof(a) == TYPE_FLOAT) and (typeof(b) == TYPE_INT or typeof(b) == TYPE_FLOAT):
		return absf(float(a) - float(b)) < 0.000001
	if typeof(a) != typeof(b):
		return false
	if typeof(a) == TYPE_DICTIONARY or typeof(a) == TYPE_ARRAY:
		return JSON.stringify(a, "", true) == JSON.stringify(b, "", true)
	return a == b


func events_of(events: Array, type: String) -> Array:
	var out: Array = []
	for e in events:
		if e.get("type", "") == type:
			out.append(e)
	return out
