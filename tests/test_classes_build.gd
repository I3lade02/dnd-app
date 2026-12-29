# test_classes_build.gd – všech 12 povolání a 9 druhů na úrovních 1–5: platná stavba, odvozené hodnoty, volby z dat;
# a kouřový test: každé kouzlo z obsahu projde enginem bez chyby.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func test_every_class_level_builds() -> void:
	var d := F.db()
	var species: Array = d.all("species").map(func(s): return s["id"])
	var i := 0
	for cls in d.all("classes"):
		for lvl in range(1, CharacterBuilder.MAX_LEVEL + 1):
			i += 1
			var b := CharacterBuilder.build(F.auto_choices(cls["id"], species[i % species.size()], lvl), d)
			assert_true(b["ok"], "%s %d: %s" % [cls["id"], lvl, str(b["errors"])])
			if not b["ok"]:
				continue
			var c := CharacterBuilder.to_creature(b["character"], d, "x")
			assert_true(int(c["hp_max"]) > 0 and int(c["ac"]) >= 10)
			for a in c["attacks"]:
				assert_true(a.has("to_hit") and a.has("damage"), str(a))
			for s in c["spells"]:
				assert_false(d.spell(str(s)).is_empty(), "kouzlo %s" % s)


func test_every_species_and_lineage() -> void:
	var d := F.db()
	for sp in d.all("species"):
		var lins: Array = sp.get("lineages", {"": {}}).keys()
		for ln in lins:
			for lvl in [1, 3, 5]:
				var b := CharacterBuilder.build(F.auto_choices("fighter", sp["id"], lvl, {"lineage": ln} if ln != "" else {}), d)
				assert_true(b["ok"], "%s/%s %d: %s" % [sp["id"], ln, lvl, str(b["errors"])])


func test_derived_numbers() -> void:
	var d := F.db()
	# Barbarian 5: Dex 13 + 2, Con 14 + 1 → AC beze zbroje 10 + 2 + 2, rychlost 40, dva útoky, Rage 3×
	var x := CharacterBuilder.derive(CharacterBuilder.build(F.auto_choices("barbarian", "human", 5), d)["character"], d)
	assert_eq(int(x["ac"]), 14)
	assert_eq(int(x["speed"]), 40)
	assert_eq(int(x["attacks_per_action"]), 2)
	assert_eq(int(x["resources"]["rage"]["max"]), 3)
	assert_eq(int(x["hp_max"]), 12 + 2 + 4 * (7 + 2))
	# Monk 5: Dex 15 + 2 + 2 = 19 (+4), Wis 14 (+2) → AC 16, úder 1d8+4, rychlost 40
	x = CharacterBuilder.derive(CharacterBuilder.build(F.auto_choices("monk", "human", 5), d)["character"], d)
	assert_eq(int(x["ac"]), 16)
	assert_eq(str(x["unarmed"]["damage"][0]["dice"]), "1d8")
	assert_eq(int(x["unarmed"]["to_hit"]), 7)
	assert_eq(int(x["speed"]), 40)
	var spear: Dictionary = Creature.find_attack({"attacks": x["attacks"]}, "spear")
	assert_eq(int(spear["to_hit"]), 7, "kopí je zbraň Monka: Dex")
	# Warlock 5: dva sloty 3. kruhu; Sorcerer 3: draconic +3 HP a AC s Charismatem
	x = CharacterBuilder.derive(CharacterBuilder.build(F.auto_choices("warlock", "human", 5), d)["character"], d)
	assert_eq(x["slots"], {"3": {"max": 2, "current": 2}})
	x = CharacterBuilder.derive(CharacterBuilder.build(F.auto_choices("sorcerer", "human", 3), d)["character"], d)
	assert_eq(int(x["hp_max"]), 6 + 2 + 2 * (4 + 2) + 3)
	assert_eq(int(x["ac"]), 10 + 2 + 2)
	assert_has(x["spells"], "chromatic_orb", "Draconic Spells")
	# Bard: Jack of All Trades u dovedností bez zdatnosti
	x = CharacterBuilder.derive(CharacterBuilder.build(F.auto_choices("bard", "human", 2), d)["character"], d)
	for s in Ability.SKILLS:
		if not x["skill_prof"].has(s):
			assert_eq(int(x["skills"][s]), int(x["mods"][Ability.SKILLS[s]]) + 1, s)
			break
	# Drow: darkvision 120, Faerie Fire od 3. úrovně jednou zdarma
	x = CharacterBuilder.derive(CharacterBuilder.build(F.auto_choices("fighter", "elf", 3, {"lineage": "drow"}), d)["character"], d)
	assert_eq(int(x["darkvision"]), 120)
	assert_eq(int(x["free_casts"]["faerie_fire"]["max"]), 1)
	# Dragonborn: rezistence a dech podle předka
	x = CharacterBuilder.derive(CharacterBuilder.build(F.auto_choices("fighter", "dragonborn", 1, {"lineage": "blue"}), d)["character"], d)
	assert_has(x["resist"], "lightning")
	assert_has(x["spells"], "breath_cone")


