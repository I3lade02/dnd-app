# test_items.gd – vybavení: nasazování a naladění, kouzelné varianty, účinky předmětů, lektvary a svitky v souboji i mimo něj,
# opisování svitků, předávání mezi postavami, data předmětů.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")

var inbox: Dictionary = {}


func _char(cls: String, level: int, inv: Array, species: String = "human") -> Dictionary:
	var ch: Dictionary = CharacterBuilder.build(F.auto_choices(cls, species, level), F.db())["character"]
	ch["inventory"] = ch["inventory"].filter(func(i): return F.db().armor(str(i["item"])).is_empty()) + inv
	return ch


func _on(item: String, tuned: bool = false) -> Dictionary:
	return {"item": item, "qty": 1, "equipped": true, "attuned": tuned}


func _cr(cls: String, level: int, inv: Array, pos: Array, cid: String = "a") -> Dictionary:
	var c := CharacterBuilder.to_creature(_char(cls, level, inv), F.db(), cid)
	c["pos"] = pos
	return c


func test_magic_weapon_and_armor() -> void:
	var db := F.db()
	var plain := CharacterBuilder.derive(_char("fighter", 1, [{"item": "longsword", "qty": 1}, _on("chain_mail")]), db)
	var magic := CharacterBuilder.derive(_char("fighter", 1, [{"item": "longsword+1", "qty": 1}, _on("chain_mail+1"), _on("shield+2")]), db)
	var a0: Dictionary = plain["attacks"].filter(func(a): return a["id"] == "longsword")[0]
	var a1: Dictionary = magic["attacks"].filter(func(a): return a["id"] == "longsword+1")[0]
	assert_eq(int(a1["to_hit"]), int(a0["to_hit"]) + 1)
	assert_eq(int(a1["damage"][0]["bonus"]), int(a0["damage"][0]["bonus"]) + 1)
	assert_eq(a1["name"], "Longsword +1")
	assert_eq(int(magic["ac"]), int(plain["ac"]) + 1 + 2 + 2)
	assert_eq(db.item_name("plate_armor+mithral"), "Mithral Plate Armor")
	assert_eq(db.armor("plate_armor+mithral")["stealth_disadvantage"], false)
	assert_true(db.armor("leather_armor+mithral").is_empty(), "mithral jen střední a těžká")
	assert_true(db.weapon("longbow+flame_tongue").is_empty(), "Flame Tongue jen na blízko")
	assert_true(db.weapon("longsword+4").is_empty())
	assert_eq(db.all("weapons").filter(func(w): return str(w["id"]).contains("+")).size(), 0, "varianty se nepletou do nabídek")


func test_attunement_and_mastery_of_magic_weapon() -> void:
	var ch := _char("fighter", 1, [{"item": "greatsword+flame_tongue", "qty": 1}])
	ch["weapon_masteries"] = ["greatsword", "longbow", "dagger"]
	var d := CharacterBuilder.derive(ch, F.db())
	var a: Dictionary = d["attacks"].filter(func(x): return x["id"] == "greatsword+flame_tongue")[0]
	assert_eq(a["damage"].size(), 1, "bez naladění obyčejný meč")
	assert_eq(a["mastery"], "graze", "mistrovství platí i pro kouzelnou variantu")
	ch["inventory"].back()["attuned"] = true
	a = CharacterBuilder.derive(ch, F.db())["attacks"].filter(func(x): return x["id"] == "greatsword+flame_tongue")[0]
	assert_eq(a["damage"][1], {"dice": "2d6", "bonus": 0, "type": "fire"})


