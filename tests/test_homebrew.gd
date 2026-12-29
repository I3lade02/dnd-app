# test_homebrew.gd – M11 homebrew: monstrum (normalizace, validace, skryté před hráči, encounter a souboj),
# zbraň (útok postavy), kouzlo (v seznamu povolání), podtřída (volba při postupu na 3, text + ruční zdroj,
# krátký odpočinek), mazání použité položky, načtení kampaně z disku.
extends "res://tests/test_base.gd"

var inbox: Dictionary = {}
var dir := ""


func _core(reuse: bool = false) -> ServerCore:
	if not reuse:
		dir = tmp_dir("test_hb")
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


static func _wolf() -> Dictionary:
	return {"name": "Mlžný vlk", "size": "medium", "type": "monstrosity", "ac": 13, "hp": {"avg": 22, "dice": "4d8+4"},
		"speed": {"walk": 40}, "abilities": {"str": 14, "dex": 15, "con": 12, "int": 3, "wis": 12, "cha": 6}, "cr": "1",
		"skills": {"perception": 3}, "actions": [{"name": "Kousnutí", "kind": "melee_weapon", "to_hit": 4, "reach_ft": 5,
		"damage": [{"dice": "2d4+2", "type": "piercing"}, {"dice": "1d4", "type": "cold"}]}]}


func test_monster_normalized_hidden_and_usable_in_combat() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	assert_eq(_msg(core, 2, "dm.homebrew_save", {"kind": "monsters", "obj": _wolf()})["t"], Protocol.ERROR, "jen DM")
	var bad := _wolf()
	bad["actions"][0]["damage"][0]["dice"] = "2k4"
	assert_eq(_msg(core, 1, "dm.homebrew_save", {"kind": "monsters", "obj": bad})["t"], Protocol.ERROR, "špatné kostky")
	bad = _wolf()
	bad["cr"] = "1/3"
	assert_eq(_msg(core, 1, "dm.homebrew_save", {"kind": "monsters", "obj": bad})["t"], Protocol.ERROR, "špatné CR")
	var w := _wolf()
	w["id"] = "goblin_warrior"     # pokus přepsat SRD → dostane vlastní hb_ id
	var r := _msg(core, 1, "dm.homebrew_save", {"kind": "monsters", "obj": w})
	assert_eq(r["t"], Protocol.OK, str(r))
	var hb: Dictionary = camp.state["homebrew"]["monsters"]
	assert_eq(hb.size(), 1)
	var mid: String = hb.keys()[0]
	assert_true(mid.begins_with("hb_"), mid)
	assert_eq(int(hb[mid]["xp"]), 200)
	assert_eq(int(hb[mid]["pb"]), 2)
	assert_eq(int(hb[mid]["initiative"]), 2)
	assert_eq(str((camp.engine.content as ContentDB).monster("goblin_warrior").get("source", "")), "SRD 5.2.1", "SRD nepřepsáno")
	assert_false((camp.engine.content as ContentDB).monster(mid).is_empty(), "engine kampaně homebrew vidí")
	assert_false(_view(2).get("homebrew", {}).has("monsters"), "hráč homebrew monstra nevidí")
	assert_eq(_events(2, Homebrew.SAVED).size(), 0)
	var en := {"id": "enc_hb", "name": "Vlci", "map_id": "map_cave1", "notes": "",
		"monsters": [{"monster_id": mid, "cell": [12, 7], "name": "Mlžný vlk"}]}
	assert_eq(_msg(core, 1, "dm.save_encounter", {"encounter": en})["t"], Protocol.OK)
	assert_eq(_msg(core, 1, "dm.homebrew_delete", {"kind": "monsters", "id": mid})["t"], Protocol.ERROR, "použité v encounteru")
	r = _msg(core, 1, "dm.start_combat", {"encounter_id": "enc_hb", "character_ids": ["ch_thorin"]})
	assert_eq(r["t"], Protocol.OK, str(r))
	var wolf := {}
	for c in camp.combat.data["creatures"].values():
		if str(c.get("monster_id", "")) == mid:
			wolf = c
	assert_eq(int(wolf.get("hp_max", 0)), 22)
	assert_eq(int(wolf.get("ac", 0)), 13)


