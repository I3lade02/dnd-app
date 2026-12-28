# test_multiattack.gd – více útoků jednou akcí (Multiattack monster, Extra Attack postav), zvláštní akce monster
# (dech s obnovou, akce nahrazující útok), Parry, regenerace, efekty při zásahu ze statblocku.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _fight(mid: String, hero_over: Dictionary = {}, hero_pos: Array = [2, 1], order: Array = ["m", "hero"]) -> Array:
	var eng := F.engine()
	var o := {"hp": 200, "hp_max": 200}
	o.merge(hero_over, true)
	return [eng, F.start(eng, [F.hero("hero", hero_pos, o), F.monster(mid, "m", [3, 1])], F.grid(), order)]


func _atk(s: Array, attack_id: String, forced: Array = [10, 1]) -> Dictionary:
	return F.act(s[0], s[1], "m", {"type": "attack", "attack_id": attack_id, "target_id": "hero"}, forced)


func test_multiattack_count() -> void:
	var s := _fight("owlbear")
	assert_true(_atk(s, "rend", [10, 1, 1])["ok"])
	assert_eq(s[1].creature("m")["turn"]["attacks_left"], 1)
	assert_true(_atk(s, "rend", [10, 1, 1])["ok"], "druhý útok Multiattacku bez další akce")
	assert_false(_atk(s, "rend")["ok"], "třetí už ne")


func test_multiattack_limits_each_attack() -> void:
	# Brown Bear: jeden Bite a jeden Claw – dvakrát Bite nejde.
	var s := _fight("brown_bear")
	assert_true(_atk(s, "bite")["ok"])
	var r := _atk(s, "bite")
	assert_false(r["ok"], "Bite jen jednou")
	assert_true(_atk(s, "claw", [15, 1])["ok"])
	assert_true(Conditions.has(s[1].creature("hero"), "prone"), "Claw sráží k zemi")


func test_attack_outside_multiattack_is_single() -> void:
	# Ghoul: Multiattack jsou dva Bite; Claw je samostatná akce.
	var s := _fight("ghoul")
	assert_true(_atk(s, "claw", [10, 1, 1])["ok"])
	assert_eq(int(s[1].creature("m")["turn"]["attacks_left"]), 0)
	assert_false(_atk(s, "bite")["ok"])


func test_ghoul_claw_paralyzes_but_not_elf() -> void:
	var s := _fight("ghoul")
	_atk(s, "claw", [15, 1, 1])
	assert_true(Conditions.has(s[1].creature("hero"), "paralyzed"), "neúspěšná záchrana Con DC 10")
	F.act(s[0], s[1], "m", {"type": "end_turn"})
	F.act(s[0], s[1], "hero", {"type": "end_turn"})
	assert_false(Conditions.has(s[1].creature("hero"), "paralyzed"), "končí na konci jeho dalšího tahu")
	var e := _fight("ghoul", {"species": "elf"})
	_atk(e, "claw", [15, 1, 1])
	assert_false(Conditions.has(e[1].creature("hero"), "paralyzed"), "elfové jsou odolní")


func test_extra_attack_any_combination() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [2, 1], {"attacks_per_action": 2}), F.monster("ogre", "m", [3, 1])], F.grid())
	assert_true(F.act(eng, st, "hero", {"type": "attack", "attack_id": "longsword", "target_id": "m"}, [2])["ok"])
	assert_true(F.act(eng, st, "hero", {"type": "attack", "variant": "shove", "shove": "prone", "target_id": "m"}, [20])["ok"])
	assert_false(F.act(eng, st, "hero", {"type": "attack", "attack_id": "longsword", "target_id": "m"}, [2])["ok"])


func test_breath_weapon_and_recharge() -> void:
	var s := _fight("hell_hound", {}, [4, 1])
	var eng: RulesEngine = s[0]
	var st: CombatState = s[1]
	var cast := {"type": "cast", "spell_id": "hell_hound:fire_breath", "point": [5, 1]}
	var r := F.act(eng, st, "m", cast, [6, 6, 6, 6, 6, 1])
	assert_true(r["ok"], r["reason"])
	assert_eq(st.creature("hero")["hp"], 170, "5d6 = 30, neúspěch proti DC 12 ze statblocku")
	assert_eq(F.find(r["events"], "save_resolved")[0]["data"]["dc"], 12)
	assert_false(F.act(eng, st, "m", cast)["ok"], "vyčerpáno")
	# Obnova 5–6 na začátku tahu: 4 nestačí, 5 ano.
	F.act(eng, st, "m", {"type": "end_turn"})
	F.act(eng, st, "hero", {"type": "end_turn"}, [4])
	assert_eq(int(st.creature("m")["resources"]["fire_breath"]["current"]), 0)
	F.act(eng, st, "m", {"type": "end_turn"})
	var r2 := F.act(eng, st, "hero", {"type": "end_turn"}, [5])
	assert_eq(int(st.creature("m")["resources"]["fire_breath"]["current"]), 1)
	for e in F.find(r2["events"], "resource_restored"):
		if str(e["data"]["resource"]).begins_with("res:"):
			assert_eq(e["vis"], "dm", "obnovu schopnosti vidí jen DM")


