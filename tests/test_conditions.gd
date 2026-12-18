# test_conditions.gd – každý ze 15 stavů aspoň jeden test dopadu.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _pair(a_conds: Array = [], t_conds: Array = [], t_pos: Array = [2, 1]) -> Array:
	var eng := F.engine()
	var a := F.hero("a", [1, 1])
	var t := F.monster("goblin_warrior", "t", t_pos)
	for c in a_conds:
		a["conditions"].append({"id": c, "source": "x", "ends": {}})
	for c in t_conds:
		t["conditions"].append({"id": c, "source": "x", "ends": {}})
	var st := F.start(eng, [a, t], F.grid())
	return [eng, st]


func _mode(s: Array, attack_idx: int = 0) -> String:
	var st: CombatState = s[1]
	var a: Dictionary = st.creature("a")
	return AttackAction.attack_advantage(s[0], st, a, st.creature("t"), a["attacks"][attack_idx])["mode"]


func test_blinded() -> void:
	assert_eq(_mode(_pair(["blinded"])), "dis")
	assert_eq(_mode(_pair([], ["blinded"])), "adv")


func test_charmed() -> void:
	var s := _pair()
	s[1].creature("a")["conditions"].append({"id": "charmed", "source": "t", "ends": {}})
	assert_false(F.act(s[0], s[1], "a", {"type": "attack", "attack_id": "longsword", "target_id": "t"})["ok"])


func test_deafened() -> void:
	var s := _pair(["deafened"])
	assert_true(Conditions.has(s[1].creature("a"), "deafened"))
	assert_eq(_mode(s), "none", "hluchota útoky neovlivňuje")


func test_exhaustion() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.hero("a", [1, 1])], F.grid())
	var ctx := ResolutionContext.new()
	eng.add_condition(st, ctx, "a", "exhaustion", "", {}, {"levels": 2})
	var a: Dictionary = st.creature("a")
	assert_eq(Conditions.exhaustion_level(a), 2)
	assert_eq(Conditions.d20_penalty(a), -4)
	assert_eq(Creature.current_speed(a), 20)
	eng.add_condition(st, ctx, "a", "exhaustion", "", {}, {"levels": 4})
	assert_true(Creature.is_dead(st.creature("a")), "úroveň 6 = smrt")


func test_frightened() -> void:
	assert_eq(_mode(_pair(["frightened"])), "dis")
	var eng := F.engine()
	var a := F.hero("a", [1, 1])
	a["conditions"].append({"id": "frightened", "source": "x", "ends": {}})
	var st := F.start(eng, [a], F.grid())
	assert_eq(eng.check_mode(st, st.creature("a"), "athletics")["mode"], "dis")


func test_grappled() -> void:
	var s := _pair(["grappled"])
	assert_eq(Creature.current_speed(s[1].creature("a")), 0)
	assert_eq(_mode(s), "dis", "útok na někoho jiného než držitele")
	var s2 := _pair()
	s2[1].creature("a")["conditions"].append({"id": "grappled", "source": "t", "ends": {}})
	assert_eq(_mode(s2), "none", "útok na držitele bez nevýhody")


func test_incapacitated() -> void:
	var s := _pair(["incapacitated"])
	assert_false(F.act(s[0], s[1], "a", {"type": "dodge"})["ok"])
	assert_false(Creature.has_reaction(s[1].creature("a")))
	var eng := F.engine()
	var st := F.start(eng, [F.hero("a", [1, 1])], F.grid())
	st.creature("a")["concentration"] = {"spell_id": "bless"}
	eng.add_condition(st, ResolutionContext.new(), "a", "incapacitated", "")
	assert_true(st.creature("a")["concentration"].is_empty(), "Incapacitated ruší koncentraci")


func test_invisible() -> void:
	assert_eq(_mode(_pair(["invisible"])), "adv")
	assert_eq(_mode(_pair([], ["invisible"])), "dis")


func test_paralyzed() -> void:
	var s := _pair([], ["paralyzed"])
	assert_eq(_mode(s), "adv")
	assert_true(Conditions.auto_fail_save(s[1].creature("t"), "dex"))
	var r := F.act(s[0], s[1], "a", {"type": "attack", "attack_id": "longsword", "target_id": "t"}, [12, 12, 1, 1])
	assert_true(F.find(r["events"], "attack_resolved")[0]["data"]["crit"], "zásah z 5 stop je kritický")


func test_petrified() -> void:
	var eng := F.engine()
	var t := {"resist": [], "vuln": [], "immune": [], "conditions": [{"id": "petrified"}], "cond_immune": []}
	assert_eq(eng.damage_after_defenses(t, 10, "fire"), 5, "rezistence na vše")
	assert_true(Conditions.is_immune(t, "poisoned"))
	assert_eq(Creature.current_speed(t), 0)


func test_poisoned() -> void:
	assert_eq(_mode(_pair(["poisoned"])), "dis")
	var eng := F.engine()
	var a := F.hero("a", [1, 1])
	a["conditions"].append({"id": "poisoned", "source": "", "ends": {}})
	var st := F.start(eng, [a], F.grid())
	assert_eq(eng.check_mode(st, st.creature("a"), "stealth")["mode"], "dis")


func test_prone() -> void:
	assert_eq(_mode(_pair([], ["prone"])), "adv", "útok z 5 stop proti ležícímu")
	assert_eq(_mode(_pair([], ["prone"], [6, 1]), 1), "dis", "útok z dálky proti ležícímu")
	assert_eq(_mode(_pair(["prone"])), "dis", "ležící útočí s nevýhodou")


func test_restrained() -> void:
	var s := _pair([], ["restrained"])
	assert_eq(_mode(s), "adv")
	assert_eq(Creature.current_speed(s[1].creature("t")), 0)
	assert_eq(s[0].save_mode(s[1], s[1].creature("t"), "dex")["mode"], "dis")
	assert_eq(_mode(_pair(["restrained"])), "dis")


func test_stunned() -> void:
	var s := _pair([], ["stunned"])
	assert_eq(_mode(s), "adv")
	assert_true(Conditions.is_incapacitated(s[1].creature("t")))
	assert_true(Conditions.auto_fail_save(s[1].creature("t"), "str"))
	assert_false(Conditions.auto_fail_save(s[1].creature("t"), "wis"))


func test_unconscious() -> void:
	var s := _pair([], ["unconscious"])
	var r := F.act(s[0], s[1], "a", {"type": "attack", "attack_id": "longsword", "target_id": "t"}, [12, 12, 1, 1])
	assert_true(F.find(r["events"], "attack_resolved")[0]["data"]["crit"])
	assert_eq(Creature.current_speed(s[1].creature("t")), 0)


func test_condition_immunity() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.monster("skeleton", "s", [1, 1])], F.grid())
	assert_false(eng.add_condition(st, ResolutionContext.new(), "s", "poisoned", ""), "kostlivec je imunní vůči Poisoned")
