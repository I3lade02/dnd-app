# test_riding.gd – jízda: nasednutí a sesednutí, oř hraje v jezdcově tahu, společný prostor, pády, smrt oře i jezdce.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _setup(extra: Array = [], order: Array = ["a", "h", "g"]) -> Array:
	var eng := F.engine()
	var a := F.hero("a", [4, 4], {"hp": 40, "hp_max": 40, "speed": 30})
	var h := F.monster("warhorse", "h", [5, 4])
	h["side"] = "party"
	h["controller"] = a["controller"]
	h["hp"] = 60
	h["hp_max"] = 60
	var g := F.monster("goblin_warrior", "g", [14, 4])
	return [eng, F.start(eng, [a, h, g] + extra, F.grid(24, 12), order)]


func _mount(s: Array) -> Dictionary:
	return F.act(s[0], s[1], "a", {"type": "mount", "mount_id": "h"})


func test_mount_and_ride() -> void:
	var s := _setup()
	assert_false(F.act(s[0], s[1], "h", {"type": "move", "to": [8, 4]})["ok"], "bez jezdce oř mimo svůj tah nehraje")
	var r := _mount(s)
	assert_true(r["ok"], str(r["reason"]))
	var a: Dictionary = s[1].creature("a")
	assert_eq([a["mount"], s[1].creature("h")["rider"], a["pos"], int(a["turn"]["move_left"])], ["h", "a", [5, 4], 15])
	assert_eq(Creature.footprint(a).size(), 4, "jezdec je v celém prostoru oře")
	assert_eq(s[1].creature_at(Vector2i(5, 4)), "h", "prostor zabírá oř")
	assert_false(F.act(s[0], s[1], "a", {"type": "move", "to": [3, 4]})["ok"], "jezdec sám nechodí")
	r = F.act(s[0], s[1], "h", {"type": "move", "to": [12, 4]})
	assert_true(r["ok"], str(r["reason"]))
	assert_eq([s[1].creature("h")["pos"], s[1].creature("a")["pos"]], [[12, 4], [12, 4]], "jede s ním")
	assert_false(F.act(s[0], s[1], "h", {"type": "attack", "attack_id": "hooves", "target_id": "g"})["ok"], "ovládaný oř neútočí")
	assert_true(F.act(s[0], s[1], "h", {"type": "dash"})["ok"])
	assert_true(F.act(s[0], s[1], "a", {"type": "attack", "attack_id": s[1].creature("a")["attacks"][0]["id"], "target_id": "g"}, [15, 5])["ok"], "jezdec dosáhne z prostoru oře")


func test_turn_order_with_a_mount() -> void:
	var s := _setup()
	_mount(s)
	F.act(s[0], s[1], "h", {"type": "move", "to": [8, 4]})
	var r := F.act(s[0], s[1], "a", {"type": "end_turn"})
	assert_eq(s[1].current_id(), "g", "oř svůj tah nemá, hrál s jezdcem")
	F.settle(s[0], s[1], r)
	F.act(s[0], s[1], "g", {"type": "end_turn"})
	assert_eq(s[1].current_id(), "a")
	assert_eq(int(s[1].creature("h")["turn"]["move_left"]), 60, "s jezdcem dostane nový tah i oř")
	# Sesednutí: oř už v tomhle kole hrál, takže další tah nedostane
	r = F.act(s[0], s[1], "a", {"type": "dismount", "to": [7, 4]})
	assert_true(r["ok"], str(r["reason"]))
	assert_eq([s[1].creature("a")["pos"], s[1].creature("a").has("mount"), s[1].creature("h").has("rider")], [[7, 4], false, false])
	F.act(s[0], s[1], "a", {"type": "end_turn"})
	assert_eq(s[1].current_id(), "g")
	F.act(s[0], s[1], "g", {"type": "end_turn"})
	F.act(s[0], s[1], "a", {"type": "end_turn"})
	assert_eq(s[1].current_id(), "h", "v dalším kole hraje zase sám")


func test_remount_gives_no_second_turn() -> void:
	var s := _setup()
	s[1].creature("a")["turn"]["move_left"] = 60
	_mount(s)
	F.act(s[0], s[1], "h", {"type": "move", "to": [12, 6]})
	assert_true(F.act(s[0], s[1], "a", {"type": "dismount"})["ok"])
	assert_true(_mount(s)["ok"])
	assert_true(int(s[1].creature("h")["turn"]["move_left"]) < 60, "pohyb oře se přesednutím neobnoví")


func test_who_can_be_a_mount() -> void:
	var s := _setup([F.hero("b", [3, 4])], ["a", "b", "h", "g"])
	assert_false(F.act(s[0], s[1], "a", {"type": "mount", "mount_id": "b"})["ok"], "stejně velký")
	assert_false(F.act(s[0], s[1], "a", {"type": "mount", "mount_id": "g"})["ok"], "nepřítel")
	_mount(s)
	F.act(s[0], s[1], "a", {"type": "end_turn"})
	assert_false(F.act(s[0], s[1], "b", {"type": "mount", "mount_id": "h"})["ok"], "obsazeno")
	s = _setup()
	s[1].creature("a")["turn"]["move_left"] = 10
	assert_false(_mount(s)["ok"], "nasednutí stojí půlku rychlosti")


