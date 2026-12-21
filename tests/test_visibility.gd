# test_visibility.gd – hráč nedostane HP monster, skrytou past, skrytý token, skrytý hod, cizí detaily postav,
# neodkryté buňky mapy ani poznámky DM.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _core() -> ServerCore:
	var dir := OS.get_user_data_dir().path_join("test_vis_%d" % Time.get_ticks_usec())
	var c := ServerCore.new(dir, true)
	c.log_enabled = false
	return c


func _setup() -> Dictionary:
	var core := _core()
	var camp := core.get_campaign("demo")
	var uid_p1 := str(core.auth.find_user("hrac1")["id"])
	var uid_p2 := str(core.auth.find_user("hrac2")["id"])
	camp.emit(Campaign.CHARACTER_CLAIMED, {"char_id": "ch_thorin", "user_id": uid_p1})
	camp.emit(Campaign.CHARACTER_CLAIMED, {"char_id": "ch_elarin", "user_id": uid_p2})
	var r := core.router.start_combat(camp, {"encounter_id": "enc_goblins", "reveal_hidden": false})
	assert_true(r["ok"], r.get("reason", ""))
	# Přímé volání routeru obchází rozeslání událostí, při němž server zaznamená výhled družiny.
	core.reveal_vision(camp)
	return {"core": core, "camp": camp, "p1": uid_p1, "p2": uid_p2, "dm": str(core.auth.find_user("dm")["id"])}


func test_monster_hp_hidden() -> void:
	var s := _setup()
	var camp: Campaign = s["camp"]
	var v: Dictionary = s["core"].view_for(camp, s["p1"])
	var cr: Dictionary = v["combat"]["creatures"]["m1"]
	assert_not_has(cr, "hp")
	assert_not_has(cr, "hp_max")
	assert_not_has(cr, "ac")
	assert_not_has(cr, "attacks")
	assert_eq(cr["hp_status"], "unhurt")
	var vd: Dictionary = s["core"].view_for(camp, s["dm"])
	assert_eq(vd["combat"]["creatures"]["m1"]["hp"], 10, "DM vidí přesné HP")
	assert_eq(Visibility.hp_status(10, 10), "unhurt")
	assert_eq(Visibility.hp_status(6, 10), "hurt")
	assert_eq(Visibility.hp_status(5, 10), "bloodied")
	assert_eq(Visibility.hp_status(0, 10), "down")


func test_damage_event_has_no_monster_hp() -> void:
	var s := _setup()
	var camp: Campaign = s["camp"]
	var ev := {"seq": 1, "type": EventTypes.DAMAGE_APPLIED, "vis": "all", "data": {"target_id": "m1", "amount": 4,
		"hp_before": 10, "hp_after": 6, "temp_before": 0, "temp_after": 0}}
	var f := Visibility.filter_event(ev, s["p1"], false, camp.combat.data, camp.state)
	assert_not_has(f["data"], "hp_after")
	assert_not_has(f["data"], "hp_before")
	assert_eq(f["data"]["hp_status"], "hurt")


func test_hidden_trap_and_dm_notes_not_sent() -> void:
	var s := _setup()
	var v: Dictionary = s["core"].view_for(s["camp"], s["p1"])
	var m: Dictionary = v["campaign"]["maps"]["map_cave1"]
	for o in m["objects"]:
		assert_ne(o["kind"], "trap", "skrytá past se neposílá")
	assert_not_has(m, "areas", "oblasti s poznámkami DM se neposílají")
	assert_false(JSON.stringify(v).contains("Jáma zakrytá"), "text pasti nikde")
	assert_false(JSON.stringify(v).contains("posílá jídlo"), "tajná wiki se neposílá")
	assert_true(v["campaign"].get("encounters", {}).is_empty(), "encountery nevidí")
	assert_not_has(v["campaign"], "invites")
	var vd: Dictionary = s["core"].view_for(s["camp"], s["dm"])
	assert_true(JSON.stringify(vd).contains("Jáma zakrytá"), "DM past vidí")


func test_fog_cells_not_sent() -> void:
	var s := _setup()
	var v: Dictionary = s["core"].view_for(s["camp"], s["p1"])
	var m: Dictionary = v["campaign"]["maps"]["map_cave1"]
	assert_false(m["vision"]["explored"].has([21, 7]), "strážnice je v mlze")
	assert_true(m["vision"]["explored"].has([1, 7]))
	var g: Dictionary = v["combat"]["grid"]
	assert_eq(CellMask.decode_bits(g["fog"]["explored"], 24, 16)[7 * 24 + 21], 0)
	var doors: Array = g["walls"].filter(func(wd): return wd["kind"] == "door")
	assert_false(doors.is_empty(), "dveře na okraji odkryté části jsou vidět")
	for wd in g["walls"]:
		assert_true(wd["a"][0] <= 20 and wd["b"][0] <= 20, "zdi za mlhou (strážnice) se neposílají")


func test_hidden_token_not_sent() -> void:
	var s := _setup()
	var camp: Campaign = s["camp"]
	var hidden_id := ""
	for cid in camp.combat.data["creatures"]:
		if bool(camp.combat.data["creatures"][cid].get("hidden", false)):
			hidden_id = cid
	assert_ne(hidden_id, "", "Goblin 4 je skrytý")
	var v: Dictionary = s["core"].view_for(camp, s["p1"])
	assert_not_has(v["combat"]["creatures"], hidden_id)
	assert_false(v["combat"]["order"].has(hidden_id))
	var ev := {"seq": 1, "type": EventTypes.MOVED, "vis": "all", "data": {"creature_id": hidden_id, "path": [[1, 1]]}}
	assert_true(Visibility.filter_event(ev, s["p1"], false, camp.combat.data, camp.state).is_empty())
	var vd: Dictionary = s["core"].view_for(camp, s["dm"])
	assert_has(vd["combat"]["creatures"], hidden_id)


