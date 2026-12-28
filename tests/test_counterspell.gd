# test_counterspell.gd – Counterspell jako reakce: výzva protivníkům, záchrana CON, ztracená akce bez slotu, kdy se neptat.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _pc(cid: String, pos: Array, side: String, spells: Array) -> Dictionary:
	var c := F.pc("wizard", cid, pos, 5)
	c["side"] = side
	c["controller"] = "u_" + cid
	c["hp"] = 60
	c["hp_max"] = 60
	c["spells"] = c["spells"].filter(func(s): return s != "counterspell" and s != "shield") + spells
	return c


func _fight(extra: Array = [], wpos: Array = [7, 5]) -> Array:
	var eng := F.engine()
	var all: Array = [_pc("m", [2, 5], "enemy", ["fireball", "fire_bolt"]), _pc("w", wpos, "party", ["counterspell"])] + extra
	return [eng, F.start(eng, all, F.grid(30, 12), ["m", "w"] + extra.map(func(c): return c["id"]))]


func _fireball(s: Array, forced: Array = [], more: Dictionary = {}) -> Dictionary:
	return F.act(s[0], s[1], "m", {"type": "cast", "spell_id": "fireball", "slot_level": 3, "point": [8, 5]}.merged(more), forced)


func _slot3(s: Array, cid: String) -> int:
	return int(s[1].creature(cid)["slots"]["3"]["current"])


func test_failed_save_breaks_the_spell() -> void:
	var s := _fight()
	var before := _slot3(s, "w")
	var mine := _slot3(s, "m")
	var r := _fireball(s)
	assert_true(r["ok"], str(r.get("reason", "")))
	assert_true(r["pending"] != null, "výzva")
	assert_eq([r["pending"].prompt["kind"], r["pending"].prompt["to"]], ["counterspell", "u_w"])
	r = F.answer(s[0], s[1], r["pending"], {"choice": "counterspell"}, [1])
	assert_true(r["pending"] == null)
	assert_eq(int(s[1].creature("w")["hp"]), 60, "Fireball se nekonal")
	assert_eq(_slot3(s, "m"), mine, "přerušený sesilatel o slot nepřijde")
	assert_eq(int(s[1].creature("m")["turn"]["action"]), 0, "ale o akci ano")
	assert_eq(_slot3(s, "w"), before - 1)
	assert_eq(int(s[1].creature("w")["turn"]["reaction"]), 0)


func test_successful_save_lets_it_through() -> void:
	var s := _fight()
	var mine := _slot3(s, "m")
	var r := _fireball(s)
	r = F.answer(s[0], s[1], r["pending"], {"choice": "counterspell"}, [20])
	F.settle(s[0], s[1], r)
	assert_true(int(s[1].creature("w")["hp"]) < 60, "kouzlo prošlo")
	assert_eq(_slot3(s, "m"), mine - 1)


func test_declined() -> void:
	var s := _fight()
	var before := _slot3(s, "w")
	var r := _fireball(s)
	F.settle(s[0], s[1], F.answer(s[0], s[1], r["pending"], {"choice": "no"}))
	assert_true(int(s[1].creature("w")["hp"]) < 60)
	assert_eq(_slot3(s, "w"), before)


func test_when_not_to_ask() -> void:
	var s := _fight()
	var r := F.act(s[0], s[1], "m", {"type": "cast", "spell_id": "fire_bolt", "targets": ["w"]}, [2])
	assert_true(r["ok"] and r["pending"] == null, "cantrip")
	s = _fight([], [16, 5])
	assert_true(_fireball(s, [], {"point": [8, 5]})["pending"] == null, "dál než 60 stop")
	s = _fight()
	s[1].creature("w")["slots"]["3"]["current"] = 0
	assert_true(_fireball(s)["pending"] == null, "bez slotu 3. kruhu")
	s = _fight()
	s[1].creature("w")["turn"]["reaction"] = 0
	assert_true(_fireball(s)["pending"] == null, "bez reakce")
	s = _fight()
	s[1].creature("w")["side"] = "enemy"
	assert_true(_fireball(s)["pending"] == null, "spojenci se neruší")


func test_second_wizard_gets_a_chance() -> void:
	var s := _fight([_pc("v", [7, 7], "party", ["counterspell"])])
	var r := _fireball(s)
	r = F.answer(s[0], s[1], r["pending"], {"choice": "counterspell"}, [20])
	assert_true(r["pending"] != null and r["pending"].prompt["kind"] == "counterspell", "první neuspěl, ptá se druhého")
	assert_eq(r["pending"].prompt["to"], "u_v")
	r = F.answer(s[0], s[1], r["pending"], {"choice": "counterspell"}, [1])
	assert_eq(int(s[1].creature("v")["hp"]), 60)
	assert_eq(int(s[1].creature("w")["hp"]), 60)


func test_scroll_is_used_up() -> void:
	var s := _fight()
	s[1].creature("m")["spells"].append("scroll:fireball")
	s[1].creature("m")["resources"]["scroll:fireball"] = {"max": 1, "current": 1}
	var r := F.act(s[0], s[1], "m", {"type": "cast", "spell_id": "scroll:fireball", "slot_level": 3, "point": [8, 5]})
	assert_true(r["ok"], str(r.get("reason", "")))
	r = F.answer(s[0], s[1], r["pending"], {"choice": "counterspell"}, [1])
	assert_eq(int(s[1].creature("w")["hp"]), 60)
	assert_eq(int(s[1].creature("m")["resources"]["scroll:fireball"]["current"]), 0, "svitek shoří i tak")