func test_worn_items() -> void:
	var db := F.db()
	var base := CharacterBuilder.derive(_char("wizard", 3, []), db)
	var d := CharacterBuilder.derive(_char("wizard", 3, [_on("cloak_of_protection", true), _on("amulet_of_health", true), _on("wand_of_the_war_mage_1", true),
		_on("goggles_of_night"), _on("boots_of_elvenkind"), _on("ring_of_resistance_fire")]), db)
	assert_eq(int(d["ac"]), int(base["ac"]) + 1)
	assert_eq(int(d["saves"]["int"]), int(base["saves"]["int"]) + 1)
	assert_eq(int(d["abilities"]["con"]), 19)
	assert_eq(int(d["hp_max"]), int(base["hp_max"]) + 3 * (4 - Ability.mod(int(base["abilities"]["con"]))), "Con 19 = víc HP za každou úroveň")
	assert_eq(int(d["spellcasting"]["attack"]), int(base["spellcasting"]["attack"]) + 1)
	assert_eq(int(d["spellcasting"]["dc"]), int(base["spellcasting"]["dc"]))
	assert_eq(int(d["darkvision"]), 60)
	assert_has(d["features"], "stealth_advantage")
	assert_has(d["resist"], "fire")
	var off := CharacterBuilder.derive(_char("wizard", 3, [_on("cloak_of_protection", false)]), db)
	assert_eq(int(off["ac"]), int(base["ac"]), "bez naladění nic")
	var mo := CharacterBuilder.derive(_char("monk", 1, [_on("bracers_of_defense", true)]), db)
	assert_eq(int(mo["ac"]), int(CharacterBuilder.derive(_char("monk", 1, []), db)["ac"]) + 2)


func test_equip_rules() -> void:
	var db := F.db()
	var ch := _char("fighter", 1, [_on("chain_mail"), {"item": "plate_armor", "qty": 1}, {"item": "cloak_of_protection", "qty": 1}, {"item": "ring_of_protection", "qty": 1},
		{"item": "stone_of_good_luck", "qty": 1}, {"item": "bracers_of_archery", "qty": 1}, {"item": "rope", "qty": 1}, {"item": "wand_of_the_war_mage_1", "qty": 1}])
	var r := Items.change(ch, db, "plate_armor", "equip")
	assert_true(r["ok"], r["reason"])
	var eq: Array = r["character"]["inventory"].filter(func(i): return bool(i.get("equipped", false)) and Items.slot_of(Items.def_of(db, i["item"])) == "armor").map(func(i): return i["item"])
	assert_eq(eq, ["plate_armor"], "nová zbroj nahradí starou")
	assert_false(Items.change(ch, db, "rope", "equip")["ok"])
	assert_false(Items.change(_char("wizard", 1, [{"item": "plate_armor", "qty": 1}]), db, "plate_armor", "equip")["ok"], "kouzelník plát neumí")
	assert_false(Items.change(ch, db, "wand_of_the_war_mage_1", "attune")["ok"], "jen pro sesilatele")
	for i in ["cloak_of_protection", "ring_of_protection", "stone_of_good_luck"]:
		ch = Items.change(ch, db, i, "attune")["character"]
	assert_false(Items.change(ch, db, "bracers_of_archery", "attune")["ok"], "nejvýš tři")
	assert_false(Items.change(ch, db, "nic", "equip")["ok"])


