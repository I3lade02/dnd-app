# monster_traits.gd – vlastnosti ze statblocků, které dřív hlídal DM: smrad (Ghast), ohnivá aura a hoření (Fire Elemental),
# vysávání Síly (Shadow), kletba mumie, prohození se spojencem (Goblin Boss), kousnutí po sražení (Allosaurus).
class_name MonsterTraits
extends RefCounted

const CONT := 0
const PAUSE := 1
const CURSES := ["bestow_curse", "hex"]      # kouzla, která jsou kletbou (ruší je Remove Curse)


static func exec(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	match step["op"]:
		"mon.fire_aura":
			return _fire_aura(eng, state, ctx, step)
		"mon.ignite":
			ignite(eng, state, ctx, str(step["target"]), str(step.get("source", "")))
		"mon.drain_str":
			_drain_str(eng, state, ctx, step)
		"mon.curse":
			_curse(eng, state, ctx, step)
		"mon.lift_curse":
			for e in state.creature(str(step["target"])).get("effects", []).duplicate():
				if bool(e.get("curse", false)) or CURSES.has(str(e.get("spell_id", ""))):
					eng.remove_effect(state, ctx, str(step["target"]), int(e["eid"]), "remove_curse")
		"mon.force_dodge":
			# Bestow Curse: tenhle tah tvor promarní akcí Dodge.
			var fc := state.creature(str(step["target"]))
			if int(fc.get("turn", {}).get("action", 0)) > 0:
				eng.spend(state, ctx, fc["id"], "action")
				eng.add_effect(state, ctx, fc["id"], "dodge", {"name": "Dodge", "source_id": fc["id"], "ends": eng.ends_start_next(state, fc["id"])})
				eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: kletba ho nutí jen uhýbat (Dodge)." % fc.get("name", "")})
		"mon.form":
			_form(eng, state, ctx, step)
		"mon.follow_up":
			# Allosaurus: cíl sražený rozběhem dostane hned ještě kousnutí.
			var t := state.creature(str(step["target"]))
			if Conditions.has(t, "prone") and not Creature.is_dead(t):
				ctx.push_front([{"op": "attack.declare", "attacker": step["attacker"], "target": t["id"], "attack_id": step["attack_id"],
					"mode": "free", "variant": "damage"}])
	return CONT


static func _form(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> void:
	# Shape-Shift (Imp, Quasit): mění se jen vzhled a rychlost. Nová podoba nejdřív zruší tu starou.
	var c := state.creature(str(step["target"]))
	var form := str(step.get("form", ""))
	if c.is_empty() or (form == "" and str(c.get("shape", "")) == ""):
		return
	if str(c.get("shape", "")) != "":
		eng.emit(state, ctx, EventTypes.SHAPE_CHANGED, {"creature_id": c["id"], "form": "", "name": "", "fields": {}})
	if form != "":
		eng.emit(state, ctx, EventTypes.SHAPE_CHANGED, {"creature_id": c["id"], "form": form, "name": str(step.get("fields", {}).get("name", form)),
			"fields": step.get("fields", {}).duplicate(true)})


# --- Stench -----------------------------------------------------------------------------------

static func stench_steps(state: CombatState, c: Dictionary) -> Array:
	# Kdo začne tah do 5 stop od zdroje, hází CON; úspěch znamená, že mu smrad tohohle tvora už nevadí.
	var out: Array = []
	if not Creature.is_active(c) or Conditions.is_immune(c, "poisoned"):
		return out
	# Pole stench {dc, ft, repeat}: Hezrou má silnější smrad a úspěch před ním nechrání napořád.
	for o in state.creatures():
		if o["id"] == c["id"] or not Creature.has_feature(o, "stench") or not Creature.is_active(o) or state.gap_ft(o, c) > int(o.get("stench", {}).get("ft", 5)):
			continue
		if Creature.effects_of(c, "stench_immune").any(func(e): return str(e.get("source_id", "")) == str(o["id"])):
			continue
		out.append({"op": "save.roll", "cid": c["id"], "ability": "con", "dc": int(o.get("stench", {}).get("dc", 10)), "source": o["id"], "label": "Stench", "vs_condition": "poisoned", "magic": false,
			"on_fail": [{"op": "cond.add", "target": c["id"], "condition": "poisoned", "source": o["id"],
				"ends": {"type": "start_of_turn", "of": c["id"], "at": int(c.get("turns_taken", 0)) + 1}}],
			"on_success": [] if bool(o.get("stench", {}).get("repeat", false)) else [{"op": "effect.add", "target": c["id"], "kind": "stench_immune", "fields": {"name": "", "source_id": o["id"], "ends": {"type": "long"}}}]})
	return out


static func gaze_steps(eng, state: CombatState, ctx: ResolutionContext, c: Dictionary) -> Array:
	# Unnerving Gaze (Chain Devil): reakcí na začátku tahu nepřítele do 30 stop, který ho vidí. Kdo odolá, má do zítřka klid.
	var out: Array = []
	if not Creature.is_active(c):
		return out
	for o in state.enemies_of(c):
		var g: Dictionary = o.get("gaze", {})
		if g.is_empty() or not Creature.is_active(o) or not Creature.has_reaction(o) or state.gap_ft(o, c) > int(g.get("ft", 30)) \
				or not state.can_see(o, c) or not state.can_see(c, o) or Conditions.is_immune(c, str(g["condition"])) \
				or Creature.effects_of(c, "gaze_immune").any(func(e): return str(e.get("source_id", "")) == str(o["id"])):
			continue
		eng.spend(state, ctx, o["id"], "reaction")
		out.append({"op": "save.roll", "cid": c["id"], "ability": str(g.get("ability", "wis")), "dc": int(g.get("dc", 10)), "source": o["id"], "label": str(g.get("name", "")),
			"vs_condition": str(g["condition"]), "magic": false,
			"on_fail": [{"op": "cond.add", "target": c["id"], "condition": str(g["condition"]), "source": o["id"], "ends": eng.ends_end_this(state, c["id"])}],
			"on_success": [{"op": "effect.add", "target": c["id"], "kind": "gaze_immune", "fields": {"name": "", "source_id": o["id"], "ends": {"type": "long"}}}]})
	return out


# --- Hydra ------------------------------------------------------------------------------------

static func lose_head(eng, state: CombatState, ctx: ResolutionContext, cid: String, dealt: int, types: Array) -> void:
	# 25 a víc zranění za jeden tah = jedna hlava dolů. Oheň zabrání dorůstání do konce jejího dalšího tahu.
	var c := state.creature(cid)
	if types.has("fire") and not Creature.has_effect(c, "heads_burned"):
		eng.add_effect(state, ctx, cid, "heads_burned", {"name": "Vypálené pahýly", "source_id": cid,
			"ends": eng.ends_end_this(state, cid) if state.current_id() == cid else eng.ends_end_next(state, cid)})
	var sum := int(eng.flag_value(state, cid, "head_dmg", 0)) + dealt
	eng.set_flag(state, ctx, cid, "head_dmg", sum)
	if sum < 25 or eng.flag(state, cid, "head_lost"):
		return
	eng.set_flag(state, ctx, cid, "head_lost")
	eng.spend(state, ctx, cid, "res:heads")
	eng.add_effect(state, ctx, cid, "head_lost", {"name": "Useknutá hlava", "source_id": cid, "ends": {"type": "long"}})
	var left := int(state.creature(cid)["resources"]["heads"]["current"])
	eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s přichází o hlavu! Zbývá %d." % [c.get("name", ""), left]})
	if left <= 0 and not Creature.is_dead(state.creature(cid)):
		eng.die(state, ctx, cid, "heads")


static func regrow_heads(eng, state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	# Konec tahu: za každou hlavu ztracenou od minula narostou dvě a +20 HP. Vypálené pahýly nedorostou.
	var c := state.creature(cid)
	var lost := Creature.effects_of(c, "head_lost")
	if lost.is_empty():
		return
	for e in lost.duplicate():
		eng.remove_effect(state, ctx, cid, int(e["eid"]), "end")
	if Creature.has_effect(c, "heads_burned"):
		eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: vypálené hlavy nedorostly." % c.get("name", "")})
		return
	var n := int(c["resources"]["heads"]["current"]) + 2 * lost.size()
	eng.restore(state, ctx, cid, "res:heads", n)
	eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: místo useknuté hlavy narostly dvě! Má jich %d." % [c.get("name", ""), n]})
	ctx.push_front([{"op": "heal.apply", "target": cid, "amount": 20, "source": cid, "reason": "regeneration"}])


# --- Oheň -------------------------------------------------------------------------------------

static func _fire_aura(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Na konci tahu: každý do 10 stop 1d10 ohněm (jeden hod pro všechny) a začne hořet.
	# Pole end_aura {name, dice, type, ft, foes} = jiná aura (Salamander jen na nepřátele, Remorhaz na všechny), bez hoření.
	var c := state.creature(str(step["cid"]))
	if not Creature.is_active(c):
		return CONT
	var own: Dictionary = c.get("end_aura", {})
	var expr := str(own.get("dice", "1d10"))
	var label := str(own.get("name", "Fire Aura"))
	var near: Array = state.creatures().filter(func(o): return o["id"] != c["id"] and not Creature.is_dead(o) and state.gap_ft(c, o) <= int(own.get("ft", 10)) \
		and (not bool(own.get("foes", false)) or Creature.is_hostile(c, o)))
	if near.is_empty():
		return CONT
	var res = eng.roll_cached(state, ctx, step, "r", c["id"], Dice.sides_list(expr), label)
	if res == null:
		return PAUSE
	var total := Dice.sum_with_signs(expr, res)
	eng.emit_roll(state, ctx, step, "r", {"roller_id": c["id"], "kind": "damage", "dice": expr, "results": res, "modifier": 0,
		"total": total, "label": label})
	var next: Array = []
	for o in near:
		next.append({"op": "dmg.apply", "target": o["id"], "source": c["id"], "parts": [{"amount": total, "type": str(own.get("type", "fire"))}], "crit": false})
		if own.is_empty():
			next.append({"op": "mon.ignite", "target": o["id"], "source": c["id"]})
	ctx.push_front(next)
	return CONT


static func ignite(eng, state: CombatState, ctx: ResolutionContext, tid: String, source: String) -> void:
	# Hoření: 1d4 ohněm na začátku každého tahu, dokud ho tvor neuhasí akcí. Nesčítá se.
	var t := state.creature(tid)
	if t.is_empty() or Creature.is_dead(t) or t.get("immune", []).has("fire") or is_burning(t):
		return
	eng.add_effect(state, ctx, tid, "start_turn_damage", {"name": "Hoření", "dice": "1d4", "damage_type": "fire", "burning": true,
		"source_id": source, "ends": {"type": "long"}})


static func is_burning(c: Dictionary) -> bool:
	return Creature.effects_of(c, "start_turn_damage").any(func(e): return bool(e.get("burning", false)))


static func extinguish(eng, state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	# Válení po zemi: tvor je Prone a oheň zhasne.
	eng.add_condition(state, ctx, cid, "prone", cid)
	for e in Creature.effects_of(state.creature(cid), "start_turn_damage"):
		if bool(e.get("burning", false)):
			eng.remove_effect(state, ctx, cid, int(e["eid"]), "extinguished")


# --- Shadow a Mummy -----------------------------------------------------------------------------

static func _drain_str(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> void:
	# Draining Swipe: Síla −1d4 (sčítá se), na nule cíl umírá.
	var t := state.creature(str(step["target"]))
	if t.is_empty() or Creature.is_dead(t):
		return
	var n: int = eng.dice.roll_die(4)
	var before := Creature.str_score(t)
	for e in Creature.effects_of(t, "str_drain"):
		n += int(e.get("value", 0))
		eng.remove_effect(state, ctx, t["id"], int(e["eid"]), "stack")
	eng.add_effect(state, ctx, t["id"], "str_drain", {"name": "Síla −%d" % n, "value": n, "source_id": str(step.get("source", "")), "ends": {"type": "long"}})
	var after := Creature.str_score(state.creature(t["id"]))
	eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: Síla klesá o %d%s" % [t.get("name", ""), before - after, " na nulu a umírá!" if after <= 0 else "."]})
	if after <= 0:
		eng.die(state, ctx, t["id"], "strength_zero")


static func _curse(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> void:
	# Rotting Fist: prokletý se neléčí.
	var t := state.creature(str(step["target"]))
	if t.is_empty() or Creature.is_dead(t) or Creature.effects_of(t, "no_healing").any(func(e): return bool(e.get("curse", false))):
		return
	eng.add_effect(state, ctx, t["id"], "no_healing", {"name": "Kletba mumie", "curse": true, "source_id": str(step.get("source", "")), "ends": {"type": "long"}})


# --- Goblin Boss ----------------------------------------------------------------------------------

static func redirect_allies(state: CombatState, a: Dictionary, t: Dictionary) -> Array:
	# Spojenci, na které může šéf goblinů útok přehodit: Small nebo Medium do 5 stop.
	if not Creature.has_feature(t, "redirect_attack") or not Creature.has_reaction(t) or not state.can_see(t, a) or t.has("mount") or t.has("rider"):
		return []
	return state.allies_of(t).filter(func(o): return o["id"] != a["id"] and Creature.is_active(o) and not o.has("mount") and not o.has("rider") \
		and ["small", "medium"].has(str(o.get("size", "medium"))) and state.gap_ft(o, t) <= 5)


static func redirect(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary, a: Dictionary, t: Dictionary) -> int:
	# Volá se před hodem na útok. Vrací PAUSE, když čeká na odpověď; jinak případně změní cíl kroku.
	var allies := redirect_allies(state, a, t)
	if allies.is_empty():
		return CONT
	if not bool(step.get("_redirect", false)):
		step["_redirect"] = true
		return eng.ask(state, ctx, "redirect", t["id"], {"title": "Redirect Attack?", "options": allies.map(func(o): return {"id": str(o["id"]), "name": str(o.get("name", ""))}),
			"text": "%s útočí na %s. Prohodit se reakcí se spojencem, který útok schytá?" % [a.get("name", ""), t.get("name", "")]})
	var pick := str(eng.take_answer(ctx).get("choice", "no"))
	if not allies.any(func(o): return str(o["id"]) == pick):
		return CONT
	var o := state.creature(pick)
	eng.spend(state, ctx, t["id"], "reaction")
	var tp: Array = t["pos"].duplicate()
	var op: Array = o["pos"].duplicate()
	eng.emit(state, ctx, EventTypes.FORCED_MOVEMENT, {"creature_id": t["id"], "from": tp, "to": op, "reason": "swap"})
	eng.emit(state, ctx, EventTypes.FORCED_MOVEMENT, {"creature_id": o["id"], "from": op, "to": tp, "reason": "swap"})
	eng.emit(state, ctx, EventTypes.NOTE, {"text": "Redirect Attack: útok míří na %s." % o.get("name", "")})
	step["target"] = pick
	return CONT
