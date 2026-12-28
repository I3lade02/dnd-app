# riding.gd – jízda (Mounted Combat, SRD 5.2.1): nasednutí a sesednutí za půlku rychlosti, ovládaný oř hraje v jezdcově
# tahu (pohyb, Dash, Disengage, Dodge a bonusové schopnosti ze statblocku), pád se záchranou DEX DC 10.
# Stav: jezdec {mount, ride_n}, oř {rider, rode_turn, rode_round, rode_full}. Jezdec stojí v prostoru oře a sám ho nezabírá.
class_name Riding
extends RefCounted

const CONT := 0
const PAUSE := 1
const FALL_DC := 10
const NAMES := {"mount": "Nasedá", "dismount": "Sesedá"}
const MOUNT_ACTIONS := ["move", "stand_up", "dash", "disengage", "dodge"]


static func has(t: String) -> bool:
	return NAMES.has(t)


static func mount_of(state: CombatState, c: Dictionary) -> Dictionary:
	return state.creature(str(c.get("mount", "")))


static func rider_of(state: CombatState, c: Dictionary) -> Dictionary:
	return state.creature(str(c.get("rider", "")))


static func natural_cells(c: Dictionary) -> int:
	# Kolik polí zabere jezdec sám, bez oře.
	return Ability.size_cells(str(c.get("size", "medium")))


static func is_controlled(state: CombatState, m: Dictionary) -> bool:
	# Oř poslouchá, dokud jezdec může jednat. Jinak hraje sám ve svém pořadí.
	var r := rider_of(state, m)
	return not r.is_empty() and Creature.is_active(r) and not Conditions.is_incapacitated(r)


static func acts_with_rider(state: CombatState, m: Dictionary) -> bool:
	# Je teď tah jezdce a oř v něm smí jednat?
	return m.has("rider") and str(m["rider"]) == state.current_id() and int(m.get("rode_turn", -1)) == state.turn_id() and is_controlled(state, m)


static func skips_turn(state: CombatState, c: Dictionary) -> bool:
	# Vlastní pořadí oře propadá: hraje s jezdcem, nebo už v tomhle kole hrál (a jezdec mezitím sesedl).
	return (c.has("rider") and is_controlled(state, c)) or (bool(c.get("rode_full", false)) and int(c.get("rode_round", 0)) == int(state.data.get("round", 0)))


static func mount_reason(state: CombatState, c: Dictionary, m: Dictionary) -> String:
	# Proč na tohohle tvora nejde nasednout ("" = jde).
	if m.is_empty() or m["id"] == c["id"] or not Creature.is_ally(c, m) or str(m.get("kind", "")) == "pc":
		return "Nasednout jde jen na spojence, který není postava."
	if not Creature.is_active(m) or Conditions.is_incapacitated(m) or Conditions.has(m, "prone"):
		return "%s teď nikoho neunese." % str(m.get("name", ""))
	if m.has("rider"):
		return "Na %s už někdo sedí." % str(m.get("name", ""))
	if m.has("mount"):
		return "%s sám na někom jede." % str(m.get("name", ""))
	if Ability.size_index(str(m.get("size", "medium"))) <= Ability.size_index(str(c.get("size", "medium"))):
		return "%s je na jízdu moc malý (musí být větší než jezdec)." % str(m.get("name", ""))
	if state.gap_ft(c, m) > 5:
		return "%s musí být do 5 stop." % str(m.get("name", ""))
	return ""


static func candidates(state: CombatState, c: Dictionary) -> Array:
	return state.creatures().filter(func(m): return mount_reason(state, c, m) == "")


static func cost(c: Dictionary) -> int:
	return int(Creature.current_speed(c) / 2)


static func validate(_eng, state: CombatState, actor: Dictionary, action: Dictionary) -> String:
	if Creature.current_speed(actor) <= 0:
		return "Rychlost je 0."
	if int(actor.get("turn", {}).get("move_left", 0)) < cost(actor):
		return "Nemáš dost pohybu (potřebuješ %d ft)." % cost(actor)
	if str(action["type"]) == "dismount":
		return "" if actor.has("mount") else "Na nikom nejedeš."
	if actor.has("mount"):
		return "Už jedeš na %s." % str(mount_of(state, actor).get("name", ""))
	if actor.has("rider"):
		return "Někdo jede na tobě."
	if Conditions.has(actor, "prone"):
		return "Nejdřív vstaň."
	return mount_reason(state, actor, state.creature(str(action.get("mount_id", ""))))


