# test_zones.gd – oblasti kouzel na mapě: mlha a magická tma stíní výhled, obtížný terén, účinek při vstupu, na začátku
# a konci tahu (jednou za tah), zranění za pohyb, konec s koncentrací, přesun, ticho, pohled hráče.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _caster(spells: Array, cls: String = "sorcerer", pos: Array = [1, 1]) -> Dictionary:
	var c := F.pc(cls, "w", pos, 5)
	for s in spells:
		if not c["spells"].has(s):
			c["spells"].append(s)
	return c


func _cast(eng: RulesEngine, st: CombatState, sid: String, lvl: int, point: Array, forced: Array = [], over: Dictionary = {}) -> Dictionary:
	return F.act(eng, st, "w", {"type": "cast", "spell_id": sid, "slot_level": lvl, "point": point}.merged(over, true), forced)


func _foe(pos: Array, cid: String = "b") -> Dictionary:
	var f := F.monster("bandit", cid, pos)
	f.merge({"hp": 100, "hp_max": 100}, true)
	return f


func _end(eng: RulesEngine, st: CombatState) -> Array:
	return F.settle(eng, st, F.act(eng, st, st.current_id(), {"type": "end_turn"}))


func test_fog_cloud_blocks_sight() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_caster(["fog_cloud"]), F.hero("a", [2, 10]), _foe([18, 10])], F.grid(24, 20))
	assert_true(st.can_see(st.creature("a"), st.creature("b")))
	var r := _cast(eng, st, "fog_cloud", 1, [10, 10])
	assert_true(r["ok"], r["reason"])
	assert_eq(st.data["zones"].size(), 1)
	assert_false(st.can_see(st.creature("a"), st.creature("b")), "skrz mlhu ne")
	var n1: int = st.data["zones"].values()[0]["cells"].size()
	eng.end_concentration(st, ResolutionContext.new(), "w", "test")
	assert_eq(st.data["zones"].size(), 0, "mlha zmizí s koncentrací")
	assert_true(st.can_see(st.creature("a"), st.creature("b")))
	_end(eng, st)
	_end(eng, st)
	_end(eng, st)
	_cast(eng, st, "fog_cloud", 2, [10, 10])
	assert_true(st.data["zones"].values()[0]["cells"].size() > n1 * 2, "vyšší slot = větší mlha")


func test_darkness_and_devils_sight() -> void:
	var eng := F.engine()
	var gob := F.monster("goblin_warrior", "g", [10, 10])
	var war := F.hero("d", [5, 10], {"features": ["devils_sight"], "darkvision": 120})
	var st := F.start(eng, [_caster(["darkness"], "sorcerer", [5, 5]), war, F.hero("a", [5, 12], {"darkvision": 60}), gob], F.grid(20, 20))
	assert_true(_cast(eng, st, "darkness", 2, [10, 10])["ok"])
	assert_false(st.can_see(st.creature("a"), st.creature("g")), "darkvision nestačí")
	assert_true(st.can_see(st.creature("d"), st.creature("g")), "Devil's Sight ano")
	assert_false(st.can_see(st.creature("g"), st.creature("d")), "zevnitř ven taky ne")


func test_web_on_enter_and_difficult() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_caster(["web"]), _foe([2, 8])], F.grid(24, 20))
	assert_true(_cast(eng, st, "web", 2, [8, 8])["ok"])
	assert_true(st.grid().is_difficult(Vector2i(8, 8)), "pavučina je obtížný terén")
	assert_false(st.grid().is_difficult(Vector2i(2, 8)))
	_end(eng, st)
	var zc := Zones.cell_set(st.data["zones"].values()[0])
	var x0 := 99
	for c in zc:
		x0 = mini(x0, c.x)
	st.creature("b")["pos"] = [x0 - 2, 10]
	var r := F.act(eng, st, "b", {"type": "move", "to": [x0 + 1, 10]}, [1])
	assert_true(r["ok"], r["reason"])
	assert_true(Conditions.has(st.creature("b"), "restrained"), "neúspěšná záchrana při vstupu")
	assert_eq(st.creature("b")["pos"][0], x0, "zastavil se na kraji a dál nedošel")
	eng.end_concentration(st, ResolutionContext.new(), "w", "test")
	assert_false(Conditions.has(st.creature("b"), "restrained"))
	assert_false(st.grid().is_difficult(Vector2i(8, 8)), "terén se vrátí")


func test_web_success_continues_and_start_of_turn() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_caster(["web"]), _foe([5, 8])], F.grid(24, 20))
	_cast(eng, st, "web", 2, [8, 8])
	_end(eng, st)
	var x0 := 99
	for c in Zones.cell_set(st.data["zones"].values()[0]):
		x0 = mini(x0, c.x)
	st.creature("b")["pos"] = [x0 - 2, 8]
	var r := F.act(eng, st, "b", {"type": "move", "to": [x0 + 1, 8]}, [20])
	assert_true(r["ok"], r["reason"])
	assert_eq(st.creature("b")["pos"], [x0 + 1, 8], "po úspěchu jde dál")
	assert_eq(F.find(r["events"], "save_resolved").size(), 1, "jedna záchrana, ne na každém políčku")
	_end(eng, st)
	var evs := _end(eng, st)
	assert_eq(F.find(evs, "save_resolved").size(), 1, "začátek tahu v pavučině")


