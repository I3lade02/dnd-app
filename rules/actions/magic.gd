# magic.gd – akce Magic: sesílání kouzel z JSON definic (kap. 4.4) skládaných z primitivních efektů:
# attack, save, damage, heal, temp_hp, add_condition, remove_condition, modifier, push, magic_missile,
# next_attack_advantage, no_opportunity_attacks, stabilize.
# Útoky kouzlem využívají kroky AttackAction (výhoda, krytí, Shield, kritické zásahy).
class_name MagicAction
extends RefCounted

const CONT := 0
const PAUSE := 1


static func spell_def(eng, spell_id: String) -> Dictionary:
	if eng.content == null:
		return {}
	return eng.content.spell(spell_id)


static func attack_key(sp: Dictionary) -> String:
	# Klíč zvláštní akce v Multiattacku (id "<monstrum>:<akce>" → "<akce>").
	return str(sp.get("id", "")).get_slice(":", 1) if str(sp.get("id", "")).contains(":") else str(sp.get("id", ""))


static func save_dc(sp: Dictionary, caster: Dictionary) -> int:
	# Zvláštní akce monster mají DC ve statblocku, kouzla podle sesilatele.
	return int(sp["save_dc"]) if sp.has("save_dc") else int(caster.get("spellcasting", {}).get("dc", 10))


static func range_ft(sp: Dictionary) -> int:
	var t: Dictionary = sp.get("target", {})
	if t.has("range_ft"):
		return int(t["range_ft"])
	return int(sp.get("range_ft", 0))


static func max_targets(sp: Dictionary, slot_level: int) -> int:
	var t: Dictionary = sp.get("target", {})
	var n := int(t.get("count", 1))
	var lvl := int(sp.get("level", 0))
	if slot_level > lvl and lvl > 0:
		n += int(sp.get("upcast", {}).get("targets_per_level", 0)) * (slot_level - lvl)
	return n


static func darts(sp: Dictionary, slot_level: int) -> int:
	for e in sp.get("effects", []):
		if e.get("type", "") == "magic_missile":
			var lvl := int(sp.get("level", 1))
			return int(e.get("darts", 3)) + int(sp.get("upcast", {}).get("darts_per_level", 1)) * maxi(0, slot_level - lvl)
	return 0