static func limit(eng, action: Dictionary) -> String:
	# Co smí ovládaný oř v jezdcově tahu.
	var t := str(action.get("type", ""))
	if MOUNT_ACTIONS.has(t):
		return ""
	if t == "cast":
		var sp: Dictionary = eng.content.spell(str(action.get("spell_id", ""))) if eng.content != null else {}
		if bool(sp.get("monster_action", false)) and str(sp.get("casting_time", "")) == "bonus":
			return ""
	return "Ovládaný oř může jen jít a použít Dash, Disengage nebo Dodge." if t != "end_turn" else "Tah končí jezdec."


static func begin(_eng, _state: CombatState, ctx: ResolutionContext) -> void:
	ctx.push_back([{"op": "ride." + str(ctx.action["type"]), "cid": ctx.actor_id, "action": ctx.action}])


static func exec(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var c := state.creature(step["cid"])
	if c.is_empty():
		return CONT
	match step["op"]:
		"ride.mount":
			var m := state.creature(str(step["action"].get("mount_id", "")))
			if m.is_empty():
				return CONT
			eng.spend(state, ctx, c["id"], "move_left", cost(c))
			eng.emit(state, ctx, EventTypes.RIDE_STARTED, {"creature_id": c["id"], "mount_id": m["id"], "pos": m.get("pos", [0, 0]).duplicate(),
				"ride_n": Creature.size_cells(m)})
			if int(m.get("rode_turn", -1)) != state.turn_id():
				# Oř smí jednat hned v tomhle tahu. Celý tah (i s účinky na začátku) má jen tehdy, když ho v tomhle kole ještě neměl.
				var order: Array = state.data.get("order", [])
				ctx.push_front(ready(eng, state, ctx, m["id"], order.find(m["id"]) > int(state.data.get("turn_index", 0))))
		"ride.dismount":
			eng.spend(state, ctx, c["id"], "move_left", cost(c))
			_leave(eng, state, ctx, c, step["action"].get("to"), false)
		"ride.fall":
			if c.has("mount"):
				_leave(eng, state, ctx, c, null, true)
				if bool(step.get("prone", true)) and not Conditions.has(state.creature(c["id"]), "prone") and not Creature.is_dead(c):
					eng.add_condition(state, ctx, c["id"], "prone", "")
	return CONT


static func ready(eng, state: CombatState, ctx: ResolutionContext, mid: String, full: bool) -> Array:
	# Oř dostane čerstvý tah uvnitř jezdcova; vrací kroky účinků na začátku tahu.
	eng.emit(state, ctx, EventTypes.MOUNT_READY, {"creature_id": mid, "move": Creature.current_speed(state.creature(mid)), "turn_id": state.turn_id(),
		"round": int(state.data.get("round", 1)), "full": full})
	if not full:
		return []
	eng.expire(state, ctx, "start_of_turn", mid)
	eng._regenerate(state, ctx, mid)
	eng._recharge(state, ctx, mid)
	var steps: Array = eng._turn_start_effects(state, ctx, mid)
	var sp := Creature.current_speed(state.creature(mid))
	if sp != int(state.creature(mid)["turn"].get("move_total", sp)):
		eng.restore(state, ctx, mid, "move_left", sp)
		eng.restore(state, ctx, mid, "move_total", sp)
	return steps


static func landing(state: CombatState, c: Dictionary, m: Dictionary, wanted = null) -> Vector2i:
	# Kam jezdec sleze: vybrané volné pole do 5 stop od oře, jinak nejbližší volné.
	var probe := c.duplicate()
	probe.erase("ride_n")
	var n := natural_cells(c)
	var mp := Creature.pos(m)
	var mn := Creature.size_cells(m)
	var ok := func(p: Vector2i) -> bool: return state.fits(probe, p, n) and state.grid().has_los(state.nearest_cells(m, probe.merged({"pos": [p.x, p.y]}, true))[0], p)
	if wanted is Array and wanted.size() == 2:
		var w := TacticalGrid.v2i(wanted)
		if TacticalGrid.rect_gap(mp, mn, w, n) == 1 and ok.call(w):
			return w
	for r in range(1, 6):
		for y in range(mp.y - r - n + 1, mp.y + mn + r):
			for x in range(mp.x - r - n + 1, mp.x + mn + r):
				var p := Vector2i(x, y)
				if TacticalGrid.rect_gap(mp, mn, p, n) == r and ok.call(p):
					return p
	return mp


static func _leave(eng, state: CombatState, ctx: ResolutionContext, c: Dictionary, wanted, fell: bool) -> void:
	var m := mount_of(state, c)
	var to := landing(state, c, m, wanted) if not m.is_empty() else Creature.pos(c)
	eng.emit(state, ctx, EventTypes.RIDE_ENDED, {"creature_id": c["id"], "mount_id": str(c.get("mount", "")), "to": [to.x, to.y], "fell": fell})


static func fall_check(rider: String, on_success: Array = []) -> Dictionary:
	return {"op": "save.roll", "cid": rider, "ability": "dex", "dc": FALL_DC, "source": "", "label": "Udržet se v sedle", "magic": false,
		"vs_condition": "prone", "on_fail": [{"op": "ride.fall", "cid": rider}], "on_success": on_success}


static func on_prone(eng, state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	# Jezdec nebo jeho oř upadl. Kdo je mimo sebe, sletí rovnou, jinak rozhodne záchrana.
	var c := state.creature(cid)
	var rid := cid if c.has("mount") else str(c.get("rider", ""))
	var r := state.creature(rid)
	if r.is_empty():
		return
	if ctx.manual or not Creature.is_active(r) or Conditions.is_incapacitated(r):
		_leave(eng, state, ctx, r, null, true)
		if ctx.manual and rid != cid and Creature.is_active(r):
			eng.add_condition(state, ctx, rid, "prone", "")
		return
	ctx.push_front([fall_check(rid, [{"op": "cond.remove", "target": rid, "condition": "prone", "reason": "saddle"}] if rid == cid else [])])


static func on_death(eng, state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	# Mrtvý oř jezdce neunese (záchrana rozhodne, jestli dopadne na nohy), mrtvý jezdec ze sedla vypadne.
	var c := state.creature(cid)
	if c.has("mount"):
		_leave(eng, state, ctx, c, null, true)
	var r := rider_of(state, c)
	if r.is_empty():
		return
	_leave(eng, state, ctx, r, null, true)
	if not ctx.manual and Creature.is_active(state.creature(r["id"])):
		ctx.push_front([{"op": "save.roll", "cid": r["id"], "ability": "dex", "dc": FALL_DC, "source": "", "label": "Dopad z padajícího oře", "magic": false,
			"vs_condition": "prone", "on_fail": [{"op": "cond.add", "target": r["id"], "condition": "prone", "source": "", "ends": {}}], "on_success": []}])


# --- Změny stavu (volá jen apply.gd) ----------------------------------------------------------------

static func link(state: CombatState, c: Dictionary, d: Dictionary) -> void:
	var m := state.creature(str(d.get("mount_id", "")))
	if c.is_empty() or m.is_empty():
		return
	c["mount"] = m["id"]
	c["ride_n"] = int(d.get("ride_n", 2))
	c["pos"] = d.get("pos", m.get("pos", [0, 0])).duplicate()
	m["rider"] = c["id"]


static func unlink(state: CombatState, c: Dictionary) -> void:
	var m := state.creature(str(c.get("mount", "")))
	if not m.is_empty() and str(m.get("rider", "")) == str(c.get("id", "")):
		m.erase("rider")
	c.erase("mount")
	c.erase("ride_n")


static func sync(state: CombatState, c: Dictionary) -> void:
	# Po změně polohy: jezdec jede s ořem; když se pohnul jen jezdec (teleport, DM), už nesedí.
	if c.has("rider"):
		var r := state.creature(str(c["rider"]))
		if not r.is_empty():
			r["pos"] = c.get("pos", [0, 0]).duplicate()
	elif c.has("mount") and c.get("pos") != state.creature(str(c["mount"])).get("pos"):
		unlink(state, c)