func test_spike_growth_damage_per_step() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_caster(["spike_growth"], "druid"), _foe([3, 10])], F.grid(24, 20))
	assert_true(_cast(eng, st, "spike_growth", 2, [8, 10])["ok"])
	_end(eng, st)
	var from := Creature.pos(st.creature("b"))
	var r := F.act(eng, st, "b", {"type": "move", "to": [from.x + 3, 10]}, [1, 1, 1, 1, 1, 1])
	assert_true(r["ok"], r["reason"])
	var zc := Zones.cell_set(st.data["zones"].values()[0])
	var inside := 0
	for ev in F.find(r["events"], "moved"):
		for p in ev["data"]["path"]:   # cesta se trnům vyhne, kde to jde
			inside += int(zc.has(TacticalGrid.v2i(p)))
	assert_true(inside > 0)
	assert_eq(100 - int(st.creature("b")["hp"]), inside * 2, "2d4 za každé políčko (samé jedničky)")


func test_moonbeam_once_per_turn_and_moves() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_caster(["moonbeam"], "druid"), _foe([8, 8]), _foe([14, 8], "b2")], F.grid(24, 20))
	assert_true(_cast(eng, st, "moonbeam", 2, [8, 8], [5, 5, 1])["ok"])
	assert_eq(100 - int(st.creature("b")["hp"]), 10, "při seslání")
	_end(eng, st)
	var hp := int(st.creature("b")["hp"])
	_end(eng, st)
	assert_true(int(st.creature("b")["hp"]) < hp, "konec tahu v paprsku")
	_end(eng, st)
	var r := _cast(eng, st, "moonbeam", 2, [14, 8], [5, 5, 1], {"repeat": true})
	assert_true(r["ok"], r["reason"])
	assert_eq(st.data["zones"].size(), 1, "paprsek se přesunul")
	assert_eq(100 - int(st.creature("b2")["hp"]), 10)
	assert_eq(int(st.creature("w")["slots"]["2"]["current"]), 2, "přesun nestojí slot")


func test_stinking_cloud_and_silence() -> void:
	var eng := F.engine()
	var st := F.start(eng, [_caster(["stinking_cloud", "silence"]), _foe([8, 8])], F.grid(24, 20))
	_cast(eng, st, "stinking_cloud", 3, [8, 8])
	assert_false(Conditions.has(st.creature("b"), "poisoned"), "až na začátku tahu")
	var d := Dice.new(1)
	d.force([1])
	var r := eng.resolve(st, "w", {"type": "end_turn"}, d)
	F.settle(eng, st, {"events": r["events"], "pending": r["pending"]})
	assert_true(Conditions.has(st.creature("b"), "poisoned") and Conditions.has(st.creature("b"), "incapacitated"))
	_end(eng, st)
	assert_false(Conditions.has(st.creature("b"), "poisoned"), "do konce tohoto tahu")
	_cast(eng, st, "silence", 2, [1, 1])
	_end(eng, st)
	_end(eng, st)
	var v := eng.validate(st, F.dm(), "w", {"type": "cast", "spell_id": "stinking_cloud", "slot_level": 3, "point": [8, 8]})
	assert_false(v["ok"], "v tichu nejde kouzlit slovy")


func test_player_view_of_zone() -> void:
	var eng := F.engine()
	var hero := F.hero("a", [2, 5])
	hero["controller"] = "u1"
	var st := F.start(eng, [_caster(["fog_cloud"], "sorcerer", [2, 2]), hero, _foe([10, 5])], F.grid(20, 12))
	st.data["map_id"] = "m1"
	var m := MapData.blank("m1", "x", 20, 12)
	var s := {"maps": {"m1": m}, "fog": {}, "settings": {}, "characters": {}, "explore": {}}
	var view := Visibility.filter_combat(st.data, Visibility.player_sight(s, "m1", "u1", st.data), "u1", false)
	assert_true(view["creatures"].has("b"))
	_cast(eng, st, "fog_cloud", 1, [10, 5])
	view = Visibility.filter_combat(st.data, Visibility.player_sight(s, "m1", "u1", st.data), "u1", false)
	assert_false(view["creatures"].has("b"), "nepřítel v mlze zmizí")
	assert_eq(st.data["zones"].size(), 1)


func test_sight_filter_matches_and_is_fast() -> void:
	# Ořez na obdélník oblasti nesmí změnit výsledek; velká mapa bez zdí se šesti tokeny.
	var g := TacticalGrid.from_data(F.grid(60, 60))
	var cells := g.area_cells("sphere", 40, Vector2i(30, 30), Vector2i(30, 30), false)
	var z := {"obscure": "heavy", "cells": cells.map(func(c): return [c.x, c.y])}
	var viewers := [[Vector2i(3, 3), 1], [Vector2i(20, 30), 1], [Vector2i(45, 27), 1], [Vector2i(48, 41), 1], [Vector2i(22, 55), 1], [Vector2i(30, 30), 1]]
	Vision.visible_mask(g, viewers)
	var t0 := Time.get_ticks_usec()
	Vision.visible_mask(g, viewers, PackedByteArray(), [z])
	var dt := (Time.get_ticks_usec() - t0) / 1000.0
	print("    mlha %d políček, mapa 60×60, 6 tokenů: %.1f ms" % [cells.size(), dt])
	assert_true(dt < 400.0, "%.1f ms" % dt)
	var obs := Zones.obscured_cells([z], false)
	for v in viewers:
		var m := Zones.filter_mask(Vision.visible_from(g, v[0], 1), 60, [z], v[0], 1, false, 0)
		var bad := 0
		for i in range(0, 3600, 7):
			var c := Vector2i(i % 60, i / 60)
			if c != v[0] and (m[i] == 0) != Zones.blocks_sight(obs, TacticalGrid.center(v[0]), TacticalGrid.center(c)):
				bad += 1
		assert_eq(bad, 0, str(v))
