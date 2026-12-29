# test_strong_monsters.gd – monstra CR 4–17: sevření se svázanými stavy, zkamenění, smrad a pohled, hlavy hydry, vstřebávání,
# kousnutí upíra, kouzla na vyšším kruhu, bonusová kouzla a legendární akce (i s autopilotem).
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _start(mid: String, pos: Array = [5, 4], hero: Dictionary = {}, order: Array = ["m", "a"], extra: Array = []) -> Array:
	var eng := F.engine()
	var a := F.hero("a", [4, 4], {"hp": 300, "hp_max": 300}.merged(hero, true))
	return [eng, F.start(eng, [a, F.monster(mid, "m", pos)] + extra, F.grid(26, 16), order)]


func _do(s: Array, cid: String, action: Dictionary, forced: Array = []) -> Array:
	var r := F.act(s[0], s[1], cid, action, forced)
	assert_true(r["ok"], "%s: %s" % [str(action), r["reason"]])
	return F.settle(s[0], s[1], r) if r["ok"] else []


func _special(s: Array, id: String, over: Dictionary, forced: Array = []) -> Array:
	return _do(s, "m", {"type": "cast", "spell_id": "%s:%s" % [s[1].creature("m")["monster_id"], id]}.merged(over, true), forced)


func _conds(s: Array, cid: String = "a") -> Array:
	var out: Array = s[1].creature(cid)["conditions"].map(func(c): return c["id"])
	out.sort()
	return out


func _hurt(s: Array, cid: String, amount: int, type: String, source: String = "a") -> void:
	var ctx := ResolutionContext.new()
	ctx.group = "x"
	ctx.push_back([{"op": "dmg.apply", "target": cid, "source": source, "parts": [{"amount": amount, "type": type}]}])
	s[0].run(s[1], ctx)


# --- Sevření ----------------------------------------------------------------------------------

func test_grapple_links_and_reach() -> void:
	var s := _start("chuul", [6, 4])      # kleště na 10 stop
	_do(s, "m", {"type": "attack", "attack_id": "pincer", "target_id": "a"}, [18, 5])
	assert_eq(_conds(s), ["grappled"])
	assert_eq(int(Conditions.get_entry(s[1].creature("a"), "grappled")["ft"]), 10)
	_special(s, "paralyzing_tentacles", {"targets": ["a"]}, [1])
	assert_eq(_conds(s), ["grappled", "paralyzed", "poisoned"])
	_do(s, "m", {"type": "end_turn"})
	_do(s, "a", {"type": "end_turn"}, [20])
	assert_eq(_conds(s), ["grappled"], "úspěch zruší jed i ochrnutí")
	s[0].die(s[1], _ctx(), "m", "test")
	assert_eq(_conds(s), [], "mrtvý nedrží")


func _ctx() -> ResolutionContext:
	var c := ResolutionContext.new()
	c.group = "x"
	return c


func test_needs_grapple_and_vampire_bite() -> void:
	var s := _start("vampire_spawn", [5, 4], {"hp": 60, "hp_max": 60})
	var bite := {"type": "cast", "spell_id": "vampire_spawn:bite", "targets": ["a"]}
	assert_false(F.act(s[0], s[1], "m", bite)["ok"], "volného kousnout nejde")
	s[1].creature("m")["hp"] = 50
	_do(s, "m", {"type": "attack", "attack_id": "claw", "target_id": "a"}, [18, 1, 1])
	_do(s, "m", {"type": "attack", "attack_id": "claw", "target_id": "a"}, [18, 1, 1])
	assert_eq(int(s[1].creature("a")["hp"]), 50)
	_do(s, "m", bite, [1, 2, 3, 3, 3])
	assert_eq([int(s[1].creature("a")["hp"]), int(s[1].creature("a")["hp_max"]), int(s[1].creature("m")["hp"])], [36, 51, 59], "nekrotických 9 dolů z maxima a k upírovi")
	assert_false(F.act(s[0], s[1], "m", bite)["ok"], "Multiattack je vyčerpaný")


func test_engulf_hurts_until_escape() -> void:
	var s := _start("shambling_mound")
	_special(s, "engulf", {"targets": ["a"]}, [1])
	assert_eq(_conds(s), ["blinded", "grappled", "restrained"])
	_do(s, "m", {"type": "end_turn"}, [2, 2, 2])
	assert_eq(int(s[1].creature("a")["hp"]), 294, "3d6 na začátku tahu")
	_do(s, "a", {"type": "escape_grapple"}, [20])
	assert_eq(_conds(s), [])
	_hurt(s, "m", 20, "slashing")
	_hurt(s, "m", 12, "lightning")
	assert_eq(int(s[1].creature("m")["hp"]), 102, "blesk ho léčí")


