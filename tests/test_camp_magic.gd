# test_camp_magic.gd – kouzla mimo souboj: sloty, rituály, léčení a probuzení, Aid, Mage Armor, bobule, Lay On Hands, server a dlouhý odpočinek.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")

var inbox: Dictionary = {}


func _pc(cls: String, level: int, id: String, hp: int = -1, over: Dictionary = {}) -> Dictionary:
	var ch: Dictionary = CharacterBuilder.build(F.auto_choices(cls, "human", level, over), F.db())["character"]
	ch["id"] = id
	ch["name"] = id.capitalize()
	if hp >= 0:
		ch["hp"]["current"] = hp
	return ch


func _slots(ch: Dictionary, k: int = 1) -> int:
	return int(CharacterBuilder.derive(ch, F.db())["slots"][str(k)]["current"])


func _cast(chars: Dictionary, who: String, sid: String, way: String, targets: Array, forced: Array = [], dm: bool = false) -> Dictionary:
	var d := Dice.new(5)
	d.force(forced)
	return CampMagic.cast(chars, who, sid, way, targets, F.db(), d, dm)


func test_healing_costs_a_slot() -> void:
	var chars := {"k": _pc("cleric", 3, "k", -1, {"prepared": ["cure_wounds", "bless", "healing_word", "guiding_bolt", "aid", "prayer_of_healing"]}), "a": _pc("fighter", 3, "a", 3)}
	var before := _slots(chars["k"])
	var mod := int(CharacterBuilder.derive(chars["k"], F.db())["spellcasting"]["mod"])
	var r := _cast(chars, "k", "cure_wounds", "slot:1", ["a"], [4, 5])
	assert_true(r["ok"], str(r["reason"]))
	var bonus := 3 if CharacterBuilder.derive(chars["k"], F.db())["features"].has("disciple_of_life") else 0
	assert_eq(int(r["changed"]["a"]["hp"]["current"]), 3 + 9 + mod + bonus)
	assert_eq(_slots(r["changed"]["k"]), before - 1)
	assert_true(str(r["text"]).contains("Cure Wounds") and str(r["text"]).contains("HP"))
	assert_eq(int(chars["a"]["hp"]["current"]), 3, "původní data se nemění")
	r = _cast(chars, "k", "cure_wounds", "slot:2", ["a"], [1, 1, 1, 1])
	assert_eq(int(r["changed"]["a"]["hp"]["current"]), 3 + 4 + mod + (4 if bonus > 0 else 0), "vyšší slot, víc kostek")
	assert_false(_cast(chars, "k", "cure_wounds", "slot:1", ["k"])["ok"], "plné HP, slot se neutratí")
	assert_false(_cast(chars, "k", "cure_wounds", "slot:3", ["a"])["ok"], "takový slot nemá")
	assert_false(_cast(chars, "k", "cure_wounds", "ritual", ["a"])["ok"])
	assert_false(_cast(chars, "k", "guiding_bolt", "slot:1", ["a"])["ok"], "zraňující kouzlo sem nepatří")


func test_wakes_the_unconscious() -> void:
	var chars := {"k": _pc("cleric", 1, "k", -1, {"prepared": ["cure_wounds", "bless", "healing_word", "guiding_bolt"]}), "a": _pc("fighter", 1, "a", 0)}
	chars["a"]["conditions"] = [{"id": "unconscious", "source": "", "ends": {}, "tag": "dying"}, {"id": "poisoned", "source": "", "ends": {}}]
	chars["a"]["death_saves"] = {"s": 1, "f": 2}
	var r := _cast(chars, "k", "cure_wounds", "slot:1", ["a"])
	assert_eq(r["changed"]["a"]["conditions"].map(func(x): return x["id"]), ["poisoned"])
	assert_eq(int(r["changed"]["a"]["death_saves"]["f"]), 0)
	chars["a"]["dead"] = true
	assert_false(_cast(chars, "k", "cure_wounds", "slot:1", ["a"])["ok"])


