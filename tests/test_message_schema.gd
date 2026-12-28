# test_message_schema.gd – očista zpráv ze sítě: typy, meze, podvržené volby postavy, zprávy, na kterých se server zasekával,
# a krátký zátěžový běh serveru.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _core() -> ServerCore:
	var core := ServerCore.new(OS.get_user_data_dir().path_join("test_ms_%d" % Time.get_ticks_usec()), true, func(_c, _t): pass)
	core.log_enabled = false
	for pair in [[1, "dm"], [2, "hrac1"]]:
		core.connect_client(pair[0])
		core.handle(pair[0], {"t": Protocol.AUTH_DEV, "p": {"username": pair[1]}, "id": "q"})
		core.handle(pair[0], {"t": Protocol.CAMPAIGN_OPEN, "p": {"campaign_id": "demo", "last_seq": 0}, "id": "q"})
	return core


func test_types_and_limits() -> void:
	var p := MessageSchema.clean({"char_id": [1], "text": 5, "hp": 1.0e300, "qty": "7", "open": "ano", "cells": [[1, 2], "x", [3], [4.0, 5]],
		"to": [3, 4, 5], "char_ids": 999999999, "order": ["a", {}, "b"], "results": [3, "x", 4], "neco": {"a": [1.0]}})
	assert_not_has(p, "char_id")
	assert_eq(p["text"], "5")
	assert_eq(p["hp"], MessageSchema.MAX_INT)
	assert_eq(p["qty"], 7)
	assert_not_has(p, "open")
	assert_eq(p["cells"], [[1, 2], [4, 5]])
	assert_eq(p["to"], [3, 4])
	assert_eq(MessageSchema.clean({"to": "u1"})["to"], "u1")
	assert_not_has(p, "char_ids", "číslo místo seznamu – smyčka by běžela minuty")
	assert_eq(p["order"], ["a", "b"])
	assert_eq(p["results"], [3, 4])
	assert_true(p.has("neco"))
	var a: Dictionary = MessageSchema.clean({"action": {"type": "cast", "targets": 5, "point": [1, 2], "path": [[1, 1], 3], "_group": "x", "slot_level": 2.0, "cizi": 1}})["action"]
	assert_eq(a, {"type": "cast", "point": [1, 2], "path": [[1, 1]], "slot_level": 2})


func test_player_cannot_smuggle_items_or_xp() -> void:
	var core := _core()
	var ch := F.auto_choices("fighter", "human", 1)
	ch.merge({"inventory": [{"item": "plate", "qty": 1, "equipped": true}], "gold": 99999, "xp": 6500, "conditions": [], "approved": true, "abilities": {"str": 30}}, true)
	core.handle(2, {"t": Protocol.CHAR_CREATE, "p": {"choices": ch}, "id": "q"})
	var made: Dictionary = core.get_campaign("demo").state["characters"].values().back()
	assert_eq(made["class"], "fighter")
	assert_eq(int(made["xp"]), 0)
	assert_true(int(made["gold"]) < 1000)
	assert_false(made["inventory"].any(func(i): return i["item"] == "plate"))
	assert_true(int(made["abilities"]["str"]) <= 17)
	assert_false(bool(made["approved"]))


func test_number_instead_of_list_does_not_hang() -> void:
	var core := _core()
	var ch := F.auto_choices("wizard", "elf", 1)
	for k in ["prepared", "spellbook", "cantrips", "skills", "expertise", "weapon_masteries"]:
		var bad := ch.duplicate(true)
		bad[k] = 999999999
		var t0 := Time.get_ticks_msec()
		core.handle(2, {"t": Protocol.CHAR_CREATE, "p": {"choices": bad}, "id": "q"})
		assert_true(Time.get_ticks_msec() - t0 < 1000, k)


func test_broken_map_does_not_block_players() -> void:
	var core := _core()
	var m := MapData.blank("mx", "Rozbitá", 10, 8)
	m["grid"] = 5
	m["blank"] = "x"
	m["objects"] = [{"id": "o", "kind": "x", "cell": [1, 1], "hidden": []}, 7]
	core.handle(1, {"t": "dm.save_map", "p": {"map": m}, "id": "q"})
	core.handle(2, {"t": Protocol.CAMPAIGN_OPEN, "p": {"campaign_id": "demo", "last_seq": 0}, "id": "q"})
	assert_eq(core.view_for(core.get_campaign("demo"), str(core.user_of(2)["id"])).has("campaign"), true)


func test_short_server_fuzz() -> void:
	var fz: SceneTree = load("res://tools/fuzz_server.gd").new()
	fz.run(500, 4242)
	assert_eq(fz.problems, {})
	fz.free()
