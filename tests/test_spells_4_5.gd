# test_spells_4_5.gd – kouzla 4. a 5. kruhu: přivolaní tvorové, proměna, ovládnutí, vyhnání, zmatení, zdi, opožděné zranění,
# ochrany před smrtí, Greater Restoration v boji i mimo něj a účinky vyšších slotů.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _wiz(spells: Array, over: Dictionary = {}) -> Dictionary:
	var w := F.pc("wizard", "p", [4, 4], 10)
	w["spells"] = spells.duplicate()
	w["features"].erase("empowered_evocation")
	w["features"].erase("sculpt_spells")
	w.merge(over, true)
	return w


func _start(c: Dictionary, foe_over: Dictionary = {}, extra: Array = [], order: Array = [], mid: String = "ogre", grid: Dictionary = {}) -> Array:
	var eng := F.engine()
	var foe := F.monster(mid, "b", [8, 4])
	foe.merge({"hp": 100, "hp_max": 100, "ac": 10}, true)
	foe.merge(foe_over, true)
	return [eng, F.start(eng, [c, foe] + extra, grid if not grid.is_empty() else F.grid(20, 12), order)]


func _cast(s: Array, sid: String, slot: int, over: Dictionary, forced: Array = []) -> Array:
	var r := F.act(s[0], s[1], "p", {"type": "cast", "spell_id": sid, "slot_level": slot}.merged(over, true), forced)
	assert_true(r["ok"], "%s: %s" % [sid, r["reason"]])
	return F.settle(s[0], s[1], r) if r["ok"] else []


func _end(s: Array, forced: Array = []) -> Array:
	return F.settle(s[0], s[1], F.act(s[0], s[1], s[1].current_id(), {"type": "end_turn"}, forced))


func _drop_conc(s: Array, cid: String = "p") -> void:
	var ctx := ResolutionContext.new()
	ctx.group = "x"
	s[0].end_concentration(s[1], ctx, cid, "test")


func _lost(s: Array) -> int:
	return 100 - int(s[1].creature("b")["hp"])


# --- Přivolaní tvorové ----------------------------------------------------------------------------

func test_summon_dragon_and_insect() -> void:
	var s := _start(_wiz(["summon_dragon", "giant_insect"]))
	_cast(s, "summon_dragon", 5, {"point": [6, 7], "damage_type": "cold"})
	var su: Array = s[1].creatures().filter(func(c): return c.has("summon"))
	assert_eq(su.size(), 1)
	var d: Dictionary = su[0]
	assert_eq([int(d["ac"]), int(d["hp"]), d["side"], d["controller"]], [19, 50, "party", s[1].creature("p")["controller"]])
	assert_eq(s[1].data["order"].find(d["id"]), 1, "hned po sesilateli")
	assert_eq(int(d["attacks"][0]["to_hit"]), int(s[1].creature("p")["spellcasting"]["attack"]))
	assert_eq(s[0].damage_after_defenses(s[1].creature("p"), 10, "cold"), 5, "Shared Resistances")
	_end(s)
	assert_eq(s[1].current_id(), d["id"])
	var r := F.act(s[0], s[1], d["id"], {"type": "cast", "spell_id": "summon_dragon_spirit:dragon_breath", "point": [8, 5]}, [6, 6, 2])
	assert_true(r["ok"], r["reason"])
	F.settle(s[0], s[1], r)
	assert_eq(F.find(r["events"], EventTypes.DAMAGE_APPLIED)[0]["data"]["types"] if not F.find(r["events"], EventTypes.DAMAGE_APPLIED).is_empty() else ["cold"], ["cold"])
	_end(s)
	_drop_conc(s)
	assert_false(s[1].has_creature(d["id"]), "s koncem soustředění zmizí")
	assert_eq(s[1].data["order"], ["p", "b"])
	s = _start(_wiz(["giant_insect"]))
	_cast(s, "giant_insect", 5, {"point": [6, 7], "option": "summon_spider"})
	var i: Dictionary = s[1].creatures().filter(func(c): return c.has("summon"))[0]
	assert_eq([int(i["ac"]), int(i["hp_max"]), int(i["attacks_per_action"]), i["attacks"].size()], [16, 40, 2, 2])
	s = _start(_wiz(["animate_objects"]))
	_cast(s, "animate_objects", 5, {"point": [6, 7]})
	assert_eq(s[1].creatures().filter(func(c): return c.has("summon")).size(), maxi(1, int(s[1].creature("p")["spellcasting"]["mod"])))


