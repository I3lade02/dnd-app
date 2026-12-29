# test_portraits.gd – portréty: monstrum a postava v souboji nesou veřejný klíč „portrait“ (monster_id hráči
# nedostanou), volba portrétu postavy (platné id, smazání = výchozí), NPC token s portrétem, homebrew monstrum
# s vlastním portrétem.
extends "res://tests/test_base.gd"

var inbox: Dictionary = {}
var dir := ""


func _core(reuse: bool = false) -> ServerCore:
	if not reuse:
		dir = tmp_dir("test_por")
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


func _events(conn: int, type: String) -> Array:
	var out: Array = []
	for m in inbox.get(conn, []):
		if m.get("t", "") == Protocol.EVENTS:
			for e in m["p"].get("events", []):
				if e.get("type", "") == type:
					out.append(e)
	return out


func _setup(reuse: bool = false) -> ServerCore:
	var core := _core(reuse)
	core.connect_client(1)
	core.connect_client(2)
	_msg(core, 1, Protocol.AUTH_DEV, {"username": "dm"})
	_msg(core, 2, Protocol.AUTH_DEV, {"username": "hrac1"})
	_msg(core, 1, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(core, 2, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	if not reuse:
		_msg(core, 2, Protocol.CHAR_CLAIM, {"char_id": "ch_thorin"})
	return core


func test_creatures_carry_public_portrait() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	var r := _msg(core, 1, "dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin"]})
	assert_eq(r["t"], Protocol.OK, str(r))
	var crs: Dictionary = camp.combat.data["creatures"]
	var gob := 0
	for c in crs.values():
		if str(c.get("monster_id", "")) == "goblin_warrior":
			assert_eq(str(c.get("portrait", "")), "m_goblin_warrior")
			gob += 1
	assert_true(gob > 0, "v encounteru jsou goblini")
	var th: Dictionary = crs["pc_ch_thorin"]
	assert_true(str(th.get("portrait", "")).begins_with("pc_dwarf_fighter_"), str(th.get("portrait", "")))
	# Hráč: portrét vidí, monster_id ne.
	var pv := Visibility.filter_combat(camp.combat.data, {}, "nekdo", false)
	var seen := 0
	for c in pv.get("creatures", {}).values():
		if str(c.get("kind", "")) == "monster":
			assert_false(c.has("monster_id"), "monster_id je tajné")
			assert_eq(str(c.get("portrait", "")), "m_" + str(crs[str(c["id"])].get("monster_id", "")))
			seen += 1
	assert_true(seen > 0, "hráč vidí aspoň jedno monstrum")


func test_character_portrait_choice() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	assert_eq(CharacterBuilder.portrait_of(camp.state["characters"]["ch_thorin"]), "pc_dwarf_fighter_m", "předpřipravená postava má portrét")
	var auto := CharacterBuilder.default_portrait(camp.state["characters"]["ch_thorin"])
	assert_true(auto.begins_with("pc_dwarf_fighter_"), auto)
	assert_eq(_msg(core, 2, Protocol.CHAR_UPDATE, {"char_id": "ch_thorin", "portrait": "pc_elf_wizard_f"})["t"], Protocol.OK)
	assert_eq(str(camp.state["characters"]["ch_thorin"].get("portrait", "")), "pc_elf_wizard_f")
	assert_eq(str(_view(1)["characters"]["ch_thorin"].get("portrait", "")), "pc_elf_wizard_f", "DM vidí")
	# Neplatné id se ignoruje, prázdné vrací výchozí.
	_msg(core, 2, Protocol.CHAR_UPDATE, {"char_id": "ch_thorin", "portrait": "../etc/passwd"})
	assert_eq(str(camp.state["characters"]["ch_thorin"].get("portrait", "")), "pc_elf_wizard_f")
	_msg(core, 2, Protocol.CHAR_UPDATE, {"char_id": "ch_thorin", "portrait": ""})
	assert_false(camp.state["characters"]["ch_thorin"].has("portrait"))
	assert_eq(CharacterBuilder.portrait_of(camp.state["characters"]["ch_thorin"]), auto)
	# Cizí hráč portrét měnit nesmí.
	core.connect_client(3)
	_msg(core, 3, Protocol.AUTH_DEV, {"username": "hrac2"})
	_msg(core, 3, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	assert_eq(_msg(core, 3, Protocol.CHAR_UPDATE, {"char_id": "ch_thorin", "portrait": "pc_orc_rogue_m"})["t"], Protocol.ERROR)


func test_npc_token_and_homebrew_portrait() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	_msg(core, 1, "dm.explore_start", {"map_id": "map_cave1"})
	assert_eq(_msg(core, 1, "dm.explore_token", {"name": "Hostinský", "cell": [3, 8], "portrait": "npc_hostinsky_m"})["t"], Protocol.OK)
	var found := false
	for t in camp.state["explore"]["tokens"].values():
		if str(t.get("name", "")) == "Hostinský":
			assert_eq(str(t.get("portrait", "")), "npc_hostinsky_m")
			found = true
		if str(t.get("char_id", "")) == "ch_thorin":
			assert_true(str(t.get("portrait", "")).begins_with("pc_dwarf_fighter_"), "token postavy má portrét")
	assert_true(found, "NPC token")
	var w := {"name": "Stínový vlk", "size": "medium", "type": "beast", "cr": "1", "ac": 13, "hp": {"avg": 20, "dice": "4d8+2"},
		"speed": {"walk": 40}, "abilities": {"str": 14, "dex": 15, "con": 12, "int": 3, "wis": 12, "cha": 6}, "portrait": "m_wolf",
		"actions": [{"name": "Bite", "kind": "melee", "to_hit": 4, "reach": 5, "damage": [{"dice": "2d4+2", "type": "piercing"}]}]}
	var r := _msg(core, 1, "dm.homebrew_save", {"kind": "monsters", "obj": w})
	assert_eq(r["t"], Protocol.OK, str(r))
	var mid := str(camp.state["homebrew"]["monsters"].keys()[0])
	var cr := (camp.engine.content as ContentDB).monster_to_creature(mid, "m1")
	assert_eq(str(cr.get("portrait", "")), "m_wolf", "homebrew si půjčí portrét")
	w["portrait"] = "Špatné id"
	w["id"] = mid
	_msg(core, 1, "dm.homebrew_save", {"kind": "monsters", "obj": w})
	assert_false(camp.state["homebrew"]["monsters"][mid].has("portrait"), "neplatný portrét zahozen")
	assert_eq(str((camp.engine.content as ContentDB).monster_to_creature(mid, "m1").get("portrait", "")), "m_" + mid)


func test_everything_has_a_portrait() -> void:
	var db := ContentDB.load_default()
	var missing: Array = []
	for m in db.all("monsters"):
		var por := str(m.get("portrait", "m_" + str(m["id"])))
		if not PortraitList.IDS.has(por):
			missing.append(m["id"])
			assert_eq(UISkin.portrait_texture(por), null, "bez obrázku: kolečko s iniciálami")
	missing.sort()
	assert_eq(missing, ["archelon", "black_pudding", "elephant", "hippopotamus", "mammoth", "otyugh", "roper", "shambling_mound", "treant", "xorn"], "na tyhle zatím obrázek není")
	for s in db.all("species"):
		for c in db.all("classes"):
			for g in ["m", "f"]:
				assert_has(PortraitList.IDS, "pc_%s_%s_%s" % [str(s["id"]), CharacterBuilder.portrait_class(str(c["id"])), g])
	for id in PortraitList.IDS:
		assert_true(ResourceLoader.exists("res://client/theme/portraits/%s.jpg" % id), str(id))
