# apply.gd – JEDINÉ místo, kde se mění stav souboje. Každá událost nese absolutní hodnoty
# (hp_after, after…), takže přehrání logu (replay) je deterministické a nic se nepřepočítává.
class_name EventApplier
extends RefCounted


static func apply(state: CombatState, ev: Dictionary) -> void:
	var t: String = ev.get("type", "")
	var d: Dictionary = ev.get("data", {})
	var cs: Dictionary = state.data.get("creatures", {})
	var c: Dictionary = cs.get(str(d.get("creature_id", d.get("target_id", ""))), {})
	match t:
		EventTypes.COMBAT_STARTED:
			var nd := CombatState.empty()
			nd["id"] = d.get("combat_id", "combat")
			nd["active"] = true
			nd["creatures"] = d.get("creatures", {}).duplicate(true)
			nd["grid"] = MapMigration.normalize_grid(d.get("grid", nd["grid"])).duplicate(true)
			nd["map_id"] = d.get("map_id", "")
			nd["encounter_id"] = d.get("encounter_id", "")
			var st: Dictionary = nd["settings"]
			st.merge(d.get("settings", {}), true)
			nd["physical"] = d.get("physical", {}).duplicate(true)
			nd["oa_pref"] = d.get("oa_pref", {}).duplicate(true)
			state.data = nd
			state.invalidate_grid()
		EventTypes.COMBAT_ENDED:
			state.data["active"] = false
			state.data["turn_index"] = -1
		EventTypes.COMBATANT_ADDED:
			var cr: Dictionary = d.get("creature", {}).duplicate(true)
			var cur_now := state.current_id()
			cs[cr["id"]] = cr
			if d.has("order"):
				state.data["order"] = d["order"].duplicate()
				if cur_now != "":
					state.data["turn_index"] = state.data["order"].find(cur_now)      # kdo přijde s vyšší iniciativou, nesebere rozehraný tah
		EventTypes.COMBATANT_REMOVED:
			var rid: String = d.get("creature_id", "")
			var cur_id := state.current_id()
			var gone: Dictionary = cs.get(rid, {})
			Riding.unlink(state, gone)
			Riding.unlink(state, state.creature(str(gone.get("rider", ""))))
			cs.erase(rid)
			var order: Array = state.data.get("order", [])
			order.erase(rid)
			state.data.get("initiative", {}).erase(rid)
			if cur_id != "" and cur_id != rid:
				state.data["turn_index"] = order.find(cur_id)
			elif int(state.data.get("turn_index", -1)) >= order.size():
				state.data["turn_index"] = 0 if order.size() > 0 else -1
		EventTypes.INITIATIVE_SET:
			state.data["initiative"][d["creature_id"]] = {"total": d.get("total", 0), "dex": d.get("dex", 10),
				"tiebreak": d.get("tiebreak", 0)}
		EventTypes.INITIATIVE_REORDERED:
			var cur_id2 := state.current_id()
			state.data["order"] = d.get("order", []).duplicate()
			if cur_id2 != "":
				state.data["turn_index"] = state.data["order"].find(cur_id2)
		EventTypes.ROUND_STARTED:
			state.data["round"] = int(d.get("round", 1))
		EventTypes.TURN_STARTED:
			state.data["turn_index"] = int(d.get("turn_index", 0))
			state.data["turn_id"] = int(d.get("turn_id", 0))
			if not c.is_empty():
				c["turns_taken"] = int(d.get("turns_taken", int(c.get("turns_taken", 0)) + 1))
				c["turn"] = {"action": 1, "bonus": 1, "reaction": 1, "object": 1,
					"move_left": int(d.get("move", 30)), "move_total": int(d.get("move", 30)),
					"attacks_left": 0, "moved": false, "ready_window": false}
		EventTypes.TURN_ENDED:
			if not c.is_empty():
				c["turn"]["ready_window"] = false
		EventTypes.MOVED:
			var path: Array = d.get("path", [])
			# Rovný úsek na konci pohybu (rozběh pro útoky jako Gore): směr a počet políček.
			var run: Dictionary = c["turn"].get("run", {})
			var prev := TacticalGrid.v2i(c.get("pos", [0, 0]))
			for p in path:
				var nx := TacticalGrid.v2i(p)
				var dv := [nx.x - prev.x, nx.y - prev.y]
				run = {"dir": dv, "n": int(run.get("n", 0)) + 1} if run.get("dir", []) == dv else {"dir": dv, "n": 1}
				prev = nx
			if path.size() > 0:
				c["pos"] = path[path.size() - 1].duplicate()
				c["turn"]["run"] = run
			if d.has("move_left"):
				c["turn"]["move_left"] = int(d["move_left"])
			c["turn"]["moved"] = true
			Riding.sync(state, c)
			if c.has("rider") and state.creature(str(c["rider"])).get("turn") is Dictionary:
				state.creature(str(c["rider"]))["turn"]["moved"] = true
		EventTypes.RIDE_STARTED:
			Riding.link(state, c, d)
		EventTypes.RIDE_ENDED:
			Riding.unlink(state, c)
			c["pos"] = d.get("to", c.get("pos", [0, 0])).duplicate()
		EventTypes.MOUNT_READY:
			if not c.is_empty():
				c["turn"] = {"action": 1, "bonus": 1, "reaction": 1, "object": 1, "move_left": int(d.get("move", 30)), "move_total": int(d.get("move", 30)),
					"attacks_left": 0, "moved": false, "ready_window": false}
				c["rode_turn"] = int(d.get("turn_id", 0))
				c["rode_round"] = int(d.get("round", 0))
				c["rode_full"] = bool(d.get("full", false))
				if c["rode_full"]:
					c["turns_taken"] = int(c.get("turns_taken", 0)) + 1
		EventTypes.ATTACK_DECLARED:
			var att := state.creature(str(d.get("attacker_id", "")))
			if att.get("turn") is Dictionary:
				att["turn"].erase("run")      # rozběh platí jen pro útok hned po něm
		EventTypes.FORCED_MOVEMENT:
			c["pos"] = d.get("to", c.get("pos", [0, 0])).duplicate()
			Riding.sync(state, c)
		EventTypes.HP_MAX_CHANGED:
			# U tvorů se skrytými HP (filtr viditelnosti) čísla chybí → nic neměnit.
			if d.has("hp_max_after"):
				if d.has("hp_max_before"):
					# Bonus (Aid) končí se soubojem, úbytek (Life Drain) si postava odnese do dlouhého odpočinku.
					var more := int(d["hp_max_after"]) - int(d["hp_max_before"])
					if more < 0 or str(d.get("reason", "")) == "greater_restoration":
						c["hp_max_drained"] = int(c.get("hp_max_drained", 0)) - more
					else:
						c["hp_max_bonus"] = int(c.get("hp_max_bonus", 0)) + more
				c["hp_max"] = int(d["hp_max_after"])
			if d.has("hp_after"):
				c["hp"] = int(d["hp_after"])
		EventTypes.DAMAGE_APPLIED:
			c["hp"] = int(d.get("hp_after", c.get("hp", 0)))
			c["temp_hp"] = int(d.get("temp_after", c.get("temp_hp", 0)))
		EventTypes.HEALED:
			c["hp"] = int(d.get("hp_after", c.get("hp", 0)))
		EventTypes.TEMP_HP_SET:
			c["temp_hp"] = int(d.get("temp", 0))
		EventTypes.DROPPED_TO_ZERO:
			c["hp"] = 0
			c["death"] = {"s": 0, "f": int(d.get("failures", 0)), "stable": false, "dead": false}
		EventTypes.DEATH_SAVE_RECORDED:
			c["death"]["s"] = int(d.get("successes", 0))
			c["death"]["f"] = int(d.get("failures", 0))
		EventTypes.STABILIZED:
			c["death"] = {"s": 0, "f": 0, "stable": true, "dead": false}
		EventTypes.DIED:
			c["hp"] = 0
			c["death"] = {"s": 0, "f": 3, "stable": false, "dead": true}
			c["concentration"] = {}
		EventTypes.REVIVED:
			c["death"] = {"s": 0, "f": 0, "stable": false, "dead": false}
			if d.has("hp_after"):
				c["hp"] = int(d["hp_after"])
		EventTypes.CONDITION_ADDED:
			var cond: String = d.get("condition", "")
			var conds: Array = c.get("conditions", [])
			for i in range(conds.size() - 1, -1, -1):
				if conds[i].get("id", "") == cond:
					conds.remove_at(i)
			var entry := {"id": cond, "source": d.get("source_id", ""), "ends": d.get("ends", {})}
			if cond == "exhaustion":
				entry["level"] = int(d.get("level", 1))
			if d.has("tag"):
				entry["tag"] = d["tag"]
			for k in ["repeat_save", "escape_dc", "ends_on_damage", "with", "ft", "start_damage"]:
				if d.has(k):
					entry[k] = d[k]
			conds.append(entry)
			c["conditions"] = conds
		EventTypes.CONDITION_REMOVED:
			var cond2: String = d.get("condition", "")
			var conds2: Array = c.get("conditions", [])
			for i in range(conds2.size() - 1, -1, -1):
				if conds2[i].get("id", "") == cond2:
					conds2.remove_at(i)
		EventTypes.EFFECT_ADDED:
			var eff: Dictionary = d.get("effect", {}).duplicate(true)
			c["effects"].append(eff)
			if str(eff.get("kind", "")) == "dominated":
				# Ovládnutý tvor hraje za toho, kdo ho ovládl; původní strana se schová a vrátí s koncem účinku.
				if not c.has("own"):
					c["own"] = {"side": c.get("side", "enemy"), "controller": c.get("controller", "dm")}
				c["side"] = str(eff.get("side", c.get("side", "")))
				c["controller"] = str(eff.get("controller", c.get("controller", "")))
			state.data["next_eid"] = maxi(int(state.data.get("next_eid", 1)), int(eff.get("eid", 0)) + 1)
		EventTypes.EFFECT_REMOVED:
			var effs: Array = c.get("effects", [])
			for i in range(effs.size() - 1, -1, -1):
				if int(effs[i].get("eid", -1)) == int(d.get("eid", -2)):
					if str(effs[i].get("kind", "")) == "dominated" and c.has("own"):
						c.merge(c["own"], true)
						c.erase("own")
					effs.remove_at(i)
		EventTypes.CONCENTRATION_STARTED:
			c["concentration"] = {"spell_id": d.get("spell_id", ""), "name": d.get("name", "")}
			if bool(d.get("extended", false)):
				c["concentration"]["extended"] = true
		EventTypes.CONCENTRATION_ENDED:
			c["concentration"] = {}
		EventTypes.RESOURCE_SPENT, EventTypes.RESOURCE_RESTORED:
			_set_resource(c, str(d.get("resource", "")), d.get("after", 0))
		EventTypes.TURN_FLAG_SET:
			var f: Dictionary = c.get("flags", {})
			if int(f.get("turn_id", -1)) != int(d.get("turn_id", 0)):
				f = {"turn_id": int(d.get("turn_id", 0))}
			f[d.get("key", "")] = d.get("value", true)
			c["flags"] = f
		EventTypes.DM_OVERRIDE:
			_apply_override(state, c, d)
		EventTypes.SHAPE_CHANGED:
			# Wild Shape: fields = nové hodnoty polí; původní se schovají do shape_orig (form "" = návrat).
			# look = co z proměny cizího monstra vidí hráč (jen jméno a portrét, viz Visibility).
			if d.has("look"):
				c.merge(d["look"], true)
			elif str(d.get("form", "")) != "":
				var orig: Dictionary = c.get("shape_orig", {})
				for k in d.get("fields", {}):
					if not orig.has(k):
						orig[k] = c.get(k)
					c[k] = d["fields"][k]
				c["shape_orig"] = orig
				c["shape"] = str(d["form"])
			else:
				var back: Dictionary = c.get("shape_orig", {})
				for k in back:
					if back[k] == null:
						c.erase(k)       # pole, které tvor před proměnou neměl
					else:
						c[k] = back[k]
				c.erase("shape_orig")
				c.erase("shape")
		EventTypes.HIDDEN_CHANGED:
			c["hidden"] = bool(d.get("hidden", false))
		EventTypes.ZONE_ADDED:
			if not state.data.has("zones"):
				state.data["zones"] = {}
			state.data["zones"][str(d["zone"]["id"])] = d["zone"].duplicate(true)
			state.data["next_eid"] = maxi(int(state.data.get("next_eid", 1)), int(str(d["zone"]["id"]).trim_prefix("z")) + 1)
			state.invalidate_grid()
		EventTypes.ZONE_REMOVED:
			state.data.get("zones", {}).erase(str(d.get("zone_id", "")))
			state.invalidate_grid()
		EventTypes.LIGHT_SET:
			if d.get("light", {}).is_empty():
				c.erase("light")
			else:
				c["light"] = d["light"].duplicate()
		EventTypes.MAP_LIGHT:
			state.data["grid"]["light"] = LightMap.normalize(d.get("light"))
		EventTypes.DOOR_CHANGED:
			# {door_id, state} (staré události: {door_id, open, locked}).
			state.data["grid"] = MapMigration.normalize_grid(state.data.get("grid", {}))
			var wd := MapData.find_wall(state.data["grid"].get("walls", []), str(d.get("door_id", d.get("wall_id", ""))))
			if not wd.is_empty():
				wd["state"] = door_state_of(d, wd)
				if d.has("kind") and MapData.DOOR_KINDS.has(str(d["kind"])):
					wd["kind"] = str(d["kind"])
			state.invalidate_grid()
		EventTypes.SETTING_CHANGED:
			state.data["settings"][d.get("key", "")] = d.get("value")
		EventTypes.DICE_MODE_SET:
			if d.has("physical"):
				state.data["physical"][d.get("user_id", "")] = bool(d["physical"])
			if d.has("oa_pref"):
				state.data["oa_pref"][d.get("user_id", "")] = str(d["oa_pref"])
		_:
			pass  # roll, attack_resolved, save_resolved, reaction_* … – jen záznam, stav nemění


