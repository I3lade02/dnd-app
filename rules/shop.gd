# shop.gd – obchodníci: ceny předmětů (SRD: běžná výbava podle ceníku, kouzelné podle vzácnosti, svitky dvojnásobek ceny opsání),
# výkup a sortiment podle druhu obchodu a velikosti místa. Obchod: {id, name, kind, size, keeper, portrait, note, open, markup, buy_rate,
# stock: [{item, qty, price?}]} – qty −1 = kolik chceš, price = vlastní cena v měďácích.
class_name Shop
extends RefCounted

const RARITY_GP := {"common": 100, "uncommon": 400, "rare": 4000, "very_rare": 40000}
const SCROLL_GP := [30, 50, 200, 300, 2000, 3000]      # podle kruhu
const SIZES := {"village": "Vesnice", "town": "Město", "city": "Velké město"}
# Co se kde vykupuje (kategorie viz category()).
const KINDS := {
	"general": {"name": "Kupec", "buys": ["gear", "weapon", "armor", "valuable"]},
	"smith": {"name": "Kovář", "buys": ["weapon", "armor"]},
	"alchemist": {"name": "Alchymista", "buys": ["potion"]},
	"magic": {"name": "Obchod s magií", "buys": ["magic", "scroll", "potion", "valuable"]},
	"temple": {"name": "Chrám", "buys": ["valuable"]},
}
const NAMES := {"general": ["U Plné brašny", "Krám na rohu", "Zboží všeho druhu"], "smith": ["U Tří kladiv", "Rozžhavená podkova", "Kovárna pod mostem"],
	"alchemist": ["Bublavý kotlík", "Sklo a kapky", "U Zelené lahve"], "magic": ["Dům bez oken", "Poslední svíčka", "U Tichého zvonku"], "temple": ["Chrámová pokladna", "U Svatého pramene"]}
const TEMPLE := ["holy_water", "candle", "holy_symbol", "healers_kit", "potion_of_healing", "priests_pack"]
const ALCHEMY := ["antitoxin", "acid", "alchemists_fire", "oil", "herbalism_kit", "healers_kit", "potion_of_healing"]
const SCROLLS := {"village": 1, "town": 1, "city": 3}      # nejvyšší kruh svitků


# --- Ceny ---------------------------------------------------------------------------------

static func value(db, item: String) -> int:
	# Hodnota v měďácích; 0 = neznámá (vlastní předmět bez ceny).
	if item.begins_with("val:"):
		return maxi(0, int(item.get_slice(":", 1)))
	if item.begins_with("scroll:"):
		var sp: Dictionary = db.get_def("spells", item.substr(7))
		return 0 if sp.is_empty() else int(SCROLL_GP[clampi(int(sp.get("level", 1)), 0, SCROLL_GP.size() - 1)]) * 100
	var d := Items.def_of(db, item)
	if d.is_empty():
		return 0
	var cp := Money.from_gp(float(d.get("cost_gp", 0)))
	if d.has("rarity") and RARITY_GP.has(str(d["rarity"])) and (cp == 0 or d.has("base")):
		var r := int(RARITY_GP[str(d["rarity"])]) * 100
		cp += r / 2 if d.has("use") else r      # spotřební zboží stojí polovinu
	return cp


static func category(db, item: String) -> String:
	if item.begins_with("val:"):
		return "valuable"
	if item.begins_with("scroll:"):
		return "scroll"
	if item.begins_with("potion_of"):
		return "potion"
	var d := Items.def_of(db, item)
	if d.has("rarity"):
		return "magic"
	return "weapon" if d.has("damage") else ("armor" if d.has("ac_base") or str(d.get("category", "")) == "shield" else "gear")


static func price(db, shop: Dictionary, entry: Dictionary) -> int:
	if int(entry.get("price", 0)) > 0:
		return int(entry["price"])
	var v := value(db, str(entry.get("item", "")))
	return 0 if v <= 0 else maxi(1, roundi(v * int(shop.get("markup", 100)) / 100.0))