static func validate(eng, state: CombatState, actor: Dictionary, action: Dictionary) -> String:
	var sid: String = action.get("spell_id", "")
	var sp := spell_def(eng, sid)
	if sp.is_empty():
		return "Neznámé kouzlo."
	if not actor.get("spells", []).has(sid):
		return "Toto kouzlo nemáš připravené."
	var turn: Dictionary = actor.get("turn", {})
	var ct: String = sp.get("casting_time", "action")
	var on_turn: bool = state.current_id() == actor["id"]
	if ct == "reaction":
		return "Toto kouzlo se sesílá jako reakce (nabídne se samo)."
	if not on_turn:
		if not bool(turn.get("ready_window", false)) or int(turn.get("reaction", 0)) <= 0:
			return "Nejsi na tahu."
	elif ct == "bonus" and int(turn.get("bonus", 0)) <= 0:
		return "Nemáš bonusovou akci."
	elif ct == "action" and bool(sp.get("replaces_attack", false)):
		var why := AttackAction.main_attack_block(eng, state, actor, attack_key(sp))
		if why != "":
			return why
	elif ct == "action" and int(turn.get("action", 0)) <= 0:
		return "Nemáš akci."
	var lvl := int(sp.get("level", 0))
	var slot := int(action.get("slot_level", lvl))
	var free := bool(action.get("free", false))
	var rcost := str(sp.get("resource_cost", ""))
	if rcost != "":
		# Schopnost povolání (Channel Divinity…) – místo slotu stojí použití zdroje.
		if int(actor.get("resources", {}).get(rcost, {}).get("current", 0)) <= 0:
			return "Nemáš žádné použití: %s." % str(sp.get("resource_name", rcost))
		lvl = 0
	elif lvl > 0:
		if free:
			if int(actor.get("free_casts", {}).get(sid, {}).get("current", 0)) <= 0:
				return "Volné seslání už je vyčerpané."
		else:
			if slot < lvl:
				return "Slot je nižší než kruh kouzla."
			if int(actor.get("slots", {}).get(str(slot), {}).get("current", 0)) <= 0:
				return "Nemáš volný slot %d. kruhu." % slot
			if eng.flag(state, actor["id"], "slot_spent"):
				return "V jednom tahu lze utratit jen jeden slot kouzla."
	if bool(action.get("_cost_only", false)):
		return ""   # klient: lze kouzlo vůbec seslat (akce, sloty, zdroje)? Cíl vybere až potom.
	var tmode: String = sp.get("target", {}).get("mode", "creature")
	var rng := range_ft(sp)
	var targets: Array = action.get("targets", [])
	match tmode:
		"self":
			pass
		"creature":
			var mm := darts(sp, slot)
			if targets.is_empty():
				return "Vyber cíl."
			if mm == 0 and targets.size() > max_targets(sp, slot):
				return "Příliš mnoho cílů (max %d)." % max_targets(sp, slot)
			if mm == 0 and not bool(sp.get("target", {}).get("allow_repeat", false)):
				var seen := {}
				for tid0 in targets:
					if seen.has(str(tid0)):
						return "Každý cíl lze vybrat jen jednou."
					seen[str(tid0)] = true
			var allow: String = sp.get("target", {}).get("allow", "any")
			var ctype := str(sp.get("target", {}).get("creature_type", ""))
			for tid in targets:
				var t := state.creature(str(tid))
				if t.is_empty():
					return "Neplatný cíl."
				if Creature.is_dead(t):
					return "%s je mrtvý." % t.get("name", "")
				if allow == "down" and not Creature.is_down(t):
					return "Cíl musí mít 0 HP."
				if allow == "ally" and Creature.is_hostile(actor, t):
					return "Cíl musí být spojenec."
				if allow == "unarmored" and int(t.get("ac_mage_armor", 0)) <= 0:
					return "Cíl nesmí mít zbroj."
				if allow == "other" and t["id"] == actor["id"]:
					return "Cíl musí být jiný tvor."
				if ctype != "" and str(t.get("creature_type", "humanoid")) != ctype:
					return "%s není %s." % [t.get("name", ""), {"humanoid": "humanoid", "undead": "nemrtvý"}.get(ctype, ctype)]
				var dist := state.gap_ft(actor, t) if t["id"] != actor["id"] else 0
				if dist > maxi(rng, 5):
					return "%s je mimo dosah kouzla (%d ft)." % [t.get("name", ""), rng]
				if t["id"] != actor["id"]:
					if not state.has_los_between(actor, t):
						return "Na %s nevidíš." % t.get("name", "")
					if state.cover_between(actor, t) >= 3:
						return "%s je za úplným krytím." % t.get("name", "")
		"point":
			# Teleport (Misty Step): volné průchozí pole v dosahu a na dohled.
			if not action.has("point"):
				return "Vyber cílové pole."
			var pt := TacticalGrid.v2i(action["point"])
			if TacticalGrid.dist_ft(Creature.pos(actor), pt) > rng:
				return "Pole je mimo dosah (%d ft)." % rng
			if not state.grid().in_bounds(pt) or state.grid().is_blocked(pt):
				return "Tam se teleportovat nelze."
			if state.creature_at(pt) != "":
				return "Pole je obsazené."
			if not state.grid().has_los(Creature.pos(actor), pt):
				return "Cílové pole nevidíš."
		"area":
			if not action.has("point"):
				return "Zamiř oblast."
			var origin: String = sp.get("target", {}).get("origin", "self")
			if origin == "point":
				var p := TacticalGrid.v2i(action["point"])
				if TacticalGrid.dist_ft(Creature.pos(actor), p) > rng:
					return "Bod je mimo dosah."
	return ""


static func area_cells_for(state: CombatState, actor: Dictionary, sp: Dictionary, point) -> Array:
	var t: Dictionary = sp.get("target", {})
	var from_self := str(t.get("origin", "self")) == "self"
	return state.grid().area_cells(str(t.get("shape", "sphere")), int(t.get("size_ft", 5)), Creature.pos(actor),
		TacticalGrid.v2i(point), from_self)


static func creatures_in_cells(state: CombatState, cells: Array, exclude: String = "") -> Array:
	var set := {}
	for c in cells:
		set[c] = true
	var out: Array = []
	for cr in state.creatures():
		if cr["id"] == exclude or Creature.is_dead(cr):
			continue
		for fc in Creature.footprint(cr):
			if set.has(fc):
				out.append(cr["id"])
				break
	out.sort()
	return out


static func begin(eng, state: CombatState, ctx: ResolutionContext) -> void:
	ctx.push_back([{"op": "magic.cast", "cid": ctx.actor_id, "action": ctx.action}])


