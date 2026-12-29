# test_trade.gd – peníze, ceny podle SRD, kořist z poražených, obchody: nákup, prodej, dělení, co vidí hráči, souběh dvou zájemců.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")

var inbox: Dictionary = {}
var core: ServerCore


func test_money() -> void:
	var ch := {"gold": 12}
	assert_eq(Money.total(ch), 1200)
	Money.put(ch, 1253)
	assert_eq([ch["gold"], ch["cp"], Money.text(Money.total(ch))], [12, 53, "12 zl 5 st 3 md"])
	Money.put(ch, -5)
	assert_eq([ch, Money.text(0)], [{"gold": 0}, "0 zl"])
	assert_eq(Money.split(1000, 3), [334, 333, 333])
	assert_eq(Money.split(10, 0), [])


func test_prices_follow_srd() -> void:
	var db := F.db()
	var gp := func(id: String): return Shop.value(db, id) / 100.0
	assert_eq([gp.call("longsword"), gp.call("chain_mail"), gp.call("torch"), gp.call("potion_of_healing"), gp.call("rations")], [15.0, 75.0, 0.01, 50.0, 0.5])
	assert_eq(gp.call("longsword+1"), 415.0, "Uncommon 400 + meč")
	assert_eq([gp.call("scroll:light"), gp.call("scroll:shield"), gp.call("scroll:misty_step"), gp.call("scroll:fireball")], [30.0, 50.0, 200.0, 300.0])
	assert_eq(gp.call("val:2500:Pohár"), 25.0)
	assert_eq([gp.call("rodinný prsten"), gp.call("scroll:nic")], [0.0, 0.0])
	for g in db.all("gear"):
		assert_true(Shop.value(db, str(g["id"])) > 0 or g["id"] == "goodberry", "%s nemá cenu" % g["id"])
	for k in ["weapons", "armor"]:
		for g in db.all(k):
			assert_true(g.has("cost_gp") or bool(g.get("no_shop", false)), "%s nemá cenu" % g["id"])


func test_item_descriptions() -> void:
	var db := F.db()
	assert_eq([Items.describe(db, "leather_armor"), Items.describe(db, "breastplate"), Items.describe(db, "plate_armor"), Items.describe(db, "shield")],
		["AC 11 + Dex", "AC 14 + Dex (nejvýš 2)", "AC 18, síla 15, nevýhoda na Stealth", "+2 AC"])
	assert_true(Items.describe(db, "dagger").begins_with("1d4 piercing, "))
	assert_eq(Items.describe(db, "val:500:Zub"), "Cennost, v obchodě za ni dostaneš 5 zl.")


func test_shop_stock_and_offers() -> void:
	var db := F.db()
	for kind in Shop.KINDS:
		for size in Shop.SIZES:
			var rnd := RandomNumberGenerator.new()
			rnd.seed = 11
			var s := Shop.make(kind, size, db, rnd)
			assert_true(s["stock"].size() >= 2 and s["name"] != "", "%s %s" % [kind, size])
			var seen := {}
			for e in s["stock"]:
				assert_true(Shop.price(db, s, e) > 0, "%s bez ceny" % e["item"])
				assert_false(seen.has(e["item"]), "%s dvakrát" % e["item"])
				seen[e["item"]] = true
	var smith := {"kind": "smith", "markup": 150, "buy_rate": 50}
	assert_eq(Shop.price(db, smith, {"item": "longsword", "qty": 1}), 2250)
	assert_eq(Shop.price(db, smith, {"item": "longsword", "qty": 1, "price": 7}), 7)
	assert_eq([Shop.offer(db, smith, "longsword"), Shop.offer(db, smith, "torch"), Shop.offer(db, smith, "longsword+1")], [750, 0, 0])
	assert_eq(Shop.offer(db, {"kind": "general", "buy_rate": 50}, "val:2500:Pohár"), 2500, "cennosti za plnou cenu")
	assert_eq(Shop.offer(db, {"kind": "magic", "buy_rate": 50}, "longsword+1"), 20750)


func test_loot_from_monsters() -> void:
	var db := F.db()
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 3
	var wolves := Loot.from_monsters([db.monster("wolf"), db.monster("wolf")], db, rnd)
	assert_eq(wolves, {"cp": 0, "items": []}, "vlk nemá kapsy")
	var sum := 0
	var gear := 0
	for i in 200:
		var l := Loot.from_monsters([db.monster("bandit"), db.monster("bandit"), db.monster("ogre")], db, rnd)
		sum += l["cp"]
		for e in l["items"]:
			assert_true(Shop.value(db, e["item"]) > 0, e["item"])
			gear += 1
	var avg := sum / 200.0 / 100.0
	assert_true(avg > 11.0 and avg < 20.0, "průměr %.1f zl" % avg)
	assert_true(gear > 200, "nějaká výbava zbyde")


