# movement.gd – pohyb po mřížce (s kontrolou příležitostných útoků po každém kroku), vstávání z Prone,
# nucený pohyb (Push, Shove, Thunderwave – nevyvolává příležitostné útoky).
class_name MoveAction
extends RefCounted

const CONT := 0
const PAUSE := 1


static func validate(eng, state: CombatState, actor: Dictionary, action: Dictionary) -> String:
	var t: String = action.get("type", "move")
	var turn: Dictionary = actor.get("turn", {})
	if t == "stand_up":
		if not Conditions.has(actor, "prone"):
			return "Tvor neleží."
		var cost := int(ceil(Creature.base_speed(actor) / 2.0))
		if Creature.current_speed(actor) <= 0:
			return "Rychlost je 0."
		if int(turn.get("move_left", 0)) < cost:
			return "Nemáš dost pohybu na vstání (%d ft)." % cost
		return ""
	if Creature.current_speed(actor) <= 0:
		return "Rychlost je 0 – nemůžeš se pohnout."
	var plan := plan_path(state, actor, action)
	if plan.has("error"):
		return plan["error"]
	if int(plan["cost"]) > int(turn.get("move_left", 0)):
		return "Na to nemáš dost pohybu (%d/%d ft)." % [int(plan["cost"]), int(turn.get("move_left", 0))]
	return ""


static func plan_path(state: CombatState, actor: Dictionary, action: Dictionary) -> Dictionary:
	# Vrací {path: [[x,y]...] (bez startu), cost: ft} nebo {error}.
	var g := state.grid_for(actor)
	var start := Creature.pos(actor)
	var n := Creature.size_cells(actor)
	var occ := state.occupancy_for(actor)
	var crawl := Conditions.has(actor, "prone")
	var move_left := int(actor.get("turn", {}).get("move_left", 0))
	var ghost := Creature.has_feature(actor, "incorporeal")
	if action.has("path") and action["path"] is Array and action["path"].size() > 0:
		var cur := start
		var cost := 0
		var out: Array = []
		for p in action["path"]:
			var nxt := TacticalGrid.v2i(p)
			if TacticalGrid.dist_cells(cur, nxt) != 1:
				return {"error": "Neplatná cesta (není souvislá)."}
			var free := g.can_step(cur, nxt, n)
			if not free and not (ghost and g.ghost_step(nxt, n)):
				return {"error": "Cesta vede přes překážku."}
			for dy in n:
				for dx in n:
					if occ.get(Vector2i(nxt.x + dx, nxt.y + dy), "") == "block":
						return {"error": "Cesta vede přes nepřítele."}
			cost += g.step_cost(nxt, n, occ, crawl, not free)
			out.append([nxt.x, nxt.y])
			cur = nxt
		if _ends_in_occupied(occ, cur, n):
			return {"error": "Nemůžeš skončit v prostoru jiného tvora."}
		if ghost and g.in_solid(cur, n):
			return {"error": "Uvnitř skály nebo zdi skončit nejde."}
		return {"path": out, "cost": cost}
	if not action.has("to"):
		return {"error": "Chybí cíl pohybu."}
	var target := TacticalGrid.v2i(action["to"])
	var reach := g.reachable(start, maxi(move_left, 0), n, occ, crawl, ghost)
	if not reach.has(target):
		return {"error": "Tam se nedostaneš."}
	if _ends_in_occupied(occ, target, n):
		return {"error": "Nemůžeš skončit v prostoru jiného tvora."}
	if ghost and g.in_solid(target, n):
		return {"error": "Uvnitř skály nebo zdi skončit nejde."}
	var path := TacticalGrid.path_to(reach, target)
	var outp: Array = []
	for c in path:
		outp.append([c.x, c.y])
	return {"path": outp, "cost": int(reach[target]["cost"])}


static func _ends_in_occupied(occ: Dictionary, cell: Vector2i, n: int) -> bool:
	for dy in n:
		for dx in n:
			if occ.has(Vector2i(cell.x + dx, cell.y + dy)):
				return true
	return false


static func reachable_cells(state: CombatState, actor: Dictionary) -> Dictionary:
	# Pro UI: kam se tvor může přesunout (Vector2i -> cost), jen buňky kde lze zastavit.
	var g := state.grid_for(actor)
	var occ := state.occupancy_for(actor)
	var n := Creature.size_cells(actor)
	var r := g.reachable(Creature.pos(actor), int(actor.get("turn", {}).get("move_left", 0)), n, occ, Conditions.has(actor, "prone"),
		Creature.has_feature(actor, "incorporeal"))
	var out := {}
	for c in r:
		if not _ends_in_occupied(occ, c, n) and not g.in_solid(c, n):
			out[c] = r[c]
	return out


