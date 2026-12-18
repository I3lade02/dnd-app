# npc_gen.gd – rychlé NPC z tabulek (data/tables/*.json, žádná AI): jméno, povolání, povaha, touha.
# Tabulky se načítají ze všech souborů v data/tables (formát {id, name, tables: {klíč: [hodnoty]}}).
class_name NpcGen
extends RefCounted

static var _tables: Dictionary = {}


static func tables() -> Dictionary:
	if _tables.is_empty():
		var dir := DirAccess.open("res://data/tables")
		var files: Array = []
		if dir != null:
			for f in dir.get_files():
				if f.ends_with(".json"):
					files.append("res://data/tables/" + f)
		if files.is_empty():
			files = ["res://data/tables/names.json"]
		for path in files:
			var d = JsonUtil.load_file(path, {})
			if d is Dictionary:
				var t: Dictionary = d.get("tables", d)
				for k in t:
					if t[k] is Array:
						_tables[k] = (_tables.get(k, []) as Array) + t[k]
	return _tables


static func pick(key: String, rng: RandomNumberGenerator = null) -> String:
	var arr: Array = tables().get(key, [])
	if arr.is_empty():
		return ""
	var i := rng.randi_range(0, arr.size() - 1) if rng != null else randi() % arr.size()
	return str(arr[i])


static func first_name(female: bool = randf() < 0.5) -> String:
	return pick("first_f" if female else "first_m")


static func npc() -> Dictionary:
	var female := randf() < 0.5
	var n := first_name(female)
	var sur := pick("surname")
	return {"name": (n + " " + sur).strip_edges(), "first": n, "occupation": pick("occupation"), "trait": pick("trait"),
		"want": pick("want")}


static func describe(n: Dictionary) -> String:
	var parts: Array = []
	for k in ["occupation", "trait", "want"]:
		if str(n.get(k, "")) != "":
			parts.append(str(n[k]))
	return ", ".join(parts)
