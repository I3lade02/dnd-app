# test_attack.gd – zásah/minutí, přirozená 20/1, rezistence/zranitelnost/imunita, dočasné HP, validace.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _setup(target_mid: String = "goblin_warrior", hero_over: Dictionary = {}) -> Array:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [1, 1], hero_over), F.monster(target_mid, "m1", [2, 1])], F.grid())
	return [eng, st]


func test_hit_and_damage() -> void:
	var s := _setup()
	var r := F.act(s[0], s[1], "hero", {"type": "attack", "attack_id": "longsword", "target_id": "m1"}, [15, 6])
	assert_true(r["ok"], r["reason"])
	var res := F.find(r["events"], "attack_resolved")
	assert_eq(res.size(), 1)
	assert_true(res[0]["data"]["hit"], "15+5=20 vs AC 15 zasáhne")
	var dmg := F.find(r["events"], "damage_applied")
	assert_eq(dmg[0]["data"]["amount"], 9)
	assert_eq(s[1].creature("m1")["hp"], 1)


func test_miss() -> void:
	var s := _setup()
	var r := F.act(s[0], s[1], "hero", {"type": "attack", "attack_id": "longsword", "target_id": "m1"}, [5])
	assert_false(F.find(r["events"], "attack_resolved")[0]["data"]["hit"])
	assert_eq(F.find(r["events"], "damage_applied").size(), 0)
	assert_eq(s[1].creature("m1")["hp"], 10)


func test_nat20_crit_doubles_dice() -> void:
	var s := _setup()
	var r := F.act(s[0], s[1], "hero", {"type": "attack", "attack_id": "longsword", "target_id": "m1"}, [20, 3, 4])
	var res: Dictionary = F.find(r["events"], "attack_resolved")[0]["data"]
	assert_true(res["hit"])
	assert_true(res["crit"])
	assert_eq(F.find(r["events"], "damage_applied")[0]["data"]["amount"], 10, "2d8 (3+4) + 3")
	assert_true(Creature.is_dead(s[1].creature("m1")), "goblin na 0 HP umírá")
	assert_eq(F.find(r["events"], "died").size(), 1)


func test_nat1_always_misses() -> void:
	var s := _setup("goblin_warrior", {})
	s[1].creature("hero")["attacks"][0]["to_hit"] = 50
	var r := F.act(s[0], s[1], "hero", {"type": "attack", "attack_id": "longsword", "target_id": "m1"}, [1])
	assert_false(F.find(r["events"], "attack_resolved")[0]["data"]["hit"])


func test_nat20_hits_high_ac() -> void:
	var s := _setup()
	s[1].creature("m1")["ac"] = 40
	var r := F.act(s[0], s[1], "hero", {"type": "attack", "attack_id": "longsword", "target_id": "m1"}, [20, 1, 1])
	assert_true(F.find(r["events"], "attack_resolved")[0]["data"]["hit"])


func test_resistance_vulnerability_immunity() -> void:
	var eng := F.engine()
	var t := {"resist": ["fire"], "vuln": ["bludgeoning"], "immune": ["poison"], "conditions": []}
	assert_eq(eng.damage_after_defenses(t, 9, "fire"), 4, "rezistence = polovina dolů")
	assert_eq(eng.damage_after_defenses(t, 7, "bludgeoning"), 14)
	assert_eq(eng.damage_after_defenses(t, 20, "poison"), 0)
	assert_eq(eng.damage_after_defenses(t, 5, "slashing"), 5)
	# Skeleton je zranitelný vůči bludgeoning.
	var s := _setup("skeleton")
	var h: Dictionary = s[1].creature("hero")
	h["attacks"][0]["damage"][0]["type"] = "bludgeoning"
	var r := F.act(s[0], s[1], "hero", {"type": "attack", "attack_id": "longsword", "target_id": "m1"}, [15, 3])
	assert_eq(F.find(r["events"], "damage_applied")[0]["data"]["amount"], 12, "(3+3)×2")


func test_temp_hp_absorbs_first() -> void:
	var s := _setup()
	s[1].creature("m1")["temp_hp"] = 5
	var r := F.act(s[0], s[1], "hero", {"type": "attack", "attack_id": "longsword", "target_id": "m1"}, [15, 4])
	var d: Dictionary = F.find(r["events"], "damage_applied")[0]["data"]
	assert_eq(d["temp_after"], 0)
	assert_eq(d["hp_after"], 8, "7 zranění: 5 dočasné + 2 skutečné")


func test_validation_reach_and_action() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [1, 1]), F.monster("goblin_warrior", "m1", [5, 5])], F.grid())
	var r := F.act(eng, st, "hero", {"type": "attack", "attack_id": "longsword", "target_id": "m1"})
	assert_false(r["ok"], "mimo dosah")
	var r2 := F.act(eng, st, "hero", {"type": "attack", "attack_id": "longbow", "target_id": "m1"}, [10, 1])
	assert_true(r2["ok"], r2["reason"])
	var r3 := F.act(eng, st, "hero", {"type": "attack", "attack_id": "longbow", "target_id": "m1"})
	assert_false(r3["ok"], "akce už je spotřebovaná")
	var r4 := F.act(eng, st, "m1", {"type": "attack", "attack_id": "scimitar", "target_id": "hero"})
	assert_false(r4["ok"], "goblin není na tahu")
	var r5 := F.act(eng, st, "hero", {"type": "dash"}, [], {"user_id": "u_other", "is_dm": false})
	assert_false(r5["ok"], "cizí tvor")


func test_ranged_disadvantage_adjacent_and_long_range() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("hero", [1, 1]), F.monster("goblin_warrior", "m1", [2, 1])], F.grid(40, 40))
	var h: Dictionary = st.creature("hero")
	var m: Dictionary = st.creature("m1")
	var adv := AttackAction.attack_advantage(eng, st, h, m, h["attacks"][1])
	assert_eq(adv["mode"], "dis", "nepřítel vedle")
	m["pos"] = [35, 35]
	var adv2 := AttackAction.attack_advantage(eng, st, h, m, {"kind": "ranged", "range": [80, 320]})
	assert_eq(adv2["mode"], "dis", "dlouhá vzdálenost")


func test_unarmed_grapple_and_shove() -> void:
	var s := _setup()
	# Grapple: goblin (Dex +2) neuspěje s 2 → Grappled.
	var r := F.act(s[0], s[1], "hero", {"type": "attack", "variant": "grapple", "target_id": "m1"}, [2])
	assert_true(r["ok"], r["reason"])
	assert_true(Conditions.has(s[1].creature("m1"), "grappled"))
	assert_eq(Creature.current_speed(s[1].creature("m1")), 0)
	var s2 := _setup()
	var r2 := F.act(s2[0], s2[1], "hero", {"type": "attack", "variant": "shove", "shove": "prone", "target_id": "m1"}, [2])
	assert_true(r2["ok"])
	assert_true(Conditions.has(s2[1].creature("m1"), "prone"))
	var s3 := _setup()
	F.act(s3[0], s3[1], "hero", {"type": "attack", "variant": "shove", "shove": "push", "target_id": "m1"}, [2])
	assert_eq(s3[1].creature("m1")["pos"], [3, 1], "odstrčen o 5 stop")