func test_weapon_spell_and_gear() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	var r := _msg(core, 1, "dm.homebrew_save", {"kind": "weapons", "obj": {"name": "Trpasličí sekyrka", "category": "martial",
		"kind": "melee", "damage": {"dice": "1d8", "type": "slashing"}, "properties": ["versatile"], "versatile_dice": "1d10",
		"mastery": "sap", "weight": 4, "cost_gp": 15}})
	assert_eq(r["t"], Protocol.OK, str(r))
	var wid: String = camp.state["homebrew"]["weapons"].keys()[0]
	assert_true(_view(2)["homebrew"]["weapons"].has(wid), "hráč zbraň vidí (karta postavy)")
	_msg(core, 1, "dm.give_item", {"char_id": "ch_thorin", "item": wid, "qty": 1})
	var d := CharacterBuilder.derive(camp.state["characters"]["ch_thorin"], camp.engine.content)
	assert_true(d["attacks"].any(func(a): return str(a.get("weapon_id", a.get("id", ""))) == wid), "útok homebrew zbraní")
	assert_eq(_msg(core, 1, "dm.homebrew_delete", {"kind": "weapons", "id": wid})["t"], Protocol.ERROR, "zbraň má postava")
	r = _msg(core, 1, "dm.homebrew_save", {"kind": "spells", "obj": {"name": "Mrazivý šíp", "level": 1, "school": "evocation",
		"classes": ["wizard"], "casting_time": "action", "range_ft": 60, "duration": "instant",
		"target": {"mode": "creature", "count": 1, "range_ft": 60, "allow": "any"},
		"effects": [{"type": "attack", "attack": "ranged_spell", "on_hit": [{"type": "damage", "dice": "2d8", "damage_type": "cold"}]}]}})
	assert_eq(r["t"], Protocol.OK, str(r))
	var sid: String = camp.state["homebrew"]["spells"].keys()[0]
	assert_true((camp.engine.content as ContentDB).spells_for_class("wizard", 1).any(func(s): return str(s.get("id", s)) == sid))
	r = _msg(core, 1, "dm.homebrew_save", {"kind": "spells", "obj": {"name": "Zlé kouzlo", "level": 1, "classes": ["bard"],
		"casting_time": "action", "target": {"mode": "creature"}, "effects": [{"type": "nonsense"}]}})
	assert_eq(r["t"], Protocol.ERROR, "neznámé povolání a efekt")
	r = _msg(core, 1, "dm.homebrew_save", {"kind": "gear", "obj": {"name": "Mapa Lomné", "desc": "Ručně kreslená mapa."}})
	assert_eq(r["t"], Protocol.OK, str(r))
	var gid: String = camp.state["homebrew"]["gear"].keys()[0]
	assert_eq((camp.engine.content as ContentDB).item_name(gid), "Mapa Lomné")
	assert_eq(_msg(core, 1, "dm.homebrew_delete", {"kind": "gear", "id": gid})["t"], Protocol.OK, "nepoužitý předmět")


