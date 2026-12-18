# test_replay_determinism.gd – přehrání logu událostí dá přesně stejný stav (hody jsou v událostech).
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


static func scripted_fight(eng: RulesEngine) -> Dictionary:
	# Krátký souboj se vším možným: iniciativa, pohyb s OA, útoky, kouzla, smrt.
	var db := F.db()
	var setup := {"combat_id": "rp", "grid": F.grid(16, 12, [[6, 3], [6, 4]], [[3, 6]]),
		"creatures": {}, "settings": {}, "physical": {}, "oa_pref": {}}
	for c in [F.premade("ch_thorin", "thorin", [1, 1], "u1"), F.premade("ch_elarin", "eln", [1, 3], "u2"),
			F.monster("goblin_warrior", "g1", [5, 1]), F.monster("goblin_warrior", "g2", [5, 5]), F.monster("wolf", "w", [8, 2])]:
		setup["creatures"][c["id"]] = c
	var st := CombatState.new()
	var all_events: Array = []
	var r := eng.start_combat(st, setup, Dice.new(1234))
	all_events.append_array(r["events"])
	var d := Dice.new(99)
	for i in 60:
		if not st.is_active():
			break
		var cur := st.current()
		var cid: String = cur["id"]
		var acted := false
		var enemies := st.enemies_of(cur)
		if Creature.is_active(cur) and enemies.size() > 0:
			var target: Dictionary = enemies[0]
			var atk: Dictionary = cur["attacks"][0] if cur["attacks"].size() > 0 else {}
			if not atk.is_empty() and st.gap_ft(cur, target) > int(atk.get("reach", 5)):
				var near := st.nearest_cells(cur, target)
				var reach := MoveAction.reachable_cells(st, cur)
				var best = null
				var bd := 9999
				for k in reach:
					var cell: Vector2i = k if k is Vector2i else TacticalGrid.v2i(JsonUtil.parse(k) if k is String else k)
					var dd := TacticalGrid.dist_cells(cell, Creature.pos(target))
					if dd < bd:
						bd = dd
						best = cell
				if best != null and best != Creature.pos(cur):
					r = eng.resolve(st, cid, {"type": "move", "to": [best.x, best.y]}, d)
					all_events.append_array(r["events"])
					while r["pending"] != null:
						r = eng.resume(st, r["pending"], {"choice": "yes"}, d)
						all_events.append_array(r["events"])
			cur = st.creature(cid)
			if Creature.is_active(cur) and not atk.is_empty() and st.gap_ft(cur, target) <= int(atk.get("reach", 5)) and not Creature.is_dead(target):
				var v := eng.validate(st, {"user_id": "dm", "is_dm": true}, cid, {"type": "attack", "attack_id": atk["id"], "target_id": target["id"]})
				if v["ok"]:
					r = eng.resolve(st, cid, {"type": "attack", "attack_id": atk["id"], "target_id": target["id"]}, d)
					all_events.append_array(r["events"])
					while r["pending"] != null:
						r = eng.resume(st, r["pending"], {"choice": "no"}, d)
						all_events.append_array(r["events"])
					acted = true
		if not st.is_active():
			break
		r = eng.resolve(st, cid, {"type": "end_turn"}, d)
		all_events.append_array(r["events"])
		while r["pending"] != null:
			r = eng.resume(st, r["pending"], {"choice": "no"}, d)
			all_events.append_array(r["events"])
	return {"state": st, "events": all_events}


func test_replay_equals_live_state() -> void:
	var eng := F.engine()
	var res := scripted_fight(eng)
	var live: CombatState = res["state"]
	var evs: Array = res["events"]
	assert_true(evs.size() > 20, "souboj vygeneroval události (%d)" % evs.size())
	assert_true(F.find(evs, "roll").size() > 5)
	# Přes JSON round-trip (jako zápis do events.jsonl)
	var lines: Array = []
	for e in evs:
		lines.append(JsonUtil.stringify(e))
	var parsed: Array = []
	for l in lines:
		parsed.append(JsonUtil.parse(l))
	var replayed := Replay.replay_combat(parsed)
	assert_eq(Replay.state_hash(replayed), Replay.state_hash(live), "replay = živý stav")


func test_same_seed_same_result() -> void:
	var a := scripted_fight(F.engine())
	var b := scripted_fight(F.engine())
	assert_eq(Replay.state_hash(a["state"]), Replay.state_hash(b["state"]))
	assert_eq(a["events"].size(), b["events"].size())


func test_replay_from_snapshot() -> void:
	var res := scripted_fight(F.engine())
	var evs: Array = res["events"]
	var half := int(evs.size() / 2)
	var snap := Replay.replay_combat(evs.slice(0, half))
	var snap_data: Dictionary = JsonUtil.parse(JsonUtil.stringify(snap.data))
	var rest := Replay.replay_combat(evs.slice(half), snap_data)
	assert_eq(Replay.state_hash(rest), Replay.state_hash(res["state"]), "snapshot + zbytek = celý log")