func test_falls() -> void:
	# Oř upadne, jezdec neudrží záchranu
	var s := _setup()
	_mount(s)
	var ctx := ResolutionContext.new()
	s[0].dice = Dice.new(1)
	s[0].dice.force([1])
	ctx.push_back([{"op": "cond.add", "target": "h", "condition": "prone", "source": "g"}])
	s[0].run(s[1], ctx)
	var a: Dictionary = s[1].creature("a")
	assert_false(a.has("mount"))
	assert_true(Conditions.has(a, "prone"))
	assert_eq(s[1].gap_ft(a, s[1].creature("h")), 5, "dopadne vedle")
	# Jezdce srazí, záchranou se udrží
	s = _setup()
	_mount(s)
	s[0].dice.force([20])
	ctx = ResolutionContext.new()
	ctx.push_back([{"op": "cond.add", "target": "a", "condition": "prone", "source": "g"}])
	s[0].run(s[1], ctx)
	assert_true(s[1].creature("a").has("mount"))
	assert_false(Conditions.has(s[1].creature("a"), "prone"))


func test_death_of_mount_and_rider() -> void:
	var s := _setup()
	_mount(s)
	s[0].dice.force([20])
	var ctx := ResolutionContext.new()
	ctx.push_back([{"op": "dmg.apply", "target": "h", "source": "g", "parts": [{"amount": 500, "type": "force"}], "crit": false}])
	s[0].run(s[1], ctx)
	var a: Dictionary = s[1].creature("a")
	assert_true(Creature.is_dead(s[1].creature("h")))
	assert_false(a.has("mount") or Conditions.has(a, "prone"), "úspěšná záchrana: dopadne na nohy")
	s = _setup()
	_mount(s)
	ctx = ResolutionContext.new()
	ctx.push_back([{"op": "dmg.apply", "target": "a", "source": "g", "parts": [{"amount": 45, "type": "force"}], "crit": false}])
	s[0].run(s[1], ctx)
	a = s[1].creature("a")
	assert_true(Creature.is_down(a) and not a.has("mount"), "v bezvědomí se v sedle neudrží")
	assert_false(s[1].creature("h").has("rider"))
	assert_ne(a["pos"], s[1].creature("h")["pos"])


func test_dm_kills_the_mount() -> void:
	var s := _setup()
	_mount(s)
	var ctx: ResolutionContext = s[0].manual("g1")
	s[0].die(s[1], ctx, "h", "dm")
	assert_false(s[1].creature("a").has("mount"), "ruční zásah nenechá jezdce viset na mrtvém oři")


func test_area_hits_both_and_push_unhorses() -> void:
	var s := _setup()
	_mount(s)
	var cells := {}
	cells[Vector2i(6, 5)] = true
	var hit: Array = MagicAction.creatures_in_cells(s[1], cells.keys(), "")
	assert_true(hit.has("a") and hit.has("h"))
	s[0].dice.force([20, 20])
	var ctx := ResolutionContext.new()
	ctx.push_back([{"op": "move.forced", "cid": "a", "from": "g", "cells": 2, "reason": "push"}])
	s[0].run(s[1], ctx)
	assert_false(s[1].creature("a").has("mount"), "odstrčený jezdec sletí")
	assert_eq(s[1].creature("h")["pos"], [5, 4])


func test_replay_keeps_the_ride() -> void:
	var s := _setup()
	var before: CombatState = s[1].duplicate_state()
	var evs: Array = []
	evs.append_array(_mount(s)["events"])
	evs.append_array(F.act(s[0], s[1], "h", {"type": "move", "to": [9, 5]})["events"])
	evs.append_array(F.act(s[0], s[1], "a", {"type": "dismount"})["events"])
	for e in evs:
		EventApplier.apply(before, e)
	assert_eq(JSON.stringify(before.data, "", true), JSON.stringify(s[1].data, "", true))


func test_player_leads_a_borrowed_horse() -> void:
	var s := _setup()
	s[1].creature("h")["controller"] = "dm"
	s[1].creature("a")["controller"] = "u1"
	var me := {"user_id": "u1", "is_dm": false}
	assert_false(s[0].validate(s[1], me, "h", {"type": "dash"})["ok"], "cizí kůň")
	assert_true(F.act(s[0], s[1], "a", {"type": "mount", "mount_id": "h"}, [], me)["ok"])
	assert_true(s[0].validate(s[1], me, "h", {"type": "move", "to": [9, 4]})["ok"], "v sedle ho vede")
	assert_false(s[0].validate(s[1], {"user_id": "u2", "is_dm": false}, "h", {"type": "dash"})["ok"])
	var view := Visibility.filter_combat(s[1].data, {}, "u1", false)
	assert_true(view["creatures"]["h"]["turn"].has("move_left"), "jezdec vidí, kolik pohybu oři zbývá")
	assert_false(Visibility.filter_combat(s[1].data, {}, "u2", false)["creatures"]["h"]["turn"].has("move_left"))


func test_steed_uses_its_bonus_from_the_saddle() -> void:
	var ch: Dictionary = CharacterBuilder.build(F.auto_choices("paladin", "human", 5), F.db())["character"]
	ch["id"] = "x"
	var st0 := Companions.make(ch, {"id": "k1", "kind": "steed", "monster_id": Companions.STEED, "name": "Blesk", "form": "fey"}, F.db())
	st0["pos"] = [3, 5]
	var s := _setup([st0], ["a", st0["id"], "h", "g"])
	assert_true(F.act(s[0], s[1], "a", {"type": "mount", "mount_id": st0["id"]})["ok"])
	var r := F.act(s[0], s[1], st0["id"], {"type": "cast", "spell_id": "otherworldly_steed:fey_step", "slot_level": 0, "point": [15, 8]})
	assert_true(r["ok"], str(r["reason"]))
	assert_eq([s[1].creature("a")["pos"], s[1].creature("a").has("mount")], [[15, 8], true], "Fey Step bere jezdce s sebou")
	assert_eq([int(s[1].creature(st0["id"])["turn"]["bonus"]), int(s[1].creature(st0["id"])["turn"]["reaction"])], [0, 1], "stojí bonusovou akci oře")
