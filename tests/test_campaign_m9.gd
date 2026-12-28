# test_campaign_m9.gd – M9 kampaň: encounter builder (validace, mazání, skrytí před hráči), sezení (start, shrnutí
# z logu, undo se nepočítá, recap, co vidí hráč), nová SRD monstra (převod, ploché zranění navíc).
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")

var inbox: Dictionary = {}


func _core() -> ServerCore:
	var dir := OS.get_user_data_dir().path_join("test_m9_%d" % Time.get_ticks_usec())
	inbox = {}
	var c := ServerCore.new(dir, true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	c.log_enabled = false
	return c


func _msg(core: ServerCore, conn: int, t: String, p: Dictionary) -> Dictionary:
	core.handle(conn, {"t": t, "p": p, "id": "q"})
	var l: Array = inbox.get(conn, [])
	for i in range(l.size() - 1, -1, -1):
		if l[i].get("t", "") == Protocol.OK or l[i].get("t", "") == Protocol.ERROR:
			return l[i]
	return {}


func _view(conn: int) -> Dictionary:
	var l: Array = inbox.get(conn, [])
	for i in range(l.size() - 1, -1, -1):
		if l[i].get("t", "") == Protocol.STATE_PATCH and l[i]["p"].has("campaign"):
			return l[i]["p"]["campaign"]
	return {}


func _setup() -> ServerCore:
	var core := _core()
	core.connect_client(1)
	core.connect_client(2)
	_msg(core, 1, Protocol.AUTH_DEV, {"username": "dm"})
	_msg(core, 2, Protocol.AUTH_DEV, {"username": "hrac1"})
	_msg(core, 1, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(core, 2, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(core, 2, Protocol.CHAR_CLAIM, {"char_id": "ch_thorin"})
	return core


func test_encounter_save_validation_and_delete() -> void:
	var core := _setup()
	var en := {"id": "enc_t", "name": "Test", "map_id": "map_cave1", "notes": "",
		"monsters": [{"monster_id": "ogre", "cell": [0, 0], "name": "Ogre"}]}
	var r := _msg(core, 1, "dm.save_encounter", {"encounter": en})
	assert_eq(r["t"], Protocol.ERROR, "ve zdi")
	en["monsters"] = [{"monster_id": "ogre", "cell": [12, 7], "name": "Ogre"}, {"monster_id": "guard", "cell": [12, 7], "name": "Stráž"}]
	r = _msg(core, 1, "dm.save_encounter", {"encounter": en})
	assert_eq(r["t"], Protocol.ERROR, "obsazené pole")
	en["monsters"][1]["cell"] = [13, 9]
	r = _msg(core, 1, "dm.save_encounter", {"encounter": en})
	assert_eq(r["t"], Protocol.OK, str(r))
	assert_has(core.get_campaign("demo").state["encounters"], "enc_t")
	assert_false(_view(2).has("encounters") and _view(2)["encounters"].has("enc_t"), "hráč encountery nevidí")
	r = _msg(core, 2, "dm.delete_encounter", {"encounter_id": "enc_t"})
	assert_eq(r["t"], Protocol.ERROR, "hráč nesmí mazat")
	r = _msg(core, 1, "dm.delete_encounter", {"encounter_id": "enc_t"})
	assert_eq(r["t"], Protocol.OK)
	assert_false(core.get_campaign("demo").state["encounters"].has("enc_t"))


func test_session_flow_summary_and_recap() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	var r := _msg(core, 2, "dm.session_start", {})
	assert_eq(r["t"], Protocol.ERROR, "jen DM")
	r = _msg(core, 1, "dm.session_start", {"goal": "Doupě", "character_ids": ["ch_thorin", "ch_mara"]})
	assert_eq(r["t"], Protocol.OK, str(r))
	var sid := str(camp.state["active_session"])
	assert_true(sid.begins_with("s_"))
	_msg(core, 1, "dm.give_item", {"char_id": "ch_thorin", "item": "potion_of_healing", "qty": 2, "gold": 15})
	_msg(core, 1, "dm.award_xp", {"amount": 100, "char_ids": ["ch_thorin", "ch_mara"]})
	r = _msg(core, 1, "dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin"]})
	assert_eq(r["t"], Protocol.OK, str(r))
	# Goblin 1 padne (DM nastaví HP), pak konec souboje
	var gid := ""
	for c in camp.combat.creatures():
		if str(c.get("name", "")) == "Goblin 1":
			gid = str(c["id"])
	_msg(core, 1, "dm.set_hp", {"creature_id": gid, "hp": 0})
	_msg(core, 1, "dm.end_combat", {})
	# DM vidí průběžné shrnutí, hráč ne
	var dmv := _view(1)
	assert_true(dmv["sessions"][sid].has("live_summary"))
	assert_false(dmv["sessions"][sid].has("log") and _view(2)["sessions"][sid].has("log"))
	assert_false(_view(2)["sessions"][sid].has("live_summary"))
	r = _msg(core, 1, "dm.session_end", {})
	assert_eq(r["t"], Protocol.OK)
	var ss: Dictionary = camp.state["sessions"][sid]
	var sm: Dictionary = ss["auto_summary"]
	assert_eq(sm["combats"].size(), 1)
	assert_eq(str(sm["combats"][0]["name"]), "Hlídka goblinů")
	assert_eq(int(sm["defeated"].get("Goblin", 0)), 1)
	assert_eq(int(sm["xp"]["Thorin"]), 100)
	assert_eq(int(sm["gold"]["Thorin"]), 15)
	assert_eq(sm["items"].size(), 1)
	var txt := SessionLog.summary_text(ss, camp.state["characters"])
	assert_true(txt.contains("Hlídka goblinů"), txt)
	assert_true(txt.contains("Thorin"), txt)
	assert_eq(str(camp.state["active_session"]), "")
	r = _msg(core, 1, "dm.session_recap", {"session_id": sid, "text": "Družina vyčistila doupě."})
	assert_eq(r["t"], Protocol.OK)
	var pv: Dictionary = _view(2)["sessions"][sid]
	assert_eq(str(pv["dm_summary"]), "Družina vyčistila doupě.")
	assert_true(pv.has("auto_summary"), "hráč vidí shrnutí ukončeného sezení")
	assert_false(pv.has("log"))
	# Druhé sezení téhož dne má jiné id; přežije restart (načtení z disku)
	_msg(core, 1, "dm.session_start", {"goal": "Znovu"})
	assert_ne(str(camp.state["active_session"]), sid)
	var c2 := Campaign.new("demo", camp.dir)
	assert_true(c2.load_from_disk())
	assert_eq(c2.state["sessions"].size(), 2)
	assert_eq(str(c2.state["sessions"][sid]["dm_summary"]), "Družina vyčistila doupě.")


func test_session_tracking_ignores_undone_groups() -> void:
	var s := {"sessions": {"s1": {"id": "s1", "log": [], "undone": []}}, "active_session": "s1", "characters": {}}
	var st := CombatState.new({"creatures": {"pc_a": {"id": "pc_a", "name": "Ana", "kind": "pc"}, "m1": {"id": "m1", "name": "Ogre", "kind": "monster"}}})
	SessionLog.track(s, {"type": "damage_applied", "group": "g1", "data": {"target_id": "pc_a", "source_id": "m1", "amount": 9}}, st)
	SessionLog.track(s, {"type": "damage_applied", "group": "g2", "data": {"target_id": "m1", "source_id": "pc_a", "amount": 7}}, st)
	SessionLog.track(s, {"type": "spell_cast", "group": "g2", "data": {"caster_id": "pc_a", "name": "Fire Bolt"}}, st)
	SessionLog.track(s, {"type": "undo", "group": "g3", "data": {"group": "g2"}}, st)
	var sm := SessionLog.summarize(s["sessions"]["s1"])
	assert_eq(int(sm["damage_taken"]["Ana"]), 9)
	assert_false(sm["damage_dealt"].has("Ana"), "vrácený útok se nepočítá")
	assert_eq(sm["spells"].size(), 0)


func test_new_monsters_convert_and_extra_flat_damage() -> void:
	var db := F.db()
	for mid in ["guard", "cultist", "giant_rat", "hobgoblin_warrior", "tough", "bugbear_warrior", "dire_wolf", "ogre"]:
		var c := db.monster_to_creature(mid, "x")
		assert_false(c.is_empty(), mid)
		assert_true(c["attacks"].size() > 0, mid)
	assert_eq(str(db.monster_to_creature("ogre", "o")["size"]), "large")
	assert_eq(str(db.monster_to_creature("hobgoblin_warrior", "h")["creature_type"]), "fey")
	var eng := F.engine()
	var st := F.start(eng, [F.monster("cultist", "cu", [1, 1]), F.hero("h", [2, 1])], F.grid())
	var r := F.act(eng, st, "cu", {"type": "attack", "attack_id": "ritual_sickle", "target_id": "h"}, [18, 3])
	assert_true(r["ok"], r["reason"])
	var dmg := F.find(r["events"], "damage_applied")
	assert_eq(int(dmg[0]["data"]["amount"]), 3 + 1 + 1, "1d4+1 sečné + 1 nekrotické")


func test_wiki_player_filter_and_delete() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	var r := _msg(core, 1, "dm.save_wiki", {"obj": {"id": "npc_x", "kind": "npc", "title": "Xaver", "body": "Kovář.",
		"dm_note": "Je to špeh.", "statblock_id": "bandit", "links": ["loc_lomna", "sec_hidden", "npc_x"], "players_know": true, "tags": [" kovář ", ""]}})
	assert_eq(r["t"], Protocol.OK, str(r))
	_msg(core, 1, "dm.save_wiki", {"obj": {"id": "sec_hidden", "kind": "secret", "title": "Spiknutí", "body": "…", "players_know": false}})
	var w: Dictionary = camp.state["wiki"]["npc_x"]
	assert_false(w["links"].has("npc_x"), "odkaz sám na sebe se zahodí")
	assert_eq(w["tags"], ["kovář"])
	var pv: Dictionary = _view(2)["wiki"]["npc_x"]
	assert_false(pv.has("dm_note"), "poznámka DM")
	assert_false(pv.has("statblock_id"))
	assert_eq(pv["links"], ["loc_lomna"], "jen známé odkazy")
	assert_false(_view(2)["wiki"].has("sec_hidden"))
	r = _msg(core, 1, "dm.save_wiki", {"obj": {"id": "x2", "title": "  "}})
	assert_eq(r["t"], Protocol.ERROR, "bez názvu")
	r = _msg(core, 1, "dm.delete_wiki", {"wiki_id": "npc_x"})
	assert_eq(r["t"], Protocol.OK)
	assert_false(camp.state["wiki"].has("npc_x"))
	assert_false(_view(2)["wiki"].has("npc_x"))


func test_atomic_save_and_torn_log_line() -> void:
	# Přepis souboru a oprava logu, kterému pád uťal poslední řádek.
	var dir := OS.get_user_data_dir().path_join("test_json_%d" % Time.get_ticks_usec())
	var p := dir.path_join("x.json")
	assert_true(JsonUtil.save_file_atomic(p, {"a": 1}))
	assert_true(JsonUtil.save_file_atomic(p, {"a": 2}))
	assert_eq(int(JsonUtil.load_file(p, {}).get("a", 0)), 2)
	assert_false(FileAccess.file_exists(p + ".tmp"))
	var l := dir.path_join("e.jsonl")
	JsonUtil.append_line(l, {"seq": 1})
	var f := FileAccess.open(l, FileAccess.READ_WRITE)
	f.seek_end()
	f.store_string("{\"seq\": 2, \"ty")
	f.close()
	JsonUtil.repair_lines(l)
	JsonUtil.append_line(l, {"seq": 3})
	assert_eq(JsonUtil.load_lines(l).map(func(e): return int(e["seq"])), [1, 3], "utržený řádek se zahodí, další zůstane celý")