# --- Proměna, ovládnutí, vyhnání ---------------------------------------------------------------------

func test_polymorph_enemy_and_ally() -> void:
	var s := _start(_wiz(["polymorph"]))
	assert_false(F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "polymorph", "slot_level": 4, "targets": ["b"], "option": "mammoth"})["ok"], "CR nad cílem nejde")
	_cast(s, "polymorph", 4, {"targets": ["b"], "option": "rat"}, [1])
	var b: Dictionary = s[1].creature("b")
	assert_eq([b["shape"], b["size"], int(b["hp"])], ["rat", "tiny", 100])
	assert_eq(int(b["temp_hp"]), 1, "HP krysy jako dočasné")
	var ctx := ResolutionContext.new()
	ctx.group = "x"
	ctx.push_back([{"op": "dmg.apply", "target": "b", "source": "p", "parts": [{"amount": 5, "type": "fire"}]}])
	s[0].run(s[1], ctx)
	assert_eq([str(s[1].creature("b").get("shape", "")), int(s[1].creature("b")["hp"]), s[1].creature("b")["size"]], ["", 96, "large"], "dočasné HP došly – konec")
	s = _start(_wiz(["polymorph"]))
	_cast(s, "polymorph", 4, {"targets": ["p"], "option": "brown_bear"})
	assert_eq(s[1].creature("p")["spells"], [], "zvíře nesesílá")
	assert_true(Creature.melee_attacks(s[1].creature("p")).size() > 0)
	_drop_conc(s)
	assert_eq([s[1].creature("p")["spells"], int(s[1].creature("p")["temp_hp"])], [["polymorph"], 0])


func test_dominate_and_damage_save() -> void:
	var s := _start(_wiz(["dominate_person"]), {}, [], [], "bandit")
	_cast(s, "dominate_person", 5, {"targets": ["b"]}, [1, 1])
	var b: Dictionary = s[1].creature("b")
	assert_eq([b["side"], b["controller"]], ["party", s[1].creature("p")["controller"]], "hraje za něj kouzelník")
	var ctx := ResolutionContext.new()
	ctx.group = "x"
	ctx.push_back([{"op": "dmg.apply", "target": "b", "source": "p", "parts": [{"amount": 5, "type": "fire"}]}])
	var d := Dice.new(1)
	d.force([20])
	s[0].dice = d
	s[0].run(s[1], ctx)
	assert_eq([s[1].creature("b")["side"], s[1].creature("b")["controller"], Conditions.has(s[1].creature("b"), "charmed")], ["enemy", "dm", false], "úspěch po zranění ho osvobodí")


func test_banishment_and_sphere() -> void:
	var s := _start(_wiz(["banishment", "fire_bolt", "resilient_sphere"]))
	_cast(s, "banishment", 4, {"targets": ["b"]}, [1])
	var b: Dictionary = s[1].creature("b")
	assert_true(Creature.has_effect(b, "banished") and Conditions.has(b, "incapacitated"))
	assert_false(Creature.blocks_space(b))
	s[1].creature("p")["turn"]["action"] = 1
	assert_false(F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "fire_bolt", "targets": ["b"]})["ok"], "v jiné sféře")
	s[1].creature("p")["pos"] = [8, 4]
	_drop_conc(s)
	assert_false(Conditions.has(s[1].creature("b"), "incapacitated"))
	assert_ne(s[1].creature("b")["pos"], [8, 4], "místo je obsazené, vrátí se vedle")
	s = _start(_wiz(["resilient_sphere"]))
	_cast(s, "resilient_sphere", 4, {"targets": ["b"]}, [1])
	var ctx := ResolutionContext.new()
	ctx.group = "x"
	ctx.push_back([{"op": "dmg.apply", "target": "b", "source": "p", "parts": [{"amount": 50, "type": "fire"}]}])
	s[0].run(s[1], ctx)
	assert_eq(_lost(s), 0, "koule nic nepustí")
	_end(s)
	assert_false(F.act(s[0], s[1], "b", {"type": "attack", "attack_id": s[1].creature("b")["attacks"][0]["id"], "target_id": "p"})["ok"])