func test_aid_lasts_until_a_long_rest() -> void:
	var db := F.db()
	var chars := {"k": _pc("cleric", 3, "k", -1, {"prepared": ["cure_wounds", "bless", "healing_word", "guiding_bolt", "aid", "prayer_of_healing"]}), "a": _pc("fighter", 3, "a")}
	var mx := int(chars["a"]["hp"]["max"])
	var r := _cast(chars, "k", "aid", "slot:2", ["a", "k"])
	assert_true(r["ok"], str(r["reason"]))
	var a: Dictionary = r["changed"]["a"]
	assert_eq([int(a["hp"]["max"]), int(a["hp"]["current"]), int(CharacterBuilder.derive(a, db)["hp_max"])], [mx + 5, mx + 5, mx + 5])
	assert_false(_cast(r["changed"], "k", "aid", "slot:2", ["a"])["ok"], "nesčítá se")
	# Do souboje jde s vyšším maximem a po něm mu zůstane
	var cr := CharacterBuilder.to_creature(a, db, "x")
	assert_eq(int(cr["hp_max"]), mx + 5)
	cr["hp"] = 4
	assert_eq(CharacterBuilder.sync_from_creature(a, cr)["hp"], {"max": mx + 5, "current": 4, "temp": 0})
	CampMagic.after_long_rest(a)
	assert_eq(int(CharacterBuilder.derive(a, db)["hp_max"]), mx)


func test_rituals_and_plain_spells() -> void:
	var chars := {"w": _pc("wizard", 1, "w")}
	var w: Dictionary = chars["w"]
	w["spellbook"] = w["spellbook"].filter(func(s): return s != "detect_magic") + ["detect_magic"]
	w["prepared"] = w["prepared"].filter(func(s): return s != "detect_magic")
	assert_eq(CampMagic.ways(w, F.db(), "detect_magic").map(func(x): return x["id"]), ["ritual"], "jen v knize: jedině rituál")
	var before := _slots(w)
	var r := _cast(chars, "w", "detect_magic", "ritual", [])
	assert_true(r["ok"], str(r["reason"]))
	assert_eq(_slots(r["changed"]["w"]), before)
	assert_true(str(r["text"]).contains("rituál"))
	w["prepared"] = ["mage_armor", "disguise_self", "magic_missile", "shield"]
	w["spellbook"] = w["spellbook"] + ["mage_armor", "disguise_self"]
	r = _cast(chars, "w", "disguise_self", "slot:1", [])
	assert_eq([r["ok"], _slots(r["changed"]["w"])], [true, before - 1])
	r = _cast(chars, "w", "mage_armor", "slot:1", ["w"])
	assert_true(r["ok"], str(r["reason"]))
	assert_true(Creature.has_effect(CharacterBuilder.to_creature(r["changed"]["w"], F.db(), "x"), "mage_armor"), "platí i v souboji")
	assert_false(CampMagic.options(w, F.db()).any(func(o): return ["shield", "magic_missile"].has(o["id"])))


func test_goodberries() -> void:
	var db := F.db()
	var chars := {"d": _pc("druid", 1, "d", 3, {"prepared": ["goodberry", "cure_wounds", "entangle", "faerie_fire"]})}
	var r := _cast(chars, "d", "goodberry", "slot:1", [])
	assert_true(r["ok"], str(r["reason"]))
	var d: Dictionary = r["changed"]["d"]
	var ate := ItemCommands.use(d, db, "goodberry", Dice.new(1))
	assert_eq([int(ate["character"]["hp"]["current"]), int(Items.usable(ate["character"], db)["item:goodberry"])], [4, 9])
	CampMagic.after_long_rest(d)
	assert_false(Items.usable(d, db).has("item:goodberry"), "po dlouhém odpočinku zmizí")