static func begin(eng, state: CombatState, ctx: ResolutionContext) -> void:
	var actor := state.creature(ctx.actor_id)
	if ctx.action.get("type", "") == "stand_up":
		ctx.push_back([{"op": "move.stand", "cid": ctx.actor_id}])
		return
	var plan := plan_path(state, actor, ctx.action)
	if plan.has("error"):
		return
	ctx.push_back([{"op": "move.walk", "cid": ctx.actor_id, "path": plan["path"], "asked": []}])


static func exec(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	match step["op"]:
		"move.walk":
			return _walk(eng, state, ctx, step)
		"move.stand":
			var c := state.creature(step["cid"])
			var cost := int(ceil(Creature.base_speed(c) / 2.0))
			eng.spend(state, ctx, c["id"], "move_left", cost)
			eng.remove_condition(state, ctx, c["id"], "prone", "stand_up")
			eng.emit(state, ctx, EventTypes.ACTION_TAKEN, {"creature_id": c["id"], "action": "stand_up", "name": "Vstává"})
			return CONT
		"move.forced":
			return _forced(eng, state, ctx, step)
	return CONT


static func oa_candidates(eng, state: CombatState, mover: Dictionary, from: Vector2i, to: Vector2i, asked: Array) -> Array:
	# Nepřátelé, jejichž dosah mover opouští krokem from → to a kteří mohou provést příležitostný útok.
	var out: Array = []
	if Creature.has_effect(mover, "disengage") or Creature.has_feature(mover, "flyby"):
		return out
	for e in state.enemies_of(mover):
		if asked.has(e["id"]) or not Creature.is_active(e):
			continue
		if not Creature.has_reaction(e):
			continue
		if Creature.has_effect(e, "no_opportunity_attacks") or Creature.has_effect(e, "indifferent") or Creature.has_feature(e, "no_attacks"):
			continue
		var melee := Creature.melee_attacks(e)
		var reach := Creature.reach_ft(e) if melee.size() > 0 else 5
		var before := state.gap_ft_at(mover, from, e)
		var after := state.gap_ft_at(mover, to, e)
		if before <= reach and after > reach and state.can_see(e, mover) and state.wall_cover_between(e, mover) < 3:
			out.append(e)
	return out


static func _walk(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var cid: String = step["cid"]
	var c := state.creature(cid)
	if c.is_empty() or not Creature.is_active(c):
		return CONT
	if state.current_id() == cid:
		eng.one_thing(state, ctx, cid, "move_left")
	# Pokračování po příležitostném útoku: zastav, pokud mover spadl, byl odstrčen nebo má rychlost 0.
	if step.has("expect"):
		var exp := TacticalGrid.v2i(step["expect"])
		if Creature.pos(c) != exp or Creature.current_speed(c) <= 0 or Conditions.is_incapacitated(c) or (step.has("upright") and Conditions.has(c, "prone")):
			eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s zastavuje pohyb." % c.get("name", "")})
			settle_space(eng, state, ctx, cid)
			return CONT
	# Odpověď na výzvu k příležitostnému útoku.
	if step.has("pending_oa"):
		var rid: String = step["pending_oa"]
		step.erase("pending_oa")
		var ans: Dictionary = eng.take_answer(ctx)
		step["asked"].append(rid)
		if str(ans.get("choice", "no")) == "yes" and Creature.has_reaction(state.creature(rid)):
			var r := state.creature(rid)
			var aid: String = str(ans.get("attack_id", ""))
			if aid == "" or Creature.find_attack(r, aid).is_empty():
				var ml := Creature.melee_attacks(r)
				aid = ml[0]["id"] if ml.size() > 0 else "unarmed"
			var cont := step.duplicate(true)
			cont["expect"] = [Creature.pos(c).x, Creature.pos(c).y]
			var steps := AttackAction.opportunity_steps(rid, cid, aid)
			steps.append(cont)
			ctx.push_front(steps)
			return CONT
	var g := state.grid_for(c)
	var n := Creature.size_cells(c)
	var occ := state.occupancy_for(c)
	var crawl := Conditions.has(c, "prone")
	var cur := Creature.pos(c)
	var segment: Array = []
	var seg_cost := 0
	var thorns := {}      # zóna se zraněním za pohyb (Spike Growth) → počet políček
	var path: Array = step["path"]
	var move_left := int(c.get("turn", {}).get("move_left", 0))
	while path.size() > 0:
		var nxt := TacticalGrid.v2i(path[0])
		var cands := oa_candidates(eng, state, c, cur, nxt, step["asked"])
		if cands.size() > 0:
			var reactor: Dictionary = cands[0]
			var pref := state.oa_pref(str(reactor.get("controller", "dm")))
			if pref == "never":
				step["asked"].append(reactor["id"])
				continue
			# Nejdřív zapiš dosavadní pohyb.
			if segment.size() > 0:
				eng.emit(state, ctx, EventTypes.MOVED, {"creature_id": cid, "path": segment, "cost_ft": seg_cost,
					"move_left": move_left})
				segment = []
				seg_cost = 0
			step["pending_oa"] = reactor["id"]
			if pref == "always":
				ctx.answer = {"choice": "yes"}
				ctx.has_answer = true
				return _walk(eng, state, ctx, step)
			var ml := Creature.melee_attacks(reactor)
			var opts: Array = []
			for m in ml:
				opts.append({"id": m["id"], "name": m.get("name", "")})
			if opts.is_empty():
				opts.append({"id": "unarmed", "name": "Unarmed Strike"})
			return eng.ask(state, ctx, "opportunity_attack", reactor["id"], {"mover_id": cid, "mover": c.get("name", ""),
				"attacks": opts, "text": "%s opouští tvůj dosah – příležitostný útok?" % c.get("name", "")})
		var cost := g.step_cost(nxt, n, occ, crawl, not g.can_step(cur, nxt, n))
		if cost > move_left:
			break
		move_left -= cost
		seg_cost += cost
		segment.append([nxt.x, nxt.y])
		var hits: Array = []
		var riding: Array = []
		if not state.data.get("zones", {}).is_empty():
			hits = Zones.entered(state, c, cur, nxt)
			riding = Zones.entered(state, Riding.rider_of(state, c), cur, nxt) if c.has("rider") else []
			for z in Zones.at(state, Creature.footprint(c, nxt)):
				if not z.get("per_5ft", {}).is_empty():
					thorns[z["id"]] = int(thorns.get(z["id"], 0)) + 1
		cur = nxt
		path.pop_front()
		if hits.size() > 0:
			# Vstup do zóny (Web, Grease…): účinek hned, pak pohyb pokračuje, pokud to jde.
			eng.emit(state, ctx, EventTypes.MOVED, {"creature_id": cid, "path": segment, "cost_ft": seg_cost, "move_left": move_left})
			_check_grapple_range(eng, state, ctx, cid)
			var steps2: Array = _thorn_steps(state, cid, thorns) + hits.map(func(z): return Zones.hit_step(z, cid)) \
				+ riding.map(func(z): return Zones.hit_step(z, str(c["rider"])))
			if path.size() > 0:
				var cont2 := step.duplicate(true)
				cont2["expect"] = [cur.x, cur.y]
				if not crawl:
					cont2["upright"] = true   # kdo při vstupu upadl, nedojde dál po zemi sám od sebe
				steps2.append(cont2)
			ctx.push_front(steps2)
			return CONT
	if segment.size() > 0:
		eng.emit(state, ctx, EventTypes.MOVED, {"creature_id": cid, "path": segment, "cost_ft": seg_cost, "move_left": move_left})
	_check_grapple_range(eng, state, ctx, cid)
	if path.size() > 0:
		settle_space(eng, state, ctx, cid)
	if not thorns.is_empty():
		ctx.push_front(_thorn_steps(state, cid, thorns))
	return CONT


static func settle_space(eng, state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	# Kdo zůstal stát v prostoru jiného tvora (přerušený průchod, zvětšení při Wild Shape), uhne na nejbližší volné místo.
	var c := state.creature(cid)
	if c.is_empty() or Creature.is_dead(c) or c.has("mount"):
		return
	var n := Creature.size_cells(c)
	var pos := Creature.pos(c)
	if state.fits(c, pos, n):
		return
	var to := state.nearest_free(c, n)
	if to.x >= 0 and to != pos:
		eng.emit(state, ctx, EventTypes.FORCED_MOVEMENT, {"creature_id": cid, "from": [pos.x, pos.y], "to": [to.x, to.y], "reason": "space"})
		_check_grapple_range(eng, state, ctx, cid)


static func _thorn_steps(state: CombatState, cid: String, thorns: Dictionary) -> Array:
	# Zranění za pohyb v zóně (Spike Growth: 2d4 za každých 5 stop), sečtené za úsek pohybu.
	var out: Array = []
	for zid in thorns:
		var z: Dictionary = state.data.get("zones", {}).get(zid, {})
		var pf: Dictionary = z.get("per_5ft", {})
		if pf.is_empty():
			continue
		var d := str(pf.get("dice", "1d4"))
		out.append({"op": "magic.dice", "kind": "damage", "cid": str(z["source_id"]), "target": cid, "spell_id": str(z["spell_id"]), "label": str(z["name"]),
			"dice": "%dd%s" % [int(d.get_slice("d", 0)) * int(thorns[zid]), d.get_slice("d", 1)], "bonus": 0, "damage_type": str(pf.get("damage_type", "piercing"))})
	return out


static func _check_grapple_range(eng, state: CombatState, ctx: ResolutionContext, _cid: String) -> void:
	# Ve v1 se chycený cíl netáhne: když se držitel vzdálí, Grappled končí (a naopak). Stejně tak pouto Warding Bond.
	Wards.refresh_bonds(eng, state, ctx)
	check_grapples(eng, state, ctx)


static func check_grapples(eng, state: CombatState, ctx: ResolutionContext) -> void:
	# Sevření končí i smrtí nebo vyřazením držitele. Monstra s dlouhýma rukama drží na svůj dosah (ft).
	for o in state.creatures():
		var gr := Conditions.get_entry(o, "grappled")
		if gr.is_empty():
			continue
		var src := state.creature(str(gr.get("source", "")))
		if src.is_empty() or Creature.is_dead(src) or Conditions.is_incapacitated(src) or state.gap_ft(src, o) > int(gr.get("ft", 5)):
			eng.remove_condition(state, ctx, o["id"], "grappled", "out_of_reach")


static func _forced(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Odstrčení přímo od zdroje o N buněk; zastaví se o zeď nebo tvora. Nevyvolává příležitostné útoky.
	var c := state.creature(step["cid"])
	if c.is_empty() or Creature.is_dead(c):
		return CONT
	if c.has("mount"):
		# Jezdce odstrčení shodí ze sedla vedle oře.
		ctx.push_front([{"op": "ride.fall", "cid": c["id"], "prone": false}])
		return CONT
	if c.has("rider") and not bool(step.get("_held", false)):
		# Oř se hýbe proti své vůli: jezdec se musí udržet, pak se odstrčení dokončí.
		step["_held"] = true
		ctx.push_front([Riding.fall_check(str(c["rider"])), step])
		return CONT
	var src_pos: Vector2i
	if step.has("from_cell"):
		src_pos = TacticalGrid.v2i(step["from_cell"])
	else:
		src_pos = Creature.pos(state.creature(str(step.get("from", ""))))
	var start := Creature.pos(c)
	var dir := TacticalGrid.push_dir(src_pos, start)
	var g := state.grid()
	var n := Creature.size_cells(c)
	var others := state.creature_cells([c["id"]])
	var cur := start
	var toward := bool(step.get("toward", false))      # přitažení místo odstrčení
	for i in int(step.get("cells", 1)):
		if toward:
			dir = TacticalGrid.push_dir(cur, src_pos)
		var nxt := cur + dir
		if not g.can_step(cur, nxt, n):
			break
		var blocked := false
		for dy in n:
			for dx in n:
				if others.has(Vector2i(nxt.x + dx, nxt.y + dy)):
					blocked = true
		if blocked:
			break
		cur = nxt
	if cur != start:
		eng.emit(state, ctx, EventTypes.FORCED_MOVEMENT, {"creature_id": c["id"], "from": [start.x, start.y],
			"to": [cur.x, cur.y], "reason": step.get("reason", "push")})
		_check_grapple_range(eng, state, ctx, c["id"])
		if not state.data.get("zones", {}).is_empty():
			ctx.push_front(Zones.entered(state, state.creature(c["id"]), start, cur).map(func(z): return Zones.hit_step(z, c["id"])))
	return CONT
