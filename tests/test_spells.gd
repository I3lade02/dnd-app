# test_spells.gd – kouzla ze 6.7: útok kouzlem, záchrany, plochy, léčení, buffy, upcast, sloty, Shield.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _wiz(extra: Array = [], order: Array = []) -> Array:
	var eng := F.engine()
	var cs: Array = [F.premade("ch_elarin", "eln", [1, 1], "u2"), F.monster("goblin_warrior", "g", [4, 1])]
	cs.append_array(extra)
	var st := F.start(eng, cs, F.grid(), order)
	return [eng, st]


func _cleric(extra: Array = [], order: Array = []) -> Array:
	var eng := F.engine()
	var cs: Array = [F.premade("ch_mara", "mara", [1, 1], "u3"), F.monster("goblin_warrior", "g", [4, 1])]
	cs.append_array(extra)
	var st := F.start(eng, cs, F.grid(), order)
	return [eng, st]


func test_premade_casters_stats() -> void:
	var s := _wiz()
	var e: Dictionary = s[1].creature("eln")
	assert_eq(e["spellcasting"]["dc"], 13)
	assert_eq(e["spellcasting"]["attack"], 5)
	assert_eq(e["slots"]["1"]["max"], 2)
	assert_has(e["spells"], "prestidigitation", "High Elf cantrip")
	assert_has(e["spells"], "thunderwave", "Magic Initiate")


func test_fire_bolt_attack() -> void:
	var s := _wiz()
	var r := F.act(s[0], s[1], "eln", {"type": "cast", "spell_id": "fire_bolt", "targets": ["g"]}, [15, 7])
	assert_true(r["ok"], r["reason"])
	assert_true(F.find(r["events"], "attack_resolved")[0]["data"]["hit"])
	assert_eq(F.find(r["events"], "damage_applied")[0]["data"]["amount"], 7)
	assert_eq(s[1].creature("eln")["slots"]["1"]["current"], 2, "cantrip nestojí slot")


func test_ray_of_frost_slows() -> void:
	var s := _wiz()
	s[1].creature("g")["hp"] = 30
	F.act(s[0], s[1], "eln", {"type": "cast", "spell_id": "ray_of_frost", "targets": ["g"]}, [15, 2])
	assert_eq(Creature.current_speed(s[1].creature("g")), 20)


func test_magic_missile_auto_hit_and_upcast() -> void:
	var s := _wiz()
	s[1].creature("g")["hp"] = 40
	var r := F.act(s[0], s[1], "eln", {"type": "cast", "spell_id": "magic_missile", "slot_level": 1, "targets": ["g", "g", "g"]}, [1, 2, 3])
	assert_true(r["ok"], r["reason"])
	var total := 0
	for d in F.find(r["events"], "damage_applied"):
		total += int(d["data"]["amount"])
	assert_eq(total, 2 + 3 + 4, "3 šipky po 1d4+1")
	assert_eq(F.find(r["events"], "attack_resolved").size(), 0, "bez hodu na útok")
	assert_eq(s[1].creature("eln")["slots"]["1"]["current"], 1)
	assert_eq(MagicAction.darts(s[0].content.spell("magic_missile"), 2), 4, "upcast = +1 šipka")


func test_one_slot_per_turn() -> void:
	var s := _wiz()
	s[1].creature("g")["hp"] = 40
	F.act(s[0], s[1], "eln", {"type": "cast", "spell_id": "magic_missile", "targets": ["g", "g", "g"]}, [1, 1, 1])
	s[1].creature("eln")["turn"]["action"] = 1
	var r := F.act(s[0], s[1], "eln", {"type": "cast", "spell_id": "magic_missile", "targets": ["g", "g", "g"]})
	assert_false(r["ok"], "druhý slot ve stejném tahu")


func test_burning_hands_cone_save() -> void:
	var s := _wiz([F.monster("goblin_warrior", "g2", [4, 2]), F.monster("goblin_warrior", "g3", [10, 10])])
	s[1].creature("g")["pos"] = [2, 1]
	# g: neúspěch (2) → 3d6 plně; g2: úspěch (19) → polovina
	var r := F.act(s[0], s[1], "eln", {"type": "cast", "spell_id": "burning_hands", "point": [3, 1]}, [4, 4, 4, 2, 19])
	assert_true(r["ok"], r["reason"])
	var dm := {}
	for d in F.find(r["events"], "damage_applied"):
		dm[d["data"]["target_id"]] = int(d["data"]["amount"])
	assert_eq(dm.get("g", -1), 12)
	assert_eq(dm.get("g2", -1), 6, "úspěch = polovina")
	assert_false(dm.has("g3"), "mimo kužel")


