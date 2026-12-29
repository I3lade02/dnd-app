# test_adventures.gd – výpravy: texty bez děr, souboje v rozpočtu a na platných polích, uložení naráz, úklid, tajemství před hráči.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")

var inbox: Dictionary = {}


func _make(over: Dictionary = {}) -> Dictionary:
	var o := {"levels": [3, 3, 3], "seeds": {"story": 5, "map": 6, "fights": 7}}
	o.merge(over, true)
	return AdventureGen.make(o, F.db())


func test_every_theme_and_place() -> void:
	var db := F.db()
	for t in AdventureGen.data()["themes"]:
		for kind in t["maps"]:
			for lv in [[1, 1, 1], [3, 3], [5, 5, 5, 5], [2]]:
				if not AdventureGen.fits(t, lv, db):
					continue
				var a := _make({"theme": t["id"], "kind": kind, "levels": lv, "length": "short" if lv.size() < 3 else "standard"})
				var tag := "%s/%s/%s" % [t["id"], kind, str(lv)]
				var txt := JSON.stringify(AdventureGen.package(a, "t1", db)["adventure"])
				assert_false(txt.contains("{npc}") or txt.contains("{boss}") or txt.contains("{dc}") or txt.contains("{dmg}") or txt.contains("{cover}"), tag + " " + txt.left(200))
				assert_true(a["title"] != "" and a["boss_name"] != "" and a["rooms"].size() >= 4, tag)
				assert_eq(a["rooms"].filter(func(r): return r["name"] == "" or r["read_aloud"] == "").size(), 0, tag)
				var high := int(EncounterMath.party_budget(lv)["high"])
				for f in a["fights"]:
					assert_true(int(f["xp"]) <= high and f["monsters"].size() >= 1, "%s %s: %d XP, strop %d" % [tag, f["name"], f["xp"], high])
				assert_eq(a["fights"].filter(func(f): return f["boss"]).size(), 1, tag)
				for enc in AdventureGen.package(a, "t1", db)["encounters"]:
					assert_eq(ContentValidator.check_encounter(enc, AdventureGen.package(a, "t1", db)["map"], db), [], tag)


func test_parts_can_be_rerolled_alone() -> void:
	var a := _make({"theme": "undead", "kind": "dungeon"})
	assert_eq(JSON.stringify(_make({"theme": "undead", "kind": "dungeon"})["gen"]["map"]), JSON.stringify(a["gen"]["map"]), "stejná semínka, stejná výprava")
	var b := _make({"theme": "undead", "kind": "dungeon", "seeds": {"story": 5, "map": 6, "fights": 99}})
	assert_eq([b["title"], b["hook"], b["gen"]["map"]["walls"].size()], [a["title"], a["hook"], a["gen"]["map"]["walls"].size()])
	assert_true(JSON.stringify(b["fights"]) != JSON.stringify(a["fights"]))
	var c := _make({"theme": "undead", "kind": "dungeon", "seeds": {"story": 5, "map": 100, "fights": 7}})
	assert_eq(c["title"], a["title"])
	assert_true(JSON.stringify(c["gen"]["map"]["walls"]) != JSON.stringify(a["gen"]["map"]["walls"]))


func _msg(core: ServerCore, conn: int, t: String, p: Dictionary) -> Dictionary:
	core.handle(conn, {"t": t, "p": p, "id": "q"})
	var got: Array = inbox.get(conn, []).filter(func(m): return m.get("t", "") in [Protocol.OK, Protocol.ERROR])
	return got.back() if got.size() > 0 else {}