# --- Server --------------------------------------------------------------------------------

func _msg(conn: int, t: String, p: Dictionary) -> Dictionary:
	core.handle(conn, {"t": t, "p": p, "id": "q"})
	var got: Array = inbox.get(conn, []).filter(func(m): return m.get("t", "") in [Protocol.OK, Protocol.ERROR])
	return got.back() if got.size() > 0 else {}


func _ok(conn: int, t: String, p: Dictionary) -> void:
	var r := _msg(conn, t, p)
	assert_eq(r.get("t", ""), Protocol.OK, "%s: %s" % [t, str(r.get("p", {}))])


func _code(conn: int, t: String, p: Dictionary) -> String:
	return str(_msg(conn, t, p).get("p", {}).get("code", ""))


func _start(name: String) -> Campaign:
	inbox = {}
	core = ServerCore.new(tmp_dir(name), true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	core.log_enabled = false
	for pair in [[1, "dm"], [2, "hrac1"], [3, "hrac2"]]:
		core.connect_client(pair[0])
		_msg(pair[0], Protocol.AUTH_DEV, {"username": pair[1]})
		_msg(pair[0], Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	return core.get_campaign("demo")


func _heroes(camp: Campaign) -> Array:
	# Dvě schválené postavy, každá svého hráče.
	var out: Array = []
	for conn in [2, 3]:
		var free: Array = camp.state["characters"].values().filter(func(c): return str(c.get("owner_user_id", "")) == "" and bool(c.get("approved", false)))
		_ok(conn, Protocol.CHAR_CLAIM, {"char_id": free[0]["id"]})
		out.append(str(free[0]["id"]))
	for c in camp.state["characters"].values():
		if str(c.get("owner_user_id", "")) != "" and not out.has(str(c["id"])):
			_ok(1, Protocol.CHAR_RELEASE, {"char_id": c["id"]})
	return out


func _last_state(conn: int) -> Dictionary:
	var out := {}
	for m in inbox[conn]:
		if m.get("p", {}).get("campaign") is Dictionary:
			out = m["p"]["campaign"]
	return out


func test_loot_flow() -> void:
	var camp := _start("test_loot")
	var h := _heroes(camp)
	_ok(1, "dm.save_loot", {"loot": {"title": "Truhla", "cp": 1001, "items": [{"item": "longsword", "qty": 1}, {"item": "val:500:Medailonek", "qty": 2}]}})
	var lid: String = camp.state["loots"].keys()[0]
	assert_true(_last_state(2).get("loots", {}).is_empty(), "nezveřejněnou kořist hráč nevidí")
	assert_eq(_code(2, Protocol.LOOT_TAKE, {"loot_id": lid, "char_id": h[0], "item": "longsword"}), "not_found")
	_ok(1, "dm.save_loot", {"loot": {"id": lid, "open": true}})
	assert_eq(_last_state(2)["loots"][lid]["items"].size(), 2)
	assert_eq(_code(2, Protocol.LOOT_TAKE, {"loot_id": lid, "char_id": h[1], "item": "longsword"}), "not_owner")
	var before := TradeCommands.count(camp.state["characters"][h[0]]["inventory"], "longsword")
	_ok(2, Protocol.LOOT_TAKE, {"loot_id": lid, "char_id": h[0], "item": "longsword"})
	assert_eq(TradeCommands.count(camp.state["characters"][h[0]]["inventory"], "longsword"), before + 1)
	assert_eq(_code(3, Protocol.LOOT_TAKE, {"loot_id": lid, "char_id": h[1], "item": "longsword"}), "gone", "druhý přijde pozdě")
	assert_eq(_code(1, "dm.save_loot", {"loot": {"id": lid, "rev": 1, "items": []}}), "changed", "DM nepřepíše novější stav")
	var g0 := Money.total(camp.state["characters"][h[0]])
	var g1 := Money.total(camp.state["characters"][h[1]])
	_ok(3, Protocol.LOOT_SPLIT, {"loot_id": lid})
	var got := [Money.total(camp.state["characters"][h[0]]) - g0, Money.total(camp.state["characters"][h[1]]) - g1]
	got.sort()
	assert_eq(got, [500, 501])
	assert_eq(_code(3, Protocol.LOOT_SPLIT, {"loot_id": lid}), "cannot")
	_ok(3, Protocol.LOOT_TAKE, {"loot_id": lid, "char_id": h[1], "item": "val:500:Medailonek", "qty": 2})
	assert_true(camp.state["loots"].is_empty(), "vybraná kořist zmizí")
	assert_eq(F.db().item_name("val:500:Medailonek"), "Medailonek")


func test_shop_flow() -> void:
	var camp := _start("test_shop")
	var h := _heroes(camp)
	assert_eq(_code(2, "dm.save_shop", {"shop": {"name": "Můj"}}), "not_dm")
	assert_eq(_code(1, "dm.save_shop", {"shop": {"name": ""}}), "bad_input")
	assert_eq(_code(1, "dm.save_shop", {"shop": {"name": "X", "stock": [{"item": "longsword+nic", "qty": 1}]}}), "bad_item")
	_ok(1, "dm.save_shop", {"shop": {"name": "U Kladiva", "kind": "smith", "note": "tajné", "stock": [{"item": "dagger", "qty": 2}, {"item": "arrows", "qty": -1}, {"item": "podivná socha", "qty": 1}, {"item": "plate_armor", "qty": 1}]}})
	var sid: String = camp.state["shops"].keys()[0]
	assert_eq(_code(2, Protocol.SHOP_BUY, {"shop_id": sid, "char_id": h[0], "item": "dagger"}), "not_found", "zavřeno")
	_ok(1, "dm.save_shop", {"shop": {"id": sid, "open": true}})
	var seen: Dictionary = _last_state(2)["shops"][sid]
	assert_eq([seen.has("note"), seen["stock"].size(), camp.state["shops"][sid]["note"]], [false, 4, "tajné"])
	_ok(1, "dm.give_item", {"char_id": h[0], "gold": 100})
	var m0 := Money.total(camp.state["characters"][h[0]])
	_ok(2, Protocol.SHOP_BUY, {"shop_id": sid, "char_id": h[0], "item": "dagger", "qty": 2, "amount": 200})
	assert_eq(Money.total(camp.state["characters"][h[0]]), m0 - 400)
	assert_eq(_code(2, Protocol.SHOP_BUY, {"shop_id": sid, "char_id": h[0], "item": "dagger"}), "gone")
	assert_eq(_code(2, Protocol.SHOP_BUY, {"shop_id": sid, "char_id": h[0], "item": "podivná socha"}), "no_price")
	assert_eq(_code(2, Protocol.SHOP_BUY, {"shop_id": sid, "char_id": h[0], "item": "arrows", "amount": 1}), "changed")
	assert_eq(_code(2, Protocol.SHOP_BUY, {"shop_id": sid, "char_id": h[0], "item": "plate_armor"}), "no_money")
	_ok(2, Protocol.SHOP_BUY, {"shop_id": sid, "char_id": h[0], "item": "arrows", "qty": 20, "amount": 5})
	assert_eq(camp.state["shops"][sid]["stock"].filter(func(e): return e["item"] == "arrows")[0]["qty"], -1, "zásoba bez omezení")
	_ok(2, Protocol.SHOP_SELL, {"shop_id": sid, "char_id": h[0], "item": "dagger", "qty": 1, "amount": 100})
	assert_eq(Money.total(camp.state["characters"][h[0]]), m0 - 400 - 100 + 100)
	assert_eq(camp.state["shops"][sid]["stock"].filter(func(e): return e["item"] == "dagger")[0]["qty"], 1, "prodané si koupí zase jiný")
	assert_eq(_code(2, Protocol.SHOP_SELL, {"shop_id": sid, "char_id": h[0], "item": "arrows", "qty": 1}), "no_offer")
	assert_eq(_code(2, Protocol.SHOP_SELL, {"shop_id": sid, "char_id": h[0], "item": "dagger", "qty": 500}), "no_item")
	# Stav po načtení ze souborů je stejný.
	var again := Campaign.new(camp.id, camp.dir)
	again.load_from_disk()
	assert_eq(str(again.state["shops"][sid]["stock"].size()), str(camp.state["shops"][sid]["stock"].size()))
	_ok(1, "dm.delete_shop", {"shop_id": sid})
	assert_true(camp.state["shops"].is_empty())