static func offer(db, shop: Dictionary, item: String) -> int:
	# Kolik obchodník dá za jeden kus; 0 = nechce ho.
	if not (KINDS.get(str(shop.get("kind", "")), {}).get("buys", []) as Array).has(category(db, item)):
		return 0
	var v := value(db, item)
	return v if category(db, item) == "valuable" else int(v * int(shop.get("buy_rate", 50)) / 100.0)


# --- Sortiment ----------------------------------------------------------------------------

static func make(kind: String, size: String, db, rnd: RandomNumberGenerator) -> Dictionary:
	if not KINDS.has(kind):
		kind = "general"
	if not SIZES.has(size):
		size = "town"
	return {"name": NAMES[kind][rnd.randi() % NAMES[kind].size()], "kind": kind, "size": size, "keeper": "", "portrait": "", "note": "", "open": false, "markup": 100, "buy_rate": 50,
		"stock": stock(kind, size, db, rnd)}


static func stock(kind: String, size: String, db, rnd: RandomNumberGenerator) -> Array:
	var out: Array = []
	var big: int = ["village", "town", "city"].find(size)
	var put := func(id: String, qty: int): out.append({"item": id, "qty": qty})
	match kind:
		"general":
			for g in db.all("gear"):
				if not g.has("rarity") and float(g.get("cost_gp", 0)) > 0.0 and float(g["cost_gp"]) <= [15.0, 60.0, 2000.0][big]:
					put.call(str(g["id"]), -1 if float(g["cost_gp"]) <= 5.0 else rnd.randi_range(1, 4))
		"smith":
			for w in db.all("weapons"):
				if not bool(w.get("homebrew", false)) and float(w.get("cost_gp", 0)) > 0.0 and float(w["cost_gp"]) <= [15.0, 60.0, 600.0][big] and rnd.randf() < [0.6, 0.8, 1.0][big]:
					put.call(str(w["id"]), rnd.randi_range(1, 3 + big))
			for a in db.all("armor"):
				if float(a.get("cost_gp", 0)) > 0.0 and float(a["cost_gp"]) <= [50.0, 400.0, 2000.0][big]:
					put.call(str(a["id"]), 1 if float(a["cost_gp"]) >= 200.0 else rnd.randi_range(1, 3))
			for id in ["arrows", "bolts"]:
				put.call(id, -1)
		"alchemist":
			for id in ALCHEMY:
				put.call(id, rnd.randi_range(2, 5 + big * 2))
			_magic(out, db, rnd, ["common"] if big == 0 else ["common", "uncommon"], [0, 3, 6][big], true)
		"temple":
			for id in TEMPLE:
				put.call(id, rnd.randi_range(1, 4 + big))
			_scrolls(out, db, rnd, "cleric", [0, 1, 2][big], [1, 2, 4][big])
		"magic":
			_magic(out, db, rnd, ["uncommon"] if big < 2 else ["uncommon", "uncommon", "rare"], [1, 4, 8][big], false)
			_scrolls(out, db, rnd, "wizard", int(SCROLLS[size]), [2, 5, 9][big])
	return out


static func _magic(out: Array, db, rnd: RandomNumberGenerator, rarities: Array, n: int, potions: bool) -> void:
	for _i in n * 4:
		if n <= 0:
			return
		var r := str(rarities[rnd.randi() % rarities.size()])
		var can: Array = db.all("gear").filter(func(g): return str(g.get("rarity", "")) == r and str(g["id"]).begins_with("potion_of") == potions and not out.any(func(e): return e["item"] == g["id"]))
		if can.is_empty():
			continue
		out.append({"item": str(can[rnd.randi() % can.size()]["id"]), "qty": rnd.randi_range(1, 3) if potions else 1})
		n -= 1


static func _scrolls(out: Array, db, rnd: RandomNumberGenerator, list: String, max_level: int, n: int) -> void:
	var can: Array = []
	for l in range(1, max_level + 1):
		can.append_array(db.spells_for_class(list, l).filter(func(s): return Items.scroll_ok(s)))
	for _i in n * 4:
		if n <= 0 or can.is_empty():
			return
		var id := "scroll:" + str(can[rnd.randi() % can.size()]["id"])
		if not out.any(func(e): return e["item"] == id):
			out.append({"item": id, "qty": 1})
			n -= 1
