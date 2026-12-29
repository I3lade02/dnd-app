# loot.gd – kořist po souboji: mince podle nebezpečnosti, použitelné zbraně a zbroje poražených, cennosti a občas lektvar.
# Cennost je položka inventáře s id "val:<hodnota v měďácích>:<název>", prodá se za plnou hodnotu.
class_name Loot
extends RefCounted

# Průměr zlaťáků na nepřítele podle CR (vlastní tabulka; kdo nemá kapsy, nemá peníze).
const COINS := {"0": 0.1, "1/8": 0.6, "1/4": 1.5, "1/2": 3.0, "1": 7.0, "2": 14.0, "3": 25.0, "4": 38.0, "5": 80.0, "6": 110.0, "7": 140.0, "8": 180.0, "9": 230.0, "10": 300.0,
	"11": 400.0, "12": 500.0, "13": 650.0, "14": 800.0, "15": 1000.0, "16": 1250.0, "17": 1500.0}
const RICH := ["humanoid", "giant", "fey", "dragon", "fiend", "undead", "celestial"]      # druhy, které něco vlastní
const ARMED := ["humanoid", "giant", "fey", "undead", "fiend"]
const SALVAGE := 0.35      # šance, že je kus výbavy ještě k něčemu

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JsonUtil.load_file("res://data/adventures/loot.json", {})
	return _data


static func valuable(name: String, gp: float) -> String:
	return "val:%d:%s" % [Money.from_gp(gp), name.replace(":", " ")]


static func tier(cr: float) -> int:
	return 1 if cr < 1.0 else (2 if cr < 4.0 else (3 if cr < 8.0 else 4))


static func from_monsters(defs: Array, db, rnd: RandomNumberGenerator) -> Dictionary:
	# defs = definice poražených monster → {cp, items: [{item, qty}]}
	var cp := 0
	var items: Array = []
	var top := 0.0
	var owners := 0
	var xp := 0
	for m in defs:
		var kind := str(m.get("type", "")).get_slice(" ", 0)
		var cr := Ability.cr_value(m.get("cr", 0))
		xp += int(m.get("xp", 0))
		if RICH.has(kind):
			owners += 1
			top = maxf(top, cr)
			cp += Money.from_gp(float(COINS.get(str(m.get("cr", "0")), 1500.0)) * rnd.randf_range(0.4, 1.6))
		if ARMED.has(kind):
			for id in gear_of(m, db):
				if rnd.randf() < SALVAGE:
					items = Items.add(items, id, 1)
	if owners > 0:
		for _i in 1 + int(owners / 5):
			if rnd.randf() < 0.55:
				var v := pick_valuable(tier(top), rnd)
				items = Items.add(items, valuable(v[0], v[1]), 1)
		if rnd.randf() < clampf(xp / 2500.0, 0.05, 0.6):
			items = Items.add(items, "potion_of_healing" if top < 5.0 else ("potion_of_greater_healing" if top < 10.0 else "potion_of_superior_healing"), 1)
	return {"cp": cp, "items": items}


static func pick_valuable(t: int, rnd: RandomNumberGenerator) -> Array:
	for g in data().get("valuables", []):
		if int(g["tier"]) == t:
			return g["items"][rnd.randi() % g["items"].size()]
	return ["Drobnost", 1]


static func gear_of(m: Dictionary, db) -> Array:
	# Výbava ze statblocku; když ji nemá, poznají se zbraně podle názvů útoků (Longsword, Light Crossbow…).
	var out: Array = []
	for id in m.get("gear", []):
		if not Items.def_of(db, str(id)).is_empty():
			out.append(str(id))
	if out.is_empty():
		for a in m.get("actions", []):
			var id := str(a.get("name", "")).to_lower().get_slice(" (", 0).strip_edges().replace(" ", "_").replace("'", "")
			if not db.weapon(id).is_empty() and not out.has(id):
				out.append(id)
	return out
