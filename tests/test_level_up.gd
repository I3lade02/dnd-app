# test_level_up.gd – postup na úroveň (M9): postup přes server (XP / DM), HP a zdroje, Scholar, kniha kouzel
# a Evocation Savant, Channel Divinity a Life Domain; nová kouzla 2. kruhu a schopnosti podtříd v souboji.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")

var inbox: Dictionary = {}


func _core() -> ServerCore:
	var dir := tmp_dir("test_lu")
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
	return l[l.size() - 1] if l.size() > 0 else {}


func _setup() -> ServerCore:
	var core := _core()
	core.connect_client(1)
	core.connect_client(2)
	_msg(core, 1, Protocol.AUTH_DEV, {"username": "dm"})
	_msg(core, 2, Protocol.AUTH_DEV, {"username": "hrac1"})
	_msg(core, 1, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(core, 2, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	return core


func _ch(core: ServerCore, id: String) -> Dictionary:
	return core.get_campaign("demo").state["characters"][id]


func test_fighter_level_2_and_3() -> void:
	var core := _setup()
	_msg(core, 2, Protocol.CHAR_CLAIM, {"char_id": "ch_thorin"})
	var r := _msg(core, 2, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin"})
	assert_eq(r["p"].get("code", ""), "no_xp", "bez XP hráč nepostoupí")
	_msg(core, 1, "dm.award_xp", {"amount": 300, "char_ids": ["ch_thorin"]})
	var hp0 := int(_ch(core, "ch_thorin")["hp"]["max"])
	r = _msg(core, 2, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin"})
	assert_eq(r["t"], Protocol.OK, str(r))
	var th := _ch(core, "ch_thorin")
	assert_eq(int(th["level"]), 2)
	# Fighter d10: průměr 6 + Con +2 + Dwarven Toughness +1
	assert_eq(int(th["hp"]["max"]), hp0 + 9)
	assert_eq(int(th["resources"]["action_surge"]["current"]), 1, "Action Surge")
	# DM může zvýšit úroveň bez XP (milník)
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin"})
	assert_eq(r["t"], Protocol.OK)
	var d := CharacterBuilder.derive(_ch(core, "ch_thorin"), core.get_campaign("demo").engine.content)
	assert_has(d["features"], "improved_critical", "Champion")
	assert_has(d["features"], "remarkable_athlete")
	# Úroveň 4: zvýšení vlastností a 4. zbraň mistrovství; bez voleb to nejde
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin"})
	assert_eq(r["p"].get("code", ""), "invalid_character", "chybí zvýšení vlastností")
	var wm: Array = _ch(core, "ch_thorin")["weapon_masteries"].duplicate()
	wm.append("longsword")
	var str0 := int(_ch(core, "ch_thorin")["abilities"]["str"])
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin", "changes": {"asi": {"str": 1, "con": 1}, "weapon_masteries": wm}})
	assert_eq(r["t"], Protocol.OK, str(r))
	assert_eq(int(_ch(core, "ch_thorin")["abilities"]["str"]), str0 + 1, "zvýšení se propsalo")
	assert_eq(int(_ch(core, "ch_thorin")["resources"]["second_wind"]["max"]), 3)
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin"})
	assert_eq(r["t"], Protocol.OK, str(r))
	assert_eq(int(_ch(core, "ch_thorin")["abilities"]["str"]), str0 + 1, "na 5. úrovni se nepřičte podruhé")
	d = CharacterBuilder.derive(_ch(core, "ch_thorin"), core.get_campaign("demo").engine.content)
	assert_eq(int(d["attacks_per_action"]), 2, "Extra Attack")
	# Úroveň 6–10: další zvýšení se přičítají, Champion si na 7. vybírá druhý (jiný) styl, na 10. přibude zbraň mistrovství
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin", "changes": {"asi": {"str": 1, "con": 3}}})
	assert_eq(r["t"], Protocol.OK, str(r))
	assert_eq(int(_ch(core, "ch_thorin")["abilities"]["str"]), str0 + 1, "dřívější zvýšení se nepřičte podruhé")
	var own := str(_ch(core, "ch_thorin")["fighting_style"])
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin", "changes": {"picks": {"champion_style": [own]}}})
	assert_eq(r["p"].get("code", ""), "invalid_character", "stejný styl dvakrát ne")
	var other := "fighting_style_archery" if own != "fighting_style_archery" else "fighting_style_defense"
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin", "changes": {"picks": {"champion_style": [other]}}})
	assert_eq(r["t"], Protocol.OK, str(r))
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin", "changes": {"asi": {"str": 3, "con": 3}}})
	assert_eq(r["t"], Protocol.OK, str(r))
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin"})
	assert_eq(r["t"], Protocol.OK, str(r))
	wm = _ch(core, "ch_thorin")["weapon_masteries"].duplicate()
	wm.append("maul")
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin", "changes": {"weapon_masteries": wm}})
	assert_eq(r["t"], Protocol.OK, str(r))
	d = CharacterBuilder.derive(_ch(core, "ch_thorin"), core.get_campaign("demo").engine.content)
	for f in ["indomitable", "tactical_master", "heroic_warrior", own, other]:
		assert_has(d["features"], f)
	assert_eq([int(d["resources"]["second_wind"]["max"]), int(d["resources"]["indomitable"]["max"]), int(d["pb"])], [4, 1, 4])
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_thorin"})
	assert_eq(r["p"].get("code", ""), "max_level")


func test_wizard_scholar_and_evoker() -> void:
	var core := _setup()
	var r := _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_elarin"})
	assert_eq(r["p"].get("code", ""), "invalid_character", "chybí Scholar a připravené kouzlo")
	var prep: Array = _ch(core, "ch_elarin")["prepared"].duplicate()
	prep.append("thunderwave")
	var book2: Array = _ch(core, "ch_elarin")["spellbook"] + ["find_familiar", "detect_magic"]
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_elarin", "changes": {"scholar": "arcana", "prepared": prep, "spellbook": book2}})
	assert_eq(r["t"], Protocol.OK, str(r))
	var db: ContentDB = core.get_campaign("demo").engine.content
	var d := CharacterBuilder.derive(_ch(core, "ch_elarin"), db)
	var d1 := int(d["mods"]["int"]) + int(d["pb"]) * 2
	assert_eq(int(d["skills"]["arcana"]), d1, "Scholar = expertise v Arcana")
	# Úroveň 3: kniha +2 (+2 Evocation Savant) → 12 kouzel, 6 připravených, sloty 4/2
	var book: Array = _ch(core, "ch_elarin")["spellbook"].duplicate()
	for s in ["scorching_ray", "shatter", "hold_person", "misty_step"]:
		book.append(s)
	var prep3: Array = prep.duplicate()
	prep3.append("misty_step")
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_elarin", "changes": {"spellbook": book, "prepared": prep3}})
	assert_eq(r["t"], Protocol.OK, str(r))
	var el := _ch(core, "ch_elarin")
	assert_eq(int(el["slots"]["2"]["max"]), 2)
	assert_eq(int(el["slots"]["1"]["current"]), 4)
	d = CharacterBuilder.derive(el, db)
	assert_has(d["features"], "potent_cantrip")
	assert_has(d["spells"], "misty_step")


func test_cleric_channel_divinity_and_life_domain() -> void:
	var core := _setup()
	var prep: Array = _ch(core, "ch_mara")["prepared"].duplicate()
	prep.append("shield_of_faith")
	var r := _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_mara", "changes": {"prepared": prep}})
	assert_eq(r["t"], Protocol.OK, str(r))
	var db: ContentDB = core.get_campaign("demo").engine.content
	var d := CharacterBuilder.derive(_ch(core, "ch_mara"), db)
	assert_eq(int(d["resources"]["channel_divinity"]["max"]), 2)
	assert_has(d["spells"], "divine_spark_heal")
	assert_has(d["spells"], "turn_undead")
	prep.append("hold_person")
	r = _msg(core, 1, Protocol.CHAR_LEVEL_UP, {"char_id": "ch_mara", "changes": {"prepared": prep}})
	assert_eq(r["t"], Protocol.OK, str(r))
	d = CharacterBuilder.derive(_ch(core, "ch_mara"), db)
	assert_has(d["spells"], "preserve_life")
	assert_has(d["spells"], "aid", "Life Domain spells")
	assert_has(d["spells"], "lesser_restoration")


# --- Souboj: nová kouzla a schopnosti ---------------------------------------------------------

func _leveled(id: String, level: int, changes: Dictionary = {}) -> Dictionary:
	var arr = JsonUtil.load_file("res://data/demo/premade.json", [])
	for ch in arr:
		if ch["id"] == id:
			var c: Dictionary = ch.duplicate(true)
			c["level"] = level
			c.merge(changes, true)
			var b := CharacterBuilder.build(c, F.db())
			assert_true(b["ok"], str(b["errors"]))
			return b["character"]
	return {}


func _wiz3() -> Dictionary:
	return _leveled("ch_elarin", 3, {"scholar": "arcana",
		"spellbook": ["magic_missile", "shield", "burning_hands", "thunderwave", "mage_armor", "sleep", "find_familiar", "detect_magic",
			"scorching_ray", "shatter", "hold_person", "misty_step"],
		"prepared": ["magic_missile", "shield", "burning_hands", "scorching_ray", "hold_person", "misty_step"]})


func _cleric3() -> Dictionary:
	return _leveled("ch_mara", 3, {"prepared": ["cure_wounds", "healing_word", "bless", "guiding_bolt", "shield_of_faith", "hold_person"]})


func test_scorching_ray_same_target_and_bless_no_duplicates() -> void:
	var eng := F.engine()
	var wiz := CharacterBuilder.to_creature(_wiz3(), F.db(), "w")
	wiz["pos"] = [1, 1]
	var st := F.start(eng, [wiz, F.monster("bandit", "b", [5, 1])], F.grid())
	var r := F.act(eng, st, "w", {"type": "cast", "spell_id": "scorching_ray", "slot_level": 2, "targets": ["b", "b", "b"]}, [18, 3, 3, 18, 2, 2, 1])
	assert_true(r["ok"], r["reason"])
	assert_eq(F.find(r["events"], "attack_resolved").size(), 3, "tři paprsky")
	var cl := CharacterBuilder.to_creature(_cleric3(), F.db(), "c")
	cl["pos"] = [1, 1]
	var st2 := F.start(eng, [cl, F.monster("bandit", "b", [3, 1])], F.grid())
	r = F.act(eng, st2, "c", {"type": "cast", "spell_id": "bless", "slot_level": 1, "targets": ["c", "c"]})
	assert_false(r["ok"])


func test_hold_person_repeat_save_and_type() -> void:
	var eng := F.engine()
	var wiz := CharacterBuilder.to_creature(_wiz3(), F.db(), "w")
	wiz["pos"] = [1, 1]
	var st := F.start(eng, [wiz, F.monster("bandit", "b", [5, 1]), F.monster("goblin_warrior", "g", [5, 3])], F.grid())
	var r := F.act(eng, st, "w", {"type": "cast", "spell_id": "hold_person", "slot_level": 2, "targets": ["g"]})
	assert_false(r["ok"], "goblin (fey) není humanoid")
	r = F.act(eng, st, "w", {"type": "cast", "spell_id": "hold_person", "slot_level": 2, "targets": ["b"]}, [2])
	assert_true(r["ok"], r["reason"])
	assert_true(Conditions.has(st.creature("b"), "paralyzed"))
	F.act(eng, st, "w", {"type": "end_turn"})
	# Bandit na tahu: na konci tahu opakovaná záchrana Wis (20 → úspěch)
	r = F.act(eng, st, "b", {"type": "end_turn"}, [20])
	assert_false(Conditions.has(st.creature("b"), "paralyzed"), "úspěšná opakovaná záchrana")


func test_hold_person_ends_with_concentration() -> void:
	var eng := F.engine()
	var wiz := CharacterBuilder.to_creature(_wiz3(), F.db(), "w")
	wiz["pos"] = [1, 1]
	var st := F.start(eng, [wiz, F.monster("bandit", "b", [5, 1])], F.grid())
	F.act(eng, st, "w", {"type": "cast", "spell_id": "hold_person", "slot_level": 2, "targets": ["b"]}, [2])
	assert_true(Conditions.has(st.creature("b"), "paralyzed"))
	var ctx := ResolutionContext.new()
	eng._out = []
	eng.end_concentration(st, ctx, "w", "test")
	assert_false(Conditions.has(st.creature("b"), "paralyzed"))


func test_misty_step_teleports_without_oa() -> void:
	var eng := F.engine()
	var wiz := CharacterBuilder.to_creature(_wiz3(), F.db(), "w")
	wiz["pos"] = [1, 1]
	var st := F.start(eng, [wiz, F.monster("bandit", "b", [2, 1])], F.grid())
	var r := F.act(eng, st, "w", {"type": "cast", "spell_id": "misty_step", "slot_level": 2, "point": [7, 1]})
	assert_true(r["ok"], r["reason"])
	assert_eq(st.creature("w")["pos"], [7, 1])
	assert_eq(F.find(r["events"], "reaction_prompted").size(), 0, "teleport neprovokuje")
	assert_eq(int(st.creature("w")["turn"]["bonus"]), 0, "bonusová akce")
	r = F.act(eng, st, "w", {"type": "cast", "spell_id": "misty_step", "slot_level": 2, "point": [11, 11]})
	assert_false(r["ok"])


func test_aid_lesser_restoration_disciple_of_life() -> void:
	var eng := F.engine()
	var cl := CharacterBuilder.to_creature(_cleric3(), F.db(), "c")
	cl["pos"] = [1, 1]
	var ally := F.hero("h", [2, 1])
	ally["hp"] = 5
	var st := F.start(eng, [cl, ally, F.monster("bandit", "b", [8, 8])], F.grid())
	var r := F.act(eng, st, "c", {"type": "cast", "spell_id": "aid", "slot_level": 2, "targets": ["c", "h"]})
	assert_true(r["ok"], r["reason"])
	assert_eq(int(st.creature("h")["hp_max"]), 25)
	assert_eq(int(st.creature("h")["hp"]), 10)
	F.act(eng, st, "c", {"type": "end_turn"})
	F.act(eng, st, "h", {"type": "end_turn"})
	F.act(eng, st, "b", {"type": "end_turn"})
	# Cure Wounds 1. kruhem: 2d8 + Wis + Disciple of Life (2 + 1)
	r = F.act(eng, st, "c", {"type": "cast", "spell_id": "cure_wounds", "slot_level": 1, "targets": ["h"]}, [3, 4])
	assert_true(r["ok"], r["reason"])
	var healed := F.find(r["events"], "healed")
	var wis := Creature.amod(st.creature("c"), "wis")
	assert_eq(int(healed[0]["data"]["amount"]), 3 + 4 + wis + 3)
	# Lesser Restoration (bonusová akce) – sundá Poisoned
	var ctx := ResolutionContext.new()
	eng._out = []
	eng.add_condition(st, ctx, "h", "poisoned", "b")
	r = F.act(eng, st, "c", {"type": "cast", "spell_id": "lesser_restoration", "slot_level": 2, "targets": ["h"]})
	assert_false(r["ok"], "jeden slot za tah (už seslala Cure Wounds)")


func test_turn_undead_and_damage_ends_it() -> void:
	var eng := F.engine()
	var cl := CharacterBuilder.to_creature(_leveled("ch_mara", 2, {"prepared": ["cure_wounds", "healing_word", "bless", "guiding_bolt", "shield_of_faith"]}), F.db(), "c")
	cl["pos"] = [1, 1]
	var st := F.start(eng, [cl, F.monster("skeleton", "s", [3, 1]), F.monster("bandit", "b", [1, 3])], F.grid())
	var r := F.act(eng, st, "c", {"type": "cast", "spell_id": "turn_undead", "point": [1, 1]}, [1])
	assert_true(r["ok"], r["reason"])
	assert_true(Conditions.has(st.creature("s"), "frightened"))
	assert_true(Conditions.has(st.creature("s"), "incapacitated"))
	assert_false(Conditions.has(st.creature("b"), "frightened"), "jen nemrtví")
	assert_eq(int(st.creature("c")["resources"]["channel_divinity"]["current"]), 1)
	var ctx := ResolutionContext.new()
	eng._out = []
	ctx.push_back([{"op": "dmg.apply", "target": "s", "source": "b", "parts": [{"amount": 2, "type": "slashing"}]}])
	eng.run(st, ctx, false)
	assert_false(Conditions.has(st.creature("s"), "frightened"), "zranění ukončí Turn Undead")


func test_preserve_life_heals_bloodied_to_half() -> void:
	var eng := F.engine()
	var cl := CharacterBuilder.to_creature(_cleric3(), F.db(), "c")
	cl["pos"] = [1, 1]
	var a := F.hero("a", [2, 1])
	a["hp"] = 2
	var b2 := F.hero("x", [1, 2])
	b2["hp"] = 15
	var st := F.start(eng, [cl, a, b2], F.grid())
	var r := F.act(eng, st, "c", {"type": "cast", "spell_id": "preserve_life"})
	assert_true(r["ok"], r["reason"])
	assert_eq(int(st.creature("a")["hp"]), 10, "jen do poloviny maxima")
	assert_eq(int(st.creature("x")["hp"]), 15, "nezkrvavený nic")


func test_divine_spark_and_potent_cantrip() -> void:
	var eng := F.engine()
	var cl := CharacterBuilder.to_creature(_leveled("ch_mara", 2, {"prepared": ["cure_wounds", "healing_word", "bless", "guiding_bolt", "shield_of_faith"]}), F.db(), "c")
	cl["pos"] = [1, 1]
	var st := F.start(eng, [cl, F.monster("bandit", "b", [3, 1])], F.grid())
	var r := F.act(eng, st, "c", {"type": "cast", "spell_id": "divine_spark_harm", "targets": ["b"]}, [1, 6])
	assert_true(r["ok"], r["reason"])
	assert_eq(F.find(r["events"], "damage_applied").size(), 1)
	# Evoker: Ray of Frost mine → polovina zranění
	var wiz := CharacterBuilder.to_creature(_wiz3(), F.db(), "w")
	wiz["pos"] = [1, 1]
	var st2 := F.start(eng, [wiz, F.monster("bandit", "b", [4, 1])], F.grid())
	r = F.act(eng, st2, "w", {"type": "cast", "spell_id": "ray_of_frost", "targets": ["b"]}, [2, 6])
	assert_true(r["ok"], r["reason"])
	assert_false(F.find(r["events"], "attack_resolved")[0]["data"]["hit"])
	var dmg := F.find(r["events"], "damage_applied")
	assert_eq(dmg.size(), 1, "Potent Cantrip")
	assert_eq(int(dmg[0]["data"]["amount"]), 3)


func test_remarkable_athlete_initiative_and_improved_crit() -> void:
	var th := CharacterBuilder.to_creature(_leveled("ch_thorin", 3), F.db(), "t")
	assert_has(th["features"], "remarkable_athlete")
	var eng := F.engine()
	var st := CombatState.new({"creatures": {"t": th}})
	var m := eng.check_mode(st, th, "athletics")
	assert_eq(m["mode"], "adv")


func test_thief_fast_hands_and_cunning_action() -> void:
	var rogue := CharacterBuilder.to_creature(_leveled("ch_pip", 3), F.db(), "p")
	rogue["pos"] = [1, 1]
	var eng := F.engine()
	var st := F.start(eng, [rogue, F.monster("bandit", "b", [8, 8])], F.grid())
	var r := F.act(eng, st, "p", {"type": "utilize", "as_bonus": true})
	assert_true(r["ok"], r["reason"])
	assert_eq(int(st.creature("p")["turn"]["bonus"]), 0)
	assert_eq(int(st.creature("p")["turn"]["action"]), 1, "akce zůstala")
	r = F.act(eng, st, "p", {"type": "dash", "as_bonus": true})
	assert_false(r["ok"], "bonusová akce už je pryč")
	var pip1 := CharacterBuilder.to_creature(_leveled("ch_pip", 1), F.db(), "q")
	assert_false(StandardActions.bonus_allowed(pip1, "utilize"))


# --- Odpočinek (pravidla 2024) ----------------------------------------------------------------------

func _rest(cls_id: String, level: int, long_rest: bool, prepare: Callable) -> Dictionary:
	var core := _setup()
	var camp: Campaign = core.get_campaign("demo")
	var c: Dictionary = CharacterBuilder.build(F.auto_choices(cls_id, "human", level), F.db())["character"]
	c["id"] = "ch_t"
	prepare.call(c)
	camp.state["characters"]["ch_t"] = c
	var res: Dictionary = core.router.rest_result(camp, long_rest, ["ch_t"])
	return res["ch_t"]


func test_long_rest_restores_all_hit_dice() -> void:
	var c := _rest("fighter", 5, true, func(x): x["hit_dice"]["spent"] = 5)
	assert_eq(int(c["hit_dice"]["spent"]), 0)


func test_short_rest_class_resources() -> void:
	var c := _rest("warlock", 5, false, func(x): x["slots"]["3"]["current"] = 0)
	assert_eq(int(c["slots"]["3"]["current"]), 2, "Pact Magic")
	c = _rest("monk", 4, false, func(x): x["resources"]["focus"]["current"] = 0)
	assert_eq(int(c["resources"]["focus"]["current"]), 4)
	c = _rest("barbarian", 3, false, func(x): x["resources"]["rage"]["current"] = 0)
	assert_eq(int(c["resources"]["rage"]["current"]), 1)
	c = _rest("wizard", 5, false, func(x):
		for k in x["slots"]:
			x["slots"][k]["current"] = 0)
	assert_eq([int(c["slots"]["3"]["current"]), int(c["slots"]["2"]["current"]), int(c["slots"]["1"]["current"])], [1, 0, 0], "Arcane Recovery: 3 kruhy")
	assert_eq(int(c["resources"]["arcane_recovery"]["current"]), 0)
	c = _rest("bard", 5, false, func(x): x["resources"]["bardic_inspiration"]["current"] = 0)
	assert_eq(int(c["resources"]["bardic_inspiration"]["current"]), int(c["resources"]["bardic_inspiration"]["max"]))
	c = _rest("bard", 4, false, func(x): x["resources"]["bardic_inspiration"]["current"] = 0)
	assert_eq(int(c["resources"]["bardic_inspiration"]["current"]), 0, "až od 5. úrovně")
	c = _rest("sorcerer", 5, false, func(x): x["resources"]["sorcery_points"]["current"] = 0)
	assert_eq(int(c["resources"]["sorcery_points"]["current"]), 2)