func test_thunderwave_push() -> void:
	var s := _wiz()
	s[1].creature("g")["pos"] = [2, 1]
	s[1].creature("g")["hp"] = 40
	var r := F.act(s[0], s[1], "eln", {"type": "cast", "spell_id": "thunderwave", "point": [2, 1]}, [3, 3, 2])
	assert_true(r["ok"], r["reason"])
	assert_eq(s[1].creature("g")["hp"], 34)
	assert_eq(s[1].creature("g")["pos"], [4, 1], "odhozen o 10 stop")


func test_mage_armor() -> void:
	var s := _wiz()
	assert_eq(Creature.current_ac(s[1].creature("eln")), 12)
	var r := F.act(s[0], s[1], "eln", {"type": "cast", "spell_id": "mage_armor", "targets": ["eln"]})
	assert_true(r["ok"], r["reason"])
	assert_eq(Creature.current_ac(s[1].creature("eln")), 15, "13 + Dex 2")


func test_shield_reaction() -> void:
	var s := _wiz([], ["g", "eln"])
	s[1].creature("g")["pos"] = [2, 1]
	var r := F.act(s[0], s[1], "g", {"type": "attack", "attack_id": "scimitar", "target_id": "eln"}, [10])
	var p: ResolutionContext = r["pending"]
	assert_true(p != null, "nabídne Shield (14 zasáhne AC 12, ne 17)")
	assert_eq(p.prompt["kind"], "shield")
	assert_eq(p.prompt["to"], "u2")
	var r2 := F.answer(s[0], s[1], p, {"choice": "yes"})
	assert_false(F.find(r2["events"], "attack_resolved")[0]["data"]["hit"])
	assert_eq(s[1].creature("eln")["slots"]["1"]["current"], 1)
	assert_eq(Creature.current_ac(s[1].creature("eln")), 17, "Shield trvá do začátku tahu")


func test_cure_wounds_and_healing_word() -> void:
	var s := _cleric([F.hero("ally", [2, 2], {"controller": "u3"})])
	s[1].creature("ally")["hp"] = 5
	var r := F.act(s[0], s[1], "mara", {"type": "cast", "spell_id": "cure_wounds", "targets": ["ally"]}, [3, 4])
	assert_true(r["ok"], r["reason"])
	assert_eq(s[1].creature("ally")["hp"], 15, "2d8 (7) + Wis 3")
	assert_false(F.act(s[0], s[1], "mara", {"type": "cast", "spell_id": "healing_word", "targets": ["ally"]})["ok"],
		"druhý slot v tahu nejde")


func test_healing_word_revives() -> void:
	var s := _cleric([F.hero("ally", [5, 5], {"controller": "u3"})])
	var a: Dictionary = s[1].creature("ally")
	a["hp"] = 0
	a["conditions"] = [{"id": "unconscious", "source": "", "ends": {}, "tag": "dying"}]
	var r := F.act(s[0], s[1], "mara", {"type": "cast", "spell_id": "healing_word", "targets": ["ally"]}, [1, 1])
	assert_true(r["ok"], r["reason"])
	assert_eq(s[1].creature("ally")["hp"], 5)
	assert_false(Conditions.has(s[1].creature("ally"), "unconscious"))
	assert_eq(s[1].creature("mara")["turn"]["bonus"], 0)


func test_bless_adds_d4() -> void:
	var s := _cleric([F.hero("ally", [2, 2])])
	var r := F.act(s[0], s[1], "mara", {"type": "cast", "spell_id": "bless", "targets": ["ally", "mara"]})
	assert_true(r["ok"], r["reason"])
	assert_eq(s[1].creature("mara")["concentration"].get("spell_id", ""), "bless")
	var ally: Dictionary = s[1].creature("ally")
	assert_true(Creature.has_effect(ally, "bless"))
	# Útok spojence: d20=10, bless d4=3 → 10+5+3 = 18
	s[1].creature("ally")["pos"] = [3, 1]
	s[1].data["turn_index"] = s[1].data["order"].find("ally")
	s[1].data["turn_id"] = 99
	ally["turn"] = {"action": 1, "bonus": 1, "reaction": 1, "move_left": 30, "attacks_left": 0}
	var r2 := F.act(s[0], s[1], "ally", {"type": "attack", "attack_id": "longsword", "target_id": "g"}, [10, 3, 1])
	assert_true(r2["ok"], r2["reason"])
	assert_eq(F.find(r2["events"], "attack_resolved")[0]["data"]["total"], 18)