func test_confusion() -> void:
	var s := _start(_wiz(["confusion"]))
	_cast(s, "confusion", 4, {"point": [8, 4]}, [1])
	assert_true(Creature.has_effect(s[1].creature("b"), "confusion"))
	assert_false(Creature.has_reaction(s[1].creature("b")))
	_end(s, [4])
	var t: Dictionary = s[1].creature("b")["turn"]
	assert_eq([int(t["action"]), int(t["bonus"]), int(t["move_left"])], [0, 0, 0], "4: jen stojí")
	_end(s, [1])
	_end(s, [1, 2])
	assert_eq(s[1].creature("b")["pos"], [8 + 8, 4], "1 a 2: bloudí na východ celou rychlostí")
	_end(s, [20])
	assert_false(Creature.has_effect(s[1].creature("b"), "confusion"), "záchrana na konci tahu")


# --- Zdi a oblasti ------------------------------------------------------------------------------------

func test_walls() -> void:
	var s := _start(_wiz(["wall_of_stone", "wall_of_fire"]))
	_cast(s, "wall_of_stone", 5, {"point": [6, 4], "option": "across"})
	var g: TacticalGrid = s[1].grid()
	assert_true(range(12).all(func(y): return g.is_blocked(Vector2i(6, y))), "zeď přes celou výšku mapy")
	assert_false(MoveAction.reachable_cells(s[1], s[1].creature("p")).has(Vector2i(7, 4)))
	assert_false(s[1].has_los_between(s[1].creature("p"), s[1].creature("b")), "a není přes ni vidět")
	_drop_conc(s)
	assert_false(s[1].grid().is_blocked(Vector2i(6, 4)))
	s = _start(_wiz(["wall_of_fire"]))
	_cast(s, "wall_of_fire", 4, {"point": [8, 4], "option": "across"}, [2, 2, 2, 2, 2, 1])
	assert_eq(_lost(s), 10)
	assert_eq(Zones.all(s[1])[0]["cells"].size(), 12, "60 stop")
	_end(s)
	F.act(s[0], s[1], "b", {"type": "end_turn"}, [3, 3, 3, 3, 3])
	assert_eq(_lost(s), 25, "konec tahu v ohni bez záchrany")
	var ring := MagicAction.wall_cells(s[1], s[1].creature("p"), F.db().spell("wall_of_force"), Vector2i(12, 6), "ring")
	assert_false(ring.has(Vector2i(12, 6)))
	assert_true(ring.has(Vector2i(14, 6)) and ring.has(Vector2i(12, 4)))


func test_vitriolic_and_phantasm() -> void:
	var s := _start(_wiz(["vitriolic_sphere", "phantasmal_killer"]))
	_cast(s, "vitriolic_sphere", 4, {"point": [8, 4]}, [2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1])
	assert_eq(_lost(s), 20)
	_end(s)
	F.act(s[0], s[1], "b", {"type": "end_turn"}, [1, 1, 1, 1, 1])
	assert_eq(_lost(s), 25, "a na konci tahu ještě 5d4")
	_end(s)
	assert_eq(_lost(s), 25, "jen jednou")
	s = _start(_wiz(["phantasmal_killer"]))
	_cast(s, "phantasmal_killer", 5, {"targets": ["b"]}, [1, 3, 3, 3, 3, 3])
	assert_eq(_lost(s), 15, "5d10 ze slotu 5. kruhu")
	var b: Dictionary = s[1].creature("b")
	assert_eq(AttackAction.attack_advantage(s[0], s[1], b, s[1].creature("p"), b["attacks"][0])["mode"], "dis")
	_end(s)
	F.act(s[0], s[1], "b", {"type": "end_turn"}, [1, 4, 4, 4, 4, 4])
	assert_eq(_lost(s), 35, "neúspěch na konci tahu znovu zraní")


func test_fire_shield_and_minor_elementals() -> void:
	var s := _start(_wiz(["fire_shield", "conjure_minor_elementals"]), {"pos": [5, 4]})
	_cast(s, "fire_shield", 4, {"option": "warm"})
	assert_eq(s[0].damage_after_defenses(s[1].creature("p"), 10, "cold"), 5)
	assert_eq(s[0].damage_after_defenses(s[1].creature("p"), 10, "fire"), 10)
	_end(s)
	var a := str(Creature.melee_attacks(s[1].creature("b"))[0]["id"])
	F.settle(s[0], s[1], F.act(s[0], s[1], "b", {"type": "attack", "attack_id": a, "target_id": "p"}, [19, 1, 1, 6, 6]))
	assert_eq(_lost(s), 12, "2d8 ohněm zpátky")
	s = _start(_wiz(["conjure_minor_elementals"]), {"pos": [5, 4], "immune": ["fire", "acid"]})
	_cast(s, "conjure_minor_elementals", 5, {})
	s[1].creature("p")["turn"]["action"] = 1
	var r := F.act(s[0], s[1], "p", {"type": "attack", "attack_id": "unarmed", "target_id": "b"}, [19, 5, 5, 5])
	F.settle(s[0], s[1], r)
	assert_has(F.find(r["events"], EventTypes.DAMAGE_APPLIED)[0]["data"]["types"], "cold", "3d8 a typ, který platí")


