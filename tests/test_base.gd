# test_base.gd – základ pro testy: assert funkce, které zaznamenávají selhání (žádné výjimky v GDScriptu).
# Každý test soubor: `extends "res://tests/test_base.gd"` a funkce `func test_neco() -> void`.
extends RefCounted

var failures: Array = []
var current_test: String = ""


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