func test_pick_rules() -> void:
	var d := F.db()
	# Eldritch Smite bez Pact of the Blade nejde; na 1. úrovni jen jedna invokace
	var ch := F.auto_choices("warlock", "human", 5, {"picks": {"invocations": ["eldritch_smite", "eldritch_mind", "devils_sight", "misty_visions", "armor_of_shadows"]}})
	assert_true(CharacterBuilder.validate(ch, d).size() > 0, "chybí předpoklad")
	ch["picks"]["invocations"][1] = "pact_of_the_blade"
	assert_eq(CharacterBuilder.validate(ch, d), [])
	# Pact of the Tome si vynutí výběr cantripů a rituálů
	ch = F.auto_choices("warlock", "human", 1, {"picks": {"invocations": ["pact_of_the_tome"]}})
	assert_eq(CharacterBuilder.validate(ch, d), [])
	assert_eq(ch["picks"]["tome_cantrips"].size(), 3)
	# Zvýšení vlastností: součet přesně 2
	ch = F.auto_choices("fighter", "human", 4, {"asi": {"str": 1}})
	assert_true(CharacterBuilder.validate(ch, d).size() > 0)


func _smoke(sp: Dictionary, choice: String) -> void:
	var sid := str(sp["id"])
	var eng := F.engine()
	var cls: Array = sp.get("classes", [])
	var w := F.pc("sorcerer", "w", [4, 4], 5)
	w["spells"] = [sid]
	w["slots"] = {"1": {"max": 4, "current": 4}, "2": {"max": 3, "current": 3}, "3": {"max": 2, "current": 2}, "4": {"max": 1, "current": 1}, "5": {"max": 1, "current": 1}}
	if str(sp.get("resource_cost", "")) != "":
		w["resources"][str(sp["resource_cost"])] = {"max": 3, "current": 3}
	var ally := F.hero("a", [4, 5], {"hp": 5})
	var foe := F.monster("bandit", "b", [5, 4])
	foe["hp"] = 60
	foe["hp_max"] = 60
	var beast := F.monster("wolf", "v", [6, 6])
	var undead := F.monster("zombie", "z", [3, 3])
	var dead := F.hero("d", [5, 5], {"hp": 0})
	dead["death"] = {"s": 0, "f": 3, "stable": false, "dead": true}
	var down := F.hero("dn", [3, 5], {"hp": 0})
	var st := F.start(eng, [w, ally, foe, beast, undead, dead, down], F.grid())
	var ok := false
	var why := ""
	var mode := str(sp["target"].get("mode", "creature"))
	var tries: Array = []
	var base := {"type": "cast", "spell_id": sid, "slot_level": int(sp.get("level", 0))}
	if str(sp.get("options", "")) == "beasts":
		base["option"] = "rat"
	if mode == "self":
		tries = [base.merged({"targets": ["w"]})]
	elif mode == "creature":
		for t in ["b", "a", "w", "v", "z", "d", "dn"]:
			tries.append(base.merged({"targets": [t]}))
	else:
		tries = [base.merged({"point": [7, 4]}), base.merged({"point": [4, 7]}), base.merged({"point": [4, 4]})]
	for t in tries:
		var r := F.act(eng, st, "w", t)
		if r["ok"]:
			ok = true
			F.settle(eng, st, r, choice)
			break
		why = r["reason"]
	assert_true(ok, "%s: %s" % [sid, why])
	if not ok:
		return
	# Další kolo: konce tahů, opakované záchrany, zranění na začátku tahu, opakování kouzla
	for i in 6:
		var r2 := F.act(eng, st, st.current_id(), {"type": "end_turn"})
		if not r2["ok"]:
			break
		F.settle(eng, st, r2, choice)
		if st.current_id() == "w":
			break
	if sp.has("repeat") and st.current_id() == "w" and not MagicAction.repeat_effect(st.creature("w"), sid).is_empty():
		for t in tries:
			var r3 := F.act(eng, st, "w", t.merged({"repeat": true}))
			if r3["ok"]:
				F.settle(eng, st, r3, choice)
				break


func test_every_spell_resolves() -> void:
	var n := 0
	for sp in F.db().all("spells"):
		if bool(sp.get("rider", false)) or bool(sp.get("weapon_cantrip", false)) or str(sp.get("casting_time", "")) in ["reaction", "minute", "hour"]:
			continue
		n += 1
		_smoke(sp, "no" if n % 2 == 0 else "yes")
	assert_true(n > 120, "vyzkoušeno %d kouzel" % n)