func _core() -> ServerCore:
	inbox = {}
	var core := ServerCore.new(tmp_dir("test_adv"), true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	core.log_enabled = false
	for pair in [[1, "dm"], [2, "hrac1"]]:
		core.connect_client(pair[0])
		_msg(core, pair[0], Protocol.AUTH_DEV, {"username": pair[1]})
		_msg(core, pair[0], Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	return core


func test_save_play_and_delete() -> void:
	var core := _core()
	var pack := AdventureGen.package(_make({"theme": "goblins", "kind": "cave"}), "x1", F.db())
	assert_eq(_msg(core, 2, "dm.save_adventure", pack)["t"], Protocol.ERROR, "hráč ne")
	inbox[2] = []
	var wire: Dictionary = JSON.parse_string(JSON.stringify(pack))
	var r := _msg(core, 1, "dm.save_adventure", wire)
	assert_eq(r["t"], Protocol.OK, str(r))
	var s: Dictionary = core.get_campaign("demo").state
	assert_eq([s["adventures"].size(), s["maps"].has("map_x1"), s["adventures"]["adv_x1"]["encounter_ids"].size()], [1, true, pack["encounters"].size()])
	assert_eq(s["adventures"]["adv_x1"]["levels"], [3, 3, 3])
	assert_false(JSON.stringify(inbox[2]).contains(str(pack["adventure"]["twist"]).left(30)), "hráč se zvrat nedozví")
	assert_false(JSON.stringify(Visibility.filter_campaign(s, "nikdo", false)).contains(str(pack["adventure"]["twist"]).left(30)))
	assert_eq(_msg(core, 1, "dm.save_adventure", wire)["t"], Protocol.ERROR, "dvakrát totéž id ne")
	# Vadný souboj → neuloží se nic
	var bad := AdventureGen.package(_make({"theme": "goblins", "kind": "cave"}), "x2", F.db())
	bad["encounters"][0]["monsters"][0]["monster_id"] = "nic"
	assert_eq(_msg(core, 1, "dm.save_adventure", bad)["t"], Protocol.ERROR)
	assert_false(s["maps"].has("map_x2") or s["adventures"].has("adv_x2"))
	# Úpravy a hra
	assert_eq(_msg(core, 1, "dm.set_adventure", {"adventure_id": "adv_x1", "status": "running", "adventure": {"title": "Nový název"}})["t"], Protocol.OK)
	assert_eq([s["adventures"]["adv_x1"]["title"], s["adventures"]["adv_x1"]["status"], s["adventures"]["adv_x1"]["hook"]], ["Nový název", "running", pack["adventure"]["hook"]])
	assert_eq(_msg(core, 1, "dm.explore_start", {"map_id": "map_x1"})["t"], Protocol.OK)
	assert_eq(_msg(core, 1, "dm.delete_adventure", {"adventure_id": "adv_x1"})["t"], Protocol.ERROR, "hraje se na ní")
	_msg(core, 1, "dm.explore_end", {})
	r = _msg(core, 1, "dm.start_combat", {"encounter_id": pack["encounters"][0]["id"], "character_ids": ["ch_thorin", "ch_mara"]})
	assert_eq(r["t"], Protocol.OK, str(r))
	_msg(core, 1, "dm.end_combat", {})
	# Co hráči znají, ve wiki zůstane
	var q: Dictionary = s["wiki"]["wq_x1"].duplicate(true)
	q["players_know"] = true
	_msg(core, 1, "dm.save_wiki", {"obj": q})
	assert_eq(_msg(core, 1, "dm.delete_adventure", {"adventure_id": "adv_x1"})["t"], Protocol.OK)
	assert_eq([s["adventures"].size(), s["maps"].has("map_x1"), s["encounters"].size(), s["wiki"].has("wq_x1"), s["wiki"].has("wn_x1")], [0, false, 1, true, false])
	assert_eq(_msg(core, 1, "dm.delete_map", {"map_id": "map_cave1"})["t"], Protocol.ERROR, "mapu používá Hlídka goblinů")


func test_old_campaign_without_adventures() -> void:
	var s := Campaign.empty_state("c", "C", "u", "DM")
	assert_false(s.has("adventures"))
	AdventureCommands.apply(s, AdventureCommands.SAVED, {"adventure": {"id": "adv_a"}})
	assert_true(s["adventures"].has("adv_a"))