func test_roper_reel() -> void:
	var s := _start("roper", [14, 4])
	_special(s, "tentacle", {"targets": ["a"]}, [18])
	assert_eq(_conds(s), ["grappled", "poisoned"])
	_special(s, "reel", {"targets": ["a"]})
	assert_eq(s[1].creature("a")["pos"], [10, 4], "přitažení o 30 stop")
	assert_eq(_conds(s), ["grappled", "poisoned"], "drží na 60 stop")


# --- Zkamenění, smrad, pohled ---------------------------------------------------------------------

func test_petrifying_gaze() -> void:
	var s := _start("medusa", [6, 4])
	_special(s, "petrifying_gaze", {"point": [4, 4]}, [1])
	assert_eq(_conds(s), ["restrained"])
	_do(s, "m", {"type": "end_turn"})
	_do(s, "a", {"type": "end_turn"}, [1])
	assert_eq(_conds(s), ["petrified"])
	_do(s, "m", {"type": "end_turn"})
	_do(s, "a", {"type": "end_turn"})
	assert_eq(_conds(s), ["petrified"], "natrvalo")


func test_paralyzing_breath_can_be_shaken() -> void:
	var s := _start("young_silver_dragon", [6, 4])
	_special(s, "paralyzing_breath", {"point": [4, 4]}, [1])
	assert_eq(_conds(s), ["incapacitated"])
	_do(s, "m", {"type": "end_turn"})
	_do(s, "a", {"type": "end_turn"}, [1])
	assert_eq(_conds(s), ["paralyzed"])
	_do(s, "m", {"type": "end_turn"})
	_do(s, "a", {"type": "end_turn"}, [20])
	assert_eq(_conds(s), [])


func test_hezrou_stench_and_chain_devil_gaze() -> void:
	var s := _start("hezrou", [6, 4])
	_do(s, "m", {"type": "end_turn"}, [9])
	assert_eq(_conds(s), ["poisoned"], "DC 16 na 10 stop")
	s = _start("chain_devil", [8, 4])
	_do(s, "m", {"type": "end_turn"}, [2])
	assert_eq([_conds(s), int(s[1].creature("m")["turn"]["reaction"])], [["frightened"], 0])
	_do(s, "a", {"type": "end_turn"})
	assert_eq(_conds(s), [], "jen do konce tahu")


# --- Hydra a obrana golemů ----------------------------------------------------------------------

func test_hydra_heads() -> void:
	var s := _start("hydra")
	assert_eq(AttackAction.per_action(s[1].creature("m")), 5)
	_do(s, "m", {"type": "end_turn"})
	_hurt(s, "m", 20, "slashing")
	assert_eq(int(s[1].creature("m")["resources"]["heads"]["current"]), 5)
	_hurt(s, "m", 6, "slashing")
	_hurt(s, "m", 30, "slashing")
	assert_eq(int(s[1].creature("m")["resources"]["heads"]["current"]), 4, "za tah nejvýš jedna hlava")
	_do(s, "a", {"type": "end_turn"})
	assert_eq(AttackAction.per_action(s[1].creature("m")), 4)
	var hp := int(s[1].creature("m")["hp"])
	_do(s, "m", {"type": "end_turn"})
	assert_eq([int(s[1].creature("m")["resources"]["heads"]["current"]), int(s[1].creature("m")["hp"])], [6, hp + 20], "dvě za jednu a +20 HP")
	_hurt(s, "m", 30, "fire")
	_do(s, "a", {"type": "end_turn"})
	_do(s, "m", {"type": "end_turn"})
	assert_eq(int(s[1].creature("m")["resources"]["heads"]["current"]), 5, "oheň dorůstání zastavil")


func test_iron_golem_absorbs_fire_and_acid_burns_back() -> void:
	var s := _start("iron_golem", [5, 4], {}, ["a", "m"])
	_hurt(s, "m", 50, "force")
	_hurt(s, "m", 30, "fire")
	assert_eq(int(s[1].creature("m")["hp"]), 232)
	s = _start("black_pudding", [5, 4], {}, ["a", "m"])
	_do(s, "a", {"type": "attack", "attack_id": "longsword", "target_id": "m"}, [18, 4, 5])
	assert_eq(int(s[1].creature("a")["hp"]), 295, "Corrosive Form")


