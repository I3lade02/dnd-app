# engine.gd – RulesEngine: validate / resolve / resume / apply.
# Akce se řeší jako explicitní fronta kroků (ResolutionContext). Každý krok může:
#   - vyemitovat události (emit → hned se aplikují na stav a přidají do výstupu),
#   - přidat další kroky na začátek fronty,
#   - pozastavit řešení (PAUSE) s výzvou (reakce, fyzický hod) – pak resume() pokračuje.
# Hody se generují jen tady (Dice na serveru) a ukládají do událostí "roll".
class_name RulesEngine
extends RefCounted

const CONT := 0
const PAUSE := 1

var content = null  # ContentDB (kouzla, zbraně…); může být null v jednoduchých testech
var dice: Dice = null
var _out: Array = []
var _group_counter := 0


func _init(content_db = null) -> void:
	content = content_db


# ============================================================================
# Veřejné API
# ============================================================================

func apply(state: CombatState, ev: Dictionary) -> void:
	EventApplier.apply(state, ev)


func validate(state: CombatState, user_ctx: Dictionary, actor_id: String, action: Dictionary) -> Dictionary:
	if not state.is_active():
		return _bad("Souboj neprobíhá.")
	var actor := state.creature(actor_id)
	if actor.is_empty():
		return _bad("Neznámý tvor.")
	if not bool(user_ctx.get("is_dm", false)) and str(actor.get("controller", "")) != str(user_ctx.get("user_id", "")):
		return _bad("Tohoto tvora neovládáš.")
	var t: String = action.get("type", "")
	var on_turn := state.current_id() == actor_id
	var ready_window := bool(actor.get("turn", {}).get("ready_window", false))
	if not on_turn and not (ready_window and ["attack", "cast"].has(t)):
		return _bad("Nejsi na tahu.")
	if Creature.is_dead(actor):
		return _bad("Mrtvý tvor nejedná.")
	if t != "end_turn" and Creature.is_down(actor):
		return _bad("Tvor je na 0 HP – může jen ukončit tah.")
	if t != "end_turn" and t != "move" and t != "stand_up" and Conditions.is_incapacitated(actor):
		return _bad("Tvor je Incapacitated – nemůže jednat.")
	var reason := ""
	match t:
		"move", "stand_up":
			reason = MoveAction.validate(self, state, actor, action)
		"attack":
			reason = AttackAction.validate(self, state, actor, action)
		"cast":
			reason = MagicAction.validate(self, state, actor, action)
		"end_turn":
			reason = ""
		_:
			reason = StandardActions.validate(self, state, actor, action)
	if reason != "":
		return _bad(reason)
	return {"ok": true, "reason": ""}


func resolve(state: CombatState, actor_id: String, action: Dictionary, dice_obj: Dice = null) -> Dictionary:
	if dice_obj != null:
		dice = dice_obj
	if dice == null:
		dice = Dice.new()
	var ctx := ResolutionContext.new()
	ctx.actor_id = actor_id
	ctx.action = action.duplicate(true)
	ctx.group = str(action.get("_group", _new_group()))
	var t: String = action.get("type", "")
	match t:
		"move", "stand_up":
			MoveAction.begin(self, state, ctx)
		"attack":
			AttackAction.begin(self, state, ctx)
		"cast":
			MagicAction.begin(self, state, ctx)
		"end_turn":
			ctx.push_back([{"op": "turn.end", "cid": actor_id}])
		_:
			StandardActions.begin(self, state, ctx)
	return run(state, ctx)


func resume(state: CombatState, pending: ResolutionContext, answer: Dictionary, dice_obj: Dice = null) -> Dictionary:
	if dice_obj != null:
		dice = dice_obj
	if dice == null:
		dice = Dice.new()
	_out = []
	var p := pending.prompt
	emit(state, pending, EventTypes.REACTION_ANSWERED, {"prompt_id": p.get("prompt_id", ""), "kind": p.get("kind", ""),
		"creature_id": p.get("creature_id", ""), "choice": answer.get("choice", ""),
		"physical": answer.has("results")}, _vis_for_prompt(p))
	pending.answer = answer
	pending.has_answer = true
	pending.prompt = {}
	var res := run(state, pending, false)
	var evs: Array = _out.duplicate()
	return {"events": evs, "pending": res["pending"]}


func run(state: CombatState, ctx: ResolutionContext, reset_out: bool = true) -> Dictionary:
	if reset_out:
		_out = []
	var guard := 0
	while ctx.steps.size() > 0:
		guard += 1
		if guard > 5000:
			push_error("RulesEngine: příliš mnoho kroků, přerušeno")
			break
		var step: Dictionary = ctx.steps.pop_front()
		var r := exec_step(state, ctx, step)
		if r == PAUSE:
			ctx.steps.push_front(step)
			return {"events": _out.duplicate(), "pending": ctx}
	return {"events": _out.duplicate(), "pending": null}


# Start souboje: setup = {combat_id, creatures: {id: creature}, grid, settings, physical, oa_pref, surprised: [ids]}
func start_combat(state: CombatState, setup: Dictionary, dice_obj: Dice = null) -> Dictionary:
	if dice_obj != null:
		dice = dice_obj
	if dice == null:
		dice = Dice.new()
	var ctx := ResolutionContext.new()
	ctx.group = str(setup.get("_group", _new_group()))
	_out = []
	emit(state, ctx, EventTypes.COMBAT_STARTED, {"combat_id": setup.get("combat_id", "combat"),
		"creatures": setup.get("creatures", {}), "grid": setup.get("grid", {}), "map_id": setup.get("map_id", ""),
		"encounter_id": setup.get("encounter_id", ""), "settings": setup.get("settings", {}),
		"physical": setup.get("physical", {}), "oa_pref": setup.get("oa_pref", {})})
	var ids: Array = state.creature_ids()
	ids.sort()
	for id in ids:
		ctx.push_back([{"op": "combat.init_roll", "cid": id, "surprised": setup.get("surprised", []).has(id)}])
	ctx.push_back([{"op": "combat.init_finalize"}])
	return run(state, ctx, false)


