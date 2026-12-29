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
var _turn_edge := false      # začátek a konec tahu: rychlost se počítá najednou, ne po efektech
var _out: Array = []
var rolled := {"group": "", "values": [], "at": {}}      # všechny kostky poslední akce a kde v nich který hod leží (úprava hodu DM)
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
	var t: String = action.get("type", "")
	var led := Riding.acts_with_rider(state, actor)      # oř vedený jezdcem, který je na tahu
	var boss := str(Riding.rider_of(state, actor).get("controller", "")) if led else str(actor.get("controller", ""))
	if not bool(user_ctx.get("is_dm", false)) and str(actor.get("controller", "")) != str(user_ctx.get("user_id", "")) and boss != str(user_ctx.get("user_id", "")):
		return _bad("Tohoto tvora neovládáš.")
	var on_turn := led or state.current_id() == actor_id
	var ready_window := bool(actor.get("turn", {}).get("ready_window", false))
	if not on_turn and not (ready_window and ["attack", "cast"].has(t)):
		return _bad("Nejsi na tahu.")
	if Creature.is_dead(actor):
		return _bad("Mrtvý tvor nejedná.")
	if t != "end_turn" and Creature.is_down(actor):
		return _bad("Tvor je na 0 HP – může jen ukončit tah.")
	if t != "end_turn" and t != "move" and t != "stand_up" and Conditions.is_incapacitated(actor):
		return _bad("Tvor je Incapacitated – nemůže jednat.")
	if led and Riding.limit(self, action) != "":
		return _bad(Riding.limit(self, action))
	if actor.has("mount") and (t == "move" or t == "stand_up"):
		return _bad("Jedeš na %s – pohybuj ořem, nebo sesedni." % str(Riding.mount_of(state, actor).get("name", "")))
	if t == "attack" and Creature.has_feature(actor, "no_attacks"):
		return _bad("Familiár neútočí. Může třeba pomoct (Help), odběhnout nebo se schovat.")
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
			if Riding.has(t):
				reason = Riding.validate(self, state, actor, action)
			else:
				reason = ClassActions.validate(self, state, actor, action) if ClassActions.has(t) else StandardActions.validate(self, state, actor, action)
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
			if Riding.has(t):
				Riding.begin(self, state, ctx)
			elif ClassActions.has(t):
				ClassActions.begin(self, state, ctx)
			else:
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
		"creature_id": p.get("creature_id", ""), "choice": answer.get("choice", ""), "option": str(answer.get("option", "")),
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
	if str(rolled["group"]) != ctx.group:
		rolled = {"group": ctx.group, "values": [], "at": {}}
	if dice != null:
		dice.log = rolled["values"]
	var res := _run_steps(state, ctx)
	if dice != null:
		dice.log = []
	return res


func _run_steps(state: CombatState, ctx: ResolutionContext) -> Dictionary:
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
	ctx.manual = true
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
	var on_turn := state.current() if SPEED_EVENTS.has(type) and not _turn_edge else {}
	var speed := Creature.current_speed(on_turn) if not on_turn.is_empty() and str(data.get("target_id", data.get("creature_id", ""))) == str(on_turn["id"]) else 0
	EventApplier.apply(state, ev)
	_out.append(ev)
	if speed > 0:
		_speed_changed(state, ctx, on_turn, speed)
	return ev


const SPEED_EVENTS := [EventTypes.EFFECT_ADDED, EventTypes.EFFECT_REMOVED, EventTypes.SHAPE_CHANGED]


func _speed_changed(state: CombatState, ctx: ResolutionContext, c: Dictionary, before: int) -> void:
	# Změna rychlosti uprostřed vlastního tahu (Haste, Fly, proměna…) hned přidá nebo ubere zbývající pohyb.
	# Rychlost 0 se neřeší: tvor se stejně nehne, a až se uvolní, zbude mu, co neprošel.
	var after := Creature.current_speed(c)
	if after == before or after == 0 or not c.get("turn", {}).has("move_left"):
		return
	for k in ["move_left", "move_total"]:
		restore(state, ctx, str(c["id"]), k, maxi(0, int(c["turn"].get(k, before)) + after - before))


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
				step["_at_" + key] = dice.log.size()
				var r2 := dice.roll_many(sides)
				step[key] = r2
				return r2
			var clamped: Array = []
			for i in sides.size():
				clamped.append(clampi(int(res[i]), 1, int(sides[i])))
			step[key] = clamped
			step["_at_" + key] = dice.log.size()
			dice.log.append_array(clamped)
			step["_physical_" + key] = true
			return clamped
		step["_waiting"] = key
		ask(state, ctx, "physical_roll", roller_id, {"sides": sides, "label": label})
		return null
	step["_at_" + key] = dice.log.size()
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
	if step.has("_at_" + key) and str(rolled["group"]) == ctx.group:
		rolled["at"][rid] = int(step["_at_" + key])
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
	var hasted := Creature.effects_of(state.creature(target_id), "haste").any(func(e): return int(e["eid"]) == eid and str(e.get("ends", {}).get("type", "")) == "concentration")      # Potion of Speed únavu nemá
	var gone: Array = state.creature(target_id).get("effects", []).filter(func(e): return int(e["eid"]) == eid)
	emit(state, ctx, EventTypes.EFFECT_REMOVED, {"target_id": target_id, "eid": eid, "reason": reason})
	if not gone.is_empty():
		SpellEffects.on_removed(self, state, ctx, target_id, gone[0])
	if hasted and reason != "concentration":
		_lethargy(state, ctx, target_id)