func test_lay_on_hands() -> void:
	var chars := {"p": _pc("paladin", 2, "p"), "a": _pc("fighter", 1, "a", 2)}
	var r := CampMagic.lay_on_hands(chars, "p", "a", 4, F.db())
	assert_true(r["ok"], str(r["reason"]))
	assert_eq([int(r["changed"]["a"]["hp"]["current"]), int(r["changed"]["p"]["resources"]["lay_on_hands"]["current"])], [6, 6])
	r = CampMagic.lay_on_hands(r["changed"], "p", "a", 50, F.db())
	assert_eq(int(r["changed"]["p"]["resources"]["lay_on_hands"]["current"]), 6 - mini(6, int(chars["a"]["hp"]["max"]) - 6), "jen kolik je potřeba")


func test_revive_needs_the_dm() -> void:
	var chars := {"k": _pc("cleric", 5, "k", -1, {"prepared": ["revivify", "cure_wounds", "bless", "aid", "healing_word", "guiding_bolt", "lesser_restoration", "prayer_of_healing", "dispel_magic"]}), "a": _pc("fighter", 1, "a", 0)}
	chars["a"]["dead"] = true
	assert_true(str(_cast(chars, "k", "revivify", "slot:3", ["a"])["reason"]).contains("DM"))
	var r := _cast(chars, "k", "revivify", "slot:3", ["a"], [], true)
	assert_eq([r["ok"], bool(r["changed"]["a"]["dead"]), int(r["changed"]["a"]["hp"]["current"])], [true, false, 1])


func test_potion_of_speed_has_no_lethargy() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("a", [4, 4])], F.grid(12, 12))
	var ctx := ResolutionContext.new()
	eng.add_effect(st, ctx, "a", "haste", {"name": "Potion of Speed", "source_id": "a", "ends": {"type": "long"}})
	eng.remove_effect(st, ctx, "a", int(Creature.effects_of(st.creature("a"), "haste")[0]["eid"]), "dm")
	assert_false(Conditions.has(st.creature("a"), "incapacitated"))


# --- Server ------------------------------------------------------------------------------------

func _msg(core: ServerCore, conn: int, t: String, p: Dictionary) -> Dictionary:
	core.handle(conn, {"t": t, "p": p, "id": "q"})
	var got: Array = inbox.get(conn, []).filter(func(m): return m.get("t", "") in [Protocol.OK, Protocol.ERROR])
	return got.back() if got.size() > 0 else {}


func test_over_the_network() -> void:
	inbox = {}
	var core := ServerCore.new(OS.get_user_data_dir().path_join("test_cm_%d" % Time.get_ticks_usec()), true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	core.log_enabled = false
	for pair in [[1, "dm"], [2, "hrac1"], [3, "hrac2"]]:
		core.connect_client(pair[0])
		_msg(core, pair[0], Protocol.AUTH_DEV, {"username": pair[1]})
		_msg(core, pair[0], Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(core, 2, Protocol.CHAR_CLAIM, {"char_id": "ch_mara"})
	var get := func(id: String) -> Dictionary: return core.get_campaign("demo").state["characters"][id]
	get.call("ch_thorin")["hp"]["current"] = 1
	var heal := {"char_id": "ch_mara", "spell_id": "cure_wounds", "way": "slot:1", "char_ids": ["ch_thorin"]}
	assert_eq(_msg(core, 3, Protocol.CHAR_CAST, heal)["p"].get("code", ""), "not_owner")
	assert_eq(_msg(core, 2, Protocol.CHAR_CAST, heal)["t"], Protocol.OK)
	assert_true(int(get.call("ch_thorin")["hp"]["current"]) > 1)
	assert_eq(_slots(get.call("ch_mara")), 1)
	assert_eq(_msg(core, 2, Protocol.CHAR_CAST, heal.merged({"char_ids": ["nikdo"]}, true))["p"].get("code", ""), "bad_target")
	get.call("ch_thorin")["hp"]["current"] = 1
	_msg(core, 1, "dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin"], "reveal_hidden": true})
	assert_eq(_msg(core, 2, Protocol.CHAR_CAST, heal)["p"].get("code", ""), "in_combat", "cíl je v souboji")
	_msg(core, 1, "dm.end_combat", {})
	_msg(core, 1, "dm.long_rest", {})
	assert_eq(_slots(get.call("ch_mara")), 2)
