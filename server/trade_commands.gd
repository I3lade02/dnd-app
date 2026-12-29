# trade_commands.gd – kořist a obchody. DM: dm.save_loot, dm.delete_loot, dm.save_shop, dm.delete_shop. Hráči i DM: loot.take, loot.split,
# shop.buy, shop.sell. Ceny a výkup počítá vždy server (rules/shop.gd), klient jen ukazuje totéž.
# Kořist: {id, title, cp, open, rev, items: [{item, qty}]}. Obchod viz rules/shop.gd. rev roste s každou změnou (ochrana před přepsáním novějšího stavu).
class_name TradeCommands
extends RefCounted

const LOOT_SAVED := "loot_saved"         # {loot, from?: "combat"}
const LOOT_TAKEN := "loot_taken"         # {loot_id, item, qty, cp}
const LOOT_DELETED := "loot_deleted"     # {loot_id}
const LOOT_OPENED := "loot_opened"       # {title} – jen do logu
const SHOP_SAVED := "shop_saved"         # {shop}
const SHOP_STOCK := "shop_stock"         # {shop_id, item, delta}
const SHOP_DELETED := "shop_deleted"     # {shop_id}
const SHOP_OPENED := "shop_opened"       # {name} – jen do logu
const EVENT_TYPES := [LOOT_SAVED, LOOT_TAKEN, LOOT_DELETED, LOOT_OPENED, SHOP_SAVED, SHOP_STOCK, SHOP_DELETED, SHOP_OPENED]
const COMMANDS := ["save_loot", "delete_loot", "save_shop", "delete_shop"]
const LOOT_LIKE := {"id": "", "title": "", "cp": 0, "open": false, "rev": 0, "items": [{"item": "", "qty": 1}]}
const SHOP_LIKE := {"id": "", "name": "", "kind": "", "size": "", "keeper": "", "portrait": "", "note": "", "open": false, "markup": 100, "buy_rate": 50, "rev": 0,
	"stock": [{"item": "", "qty": 1, "price": 0}]}
const MAX_CP := 1000000000


static func apply(s: Dictionary, t: String, d: Dictionary) -> void:
	for k in ["loots", "shops"]:
		if not s.has(k):
			s[k] = {}
	match t:
		LOOT_SAVED:
			s["loots"][str(d["loot"]["id"])] = d["loot"].duplicate(true)
		LOOT_TAKEN:
			var l: Dictionary = s["loots"].get(str(d.get("loot_id", "")), {})
			if not l.is_empty():
				l["cp"] = maxi(0, int(l.get("cp", 0)) - int(d.get("cp", 0)))
				if str(d.get("item", "")) != "":
					l["items"] = Items.remove(l.get("items", []), str(d["item"]), int(d.get("qty", 1)))
				l["rev"] = int(l.get("rev", 0)) + 1
		LOOT_DELETED:
			s["loots"].erase(str(d.get("loot_id", "")))
		SHOP_SAVED:
			s["shops"][str(d["shop"]["id"])] = d["shop"].duplicate(true)
		SHOP_STOCK:
			var sh: Dictionary = s["shops"].get(str(d.get("shop_id", "")), {})
			if not sh.is_empty():
				sh["stock"] = stock_after(sh.get("stock", []), str(d.get("item", "")), int(d.get("delta", 0)))
				sh["rev"] = int(sh.get("rev", 0)) + 1
		SHOP_DELETED:
			s["shops"].erase(str(d.get("shop_id", "")))


static func stock_after(stock: Array, item: String, delta: int) -> Array:
	var out := stock.duplicate(true)
	for e in out:
		if str(e["item"]) == item:
			if int(e["qty"]) >= 0:
				e["qty"] = maxi(0, int(e["qty"]) + delta)
			return out.filter(func(x): return int(x["qty"]) != 0)
	if delta > 0 and out.size() < 200:
		out.append({"item": item, "qty": delta})
	return out


static func view(s: Dictionary) -> Dictionary:
	# Co z kořisti a obchodů vidí hráči: jen zveřejněné, bez poznámek DM.
	var out := {"loots": {}, "shops": {}}
	for id in s.get("loots", {}):
		if bool(s["loots"][id].get("open", false)):
			out["loots"][id] = s["loots"][id].duplicate(true)
	for id in s.get("shops", {}):
		if bool(s["shops"][id].get("open", false)):
			out["shops"][id] = s["shops"][id].duplicate(true)
			out["shops"][id].erase("note")
	return out


# --- DM ---------------------------------------------------------------------------------------