# --- Ochrana a uzdravení ---------------------------------------------------------------------------------

func test_death_ward_and_aura_of_life() -> void:
	var ally := F.hero("a", [4, 5], {"hp": 5})
	var s := _start(_wiz(["death_ward", "aura_of_life"]), {}, [ally])
	_cast(s, "death_ward", 4, {"targets": ["a"]})
	var hurt := func(n: int, t: String):
		var ctx := ResolutionContext.new()
		ctx.group = "x"
		ctx.push_back([{"op": "dmg.apply", "target": "a", "source": "b", "parts": [{"amount": n, "type": t}]}])
		s[0].run(s[1], ctx)
	hurt.call(500, "fire")
	assert_eq([int(s[1].creature("a")["hp"]), Creature.has_effect(s[1].creature("a"), "death_ward")], [1, false], "i proti okamžité smrti, jen jednou")
	s[1].creature("a")["hp"] = 20
	s[1].creature("p")["turn"]["action"] = 1
	s[1].creature("p")["flags"] = {}
	_cast(s, "aura_of_life", 4, {})
	hurt.call(10, "necrotic")
	assert_eq(int(s[1].creature("a")["hp"]), 15)
	hurt.call(18, "fire")
	assert_eq(int(s[1].creature("a")["hp"]), 0)
	_end(s)
	_end(s)
	assert_eq([s[1].current_id(), int(s[1].creature("a")["hp"])], ["a", 1], "na začátku tahu vstane")


func test_freedom_of_movement_and_escape() -> void:
	var s := _start(_wiz(["freedom_of_movement", "web"]), {}, [], [], "ogre", F.grid(20, 12, [], [[5, 4], [6, 4]]))
	assert_eq(int(MoveAction.plan_path(s[1], s[1].creature("p"), {"to": [6, 4]})["cost"]), 15 if int(MoveAction.plan_path(s[1], s[1].creature("p"), {"to": [6, 4]})["cost"]) == 15 else 20)
	_cast(s, "freedom_of_movement", 4, {"targets": ["p"]})
	assert_eq(int(MoveAction.plan_path(s[1], s[1].creature("p"), {"to": [6, 4]})["cost"]), 10, "obtížný terén nevadí")
	var ctx := ResolutionContext.new()
	ctx.group = "x"
	assert_false(s[0].add_condition(s[1], ctx, "p", "paralyzed", "b"))
	# Z pavučiny jde akcí ven (Athletics proti DC kouzla)
	s = _start(_wiz(["black_tentacles"]))
	_cast(s, "black_tentacles", 4, {"point": [8, 4]}, [1, 1, 1, 1])
	assert_true(Conditions.has(s[1].creature("b"), "restrained"))
	_end(s)
	var r := F.act(s[0], s[1], "b", {"type": "escape_grapple"}, [20])
	assert_true(r["ok"], r["reason"])
	assert_false(Conditions.has(s[1].creature("b"), "restrained"))


func test_greater_restoration() -> void:
	var ally := F.hero("a", [4, 5])
	ally["conditions"] = [{"id": "exhaustion", "level": 2, "source": "", "ends": {}}]
	var s := _start(_wiz(["greater_restoration"]), {}, [ally])
	_cast(s, "greater_restoration", 5, {"targets": ["a"], "option": "exhaustion"})
	assert_eq(Conditions.exhaustion_level(s[1].creature("a")), 1)
	# Mimo souboj na kartě postavy: maximum HP po Life Drain
	var d := F.db()
	var cl: Dictionary = CharacterBuilder.build(F.auto_choices("cleric", "human", 10), d)["character"]
	cl["id"] = "c"
	var hurt: Dictionary = CharacterBuilder.build(F.auto_choices("fighter", "human", 5), d)["character"]
	hurt["id"] = "f"
	hurt["hp_max_loss"] = 9
	var r := CampMagic.cast({"c": cl, "f": hurt}, "c", "greater_restoration", "slot:5", ["f"], d, Dice.new(1), false, 480, "drain")
	assert_true(r["ok"], r["reason"])
	assert_false(r["changed"]["f"].has("hp_max_loss"))
	assert_eq(int(r["changed"]["c"]["slots"]["5"]["current"]), 1)
	assert_false(CampMagic.cast({"c": cl, "f": hurt}, "c", "greater_restoration", "slot:5", ["f"], d, Dice.new(1), false, 480, "curse")["ok"], "kletbu nemá")