static func _set_resource(c: Dictionary, res: String, after) -> void:
	# Cesty zdrojů: "action", "bonus", "reaction", "object", "attacks_left", "move_left" (v turn),
	# "slot:1" (sloty kouzel), "res:second_wind" (zdroje), "free:bless" (zdarma seslání), "inspiration", "stealth".
	if c.is_empty():
		return
	if res.begins_with("slot:"):
		var lvl := res.substr(5)
		if c["slots"].has(lvl):
			c["slots"][lvl]["current"] = int(after)
	elif res.begins_with("res:"):
		var k := res.substr(4)
		if c["resources"].has(k):
			c["resources"][k]["current"] = int(after)
			if bool(c["resources"][k].get("grows", false)):      # hydře může narůst víc hlav, než měla
				c["resources"][k]["max"] = maxi(int(c["resources"][k].get("max", 0)), int(after))
	elif res.begins_with("free:"):
		var k2 := res.substr(5)
		if c["free_casts"].has(k2):
			c["free_casts"][k2]["current"] = int(after)
	elif res == "inspiration":
		c["inspiration"] = bool(after)
	elif res == "stealth":
		c["stealth"] = int(after)
	elif res == "ready_window":
		c["turn"]["ready_window"] = bool(after)
	else:
		if not c.has("turn") or typeof(c["turn"]) != TYPE_DICTIONARY:
			c["turn"] = {}
		c["turn"][res] = int(after)