static func handle_dm(r, conn_id: int, camp: Campaign, cmd: String, p: Dictionary, rid: String, g: String) -> Array:
	# Vrátí události k uložení; prázdné = chyba už odešla.
	var loot := cmd.ends_with("loot")
	var all: Dictionary = camp.state.get("loots" if loot else "shops", {})
	if cmd.begins_with("delete"):
		var did := str(p.get("loot_id" if loot else "shop_id", ""))
		if not all.has(did):
			r._err(conn_id, "not_found", "To už tu není.", rid)
			return []
		return [camp.emit(LOOT_DELETED if loot else SHOP_DELETED, {("loot_id" if loot else "shop_id"): did}, "dm", g)]
	var raw: Dictionary = p.get("loot" if loot else "shop", {})
	var id := str(raw.get("id", ""))
	var old: Dictionary = all.get(id, {})
	if id != "" and old.is_empty():
		r._err(conn_id, "not_found", "To už tu není.", rid)
		return []
	if not old.is_empty() and raw.has("rev") and int(raw["rev"]) != int(old.get("rev", 0)):
		r._err(conn_id, "changed", "Mezitím se to změnilo (někdo si něco vzal nebo koupil). Otevři to prosím znovu.", rid)
		return []
	if old.is_empty() and all.size() >= 60:
		r._err(conn_id, "too_many", "Víc už se jich sem nevejde. Něco nejdřív smaž.", rid)
		return []
	var n := clean_loot(raw, old) if loot else clean_shop(raw, old)
	if str(n["title" if loot else "name"]) == "":
		r._err(conn_id, "bad_input", "Chybí název.", rid)
		return []
	for e in n["items" if loot else "stock"]:
		if not known(camp.engine.content, str(e["item"])):
			r._err(conn_id, "bad_item", "Takový kouzelný předmět neznám: %s" % str(e["item"]), rid)
			return []
	if old.is_empty():
		n["id"] = "%s_%d" % ["loot" if loot else "shop", camp.seq + 1]
	n["rev"] = int(old.get("rev", 0)) + 1
	var d := {("loot" if loot else "shop"): n}
	if str(p.get("kind", "")) == "combat":
		d["from"] = "combat"
	var evs: Array = [camp.emit(LOOT_SAVED if loot else SHOP_SAVED, d, "dm", g)]
	if bool(n["open"]) and not bool(old.get("open", false)):
		evs.append(camp.emit(LOOT_OPENED, {"title": n["title"]}, "all", g) if loot else camp.emit(SHOP_OPENED, {"name": n["name"]}, "all", g))
	return evs


static func known(db, item: String) -> bool:
	# Volný text projde, ale svitek nebo kouzelná varianta musí existovat.
	if item.begins_with("scroll:"):
		return not db.spell(item.substr(7)).is_empty()
	if item.contains("+") and not Items.def_of(db, Items.base_id(item)).is_empty():
		return not Items.def_of(db, item).is_empty()
	return true


static func clean_loot(raw: Dictionary, old: Dictionary) -> Dictionary:
	var x: Dictionary = MessageSchema.like(raw, LOOT_LIKE)
	var n := {"id": old.get("id", ""), "title": str(x.get("title", old.get("title", ""))).strip_edges().left(80), "cp": clampi(int(x.get("cp", old.get("cp", 0))), 0, MAX_CP),
		"open": bool(x.get("open", old.get("open", false))), "items": old.get("items", []).duplicate(true)}
	if x.has("items"):
		var arr: Array = []
		for e in (x["items"] as Array).slice(0, 80):
			var id := str(e.get("item", "")).strip_edges().left(120)
			if id != "":
				arr = Items.add(arr, id, clampi(int(e.get("qty", 1)), 1, 999))
		n["items"] = arr
	return n


static func clean_shop(raw: Dictionary, old: Dictionary) -> Dictionary:
	var x: Dictionary = MessageSchema.like(raw, SHOP_LIKE)
	var get_v := func(k: String): return x.get(k, old.get(k, SHOP_LIKE[k]))
	var n := {"id": old.get("id", ""), "name": str(get_v.call("name")).strip_edges().left(80), "keeper": str(get_v.call("keeper")).strip_edges().left(80),
		"kind": str(get_v.call("kind")), "size": str(get_v.call("size")), "portrait": str(get_v.call("portrait")), "note": str(get_v.call("note")).left(2000),
		"open": bool(get_v.call("open")), "markup": clampi(int(get_v.call("markup")), 10, 1000), "buy_rate": clampi(int(get_v.call("buy_rate")), 0, 100),
		"stock": old.get("stock", []).duplicate(true)}
	if not Shop.KINDS.has(n["kind"]):
		n["kind"] = "general"
	if not Shop.SIZES.has(n["size"]):
		n["size"] = "town"
	if n["portrait"] != "" and not CharacterBuilder.valid_portrait(n["portrait"]):
		n["portrait"] = ""
	if x.has("stock"):
		var arr: Array = []
		var seen := {}
		for e in (x["stock"] as Array).slice(0, 200):
			var id := str(e.get("item", "")).strip_edges().left(120)
			var q := int(e.get("qty", 1))
			if id == "" or seen.has(id) or q == 0:
				continue
			seen[id] = true
			var o := {"item": id, "qty": -1 if q < 0 else mini(q, 999)}
			if int(e.get("price", 0)) > 0:
				o["price"] = mini(int(e["price"]), MAX_CP)
			arr.append(o)
		n["stock"] = arr
	return n


