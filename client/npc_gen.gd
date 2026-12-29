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


static func first_name(female: bool = randf() < 0.5, rng: RandomNumberGenerator = null) -> String:
	return pick("first_f" if female else "first_m", rng)


static func npc() -> Dictionary:
	var female := randf() < 0.5
	var n := first_name(female)
	var sur := pick("surname")
	var occ := pick("occupation")
	return {"name": (n + " " + sur).strip_edges(), "first": n, "occupation": occ, "trait": pick("trait"),
		"want": pick("want"), "female": female, "portrait": portrait_for(occ, female)}


static func slug(text: String) -> String:
	# „bylinkářka“ -> „bylinkarka“ (id portrétu z povolání).
	var out := ""
	for ch0 in text.to_lower():
		var ch: String = Homebrew.TRANSLIT.get(ch0, ch0)
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
	return out


static func portrait_for(occupation: String, female: bool) -> String:
	# Portrét NPC podle povolání a pohlaví (npc_<povolání>_<m|f>); prázdné, když obrázek neexistuje.
	var id := "npc_%s_%s" % [slug(occupation), "f" if female else "m"]
	return id if PortraitList.IDS.has(id) else ""


static func occupation_name(key: String) -> String:
	for occ in tables().get("occupation", []):
		if slug(str(occ)) == key:
			return str(occ)
	return key


static func giver(rng: RandomNumberGenerator) -> Dictionary:
	# Zadavatel výpravy: mužské jméno i povolání, texty zápletek o něm mluví v minulém čase.
	var n := first_name(false, rng)
	var occ := pick("occupation", rng)
	for _i in 20:
		if not occ.ends_with("ka"):
			break
		occ = pick("occupation", rng)
	return {"name": (n + " " + pick("surname", rng)).strip_edges(), "first": n, "occupation": occ, "trait": pick("trait", rng),
		"want": pick("want", rng), "female": false, "portrait": portrait_for(occ, false)}


static func describe(n: Dictionary) -> String:
	var parts: Array = []
	for k in ["occupation", "trait", "want"]:
		if str(n.get(k, "")) != "":
			parts.append(str(n[k]))
	return ", ".join(parts)