func test_special_replaces_one_attack() -> void:
	# Lion: Roar nahradí jeden ze dvou útoků.
	var s := _fight("lion")
	var r := F.act(s[0], s[1], "m", {"type": "cast", "spell_id": "lion:roar", "targets": ["hero"]}, [1])
	assert_true(r["ok"], r["reason"])
	assert_true(Conditions.has(s[1].creature("hero"), "frightened"))
	assert_true(_atk(s, "rend")["ok"], "zbývá jeden Rend")
	assert_false(_atk(s, "rend")["ok"])


func test_parry_turns_hit_into_miss() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [2, 1]), F.monster("bandit_captain", "m", [3, 1])], F.grid())
	var r := F.act(eng, st, "hero", {"type": "attack", "attack_id": "longsword", "target_id": "m"}, [11])
	assert_true(r["pending"] != null, "16 proti AC 15 – Parry může pomoct")
	assert_eq(r["pending"].prompt["kind"], "parry")
	var r2 := F.answer(eng, st, r["pending"], {"choice": "yes"})
	assert_false(F.find(r2["events"], "attack_resolved")[0]["data"]["hit"], "16 < 17")
	assert_eq(int(st.creature("m")["turn"].get("reaction", 1)), 0)
	assert_eq(st.creature("m")["hp"], 52)


func test_troll_regeneration() -> void:
	var eng := F.engine()
	var troll := F.monster("troll", "m", [3, 1])
	troll["hp"] = 5
	var st := F.start(eng, [F.hero("hero", [2, 1]), troll], F.grid())
	F.act(eng, st, "hero", {"type": "attack", "attack_id": "longsword", "target_id": "m"}, [18, 8])
	assert_eq(st.creature("m")["hp"], 0)
	assert_false(Creature.is_dead(st.creature("m")), "troll na 0 HP ještě neumřel")
	F.act(eng, st, "hero", {"type": "end_turn"})
	assert_eq(st.creature("m")["hp"], 15, "regeneroval")
	assert_false(Conditions.has(st.creature("m"), "unconscious"))
	assert_eq(int(st.creature("m")["turn"]["move_left"]), 30, "a má normální tah")


func test_troll_fire_stops_regeneration() -> void:
	var eng := F.engine()
	var troll := F.monster("troll", "m", [3, 1])
	troll["hp"] = 5
	var over := {"attacks": [{"id": "torch", "name": "Pochodeň", "kind": "melee", "reach": 5, "to_hit": 20,
		"damage": [{"dice": "1d8", "bonus": 3, "type": "fire"}], "properties": [], "mastery": "", "weapon_id": "torch", "source": "weapon"}]}
	var st := F.start(eng, [F.hero("hero", [2, 1], over), troll], F.grid())
	F.act(eng, st, "hero", {"type": "attack", "attack_id": "torch", "target_id": "m"}, [10, 8])
	F.act(eng, st, "hero", {"type": "end_turn"})
	assert_true(Creature.is_dead(st.creature("m")), "oheň regeneraci zastavil")


func test_life_drain_lowers_max_hp() -> void:
	var s := _fight("specter", {"hp": 20, "hp_max": 20})
	_atk(s, "life_drain", [18, 3, 4])
	assert_eq(s[1].creature("hero")["hp_max"], 13)
	assert_eq(s[1].creature("hero")["hp"], 13)


func test_bloodied_frenzy_and_authority_aura() -> void:
	var s := _fight("berserker")
	var st: CombatState = s[1]
	var m := st.creature("m")
	var atk := Creature.find_attack(m, "greataxe")
	assert_eq(AttackAction.attack_advantage(s[0], st, m, st.creature("hero"), atk)["mode"], "none")
	m["hp"] = 33
	assert_eq(AttackAction.attack_advantage(s[0], st, m, st.creature("hero"), atk)["mode"], "adv")
	var eng := F.engine()
	var st2 := F.start(eng, [F.hero("hero", [2, 1]), F.monster("goblin_warrior", "g", [3, 1]), F.monster("hobgoblin_captain", "c", [5, 1])], F.grid())
	assert_true(st2.in_authority_aura(st2.creature("g")))
	st2.creature("c")["pos"] = [9, 1]
	assert_false(st2.in_authority_aura(st2.creature("g")), "dál než 10 stop")


func test_brave_applies_to_monster_fear() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.monster("mummy", "m", [3, 1]), F.hero("hero", [2, 1], {"features": ["brave"]})], F.grid())
	var r := F.act(eng, st, "m", {"type": "cast", "spell_id": "mummy:dreadful_glare", "targets": ["hero"]}, [2, 15])
	assert_eq(F.find(r["events"], "save_resolved")[0]["data"]["success"], true, "Brave dává výhodu proti Frightened")


func test_monster_actions_hidden_from_spell_lists() -> void:
	for sp in F.db().all("spells"):
		assert_false(str(sp["id"]).contains(":"), "%s nemá být v nabídce kouzel" % sp["id"])
	assert_false(F.db().spell("hell_hound:fire_breath").is_empty())