# --- Hráči (a DM za kohokoli) -----------------------------------------------------------------

static func handle(r, conn_id: int, camp: Campaign, uid: String, is_dm: bool, t: String, p: Dictionary, rid: String) -> void:
	var db: ContentDB = camp.engine.content
	if t == Protocol.LOOT_SPLIT:
		_split(r, conn_id, camp, uid, is_dm, p, rid)
		return
	var ch: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
	if ch.is_empty() or (str(ch.get("owner_user_id", "")) != uid and not is_dm):
		r._err(conn_id, "not_owner", "To není tvoje postava.", rid)
		return
	if not bool(ch.get("approved", false)) or bool(ch.get("dead", false)):
		r._err(conn_id, "cannot", "S touhle postavou teď obchodovat nejde.", rid)
		return
	if camp.combat.is_active() and camp.combat.has_creature("pc_" + str(ch["id"])):
		r._err(conn_id, "in_combat", "Uprostřed souboje se neobchoduje ani nerabuje. Počkej na konec.", rid)
		return
	var item := str(p.get("item", ""))
	var qty := clampi(int(p.get("qty", 1)), 1, 999)
	var g := camp.next_group()
	var what := db.item_name(item) + (" ×%d" % qty if qty > 1 else "")
	if t == Protocol.LOOT_TAKE:
		var loot := _open_one(r, conn_id, camp, "loots", str(p.get("loot_id", "")), is_dm, rid)
		if loot.is_empty():
			return
		if count(loot.get("items", []), item) < qty:
			r._err(conn_id, "gone", "To už si vzal někdo jiný.", rid)
			return
		var n := ch.duplicate(true)
		n["inventory"] = Items.add(ch.get("inventory", []), item, qty)
		var evs: Array = [camp.emit(LOOT_TAKEN, {"loot_id": loot["id"], "item": item, "qty": qty, "cp": 0}, "dm", g),
			ItemCommands.save(camp, db, n, "bere z kořisti: %s" % what, g, {"item": item, "item_name": db.item_name(item), "qty": qty})]
		if int(loot["cp"]) == 0 and Items.remove(loot["items"], item, qty).is_empty():
			evs.append(camp.emit(LOOT_DELETED, {"loot_id": loot["id"]}, "dm", g))
		r._commit(camp, evs)
		r._ok(conn_id, rid)
		return
	var shop := _open_one(r, conn_id, camp, "shops", str(p.get("shop_id", "")), is_dm, rid)
	if shop.is_empty():
		return
	var n2 := ch.duplicate(true)
	if t == Protocol.SHOP_BUY:
		var entry := {}
		for e in shop.get("stock", []):
			if str(e["item"]) == item:
				entry = e
		if entry.is_empty() or (int(entry["qty"]) >= 0 and int(entry["qty"]) < qty):
			r._err(conn_id, "gone", "Tolik toho obchodník nemá.", rid)
			return
		var pr := Shop.price(db, shop, entry)
		if pr <= 0:
			r._err(conn_id, "no_price", "Tahle věc nemá cenu. Domluv se s DM.", rid)
			return
		if p.has("amount") and int(p["amount"]) != pr:
			r._err(conn_id, "changed", "Cena se mezitím změnila na %s." % Money.text(pr), rid)
			return
		if Money.total(ch) < pr * qty:
			r._err(conn_id, "no_money", "Na to nemáš: stojí to %s a máš %s." % [Money.text(pr * qty), Money.text(Money.total(ch))], rid)
			return
		Money.put(n2, Money.total(ch) - pr * qty)
		n2["inventory"] = Items.add(ch.get("inventory", []), item, qty)
		r._commit(camp, [camp.emit(SHOP_STOCK, {"shop_id": shop["id"], "item": item, "delta": -qty}, "dm", g),
			ItemCommands.save(camp, db, n2, "kupuje: %s za %s" % [what, Money.text(pr * qty)], g, {"item": item, "item_name": db.item_name(item), "qty": qty, "cp": -pr * qty})])
		r._ok(conn_id, rid)
		return
	# Prodej
	if count(ch.get("inventory", []), item) < qty:
		r._err(conn_id, "no_item", "Tolik toho postava nemá.", rid)
		return
	var of := Shop.offer(db, shop, item)
	if of <= 0:
		r._err(conn_id, "no_offer", "O tohle obchodník nestojí.", rid)
		return
	if p.has("amount") and int(p["amount"]) != of:
		r._err(conn_id, "changed", "Nabídka se mezitím změnila na %s." % Money.text(of), rid)
		return
	Money.put(n2, Money.total(ch) + of * qty)
	n2["inventory"] = Items.remove(ch.get("inventory", []), item, qty)
	var evs2: Array = []
	if Shop.category(db, item) != "valuable":
		evs2.append(camp.emit(SHOP_STOCK, {"shop_id": shop["id"], "item": item, "delta": qty}, "dm", g))
	evs2.append(ItemCommands.save(camp, db, n2, "prodává: %s za %s" % [what, Money.text(of * qty)], g, {"cp": of * qty}))
	r._commit(camp, evs2)
	r._ok(conn_id, rid)