static func _apply_override(state: CombatState, c: Dictionary, d: Dictionary) -> void:
	var what: String = d.get("what", "")
	var after = d.get("after")
	match what:
		"hp":
			c["hp"] = int(after)
			if int(after) > 0:
				c["death"] = {"s": 0, "f": 0, "stable": false, "dead": false}
		"temp_hp":
			c["temp_hp"] = int(after)
		"pos":
			c["pos"] = after.duplicate()
			Riding.sync(state, c)
		"side":
			c["side"] = str(after)
		"controller":
			c["controller"] = str(after)
		"dead":
			c["death"]["dead"] = bool(after)
		"death":
			c["death"] = after.duplicate(true)
		"ac":
			c["ac"] = int(after)
		"turn_index":
			state.data["turn_index"] = int(after)
		"field":
			c[d.get("field", "")] = after
		_:
			pass


static func door_state_of(d: Dictionary, wd: Dictionary) -> String:
	# Nový stav dveří z události: {state} nebo staré {open, locked}.
	if d.has("state") and MapData.DOOR_STATES.has(str(d["state"])):
		return str(d["state"])
	if bool(d.get("open", false)):
		return "open"
	var locked := bool(d["locked"]) if d.has("locked") else str(wd.get("state", "closed")) == "locked"
	return "locked" if locked else "closed"