func test_potion_in_combat_and_sync() -> void:
	var eng := F.engine()
	var ch := _char("fighter", 1, [{"item": "potion_of_healing", "qty": 2}])
	var c := CharacterBuilder.to_creature(ch, F.db(), "a")
	c["pos"] = [1, 1]
	c["hp"] = 3
	var ally := F.hero("b", [2, 1])
	ally["hp"] = 0
	var st := F.start(eng, [c, ally, F.monster("bandit", "m", [8, 8])], F.grid())
	eng.add_effect(st, ResolutionContext.new(), "a", "rage", {"name": "Rage", "source_id": "a", "ends": {"type": "long"}})
	var r := F.act(eng, st, "a", {"type": "cast", "spell_id": "item:potion_of_healing", "targets": ["a"]}, [2, 3])
	assert_true(r["ok"], r["reason"])
	assert_eq(int(st.creature("a")["hp"]), 3 + 2 + 3 + 2, "2d4+2, i v Rage")
	assert_eq(int(st.creature("a")["turn"]["bonus"]), 0)
	assert_eq(int(st.creature("a")["turn"]["action"]), 1, "akce zůstala")
	assert_eq(int(st.creature("a")["resources"]["item:potion_of_healing"]["current"]), 1)
	assert_false(F.act(eng, st, "a", {"type": "cast", "spell_id": "item:potion_of_healing", "targets": ["b"]})["ok"], "bonusová akce už není")
	var back := CharacterBuilder.sync_from_creature(ch, st.creature("a"))
	assert_eq(back["inventory"].filter(func(i): return i["item"] == "potion_of_healing")[0]["qty"], 1)
	assert_false(back["resources"].keys().any(func(k): return str(k).begins_with("item:")))
	F.act(eng, st, "a", {"type": "end_turn"})


func test_all_consumables_work() -> void:
	var db := F.db()
	for g in db.all("gear"):
		if not g.has("use"):
			continue
		var eng := F.engine()
		var foe := F.monster("zombie", "z", [3, 1])
		var down := F.hero("d", [1, 2])
		down["hp"] = 0
		var st := F.start(eng, [_cr("fighter", 5, [{"item": g["id"], "qty": 1}], [1, 1]), foe, down], F.grid())
		var sp := db.spell("item:" + str(g["id"]))
		var tgt := "a"
		if sp.has("replaces_attack"):
			tgt = "z"
		elif str(sp["target"].get("allow", "")) == "down":
			tgt = "d"
		var r := F.act(eng, st, "a", {"type": "cast", "spell_id": "item:" + str(g["id"]), "targets": [tgt]}, [1, 1, 1, 1])
		assert_true(r["ok"], "%s: %s" % [g["id"], r["reason"]])
		F.settle(eng, st, r)
		assert_eq(int(st.creature("a")["resources"]["item:" + str(g["id"])]["current"]), 0, str(g["id"]))
		F.act(eng, st, "a", {"type": "end_turn"})


func test_alchemists_fire_burns_and_holy_water() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_cr("fighter", 5, [{"item": "alchemists_fire", "qty": 1}, {"item": "holy_water", "qty": 1}], [1, 1]), F.monster("bandit", "m", [4, 1])], F.grid())
	st.creature("m")["hp"] = 11
	assert_false(F.act(eng, st, "a", {"type": "cast", "spell_id": "item:holy_water", "targets": ["m"]})["ok"], "svěcená voda na člověka ne")
	var r := F.act(eng, st, "a", {"type": "cast", "spell_id": "item:alchemists_fire", "targets": ["m"]}, [1, 3])
	assert_true(r["ok"], r["reason"])
	assert_eq(int(st.creature("m")["hp"]), 8)
	assert_eq(int(st.creature("a")["turn"]["attacks_left"]), 1, "nahradilo jen jeden ze dvou útoků")
	F.act(eng, st, "a", {"type": "end_turn"}, [2])
	assert_eq(int(st.creature("m")["hp"]), 6, "hoří na začátku tahu")


func test_scroll() -> void:
	var eng := F.engine()
	var w := _cr("wizard", 5, [{"item": "scroll:fireball", "qty": 1}, {"item": "scroll:cure_wounds", "qty": 1}], [1, 1])
	assert_has(w["spells"], "scroll:fireball")
	assert_not_has(w["spells"], "scroll:cure_wounds", "není v seznamu kouzelníka")
	var foe := F.monster("bandit", "m", [8, 8])
	foe["hp"] = 100
	foe["hp_max"] = 100
	var st := F.start(eng, [w, foe], F.grid(20, 20))
	var slots := str(st.creature("a")["slots"])
	var r := F.act(eng, st, "a", {"type": "cast", "spell_id": "scroll:fireball", "point": [8, 8]}, [1, 1, 1, 1, 1, 1, 1, 1, 1])
	assert_true(r["ok"], r["reason"])
	assert_eq(100 - int(st.creature("m")["hp"]), 8, "8d6 bez slotu")
	assert_eq(str(st.creature("a")["slots"]), slots)
	assert_eq(int(F.find(r["events"], "save_resolved")[0]["data"].get("dc", 15)), 15)
	assert_eq(int(st.creature("a")["resources"]["scroll:fireball"]["current"]), 0)
	assert_eq(F.db().item_name("scroll:fireball"), "Svitek: Fireball")