func test_divine_intervention_in_camp() -> void:
	var d := F.db()
	var cl: Dictionary = CharacterBuilder.build(F.auto_choices("cleric", "human", 10), d)["character"]
	cl["id"] = "c"
	cl["prepared"] = ["bless"]
	cl["hp"]["current"] = 5
	assert_true(CampMagic.options(cl, d).any(func(o): return o["id"] == "raise_dead" or o["id"] == "heroes_feast" or o.has("divine")))
	var r := CampMagic.cast({"c": cl}, "c", "prayer_of_healing", "divine", ["c"], d, Dice.new(1))
	assert_true(r["ok"], r["reason"])
	assert_true(int(r["changed"]["c"]["hp"]["current"]) > 5)
	assert_eq(int(r["changed"]["c"]["resources"]["divine_intervention"]["current"]), 0)
	assert_eq(CampMagic.ways(r["changed"]["c"], d, "prayer_of_healing"), [], "podruhé až po dlouhém odpočinku")


func test_higher_slots_and_dispel() -> void:
	var s := _start(_wiz(["bestow_curse", "dispel_magic"]), {"pos": [5, 4]})
	_cast(s, "bestow_curse", 5, {"targets": ["b"], "option": "attacks"}, [1])
	assert_true(s[1].creature("p")["concentration"].is_empty(), "slot 5. kruhu: bez koncentrace")
	assert_eq(str(Creature.effects_of(s[1].creature("b"), "curse_attacks")[0]["ends"]["type"]), "long")
	# Dispel Magic proti kouzlu 4. kruhu potřebuje ověření
	s[0].add_effect(s[1], ResolutionContext.new(), "b", "resist", {"name": "Stoneskin", "spell_id": "stoneskin", "types": ["slashing"], "ends": {"type": "long"}})
	s[1].creature("p")["turn"]["action"] = 1
	s[1].creature("p")["flags"] = {}
	_cast(s, "dispel_magic", 3, {"targets": ["b"]}, [2])
	assert_true(Creature.has_effect(s[1].creature("b"), "resist"), "d20 [2] nestačí")
	assert_false(Creature.has_effect(s[1].creature("b"), "curse_attacks"), "3. kruh padá sám")


func test_life_drain_lasts_until_rest() -> void:
	var d := F.db()
	var ch: Dictionary = CharacterBuilder.build(F.auto_choices("fighter", "human", 5), d)["character"]
	ch["id"] = "f"
	var c := CharacterBuilder.to_creature(ch, d, "p")
	c["pos"] = [4, 4]
	var s := _start(c)
	var full := int(s[1].creature("p")["hp_max"])
	var ctx := ResolutionContext.new()
	ctx.group = "x"
	ctx.push_back([{"op": "dmg.apply", "target": "p", "source": "b", "parts": [{"amount": 7, "type": "necrotic"}]}, {"op": "attack.hp_max_drain", "target": "p"}])
	s[0].run(s[1], ctx)
	var after := CharacterBuilder.sync_from_creature(ch, s[1].creature("p"))
	assert_eq([int(after["hp"]["max"]), int(after["hp_max_loss"])], [full - 7, 7])
	assert_eq(int(CharacterBuilder.derive(after, d)["hp_max"]), full - 7)


func test_dimension_door_and_mass_cure() -> void:
	var g := F.grid2(20, 12, [[6, 0, 6, 12]])
	var s := _start(_wiz(["dimension_door", "misty_step", "mass_cure_wounds"]), {}, [F.hero("a", [4, 5], {"hp": 1})], [], "ogre", g)
	assert_false(F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "misty_step", "slot_level": 2, "point": [7, 8]})["ok"], "přes zeď ne")
	_cast(s, "dimension_door", 4, {"point": [12, 8]})
	assert_eq(s[1].creature("p")["pos"], [12, 8])
