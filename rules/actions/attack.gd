# attack.gd – akce Attack: útok zbraní / beze zbraně (Damage, Grapple, Shove), útok druhou lehkou
# zbraní (Light/Nick), Cleave, příležitostný útok. Kroky:
#   attack.declare → attack.roll → [attack.shield] → attack.resolve → attack.damage → dmg.apply
#   → attack.mastery → attack.after
class_name AttackAction
extends RefCounted

const CONT := 0
const PAUSE := 1


static func get_attack(c: Dictionary, attack_id: String) -> Dictionary:
	if attack_id == "unarmed" or attack_id == "":
		return Creature.unarmed_attack(c)
	return Creature.find_attack(c, attack_id)


static func can_use_attack(c: Dictionary, atk: Dictionary) -> bool:
	return not atk.is_empty()


static func validate(eng, state: CombatState, actor: Dictionary, action: Dictionary) -> String:
	var mode: String = action.get("mode", "main")
	var variant: String = action.get("variant", "damage")
	var atk := get_attack(actor, str(action.get("attack_id", "")))
	if variant == "grapple" or variant == "shove":
		atk = Creature.unarmed_attack(actor)
	if atk.is_empty():
		return "Neznámý útok."
	var target := state.creature(str(action.get("target_id", "")))
	if target.is_empty() or target["id"] == actor["id"]:
		return "Neplatný cíl."
	if Creature.is_dead(target):
		return "Cíl je mrtvý."
	var ch := Conditions.get_entry(actor, "charmed")
	if not ch.is_empty() and str(ch.get("source", "")) == target["id"]:
		return "Okouzlený tvor nemůže útočit na toho, kdo ho okouzlil."
	var turn: Dictionary = actor.get("turn", {})
	var on_turn: bool = state.current_id() == actor["id"]
	match mode:
		"main":
			if on_turn:
				var why := main_attack_block(eng, state, actor, str(atk.get("id", "")))
				if why != "":
					return why
			elif not bool(turn.get("ready_window", false)) or int(turn.get("reaction", 0)) <= 0:
				return "Nemáš připravenou akci."
		"offhand":
			var light_wid: String = str(eng.flag_value(state, actor["id"], "light_attack", ""))
			if light_wid == "":
				return "Nejdřív zaútoč lehkou zbraní akcí Attack."
			if not atk.get("properties", []).has("light") or str(atk.get("weapon_id", "")) == light_wid:
				return "Druhý útok musí být jinou lehkou zbraní."
			if eng.flag(state, actor["id"], "offhand_done"):
				return "Útok druhou zbraní už proběhl."
			if not nick_available(eng, state, actor, atk, light_wid) and int(turn.get("bonus", 0)) <= 0:
				return "Nemáš bonusovou akci."
		"cleave":
			var cl = eng.flag_value(state, actor["id"], "cleave_ready", {})
			if typeof(cl) != TYPE_DICTIONARY or cl.is_empty():
				return "Cleave není k dispozici."
			var first := state.creature(str(cl.get("target", "")))
			if target["id"] == str(cl.get("target", "")):
				return "Cleave musí zasáhnout jiného tvora."
			if not first.is_empty() and state.gap_ft(first, target) > 5:
				return "Druhý cíl musí být do 5 stop od prvního."
			atk = get_attack(actor, str(cl.get("attack_id", "")))
		_:
			return "Neznámý režim útoku."
	if variant == "grapple" or variant == "shove":
		if Ability.size_index(str(target.get("size", "medium"))) > Ability.size_index(str(actor.get("size", "medium"))) + 1:
			return "Cíl je příliš velký (max o 1 velikost větší)."
	var dist := state.gap_ft(actor, target)
	if atk.get("kind", "melee") == "melee":
		if dist > int(atk.get("reach", 5)):
			return "Cíl je mimo dosah (%d ft)." % dist
	else:
		var rng: Array = atk.get("range", [80, 320])
		if dist > int(rng[1]):
			return "Cíl je mimo dostřel (%d ft)." % dist
	if state.cover_between(actor, target) >= 3:
		return "Cíl je za úplným krytím."
	return ""


# --- Více útoků jednou akcí (Extra Attack, Multiattack) ----------------------------------------
# attacks_per_action = počet útoků za akci Attack. Monstra mají navíc multiattack.attacks = {id: nejvýš kolikrát};
# útok, který tam není, je samostatná akce (jeden útok). Postavy (prázdné omezení) útoky kombinují libovolně.

static func multi_caps(c: Dictionary) -> Dictionary:
	return c.get("multiattack", {}).get("attacks", {})


static func _multi_used(eng, state: CombatState, c: Dictionary) -> Dictionary:
	var u = eng.flag_value(state, c["id"], "multi_used", {})
	return u if u is Dictionary else {}


static func continues_multi(eng, state: CombatState, c: Dictionary, key: String) -> bool:
	# Navazuje útok na už rozehranou akci Attack (bez utracení další akce)?
	if int(c.get("turn", {}).get("attacks_left", 0)) <= 0:
		return false
	var caps := multi_caps(c)
	return caps.is_empty() or int(_multi_used(eng, state, c).get(key, 0)) < int(caps.get(key, 0))