func test_hidden_roll() -> void:
	var s := _setup()
	var camp: Campaign = s["camp"]
	var ev := {"seq": 1, "type": EventTypes.ROLL, "vis": "all", "data": {"roll_id": "x", "roller_id": "m1", "kind": "attack",
		"results": [17], "total": 21, "hidden": true}}
	var f := Visibility.filter_event(ev, s["p1"], false, camp.combat.data, camp.state)
	assert_true(f["data"]["hidden"])
	assert_not_has(f["data"], "results")
	assert_not_has(f["data"], "total")
	assert_eq(f["data"]["label"], "DM hází za plentou")
	var hr := {"seq": 2, "type": Campaign.HIDDEN_ROLL, "vis": "all", "data": {"dice": "1d20", "results": [3], "total": 3}}
	assert_not_has(Visibility.filter_event(hr, s["p1"], false, camp.combat.data, camp.state)["data"], "total")
	assert_eq(Visibility.filter_event(hr, s["dm"], true, camp.combat.data, camp.state)["data"]["total"], 3)


func test_other_character_details_hidden() -> void:
	var s := _setup()
	var v: Dictionary = s["core"].view_for(s["camp"], s["p1"])
	var own: Dictionary = v["campaign"]["characters"]["ch_thorin"]
	var other: Dictionary = v["campaign"]["characters"]["ch_elarin"]
	assert_has(own, "inventory")
	assert_not_has(other, "inventory")
	assert_not_has(other, "prepared")
	assert_has(other, "hp", "HP družiny vidí")
	var cr_other: Dictionary = v["combat"]["creatures"]["pc_ch_elarin"]
	assert_has(cr_other, "hp")
	assert_not_has(cr_other, "spells")
	assert_not_has(cr_other, "slots")
	assert_has(v["combat"]["creatures"]["pc_ch_thorin"], "attacks", "vlastní postava celá")


func test_event_vis_routing() -> void:
	assert_true(Visibility.vis_allows("all", "u1", false))
	assert_false(Visibility.vis_allows("dm", "u1", false))
	assert_true(Visibility.vis_allows("dm", "u1", true))
	assert_true(Visibility.vis_allows("dm+player:u1", "u1", false))
	assert_false(Visibility.vis_allows("dm+player:u2", "u1", false))
	assert_true(Visibility.vis_allows("player:u1", "u1", false))


func test_secret_door_is_wall() -> void:
	var m := MapData.blank("m", "M", 3, 1)
	m["walls"] = [{"id": "tajne_dvere", "a": [1.5, 0.0], "b": [1.5, 1.0], "kind": "secret_door", "state": "closed"}]
	var f := Visibility.filter_map(m, {"enabled": false})
	assert_eq(f["walls"].size(), 1)
	assert_eq(f["walls"][0]["kind"], "wall")
	assert_false(JSON.stringify(f).contains("tajne_dvere"), "id tajných dveří hráč nedostane")
	assert_false(JSON.stringify(f).contains("secret"))
	var g := Visibility.filter_grid(MapData.grid_data(m), {"enabled": false})
	assert_eq(g["walls"][0]["kind"], "wall")
	assert_false(JSON.stringify(g).contains("state"), "ani stav")
	m["walls"][0]["state"] = "open"
	var g2 := Visibility.filter_grid(MapData.grid_data(m), {"enabled": false})
	assert_eq(g2["walls"][0]["kind"], "door", "otevřené tajné dveře už hráč vidí")
	m["regions"]["hazard"] = [[0, 0]]
	assert_false(JSON.stringify(Visibility.filter_map(m, {"enabled": false})).contains("hazard"), "nebezpečí je poznámka DM")


func test_spell_effects_respect_fog_and_hidden_tokens() -> void:
	var fog := {"enabled": true, "revealed": [[1, 1], [2, 1]]}
	var s := {"fog": {"cave": fog}}
	var cd := {"map_id": "cave", "creatures": {
		"a": F.hero("a", [1, 1]), "g": F.monster("goblin_warrior", "g", [2, 1]),
		"h": F.hero("h", [2, 1], {"hidden": true}), "fog": F.monster("goblin_warrior", "fog", [3, 1])}}
	var ev := {"type": EventTypes.SPELL_CAST, "data": {"caster_id": "a", "targets": ["g", "h", "g", "fog"],
		"area": [[2, 1], [3, 1]], "point": [3, 1]}}
	var player: Dictionary = Visibility.filter_event(ev, "player", false, cd, s)["data"]
	assert_eq(player["targets"], ["g", "g"])
	assert_eq(player["area"], [[2, 1]])
	assert_not_has(player, "point")
	assert_eq(Visibility.filter_event(ev, "dm", true, cd, s)["data"]["targets"].size(), 4)
	ev["data"]["caster_id"] = "fog"
	assert_true(Visibility.filter_event(ev, "player", false, cd, s).is_empty())


func test_hidden_roll_is_not_revealed_by_outcome() -> void:
	var cd := {"creatures": {"a": F.hero("a", [1, 1]), "g": F.monster("goblin_warrior", "g", [2, 1])}}
	for t in [EventTypes.ATTACK_RESOLVED, EventTypes.CHECK_RESOLVED, EventTypes.SAVE_RESOLVED]:
		var data := {"total": 22, "attacker_id": "g", "creature_id": "g", "target_id": "a"}
		var ev := {"type": t, "data": data}
		assert_not_has(Visibility.filter_event(ev, "player", false, cd, {})["data"], "total")
		assert_eq(Visibility.filter_event(ev, "dm", true, cd, {})["data"]["total"], 22)