# --- Kouzla monster -------------------------------------------------------------------------------

func test_mage_fireball_at_level_four() -> void:
	var s := _start("mage", [14, 4])
	var ev := _do(s, "m", {"type": "cast", "spell_id": "fireball", "free": true, "point": [4, 4]}, [1, 1, 1, 1, 1, 1, 1, 1, 1, 1])
	assert_eq(F.find(ev, EventTypes.SPELL_CAST)[0]["data"]["slot_level"], 4)
	assert_eq(int(s[1].creature("a")["hp"]), 291, "9d6 místo 8d6")
	assert_eq(int(s[1].creature("m")["free_casts"]["fireball"]["current"]), 1)


func test_at_will_quick_and_multiattack_spells() -> void:
	var s := _start("oni", [8, 4])
	_do(s, "m", {"type": "cast", "spell_id": "invisibility", "free": true, "targets": ["m"]})
	assert_eq([int(s[1].creature("m")["turn"]["bonus"]), int(s[1].creature("m")["turn"]["action"])], [0, 1], "bonusovou akcí")
	s = _start("imp", [8, 4])
	_do(s, "m", {"type": "cast", "spell_id": "invisibility", "free": true, "targets": ["m"]})
	assert_true(Conditions.has(s[1].creature("m"), "invisible"), "at will i na tvory z dřívějška")
	s = _start("adult_red_dragon", [6, 4])
	_do(s, "m", {"type": "attack", "attack_id": "rend", "target_id": "a"}, [15, 5, 2, 2])
	_do(s, "m", {"type": "cast", "spell_id": "scorching_ray", "free": true, "targets": ["a"]}, [2, 2, 2])
	assert_eq(int(s[1].creature("m")["turn"]["attacks_left"]), 1, "paprsky nahradí jeden Rend")
	_do(s, "m", {"type": "attack", "attack_id": "rend", "target_id": "a"}, [2])
	assert_false(F.act(s[0], s[1], "m", {"type": "cast", "spell_id": "scorching_ray", "free": true, "targets": ["a"]})["ok"])


func test_acid_arrow() -> void:
	var s := _start("adult_black_dragon", [10, 4], {"ac": 15})
	_do(s, "m", {"type": "cast", "spell_id": "acid_arrow", "free": true, "targets": ["a"]}, [2, 2, 2, 2, 2, 2])
	assert_eq(int(s[1].creature("a")["hp"]), 295, "minutí = polovina z 5d4 (3. kruh)")
	s = _start("adult_black_dragon", [10, 4], {"ac": 15})
	_do(s, "m", {"type": "cast", "spell_id": "acid_arrow", "free": true, "targets": ["a"]}, [15, 1, 1, 1, 1, 1])
	assert_eq(int(s[1].creature("a")["hp"]), 295)
	s[1].creature("m")["legendary"]["options"].clear()
	_do(s, "m", {"type": "end_turn"})
	_do(s, "a", {"type": "end_turn"}, [2, 2, 2])
	assert_eq(int(s[1].creature("a")["hp"]), 289, "další 3d4 na konci tahu")


func test_big_breath_starts_at_the_mouth() -> void:
	var s := _start("adult_white_dragon", [10, 4])
	var c: Dictionary = s[1].creature("m")
	var sp: Dictionary = MagicAction.spell_def(s[0], "adult_white_dragon:cold_breath")
	var left: Array = MagicAction.area_cells_for(s[1], c, sp, [4, 5])
	var right: Array = MagicAction.area_cells_for(s[1], c, sp, [20, 5])
	assert_true(left.has(Vector2i(9, 5)) and not left.any(func(x): return x.x > 9), "doleva od levého okraje")
	assert_true(right.has(Vector2i(13, 5)) and not right.any(func(x): return x.x < 13), "doprava od pravého")


# --- Legendární akce ------------------------------------------------------------------------------