static func exec(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	match step["op"]:
		"magic.cast":
			return _cast(eng, state, ctx, step)
		"magic.area":
			return _area(eng, state, ctx, step)
		"magic.save_target":
			return _save_target(eng, state, ctx, step)
		"magic.dice":
			return _dice_effect(eng, state, ctx, step)
		"magic.mm_shield":
			return _mm_shield(eng, state, ctx, step)
		"magic.mm_damage":
			return _mm_damage(eng, state, ctx, step)
		"magic.teleport":
			var tc := state.creature(step["cid"])
			if tc.is_empty():
				return CONT
			eng.emit(state, ctx, EventTypes.FORCED_MOVEMENT, {"creature_id": tc["id"], "from": tc.get("pos", [0, 0]).duplicate(),
				"to": step["to"], "reason": str(step.get("spell_id", "teleport"))})
			return CONT
		"magic.hp_max_bonus":
			var ht := state.creature(step["target"])
			if ht.is_empty() or Creature.is_dead(ht):
				return CONT
			var amt := int(step.get("amount", 5))
			eng.emit(state, ctx, EventTypes.HP_MAX_CHANGED, {"target_id": ht["id"], "hp_max_before": int(ht.get("hp_max", 0)),
				"hp_max_after": int(ht.get("hp_max", 0)) + amt, "hp_before": int(ht.get("hp", 0)), "hp_after": int(ht.get("hp", 0)) + amt,
				"amount": amt, "reason": str(step.get("spell_id", ""))})
			if int(ht.get("hp", 0)) <= 0:
				eng.emit(state, ctx, EventTypes.REVIVED, {"creature_id": ht["id"], "hp_after": amt})
				for cond in state.creature(ht["id"]).get("conditions", []).duplicate():
					if cond.get("id", "") == "unconscious" and str(cond.get("tag", "")) == "dying":
						eng.remove_condition(state, ctx, ht["id"], "unconscious", "healed")
			return CONT
		"magic.remove_one_of":
			var rt := state.creature(step["target"])
			for cn in step.get("conditions", []):
				if Conditions.has(rt, str(cn)):
					eng.remove_condition(state, ctx, rt["id"], str(cn), str(step.get("spell_id", "")))
					return CONT
			eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: žádný stav k odstranění." % rt.get("name", "")})
			return CONT
		"magic.preserve_life":
			return _preserve_life(eng, state, ctx, step)
		"magic.stabilize":
			var t := state.creature(step["target"])
			if not t.is_empty() and Creature.is_down(t) and not Creature.is_dead(t):
				eng.emit(state, ctx, EventTypes.STABILIZED, {"creature_id": t["id"], "reason": "spell"})
			return CONT
	return CONT


static func spell_mod(c: Dictionary) -> int:
	return int(c.get("spellcasting", {}).get("mod", 0))


static func scale_dice(dice_expr: String, sp: Dictionary, caster: Dictionary, slot_level: int) -> String:
	# Cantripy škálují úrovní postavy (5/11/17), kouzla 1.+ kruhu vyšším slotem (upcast.dice_per_level).
	var lvl := int(sp.get("level", 0))
	var p := Dice.parse(dice_expr)
	if p["terms"].is_empty():
		return dice_expr
	var t0: Dictionary = p["terms"][0]
	var count := int(t0["count"])
	if lvl == 0:
		var cl := int(caster.get("level", 1))
		var mult := 1 + (1 if cl >= 5 else 0) + (1 if cl >= 11 else 0) + (1 if cl >= 17 else 0)
		count *= mult
	elif slot_level > lvl:
		var up: String = str(sp.get("upcast", {}).get("dice_per_level", ""))
		if up != "":
			var up_p := Dice.parse(up)
			if not up_p["terms"].is_empty() and int(up_p["terms"][0]["sides"]) == int(t0["sides"]):
				count += int(up_p["terms"][0]["count"]) * (slot_level - lvl)
	var s := "%dd%d" % [count, int(t0["sides"])]
	for i in range(1, p["terms"].size()):
		s += "+%dd%d" % [int(p["terms"][i]["count"]), int(p["terms"][i]["sides"])]
	if int(p["mod"]) > 0:
		s += "+%d" % int(p["mod"])
	elif int(p["mod"]) < 0:
		s += str(int(p["mod"]))
	return s


static func convert_ends(eng, state: CombatState, ends: Dictionary, caster_id: String, target_id: String) -> Dictionary:
	if ends.is_empty():
		return {}
	var et: String = ends.get("type", "")
	var who: String = caster_id if str(ends.get("of", "caster")) == "caster" else target_id
	match et:
		"concentration":
			return {"type": "concentration", "of": caster_id}
		"start_of_turn":
			return eng.ends_start_next(state, who)
		"end_of_turn":
			return eng.ends_end_next(state, who)
		"long":
			return {"type": "long"}
	return {}


static func _cast(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var c := state.creature(step["cid"])
	var a: Dictionary = step["action"]
	var sid: String = a.get("spell_id", "")
	var sp := spell_def(eng, sid)
	var cid: String = c["id"]
	var lvl := int(sp.get("level", 0))
	var slot := int(a.get("slot_level", lvl))
	if lvl == 0:
		slot = 0
	var on_turn: bool = state.current_id() == cid
	var ct: String = sp.get("casting_time", "action")
	if not on_turn:
		eng.spend(state, ctx, cid, "reaction")
		eng.restore(state, ctx, cid, "ready_window", 0)
	elif ct == "bonus":
		eng.spend(state, ctx, cid, "bonus")
	elif bool(sp.get("replaces_attack", false)):
		AttackAction.spend_main_attack(eng, state, ctx, c, attack_key(sp))
	else:
		eng.spend(state, ctx, cid, "action")
	if str(sp.get("resource_cost", "")) != "":
		eng.spend(state, ctx, cid, "res:" + str(sp["resource_cost"]))
		slot = 0
	elif lvl > 0:
		if bool(a.get("free", false)):
			eng.spend(state, ctx, cid, "free:" + sid)
		else:
			eng.spend(state, ctx, cid, "slot:%d" % slot)
			eng.set_flag(state, ctx, cid, "slot_spent")
	var targets: Array = a.get("targets", [])
	var tmode: String = sp.get("target", {}).get("mode", "creature")
	if tmode == "self":
		targets = [cid]
	var area: Array = []
	if tmode == "area":
		var cells := area_cells_for(state, c, sp, a.get("point", [0, 0]))
		for cc in cells:
			area.append([cc.x, cc.y])
		targets = creatures_in_cells(state, cells, cid if str(sp.get("target", {}).get("origin", "self")) == "self" else "")
		var atype := str(sp.get("target", {}).get("creature_type", ""))
		if atype != "":
			targets = targets.filter(func(x): return str(state.creature(str(x)).get("creature_type", "humanoid")) == atype)
	var effects: Array = sp.get("effects", [])
	eng.emit(state, ctx, EventTypes.SPELL_CAST, {"caster_id": cid, "spell_id": sid, "name": sp.get("name", sid),
		"attack_roll": effects.any(func(effect): return effect.get("type") == "attack"),
		"slot_level": slot, "targets": targets, "area": area, "point": a.get("point", null), "level": lvl,
		"shape": sp.get("target", {}).get("shape", ""), "free": bool(a.get("free", false))})
	# Verbální složka ruší skrytí.
	if sp.get("components", []).has("V"):
		var inv := Conditions.get_entry(c, "invisible")
		if not inv.is_empty() and str(inv.get("tag", "")) == "hide":
			eng.remove_condition(state, ctx, cid, "invisible", "cast")
	if bool(sp.get("concentration", false)):
		eng.end_concentration(state, ctx, cid, "new_spell")
		eng.emit(state, ctx, EventTypes.CONCENTRATION_STARTED, {"creature_id": cid, "spell_id": sid, "name": sp.get("name", sid)})
	var steps: Array = []
	# Magic Missile – šipky
	if darts(sp, slot) > 0:
		var n := darts(sp, slot)
		var assign: Array = []
		for i in n:
			assign.append(str(targets[i % maxi(1, targets.size())]))
		var uniq: Array = []
		for t in assign:
			if not uniq.has(t):
				uniq.append(t)
		for t in uniq:
			steps.append({"op": "magic.mm_shield", "cid": cid, "target": t})
		var mme: Dictionary = {}
		for e in effects:
			if e.get("type", "") == "magic_missile":
				mme = e
		steps.append({"op": "magic.mm_damage", "cid": cid, "assign": assign, "dice": str(mme.get("dice_per_dart", "1d4+1")),
			"damage_type": str(mme.get("damage_type", "force")), "spell_id": sid})
		ctx.push_front(steps)
		return CONT
	if tmode == "area":
		steps.append({"op": "magic.area", "cid": cid, "spell_id": sid, "slot": slot, "targets": targets})
		ctx.push_front(steps)
		return CONT
	if tmode == "point":
		steps.append({"op": "magic.teleport", "cid": cid, "to": a.get("point", [0, 0]), "spell_id": sid})
		ctx.push_front(steps)
		return CONT
	for e0 in effects:
		if str(e0.get("type", "")) == "preserve_life":
			steps.append({"op": "magic.preserve_life", "cid": cid, "pool": int(e0.get("per_level", 5)) * int(c.get("level", 1)),
				"range_ft": range_ft(sp), "spell_id": sid})
			ctx.push_front(steps)
			return CONT
	for tid in targets:
		steps.append_array(effect_steps(eng, state, ctx, sp, c, str(tid), effects, slot, false))
	ctx.push_front(steps)
	return CONT


static func effect_steps(eng, state: CombatState, ctx: ResolutionContext, sp: Dictionary, caster: Dictionary, tid: String,
		effects: Array, slot: int, skip_damage: bool) -> Array:
	# Převede seznam primitivních efektů na kroky pro jeden cíl.
	var out: Array = []
	var cid: String = caster["id"]
	var sid: String = sp.get("id", "")
	for e in effects:
		var et: String = e.get("type", "")
		match et:
			"attack":
				var dmg_parts: Array = []
				var other: Array = []
				for h in e.get("on_hit", []):
					if h.get("type", "") == "damage":
						dmg_parts.append({"dice": scale_dice(str(h.get("dice", "")), sp, caster, slot),
							"bonus": spell_mod(caster) if bool(h.get("add_mod", false)) else 0, "type": h.get("damage_type", "force")})
					else:
						other.append(h)
				var rng := maxi(range_ft(sp), 5)
				var atk := {"id": sid, "name": sp.get("name", sid), "kind": "melee" if str(e.get("attack", "")).begins_with("melee") else "ranged",
					"to_hit": int(caster.get("spellcasting", {}).get("attack", 0)), "reach": rng, "range": [rng, rng],
					"damage": dmg_parts, "source": "spell", "properties": [], "mastery": "", "spell_effects": other,
					"spell_id": sid, "slot": slot}
				var aid := int(ctx.vars.get("_aid", 0)) + 1
				ctx.vars["_aid"] = aid
				out.append({"op": "attack.roll", "attacker": cid, "target": tid, "atk": atk, "mode": "spell", "variant": "damage", "aid": aid})
				out.append({"op": "emit.event", "type": EventTypes.ATTACK_DECLARED, "data": {"attacker_id": cid, "target_id": tid,
					"attack_id": sid, "name": sp.get("name", sid), "mode": "spell", "kind": atk["kind"]}, "_order": "before"})
				# ATTACK_DECLARED musí být před hodem – prohodíme.
				var last: Dictionary = out.pop_back()
				out.insert(out.size() - 1, last)
			"save":
				out.append({"op": "magic.save_target", "cid": cid, "target": tid, "spell_id": sid, "slot": slot, "effect": e})
			"damage":
				if not skip_damage:
					out.append({"op": "magic.dice", "kind": "damage", "cid": cid, "target": tid, "spell_id": sid,
						"dice": scale_dice(str(e.get("dice", "")), sp, caster, slot), "bonus": spell_mod(caster) if bool(e.get("add_mod", false)) else 0,
						"damage_type": e.get("damage_type", "force"), "multiplier": float(e.get("multiplier", 1.0))})
			"heal":
				out.append({"op": "magic.dice", "kind": "heal", "cid": cid, "target": tid, "spell_id": sid, "slot": slot,
					"dice": scale_dice(str(e.get("dice", "")), sp, caster, slot), "bonus": spell_mod(caster) if bool(e.get("add_mod", true)) else 0})
			"temp_hp":
				out.append({"op": "magic.dice", "kind": "temp_hp", "cid": cid, "target": tid, "spell_id": sid,
					"dice": scale_dice(str(e.get("dice", "")), sp, caster, slot), "bonus": spell_mod(caster) if bool(e.get("add_mod", false)) else 0})
			"add_condition":
				var extra := {}
				if e.has("repeat_save"):
					extra["repeat_save"] = {"ability": str(e["repeat_save"].get("ability", "wis")),
						"dc": save_dc(sp, caster), "label": str(sp.get("name", sid))}
				if e.has("escape_dc"):
					extra["escape_dc"] = int(e["escape_dc"])
				if e.has("tag"):
					extra["tag"] = str(e["tag"])
				var ca := {"op": "cond.add", "target": tid, "condition": e.get("condition", ""), "source": cid,
					"ends": convert_ends(eng, state, e.get("ends", {}), cid, tid), "extra": extra}
				if e.has("max_size"):
					ca["max_size"] = str(e["max_size"])
				out.append(ca)
			"hp_max_drain":
				out.append({"op": "attack.hp_max_drain", "target": tid})
			"hp_max_bonus":
				var lv := int(sp.get("level", 0))
				var amount := int(e.get("value", 5)) + int(sp.get("upcast", {}).get("value_per_level", 0)) * maxi(0, slot - lv)
				out.append({"op": "magic.hp_max_bonus", "target": tid, "amount": amount, "spell_id": sid})
			"remove_one_of":
				out.append({"op": "magic.remove_one_of", "target": tid, "conditions": e.get("conditions", []), "spell_id": sid})
			"remove_condition":
				out.append({"op": "cond.remove", "target": tid, "condition": e.get("condition", ""), "reason": sid})
			"modifier":
				var stat: String = e.get("stat", "")
				var kind := "ac_bonus"
				var fields := {"name": sp.get("name", sid), "source_id": cid, "spell_id": sid,
					"ends": convert_ends(eng, state, e.get("ends", {}), cid, tid)}
				match stat:
					"ac":
						kind = "ac_bonus"
						fields["value"] = int(e.get("value", 0))
					"bless":
						kind = "bless"
					"speed":
						kind = "speed_penalty"
						fields["value"] = int(e.get("value", 10))
						fields["name"] = sid
					"mage_armor":
						kind = "mage_armor"
					"guidance":
						kind = "guidance"
						fields["skill"] = str(ctx.action.get("skill", "perception"))
					"attack":
						kind = "attack_bonus"
						fields["value"] = int(e.get("value", 0))
					_:
						kind = stat
						fields["value"] = e.get("value", 0)
				out.append({"op": "effect.add", "target": tid, "kind": kind, "fields": fields})
			"push":
				out.append({"op": "move.forced", "cid": tid, "from": cid, "cells": int(int(e.get("distance_ft", 10)) / 5), "reason": sid})
			"next_attack_advantage":
				out.append({"op": "effect.add", "target": tid, "kind": "adv_next_attack_against",
					"fields": {"name": sp.get("name", sid), "source_id": cid,
						"ends": convert_ends(eng, state, e.get("ends", {"type": "end_of_turn", "of": "caster"}), cid, tid)}})
			"no_opportunity_attacks":
				out.append({"op": "effect.add", "target": tid, "kind": "no_opportunity_attacks",
					"fields": {"name": sp.get("name", sid), "source_id": cid,
						"ends": convert_ends(eng, state, e.get("ends", {"type": "start_of_turn", "of": "target"}), cid, tid)}})
			"stabilize":
				out.append({"op": "magic.stabilize", "target": tid})
	return out


static func _dice_effect(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var c := state.creature(step["cid"])
	var expr: String = step["dice"]
	var res = eng.roll_cached(state, ctx, step, "r", c["id"], Dice.sides_list(expr), step.get("kind", ""))
	if res == null:
		return PAUSE
	var total := Dice.sum_with_signs(expr, res) + int(step.get("bonus", 0))
	var kind: String = step["kind"]
	eng.emit_roll(state, ctx, step, "r", {"roller_id": c["id"], "kind": "heal" if kind != "damage" else "damage",
		"dice": expr, "results": res, "modifier": int(step.get("bonus", 0)), "total": total, "target_id": step["target"],
		"label": spell_def(eng, str(step.get("spell_id", ""))).get("name", "")})
	match kind:
		"damage":
			var amt := int(floor(total * float(step.get("multiplier", 1.0))))
			ctx.push_front([{"op": "dmg.apply", "target": step["target"], "source": c["id"],
				"parts": [{"amount": amt, "type": step.get("damage_type", "force")}], "crit": false}])
		"heal":
			var extra := 0
			var sp_h := spell_def(eng, str(step.get("spell_id", "")))
			if Creature.has_feature(c, "disciple_of_life") and int(step.get("slot", 0)) > 0 and str(sp_h.get("resource_cost", "")) == "":
				extra = 2 + int(step.get("slot", 0))
				eng.emit(state, ctx, EventTypes.NOTE, {"text": "Disciple of Life: +%d HP" % extra})
			ctx.push_front([{"op": "heal.apply", "target": step["target"], "amount": total + extra, "source": c["id"], "reason": step.get("spell_id", "")}])
		"temp_hp":
			ctx.push_front([{"op": "temp.set", "target": step["target"], "amount": total}])
	return CONT


static func _collect_damage(effs: Array, out: Dictionary) -> void:
	for e in effs:
		if e.get("type", "") == "damage":
			out[str(e.get("dice", "")) + "|" + str(e.get("damage_type", ""))] = e


static func _area(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Plošné kouzlo: zranění se hází jednou pro všechny cíle, pak každý cíl hází záchranu.
	var c := state.creature(step["cid"])
	var sp := spell_def(eng, step["spell_id"])
	var slot := int(step.get("slot", 0))
	var dmg := {}
	for e in sp.get("effects", []):
		if e.get("type", "") == "save":
			_collect_damage(e.get("on_fail", []), dmg)
			_collect_damage(e.get("on_success", []), dmg)
	var keys: Array = dmg.keys()
	keys.sort()
	var sides: Array = []
	var exprs: Array = []
	for k in keys:
		var expr := scale_dice(str(dmg[k].get("dice", "")), sp, c, slot)
		exprs.append(expr)
		sides.append_array(Dice.sides_list(expr))
	var res = eng.roll_cached(state, ctx, step, "r", c["id"], sides, "Zranění: %s" % sp.get("name", ""))
	if res == null:
		return PAUSE
	var idx := 0
	var shared := {}
	var total_all := 0
	for i in keys.size():
		var n := Dice.sides_list(exprs[i]).size()
		var v := Dice.sum_with_signs(exprs[i], res.slice(idx, idx + n))
		idx += n
		shared[keys[i]] = v
		total_all += v
	if sides.size() > 0:
		eng.emit_roll(state, ctx, step, "r", {"roller_id": c["id"], "kind": "damage", "dice": "+".join(exprs), "results": res,
			"modifier": 0, "total": total_all, "label": sp.get("name", ""), "area": true})
	ctx.vars["shared_" + str(step["spell_id"])] = shared
	var steps: Array = []
	for tid in step.get("targets", []):
		for e in sp.get("effects", []):
			if e.get("type", "") == "save":
				steps.append({"op": "magic.save_target", "cid": c["id"], "target": tid, "spell_id": step["spell_id"], "slot": slot,
					"effect": e, "shared": shared})
			else:
				steps.append_array(effect_steps(eng, state, ctx, sp, c, str(tid), [e], slot, false))
	ctx.push_front(steps)
	return CONT


static func _save_target(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Jeden cíl hází záchranu proti kouzlu; zranění buď sdílené (oblast), nebo se hodí teď.
	var c := state.creature(step["cid"])
	var t := state.creature(step["target"])
	if t.is_empty() or Creature.is_dead(t):
		return CONT
	var sp := spell_def(eng, step["spell_id"])
	var e: Dictionary = step["effect"]
	var slot := int(step.get("slot", 0))
	var shared: Dictionary = step.get("shared", {})
	var cover := 0
	if not bool(e.get("ignore_cover", false)) and str(e.get("ability", "")) == "dex":
		cover = mini(2, state.cover_between(c, t))
	var on_fail: Array
	var on_succ: Array
	if shared.is_empty():
		# Jeden cíl: nejdřív záchrana, zranění se hází až podle výsledku.
		on_fail = effect_steps(eng, state, ctx, sp, c, t["id"], e.get("on_fail", []), slot, false)
		var succ_effs: Array = e.get("on_success", [])
		if int(sp.get("level", 0)) == 0 and succ_effs.is_empty() and Creature.has_feature(c, "potent_cantrip"):
			# Potent Cantrip (Evoker): úspěšná záchrana proti cantripu = polovina zranění, žádný další efekt.
			for fe in e.get("on_fail", []):
				if str(fe.get("type", "")) == "damage":
					var half: Dictionary = fe.duplicate()
					half["multiplier"] = 0.5
					succ_effs = succ_effs + [half]
		on_succ = effect_steps(eng, state, ctx, sp, c, t["id"], succ_effs, slot, false)
	else:
		on_fail = _outcome_steps(eng, state, ctx, sp, c, t["id"], e.get("on_fail", []), slot, shared)
		on_succ = _outcome_steps(eng, state, ctx, sp, c, t["id"], e.get("on_success", []), slot, shared)
	var vs := ""
	for fe2 in e.get("on_fail", []):
		if str(fe2.get("type", "")) == "add_condition" and vs == "":
			vs = str(fe2.get("condition", ""))
	ctx.push_front([{"op": "save.roll", "cid": t["id"], "ability": str(e.get("ability", "dex")),
		"dc": save_dc(sp, c), "source": c["id"], "label": sp.get("name", ""), "vs_condition": vs,
		"magic": not bool(sp.get("monster_action", false)), "cover": cover, "ignore_cover": bool(e.get("ignore_cover", false)), "on_fail": on_fail, "on_success": on_succ}])
	return CONT


static func _outcome_steps(eng, state: CombatState, ctx: ResolutionContext, sp: Dictionary, caster: Dictionary, tid: String,
		effs: Array, slot: int, shared: Dictionary) -> Array:
	var out: Array = []
	var dmg_parts: Array = []
	var rest: Array = []
	for e in effs:
		if e.get("type", "") == "damage":
			var key := str(e.get("dice", "")) + "|" + str(e.get("damage_type", ""))
			var v := int(floor(int(shared.get(key, 0)) * float(e.get("multiplier", 1.0))))
			dmg_parts.append({"amount": v, "type": e.get("damage_type", "force")})
		else:
			rest.append(e)
	if dmg_parts.size() > 0:
		out.append({"op": "dmg.apply", "target": tid, "source": caster["id"], "parts": dmg_parts, "crit": false})
	out.append_array(effect_steps(eng, state, ctx, sp, caster, tid, rest, slot, true))
	return out


static func _preserve_life(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Preserve Life (Life Domain): rozdělí 5× úroveň HP mezi zkrvavené (Bloodied) tvory do 30 ft, každého nejvýš
	# na polovinu maxima. Rozdělení automaticky: nejdřív nejvíc zranění (podle podílu HP).
	var c := state.creature(step["cid"])
	var pool := int(step.get("pool", 5))
	var cands: Array = []
	for o in state.creatures():
		if Creature.is_dead(o) or Creature.is_hostile(c, o):
			continue
		if o["id"] != c["id"] and state.gap_ft(c, o) > int(step.get("range_ft", 30)):
			continue
		var hm := int(o.get("hp_max", 1))
		if int(o.get("hp", 0)) * 2 <= hm and int(o.get("hp", 0)) < int(hm / 2):
			cands.append(o)
	cands.sort_custom(func(a, b): return float(a.get("hp", 0)) / maxf(1.0, float(a.get("hp_max", 1))) < float(b.get("hp", 0)) / maxf(1.0, float(b.get("hp_max", 1))))
	var steps: Array = []
	for o2 in cands:
		if pool <= 0:
			break
		var room := int(int(o2.get("hp_max", 1)) / 2) - int(o2.get("hp", 0))
		var give := mini(room, pool)
		if give > 0:
			pool -= give
			steps.append({"op": "heal.apply", "target": o2["id"], "amount": give, "source": c["id"], "reason": "preserve_life"})
	if steps.is_empty():
		eng.emit(state, ctx, EventTypes.NOTE, {"text": "Preserve Life: v dosahu není nikdo zkrvavený."})
		return CONT
	ctx.push_front(steps)
	return CONT


static func _mm_shield(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var t := state.creature(step["target"])
	if t.is_empty() or not AttackAction.can_cast_shield(state, t) or Creature.has_effect(t, "mm_immunity"):
		return CONT
	if step.get("_asked", false):
		var ans: Dictionary = eng.take_answer(ctx)
		if str(ans.get("choice", "no")) == "yes" and AttackAction.can_cast_shield(state, t):
			AttackAction.cast_shield(eng, state, ctx, t["id"])
		return CONT
	step["_asked"] = true
	var c := state.creature(step["cid"])
	return eng.ask(state, ctx, "shield", t["id"], {"attacker": c.get("name", ""), "attacker_id": c.get("id", ""),
		"text": "%s na tebe sesílá Magic Missile. Seslat Shield (imunita vůči Magic Missile)?" % c.get("name", "")})


static func _mm_damage(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var c := state.creature(step["cid"])
	var assign: Array = step["assign"]
	var expr: String = step["dice"]
	var sides: Array = []
	for i in assign.size():
		sides.append_array(Dice.sides_list(expr))
	var res = eng.roll_cached(state, ctx, step, "r", c["id"], sides, "Magic Missile")
	if res == null:
		return PAUSE
	var per := Dice.sides_list(expr).size()
	var by_target := {}
	var total := 0
	for i in assign.size():
		var v := Dice.sum_with_signs(expr, res.slice(i * per, (i + 1) * per))
		by_target[assign[i]] = int(by_target.get(assign[i], 0)) + v
		total += v
	eng.emit_roll(state, ctx, step, "r", {"roller_id": c["id"], "kind": "damage", "dice": "%d×(%s)" % [assign.size(), expr],
		"sides": sides, "results": res, "modifier": 0, "total": total, "label": "Magic Missile"})
	var steps: Array = []
	var keys: Array = by_target.keys()
	keys.sort()
	for tid in keys:
		steps.append({"op": "dmg.apply", "target": tid, "source": c["id"], "magic_missile": true,
			"parts": [{"amount": int(by_target[tid]), "type": step.get("damage_type", "force")}], "crit": false})
	ctx.push_front(steps)
	return CONT