func test_adamantine_and_displacement() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.monster("bandit", "m", [2, 1]), _cr("fighter", 1, [_on("chain_mail+adamantine"), _on("cloak_of_displacement", true)], [1, 1])], F.grid())
	var atk: Dictionary = st.creature("m")["attacks"][0]
	assert_eq(AttackAction.attack_advantage(eng, st, st.creature("m"), st.creature("a"), atk)["mode"], "dis")
	st.creature("a")["features"].erase("displacement")
	var r := F.act(eng, st, "m", {"type": "attack", "attack_id": atk["id"], "target_id": "a"}, [20, 1, 1])
	assert_false(bool(F.find(r["events"], "attack_resolved")[0]["data"]["crit"]), "adamant zruší kritický zásah")


# --- Server ------------------------------------------------------------------------------------

func _msg(core: ServerCore, conn: int, t: String, p: Dictionary) -> Dictionary:
	core.handle(conn, {"t": t, "p": p, "id": "q"})
	var got: Array = inbox.get(conn, []).filter(func(m): return m.get("t", "") in [Protocol.OK, Protocol.ERROR])
	return got.back() if got.size() > 0 else {}


func test_server_flow() -> void:
	inbox = {}
	var core := ServerCore.new(OS.get_user_data_dir().path_join("test_it_%d" % Time.get_ticks_usec()), true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	core.log_enabled = false
	for pair in [[1, "dm"], [2, "hrac1"]]:
		core.connect_client(pair[0])
		_msg(core, pair[0], Protocol.AUTH_DEV, {"username": pair[1]})
		_msg(core, pair[0], Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(core, 2, Protocol.CHAR_CLAIM, {"char_id": "ch_elarin"})
	var get := func(id: String) -> Dictionary: return core.get_campaign("demo").state["characters"][id]
	var count := func(id: String, item: String) -> int:
		var n := 0
		for i in get.call(id)["inventory"]:
			if i["item"] == item:
				n += int(i["qty"])
		return n
	for it in ["potion_of_healing", "scroll:grease", "amulet_of_health", "dagger+1"]:
		assert_eq(_msg(core, 1, "dm.give_item", {"char_id": "ch_elarin", "item": it, "qty": 2, "gold": 30})["t"], Protocol.OK, it)
	assert_eq(_msg(core, 1, "dm.give_item", {"char_id": "ch_elarin", "item": "dagger+9"})["p"].get("code", ""), "bad_item")
	assert_eq(_msg(core, 1, "dm.give_item", {"char_id": "ch_elarin", "item": "klíč + mapa"})["t"], Protocol.OK, "vlastní text projde")
	assert_eq(_msg(core, 2, Protocol.CHAR_ITEM, {"char_id": "ch_mara", "item": "mace", "op": "drop"})["p"].get("code", ""), "not_owner")
	assert_eq(_msg(core, 2, Protocol.CHAR_ITEM, {"char_id": "ch_elarin", "item": "potion_of_healing", "op": "use"})["p"].get("code", ""), "cannot", "plné HP")
	var hp0 := int(get.call("ch_elarin")["hp"]["max"])
	_msg(core, 2, Protocol.CHAR_ITEM, {"char_id": "ch_elarin", "item": "amulet_of_health", "op": "equip"})
	_msg(core, 2, Protocol.CHAR_ITEM, {"char_id": "ch_elarin", "item": "amulet_of_health", "op": "attune"})
	assert_true(int(get.call("ch_elarin")["hp"]["max"]) > hp0, "vyšší Odolnost = vyšší maximum")
	get.call("ch_elarin")["hp"]["current"] = 1
	assert_eq(_msg(core, 2, Protocol.CHAR_ITEM, {"char_id": "ch_elarin", "item": "potion_of_healing", "op": "use"})["t"], Protocol.OK)
	assert_true(int(get.call("ch_elarin")["hp"]["current"]) >= 5)
	assert_eq(count.call("ch_elarin", "potion_of_healing"), 1)
	assert_eq(_msg(core, 2, Protocol.CHAR_ITEM, {"char_id": "ch_elarin", "item": "scroll:grease", "op": "learn"})["t"], Protocol.OK)
	assert_has(get.call("ch_elarin")["spellbook"], "grease")
	assert_eq(CharacterBuilder.validate(get.call("ch_elarin"), F.db()), [], "kniha s opsaným kouzlem je platná")
	assert_eq(_msg(core, 2, Protocol.CHAR_ITEM, {"char_id": "ch_elarin", "item": "scroll:grease", "op": "learn"})["p"].get("code", ""), "cannot", "už ho má")
	assert_eq(_msg(core, 2, Protocol.CHAR_ITEM, {"char_id": "ch_elarin", "item": "potion_of_healing", "op": "give", "to_char_id": "ch_mara"})["t"], Protocol.OK)
	assert_eq(count.call("ch_elarin", "potion_of_healing"), 0)
	assert_eq(count.call("ch_mara", "potion_of_healing"), 1)
	_msg(core, 1, "dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_elarin", "ch_mara"], "reveal_hidden": true})
	assert_eq(_msg(core, 2, Protocol.CHAR_ITEM, {"char_id": "ch_elarin", "item": "amulet_of_health", "op": "unequip"})["p"].get("code", ""), "in_combat")
	assert_has(core.get_campaign("demo").combat.creature("pc_ch_mara")["spells"], "item:potion_of_healing")
	core.get_campaign("demo").combat.creature("pc_ch_mara")["resources"]["item:potion_of_healing"]["current"] = 0
	_msg(core, 1, "dm.end_combat", {})
	assert_eq(count.call("ch_mara", "potion_of_healing"), 0, "vypitý lektvar po souboji zmizí z inventáře")