func test_guiding_bolt_advantage() -> void:
	var s := _cleric([F.hero("ally", [5, 1])])
	s[1].creature("g")["hp"] = 50
	var r := F.act(s[0], s[1], "mara", {"type": "cast", "spell_id": "guiding_bolt", "targets": ["g"]}, [15, 1, 1, 1, 1])
	assert_true(r["ok"], r["reason"])
	assert_eq(s[1].creature("g")["hp"], 46)
	var ally: Dictionary = s[1].creature("ally")
	assert_eq(AttackAction.attack_advantage(s[0], s[1], ally, s[1].creature("g"), ally["attacks"][0])["mode"], "adv")


func test_sacred_flame_ignores_cover() -> void:
	var s := _cleric([F.hero("ally", [2, 1])])
	var r := F.act(s[0], s[1], "mara", {"type": "cast", "spell_id": "sacred_flame", "targets": ["g"]}, [10, 5])
	assert_true(r["ok"], r["reason"])
	var sv: Dictionary = F.find(r["events"], "save_resolved")[0]["data"]
	assert_eq(sv["total"], 12, "10 + Dex 2, bez bonusu za krytí")
	assert_false(sv["success"])
	assert_eq(s[1].creature("g")["hp"], 5)


func test_shield_of_faith_free_cast() -> void:
	var s := _cleric()
	var base := Creature.current_ac(s[1].creature("mara"))
	var r := F.act(s[0], s[1], "mara", {"type": "cast", "spell_id": "shield_of_faith", "targets": ["mara"], "free": true})
	assert_true(r["ok"], r["reason"])
	assert_eq(Creature.current_ac(s[1].creature("mara")), base + 2)
	assert_eq(s[1].creature("mara")["slots"]["1"]["current"], 2, "volné seslání z Magic Initiate")
	assert_eq(s[1].creature("mara")["free_casts"]["shield_of_faith"]["current"], 0)


func test_spare_the_dying() -> void:
	var s := _cleric([F.hero("ally", [2, 2])])
	var a: Dictionary = s[1].creature("ally")
	a["hp"] = 0
	a["conditions"] = [{"id": "unconscious", "source": "", "ends": {}, "tag": "dying"}]
	var r := F.act(s[0], s[1], "mara", {"type": "cast", "spell_id": "spare_the_dying", "targets": ["ally"]})
	assert_true(r["ok"], r["reason"])
	assert_true(s[1].creature("ally")["death"]["stable"])


func test_guidance_on_check() -> void:
	var s := _cleric([F.hero("ally", [2, 1])])
	F.act(s[0], s[1], "mara", {"type": "cast", "spell_id": "guidance", "targets": ["ally"]})
	assert_true(Creature.has_effect(s[1].creature("ally"), "guidance"))


func test_shocking_grasp_no_reactions() -> void:
	var s := _wiz()
	s[1].creature("g")["pos"] = [2, 1]
	s[1].creature("g")["hp"] = 30
	F.act(s[0], s[1], "eln", {"type": "cast", "spell_id": "shocking_grasp", "targets": ["g"]}, [15, 2])
	assert_true(Creature.has_effect(s[1].creature("g"), "no_opportunity_attacks"), "zasažený nemůže dělat příležitostné útoky")


func test_cantrip_scaling() -> void:
	var sp: Dictionary = F.db().spell("fire_bolt")
	assert_eq(MagicAction.scale_dice("1d10", sp, {"level": 4}, 0), "1d10")
	assert_eq(MagicAction.scale_dice("1d10", sp, {"level": 5}, 0), "2d10")
	assert_eq(MagicAction.scale_dice("1d10", sp, {"level": 11}, 0), "3d10")
	var bh: Dictionary = F.db().spell("burning_hands")
	assert_eq(Dice.average(MagicAction.scale_dice("3d6", bh, {"level": 3}, 2)), Dice.average("4d6"))