static func main_attack_block(eng, state: CombatState, c: Dictionary, key: String) -> String:
	if continues_multi(eng, state, c, key) or int(c.get("turn", {}).get("action", 0)) > 0:
		return ""
	if int(c.get("turn", {}).get("attacks_left", 0)) > 0:
		return "Tenhle útok už v Multiattacku použít nejde."
	return "Nemáš akci."


static func spend_main_attack(eng, state: CombatState, ctx: ResolutionContext, c: Dictionary, key: String) -> void:
	var used := {}
	if continues_multi(eng, state, c, key):
		used = _multi_used(eng, state, c).duplicate()
		eng.spend(state, ctx, c["id"], "attacks_left")
	else:
		var caps := multi_caps(c)
		var per := int(c.get("attacks_per_action", 1)) if caps.is_empty() or caps.has(key) else 1
		var before := int(c.get("turn", {}).get("attacks_left", 0))
		eng.spend(state, ctx, c["id"], "action")
		if per > 1 or before > 0:
			eng.restore(state, ctx, c["id"], "attacks_left", per - 1)
	if not multi_caps(c).is_empty():
		used[key] = int(used.get(key, 0)) + 1
		eng.set_flag(state, ctx, c["id"], "multi_used", used)


static func nick_available(eng, state: CombatState, actor: Dictionary, atk: Dictionary, first_wid: String) -> bool:
	if eng.flag(state, actor["id"], "nick_used"):
		return false
	var m: Array = actor.get("masteries", [])
	if str(atk.get("mastery", "")) == "nick":
		return true
	var first := Creature.find_attack(actor, first_wid)
	if not first.is_empty() and str(first.get("mastery", "")) == "nick":
		return true
	return m.has(first_wid) and false


static func begin(eng, state: CombatState, ctx: ResolutionContext) -> void:
	var a: Dictionary = ctx.action
	ctx.push_back([{"op": "attack.declare", "attacker": ctx.actor_id, "target": str(a.get("target_id", "")),
		"attack_id": str(a.get("attack_id", "")), "mode": str(a.get("mode", "main")),
		"variant": str(a.get("variant", "damage")), "shove": str(a.get("shove", "prone"))}])


static func opportunity_steps(reactor_id: String, mover_id: String, attack_id: String) -> Array:
	return [{"op": "attack.declare", "attacker": reactor_id, "target": mover_id, "attack_id": attack_id,
		"mode": "opportunity", "variant": "damage"}]