static func count(inv: Array, item: String) -> int:
	var n := 0
	for it in inv:
		if str(it.get("item", "")) == item:
			n += int(it.get("qty", 1))
	return n


static func _open_one(r, conn_id: int, camp: Campaign, kind: String, id: String, is_dm: bool, rid: String) -> Dictionary:
	var x: Dictionary = camp.state.get(kind, {}).get(id, {})
	if x.is_empty() or not (is_dm or bool(x.get("open", false))):
		r._err(conn_id, "not_found", "Obchod má zavřeno." if kind == "shops" else "Tahle kořist už tu není.", rid)
		return {}
	return x


static func party(s: Dictionary) -> Array:
	# Kdo se dělí: postavy z probíhajícího sezení, jinak všechny živé schválené (přednost mají ty s hráčem).
	var ids: Array = s.get("sessions", {}).get(str(s.get("active_session", "")), {}).get("characters", [])
	var out: Array = []
	for cid in s.get("characters", {}):
		var ch: Dictionary = s["characters"][cid]
		if bool(ch.get("approved", false)) and not bool(ch.get("dead", false)) and (ids.has(cid) if ids.size() > 0 else str(ch.get("owner_user_id", "")) != ""):
			out.append(cid)
	if out.is_empty():      # hra u stolu: postavy hráče nemají
		out = s.get("characters", {}).keys().filter(func(c): return bool(s["characters"][c].get("approved", false)) and not bool(s["characters"][c].get("dead", false)))
	return out


static func _split(r, conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	var loot := _open_one(r, conn_id, camp, "loots", str(p.get("loot_id", "")), is_dm, rid)
	if loot.is_empty():
		return
	var chars: Dictionary = camp.state["characters"]
	var ids := party(camp.state)
	if is_dm and (p.get("char_ids", []) as Array).size() > 0:
		ids = []
		for c in p["char_ids"]:
			if chars.has(str(c)) and not ids.has(str(c)):
				ids.append(str(c))
	elif not is_dm and not ids.any(func(c): return str(chars[c].get("owner_user_id", "")) == uid):
		r._err(conn_id, "not_owner", "Peníze dělí ten, kdo byl u toho.", rid)
		return
	if ids.is_empty() or int(loot["cp"]) <= 0:
		r._err(conn_id, "cannot", "Není co dělit, nebo mezi koho.", rid)
		return
	ids.sort()
	var g := camp.next_group()
	var parts := Money.split(int(loot["cp"]), ids.size())
	var evs: Array = [camp.emit(LOOT_TAKEN, {"loot_id": loot["id"], "item": "", "qty": 0, "cp": int(loot["cp"])}, "dm", g)]
	for i in ids.size():
		if int(parts[i]) > 0:
			var n: Dictionary = chars[ids[i]].duplicate(true)
			Money.put(n, Money.total(n) + int(parts[i]))
			evs.append(ItemCommands.save(camp, camp.engine.content, n, "dostává z kořisti %s" % Money.text(parts[i]), g, {"cp": int(parts[i])}))
	if (loot["items"] as Array).is_empty():
		evs.append(camp.emit(LOOT_DELETED, {"loot_id": loot["id"]}, "dm", g))
	r._commit(camp, evs)
	r._ok(conn_id, rid)