func manual(group: String) -> ResolutionContext:
	# Pro ruční zásahy (DM): nový kontext; události se sbírají, vyzvedne je take_events().
	_out = []
	var ctx := ResolutionContext.new()
	ctx.group = group
	return ctx


func take_events() -> Array:
	var o := _out
	_out = []
	return o


func _new_group() -> String:
	_group_counter += 1
	return "g%d_%d" % [Time.get_ticks_usec(), _group_counter]


static func _bad(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


# ============================================================================
# Emitování událostí a výzev
# ============================================================================

func emit(state: CombatState, ctx: ResolutionContext, type: String, data: Dictionary, vis: String = "all") -> Dictionary:
	var ev := {"seq": 0, "ts": 0, "group": ctx.group if ctx != null else "", "type": type, "data": data, "vis": vis}
	EventApplier.apply(state, ev)
	_out.append(ev)
	return ev


func controller_of(state: CombatState, cid: String) -> String:
	return str(state.creature(cid).get("controller", "dm"))


func _vis_for_prompt(p: Dictionary) -> String:
	var to: String = p.get("to", "dm")
	return "dm" if to == "dm" else "dm+player:" + to


func ask(state: CombatState, ctx: ResolutionContext, kind: String, creature_id: String, data: Dictionary) -> int:
	# Pozastaví řešení a pošle výzvu ovladateli tvora (hráč nebo DM).
	var n := int(ctx.vars.get("_pc", 0)) + 1
	ctx.vars["_pc"] = n
	var p := {"prompt_id": "%s:p%d" % [ctx.group, n], "kind": kind, "creature_id": creature_id,
		"to": controller_of(state, creature_id), "data": data,
		"timeout": int(state.setting("reaction_timeout", 30)) if kind != "physical_roll" else 0}
	ctx.prompt = p
	emit(state, ctx, EventTypes.REACTION_PROMPTED, p.duplicate(true), _vis_for_prompt(p))
	return PAUSE


func take_answer(ctx: ResolutionContext) -> Dictionary:
	if not ctx.has_answer:
		return {}
	ctx.has_answer = false
	var a := ctx.answer
	ctx.answer = {}
	return a


# ============================================================================
# Hody (digitální nebo fyzické)
# ============================================================================

func roll_cached(state: CombatState, ctx: ResolutionContext, step: Dictionary, key: String, roller_id: String,
		sides: Array, label: String):
	# Vrátí pole výsledků, nebo null když se čeká na fyzický hod. Výsledek se uloží do kroku,
	# takže opakované spuštění kroku (po jiné výzvě) neháže znovu.
	if step.has(key):
		return step[key]
	if sides.is_empty():
		step[key] = []
		return []
	var ctrl := controller_of(state, roller_id)
	if state.is_physical(ctrl) and not bool(step.get("_digital_" + key, false)):
		if ctx.has_answer and str(step.get("_waiting", "")) == key:
			var a := take_answer(ctx)
			step.erase("_waiting")
			var res: Array = a.get("results", [])
			if bool(a.get("digital", false)) or res.size() != sides.size():
				step["_digital_" + key] = true
				var r2 := dice.roll_many(sides)
				step[key] = r2
				return r2
			var clamped: Array = []
			for i in sides.size():
				clamped.append(clampi(int(res[i]), 1, int(sides[i])))
			step[key] = clamped
			step["_physical_" + key] = true
			return clamped
		step["_waiting"] = key
		ask(state, ctx, "physical_roll", roller_id, {"sides": sides, "label": label})
		return null
	var r := dice.roll_many(sides)
	step[key] = r
	return r


func is_hidden_roll(state: CombatState, roller_id: String) -> bool:
	var c := state.creature(roller_id)
	return str(c.get("controller", "dm")) == "dm" and str(c.get("kind", "")) != "pc" \
		and not bool(state.setting("monster_rolls_public", false))


func emit_roll(state: CombatState, ctx: ResolutionContext, step: Dictionary, key: String, data: Dictionary) -> String:
	var n := int(ctx.vars.get("_rc", 0)) + 1
	ctx.vars["_rc"] = n
	var rid := "%s:r%d" % [ctx.group, n]
	var d := data.duplicate(true)
	d["roll_id"] = rid
	d["physical"] = bool(step.get("_physical_" + key, false))
	if not d.has("hidden"):
		d["hidden"] = is_hidden_roll(state, str(d.get("roller_id", "")))
	emit(state, ctx, EventTypes.ROLL, d)
	return rid


# ============================================================================
# Pomocné funkce pro efekty a konce trvání
# ============================================================================

func next_eid(state: CombatState, ctx: ResolutionContext) -> int:
	# eid se přiděluje deterministicky ze stavu (apply posune next_eid).
	return int(state.data.get("next_eid", 1))


func ends_start_next(state: CombatState, cid: String) -> Dictionary:
	return {"type": "start_of_turn", "of": cid, "at": int(state.creature(cid).get("turns_taken", 0)) + 1}


func ends_end_next(state: CombatState, cid: String) -> Dictionary:
	return {"type": "end_of_turn", "of": cid, "at": int(state.creature(cid).get("turns_taken", 0)) + 1}


func ends_end_this(state: CombatState, cid: String) -> Dictionary:
	return {"type": "end_of_turn", "of": cid, "at": int(state.creature(cid).get("turns_taken", 0))}


func add_effect(state: CombatState, ctx: ResolutionContext, target_id: String, kind: String, fields: Dictionary) -> int:
	var eid := next_eid(state, ctx)
	var eff := {"eid": eid, "kind": kind}
	eff.merge(fields, true)
	emit(state, ctx, EventTypes.EFFECT_ADDED, {"target_id": target_id, "effect": eff})
	return eid


func remove_effect(state: CombatState, ctx: ResolutionContext, target_id: String, eid: int, reason: String = "") -> void:
	emit(state, ctx, EventTypes.EFFECT_REMOVED, {"target_id": target_id, "eid": eid, "reason": reason})


func add_condition(state: CombatState, ctx: ResolutionContext, target_id: String, cond: String, source_id: String,
		ends: Dictionary = {}, extra: Dictionary = {}) -> bool:
	var t := state.creature(target_id)
	if t.is_empty() or Conditions.is_immune(t, cond):
		return false
	var d := {"target_id": target_id, "condition": cond, "source_id": source_id, "ends": ends}
	d.merge(extra, true)
	if cond == "exhaustion":
		d["level"] = Conditions.exhaustion_level(t) + int(extra.get("levels", 1))
	emit(state, ctx, EventTypes.CONDITION_ADDED, d)
	# Incapacitated (a stavy, které ho obsahují) ruší koncentraci.
	if Conditions.INCAPACITATING.has(cond):
		end_concentration(state, ctx, target_id, "incapacitated")
	if cond == "exhaustion" and int(d["level"]) >= 6:
		emit(state, ctx, EventTypes.DIED, {"creature_id": target_id, "reason": "exhaustion"})
	return true


func remove_condition(state: CombatState, ctx: ResolutionContext, target_id: String, cond: String, reason: String = "") -> void:
	if Conditions.has(state.creature(target_id), cond):
		emit(state, ctx, EventTypes.CONDITION_REMOVED, {"target_id": target_id, "condition": cond, "reason": reason})


func spend(state: CombatState, ctx: ResolutionContext, cid: String, res: String, amount: int = 1) -> void:
	var c := state.creature(cid)
	var before := resource_value(c, res)
	emit(state, ctx, EventTypes.RESOURCE_SPENT, {"creature_id": cid, "resource": res, "amount": amount,
		"before": before, "after": maxi(0, before - amount)})


func restore(state: CombatState, ctx: ResolutionContext, cid: String, res: String, after: int) -> void:
	var c := state.creature(cid)
	emit(state, ctx, EventTypes.RESOURCE_RESTORED, {"creature_id": cid, "resource": res,
		"before": resource_value(c, res), "after": after})


static func resource_value(c: Dictionary, res: String) -> int:
	if res.begins_with("slot:"):
		return int(c.get("slots", {}).get(res.substr(5), {}).get("current", 0))
	if res.begins_with("res:"):
		return int(c.get("resources", {}).get(res.substr(4), {}).get("current", 0))
	if res.begins_with("free:"):
		return int(c.get("free_casts", {}).get(res.substr(5), {}).get("current", 0))
	if res == "stealth":
		return int(c.get("stealth", 0))
	return int(c.get("turn", {}).get(res, 0))


func set_flag(state: CombatState, ctx: ResolutionContext, cid: String, key: String, value = true) -> void:
	emit(state, ctx, EventTypes.TURN_FLAG_SET, {"creature_id": cid, "key": key, "value": value, "turn_id": state.turn_id()})


func flag(state: CombatState, cid: String, key: String) -> bool:
	return Creature.flag(state.turn_id(), state.creature(cid), key)


func flag_value(state: CombatState, cid: String, key: String, default_value = null):
	var c := state.creature(cid)
	var f: Dictionary = c.get("flags", {})
	if int(f.get("turn_id", -1)) != state.turn_id():
		return default_value
	return f.get(key, default_value)


func end_concentration(state: CombatState, ctx: ResolutionContext, cid: String, reason: String) -> void:
	var c := state.creature(cid)
	if c.is_empty() or c.get("concentration", {}).is_empty():
		return
	var spell_id: String = c["concentration"].get("spell_id", "")
	# Odstraň všechny efekty, které na koncentraci závisí (na libovolném tvoru).
	for o in state.creatures():
		for e in o.get("effects", []).duplicate():
			var en: Dictionary = e.get("ends", {})
			if en.get("type", "") == "concentration" and en.get("of", "") == cid:
				remove_effect(state, ctx, o["id"], int(e["eid"]), "concentration")
		for cond in o.get("conditions", []).duplicate():
			var enc: Dictionary = cond.get("ends", {})
			if enc.get("type", "") == "concentration" and enc.get("of", "") == cid:
				remove_condition(state, ctx, o["id"], cond["id"], "concentration")
	emit(state, ctx, EventTypes.CONCENTRATION_ENDED, {"creature_id": cid, "spell_id": spell_id, "reason": reason})


func expire(state: CombatState, ctx: ResolutionContext, ends_type: String, cid: String) -> void:
	# Odstraní efekty/stavy, které končí na začátku/konci tahu tvora cid.
	var t := int(state.creature(cid).get("turns_taken", 0))
	for o in state.creatures():
		for e in o.get("effects", []).duplicate():
			var en: Dictionary = e.get("ends", {})
			if en.get("type", "") == ends_type and en.get("of", "") == cid and int(en.get("at", 0)) <= t:
				remove_effect(state, ctx, o["id"], int(e["eid"]), ends_type)
		for cond in o.get("conditions", []).duplicate():
			var en2: Dictionary = cond.get("ends", {})
			if en2.get("type", "") == ends_type and en2.get("of", "") == cid and int(en2.get("at", 0)) <= t:
				remove_condition(state, ctx, o["id"], cond["id"], ends_type)


# ============================================================================
# Dispatcher kroků
# ============================================================================

func exec_step(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var op: String = step.get("op", "")
	var dot := op.find(".")
	var mod := op.substr(0, dot) if dot > 0 else op
	match mod:
		"combat", "turn":
			return _exec_turn(state, ctx, step)
		"attack":
			return AttackAction.exec(self, state, ctx, step)
		"move":
			return MoveAction.exec(self, state, ctx, step)
		"magic":
			return MagicAction.exec(self, state, ctx, step)
		"std":
			return StandardActions.exec(self, state, ctx, step)
		"dmg", "heal", "save", "cond", "effect", "conc", "death", "check", "emit", "temp":
			return _exec_core(state, ctx, step)
	push_error("Neznámý krok: " + op)
	return CONT


# ============================================================================
# Průběh souboje a tahů
# ============================================================================

func _exec_turn(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	match step["op"]:
		"combat.init_roll":
			var cid: String = step["cid"]
			var c := state.creature(cid)
			var adv := false
			var dis := bool(step.get("surprised", false))
			var reasons: Array = []
			if Conditions.has(c, "invisible"):
				adv = true
				reasons.append("neviditelný")
			if Creature.has_feature(c, "remarkable_athlete"):
				adv = true
				reasons.append("Remarkable Athlete")
			if Conditions.is_incapacitated(c):
				dis = true
				reasons.append("incapacitated")
			if dis and step.get("surprised", false):
				reasons.append("překvapen")
			var mode := Dice.combine_adv(adv, dis)
			var res = roll_cached(state, ctx, step, "r", cid, [20] if Dice.d20_count(mode) == 1 else [20, 20], "Iniciativa")
			if res == null:
				return PAUSE
			var kept := Dice.pick_d20(res, mode)
			var bonus := int(c.get("initiative_bonus", Creature.amod(c, "dex"))) + Conditions.d20_penalty(c)
			var total := kept + bonus
			emit_roll(state, ctx, step, "r", {"roller_id": cid, "kind": "initiative", "dice": "%dd20" % res.size(),
				"results": res, "kept": [kept], "modifier": bonus, "total": total, "adv": mode, "reasons": reasons})
			var tb := dice.roll_die(1000)
			emit(state, ctx, EventTypes.INITIATIVE_SET, {"creature_id": cid, "total": total,
				"dex": int(c.get("abilities", {}).get("dex", 10)), "tiebreak": tb})
			return CONT
		"combat.init_finalize":
			var order := sorted_order(state)
			emit(state, ctx, EventTypes.INITIATIVE_REORDERED, {"order": order})
			emit(state, ctx, EventTypes.ROUND_STARTED, {"round": 1})
			if order.size() > 0:
				ctx.push_front([{"op": "turn.start", "index": 0}])
			return CONT
		"turn.start":
			var order2: Array = state.data.get("order", [])
			var idx := int(step.get("index", 0))
			if idx < 0 or idx >= order2.size():
				return CONT
			var cid2: String = order2[idx]
			var c2 := state.creature(cid2)
			var move := Creature.current_speed(c2)
			emit(state, ctx, EventTypes.TURN_STARTED, {"creature_id": cid2, "turn_index": idx,
				"turn_id": state.turn_id() + 1, "round": int(state.data.get("round", 1)), "move": move,
				"turns_taken": int(c2.get("turns_taken", 0)) + 1})
			expire(state, ctx, "start_of_turn", cid2)
			_regenerate(state, ctx, cid2)
			_recharge(state, ctx, cid2)
			# Rychlost se mohla změnit vypršením efektů – přepočítej.
			var c3 := state.creature(cid2)
			var move2 := Creature.current_speed(c3)
			if move2 != move:
				restore(state, ctx, cid2, "move_left", move2)
				restore(state, ctx, cid2, "move_total", move2)
			if Creature.is_dead(c3):
				ctx.push_front([{"op": "turn.end", "cid": cid2, "auto": true}])
			elif Creature.is_down(c3) and str(c3.get("kind", "")) == "pc" and not bool(c3.get("death", {}).get("stable", false)):
				ctx.push_front([{"op": "death.save", "cid": cid2}])
			return CONT
		"turn.end":
			var cid3: String = step["cid"]
			if state.current_id() != cid3:
				return CONT
			# Opakovaná záchrana na konci tahu (např. Hold Person): úspěch stav ukončí.
			if not bool(step.get("_saves_done", false)):
				var saves: Array = []
				for cond in state.creature(cid3).get("conditions", []):
					var rs: Dictionary = cond.get("repeat_save", {})
					if not rs.is_empty() and not Creature.is_dead(state.creature(cid3)):
						saves.append({"op": "save.roll", "cid": cid3, "ability": str(rs.get("ability", "wis")), "dc": int(rs.get("dc", 10)),
							"source": str(cond.get("source", "")), "label": "%s (opakovaná záchrana)" % str(rs.get("label", "")),
							"on_success": [{"op": "cond.remove", "target": cid3, "condition": cond["id"], "reason": "save"}]})
				if saves.size() > 0:
					var again: Dictionary = step.duplicate(true)
					again["_saves_done"] = true
					saves.append(again)
					ctx.push_front(saves)
					return CONT
			expire(state, ctx, "end_of_turn", cid3)
			emit(state, ctx, EventTypes.TURN_ENDED, {"creature_id": cid3})
			ctx.push_front([{"op": "turn.advance"}])
			return CONT
		"turn.advance":
			var order3: Array = state.data.get("order", [])
			if order3.is_empty():
				return CONT
			var i := int(state.data.get("turn_index", -1))
			# Přeskoč mrtvé tvory (mrtvá monstra nemají tah); max jedno kolo dopředu.
			for k in order3.size():
				i += 1
				if i >= order3.size():
					i = 0
					emit(state, ctx, EventTypes.ROUND_STARTED, {"round": int(state.data.get("round", 1)) + 1})
				var cc := state.creature(order3[i])
				if not Creature.is_dead(cc):
					break
			ctx.push_front([{"op": "turn.start", "index": i}])
			return CONT
	return CONT


func _regenerate(state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	# Regeneration (Troll): na začátku tahu +N HP, pokud ho od minula nezranil oheň/kyselina. Bez regenerace na 0 HP umírá.
	var c := state.creature(cid)
	var rg: Dictionary = c.get("regeneration", {})
	if rg.is_empty() or Creature.is_dead(c):
		return
	if Creature.has_effect(c, "no_regeneration"):
		if Creature.is_down(c):
			emit(state, ctx, EventTypes.DIED, {"creature_id": cid, "reason": "hp_zero"})
		return
	if int(c.get("hp", 0)) < int(c.get("hp_max", 1)):
		_step_heal(state, ctx, {"target": cid, "amount": int(rg.get("amount", 10)), "source": cid, "reason": "regeneration"})


func _recharge(state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	# Recharge X–6: vyčerpaná schopnost se na začátku tahu obnoví hodem d6. Vidí jen DM.
	var c := state.creature(cid)
	if not Creature.is_active(c):
		return
	var rc: Dictionary = c.get("recharge", {})
	for r in rc:
		var res: Dictionary = c.get("resources", {}).get(r, {})
		if res.is_empty() or int(res.get("current", 0)) > 0:
			continue
		var roll := dice.roll_die(6)
		var ok := roll >= int(rc[r])
		emit(state, ctx, EventTypes.NOTE, {"text": "%s: %s – obnova d6 [%d], %s" % [c.get("name", ""),
			str(res.get("name", r)), roll, "připraveno." if ok else "zatím ne."]}, "dm")
		if ok:
			emit(state, ctx, EventTypes.RESOURCE_RESTORED, {"creature_id": cid, "resource": "res:" + str(r),
				"before": 0, "after": int(res.get("max", 1))}, "dm")


func sorted_order(state: CombatState) -> Array:
	var ids: Array = state.creature_ids()
	var ini: Dictionary = state.data.get("initiative", {})
	ids.sort_custom(func(a, b):
		var ia: Dictionary = ini.get(a, {})
		var ib: Dictionary = ini.get(b, {})
		if int(ia.get("total", 0)) != int(ib.get("total", 0)):
			return int(ia.get("total", 0)) > int(ib.get("total", 0))
		if int(ia.get("dex", 0)) != int(ib.get("dex", 0)):
			return int(ia.get("dex", 0)) > int(ib.get("dex", 0))
		return int(ia.get("tiebreak", 0)) > int(ib.get("tiebreak", 0)))
	return ids


# ============================================================================
# Jádro: zranění, léčení, záchrany, stavy, koncentrace, smrt
# ============================================================================

func _exec_core(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	match step["op"]:
		"dmg.apply":
			return _step_damage(state, ctx, step)
		"heal.apply":
			return _step_heal(state, ctx, step)
		"temp.set":
			var t := state.creature(step["target"])
			if not t.is_empty() and int(step.get("amount", 0)) > int(t.get("temp_hp", 0)):
				emit(state, ctx, EventTypes.TEMP_HP_SET, {"target_id": step["target"], "temp": int(step["amount"]),
					"before": int(t.get("temp_hp", 0))})
			return CONT
		"save.roll":
			return _step_save(state, ctx, step)
		"check.roll":
			return _step_check(state, ctx, step)
		"cond.add":
			var t2 := state.creature(step["target"])
			if t2.is_empty() or Creature.is_dead(t2):
				return CONT
			if step.has("max_size") and Ability.size_index(str(t2.get("size", "medium"))) > Ability.size_index(str(step["max_size"])):
				return CONT
			add_condition(state, ctx, step["target"], step["condition"], str(step.get("source", "")),
				step.get("ends", {}), step.get("extra", {}))
			return CONT
		"cond.remove":
			remove_condition(state, ctx, step["target"], step["condition"], str(step.get("reason", "")))
			return CONT
		"effect.add":
			var t3 := state.creature(step["target"])
			if t3.is_empty() or Creature.is_dead(t3):
				return CONT
			var fields: Dictionary = step.get("fields", {}).duplicate(true)
			add_effect(state, ctx, step["target"], step["kind"], fields)
			return CONT
		"conc.check":
			return _step_concentration(state, ctx, step)
		"conc.end":
			return _conc_end_step(state, ctx, step)
		"death.save":
			return _step_death_save(state, ctx, step)
		"death.fortitude":
			return _step_undead_fortitude(state, ctx, step)
		"emit.event":
			emit(state, ctx, step["type"], step.get("data", {}), str(step.get("vis", "all")))
			return CONT
	return CONT


func damage_after_defenses(t: Dictionary, amount: int, dtype: String) -> int:
	# Pořadí 2024: nejdřív úpravy, pak rezistence (polovina dolů), pak zranitelnost (×2). Imunita = 0.
	if amount <= 0:
		return 0
	if t.get("immune", []).has(dtype):
		return 0
	var v := amount
	var resist: bool = t.get("resist", []).has(dtype) or Conditions.has(t, "petrified")
	if resist:
		v = int(floor(v / 2.0))
	if t.get("vuln", []).has(dtype):
		v *= 2
	return v


func _step_damage(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# step: {target, parts: [{amount, type}], source, crit, magic_missile}
	var tid: String = step["target"]
	var t := state.creature(tid)
	if t.is_empty() or Creature.is_dead(t):
		return CONT
	if bool(step.get("magic_missile", false)) and Creature.has_effect(t, "mm_immunity"):
		emit(state, ctx, EventTypes.NOTE, {"text": "%s: Shield pohltil Magic Missile." % t.get("name", "")})
		return CONT
	var total := 0
	var types: Array = []
	for p in step.get("parts", []):
		var dt: String = p.get("type", "")
		var v := damage_after_defenses(t, int(p.get("amount", 0)), dt)
		total += v
		if v > 0 and not types.has(dt):
			types.append(dt)
	var hp_before := int(t.get("hp", 0))
	var temp_before := int(t.get("temp_hp", 0))
	var absorbed := mini(temp_before, total)
	var temp_after := temp_before - absorbed
	var rest := total - absorbed
	var hp_after := maxi(0, hp_before - rest)
	var overflow := maxi(0, rest - hp_before)
	var dealt := total
	ctx.vars["dealt_" + tid] = dealt
	var dtype_label: String = types[0] if types.size() > 0 else (step.get("parts", [{}])[0].get("type", "") if step.get("parts", []).size() > 0 else "")
	var was_down := hp_before <= 0
	# Relentless Endurance (Orc): místo 0 HP zůstane na 1 HP (ne při okamžité smrti).
	var relentless := false
	if hp_after == 0 and not was_down and str(t.get("kind", "")) == "pc" and Creature.has_feature(t, "relentless_endurance") \
			and int(t.get("resources", {}).get("relentless_endurance", {}).get("current", 0)) > 0 \
			and overflow < int(t.get("hp_max", 1)):
		relentless = true
		hp_after = 1
	emit(state, ctx, EventTypes.DAMAGE_APPLIED, {"target_id": tid, "source_id": step.get("source", ""),
		"amount": dealt, "damage_type": dtype_label, "types": types, "hp_before": hp_before, "hp_after": hp_after,
		"temp_before": temp_before, "temp_after": temp_after, "crit": bool(step.get("crit", false)),
		"hp_max": int(t.get("hp_max", 0))})
	if relentless:
		spend(state, ctx, tid, "res:relentless_endurance")
		emit(state, ctx, EventTypes.NOTE, {"text": "%s: Relentless Endurance – zůstává na 1 HP!" % t.get("name", "")})
	if dealt <= 0:
		return CONT
	t = state.creature(tid)
	for cond in t.get("conditions", []).duplicate():
		if str(cond.get("tag", "")) == "turned":
			remove_condition(state, ctx, tid, cond["id"], "damage")
	t = state.creature(tid)
	var regen: Dictionary = t.get("regeneration", {})
	if not regen.is_empty() and types.any(func(x): return (regen.get("stopped_by", []) as Array).has(x)) \
			and not Creature.has_effect(t, "no_regeneration"):
		add_effect(state, ctx, tid, "no_regeneration", {"name": "Bez regenerace", "source_id": str(step.get("source", "")),
			"ends": ends_end_next(state, tid)})
	if hp_after > 0:
		if not t.get("concentration", {}).is_empty():
			ctx.push_front([{"op": "conc.check", "cid": tid, "dc": mini(30, maxi(10, int(floor(dealt / 2.0))))}])
		return CONT
	# --- HP 0 ---
	if str(t.get("kind", "")) != "pc":
		# Undead Fortitude (Zombie): záchrana Con DC 5 + zranění, ne pro radiant a kritické zásahy.
		if not was_down and Creature.has_feature(t, "undead_fortitude") and not types.has("radiant") and not bool(step.get("crit", false)):
			ctx.push_front([{"op": "death.fortitude", "cid": tid, "dc": 5 + dealt, "hp_before": hp_before}])
			return CONT
		if not regen.is_empty():
			# Regenerující tvor na 0 HP neumírá hned – rozhodne se na začátku jeho tahu.
			if not was_down:
				end_concentration(state, ctx, tid, "incapacitated")
				emit(state, ctx, EventTypes.DROPPED_TO_ZERO, {"creature_id": tid, "failures": 0})
				add_condition(state, ctx, tid, "unconscious", str(step.get("source", "")), {}, {"tag": "dying"})
			return CONT
		_monster_down(state, ctx, tid)
		return CONT
	# Postava
	if was_down:
		if overflow >= int(t.get("hp_max", 1)) or rest >= int(t.get("hp_max", 1)):
			emit(state, ctx, EventTypes.DIED, {"creature_id": tid, "reason": "massive_damage"})
			return CONT
		var fails := int(t.get("death", {}).get("f", 0)) + (2 if bool(step.get("crit", false)) else 1)
		if fails >= 3:
			emit(state, ctx, EventTypes.DEATH_SAVE_RECORDED, {"creature_id": tid, "successes": int(t["death"].get("s", 0)), "failures": 3, "from_damage": true})
			emit(state, ctx, EventTypes.DIED, {"creature_id": tid, "reason": "death_saves"})
		else:
			emit(state, ctx, EventTypes.DEATH_SAVE_RECORDED, {"creature_id": tid, "successes": int(t["death"].get("s", 0)),
				"failures": fails, "from_damage": true, "stable": false})
			if bool(t.get("death", {}).get("stable", false)):
				emit(state, ctx, EventTypes.DM_OVERRIDE, {"what": "death", "target_id": tid, "before": t["death"],
					"after": {"s": 0, "f": fails, "stable": false, "dead": false}, "auto": true})
		return CONT
	if overflow >= int(t.get("hp_max", 1)):
		emit(state, ctx, EventTypes.DIED, {"creature_id": tid, "reason": "massive_damage"})
		end_concentration(state, ctx, tid, "death")
		return CONT
	emit(state, ctx, EventTypes.DROPPED_TO_ZERO, {"creature_id": tid, "failures": 0})
	add_condition(state, ctx, tid, "unconscious", str(step.get("source", "")), {}, {"tag": "dying"})
	if not Conditions.has(state.creature(tid), "prone"):
		add_condition(state, ctx, tid, "prone", str(step.get("source", "")))
	return CONT


func _monster_down(state: CombatState, ctx: ResolutionContext, tid: String) -> void:
	if bool(state.setting("knockout_monsters", false)):
		emit(state, ctx, EventTypes.DROPPED_TO_ZERO, {"creature_id": tid, "failures": 0})
		add_condition(state, ctx, tid, "unconscious", "", {}, {"tag": "dying"})
		return
	end_concentration(state, ctx, tid, "death")
	emit(state, ctx, EventTypes.DIED, {"creature_id": tid, "reason": "hp_zero"})


func _step_undead_fortitude(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var cid: String = step["cid"]
	var c := state.creature(cid)
	var res = roll_cached(state, ctx, step, "r", cid, [20], "Undead Fortitude (Con)")
	if res == null:
		return PAUSE
	var bonus := Creature.save_bonus(c, "con")
	var total := int(res[0]) + bonus
	var ok := total >= int(step["dc"])
	emit_roll(state, ctx, step, "r", {"roller_id": cid, "kind": "save", "ability": "con", "dice": "1d20",
		"results": res, "kept": [res[0]], "modifier": bonus, "total": total, "adv": "none", "dc": int(step["dc"]),
		"label": "Undead Fortitude"})
	emit(state, ctx, EventTypes.SAVE_RESOLVED, {"creature_id": cid, "ability": "con", "success": ok, "dc": int(step["dc"]), "label": "Undead Fortitude"})
	if ok:
		emit(state, ctx, EventTypes.HEALED, {"target_id": cid, "amount": 1, "hp_before": 0, "hp_after": 1, "reason": "undead_fortitude"})
	else:
		_monster_down(state, ctx, cid)
	return CONT


func _step_heal(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# step: {target, amount, source, reason}
	var tid: String = step["target"]
	var t := state.creature(tid)
	if t.is_empty() or Creature.is_dead(t):
		return CONT
	if Creature.has_effect(t, "no_healing"):
		return CONT
	var before := int(t.get("hp", 0))
	var after := mini(int(t.get("hp_max", 0)), before + maxi(0, int(step.get("amount", 0))))
	emit(state, ctx, EventTypes.HEALED, {"target_id": tid, "amount": after - before, "hp_before": before, "hp_after": after,
		"source_id": step.get("source", ""), "reason": step.get("reason", "")})
	if before <= 0 and after > 0:
		emit(state, ctx, EventTypes.REVIVED, {"creature_id": tid, "hp_after": after})
		var tt := state.creature(tid)
		for cond in tt.get("conditions", []).duplicate():
			if cond.get("id", "") == "unconscious" and str(cond.get("tag", "")) == "dying":
				remove_condition(state, ctx, tid, "unconscious", "healed")
	return CONT


func save_mode(state: CombatState, c: Dictionary, ability: String, vs_condition: String = "", magic: bool = false) -> Dictionary:
	var adv := false
	var dis := false
	var reasons: Array = []
	if ability == "dex" and Creature.has_effect(c, "dodge") and not Conditions.is_incapacitated(c) and Creature.current_speed(c) > 0:
		adv = true
		reasons.append("Dodge")
	if ability == "dex" and Conditions.has(c, "restrained"):
		dis = true
		reasons.append("Restrained")
	if vs_condition == "poisoned" and Creature.has_feature(c, "dwarven_resilience"):
		adv = true
		reasons.append("Dwarven Resilience")
	if vs_condition == "charmed" and Creature.has_feature(c, "fey_ancestry"):
		adv = true
		reasons.append("Fey Ancestry")
	if vs_condition == "frightened" and Creature.has_feature(c, "brave"):
		adv = true
		reasons.append("Brave")
	if magic and Creature.has_feature(c, "magic_resistance"):
		adv = true
		reasons.append("Magic Resistance")
	if Creature.has_feature(c, "bloodied_frenzy") and Creature.is_bloodied(c):
		adv = true
		reasons.append("Bloodied Frenzy")
	if state.in_authority_aura(c):
		adv = true
		reasons.append("Aura of Authority")
	for e in Creature.effects_of(c, "save_adv"):
		if str(e.get("ability", "")) == "" or str(e.get("ability", "")) == ability:
			adv = true
			reasons.append(str(e.get("name", "výhoda")))
	return {"mode": Dice.combine_adv(adv, dis), "reasons": reasons}


func _bless_sides(c: Dictionary) -> Array:
	var out: Array = []
	for e in Creature.effects_of(c, "bless"):
		out.append(4)
	return out.slice(0, 1)  # stejné kouzlo se neskládá


func _step_save(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# step: {cid, ability, dc, source, label, vs_condition, cover, ignore_cover, on_fail: [steps], on_success: [steps], key}
	var cid: String = step["cid"]
	var c := state.creature(cid)
	if c.is_empty() or Creature.is_dead(c):
		return CONT
	var ability: String = step["ability"]
	var dc := int(step["dc"])
	var auto_fail := Conditions.auto_fail_save(c, ability)
	var m := save_mode(state, c, ability, str(step.get("vs_condition", "")), bool(step.get("magic", false)))
	var mode: String = m["mode"]
	var sides: Array = [] if auto_fail else ([20] if Dice.d20_count(mode) == 1 else [20, 20])
	if not auto_fail:
		sides.append_array(_bless_sides(c))
	var res = roll_cached(state, ctx, step, "r", cid, sides, "Záchrana %s" % ability.to_upper())
	if res == null:
		return PAUSE
	var success := false
	var total := 0
	if not auto_fail:
		var d20s: Array = res.slice(0, Dice.d20_count(mode))
		var kept := Dice.pick_d20(d20s, mode)
		if kept == 1 and Creature.has_feature(c, "luck") and not step.has("_luck"):
			step["_luck"] = true
			kept = dice.roll_die(20)
		var bless := 0
		for i in range(Dice.d20_count(mode), res.size()):
			bless += int(res[i])
		var bonus := Creature.save_bonus(c, ability) + Conditions.d20_penalty(c)
		var cov := 0 if bool(step.get("ignore_cover", false)) else (TacticalGrid.cover_bonus(int(step.get("cover", 0))) if ability == "dex" else 0)
		total = kept + bonus + bless + cov
		success = total >= dc
		emit_roll(state, ctx, step, "r", {"roller_id": cid, "kind": "save", "ability": ability, "dice": "%dd20" % d20s.size(),
			"results": res, "kept": [kept], "modifier": bonus + cov, "bless": bless, "total": total, "adv": mode,
			"reasons": m["reasons"], "dc": dc, "label": step.get("label", "")})
	emit(state, ctx, EventTypes.SAVE_RESOLVED, {"creature_id": cid, "ability": ability, "success": success, "dc": dc,
		"total": total, "auto_fail": auto_fail, "label": step.get("label", ""), "source_id": step.get("source", "")})
	if step.has("key"):
		ctx.vars[str(step["key"])] = success
	var follow: Array = step.get("on_success" if success else "on_fail", [])
	if follow.size() > 0:
		ctx.push_front(follow.duplicate(true))
	return CONT


func check_mode(state: CombatState, c: Dictionary, skill: String) -> Dictionary:
	var adv := false
	var dis := false
	var reasons: Array = []
	if Conditions.has(c, "poisoned"):
		dis = true
		reasons.append("Poisoned")
	if Conditions.has(c, "frightened"):
		dis = true
		reasons.append("Frightened")
	for e in Creature.effects_of(c, "help_check"):
		adv = true
		reasons.append("Help")
	if skill == "stealth" and Creature.has_feature(c, "stealth_disadvantage"):
		dis = true
		reasons.append("zbroj")
	if skill == "athletics" and Creature.has_feature(c, "remarkable_athlete"):
		adv = true
		reasons.append("Remarkable Athlete")
	return {"mode": Dice.combine_adv(adv, dis), "reasons": reasons}


func _step_check(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# step: {cid, skill, ability, dc (volitelné), label, key, on_success, on_fail}
	var cid: String = step["cid"]
	var c := state.creature(cid)
	if c.is_empty():
		return CONT
	var skill: String = step.get("skill", "")
	var ability: String = step.get("ability", Ability.SKILLS.get(skill, "str"))
	var m := check_mode(state, c, skill)
	var mode: String = m["mode"]
	var sides: Array = [20] if Dice.d20_count(mode) == 1 else [20, 20]
	var guidance := false
	for e in Creature.effects_of(c, "guidance"):
		if str(e.get("skill", "")) == skill:
			guidance = true
	if guidance:
		sides.append(4)
	var res = roll_cached(state, ctx, step, "r", cid, sides, "Ověření %s" % (Ability.SKILL_NAMES.get(skill, ability.to_upper())))
	if res == null:
		return PAUSE
	var kept := Dice.pick_d20(res.slice(0, Dice.d20_count(mode)), mode)
	if kept == 1 and Creature.has_feature(c, "luck") and not step.has("_luck"):
		step["_luck"] = true
		kept = dice.roll_die(20)
	var extra := 0
	if guidance:
		extra = int(res[res.size() - 1])
	var bonus := (Creature.skill_bonus(c, skill) if skill != "" else Creature.amod(c, ability)) + Conditions.d20_penalty(c)
	var total := kept + bonus + extra
	var has_dc := step.has("dc")
	var success := (total >= int(step["dc"])) if has_dc else true
	emit_roll(state, ctx, step, "r", {"roller_id": cid, "kind": "check", "skill": skill, "ability": ability,
		"dice": "%dd20" % Dice.d20_count(mode), "results": res, "kept": [kept], "modifier": bonus, "bonus_dice": extra,
		"total": total, "adv": mode, "reasons": m["reasons"], "dc": int(step.get("dc", 0)) if has_dc else null,
		"label": step.get("label", "")})
	# Help na ověření se spotřebuje.
	for e in Creature.effects_of(c, "help_check"):
		remove_effect(state, ctx, cid, int(e["eid"]), "used")
	emit(state, ctx, EventTypes.CHECK_RESOLVED, {"creature_id": cid, "skill": skill, "ability": ability, "total": total,
		"success": success if has_dc else null, "label": step.get("label", "")})
	if step.has("key"):
		ctx.vars[str(step["key"])] = total
	var follow: Array = step.get("on_success" if success else "on_fail", [])
	if follow.size() > 0:
		ctx.push_front(follow.duplicate(true))
	return CONT


func _step_concentration(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var cid: String = step["cid"]
	var c := state.creature(cid)
	if c.is_empty() or c.get("concentration", {}).is_empty():
		return CONT
	var fail_steps := [{"op": "emit.event", "type": EventTypes.NOTE, "data": {"text": "%s ztrácí koncentraci." % c.get("name", "")}}]
	ctx.push_front([{"op": "save.roll", "cid": cid, "ability": "con", "dc": int(step["dc"]), "label": "Koncentrace",
		"key": "conc_" + cid, "on_fail": fail_steps + [{"op": "conc.end", "cid": cid}]}])
	return CONT


func _step_death_save(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var cid: String = step["cid"]
	var c := state.creature(cid)
	if c.is_empty() or Creature.is_dead(c) or not Creature.is_down(c) or bool(c.get("death", {}).get("stable", false)):
		return CONT
	var sides: Array = [20]
	sides.append_array(_bless_sides(c))
	var res = roll_cached(state, ctx, step, "r", cid, sides, "Záchrana proti smrti")
	if res == null:
		return PAUSE
	var nat := int(res[0])
	if nat == 1 and Creature.has_feature(c, "luck") and not step.has("_luck"):
		step["_luck"] = true
		nat = dice.roll_die(20)
	var bless := int(res[1]) if res.size() > 1 else 0
	var total := nat + bless
	var s := int(c["death"].get("s", 0))
	var f := int(c["death"].get("f", 0))
	emit_roll(state, ctx, step, "r", {"roller_id": cid, "kind": "death_save", "dice": "1d20", "results": res, "kept": [nat],
		"modifier": 0, "bless": bless, "total": total, "adv": "none", "dc": 10})
	if nat == 20:
		emit(state, ctx, EventTypes.HEALED, {"target_id": cid, "amount": 1, "hp_before": 0, "hp_after": 1, "reason": "nat20"})
		emit(state, ctx, EventTypes.REVIVED, {"creature_id": cid, "hp_after": 1})
		remove_condition(state, ctx, cid, "unconscious", "nat20")
		return CONT
	if nat == 1:
		f += 2
	elif total >= 10:
		s += 1
	else:
		f += 1
	if f >= 3:
		emit(state, ctx, EventTypes.DEATH_SAVE_RECORDED, {"creature_id": cid, "successes": s, "failures": 3})
		emit(state, ctx, EventTypes.DIED, {"creature_id": cid, "reason": "death_saves"})
	elif s >= 3:
		emit(state, ctx, EventTypes.STABILIZED, {"creature_id": cid, "reason": "death_saves"})
	else:
		emit(state, ctx, EventTypes.DEATH_SAVE_RECORDED, {"creature_id": cid, "successes": s, "failures": f})
	return CONT


# Pomocný krok, který kroky "conc.end" volají přes dispatcher "conc".
func _conc_end_step(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	end_concentration(state, ctx, step["cid"], "failed_save")
	return CONT