static func exec(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	match step["op"]:
		"attack.declare":
			return _declare(eng, state, ctx, step)
		"attack.roll":
			return _roll(eng, state, ctx, step)
		"attack.shield":
			return _shield(eng, state, ctx, step)
		"attack.parry":
			return _parry(eng, state, ctx, step)
		"attack.hp_max_drain":
			return _hp_max_drain(eng, state, ctx, step)
		"attack.resolve":
			return _resolve(eng, state, ctx, step)
		"attack.damage":
			return _damage(eng, state, ctx, step)
		"attack.mastery":
			return _mastery(eng, state, ctx, step)
		"attack.after":
			return _after(eng, state, ctx, step)
	return CONT


static func _declare(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var a := state.creature(step["attacker"])
	var t := state.creature(step["target"])
	if a.is_empty() or t.is_empty() or not Creature.is_active(a) or Creature.is_dead(t):
		return CONT
	var mode: String = step["mode"]
	var variant: String = step.get("variant", "damage")
	var atk: Dictionary
	if mode == "cleave":
		var cl = eng.flag_value(state, a["id"], "cleave_ready", {})
		atk = get_attack(a, str(cl.get("attack_id", ""))) if typeof(cl) == TYPE_DICTIONARY else {}
	else:
		atk = get_attack(a, str(step.get("attack_id", "")))
	if variant != "damage":
		atk = Creature.unarmed_attack(a)
	if atk.is_empty():
		return CONT
	var aid := int(ctx.vars.get("_aid", 0)) + 1
	ctx.vars["_aid"] = aid
	var on_turn: bool = state.current_id() == a["id"]
	match mode:
		"main":
			if on_turn:
				spend_main_attack(eng, state, ctx, a, str(atk.get("id", "")))
			else:
				eng.spend(state, ctx, a["id"], "reaction")
				eng.restore(state, ctx, a["id"], "ready_window", 0)
		"offhand":
			var light_wid: String = str(eng.flag_value(state, a["id"], "light_attack", ""))
			if nick_available(eng, state, a, atk, light_wid):
				eng.set_flag(state, ctx, a["id"], "nick_used")
			else:
				eng.spend(state, ctx, a["id"], "bonus")
			eng.set_flag(state, ctx, a["id"], "offhand_done")
		"cleave":
			eng.set_flag(state, ctx, a["id"], "cleave_used")
			eng.set_flag(state, ctx, a["id"], "cleave_ready", {})
		"opportunity":
			eng.spend(state, ctx, a["id"], "reaction")
	eng.emit(state, ctx, EventTypes.ATTACK_DECLARED, {"attacker_id": a["id"], "target_id": t["id"],
		"attack_id": atk.get("id", ""), "name": atk.get("name", ""), "mode": mode, "variant": variant,
		"kind": atk.get("kind", "melee")})
	var common := {"attacker": a["id"], "target": t["id"], "atk": atk, "mode": mode, "variant": variant, "aid": aid}
	if variant == "grapple" or variant == "shove":
		var dc := 8 + Creature.amod(a, "str") + int(a.get("pb", 2))
		var use_ab := "str" if Creature.save_bonus(t, "str") >= Creature.save_bonus(t, "dex") else "dex"
		var on_fail: Array = []
		if variant == "grapple":
			on_fail = [{"op": "cond.add", "target": t["id"], "condition": "grappled", "source": a["id"]}]
		elif str(step.get("shove", "prone")) == "push":
			on_fail = [{"op": "move.forced", "cid": t["id"], "from": a["id"], "cells": 1, "reason": "shove"}]
		else:
			on_fail = [{"op": "cond.add", "target": t["id"], "condition": "prone", "source": a["id"]}]
		ctx.push_front([{"op": "save.roll", "cid": t["id"], "ability": use_ab, "dc": dc, "source": a["id"],
			"label": "Grapple" if variant == "grapple" else "Shove", "on_fail": on_fail}])
		return CONT
	var s1 := common.duplicate(true)
	s1["op"] = "attack.roll"
	ctx.push_front([s1])
	return CONT


static func attack_advantage(eng, state: CombatState, a: Dictionary, t: Dictionary, atk: Dictionary) -> Dictionary:
	var adv := false
	var dis := false
	var reasons: Array = []
	var consume: Array = []  # [[creature_id, eid], ...]
	var ranged: bool = atk.get("kind", "melee") != "melee"
	var dist := state.gap_ft(a, t)
	# Útočník
	if Conditions.has(a, "invisible") and not state.can_see(t, a):
		adv = true
		reasons.append("+neviditelný útočník")
	if not state.can_see(a, t):
		dis = true
		reasons.append("-nevidí cíl")
	if Conditions.has(a, "poisoned"):
		dis = true
		reasons.append("-Poisoned")
	if Conditions.has(a, "frightened"):
		dis = true
		reasons.append("-Frightened")
	if Conditions.has(a, "prone"):
		dis = true
		reasons.append("-Prone")
	if Conditions.has(a, "restrained"):
		dis = true
		reasons.append("-Restrained")
	var gr := Conditions.get_entry(a, "grappled")
	if not gr.is_empty() and str(gr.get("source", "")) != t["id"]:
		dis = true
		reasons.append("-Grappled")
	for e in Creature.effects_of(a, "dis_next_attack"):
		dis = true
		reasons.append("-" + str(e.get("name", "Sap")))
		consume.append([a["id"], int(e["eid"])])
	for e in Creature.effects_of(a, "adv_next_attack_vs"):
		if str(e.get("vs", "")) == t["id"]:
			adv = true
			reasons.append("+Vex")
			consume.append([a["id"], int(e["eid"])])
	for e in Creature.effects_of(a, "adv_next_attack"):
		adv = true
		reasons.append("+" + str(e.get("name", "výhoda")))
		consume.append([a["id"], int(e["eid"])])
	if ranged:
		var rng: Array = atk.get("range", [80, 320])
		if dist > int(rng[0]):
			dis = true
			reasons.append("-dlouhá vzdálenost")
		for e in state.enemies_of(a):
			if not Creature.is_active(e) or Conditions.is_incapacitated(e):
				continue
			if state.gap_ft(a, e) <= 5 and state.can_see(e, a):
				dis = true
				reasons.append("-nepřítel vedle")
				break
	if Creature.has_feature(a, "pack_tactics"):
		for al in state.allies_of(a):
			if Creature.is_active(al) and not Conditions.is_incapacitated(al) and state.gap_ft(al, t) <= 5:
				adv = true
				reasons.append("+Pack Tactics")
				break
	if Creature.has_feature(a, "bloodied_frenzy") and Creature.is_bloodied(a):
		adv = true
		reasons.append("+Bloodied Frenzy")
	if state.in_authority_aura(a):
		adv = true
		reasons.append("+Aura of Authority")
	# Cíl
	if Conditions.has(t, "invisible") and not state.can_see(a, t):
		pass  # už pokryto "nevidí cíl"
	for cnd in ["blinded", "paralyzed", "petrified", "restrained", "stunned", "unconscious"]:
		if Conditions.has(t, cnd):
			adv = true
			reasons.append("+" + Conditions.label(cnd))
			break
	if Conditions.has(t, "prone"):
		if dist <= 5:
			adv = true
			reasons.append("+Prone cíl vedle")
		else:
			dis = true
			reasons.append("-Prone cíl daleko")
	if Creature.has_effect(t, "dodge") and state.can_see(t, a) and not Conditions.is_incapacitated(t) and Creature.current_speed(t) > 0:
		dis = true
		reasons.append("-Dodge")
	for e in Creature.effects_of(t, "adv_next_attack_against"):
		adv = true
		reasons.append("+" + str(e.get("name", "výhoda")))
		consume.append([t["id"], int(e["eid"])])
		break
	for e in Creature.effects_of(t, "help_attack"):
		if str(e.get("side", "")) == str(a.get("side", "")) and str(e.get("source_id", "")) != a["id"]:
			adv = true
			reasons.append("+Help")
			consume.append([t["id"], int(e["eid"])])
			break
	return {"mode": Dice.combine_adv(adv, dis), "reasons": reasons, "consume": consume}


static func crit_threshold(a: Dictionary, atk: Dictionary) -> int:
	if Creature.has_feature(a, "improved_critical") and str(atk.get("source", "weapon")) != "spell":
		return 19
	return 20


static func _roll(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var a := state.creature(step["attacker"])
	var t := state.creature(step["target"])
	if a.is_empty() or t.is_empty() or Creature.is_dead(t):
		return CONT
	var atk: Dictionary = step["atk"]
	if not step.has("_adv"):
		step["_adv"] = attack_advantage(eng, state, a, t, atk)
	var advd: Dictionary = step["_adv"]
	var mode: String = advd["mode"]
	var sides: Array = [20] if Dice.d20_count(mode) == 1 else [20, 20]
	var bless_n := 0
	if Creature.has_effect(a, "bless"):
		sides.append(4)
		bless_n = 1
	var res = eng.roll_cached(state, ctx, step, "r", a["id"], sides, "Útok: %s" % atk.get("name", ""))
	if res == null:
		return PAUSE
	var d20s: Array = res.slice(0, Dice.d20_count(mode))
	var kept := Dice.pick_d20(d20s, mode)
	if kept == 1 and Creature.has_feature(a, "luck"):
		kept = eng.dice.roll_die(20)
		advd["reasons"].append("Luck přehoz")
	var bless := 0
	if bless_n > 0:
		bless = int(res[res.size() - 1])
	var to_hit := int(atk.get("to_hit", 0)) + Conditions.d20_penalty(a)
	for e in Creature.effects_of(a, "attack_bonus"):
		to_hit += int(e.get("value", 0))
	var total := kept + to_hit + bless
	var cover := 0 if bool(atk.get("ignore_cover", false)) else state.cover_between(a, t)
	var ac := Creature.current_ac(t) + TacticalGrid.cover_bonus(cover)
	var nat := kept
	var crit_on := crit_threshold(a, atk)
	var hit := nat >= crit_on or (nat != 1 and total >= ac)
	var crit := hit and nat >= crit_on
	if hit and not crit and state.gap_ft(a, t) <= 5:
		for cnd in Conditions.AUTO_CRIT_WITHIN_5:
			if Conditions.has(t, cnd):
				crit = true
	eng.emit_roll(state, ctx, step, "r", {"roller_id": a["id"], "kind": "attack", "dice": "%dd20" % d20s.size(),
		"results": res, "kept": [kept], "modifier": to_hit, "bless": bless, "total": total, "adv": mode,
		"reasons": advd["reasons"], "ac": ac, "cover": cover, "target_id": t["id"], "nat": nat,
		"label": atk.get("name", "")})
	ctx.vars["atk_%d" % int(step["aid"])] = {"nat": nat, "total": total, "hit": hit, "crit": crit, "ac": ac,
		"cover": cover, "mode": mode}
	# Útok ruší skrytí (Hide).
	var inv := Conditions.get_entry(a, "invisible")
	if not inv.is_empty() and str(inv.get("tag", "")) == "hide":
		eng.remove_condition(state, ctx, a["id"], "invisible", "attack")
	for pair in advd["consume"]:
		eng.remove_effect(state, ctx, str(pair[0]), int(pair[1]), "used")
	var next: Array = []
	var base := step.duplicate(true)
	base.erase("r")
	base.erase("_adv")
	base.erase("_waiting")
	if hit and nat < crit_on and can_cast_shield(state, t) and total < ac + 5:
		var s := base.duplicate(true)
		s["op"] = "attack.shield"
		next.append(s)
	if hit and nat < crit_on and can_parry(t, atk) and total < ac + int(t.get("parry", 0)):
		var pr := base.duplicate(true)
		pr["op"] = "attack.parry"
		next.append(pr)
	var r2 := base.duplicate(true)
	r2["op"] = "attack.resolve"
	next.append(r2)
	ctx.push_front(next)
	return CONT


static func can_parry(t: Dictionary, atk: Dictionary) -> bool:
	return int(t.get("parry", 0)) > 0 and str(atk.get("kind", "melee")) == "melee" and Creature.has_reaction(t)


static func _parry(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Parry (statblok): reakce po zásahu na blízko, +N k AC proti tomuto útoku.
	var t := state.creature(step["target"])
	var key := "atk_%d" % int(step["aid"])
	var r: Dictionary = ctx.vars.get(key, {})
	if t.is_empty() or not bool(r.get("hit", false)) or not can_parry(t, step["atk"]):
		return CONT
	var bonus := int(t.get("parry", 0))
	if step.get("_asked", false):
		var ans: Dictionary = eng.take_answer(ctx)
		if str(ans.get("choice", "no")) == "yes":
			eng.spend(state, ctx, t["id"], "reaction")
			r["ac"] = int(r.get("ac", 0)) + bonus
			if int(r.get("total", 0)) < int(r["ac"]):
				r["hit"] = false
				r["crit"] = false
				r["parried"] = true
			ctx.vars[key] = r
		return CONT
	step["_asked"] = true
	var a := state.creature(step["attacker"])
	return eng.ask(state, ctx, "parry", t["id"], {"attacker": a.get("name", ""), "attacker_id": a.get("id", ""),
		"total": int(r.get("total", 0)), "ac": int(r.get("ac", 0)),
		"text": "%s zasahuje %s (%d proti AC %d). Odrazit reakcí (Parry, +%d AC)?" % [a.get("name", ""), t.get("name", ""),
			int(r.get("total", 0)), int(r.get("ac", 0)), bonus]})


static func _hp_max_drain(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Life Drain: maximum HP klesne o právě utržené zranění. Na nule cíl umírá.
	var t := state.creature(step["target"])
	var dealt := int(ctx.vars.get("dealt_" + str(step["target"]), 0))
	if t.is_empty() or Creature.is_dead(t) or dealt <= 0:
		return CONT
	var before := int(t.get("hp_max", 1))
	var after := maxi(0, before - dealt)
	eng.emit(state, ctx, EventTypes.HP_MAX_CHANGED, {"target_id": t["id"], "hp_max_before": before, "hp_max_after": maxi(1, after),
		"hp_before": int(t.get("hp", 0)), "hp_after": mini(int(t.get("hp", 0)), maxi(1, after)), "amount": -dealt, "reason": "life_drain"})
	if after <= 0:
		eng.end_concentration(state, ctx, t["id"], "death")
		eng.emit(state, ctx, EventTypes.DIED, {"creature_id": t["id"], "reason": "hp_max_zero"})
	return CONT


static func on_hit_applies(oh: Dictionary, t: Dictionary) -> bool:
	# Omezení efektu při zásahu: velikost cíle a typ tvora (např. Ghoul: ne na nemrtvé a elfy).
	if oh.has("max_size") and Ability.size_index(str(t.get("size", "medium"))) > Ability.size_index(str(oh["max_size"])):
		return false
	if (oh.get("not_types", []) as Array).has(str(t.get("creature_type", "humanoid"))):
		return false
	return not (oh.get("not_species", []) as Array).has(str(t.get("species", "")))


static func on_hit_steps(eng, state: CombatState, a: Dictionary, t: Dictionary, atk: Dictionary, effs: Array) -> Array:
	# Efekty při zásahu ze statblocku → kroky.
	var out: Array = []
	for oh in effs:
		if not on_hit_applies(oh, t):
			continue
		var ends: Dictionary = MagicAction.convert_ends(eng, state, oh.get("ends", {}), a["id"], t["id"])
		match str(oh.get("type", "")):
			"add_condition":
				var s := {"op": "cond.add", "target": t["id"], "condition": oh.get("condition", ""), "source": a["id"], "ends": ends}
				if oh.has("escape_dc"):
					s["extra"] = {"escape_dc": int(oh["escape_dc"])}
				out.append(s)
			"save":
				var conds: Array = []
				for x in oh.get("on_fail", []):
					if str(x.get("type", "")) == "add_condition":
						conds.append(str(x.get("condition", "")))
				out.append({"op": "save.roll", "cid": t["id"], "ability": oh.get("ability", "con"), "dc": int(oh.get("dc", 10)),
					"source": a["id"], "label": atk.get("name", ""), "vs_condition": conds[0] if conds.size() > 0 else "",
					"on_fail": on_hit_steps(eng, state, a, t, atk, oh.get("on_fail", []))})
			"push":
				out.append({"op": "move.forced", "cid": t["id"], "from": a["id"], "cells": int(int(oh.get("distance_ft", 10)) / 5), "reason": "push"})
			"hp_max_drain":
				out.append({"op": "attack.hp_max_drain", "target": t["id"]})
			"next_attack_advantage":
				out.append({"op": "effect.add", "target": t["id"], "kind": "adv_next_attack_against",
					"fields": {"name": str(atk.get("name", "")), "source_id": a["id"], "ends": ends}})
			"next_attack_disadvantage":
				out.append({"op": "effect.add", "target": t["id"], "kind": "dis_next_attack",
					"fields": {"name": str(atk.get("name", "")), "source_id": a["id"], "ends": ends}})
	return out


static func can_cast_shield(state: CombatState, t: Dictionary) -> bool:
	if not t.get("spells", []).has("shield"):
		return false
	if not Creature.has_reaction(t):
		return false
	if int(t.get("free_casts", {}).get("shield", {}).get("current", 0)) > 0:
		return true
	# Jeden slot za tah (pravidla 2024) – platí i pro reakce.
	if Creature.flag(state.turn_id(), t, "slot_spent"):
		return false
	return Creature.spell_slots_available(t, 1).size() > 0


static func cast_shield(eng, state: CombatState, ctx: ResolutionContext, tid: String) -> void:
	var t := state.creature(tid)
	eng.spend(state, ctx, tid, "reaction")
	if int(t.get("free_casts", {}).get("shield", {}).get("current", 0)) > 0:
		eng.spend(state, ctx, tid, "free:shield")
	else:
		var slots := Creature.spell_slots_available(t, 1)
		eng.spend(state, ctx, tid, "slot:%d" % int(slots[0]))
		eng.set_flag(state, ctx, tid, "slot_spent")
	eng.emit(state, ctx, EventTypes.SPELL_CAST, {"caster_id": tid, "spell_id": "shield", "name": "Shield", "targets": [tid], "reaction": true})
	var ends: Dictionary = eng.ends_start_next(state, tid)
	eng.add_effect(state, ctx, tid, "ac_bonus", {"value": 5, "name": "Shield", "source_id": tid, "ends": ends})
	eng.add_effect(state, ctx, tid, "mm_immunity", {"name": "Shield", "source_id": tid, "ends": ends})


static func _shield(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var t := state.creature(step["target"])
	var key := "atk_%d" % int(step["aid"])
	var r: Dictionary = ctx.vars.get(key, {})
	if t.is_empty() or not can_cast_shield(state, t):
		return CONT
	if step.get("_asked", false):
		var ans: Dictionary = eng.take_answer(ctx)
		if str(ans.get("choice", "no")) == "yes" and can_cast_shield(state, t):
			cast_shield(eng, state, ctx, t["id"])
			var new_ac := Creature.current_ac(state.creature(t["id"])) + TacticalGrid.cover_bonus(int(r.get("cover", 0)))
			r["ac"] = new_ac
			if int(r.get("total", 0)) < new_ac:
				r["hit"] = false
				r["crit"] = false
				r["shielded"] = true
			ctx.vars[key] = r
		return CONT
	step["_asked"] = true
	var a := state.creature(step["attacker"])
	return eng.ask(state, ctx, "shield", t["id"], {"attacker": a.get("name", ""), "attacker_id": a.get("id", ""),
		"total": int(r.get("total", 0)), "ac": int(r.get("ac", 0)),
		"text": "%s tě zasahuje (%d proti AC %d). Seslat Shield (+5 AC)?" % [a.get("name", ""), int(r.get("total", 0)), int(r.get("ac", 0))]})


static func _resolve(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var r: Dictionary = ctx.vars.get("atk_%d" % int(step["aid"]), {})
	var atk: Dictionary = step["atk"]
	var a := state.creature(step["attacker"])
	var t := state.creature(step["target"])
	eng.emit(state, ctx, EventTypes.ATTACK_RESOLVED, {"attacker_id": step["attacker"], "target_id": step["target"],
		"source_id": atk.get("id", ""), "source": atk.get("source", "weapon"), "name": atk.get("name", ""), "hit": bool(r.get("hit", false)),
		"crit": bool(r.get("crit", false)), "total": int(r.get("total", 0)), "ac": int(r.get("ac", 0)),
		"shielded": bool(r.get("shielded", false)), "parried": bool(r.get("parried", false)), "kind": atk.get("kind", "melee")})
	var next: Array = []
	var base := step.duplicate(true)
	if bool(r.get("hit", false)):
		var d := base.duplicate(true)
		d["op"] = "attack.damage"
		next.append(d)
		var m := base.duplicate(true)
		m["op"] = "attack.mastery"
		next.append(m)
	elif str(atk.get("source", "")) == "spell" and Creature.has_feature(a, "potent_cantrip") and int(atk.get("slot", 0)) == 0 \
			and atk.get("damage", []).size() > 0 and int(MagicAction.spell_def(eng, str(atk.get("spell_id", ""))).get("level", 0)) == 0:
		# Potent Cantrip (Evoker): minutí cantripem = polovina zranění, žádný další efekt.
		var pd: Dictionary = atk["damage"][0]
		next.append({"op": "magic.dice", "kind": "damage", "cid": a["id"], "target": t["id"], "spell_id": str(atk.get("spell_id", "")),
			"dice": str(pd.get("dice", "1d4")), "bonus": int(pd.get("bonus", 0)), "damage_type": str(pd.get("type", "force")), "multiplier": 0.5})
		next.append({"op": "emit.event", "type": EventTypes.NOTE, "data": {"text": "Potent Cantrip: polovina zranění i při minutí."}})
	else:
		# Graze: minutí → zranění = modifikátor vlastnosti útoku.
		if str(atk.get("mastery", "")) == "graze" and int(atk.get("ability_mod", 0)) > 0 and step.get("mode", "") != "opportunity_none":
			var dt: String = atk.get("damage", [{}])[0].get("type", "slashing")
			next.append({"op": "emit.event", "type": EventTypes.NOTE, "data": {"text": "Graze: %s utrží %d i při minutí." % [t.get("name", ""), int(atk["ability_mod"])]}})
			next.append({"op": "dmg.apply", "target": t["id"], "source": a["id"],
				"parts": [{"amount": int(atk["ability_mod"]), "type": dt}], "crit": false})
	var af := base.duplicate(true)
	af["op"] = "attack.after"
	next.append(af)
	ctx.push_front(next)
	return CONT


static func sneak_attack_eligible(eng, state: CombatState, a: Dictionary, t: Dictionary, atk: Dictionary, mode: String) -> bool:
	if not Creature.has_feature(a, "sneak_attack"):
		return false
	if eng.flag(state, a["id"], "sneak_used"):
		return false
	var props: Array = atk.get("properties", [])
	if not (props.has("finesse") or atk.get("kind", "melee") == "ranged"):
		return false
	if str(atk.get("source", "weapon")) == "spell":
		return false
	if mode == "adv":
		return true
	if mode == "dis":
		return false
	for al in state.allies_of(a):
		if Creature.is_active(al) and not Conditions.is_incapacitated(al) and state.gap_ft(al, t) <= 5:
			return true
	return false


static func _damage(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var a := state.creature(step["attacker"])
	var t := state.creature(step["target"])
	if a.is_empty() or t.is_empty():
		return CONT
	var atk: Dictionary = step["atk"]
	var r: Dictionary = ctx.vars.get("atk_%d" % int(step["aid"]), {})
	var crit := bool(r.get("crit", false))
	var mode: String = r.get("mode", "none")
	var parts: Array = atk.get("damage", []).duplicate(true)
	var is_weapon: bool = str(atk.get("source", "weapon")) in ["weapon", "natural", "unarmed"]
	# Lehká zbraň druhou rukou / Cleave: bez modifikátoru vlastnosti (pokud není záporný).
	var strip_mod: bool = (step["mode"] == "offhand" and not Creature.has_feature(a, "fighting_style_two_weapon")) or step["mode"] == "cleave"
	if strip_mod:
		for p in parts:
			p["bonus"] = mini(int(p.get("bonus", 0)), 0)
	if mode == "adv":
		for b in atk.get("bonus_if_advantage", []):
			parts.append({"dice": b.get("dice", ""), "bonus": 0, "type": b.get("type", "")})
	if not step.has("_sneak"):
		step["_sneak"] = sneak_attack_eligible(eng, state, a, t, atk, mode)
	if bool(step["_sneak"]):
		parts.append({"dice": str(a.get("sneak_dice", "1d6")), "bonus": 0,
			"type": parts[0].get("type", "piercing") if parts.size() > 0 else "piercing", "sneak": true})
	var savage: bool = is_weapon and str(atk.get("source", "")) != "unarmed" and Creature.has_feature(a, "savage_attacker") \
		and not eng.flag(state, a["id"], "savage_used") and parts.size() > 0 and str(parts[0].get("dice", "")) != ""
	if not step.has("_savage"):
		step["_savage"] = savage
	savage = bool(step["_savage"])
	var sides: Array = []
	for p in parts:
		sides.append_array(Dice.sides_list(str(p.get("dice", "")), crit))
	var extra_sides: Array = []
	if savage:
		extra_sides = Dice.sides_list(str(parts[0].get("dice", "")), crit)
	var all_sides := sides + extra_sides
	var res = eng.roll_cached(state, ctx, step, "dr", a["id"], all_sides, "Zranění: %s" % atk.get("name", ""))
	if res == null:
		return PAUSE
	var gwf: bool = bool(atk.get("gwf", false))
	var idx := 0
	var totals := {}
	var detail: Array = []
	var weapon_dice_count := Dice.sides_list(str(parts[0].get("dice", "")), crit).size() if parts.size() > 0 else 0
	var savage_used := false
	for pi in parts.size():
		var p: Dictionary = parts[pi]
		var n := Dice.sides_list(str(p.get("dice", "")), crit).size()
		var vals: Array = res.slice(idx, idx + n)
		idx += n
		if pi == 0 and savage and extra_sides.size() == n:
			var alt: Array = res.slice(sides.size(), sides.size() + n)
			if _sum_gwf(alt, gwf and pi == 0) > _sum_gwf(vals, gwf and pi == 0):
				vals = alt
			savage_used = true
		var s := _sum_gwf(vals, gwf and pi == 0) + int(p.get("bonus", 0))
		s = maxi(0, s) if pi > 0 else s
		var dt: String = p.get("type", "bludgeoning")
		totals[dt] = int(totals.get(dt, 0)) + s
		detail.append({"dice": p.get("dice", ""), "results": vals, "bonus": int(p.get("bonus", 0)), "type": dt,
			"sneak": bool(p.get("sneak", false))})
	var out_parts: Array = []
	var total := 0
	for dt in totals:
		var v := maxi(0, int(totals[dt]))
		out_parts.append({"amount": v, "type": dt})
		total += v
	if total <= 0 and out_parts.size() > 0:
		out_parts[0]["amount"] = maxi(1 if atk.get("min_one", false) else 0, int(out_parts[0]["amount"]))
	eng.emit_roll(state, ctx, step, "dr", {"roller_id": a["id"], "kind": "damage", "dice": _dice_summary(parts, crit),
		"results": res, "parts": detail, "modifier": 0, "total": total, "crit": crit, "target_id": t["id"],
		"label": atk.get("name", ""), "savage": savage_used, "sneak": bool(step["_sneak"])})
	if bool(step["_sneak"]):
		eng.set_flag(state, ctx, a["id"], "sneak_used")
	if savage_used:
		eng.set_flag(state, ctx, a["id"], "savage_used")
	ctx.push_front([{"op": "dmg.apply", "target": t["id"], "source": a["id"], "parts": out_parts, "crit": crit}])
	return CONT


static func _sum_gwf(vals: Array, gwf: bool) -> int:
	var s := 0
	for v in vals:
		var x := int(v)
		if gwf and x < 3:
			x = 3
		s += x
	return s


static func _dice_summary(parts: Array, crit: bool) -> String:
	var bits: Array = []
	var bonus := 0
	for p in parts:
		var d: String = str(p.get("dice", ""))
		if d != "":
			var pp := Dice.parse(d)
			for term in pp["terms"]:
				bits.append("%dd%d" % [int(term["count"]) * (2 if crit else 1), int(term["sides"])])
			bonus += int(pp["mod"])
		bonus += int(p.get("bonus", 0))
	var s := "+".join(bits)
	if bonus > 0:
		s += "+%d" % bonus
	elif bonus < 0:
		s += str(bonus)
	return s


static func _mastery(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var a := state.creature(step["attacker"])
	var t := state.creature(step["target"])
	var atk: Dictionary = step["atk"]
	if a.is_empty() or t.is_empty():
		return CONT
	var dealt := int(ctx.vars.get("dealt_" + str(t["id"]), 0))
	var next: Array = []
	# Efekty při zásahu ze statblocku (např. Wolf: Prone, pokud je cíl Medium nebo menší).
	next.append_array(on_hit_steps(eng, state, a, t, atk, atk.get("on_hit", [])))
	# Další efekty kouzla při zásahu (Ray of Frost, Shocking Grasp, Guiding Bolt…).
	if atk.get("spell_effects", []).size() > 0:
		next.append_array(MagicAction.effect_steps(eng, state, ctx, MagicAction.spell_def(eng, str(atk.get("spell_id", ""))),
			a, t["id"], atk["spell_effects"], int(atk.get("slot", 0)), true))
	var m: String = str(atk.get("mastery", ""))
	if Creature.is_dead(t):
		m = "cleave" if m == "cleave" else ""
	match m:
		"push":
			if Ability.size_index(str(t.get("size", "medium"))) <= Ability.size_index("large"):
				next.append({"op": "emit.event", "type": EventTypes.NOTE, "data": {"text": "Push: %s je odstrčen." % t.get("name", "")}})
				next.append({"op": "move.forced", "cid": t["id"], "from": a["id"], "cells": 2, "reason": "push"})
		"sap":
			next.append({"op": "effect.add", "target": t["id"], "kind": "dis_next_attack",
				"fields": {"name": "Sap", "source_id": a["id"], "ends": eng.ends_start_next(state, a["id"])}})
		"slow":
			if dealt > 0:
				next.append({"op": "effect.add", "target": t["id"], "kind": "speed_penalty",
					"fields": {"name": "slow_mastery", "value": 10, "source_id": a["id"], "ends": eng.ends_start_next(state, a["id"])}})
		"topple":
			var dc := 8 + int(atk.get("ability_mod", 0)) + int(a.get("pb", 2))
			next.append({"op": "save.roll", "cid": t["id"], "ability": "con", "dc": dc, "source": a["id"], "label": "Topple",
				"on_fail": [{"op": "cond.add", "target": t["id"], "condition": "prone", "source": a["id"]}]})
		"vex":
			if dealt > 0:
				next.append({"op": "effect.add", "target": a["id"], "kind": "adv_next_attack_vs",
					"fields": {"name": "Vex", "vs": t["id"], "source_id": a["id"], "ends": eng.ends_end_next(state, a["id"])}})
		"cleave":
			if atk.get("kind", "melee") == "melee" and step["mode"] != "cleave" and not eng.flag(state, a["id"], "cleave_used"):
				eng.set_flag(state, ctx, a["id"], "cleave_ready", {"target": t["id"], "attack_id": atk.get("id", "")})
	if next.size() > 0:
		ctx.push_front(next)
	return CONT


static func _after(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var a := state.creature(step["attacker"])
	var atk: Dictionary = step["atk"]
	if a.is_empty():
		return CONT
	if step["mode"] == "main" and atk.get("properties", []).has("light") and str(atk.get("weapon_id", "")) != "":
		eng.set_flag(state, ctx, a["id"], "light_attack", str(atk.get("weapon_id", "")))
	return CONT
