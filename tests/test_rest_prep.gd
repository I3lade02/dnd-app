# test_rest_prep.gd – změna přípravy po dlouhém odpočinku: kdo co smí, kolik položek, jednou za odpočinek, ne v souboji.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")

var inbox: Dictionary = {}


func _core() -> ServerCore:
	inbox = {}
	var c := ServerCore.new(OS.get_user_data_dir().path_join("test_rp_%d" % Time.get_ticks_usec()), true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	c.log_enabled = false
	for i in [[1, "dm"], [2, "hrac1"]]:
		c.connect_client(i[0])
		_msg(c, i[0], Protocol.AUTH_DEV, {"username": i[1]})
		_msg(c, i[0], Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	return c


func _msg(core: ServerCore, conn: int, t: String, p: Dictionary) -> Dictionary:
	core.handle(conn, {"t": t, "p": p, "id": "q"})
	var got: Array = inbox.get(conn, []).filter(func(m): return m.get("t", "") in [Protocol.OK, Protocol.ERROR])
	return got.back() if got.size() > 0 else {}


func _ch(core: ServerCore, id: String) -> Dictionary:
	return core.get_campaign("demo").state["characters"][id]


func test_cleric_after_long_rest_once() -> void:
	var core := _core()
	_msg(core, 2, Protocol.CHAR_CLAIM, {"char_id": "ch_mara"})
	var prep: Array = _ch(core, "ch_mara")["prepared"].duplicate()
	var other: Array = F.db().spells_for_class("cleric", 1).map(func(s): return str(s["id"])).filter(func(s): return not prep.has(s))
	var fresh: Array = other.slice(0, prep.size())
	var r := _msg(core, 2, Protocol.CHAR_PREPARE, {"char_id": "ch_mara", "changes": {"prepared": fresh}})
	assert_eq(r["p"].get("code", ""), "no_rest", "bez odpočinku ne")
	_msg(core, 1, "dm.long_rest", {})
	r = _msg(core, 2, Protocol.CHAR_PREPARE, {"char_id": "ch_mara", "changes": {"prepared": fresh.slice(1)}})
	assert_eq(r["p"].get("code", ""), "invalid_character", "málo kouzel")
	r = _msg(core, 2, Protocol.CHAR_PREPARE, {"char_id": "ch_mara", "changes": {"prepared": fresh, "abilities": {"str": 20}, "level": 5, "cantrips": []}})
	assert_eq(r["t"], Protocol.OK, str(r))
	assert_eq(_ch(core, "ch_mara")["prepared"], fresh)
	assert_eq(int(_ch(core, "ch_mara")["level"]), 1, "nic navíc se nezmění")
	assert_true(_ch(core, "ch_mara")["cantrips"].size() > 0)
	r = _msg(core, 2, Protocol.CHAR_PREPARE, {"char_id": "ch_mara", "changes": {"prepared": prep}})
	assert_eq(r["p"].get("code", ""), "no_rest", "jednou za odpočinek")
	r = _msg(core, 1, Protocol.CHAR_PREPARE, {"char_id": "ch_mara", "changes": {"prepared": prep}})
	assert_eq(r["t"], Protocol.OK, "DM kdykoli")
	r = _msg(core, 2, Protocol.CHAR_PREPARE, {"char_id": "ch_thorin", "changes": {}})
	assert_eq(r["p"].get("code", ""), "not_owner")


func test_fighter_one_mastery_and_not_in_combat() -> void:
	var core := _core()
	var wm: Array = _ch(core, "ch_thorin")["weapon_masteries"].duplicate()
	var free: Array = F.db().all("weapons").filter(func(w): return str(w.get("mastery", "")) != "" and not wm.has(w["id"])).map(func(w): return str(w["id"]))
	var two := wm.duplicate()
	two[0] = free[0]
	two[1] = free[1]
	var r := _msg(core, 1, Protocol.CHAR_PREPARE, {"char_id": "ch_thorin", "changes": {"weapon_masteries": two}})
	assert_eq(r["p"].get("code", ""), "invalid_character", "Fighter mění jen jednu zbraň")
	two[1] = wm[1]
	r = _msg(core, 1, Protocol.CHAR_PREPARE, {"char_id": "ch_thorin", "changes": {"weapon_masteries": two}})
	assert_eq(r["t"], Protocol.OK, str(r))
	_msg(core, 1, "dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin"], "reveal_hidden": true})
	r = _msg(core, 1, Protocol.CHAR_PREPARE, {"char_id": "ch_thorin", "changes": {"weapon_masteries": wm}})
	assert_eq(r["p"].get("code", ""), "in_combat")