func test_gear_data() -> void:
	var known := ["ac", "ac_unarmored", "saves", "checks", "spell_attack", "bow_damage", "darkvision", "speed_min", "set", "skills", "features", "resist", "slot", "attune", "spellcaster"]
	for g in F.db().all("gear"):
		if g.has("wear"):
			assert_true(Items.SLOT_NAMES.has(str(g["wear"]["slot"])), str(g["id"]))
			for k in g["wear"]:
				assert_has(known, k, str(g["id"]))
		if g.has("use") or g.has("wear"):
			assert_ne(str(g.get("desc", "")), "", str(g["id"]))


func test_only_cantrips_scale_with_level() -> void:
	var db := F.db()
	var c := {"level": 5}
	assert_eq(MagicAction.scale_dice("1d8", db.spell("divine_spark_heal"), c, 0), "1d8", "Divine Spark roste až na 7. úrovni")
	assert_eq(MagicAction.scale_dice("2d6", db.spell("lands_aid"), c, 0), "2d6")
	assert_eq(MagicAction.scale_dice("1d10", db.spell("breath_cone"), c, 0), "2d10")
	assert_eq(MagicAction.scale_dice("1d10", db.spell("fire_bolt"), c, 0), "2d10")
	assert_eq(MagicAction.scale_dice("2d4+2", db.spell("item:potion_of_healing"), c, 0), "2d4+2")
