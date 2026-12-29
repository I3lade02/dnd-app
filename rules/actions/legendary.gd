# legendary.gd – legendární akce: po konci tahu jiného tvora může legendární tvor (drak, upír, aboleth, jednorožec) utratit jednu akci
# ze své zásoby. Ta se mu obnoví na začátku jeho tahu. Ptá se DM (na autopilota odpovídá appka), nejdřív na akci, pak případně na cíl.
# Pole tvora: legendary {uses, options: [{id, name, text, kind: "attack" | "cast", attack, move, spell, self, once, heal}]}
class_name LegendaryActions
extends RefCounted

const CONT := 0
const PAUSE := 1


static func after_turn(state: CombatState, cid: String) -> Array:
	if state.creatures().any(func(c): return c["id"] != cid and not c.get("legendary", {}).is_empty()):
		return [{"op": "leg.offer", "after": cid, "done": []}]
	return []


static func refresh(eng, state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	var c := state.creature(cid)
	if c.get("legendary", {}).is_empty() or Creature.is_dead(c):
		return
	var r: Dictionary = c.get("resources", {}).get("legendary", {})
	if int(r.get("current", 0)) < int(r.get("max", 0)):
		eng.emit(state, ctx, EventTypes.RESOURCE_RESTORED, {"creature_id": cid, "resource": "res:legendary",
			"before": int(r["current"]), "after": int(r["max"])}, "dm")


static func exec(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	match step["op"]:
		"leg.offer":
			return _offer(eng, state, ctx, step)
		"leg.move":
			# Pohyb mimo vlastní tah: na chvíli dostane půlku rychlosti, po chůzi se zbytek zase schová.
			var c := state.creature(str(step["cid"]))
			if not Creature.is_active(c):
				return CONT
			var had := int(c.get("turn", {}).get("move_left", 0))
			eng.restore(state, ctx, c["id"], "move_left", int(step["budget"]))
			ctx.push_front([{"op": "move.walk", "cid": c["id"], "path": step["path"], "asked": []}, {"op": "leg.moved", "cid": c["id"], "left": had}])
		"leg.moved":
			eng.restore(state, ctx, str(step["cid"]), "move_left", int(step["left"]))
		"leg.strike":
			var a := state.creature(str(step["cid"]))
			var t := state.creature(str(step["target"]))
			var atk := Creature.find_attack(a, str(step["attack"]))
			if Creature.is_active(a) and not atk.is_empty() and not t.is_empty() and not Creature.is_dead(t) and state.gap_ft(a, t) <= int(atk.get("reach", 5)):
				ctx.push_front([{"op": "attack.declare", "attacker": a["id"], "target": t["id"], "attack_id": str(step["attack"]), "mode": "free", "variant": "damage"}])
	return CONT


static func _offer(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var cid := str(step.get("cid", ""))
	if cid != "":
		step["cid"] = ""
		var c := state.creature(cid)
		var pick := str(eng.take_answer(ctx).get("choice", "no"))
		var o := option_of(c, pick.get_slice(">", 0))
		if not o.is_empty():
			var ts := targets(eng, state, c, o)
			if pick.contains(">"):
				ts = ts.filter(func(x): return x == pick.get_slice(">", 1))
			elif ts.size() > 1:
				step["cid"] = cid
				return eng.ask(state, ctx, "legendary", cid, {"title": str(o["name"]), "text": "Na koho?",
					"options": ts.map(func(x): return {"id": "%s>%s" % [o["id"], x], "name": str(state.creature(x).get("name", x))})})
			if not ts.is_empty():
				ctx.push_front(_do(eng, state, ctx, c, o, str(ts[0])) + [step])
				return CONT
	for c2 in state.creatures():
		if step["done"].has(c2["id"]) or c2["id"] == str(step["after"]):
			continue
		var opts := options(eng, state, c2)
		if opts.is_empty() or not _worth_asking(state, c2, str(step["after"])):
			continue
		step["done"].append(c2["id"])
		step["cid"] = c2["id"]
		return eng.ask(state, ctx, "legendary", c2["id"], {"title": "Legendární akce – %s" % c2.get("name", ""), "options": opts.map(func(x): return {"id": x["id"], "name": x["name"]}),
			"text": "%s dohrál(a) tah. Zbývá %d legendárních akcí, obnoví se na začátku jeho tahu." % [state.creature(str(step["after"])).get("name", ""),
			int(c2["resources"]["legendary"]["current"])]})
	return CONT


static func _worth_asking(state: CombatState, c: Dictionary, after: String) -> bool:
	# Po tahu vlastního spojence se ptá, jen když by jinak akce do začátku jeho tahu propadly.
	if Creature.is_hostile(c, state.creature(after)):
		return true
	var order: Array = state.data.get("order", [])
	var i := order.find(after)
	var foes := 0
	for k in range(1, order.size()):
		var o := state.creature(str(order[(i + k) % order.size()]))
		if o["id"] == c["id"]:
			break
		if Creature.is_hostile(c, o) and Creature.is_active(o):
			foes += 1
	return foes < int(c["resources"]["legendary"]["current"])


static func option_of(c: Dictionary, id: String) -> Dictionary:
	for o in c.get("legendary", {}).get("options", []):
		if str(o["id"]) == id:
			return o
	return {}


static func options(eng, state: CombatState, c: Dictionary) -> Array:
	# Co teď jde udělat: má zásobu, může jednat, akce „jednou za kolo“ ještě neproběhla a je na koho.
	if c.get("legendary", {}).is_empty() or not Creature.is_active(c) or Conditions.is_incapacitated(c) \
			or int(c.get("resources", {}).get("legendary", {}).get("current", 0)) <= 0:
		return []
	var used: Array = Creature.effects_of(c, "leg_used").map(func(e): return str(e.get("value", "")))
	return c["legendary"]["options"].filter(func(o): return not used.has(str(o["id"])) and not targets(eng, state, c, o).is_empty())


static func targets(eng, state: CombatState, c: Dictionary, o: Dictionary) -> Array:
	if bool(o.get("self", false)):
		return [c["id"]]
	var foes: Array = state.enemies_of(c).filter(func(t): return Creature.is_active(t) and state.can_see(c, t) and Creature.untouchable(t) == "")
	var out: Array = []
	if str(o["kind"]) == "attack":
		for t in foes:
			if not approach(state, c, t, o).is_empty():
				out.append(t["id"])
		return out
	var sp := MagicAction.spell_def(eng, str(o["spell"]))
	var tg: Dictionary = sp.get("target", {})
	var reach := maxi(5, MagicAction.range_ft(sp, c))
	if str(tg.get("mode", "")) == "area" and str(tg.get("origin", "self")) == "self":
		reach = int(tg.get("size_ft", 15))
	if str(tg.get("allow", "")) == "ally":
		foes = [c] + state.allies_of(c).filter(func(t): return Creature.is_active(t))
	for t in foes:
		if (t["id"] == c["id"] or (state.gap_ft(c, t) <= reach and state.cover_between(c, t) < 3)) and MagicAction.needs_ok(sp, c, t):
			out.append(t["id"])
	return out


static func approach(state: CombatState, c: Dictionary, t: Dictionary, o: Dictionary) -> Dictionary:
	# Kudy se k cíli dostat: {path, budget}, prázdná cesta = dosáhne odsud. {} = nedosáhne.
	var reach := int(Creature.find_attack(c, str(o["attack"])).get("reach", 5))
	if state.gap_ft(c, t) <= reach and state.cover_between(c, t) < 3:
		return {"path": [], "budget": 0}
	var budget := int(Creature.current_speed(c) / 2)
	if not bool(o.get("move", false)) or budget <= 0 or c.has("mount"):
		return {}
	var g := state.grid_for(c)
	var cells := g.reachable(Creature.pos(c), budget, Creature.size_cells(c), state.occupancy_for(c), Conditions.has(c, "prone"), Creature.has_feature(c, "incorporeal"))
	var best := Vector2i(-1, -1)
	for x in cells:
		if bool(cells[x]["stop"]) and state.gap_ft_at(c, x, t) <= reach and g.has_los(x, Creature.pos(t)) \
				and (best.x < 0 or [cells[x]["cost"], x.y, x.x] < [cells[best]["cost"], best.y, best.x]):
			best = x
	return {} if best.x < 0 else {"path": TacticalGrid.path_to(cells, best).map(func(x): return [x.x, x.y]), "budget": budget}


static func _do(eng, state: CombatState, ctx: ResolutionContext, c: Dictionary, o: Dictionary, tid: String) -> Array:
	var cid := str(c["id"])
	eng.spend(state, ctx, cid, "res:legendary")
	if bool(o.get("once", false)):
		eng.add_effect(state, ctx, cid, "leg_used", {"name": "", "value": str(o["id"]), "source_id": cid, "ends": eng.ends_start_next(state, cid)})
	eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: legendární akce – %s." % [c.get("name", ""), o["name"]]})
	var out: Array = []
	if str(o["kind"]) == "attack":
		var way := approach(state, c, state.creature(tid), o)
		if not way.get("path", []).is_empty():
			out.append({"op": "leg.move", "cid": cid, "path": way["path"], "budget": way["budget"]})
		out.append({"op": "leg.strike", "cid": cid, "target": tid, "attack": str(o["attack"])})
		return out
	var sp := MagicAction.spell_def(eng, str(o["spell"]))
	var act := {"type": "cast", "spell_id": str(o["spell"]), "free": true}
	if str(sp.get("target", {}).get("mode", "")) == "area":
		act["point"] = state.creature(tid).get("pos", [0, 0]).duplicate()
	else:
		act["targets"] = [tid]
	ctx.vars.erase("countered")
	ctx.vars.erase("warded")
	out.append({"op": "magic.counter", "cid": cid, "action": act})
	out.append({"op": "magic.cast", "cid": cid, "action": act, "legendary": true})
	if str(o.get("heal", "")) != "":
		out.append({"op": "magic.dice", "kind": "heal", "cid": cid, "target": cid, "spell_id": "", "dice": str(o["heal"]), "bonus": 0, "label": str(o["name"])})
	return out


# --- Autopilot --------------------------------------------------------------------------------

static func best(eng, state: CombatState, c: Dictionary, opts: Array) -> String:
	# Nejcennější z nabízených voleb ("akce" nebo "akce>cíl").
	var pick := "no"
	var top := 0.0
	for x in opts:
		var o := option_of(c, str(x["id"]).get_slice(">", 0))
		if o.is_empty():
			continue
		var ts: Array = [str(x["id"]).get_slice(">", 1)] if str(x["id"]).contains(">") else targets(eng, state, c, o)
		for tid in ts:
			var v := _value(eng, state, c, o, state.creature(str(tid)))
			if v > top:
				top = v
				pick = str(x["id"])
	return pick


static func _value(eng, state: CombatState, c: Dictionary, o: Dictionary, t: Dictionary) -> float:
	if str(o["kind"]) == "attack":
		return Autopilot.attack_value(eng, state, c, t, Creature.find_attack(c, str(o["attack"]))) + 0.5
	var sp := MagicAction.spell_def(eng, str(o["spell"]))
	var slot := MagicAction.cast_level(c, sp, {"free": true})
	if t["id"] == c["id"] or not Creature.is_hostile(c, t):
		return 1.0 if t["id"] == c["id"] else 0.5
	if str(sp.get("target", {}).get("mode", "")) != "area":
		return Autopilot.effects_value(eng, state, c, t, sp.get("effects", []), sp, slot)
	var sum := 0.0
	for id in MagicAction.creatures_in_cells(state, MagicAction.area_cells_for(state, c, sp, t["pos"], slot), str(c["id"])):
		var x := state.creature(id)
		if Creature.is_active(x):
			sum += Autopilot.effects_value(eng, state, c, x, sp.get("effects", []), sp, slot) * (-1.5 if Creature.is_ally(c, x) else 1.0)
	return sum