func test_rules_by_class() -> void:
	var db := F.db()
	var keys := func(cls: String, lvl: int) -> Array: return CharacterBuilder.rest_changes(F.auto_choices(cls, "human", lvl), db).keys()
	assert_eq(keys.call("bard", 3), [])
	assert_eq(keys.call("sorcerer", 3), [])
	assert_eq(keys.call("druid", 2), ["prepared"])
	assert_has(keys.call("druid", 3), "pick:land")
	assert_has(keys.call("wizard", 1), "cantrips")
	assert_eq(keys.call("monk", 3), [])
	# Paladin: jedno kouzlo, zbraně všechny
	var old: Dictionary = CharacterBuilder.build(F.auto_choices("paladin", "human", 3), db)["character"]
	var pool: Array = db.spells_for_class("paladin", 1).map(func(s): return str(s["id"])).filter(func(s): return not old["prepared"].has(s) and not CharacterBuilder.always_prepared(old, db).has(s))
	var p2: Array = old["prepared"].duplicate()
	p2[0] = pool[0]
	assert_eq(CharacterBuilder.rest_change_errors(old, CharacterBuilder.with_rest_changes(old, {"prepared": p2}, db), db), [])
	p2[1] = pool[1]
	assert_eq(CharacterBuilder.rest_change_errors(old, CharacterBuilder.with_rest_changes(old, {"prepared": p2}, db), db).size(), 1)


func test_druid_land_changes_always_prepared() -> void:
	var db := F.db()
	var old: Dictionary = CharacterBuilder.build(F.auto_choices("druid", "human", 3), db)["character"]
	var land := str(CharacterBuilder.picked(old, "land")[0])
	var others: Array = ["arid", "polar", "temperate", "tropical"].filter(func(x): return not land.ends_with(x))
	var opts: Array = []
	for p in CharacterBuilder.pick_defs(old, db):
		if str(p["key"]) == "land":
			opts = CharacterBuilder.pick_options(old, db, p).map(func(o): return str(o["id"]))
	assert_eq(opts.size(), 4)
	var nw := str(opts.filter(func(x): return x != land)[0])
	var ch := CharacterBuilder.with_rest_changes(old, {"pick:land": [nw]}, db)
	assert_eq(CharacterBuilder.rest_change_errors(old, ch, db), [])
	assert_ne(CharacterBuilder.always_prepared(ch, db), CharacterBuilder.always_prepared(old, db), "jiná krajina, jiná kouzla (%s)" % str(others.size()))


func test_dialog_starts_valid() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	var host := Node.new()
	tree.root.add_child(host)
	for cls in ["cleric", "druid", "wizard", "paladin", "ranger", "fighter", "rogue", "barbarian"]:
		var ch: Dictionary = CharacterBuilder.build(F.auto_choices(cls, "elf", 5), F.db())["character"]
		RestPrepDialog.open(host, F.db(), ch, func(_t, _p): pass)
		var d := host.get_child(host.get_child_count() - 1) as ConfirmationDialog
		var me: RestPrepDialog = d.get_meta("model")
		assert_eq(me.err_l.text, "", cls)
		for k in me.changes:
			assert_eq(me.changes[k].size(), me._need(k), "%s %s" % [cls, k])
		d.free()
	host.free()