func _lethargy(state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	# Konec Haste: Incapacitated a rychlost 0 do konce dalšího tahu.
	var c := state.creature(cid)
	if c.is_empty() or Creature.is_dead(c) or Creature.is_down(c):
		return
	add_effect(state, ctx, cid, "speed_zero", {"name": "Únava po Haste", "source_id": cid, "spell_id": "haste", "ends": ends_end_next(state, cid)})
	add_condition(state, ctx, cid, "incapacitated", cid, ends_end_next(state, cid))


func add_condition(state: CombatState, ctx: ResolutionContext, target_id: String, cond: String, source_id: String,
		ends: Dictionary = {}, extra: Dictionary = {}) -> bool:
	var t := state.creature(target_id)
	if t.is_empty() or Conditions.is_immune(t, cond) or state.aura_immune(t, cond):
		return false
	var held := Conditions.get_entry(t, str(extra.get("with", "grappled")) if extra.has("with") or cond == "grappled" else "")
	if cond == "grappled" and not held.is_empty() and str(held.get("source", "")) != source_id:
		return false      # drží ho už někdo jiný
	if extra.has("with") and str(held.get("source", "-")) != source_id:
		return false      # Restrained, „dokud trvá sevření“: bez sevření nevznikne
	var d := {"target_id": target_id, "condition": cond, "source_id": source_id, "ends": ends}
	d.merge(extra, true)
	if cond == "exhaustion":
		d["level"] = Conditions.exhaustion_level(t) + int(extra.get("levels", 1))
	emit(state, ctx, EventTypes.CONDITION_ADDED, d)
	# Incapacitated (a stavy, které ho obsahují) ruší koncentraci.
	if Conditions.INCAPACITATING.has(cond):
		end_concentration(state, ctx, target_id, "incapacitated")
		MoveAction.check_grapples(self, state, ctx)
		for e in Creature.effects_of(state.creature(target_id), "rage"):
			remove_effect(state, ctx, target_id, int(e["eid"]), "incapacitated")
		if str(state.creature(target_id).get("shape", "")) != "" and not Creature.has_effect(state.creature(target_id), "polymorphed"):
			emit(state, ctx, EventTypes.SHAPE_CHANGED, {"creature_id": target_id, "form": "", "name": "", "fields": {}})
	if cond == "exhaustion" and int(d["level"]) >= 6:
		die(state, ctx, target_id, "exhaustion")
	if cond == "prone" or (cond == "unconscious" and t.has("mount")):
		Riding.on_prone(self, state, ctx, target_id)
	return true


func remove_condition(state: CombatState, ctx: ResolutionContext, target_id: String, cond: String, reason: String = "") -> void:
	var gone := Conditions.get_entry(state.creature(target_id), cond)
	if gone.is_empty():
		return
	emit(state, ctx, EventTypes.CONDITION_REMOVED, {"target_id": target_id, "condition": cond, "reason": reason})
	# Stavy, které trvají jen „dokud trvá sevření“ (Constrict, Engulf…), končí s ním.
	for o in state.creature(target_id).get("conditions", []).duplicate():
		if str(o.get("with", "")) == cond and str(o.get("source", "")) == str(gone.get("source", "")):
			emit(state, ctx, EventTypes.CONDITION_REMOVED, {"target_id": target_id, "condition": o["id"], "reason": reason})


func spend(state: CombatState, ctx: ResolutionContext, cid: String, res: String, amount: int = 1) -> void:
	var c := state.creature(cid)
	var before := resource_value(c, res)
	emit(state, ctx, EventTypes.RESOURCE_SPENT, {"creature_id": cid, "resource": res, "amount": amount,
		"before": before, "after": maxi(0, before - amount)})
	if (res == "action" or res == "bonus") and state.current_id() == cid:
		one_thing(state, ctx, cid, res)


func one_thing(state: CombatState, ctx: ResolutionContext, cid: String, did: String) -> void:
	# Slow: v tahu jen akce, nebo bonusová akce. Abjure Foes: jen jedno z pohybu, akce a bonusové akce.
	var c := state.creature(cid)
	var abjured := str(Conditions.get_entry(c, "frightened").get("tag", "")) == "abjured"
	if not abjured and (did == "move_left" or not Creature.has_effect(c, "slow")):
		return
	for r in ["action", "bonus", "move_left"]:
		if r != did and (abjured or r != "move_left") and int(c.get("turn", {}).get(r, 0)) > 0:
			restore(state, ctx, cid, r, 0)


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


func die(state: CombatState, ctx: ResolutionContext, cid: String, reason: String) -> void:
	# Smrt: koncentrace (a s ní oblasti a efekty na ostatních) končí, zvířecí podoba také.
	end_concentration(state, ctx, cid, "death")
	if str(state.creature(cid).get("shape", "")) != "":
		emit(state, ctx, EventTypes.SHAPE_CHANGED, {"creature_id": cid, "form": "", "name": "", "fields": {}})
	emit(state, ctx, EventTypes.DIED, {"creature_id": cid, "reason": reason})
	MoveAction.check_grapples(self, state, ctx)
	Riding.on_death(self, state, ctx, cid)


func end_concentration(state: CombatState, ctx: ResolutionContext, cid: String, reason: String) -> void:
	var c := state.creature(cid)
	if c.is_empty() or c.get("concentration", {}).is_empty():
		return
	var spell_id: String = c["concentration"].get("spell_id", "")
	var tired: Array = []
	# Odstraň všechny efekty, které na koncentraci závisí (na libovolném tvoru).
	for o in state.creatures():
		for e in o.get("effects", []).duplicate():
			var en: Dictionary = e.get("ends", {})
			if en.get("type", "") == "concentration" and en.get("of", "") == cid:
				if str(e.get("kind", "")) == "haste":
					tired.append(o["id"])
				remove_effect(state, ctx, o["id"], int(e["eid"]), "concentration")
		for cond in o.get("conditions", []).duplicate():
			var enc: Dictionary = cond.get("ends", {})
			if enc.get("type", "") == "concentration" and enc.get("of", "") == cid:
				remove_condition(state, ctx, o["id"], cond["id"], "concentration")
	for z in Zones.all(state).duplicate():
		if str(z.get("ends", {}).get("type", "")) == "concentration" and str(z["ends"].get("of", "")) == cid:
			emit(state, ctx, EventTypes.ZONE_REMOVED, {"zone_id": z["id"], "name": z["name"], "reason": "concentration"})
	emit(state, ctx, EventTypes.CONCENTRATION_ENDED, {"creature_id": cid, "spell_id": spell_id, "reason": reason})
	SpellEffects.dismiss(self, state, ctx, cid, spell_id)
	for hid in tired:
		_lethargy(state, ctx, hid)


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
		"class":
			return ClassActions.exec(self, state, ctx, step)
		"ride":
			return Riding.exec(self, state, ctx, step)
		"ward":
			return Wards.exec(self, state, ctx, step)
		"mon":
			return MonsterTraits.exec(self, state, ctx, step)
		"fx":
			return SpellEffects.exec(self, state, ctx, step)
		"leg":
			return LegendaryActions.exec(self, state, ctx, step)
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
			for f in ["remarkable_athlete", "feral_instinct"]:
				if Creature.has_feature(c, f):
					adv = true
					reasons.append(str(f).capitalize())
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
			Wards.refresh_bonds(self, state, ctx)
			var order2: Array = state.data.get("order", [])
			var idx := int(step.get("index", 0))
			if idx < 0 or idx >= order2.size():
				return CONT
			var cid2: String = order2[idx]
			var c2 := state.creature(cid2)
			var move := Creature.current_speed(c2)
			_turn_edge = true
			emit(state, ctx, EventTypes.TURN_STARTED, {"creature_id": cid2, "turn_index": idx,
				"turn_id": state.turn_id() + 1, "round": int(state.data.get("round", 1)), "move": move,
				"turns_taken": int(c2.get("turns_taken", 0)) + 1})
			expire(state, ctx, "start_of_turn", cid2)
			_regenerate(state, ctx, cid2)
			_recharge(state, ctx, cid2)
			LegendaryActions.refresh(self, state, ctx, cid2)
			var starts := _turn_start_effects(state, ctx, cid2)
			var ride := Riding.mount_of(state, c2)
			if not ride.is_empty() and Riding.is_controlled(state, ride):
				starts.append_array(Riding.ready(self, state, ctx, ride["id"], true))
			# Rychlost se mohla změnit vypršením efektů – přepočítej.
			_turn_edge = false
			var c3 := state.creature(cid2)
			var move2 := Creature.current_speed(c3)
			if move2 != move:
				restore(state, ctx, cid2, "move_left", move2)
				restore(state, ctx, cid2, "move_total", move2)
			if Creature.is_dead(c3):
				ctx.push_front([{"op": "turn.end", "cid": cid2, "auto": true}])
			elif Creature.is_down(c3) and not state.spell_aura(c3, "aura_of_life").is_empty():
				ctx.push_front([{"op": "heal.apply", "target": cid2, "amount": 1, "source": cid2, "reason": "Aura of Life"}])
			elif Creature.is_down(c3) and str(c3.get("kind", "")) == "pc" and not bool(c3.get("death", {}).get("stable", false)):
				ctx.push_front([{"op": "death.save", "cid": cid2}])
			elif starts.size() > 0:
				ctx.push_front(starts)
			return CONT
		"turn.end":
			var cid3: String = step["cid"]
			if state.current_id() != cid3:
				return CONT
			# Opakovaná záchrana na konci tahu (např. Hold Person): úspěch stav ukončí.
			var ride3 := Riding.mount_of(state, state.creature(cid3))
			var with_ride := not ride3.is_empty() and int(ride3.get("rode_turn", -1)) == state.turn_id() and bool(ride3.get("rode_full", false))
			if not bool(step.get("_saves_done", false)):
				_turn_end_features(state, ctx, cid3)
				var saves: Array = _end_saves(state, state.creature(cid3))
				if with_ride:
					saves.append_array(_end_saves(state, ride3))
				if saves.size() > 0:
					var again: Dictionary = step.duplicate(true)
					again["_saves_done"] = true
					saves.append(again)
					ctx.push_front(saves)
					return CONT
			_turn_edge = true
			expire(state, ctx, "end_of_turn", cid3)
			if with_ride:
				expire(state, ctx, "end_of_turn", ride3["id"])
			_check_rage(state, ctx, cid3)
			_turn_edge = false
			emit(state, ctx, EventTypes.TURN_ENDED, {"creature_id": cid3})
			ctx.push_front(LegendaryActions.after_turn(state, cid3) + [{"op": "turn.advance"}])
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
				if not Creature.is_dead(cc) and not Riding.skips_turn(state, cc):
					break
			ctx.push_front([{"op": "turn.start", "index": i}])
			return CONT
	return CONT


func _turn_end_features(state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	var c := state.creature(cid)
	if not Creature.is_active(c):
		return
	if Creature.has_feature(c, "self_restoration"):
		for cond in ["frightened", "charmed", "poisoned"]:
			if Conditions.has(c, cond):
				remove_condition(state, ctx, cid, cond, "self_restoration")
				emit(state, ctx, EventTypes.NOTE, {"text": "%s: Self-Restoration, konec %s." % [c.get("name", ""), Conditions.label(cond)]})
				break
	if Creature.has_feature(c, "multiple_heads"):
		MonsterTraits.regrow_heads(self, state, ctx, cid)
	if flag(state, cid, "stealth_attack") and Conditions.has(c, "invisible"):
		# Supreme Sneak: skrytí vydrží, jen když tah skončí aspoň za ¾ krytím.
		for e in state.enemies_of(c):
			if Creature.is_active(e) and state.has_los_between(e, c) and state.cover_between(e, c) < 2:
				remove_condition(state, ctx, cid, "invisible", "attack")
				break


func _end_saves(state: CombatState, me: Dictionary) -> Array:
	# Opakované záchrany, aury a zóny na konci tahu tvora.
	var saves: Array = []
	var cid := str(me.get("id", ""))
	if not Creature.is_dead(me):
		for cond in me.get("conditions", []):
			var rs: Dictionary = cond.get("repeat_save", {})
			if rs.is_empty():
				continue
			var src := state.creature(str(cond.get("source", "")))
			if bool(rs.get("no_los", false)) and not src.is_empty() and state.has_los_between(me, src):
				continue   # Fear: záchrana jen bez výhledu na sesilatele
			var sv := {"op": "save.roll", "cid": cid, "ability": str(rs.get("ability", "wis")), "dc": int(rs.get("dc", 10)),
				"source": str(cond.get("source", "")), "label": "%s (opakovaná záchrana)" % str(rs.get("label", "")), "magic": true,
				"on_success": [{"op": "cond.remove", "target": cid, "condition": cond["id"], "reason": "save"}]}
			if rs.has("on_fail"):
				# Sleep: druhý neúspěch změní stav na horší (Unconscious) a záchrany končí.
				# Petrifying Gaze: Restrained → Petrified. Paralyzing Breath: horší stav se dá dál setřást (again).
				var worse := {}
				if str(rs["on_fail"]) == "unconscious":
					worse["ends_on_damage"] = true
				if bool(rs.get("again", false)):
					worse["repeat_save"] = {"ability": str(rs.get("ability", "wis")), "dc": int(rs.get("dc", 10)), "label": str(rs.get("label", ""))}
				sv["on_fail"] = [{"op": "cond.remove", "target": cid, "condition": cond["id"], "reason": "save"},
					{"op": "cond.add", "target": cid, "condition": str(rs["on_fail"]), "source": str(cond.get("source", "")),
						"ends": cond.get("ends", {}) if str(cond.get("ends", {}).get("type", "")) == "concentration" else {}, "extra": worse}]
			saves.append(sv)
		for ef in me.get("effects", []):
			var rs2: Dictionary = ef.get("repeat_save", {})
			if not rs2.is_empty():
				var again := {"op": "save.roll", "cid": cid, "ability": str(rs2.get("ability", "wis")), "dc": int(rs2.get("dc", 10)),
					"source": str(ef.get("source_id", "")), "label": "%s (opakovaná záchrana)" % str(ef.get("name", "")), "magic": true,
					"on_success": [{"op": "effect.remove", "target": cid, "eid": int(ef["eid"]), "reason": "save"}]}
				if str(rs2.get("dice", "")) != "":
					again["on_fail"] = [{"op": "magic.dice", "kind": "damage", "cid": str(ef.get("source_id", cid)), "target": cid, "spell_id": "", "dice": str(rs2["dice"]),
						"bonus": 0, "damage_type": str(rs2.get("damage_type", "psychic")), "label": str(ef.get("name", ""))}]      # Phantasmal Killer
				saves.append(again)
			if str(ef.get("kind", "")) == "end_turn_damage" and int(ef.get("ends", {}).get("at", 0)) <= int(me.get("turns_taken", 0)):
				saves.append({"op": "magic.dice", "kind": "damage", "cid": str(ef.get("source_id", cid)), "target": cid, "spell_id": "", "dice": str(ef.get("dice", "1d6")),
					"bonus": 0, "damage_type": str(ef.get("damage_type", "acid")), "label": str(ef.get("name", ""))})
		saves.append_array(_aura_steps(state, me))
		if (Creature.has_feature(me, "fire_aura") or me.has("end_aura")) and Creature.is_active(me):
			saves.append({"op": "mon.fire_aura", "cid": cid})
		saves.append_array(Zones.trigger_steps(state, cid, "end"))
	return saves


func _turn_start_effects(state: CombatState, ctx: ResolutionContext, cid: String) -> Array:
	# Účinky na začátku tahu: Heroism (dočasné HP), Haste (akce navíc), hoření a trny (zranění, případně záchrana).
	var c := state.creature(cid)
	var steps: Array = []
	if Creature.is_dead(c):
		return steps
	if Creature.has_effect(c, "haste"):
		restore(state, ctx, cid, "haste", 1)
	if Creature.has_feature(c, "heroic_warrior") and not bool(c.get("inspiration", false)) and Creature.is_active(c):
		restore(state, ctx, cid, "inspiration", 1)
	for cond in ["charmed", "frightened"]:
		if Conditions.has(c, cond) and state.aura_immune(c, cond):
			remove_condition(state, ctx, cid, cond, "aura")      # vešel do Aura of Devotion / Courage
	for e in Creature.effects_of(c, "start_turn_temp"):
		if int(e.get("value", 0)) > int(c.get("temp_hp", 0)):
			emit(state, ctx, EventTypes.TEMP_HP_SET, {"target_id": cid, "temp": int(e["value"]), "before": int(c.get("temp_hp", 0))})
	for e in Creature.effects_of(c, "start_turn_damage"):
		steps.append({"op": "magic.dice", "kind": "damage", "cid": str(e.get("source_id", cid)), "target": cid, "spell_id": "",
			"dice": str(e.get("dice", "1d6")), "bonus": 0, "damage_type": str(e.get("damage_type", "fire")), "label": str(e.get("name", ""))})
		var sv: Dictionary = e.get("save", {})
		if not sv.is_empty():
			steps.append({"op": "save.roll", "cid": cid, "ability": str(sv.get("ability", "con")), "dc": int(sv.get("dc", 10)),
				"source": str(e.get("source_id", "")), "label": str(e.get("name", "")), "magic": true,
				"on_success": [{"op": "effect.remove", "target": cid, "eid": int(e["eid"]), "reason": "save"}]})
	for cond2 in c.get("conditions", []):
		var sdm: Dictionary = cond2.get("start_damage", {})
		if not sdm.is_empty():      # Engulf, Whelm, Spores: zraňuje, dokud stav trvá
			steps.append({"op": "magic.dice", "kind": "damage", "cid": str(cond2.get("source", cid)), "target": cid, "spell_id": "",
				"dice": str(sdm.get("dice", "1d6")), "bonus": 0, "damage_type": str(sdm.get("type", "poison")), "label": str(sdm.get("name", Conditions.label(str(cond2["id"]))))})
	if Creature.has_feature(c, "sunlight_burn") and state.in_sunlight(c):
		steps.append({"op": "dmg.apply", "target": cid, "source": cid, "parts": [{"amount": 20, "type": "radiant"}], "crit": false})
	if Creature.has_effect(c, "confusion"):
		steps.append({"op": "fx.confuse", "cid": cid})
	steps.append_array(Zones.trigger_steps(state, cid, "start"))
	steps.append_array(MonsterTraits.stench_steps(state, c))
	steps.append_array(MonsterTraits.gaze_steps(self, state, ctx, c))
	for e in Creature.effects_of(c, "curse_dodge"):
		steps.append({"op": "save.roll", "cid": cid, "ability": "wis", "dc": int(e.get("dc", 10)), "source": str(e.get("source_id", "")), "label": "Bestow Curse",
			"magic": true, "on_fail": [{"op": "mon.force_dodge", "target": cid}]})
	return steps


func _aura_steps(state: CombatState, c: Dictionary) -> Array:
	# Spirit Guardians: kdo skončí tah v auře nepřítele, hází záchranu proti zranění.
	var out: Array = []
	if not Creature.is_active(c):
		return out
	for o in state.enemies_of(c):
		for e in Creature.effects_of(o, "aura_damage"):
			if state.gap_ft(o, c) <= int(e.get("radius_ft", 15)):
				out.append({"op": "magic.aura_save", "cid": o["id"], "target": c["id"], "dice": str(e.get("dice", "3d8")),
					"damage_type": str(e.get("damage_type", "radiant")), "ability": str(e.get("ability", "wis")), "label": str(e.get("name", ""))})
	return out


func _check_rage(state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	# Rage trvá do konce dalšího tahu; prodlouží ji útok na nepřítele, vynucená záchrana nebo bonusová akce.
	var c := state.creature(cid)
	for e in Creature.effects_of(c, "rage"):
		if int(e.get("started", -1)) != state.turn_id() and not flag(state, cid, "rage_keep"):
			remove_effect(state, ctx, cid, int(e["eid"]), "end")
			emit(state, ctx, EventTypes.NOTE, {"text": "%s: Rage vyprchala." % c.get("name", "")})


func _regenerate(state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	# Regeneration (Troll): na začátku tahu +N HP, pokud ho od minula nezranil oheň/kyselina. Bez regenerace na 0 HP umírá.
	var c := state.creature(cid)
	var rg: Dictionary = c.get("regeneration", {})
	if rg.is_empty() or Creature.is_dead(c):
		return
	if Creature.has_effect(c, "no_regeneration"):
		if Creature.is_down(c):
			die(state, ctx, cid, "hp_zero")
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
		"effect.remove":
			remove_effect(state, ctx, step["target"], int(step["eid"]), str(step.get("reason", "")))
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


func damage_after_defenses(t: Dictionary, amount: int, dtype: String, more_resist: Array = []) -> int:
	# Pořadí 2024: nejdřív úpravy, pak rezistence (polovina dolů), pak zranitelnost (×2). Imunita = 0.
	if amount <= 0:
		return 0
	if dtype == "bond":
		return amount      # sdílené zranění z Warding Bond: „stejně velké“, nic ho nesnižuje
	if t.get("immune", []).has(dtype):
		return 0
	var v := amount
	var resist: bool = t.get("resist", []).has(dtype) or more_resist.has(dtype) or Conditions.has(t, "petrified") or Creature.has_effect(t, "warding_bond")
	if Creature.has_effect(t, "rage") and ["bludgeoning", "piercing", "slashing"].has(dtype):
		resist = true
	for e in Creature.effects_of(t, "resist"):
		if (e.get("types", []) as Array).has(dtype):
			resist = true
	if resist:
		v = int(floor(v / 2.0))
	if t.get("vuln", []).has(dtype):
		v *= 2
	return v


func _resist_die(state: CombatState, ctx: ResolutionContext, t: Dictionary, amount: int, dtype: String) -> int:
	# Resistance (cantrip): zvolený typ zranění −1d4, jednou za tah. Odečítá se před rezistencemi.
	if amount <= 0 or flag(state, t["id"], "resist_die"):
		return amount
	for e in Creature.effects_of(t, "resist_die"):
		if str(e.get("dtype", "")) == dtype:
			var r := mini(amount, dice.roll_die(4))
			set_flag(state, ctx, t["id"], "resist_die")
			emit(state, ctx, EventTypes.NOTE, {"text": "Resistance: %s utrží o %d míň." % [t.get("name", ""), r]})
			return amount - r
	return amount


func _step_damage(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# step: {target, parts: [{amount, type}], source, crit, magic_missile}
	var tid: String = step["target"]
	var t := state.creature(tid)
	if t.is_empty() or Creature.is_dead(t) or Creature.untouchable(t) != "":
		return CONT
	var aura_resist: Array = ["necrotic"] if not state.spell_aura(t, "aura_of_life").is_empty() else []
	if bool(step.get("magic_missile", false)) and (Creature.has_effect(t, "mm_immunity") or Creature.has_feature(t, "magic_missile_immunity")):
		emit(state, ctx, EventTypes.NOTE, {"text": "%s: %s pohltil Magic Missile." % [t.get("name", ""), "Shield" if Creature.has_effect(t, "mm_immunity") else "Brooch of Shielding"]})
		return CONT
	var total := 0
	var types: Array = []
	var by_type := {}
	var soaked := 0
	for p in step.get("parts", []):
		var dt: String = p.get("type", "")
		if (t.get("absorb", []) as Array).has(dt):
			soaked += int(p.get("amount", 0))      # Lightning / Acid / Fire Absorption: místo zranění se léčí
			continue
		var v := damage_after_defenses(t, _resist_die(state, ctx, t, int(p.get("amount", 0)), dt), dt, aura_resist)
		if dt == "thunder" and v > 0 and Zones.in_silence(state, t):
			v = 0   # Silence: uvnitř imunita vůči hromu
		total += v
		by_type[dt] = int(by_type.get(dt, 0)) + v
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
	ctx.vars["dealt_by_" + tid] = by_type
	var dtype_label: String = types[0] if types.size() > 0 else (step.get("parts", [{}])[0].get("type", "") if step.get("parts", []).size() > 0 else "")
	var was_down := hp_before <= 0
	# Místo 0 HP zůstane na 1 HP: Death Ward (i při okamžité smrti), Relentless Endurance (Orc), Gift of the Protectors (Warlock).
	var spared := ""
	var guard := {}
	if hp_after == 0 and not was_down:
		if Creature.has_effect(t, "death_ward"):
			spared = "Death Ward"
		elif str(t.get("kind", "")) == "pc" and overflow < int(t.get("hp_max", 1)):
			if Creature.has_feature(t, "relentless_endurance") and resource_value(t, "res:relentless_endurance") > 0:
				spared = "Relentless Endurance"
			else:
				for o in state.creatures():
					if spared == "" and str(o.get("kind", "")) == "pc" and str(o.get("side", "")) == str(t.get("side", "")) \
							and Creature.has_feature(o, "gift_of_the_protectors") and resource_value(o, "res:gift_of_the_protectors") > 0:
						spared = "Gift of the Protectors"
						guard = o
		if spared != "":
			hp_after = 1
	emit(state, ctx, EventTypes.DAMAGE_APPLIED, {"target_id": tid, "source_id": step.get("source", ""),
		"amount": dealt, "damage_type": dtype_label, "types": types, "hp_before": hp_before, "hp_after": hp_after,
		"temp_before": temp_before, "temp_after": temp_after, "crit": bool(step.get("crit", false)),
		"hp_max": int(t.get("hp_max", 0))})
	if spared != "":
		match spared:
			"Death Ward":
				remove_effect(state, ctx, tid, int(Creature.effects_of(state.creature(tid), "death_ward")[0]["eid"]), "used")
			"Relentless Endurance":
				spend(state, ctx, tid, "res:relentless_endurance")
			_:
				spend(state, ctx, str(guard["id"]), "res:gift_of_the_protectors")
		emit(state, ctx, EventTypes.NOTE, {"text": "%s: %s – zůstává na 1 HP!" % [t.get("name", ""), spared]})
	if soaked > 0 and hp_after > 0:
		_step_heal(state, ctx, {"target": tid, "amount": soaked, "source": tid, "reason": "absorb"})
	if dealt <= 0:
		return CONT
	t = state.creature(tid)
	if Creature.has_feature(t, "multiple_heads"):
		MonsterTraits.lose_head(self, state, ctx, tid, dealt, types)
		t = state.creature(tid)
		if Creature.is_dead(t):
			return CONT
	ctx.push_front(Wards.share_damage(t, dealt))
	var by := state.creature(str(step.get("source", "")))
	Wards.after_damage(self, state, ctx, by, tid)
	if Creature.has_feature(by, "rampage") and hp_before > 0 and hp_before * 2 <= int(t.get("hp_max", 1)):
		set_flag(state, ctx, by["id"], "hurt_bloodied")
	for cond in t.get("conditions", []).duplicate():
		if str(cond.get("tag", "")) == "turned" or bool(cond.get("ends_on_damage", false)):
			remove_condition(state, ctx, tid, cond["id"], "damage")
	for e in t.get("effects", []).duplicate():
		if bool(e.get("ends_on_damage", false)) or (str(e.get("kind", "")) == "polymorphed" and temp_before > 0 and temp_after <= 0):
			remove_effect(state, ctx, tid, int(e["eid"]), "damage")
		elif e.has("save_on_damage") and hp_after > 0:
			# Dominate: po každém zranění nová záchrana, úspěch ovládnutí ukončí.
			ctx.push_front([{"op": "save.roll", "cid": tid, "ability": str(e["save_on_damage"].get("ability", "wis")), "dc": int(e["save_on_damage"].get("dc", 10)),
				"source": str(e.get("source_id", "")), "label": str(e.get("name", "")), "magic": true, "on_success": [{"op": "effect.remove", "target": tid, "eid": int(e["eid"]), "reason": "save"}]}])
	t = state.creature(tid)
	var regen: Dictionary = t.get("regeneration", {})
	if not regen.is_empty() and types.any(func(x): return (regen.get("stopped_by", []) as Array).has(x)) \
			and not Creature.has_effect(t, "no_regeneration"):
		add_effect(state, ctx, tid, "no_regeneration", {"name": "Bez regenerace", "source_id": str(step.get("source", "")),
			"ends": ends_end_next(state, tid)})
	if hp_after > 0:
		if Creature.has_feature(t, "displacement") and not Creature.has_effect(t, "displacement_off"):
			add_effect(state, ctx, tid, "displacement_off", {"name": "", "source_id": tid, "ends": ends_start_next(state, tid)})
		if not t.get("concentration", {}).is_empty():
			ctx.push_front([{"op": "conc.check", "cid": tid, "dc": mini(30, maxi(10, int(floor(dealt / 2.0))))}])
		return CONT
	# --- HP 0 ---
	if str(t.get("kind", "")) != "pc":
		# Undead Fortitude (Zombie): záchrana Con DC 5 + zranění, ne pro radiant a kritické zásahy.
		if not was_down and Creature.has_feature(t, "undead_fortitude") and not types.has("radiant") and not bool(step.get("crit", false)):
			ctx.push_front([{"op": "death.fortitude", "cid": tid, "dc": 5 + dealt, "hp_before": hp_before}])
			return CONT
		if not regen.is_empty() and not bool(regen.get("alive_only", false)):
			# Regenerující tvor na 0 HP neumírá hned – rozhodne se na začátku jeho tahu.
			if not was_down:
				end_concentration(state, ctx, tid, "incapacitated")
				emit(state, ctx, EventTypes.DROPPED_TO_ZERO, {"creature_id": tid, "failures": 0})
				add_condition(state, ctx, tid, "unconscious", str(step.get("source", "")), {}, {"tag": "dying"})
			return CONT
		_monster_down(state, ctx, tid)
		_dark_ones_blessing(state, ctx, tid, str(step.get("source", "")))
		return CONT
	# Postava
	if was_down:
		if overflow >= int(t.get("hp_max", 1)) or rest >= int(t.get("hp_max", 1)):
			die(state, ctx, tid, "massive_damage")
			return CONT
		var fails := int(t.get("death", {}).get("f", 0)) + (2 if bool(step.get("crit", false)) else 1)
		if fails >= 3:
			emit(state, ctx, EventTypes.DEATH_SAVE_RECORDED, {"creature_id": tid, "successes": int(t["death"].get("s", 0)), "failures": 3, "from_damage": true})
			die(state, ctx, tid, "death_saves")
		else:
			emit(state, ctx, EventTypes.DEATH_SAVE_RECORDED, {"creature_id": tid, "successes": int(t["death"].get("s", 0)),
				"failures": fails, "from_damage": true, "stable": false})
			if bool(t.get("death", {}).get("stable", false)):
				emit(state, ctx, EventTypes.DM_OVERRIDE, {"what": "death", "target_id": tid, "before": t["death"],
					"after": {"s": 0, "f": fails, "stable": false, "dead": false}, "auto": true})
		return CONT
	if overflow >= int(t.get("hp_max", 1)):
		die(state, ctx, tid, "massive_damage")
		end_concentration(state, ctx, tid, "death")
		return CONT
	emit(state, ctx, EventTypes.DROPPED_TO_ZERO, {"creature_id": tid, "failures": 0})
	add_condition(state, ctx, tid, "unconscious", str(step.get("source", "")), {}, {"tag": "dying"})
	if not Conditions.has(state.creature(tid), "prone"):
		add_condition(state, ctx, tid, "prone", str(step.get("source", "")))
	return CONT


func _dark_ones_blessing(state: CombatState, ctx: ResolutionContext, dead_id: String, killer: String) -> void:
	# Fiend Patron: kdo srazí nepřítele na 0 HP (nebo stojí do 10 stop od něj), dostane dočasné HP = Cha + úroveň.
	var dead := state.creature(dead_id)
	for c in state.creatures():
		if not Creature.has_feature(c, "dark_ones_blessing") or not Creature.is_active(c) or not Creature.is_hostile(c, dead):
			continue
		if c["id"] == killer or state.gap_ft(c, dead) <= 10:
			var amt := maxi(1, Creature.amod(c, "cha") + int(c.get("level", 1)))
			if amt > int(c.get("temp_hp", 0)):
				emit(state, ctx, EventTypes.TEMP_HP_SET, {"target_id": c["id"], "temp": amt, "before": int(c.get("temp_hp", 0))})


func _monster_down(state: CombatState, ctx: ResolutionContext, tid: String) -> void:
	if bool(state.setting("knockout_monsters", false)):
		emit(state, ctx, EventTypes.DROPPED_TO_ZERO, {"creature_id": tid, "failures": 0})
		add_condition(state, ctx, tid, "unconscious", "", {}, {"tag": "dying"})
		return
	die(state, ctx, tid, "hp_zero")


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
	if Creature.has_effect(t, "no_healing") or Creature.has_feature(t, "swarm"):
		return CONT      # hejno se léčit nedá
	var before := int(t.get("hp", 0))
	var after := mini(int(t.get("hp_max", 0)), before + maxi(0, int(step.get("amount", 0))))
	emit(state, ctx, EventTypes.HEALED, {"target_id": tid, "amount": after - before, "hp_before": before, "hp_after": after,
		"source_id": step.get("source", ""), "reason": step.get("reason", "")})
	if after > before:
		for e in t.get("effects", []).duplicate():
			if bool(e.get("ends_on_heal", false)):      # Infernal Wound: léčení ránu zavře
				remove_effect(state, ctx, tid, int(e["eid"]), "healed")
	if before <= 0 and after > 0:
		emit(state, ctx, EventTypes.REVIVED, {"creature_id": tid, "hp_after": after})
		var tt := state.creature(tid)
		for cond in tt.get("conditions", []).duplicate():
			if cond.get("id", "") == "unconscious" and str(cond.get("tag", "")) == "dying":
				remove_condition(state, ctx, tid, "unconscious", "healed")
	return CONT


func save_mode(state: CombatState, c: Dictionary, ability: String, vs_condition: String = "", magic: bool = false, step: Dictionary = {}) -> Dictionary:
	var adv := bool(step.get("adv", false))
	var dis := bool(step.get("dis", false))
	var reasons: Array = []
	if adv:
		reasons.append("výhoda")
	if dis:
		reasons.append("nevýhoda")
	if ability == "dex" and Creature.has_feature(c, "danger_sense") and not Conditions.is_incapacitated(c):
		adv = true
		reasons.append("Danger Sense")
	if ability == "str" and Creature.has_effect(c, "rage"):
		adv = true
		reasons.append("Rage")
	if state.sun_hurts(c, true):
		dis = true
		reasons.append("slunce")
	for e in Creature.effects_of(c, "curse_ability"):
		if str(e.get("check_dis", "")) == ability:
			dis = true
			reasons.append("Bestow Curse")
	for e in Creature.effects_of(c, "save_dis"):
		if str(e.get("ability", "")) == ability:
			dis = true
			reasons.append(str(e.get("name", "nevýhoda")))
	for e in Creature.effects_of(c, "save_adv_vs"):
		if vs_condition != "" and str(e.get("condition", "")) == vs_condition:
			adv = true
			reasons.append(str(e.get("name", "výhoda")))
	if ability == "str" and Creature.has_effect(c, "enlarge"):
		adv = true
		reasons.append("Enlarge")
	if ability == "str" and Creature.has_effect(c, "reduce"):
		dis = true
		reasons.append("Reduce")
	if ability == "str" and Creature.has_effect(c, "str_dis"):
		dis = true
		reasons.append("Ray of Enfeeblement")
	if ["int", "wis", "cha"].has(ability) and Creature.has_feature(c, "gnomish_cunning"):
		adv = true
		reasons.append("Gnomish Cunning")
	if str(step.get("label", "")) == "Koncentrace" and bool(c.get("concentration", {}).get("extended", false)):
		adv = true
		reasons.append("Extended Spell")
	if str(step.get("label", "")) == "Koncentrace" and Creature.has_feature(c, "eldritch_mind"):
		adv = true
		reasons.append("Eldritch Mind")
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
	# Bless (+1d4) a Bane (−1d4): stejné kouzlo se neskládá.
	var out: Array = []
	if Creature.has_effect(c, "bless"):
		out.append(4)
	if Creature.has_effect(c, "bane"):
		out.append(4)
	return out


func bless_total(c: Dictionary, res: Array, from: int) -> int:
	var v := 0
	var i := from
	if Creature.has_effect(c, "bless") and i < res.size():
		v += int(res[i])
		i += 1
	if Creature.has_effect(c, "bane") and i < res.size():
		v -= int(res[i])
	return v


func _step_save(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# step: {cid, ability, dc, source, label, vs_condition, cover, ignore_cover, on_fail: [steps], on_success: [steps], key}
	var cid: String = step["cid"]
	var c := state.creature(cid)
	if c.is_empty() or Creature.is_dead(c):
		return CONT
	var ability: String = step["ability"]
	var dc := int(step["dc"])
	var auto_fail := Conditions.auto_fail_save(c, ability)
	var m := save_mode(state, c, ability, str(step.get("vs_condition", "")), bool(step.get("magic", false)), step)
	var mode: String = m["mode"]
	var sides: Array = [] if auto_fail else ([20] if Dice.d20_count(mode) == 1 else [20, 20])
	if not auto_fail:
		sides.append_array(_bless_sides(c))
	var res = roll_cached(state, ctx, step, "r", cid, sides, "Záchrana %s" % ability.to_upper())
	if res == null:
		return PAUSE
	var success := false
	var total := 0
	var kept := 0
	if not auto_fail:
		var d20s: Array = res.slice(0, Dice.d20_count(mode))
		kept = Dice.pick_d20(d20s, mode)
		if kept == 1 and Creature.has_feature(c, "luck"):
			if not step.has("_luck"):
				step["_luck"] = dice.roll_die(20)
			kept = int(step["_luck"])
		var bless := bless_total(c, res, Dice.d20_count(mode))
		var bonus := Creature.save_bonus(c, ability) + Conditions.d20_penalty(c) + (1 if Creature.has_effect(c, "warding_bond") else 0)
		if ability == "dex" and Creature.has_effect(c, "slow"):
			bonus -= 2
		var aura := state.protection_aura(c)
		if aura > 0:
			bonus += aura
			(m["reasons"] as Array).append("Aura of Protection +%d" % aura)
		var cov := 0 if bool(step.get("ignore_cover", false)) else (TacticalGrid.cover_bonus(int(step.get("cover", 0))) if ability == "dex" else 0)
		total = kept + bonus + bless + cov
		success = total >= dc
		if not step.has("_rolled"):
			step["_rolled"] = true
			emit_roll(state, ctx, step, "r", {"roller_id": cid, "kind": "save", "ability": ability, "dice": "%dd20" % d20s.size(),
				"results": res, "kept": [kept], "modifier": bonus + cov, "bless": bless, "total": total, "adv": mode,
				"reasons": m["reasons"], "dc": dc, "label": step.get("label", "")})
		if not success:
			var ins := inspiration_bonus(state, ctx, step, cid, dc - total, "záchranu")
			if ins == PAUSED_BONUS:
				return PAUSE
			total += ins
			success = total >= dc
	if not success:
		var help := _save_rescue(state, ctx, step, c, (dc - total) if not auto_fail else 99, kept, mode)
		if help == PAUSED_BONUS:
			return PAUSE
		total += help if not auto_fail else 0
		success = help >= 99 or (not auto_fail and total >= dc)
	emit(state, ctx, EventTypes.SAVE_RESOLVED, {"creature_id": cid, "ability": ability, "success": success, "dc": dc,
		"total": total, "auto_fail": auto_fail, "label": step.get("label", ""), "source_id": step.get("source", "")})
	if step.has("key"):
		ctx.vars[str(step["key"])] = success
	var follow: Array = step.get("on_success" if success else "on_fail", [])
	if follow.size() > 0:
		ctx.push_front(follow.duplicate(true))
	return CONT


const PAUSED_BONUS := -999


func offer(state: CombatState, ctx: ResolutionContext, step: Dictionary, key: String, cid: String, title: String, text: String) -> int:
	# Výzva ano/ne uprostřed kroku: 1 = ano, 0 = ne, PAUSED_BONUS = čeká se. Odpověď si krok pamatuje (může se opakovat).
	if step.has("_of_" + key):
		return int(step["_of_" + key])
	if not bool(step.get("_ask_" + key, false)):
		step["_ask_" + key] = true
		ask(state, ctx, key, cid, {"title": title, "text": text})
		return PAUSED_BONUS
	step["_of_" + key] = 1 if str(take_answer(ctx).get("choice", "no")) == "yes" else 0
	return int(step["_of_" + key])


func own_luck(state: CombatState, ctx: ResolutionContext, step: Dictionary, c: Dictionary, missing: int, what: String) -> int:
	# Dark One's Own Luck (Warlock, Fiend 6): +1d10 k neúspěšné záchraně nebo ověření, dokud může pomoct.
	if step.has("_v_luck"):
		return int(step["_v_luck"])
	if missing <= 0 or missing > 10 or not Creature.has_feature(c, "dark_ones_own_luck") or resource_value(c, "res:dark_ones_own_luck") <= 0:
		return 0
	var ok := offer(state, ctx, step, "dark_luck", c["id"], "Dark One's Own Luck?", "%s: na %s chybí %d. Přidat 1d10? Zbývá %d×." % [
		c.get("name", ""), what, missing, resource_value(c, "res:dark_ones_own_luck")])
	if ok <= 0:
		return ok
	spend(state, ctx, c["id"], "res:dark_ones_own_luck")
	step["_v_luck"] = dice.roll_die(10)
	emit(state, ctx, EventTypes.NOTE, {"text": "%s: Dark One's Own Luck 1d10 [%d]." % [c.get("name", ""), int(step["_v_luck"])]})
	return int(step["_v_luck"])


func _save_rescue(state: CombatState, ctx: ResolutionContext, step: Dictionary, c: Dictionary, missing: int, kept: int, mode: String) -> int:
	# Co ještě může zachránit neúspěšnou záchranu. Vrací, o kolik se výsledek zlepšil (99 = rovnou úspěch), nebo PAUSED_BONUS.
	# missing 99 = automatický neúspěch bez hodu, ten změní jen Legendary Resistance.
	var cid := str(c["id"])
	var label := str(step.get("label", ""))
	if resource_value(c, "res:legendary_resistance") > 0:
		var lr := offer(state, ctx, step, "legendary_resistance", cid, "Legendary Resistance?", "%s: záchrana %s nevyšla%s. Změnit ji na úspěch? Zbývá %d×." % [
			c.get("name", ""), str(step["ability"]).to_upper(), " (%s)" % label if label != "" else "", resource_value(c, "res:legendary_resistance")])
		if lr == PAUSED_BONUS:
			return lr
		if lr == 1:
			spend(state, ctx, cid, "res:legendary_resistance")
			emit(state, ctx, EventTypes.NOTE, {"text": "%s: Legendary Resistance – záchrana se mění na úspěch." % c.get("name", "")})
			return 99
	if missing >= 99:
		return 0
	var luck := own_luck(state, ctx, step, c, missing, "záchranu")
	if luck == PAUSED_BONUS or luck >= missing:
		return luck
	# Přehozy: každý další platí místo předchozího hodu.
	var now := kept
	var plus := 0
	var what := "%s: záchrana %s%s nevyšla o %d." % [c.get("name", ""), str(step["ability"]).to_upper(), " (%s)" % label if label != "" else "", missing - luck]
	if str(c.get("kind", "")) == "pc" and (bool(c.get("inspiration", false)) or step.has("_v_hero")):
		var hi := offer(state, ctx, step, "heroic_inspiration", cid, "Heroic Inspiration?", what + " Přehodit d20 za Heroic Inspiration?")
		if hi == PAUSED_BONUS:
			return hi
		if hi == 1:
			if not step.has("_v_hero"):
				spend(state, ctx, cid, "inspiration")
				var ds: Array = step["r"].slice(0, Dice.d20_count(mode))
				ds[0 if ds.size() == 1 or int(ds[0]) <= int(ds[1]) else 1] = dice.roll_die(20)
				step["_v_hero"] = _rescue_roll(state, ctx, step, cid, "Heroic Inspiration", ds, mode)
			now = int(step["_v_hero"])
			if now - kept + luck >= missing:
				return now - kept + luck
	if Creature.has_feature(c, "indomitable") and (resource_value(c, "res:indomitable") > 0 or step.has("_v_indom")):
		var lvl := int(c.get("level", 1))
		var ind := offer(state, ctx, step, "indomitable", cid, "Indomitable?", what + " Přehodit ji s bonusem +%d?" % lvl)
		if ind == PAUSED_BONUS:
			return ind
		if ind == 1:
			if not step.has("_v_indom"):
				spend(state, ctx, cid, "res:indomitable")
				step["_v_indom"] = _rescue_roll(state, ctx, step, cid, "Indomitable", dice.roll_many([20] if Dice.d20_count(mode) == 1 else [20, 20]), mode)
			now = int(step["_v_indom"])
			plus = lvl
			if now + plus - kept + luck >= missing:
				return now + plus - kept + luck
	if ["charmed", "frightened"].has(str(step.get("vs_condition", ""))):
		for b in state.creatures():
			var key := "countercharm_" + str(b["id"])
			if step.has("_v_" + key):
				now = int(step["_v_" + key])
				plus = 0
				continue
			if not Creature.has_feature(b, "countercharm") or not Creature.has_reaction(b) or not (b["id"] == cid or (Creature.is_ally(b, c) and state.gap_ft(b, c) <= 30)):
				continue
			if step.has("_of_" + key) and int(step["_of_" + key]) == 0:
				continue
			if not bool(step.get("_ask_" + key, false)):
				step["_ask_" + key] = true
				ask(state, ctx, "countercharm", b["id"], {"title": "Countercharm?", "text": what + " Přehodit ji reakcí s výhodou?"})
				return PAUSED_BONUS
			step["_of_" + key] = 1 if str(take_answer(ctx).get("choice", "no")) == "yes" else 0
			if int(step["_of_" + key]) == 0:
				continue
			spend(state, ctx, b["id"], "reaction")
			var cm := "none" if mode == "dis" else "adv"
			step["_v_" + key] = _rescue_roll(state, ctx, step, cid, "Countercharm", dice.roll_many([20] if cm == "none" else [20, 20]), cm)
			now = int(step["_v_" + key])
			plus = 0
			if now - kept + luck >= missing:
				break
	return now + plus - kept + luck


func _rescue_roll(state: CombatState, ctx: ResolutionContext, step: Dictionary, cid: String, label: String, ds: Array, mode: String) -> int:
	var v := Dice.pick_d20(ds, mode)
	emit_roll(state, ctx, step, "rescue", {"roller_id": cid, "kind": "save", "ability": step["ability"], "dice": "%dd20" % ds.size(), "results": ds,
		"kept": [v], "modifier": 0, "total": v, "adv": mode, "reasons": [], "label": label})
	return v


func inspiration_bonus(state: CombatState, ctx: ResolutionContext, step: Dictionary, cid: String, missing: int, what: String) -> int:
	# Bardic Inspiration: po neúspěšném hodu lze přidat kostku od barda, pokud by mohla pomoct.
	var c := state.creature(cid)
	var effs := Creature.effects_of(c, "bardic_inspiration")
	if effs.is_empty() or step.has("_insp"):
		return int(step.get("_insp", 0))
	var die := int(effs[0].get("value", 6))
	if missing > die:
		return 0
	if not bool(step.get("_insp_asked", false)):
		step["_insp_asked"] = true
		ask(state, ctx, "bardic_inspiration", cid, {"title": "Bardic Inspiration?", "text": "%s: na %s chybí %d. Přidat kostku inspirace (d%d)?" % [
			c.get("name", ""), what, missing, die]})
		return PAUSED_BONUS
	var ans := take_answer(ctx)
	var v := 0
	if str(ans.get("choice", "no")) == "yes":
		v = dice.roll_die(die)
		remove_effect(state, ctx, cid, int(effs[0]["eid"]), "used")
		emit(state, ctx, EventTypes.NOTE, {"text": "%s: Bardic Inspiration d%d [%d]." % [c.get("name", ""), die, v]})
	step["_insp"] = v
	return v


func check_mode(state: CombatState, c: Dictionary, skill: String, ability: String = "") -> Dictionary:
	var adv := false
	var dis := false
	var reasons: Array = []
	if state.sun_hurts(c):
		dis = true
		reasons.append("slunce")
	if Conditions.has(c, "poisoned"):
		dis = true
		reasons.append("Poisoned")
	if Conditions.has(c, "frightened"):
		dis = true
		reasons.append("Frightened")
	var ab := ability if ability != "" else str(Ability.SKILLS.get(skill, ""))
	if Creature.has_effect(c, "phantasm"):
		dis = true
		reasons.append("Phantasmal Killer")
	for e in Creature.effects_of(c, "check_adv"):
		if str(e.get("ability", "")) == ab:
			adv = true
			reasons.append("Enhance Ability")
	for e in Creature.effects_of(c, "mark") + Creature.effects_of(c, "curse_ability"):
		if ab != "" and str(e.get("check_dis", "")) == ab:
			dis = true
			reasons.append(str(e.get("name", "kletba")).get_slice(" (", 0))
	if ab == "str" and Creature.has_effect(c, "enlarge"):
		adv = true
		reasons.append("Enlarge")
	if ab == "str" and Creature.has_effect(c, "reduce"):
		dis = true
		reasons.append("Reduce")
	for e in Creature.effects_of(c, "help_check"):
		adv = true
		reasons.append("Help")
	if (skill == "stealth" or skill == "perception") and Creature.has_feature(c, skill + "_advantage"):
		adv = true
		reasons.append("předmět")
	if skill == "stealth" and Creature.has_feature(c, "stealth_disadvantage"):
		dis = true
		reasons.append("zbroj")
	if ab == "str" and (Creature.has_effect(c, "rage") or Creature.has_effect(c, "large_form")):
		adv = true
		reasons.append("Rage" if Creature.has_effect(c, "rage") else "Large Form")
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
	var primal := 0
	if PRIMAL_SKILLS.has(skill) and Creature.has_feature(c, "primal_knowledge") and Creature.has_effect(c, "rage") \
			and Creature.amod(c, "str") - Creature.amod(c, ability) >= -3:
		# Primal Knowledge: v Rage jde ověření Silou (ta má v Rage výhodu, vyplatí se i s o něco horší opravou).
		primal = Creature.amod(c, "str") - Creature.amod(c, ability)
		ability = "str"
	var m := check_mode(state, c, skill, ability)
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
	if kept == 1 and Creature.has_feature(c, "luck"):
		if not step.has("_luck"):
			step["_luck"] = dice.roll_die(20)
		kept = int(step["_luck"])
	if kept < 10 and skill != "" and Creature.has_feature(c, "reliable_talent") and (c.get("skill_prof", []) as Array).has(skill):
		kept = 10
		(m["reasons"] as Array).append("Reliable Talent")
	var extra := 0
	if guidance:
		extra = int(res[res.size() - 1])
	var bonus := (Creature.skill_bonus(c, skill) + primal if skill != "" else Creature.amod(c, ability)) + Conditions.d20_penalty(c)
	if skill == "stealth" and state.in_trace_aura(c):
		bonus += 10
		if not step.has("_rolled"):
			(m["reasons"] as Array).append("Pass without Trace +10")
	var total := kept + bonus + extra
	if step.has("_rolled"):
		total = int(step["_rolled"])      # po výzvě se krok opakuje; Help je už pryč, hod se nepočítá znovu
	var has_dc := step.has("dc")
	var success := (total >= int(step["dc"])) if has_dc else true
	if not step.has("_rolled"):
		step["_rolled"] = total
		_emit_check(state, ctx, step, c, {"skill": skill, "ability": ability, "res": res, "kept": kept, "bonus": bonus, "extra": extra, "total": total, "m": m})
	if has_dc and not success:
		# Neúspěch může zachránit kostka od barda, u Fightera pak Tactical Mind.
		var ins := inspiration_bonus(state, ctx, step, cid, int(step["dc"]) - total, "ověření")
		if ins == PAUSED_BONUS:
			return PAUSE
		total += ins
		var tm := _tactical_mind(state, ctx, step, cid, int(step["dc"]) - total)
		if tm == PAUSED_BONUS:
			return PAUSE
		total += tm
		var dl := own_luck(state, ctx, step, c, int(step["dc"]) - total, "ověření")
		if dl == PAUSED_BONUS:
			return PAUSE
		total += dl
		success = total >= int(step["dc"])
	emit(state, ctx, EventTypes.CHECK_RESOLVED, {"creature_id": cid, "skill": skill, "ability": ability, "total": total,
		"success": success if has_dc else null, "label": step.get("label", "")})
	if step.has("key"):
		ctx.vars[str(step["key"])] = total
	var follow: Array = step.get("on_success" if success else "on_fail", [])
	if follow.size() > 0:
		ctx.push_front(follow.duplicate(true))
	return CONT


const PRIMAL_SKILLS := ["acrobatics", "intimidation", "perception", "stealth", "survival"]


func _tactical_mind(state: CombatState, ctx: ResolutionContext, step: Dictionary, cid: String, missing: int) -> int:
	# Tactical Mind (Fighter 2): neúspěšné ověření +1d10 za Second Wind; když to nepomůže, použití zůstane.
	var c := state.creature(cid)
	if step.has("_tm"):
		return int(step["_tm"])
	if missing <= 0 or missing > 10 or not Creature.has_feature(c, "tactical_mind") or int(c.get("resources", {}).get("second_wind", {}).get("current", 0)) <= 0:
		return 0
	if not bool(step.get("_tm_asked", false)):
		step["_tm_asked"] = true
		ask(state, ctx, "tactical_mind", cid, {"title": "Tactical Mind?", "text": "%s: na ověření chybí %d. Přidat 1d10 za použití Second Wind? Když to nevyjde, použití ti zůstane." % [
			c.get("name", ""), missing]})
		return PAUSED_BONUS
	var v := 0
	if str(take_answer(ctx).get("choice", "no")) == "yes":
		v = dice.roll_die(10)
		if v >= missing:
			spend(state, ctx, cid, "res:second_wind")
		emit(state, ctx, EventTypes.NOTE, {"text": "%s: Tactical Mind 1d10 [%d]%s." % [c.get("name", ""), v, "" if v >= missing else " – nestačí, Second Wind zůstává"]})
	step["_tm"] = v
	return v


func _emit_check(state: CombatState, ctx: ResolutionContext, step: Dictionary, c: Dictionary, r: Dictionary) -> void:
	var cid := str(c["id"])
	var m: Dictionary = r["m"]
	emit_roll(state, ctx, step, "r", {"roller_id": cid, "kind": "check", "skill": r["skill"], "ability": r["ability"],
		"dice": "%dd20" % Dice.d20_count(m["mode"]), "results": r["res"], "kept": [r["kept"]], "modifier": r["bonus"], "bonus_dice": r["extra"],
		"total": r["total"], "adv": m["mode"], "reasons": m["reasons"], "dc": int(step.get("dc", 0)) if step.has("dc") else null,
		"label": step.get("label", "")})
	# Help na ověření se spotřebuje.
	for e in Creature.effects_of(c, "help_check"):
		remove_effect(state, ctx, cid, int(e["eid"]), "used")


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
	if nat == 1 and Creature.has_feature(c, "luck"):
		if not step.has("_luck"):
			step["_luck"] = dice.roll_die(20)
		nat = int(step["_luck"])
	if nat < 10 and Creature.has_feature(c, "life_preservation"):
		nat = 10      # Periapt of Wound Closure
	var bless := bless_total(c, res, 1) + (1 if Creature.has_effect(c, "warding_bond") else 0) + state.protection_aura(c)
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
		die(state, ctx, cid, "death_saves")
	elif s >= 3:
		emit(state, ctx, EventTypes.STABILIZED, {"creature_id": cid, "reason": "death_saves"})
	else:
		emit(state, ctx, EventTypes.DEATH_SAVE_RECORDED, {"creature_id": cid, "successes": s, "failures": f})
	return CONT


# Pomocný krok, který kroky "conc.end" volají přes dispatcher "conc".
func _conc_end_step(state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	end_concentration(state, ctx, step["cid"], "failed_save")
	return CONT
