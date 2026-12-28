# wards.gd – ochranná kouzla, která dřív hlídal DM: Sanctuary (útočník nejdřív hází záchranu) a Warding Bond
# (+1 AC a záchrany, rezistence, sdílené zranění).
class_name Wards
extends RefCounted

const CONT := 0


static func exec(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	match step["op"]:
		"ward.unbond":
			end_bonds_of(eng, state, ctx, step["target"])
		"ward.spell":
			return _spell(eng, state, ctx, step)
		"ward.blocked":
			# Neúspěšná záchrana: útok ani kouzlo se nekoná a nic nestojí, ale na tenhle cíl už v tomhle tahu mířit nejde.
			ctx.vars["warded"] = step["target"]
			eng.set_flag(state, ctx, step["cid"], "ward_" + str(step["target"]))
			eng.emit(state, ctx, EventTypes.NOTE, {"text": "Sanctuary: %s nedokáže na %s zaútočit. Musí si vybrat jiný cíl." % [
				state.creature(step["cid"]).get("name", ""), state.creature(step["target"]).get("name", "")]})
	return CONT


# --- Sanctuary ----------------------------------------------------------------------------

static func save_step(attacker: Dictionary, target: Dictionary) -> Dictionary:
	# Záchrana WIS toho, kdo míří na chráněného tvora. {} = žádná ochrana.
	var e := Creature.effects_of(target, "sanctuary")
	if e.is_empty() or attacker["id"] == target["id"]:
		return {}
	return {"op": "save.roll", "cid": attacker["id"], "ability": "wis", "dc": int(e[0].get("dc", 10)), "source": str(e[0].get("source_id", "")),
		"label": "Sanctuary", "vs_condition": "", "magic": true, "on_fail": [{"op": "ward.blocked", "cid": attacker["id"], "target": target["id"]}], "on_success": []}


static func refused(eng, state: CombatState, actor: Dictionary, target_id: String) -> String:
	return "Sanctuary: na %s v tomhle tahu nezaútočíš, vyber jiný cíl." % str(state.creature(target_id).get("name", "")) \
		if eng.flag(state, actor["id"], "ward_" + target_id) else ""


static func is_damaging(sp: Dictionary) -> bool:
	var hits := func(effs: Array) -> bool: return effs.any(func(e): return ["attack", "damage", "magic_missile"].has(str(e.get("type", ""))))
	return hits.call(sp.get("effects", [])) or sp.get("effects", []).any(func(e): return hits.call(e.get("on_fail", [])))


static func _spell(_eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Zraňující kouzlo na jednotlivé cíle; na plošná kouzla Sanctuary neplatí.
	var c := state.creature(step["cid"])
	var sp: Dictionary = MagicAction.spell_for(_eng, ctx, str(step["action"].get("spell_id", "")), c)
	if c.is_empty() or str(sp.get("target", {}).get("mode", "creature")) != "creature" or not is_damaging(sp):
		return CONT
	var steps: Array = []
	var seen := {}
	for tid in step["action"].get("targets", []):
		if not seen.has(str(tid)):
			seen[str(tid)] = true
			var s := save_step(c, state.creature(str(tid))) if state.has_creature(str(tid)) else {}
			if not s.is_empty():
				steps.append(s)
	ctx.push_front(steps)
	return CONT


static func after_damage(eng, state: CombatState, ctx: ResolutionContext, by: Dictionary, target_id: String) -> void:
	if not by.is_empty() and by["id"] != target_id:
		end_sanctuary(eng, state, ctx, by["id"])


static func end_sanctuary(eng, state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	# Ochrana končí, jakmile chráněný sám zaútočí, sešle kouzlo nebo někoho zraní.
	for e in Creature.effects_of(state.creature(cid), "sanctuary"):
		eng.remove_effect(state, ctx, cid, int(e["eid"]), "attack")


# --- Warding Bond ---------------------------------------------------------------------------

static func end_bonds_of(eng, state: CombatState, ctx: ResolutionContext, tid: String) -> void:
	# Nové pouto na někoho, kdo už v nějakém je (z kterékoli strany), to staré ruší. Díky tomu nejde ani udělat kruh.
	for t in state.creatures():
		for e in Creature.effects_of(t, "warding_bond"):
			if t["id"] == tid or str(e.get("source_id", "")) == tid:
				eng.remove_effect(state, ctx, t["id"], int(e["eid"]), "recast")


static func refresh_bonds(eng, state: CombatState, ctx: ResolutionContext) -> void:
	# Pouto praskne, když je sesilatel na 0 HP nebo dál než 60 stop.
	for t in state.creatures():
		for e in Creature.effects_of(t, "warding_bond"):
			var src := state.creature(str(e.get("source_id", "")))
			if src.is_empty() or not Creature.is_active(src) or Creature.is_dead(t) or state.gap_ft(src, t) > 60:
				eng.remove_effect(state, ctx, t["id"], int(e["eid"]), "broken")


static func share_damage(t: Dictionary, amount: int) -> Array:
	# Kolik zraní chráněnce, tolik zraní i sesilatele (rezistence chráněnce už je započtená).
	return Creature.effects_of(t, "warding_bond").map(func(e): return {"op": "dmg.apply", "target": str(e["source_id"]), "source": "",
		"parts": [{"amount": amount, "type": "bond"}], "crit": false})