func test_legendary_pounce_after_enemy_turn() -> void:
	var s := _start("adult_black_dragon", [10, 4], {}, ["m", "a", "b"], [F.hero("b", [4, 10], {"hp": 90, "hp_max": 90})])
	_do(s, "m", {"type": "end_turn"})
	var r := F.act(s[0], s[1], "a", {"type": "end_turn"})
	assert_eq([str(r["pending"].prompt["kind"]), str(r["pending"].prompt["to"])], ["legendary", "dm"])
	assert_eq(r["pending"].prompt["data"]["options"].map(func(x): return x["id"]), ["pounce", "cloud_of_insects", "frightful_presence"])
	r = F.answer(s[0], s[1], r["pending"], {"choice": "pounce"})
	assert_eq(r["pending"].prompt["data"]["options"].size(), 2, "vybírá se cíl")
	r = F.answer(s[0], s[1], r["pending"], {"choice": "pounce>a"}, [15, 3, 3, 4])
	F.settle(s[0], s[1], r)
	assert_eq(int(s[1].creature("a")["hp"]), 284, "2d6+6 a 1d8 kyselinou")
	assert_true(s[1].gap_ft(s[1].creature("m"), s[1].creature("a")) <= 10, "přiskočil")
	assert_eq([int(s[1].creature("m")["resources"]["legendary"]["current"]), s[1].current_id()], [2, "b"])
	r = F.act(s[0], s[1], "b", {"type": "end_turn"})
	r = F.answer(s[0], s[1], r["pending"], {"choice": "frightful_presence"})
	if r["pending"] != null and str(r["pending"].prompt["kind"]) == "legendary":
		r = F.answer(s[0], s[1], r["pending"], {"choice": "frightful_presence>a"}, [1, 1])
	F.settle(s[0], s[1], r)
	assert_true(Conditions.has(s[1].creature("a"), "frightened"))
	assert_eq([s[1].current_id(), int(s[1].creature("m")["resources"]["legendary"]["current"]), int(s[1].creature("m")["turn"]["action"])], ["m", 3, 1], "na začátku tahu se zásoba obnoví a akce zůstává")


func test_legendary_not_asked_when_pointless() -> void:
	var s := _start("vampire", [20, 10], {}, ["m", "a", "z"], [F.monster("zombie", "z", [22, 10])])
	_do(s, "m", {"type": "end_turn"})
	s[1].creature("m")["legendary"]["options"].pop_back()
	var r := F.act(s[0], s[1], "a", {"type": "end_turn"})
	assert_eq(r["pending"], null, "na nikoho nedosáhne")
	s[1].creature("a")["pos"] = [18, 10]
	r = F.act(s[0], s[1], "z", {"type": "end_turn"})
	assert_ne(r["pending"], null, "po tahu spojence jen proto, že by akce propadly")
	F.settle(s[0], s[1], r)
	assert_eq(int(s[1].creature("m")["resources"]["legendary"]["current"]), 3)


func test_legendary_autopilot_and_resistance() -> void:
	var s := _start("adult_red_dragon", [7, 4], {}, ["m", "a"])
	_do(s, "m", {"type": "end_turn"})
	var r := F.act(s[0], s[1], "a", {"type": "end_turn"})
	var n := 0
	while r["pending"] != null and n < 6:
		n += 1
		r = F.answer(s[0], s[1], r["pending"], Autopilot.answer(s[0], s[1], r["pending"].prompt))
	assert_eq(r["pending"], null)
	assert_eq(s[1].current_id(), "m")
	var seen := false
	for _i in 12:
		var a := Autopilot.next(s[0], s[1], "m")
		if a["type"] == "end_turn":
			break
		seen = true
		_do(s, "m", a)
	assert_true(seen, "autopilot draka něco udělá")


func test_every_strong_monster_plays() -> void:
	# Každé monstrum CR 4+ odehraje s autopilotem dva tahy proti postavám a nic nespadne.
	var bad: Array = []
	for m in F.db().all("monsters"):
		if Ability.cr_value(m.get("cr", "0")) < 4.0 or bool(m.get("summon", false)):
			continue
		var s := _start(str(m["id"]), [9, 5], {}, ["m", "a", "b"], [F.hero("b", [5, 8], {"hp": 300, "hp_max": 300})])
		for _t in 2:
			for _i in 14:
				var a := Autopilot.next(s[0], s[1], "m")
				var r := F.act(s[0], s[1], "m", a)
				if not r["ok"]:
					bad.append("%s: %s – %s" % [m["id"], str(a), r["reason"]])
					break
				F.settle(s[0], s[1], r, "yes")
				if a["type"] == "end_turn" or s[1].current_id() != "m":
					break
			for who in ["a", "b"]:
				if s[1].current_id() == who:
					F.settle(s[0], s[1], F.act(s[0], s[1], who, {"type": "end_turn"}), "yes")
	assert_eq(bad, [])