func test_subclass_level_up_manual_resource_and_rest() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	var r := _msg(core, 1, "dm.homebrew_save", {"kind": "subclasses", "obj": {"name": "Strážce brodu", "class": "fighter",
		"description": "Bojovník, který drží průchod.",
		"features": [{"level": 3, "name": "Neprojdeš", "text": "Jednou za tah: tvor v dosahu má poloviční rychlost."}],
		"resources": [{"name": "Hradba", "max": 2, "recharge": "short"}]}})
	assert_eq(r["t"], Protocol.OK, str(r))
	var scid: String = camp.state["homebrew"]["subclasses"].keys()[0]
	var rid: String = camp.state["homebrew"]["subclasses"][scid]["resources"][0]["id"]
	_msg(core, 1, "dm.award_xp", {"amount": 900, "char_ids": ["ch_thorin"]})
	r = _msg(core, 2, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin", "changes": {"subclass": scid}})
	assert_eq(r["t"], Protocol.OK, str(r))
	assert_false(camp.state["characters"]["ch_thorin"].has("subclass"), "podtřída až na úrovni 3")
	r = _msg(core, 2, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin", "changes": {"subclass": "hb_nic"}})
	assert_eq(r["t"], Protocol.ERROR, "neznámá podtřída")
	r = _msg(core, 2, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin", "changes": {"subclass": scid}})
	assert_eq(r["t"], Protocol.OK, str(r))
	var ch: Dictionary = camp.state["characters"]["ch_thorin"]
	var d := CharacterBuilder.derive(ch, camp.engine.content)
	assert_eq(int(d["level"]), 3)
	assert_false(d["features"].has("improved_critical"), "SRD Champion se nepřidá")
	assert_eq(d["hb_features"].size(), 1)
	assert_eq(str(d["subclass_name"]), "Strážce brodu")
	assert_eq(int(d["resources"][rid]["max"]), 2)
	assert_eq(_msg(core, 2, Protocol.CHAR_RESOURCE, {"char_id": "ch_thorin", "resource": rid, "delta": -1})["t"], Protocol.OK)
	assert_eq(int(camp.state["characters"]["ch_thorin"]["resources"][rid]["current"]), 1)
	# V souboji se mění tvor postavy
	_msg(core, 1, "dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin"]})
	assert_eq(_msg(core, 2, Protocol.CHAR_RESOURCE, {"char_id": "ch_thorin", "resource": rid, "delta": -1})["t"], Protocol.OK)
	assert_eq(int(camp.combat.creature("pc_ch_thorin")["resources"][rid]["current"]), 0)
	_msg(core, 1, "dm.end_combat", {})
	assert_eq(int(camp.state["characters"]["ch_thorin"]["resources"][rid]["current"]), 0, "po souboji na kartě")
	_msg(core, 1, "dm.short_rest", {"char_ids": ["ch_thorin"]})
	assert_eq(int(camp.state["characters"]["ch_thorin"]["resources"][rid]["current"]), 2, "krátký odpočinek obnoví")
	assert_eq(_msg(core, 1, "dm.homebrew_delete", {"kind": "subclasses", "id": scid})["t"], Protocol.ERROR, "postava ji má")


func test_homebrew_survives_reload() -> void:
	var core := _setup()
	var r := _msg(core, 1, "dm.homebrew_save", {"kind": "monsters", "obj": _wolf()})
	assert_eq(r["t"], Protocol.OK)
	var mid: String = core.get_campaign("demo").state["homebrew"]["monsters"].keys()[0]
	var core2 := _setup(true)
	var camp2 := core2.get_campaign("demo")
	assert_true(camp2.state["homebrew"]["monsters"].has(mid))
	assert_false((camp2.engine.content as ContentDB).monster(mid).is_empty(), "engine po načtení z disku")
	assert_true(Dice.is_valid("2d6+3") and Dice.is_valid("1d8+1d4") and Dice.is_valid("5") and Dice.is_valid("d20"))
	assert_false(Dice.is_valid("2k6") or Dice.is_valid("") or Dice.is_valid("1d0") or Dice.is_valid("abc") or Dice.is_valid("500d6"))


func test_new_id_transliterates_and_is_unique() -> void:
	assert_eq(Homebrew.new_id("monsters", "Mlžný vlk", {}), "hb_mlzny_vlk")
	assert_eq(Homebrew.new_id("monsters", "Mlžný vlk", {"hb_mlzny_vlk": {}}), "hb_mlzny_vlk_2")
	assert_eq(Homebrew.new_id("gear", "!!!", {}), "hb_gear")
	assert_eq(Homebrew.new_id("spells", "Šíp  ledu (v2)", {}), "hb_sip_ledu_v2")


func test_normalize_survives_nonsense() -> void:
	for bad in [null, {}, [], {"x": 1}]:
		assert_eq(int(Homebrew.normalize("spells", {"id": "hb_x", "name": "X", "level": bad})["level"]), 0)
		var m: Dictionary = Homebrew.normalize("monsters", {"id": "hb_m", "name": "M", "ac": bad, "abilities": {"str": bad}, "hp": {"avg": bad}, "speed": {"walk": bad}, "initiative": bad})
		assert_eq([int(m["ac"]), int(m["abilities"]["str"]), int(m["hp"]["avg"])], [10, 10, 1])
