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
	for x in [target, actor]:
		if Creature.untouchable(x) != "":
			return Creature.untouchable(x)
	if Creature.has_effect(target, "antilife") and atk.get("kind", "melee") == "melee" and int(atk.get("reach", 5)) < 10 and not ["construct", "undead"].has(str(actor.get("creature_type", ""))):
		return "Antilife Shell: na %s zblízka nedosáhneš." % target.get("name", "")
	if Wards.refused(eng, state, actor, target["id"]) != "":
		return Wards.refused(eng, state, actor, target["id"])
	if Creature.has_effect(actor, "indifferent"):
		return "Calm Emotions: je mu to jedno, neútočí. Skončí, když ho někdo zraní."
	var ch := Conditions.get_entry(actor, "charmed")
	if not ch.is_empty() and str(ch.get("source", "")) == target["id"]:
		return "Okouzlený tvor nemůže útočit na toho, kdo ho okouzlil."
	var turn: Dictionary = actor.get("turn", {})
	var on_turn: bool = state.current_id() == actor["id"]
	if atk.has("requires_effect") and not Creature.has_effect(actor, str(atk["requires_effect"])):
		return "Nejdřív sešli %s." % str(atk.get("requires_name", "kouzlo"))
	if bool(atk.get("cast_action", false)) and Creature.has_effect(actor, "rage"):
		return "V Rage nelze sesílat."
	match mode:
		"haste":
			if int(turn.get("haste", 0)) <= 0:
				return "Akce z Haste už je pryč."
		"martial":
			if not bool(actor.get("martial", false)) or str(atk.get("id", "")) != "unarmed":
				return "Bonusový úder má jen Monk bez zbroje a štítu."
			if int(turn.get("bonus", 0)) <= 0:
				return "Nemáš bonusovou akci."
		"flurry":
			if not bool(actor.get("martial", false)) or not Creature.has_feature(actor, "monks_focus") or str(atk.get("id", "")) != "unarmed":
				return "Flurry of Blows má jen Monk bez zbroje a štítu."
			if int(eng.flag_value(state, actor["id"], "flurry_left", 0)) <= 0:
				if int(turn.get("bonus", 0)) <= 0:
					return "Nemáš bonusovou akci."
				if int(actor.get("resources", {}).get("focus", {}).get("current", 0)) <= 0:
					return "Nemáš Focus Point."
		"horde":
			var hb = eng.flag_value(state, actor["id"], "horde_ready", {})
			if typeof(hb) != TYPE_DICTIONARY or hb.is_empty() or eng.flag(state, actor["id"], "horde_used"):
				return "Horde Breaker teď není k dispozici."
			var hf := state.creature(str(hb.get("target", "")))
			if target["id"] == str(hb.get("target", "")) or (not hf.is_empty() and state.gap_ft(hf, target) > 5):
				return "Horde Breaker: jiný tvor do 5 stop od prvního cíle."
			atk = get_attack(actor, str(hb.get("attack_id", "")))
		"main":
			if on_turn and bool(atk.get("cast_action", false)):
				if int(turn.get("action", 0)) <= 0:
					return "Nemáš akci."
			elif on_turn:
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
	if atk.has("uses_res") and int(actor.get("resources", {}).get(str(atk["uses_res"]), {}).get("current", 0)) <= 0:
		return "%s se ještě neobnovil." % str(atk.get("name", "Útok"))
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
	if Creature.has_feature(c, "multiple_heads"):
		return {"bite": int(c.get("resources", {}).get("heads", {}).get("current", 1))}      # Hydra: tolik kousnutí, kolik má hlav
	var ma = c.get("multiattack")      # po návratu z Wild Shape tu může být i null
	return ma.get("attacks", {}) if ma is Dictionary else {}


static func per_action(c: Dictionary) -> int:
	# Kolik útoků dá jedna akce Attack.
	return maxi(1, int(multi_caps(c)["bite"])) if Creature.has_feature(c, "multiple_heads") else int(c.get("attacks_per_action", 1))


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
	if eng.flag(state, c["id"], "rampage_on") and int(c.get("turn", {}).get("action", 0)) <= 0 and get_attack(c, key).get("kind", "melee") != "melee":
		return "Rampage dává jen útok zblízka."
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
		var per := per_action(c) if caps.is_empty() or caps.has(key) else 1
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
	var riders: Array = (a.get("riders", []) as Array).map(func(x): return str(x))
	ctx.push_back([{"op": "attack.declare", "attacker": ctx.actor_id, "target": str(a.get("target_id", "")),
		"attack_id": str(a.get("attack_id", "")), "mode": str(a.get("mode", "main")),
		"variant": str(a.get("variant", "damage")), "shove": str(a.get("shove", "prone")), "riders": riders}])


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
		"attack.bardic":
			return _bardic(eng, state, ctx, step)
		"attack.cutting":
			return _cutting(eng, state, ctx, step)
		"attack.dmg_react":
			return _dmg_react(eng, state, ctx, step)
		"attack.orb_leap":
			return _orb_leap(eng, state, ctx, step)
		"attack.deflect_back":
			return _deflect_back(eng, state, ctx, step)
		"attack.retaliate":
			return _retaliate(eng, state, ctx, step)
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
	if not bool(step.get("_ward", false)):
		step["_ward"] = true
		var ward := Wards.save_step(a, t)
		if not ward.is_empty():
			ctx.push_front([ward, step])
			return CONT
	elif str(ctx.vars.get("warded", "")) == str(t["id"]):
		ctx.vars.erase("warded")
		return CONT
	var mode: String = step["mode"]
	var variant: String = step.get("variant", "damage")
	var atk: Dictionary
	if mode == "cleave":
		var cl = eng.flag_value(state, a["id"], "cleave_ready", {})
		atk = get_attack(a, str(cl.get("attack_id", ""))) if typeof(cl) == TYPE_DICTIONARY else {}
	elif mode == "horde":
		atk = get_attack(a, str(eng.flag_value(state, a["id"], "horde_ready", {}).get("attack_id", "")))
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
				if bool(atk.get("cast_action", false)):
					eng.spend(state, ctx, a["id"], "action")
				else:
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
		"haste":
			eng.spend(state, ctx, a["id"], "haste")
		"martial":
			eng.spend(state, ctx, a["id"], "bonus")
		"flurry":
			var left := int(eng.flag_value(state, a["id"], "flurry_left", 0))
			if left <= 0:
				eng.spend(state, ctx, a["id"], "bonus")
				eng.spend(state, ctx, a["id"], "res:focus")
				left = 3 if Creature.has_feature(a, "heightened_focus") else 2
			eng.set_flag(state, ctx, a["id"], "flurry_left", left - 1)
		"horde":
			eng.set_flag(state, ctx, a["id"], "horde_used")
		"opportunity":
			eng.spend(state, ctx, a["id"], "reaction")
	if atk.has("uses_res"):
		eng.spend(state, ctx, a["id"], "res:" + str(atk["uses_res"]))
	eng.set_flag(state, ctx, a["id"], "attacked")
	if Creature.is_hostile(a, t):
		eng.set_flag(state, ctx, a["id"], "rage_keep")
	var charged := charge_ready(a, t, atk)
	eng.emit(state, ctx, EventTypes.ATTACK_DECLARED, {"attacker_id": a["id"], "target_id": t["id"],
		"attack_id": atk.get("id", ""), "name": atk.get("name", ""), "mode": mode, "variant": variant,
		"kind": atk.get("kind", "melee")})
	var common := {"attacker": a["id"], "target": t["id"], "atk": atk, "mode": mode, "variant": variant, "aid": aid,
		"riders": step.get("riders", [])}
	if charged:
		common["charged"] = true
	if variant == "grapple" or variant == "shove":
		var gmod := Creature.amod(a, "str")
		if bool(a.get("martial", false)):
			gmod = maxi(gmod, Creature.amod(a, "dex"))
		var dc := 8 + gmod + int(a.get("pb", 2))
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


static func attack_advantage(eng, state: CombatState, a: Dictionary, t: Dictionary, atk: Dictionary, mode: String = "") -> Dictionary:
	var adv := false
	var dis := false
	var reasons: Array = []
	var consume: Array = []  # [[creature_id, eid], ...]
	var ranged: bool = atk.get("kind", "melee") != "melee"
	var dist := state.gap_ft(a, t)
	var by_str: bool = str(atk.get("ability", "")) == "str"
	if by_str and Creature.has_effect(a, "reckless"):
		adv = true
		reasons.append("+Reckless Attack")
	if Creature.has_effect(t, "reckless"):
		adv = true
		reasons.append("+cíl útočí bezhlavě")
	if str(atk.get("source", "")) == "spell" and Creature.has_effect(a, "innate_sorcery"):
		adv = true
		reasons.append("+Innate Sorcery")
	if Creature.has_effect(a, "phantasm"):
		dis = true
		reasons.append("-Phantasmal Killer")
	if by_str and Creature.has_effect(a, "str_dis"):
		dis = true
		reasons.append("-Ray of Enfeeblement")
	if Creature.effects_of(a, "curse_attacks").any(func(e): return str(e.get("source_id", "")) == str(t["id"])):
		dis = true
		reasons.append("-Bestow Curse")
	if Creature.has_effect(t, "attackers_adv"):
		adv = true
		reasons.append("+" + str(Creature.effects_of(t, "attackers_adv")[0].get("name", "výhoda")))
	if Creature.has_effect(t, "attackers_dis"):
		dis = true
		reasons.append("-" + str(Creature.effects_of(t, "attackers_dis")[0].get("name", "nevýhoda")))
	if mode == "opportunity" and Creature.has_feature(t, "escape_the_horde"):
		dis = true
		reasons.append("-Escape the Horde")
	if Creature.has_feature(t, "multiattack_defense") and Creature.flag(state.turn_id(), a, "mad_" + str(t["id"])):
		dis = true
		reasons.append("-Multiattack Defense")
	if Creature.has_feature(t, "displacement") and not Creature.has_effect(t, "displacement_off") and Creature.current_speed(t) > 0:
		dis = true
		reasons.append("-Cloak of Displacement")
	if Creature.has_effect(t, "protection_evil_good") and ["aberration", "celestial", "elemental", "fey", "fiend", "undead"].has(str(a.get("creature_type", ""))):
		dis = true
		reasons.append("-Protection from Evil and Good")
	# Útočník
	if not state.can_see(t, a):
		adv = true
		reasons.append("+neviditelný útočník" if Conditions.has(a, "invisible") else "+cíl útočníka nevidí")
	if not state.can_see(a, t):
		dis = true
		reasons.append("-nevidí cíl")
	if state.sun_hurts(a):
		dis = true
		reasons.append("-slunce")
	if ranged and str(atk.get("source", "")) != "spell" and bool(state.setting("strong_wind", false)):
		dis = true
		reasons.append("-silný vítr")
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
	if Creature.has_feature(a, "bloodied_fury") and Creature.is_bloodied(a):
		adv = true
		reasons.append("+Bloodied Fury")
	if Creature.has_feature(a, "bloodied_frenzy") and Creature.is_bloodied(a):
		adv = true
		reasons.append("+Bloodied Frenzy")
	if Creature.has_effect(a, "battle_cry"):
		adv = true
		reasons.append("+War Cry")
	if state.in_authority_aura(a):
		adv = true
		reasons.append("+Aura of Authority")
	# Cíl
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
	return {"mode": Dice.combine_adv(adv, dis), "dis": dis, "reasons": reasons, "consume": consume}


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
		if MonsterTraits.redirect(eng, state, ctx, step, a, t) == PAUSE:
			return PAUSE
		t = state.creature(step["target"])
		step["_adv"] = attack_advantage(eng, state, a, t, atk, str(step.get("mode", "")))
		_brutal(eng, state, ctx, step, a, atk)
	var advd: Dictionary = step["_adv"]
	var mode: String = advd["mode"]
	if str(step.get("_seek", "")) == "asked":
		_reroll_answer(eng, state, ctx, step, a, mode, "_seek")
	if str(step.get("_hero", "")) == "asked":
		_reroll_answer(eng, state, ctx, step, a, mode, "_hero")
	var sides: Array = [20] if Dice.d20_count(mode) == 1 else [20, 20]
	sides.append_array(eng._bless_sides(a))
	var res = eng.roll_cached(state, ctx, step, "r", a["id"], sides, "Útok: %s" % atk.get("name", ""))
	if res == null:
		return PAUSE
	var d20s: Array = res.slice(0, Dice.d20_count(mode))
	var kept := Dice.pick_d20(d20s, mode)
	if kept == 1 and Creature.has_feature(a, "luck"):
		if not step.has("_luck"):
			step["_luck"] = eng.dice.roll_die(20)
			advd["reasons"].append("Luck přehoz")
		kept = int(step["_luck"])
	var bless: int = eng.bless_total(a, res, d20s.size())
	var to_hit := int(atk.get("to_hit", 0)) + Conditions.d20_penalty(a)
	if str(atk.get("ability", "")) == "str" and str(atk.get("source", "")) != "unarmed":
		to_hit += Creature.str_shift(a)
	if ["weapon", "natural"].has(str(atk.get("source", "weapon"))):
		for e in Creature.effects_of(a, "magic_weapon").slice(0, 1):
			to_hit += int(e.get("value", 1))
		if str(atk.get("kind", "melee")) == "melee":
			for e in Creature.effects_of(a, "sacred_weapon").slice(0, 1):
				to_hit += int(e.get("value", 1))
	for e in Creature.effects_of(a, "attack_bonus"):
		to_hit += int(e.get("value", 0))
	var total := kept + to_hit + bless
	var cover := 0 if bool(atk.get("ignore_cover", false)) else state.cover_between(a, t)
	var ac := Creature.current_ac(t) + TacticalGrid.cover_bonus(cover)
	var nat := kept
	var crit_on := crit_threshold(a, atk)
	var hit := nat >= crit_on or (nat != 1 and total >= ac)
	var crit := hit and nat >= crit_on and not Creature.has_feature(t, "adamantine")
	if hit and not crit and state.gap_ft(a, t) <= 5:
		for cnd in Conditions.AUTO_CRIT_WITHIN_5:
			if Conditions.has(t, cnd):
				crit = not Creature.has_feature(t, "adamantine")
	if not bool(step.get("_shown", false)):      # odmítnutý přehoz: hod už v záznamu je
		step["_shown"] = true
		eng.emit_roll(state, ctx, step, "r", {"roller_id": a["id"], "kind": "attack", "dice": "%dd20" % d20s.size(),
			"results": res, "kept": [kept], "modifier": to_hit, "bless": bless, "total": total, "adv": mode,
			"reasons": advd["reasons"], "ac": ac, "cover": cover, "target_id": t["id"], "nat": nat,
			"label": atk.get("name", "")})
	if not hit and not step.has("_seek") and str(atk.get("source", "")) == "spell" and Creature.has_feature(a, "metamagic_seeking") \
			and int(a.get("resources", {}).get("sorcery_points", {}).get("current", 0)) > 0 \
			and (mode != "dis" or maxi(int(d20s[0]), int(d20s[1])) + to_hit + bless >= ac):
		# Seeking Spell: minutý útok kouzlem jde za bod přehodit (s nevýhodou se neptáme, když by druhá kostka stejně nestačila).
		step["_seek"] = "asked"
		return eng.ask(state, ctx, "seeking_spell", a["id"], {"title": "Seeking Spell?", "text": "%s: %s míjí o %d. Přehodit d20 za 1 Sorcery Point?" % [
			a.get("name", ""), atk.get("name", ""), maxi(1, ac - total)]})
	if not hit and not step.has("_hero") and str(a.get("kind", "")) == "pc" and bool(a.get("inspiration", false)) and not eng.flag(state, a["id"], "hero_asked"):
		# Heroic Inspiration: ptá se nejvýš jednou za tah, ať výzvy neotravují.
		step["_hero"] = "asked"
		eng.set_flag(state, ctx, a["id"], "hero_asked")
		return eng.ask(state, ctx, "heroic_inspiration", a["id"], {"title": "Heroic Inspiration?", "text": "%s: %s míjí o %d. Přehodit d20 za Heroic Inspiration?" % [
			a.get("name", ""), atk.get("name", ""), maxi(1, ac - total)]})
	ctx.vars["atk_%d" % int(step["aid"])] = {"nat": nat, "total": total, "hit": hit, "crit": crit, "ac": ac,
		"cover": cover, "mode": mode}
	_mirror_image(eng, state, ctx, t, ctx.vars["atk_%d" % int(step["aid"])])
	hit = bool(ctx.vars["atk_%d" % int(step["aid"])]["hit"])
	# Útok ruší skrytí (Hide).
	var inv := Conditions.get_entry(a, "invisible")
	if not inv.is_empty() and str(inv.get("tag", "")) == "hide":
		if hit and Creature.has_feature(a, "supreme_sneak") and (step.get("riders", []) as Array).has("cunning_stealth") and sneak_attack_eligible(eng, state, a, t, atk, mode):
			eng.set_flag(state, ctx, a["id"], "stealth_attack")      # Supreme Sneak: rozhodne krytí na konci tahu
		else:
			eng.remove_condition(state, ctx, a["id"], "invisible", "attack")
	MagicAction.break_invisibility(eng, state, ctx, a["id"])
	for pair in advd["consume"]:
		eng.remove_effect(state, ctx, str(pair[0]), int(pair[1]), "used")
	var next: Array = []
	var base := step.duplicate(true)
	for k in ["r", "_adv", "_seek", "_hero", "_shown", "_luck"]:
		base.erase(k)
	base.erase("_waiting")
	if not hit and nat != 1 and total < ac:
		for e in Creature.effects_of(a, "bardic_inspiration").slice(0, 1):
			if ac - total <= int(e.get("value", 6)):
				var bi := base.duplicate(true)
				bi["op"] = "attack.bardic"
				next.append(bi)
	if hit and nat < crit_on and not crit and not cutting_bard(state, a, total, ac).is_empty():
		var cw := base.duplicate(true)
		cw["op"] = "attack.cutting"
		next.append(cw)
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


static func _brutal(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary, a: Dictionary, atk: Dictionary) -> void:
	# Brutal Strike (Barbarian 9): u jednoho útoku Silou se vzdá výhody; hod nesmí mít nevýhodu.
	for r in step.get("riders", []):
		if str(r).begins_with("brutal_") and state.current_id() == a["id"] and not bool(step["_adv"]["dis"]) \
				and Riders.fits(str(r), atk, {}, str(step.get("mode", "")), false) and Riders.block(eng, state, a, str(r)) == "":
			step["_brutal"] = str(r)
			step["_adv"]["mode"] = "none"
			(step["_adv"]["reasons"] as Array).append("Brutal Strike (bez výhody)")
			eng.set_flag(state, ctx, a["id"], "brutal_used")
			return


static func _reroll_answer(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary, a: Dictionary, mode: String, key: String) -> void:
	# Přehoz minutého útoku: Seeking Spell (_seek, 1 Sorcery Point) nebo Heroic Inspiration (_hero).
	step[key] = "no"
	var seek := key == "_seek"
	if str(eng.take_answer(ctx).get("choice", "no")) != "yes" or (seek and int(a.get("resources", {}).get("sorcery_points", {}).get("current", 0)) <= 0):
		return
	step[key] = "yes"
	step.erase("_shown")
	eng.spend(state, ctx, a["id"], "res:sorcery_points" if seek else "inspiration", 1)
	var r: Array = step["r"].duplicate()
	var low := 1 if Dice.d20_count(mode) == 2 and int(r[1]) < int(r[0]) else 0      # z dvojice se přehazuje jen jedna, ta horší
	r[low] = eng.dice.roll_die(20)
	step["r"] = r
	for k in ["_luck", "_at_r"]:
		step.erase(k)
	eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: %s, útok se hází znovu." % [a.get("name", ""), "Seeking Spell" if seek else "Heroic Inspiration"]})


static func _mirror_image(eng, state: CombatState, ctx: ResolutionContext, t: Dictionary, r: Dictionary) -> void:
	# Mirror Image: při zásahu d6 za každý obraz; 3+ strefí obraz místo cíle.
	var effs := Creature.effects_of(t, "mirror_image")
	if effs.is_empty() or not bool(r["hit"]):
		return
	var n := int(effs[0].get("value", 0))
	var rolls: Array = []
	for i in n:
		rolls.append(eng.dice.roll_die(6))
	if not rolls.any(func(x): return int(x) >= 3):
		return
	r["hit"] = false
	r["crit"] = false
	eng.remove_effect(state, ctx, t["id"], int(effs[0]["eid"]), "hit")
	if n > 1:
		eng.add_effect(state, ctx, t["id"], "mirror_image", {"name": effs[0].get("name", "Mirror Image"), "value": n - 1, "spell_id": "mirror_image",
			"source_id": t["id"], "ends": effs[0].get("ends", {})})
	eng.emit(state, ctx, EventTypes.NOTE, {"text": "Mirror Image: útok strefil obraz, zbývá %d." % (n - 1)})


static func _bardic(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Bardic Inspiration: těsné minutí může zachránit kostka od barda.
	var key := "atk_%d" % int(step["aid"])
	var r: Dictionary = ctx.vars.get(key, {})
	var v: int = eng.inspiration_bonus(state, ctx, step, str(step["attacker"]), int(r.get("ac", 0)) - int(r.get("total", 0)), "zásah")
	if v == eng.PAUSED_BONUS:
		return PAUSE
	r["total"] = int(r.get("total", 0)) + v
	if v > 0 and int(r["total"]) >= int(r.get("ac", 0)):
		r["hit"] = true
	ctx.vars[key] = r
	return CONT


static func cutting_bard(state: CombatState, attacker: Dictionary, total: int, ac: int) -> Dictionary:
	# Bard (College of Lore), který může reakcí srazit zásah nepřítele do 60 stop.
	for b in state.enemies_of(attacker):
		if Creature.has_feature(b, "cutting_words") and Creature.has_reaction(b) and state.can_see(b, attacker) \
				and int(b.get("resources", {}).get("bardic_inspiration", {}).get("current", 0)) > 0 and state.gap_ft(b, attacker) <= 60 \
				and total - int(b.get("bardic_die", 6)) < ac:
			return b
	return {}


static func _cutting(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var key := "atk_%d" % int(step["aid"])
	var r: Dictionary = ctx.vars.get(key, {})
	var a := state.creature(step["attacker"])
	if not bool(r.get("hit", false)):
		return CONT
	if step.get("_asked", false):
		var ans: Dictionary = eng.take_answer(ctx)
		var bard := state.creature(str(step.get("bard", "")))
		if str(ans.get("choice", "no")) == "yes" and Creature.has_reaction(bard):
			eng.spend(state, ctx, bard["id"], "reaction")
			eng.spend(state, ctx, bard["id"], "res:bardic_inspiration")
			var v: int = eng.dice.roll_die(int(bard.get("bardic_die", 6)))
			r["total"] = int(r["total"]) - v
			if int(r["total"]) < int(r["ac"]):
				r["hit"] = false
			eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: Cutting Words −%d%s" % [bard.get("name", ""), v, " – útok mine!" if not bool(r["hit"]) else "."]})
			ctx.vars[key] = r
		return CONT
	var b := cutting_bard(state, a, int(r.get("total", 0)), int(r.get("ac", 0)))
	if b.is_empty():
		return CONT
	step["_asked"] = true
	step["bard"] = b["id"]
	return eng.ask(state, ctx, "cutting_words", b["id"], {"title": "Cutting Words?", "text": "%s zasahuje %s (%d proti AC %d). Odečíst reakcí d%d?" % [
		a.get("name", ""), state.creature(step["target"]).get("name", ""), int(r.get("total", 0)), int(r.get("ac", 0)), int(b.get("bardic_die", 6))]})


static func _dmg_react(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Reakce snižující zranění ze zásahu: Uncanny Dodge (polovina), Deflect Attacks (1d10 + Dex + úroveň), Stone's Endurance (1d12 + Con).
	var t := state.creature(step["target"])
	var a := state.creature(step["source"])
	var parts: Array = step["parts"]
	if _cutting_damage(eng, state, ctx, step, a, t) == PAUSE:
		return PAUSE
	var go := {"op": "dmg.apply", "target": step["target"], "source": step["source"], "parts": parts, "crit": bool(step.get("crit", false))}
	var opts := damage_reactions(state, a, t, parts)
	if step.get("_asked", false):
		var ch := str(eng.take_answer(ctx).get("choice", "no"))
		if opts.any(func(o): return str(o["id"]) == ch):
			eng.spend(state, ctx, t["id"], "reaction")
			var cut := 0
			var total := 0
			for p in parts:
				total += int(p["amount"])
			match ch:
				"uncanny_dodge":
					cut = total - int(total / 2)
				"deflect_attacks":
					cut = eng.dice.roll_die(10) + Creature.amod(t, "dex") + int(t.get("level", 1))
				"stones_endurance":
					eng.spend(state, ctx, t["id"], "res:giant_ancestry")
					cut = eng.dice.roll_die(12) + Creature.amod(t, "con")
			cut = clampi(cut, 0, total)
			eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: %s sníží zranění o %d." % [t.get("name", ""), StandardActions.reaction_name(ch), cut]})
			for p in parts:
				var d := mini(cut, int(p["amount"]))
				p["amount"] = int(p["amount"]) - d
				cut -= d
			if ch == "deflect_attacks" and parts.all(func(p): return int(p["amount"]) <= 0):
				ctx.push_front([{"op": "attack.deflect_back", "target": t["id"], "dtype": str(parts[0]["type"]), "melee": bool(step.get("melee", true))}])
		ctx.push_front([go])
		return CONT
	if opts.is_empty():
		ctx.push_front([go])
		return CONT
	step["_asked"] = true
	var sum := 0
	for p in parts:
		sum += int(p["amount"])
	return eng.ask(state, ctx, "reduce_damage", t["id"], {"title": "Snížit zranění?", "options": opts,
		"text": "%s zraňuje %s za %d." % [a.get("name", ""), t.get("name", ""), sum]})


static func _cutting_damage(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary, a: Dictionary, t: Dictionary) -> int:
	# Cutting Words na zranění: ptá se jen tehdy, když by kostka mohla udržet spoluhráče na nohou (jinak by se ptala pořád).
	if bool(step.get("_cut_done", false)):
		return CONT
	var parts: Array = step["parts"]
	var sum := 0
	for p in parts:
		sum += int(p["amount"])
	if bool(step.get("_cut_asked", false)):
		step["_cut_done"] = true
		var bard := state.creature(str(step.get("bard", "")))
		if str(eng.take_answer(ctx).get("choice", "no")) == "yes" and Creature.has_reaction(bard):
			eng.spend(state, ctx, bard["id"], "reaction")
			eng.spend(state, ctx, bard["id"], "res:bardic_inspiration")
			var v: int = eng.dice.roll_die(int(bard.get("bardic_die", 6)))
			eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: Cutting Words, zranění −%d." % [bard.get("name", ""), v]})
			for p in parts:
				var d := mini(v, int(p["amount"]))
				p["amount"] = int(p["amount"]) - d
				v -= d
		return CONT
	step["_cut_done"] = true
	if t.is_empty() or a.is_empty() or not _is_ours(t) or Creature.is_down(t):
		return CONT
	var left := int(t.get("hp", 0)) + int(t.get("temp_hp", 0))
	for b in state.enemies_of(a):
		if sum >= left and sum - int(b.get("bardic_die", 6)) < left and Creature.has_feature(b, "cutting_words") and Creature.has_reaction(b) \
				and int(b.get("resources", {}).get("bardic_inspiration", {}).get("current", 0)) > 0 and state.gap_ft(b, a) <= 60 and state.can_see(b, a):
			step["_cut_done"] = false
			step["_cut_asked"] = true
			step["bard"] = b["id"]
			return eng.ask(state, ctx, "cutting_words", b["id"], {"title": "Cutting Words?", "text": "%s zraňuje %s za %d a srazí ho k zemi. Odečíst reakcí d%d?" % [
				a.get("name", ""), t.get("name", ""), sum, int(b.get("bardic_die", 6))]})
	return CONT


static func _is_ours(c: Dictionary) -> bool:
	return str(c.get("kind", "")) == "pc" or c.has("companion_of")


static func _deflect_back(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Deflect Attacks: zranění sražené na nulu jde za 1 Focus Point vrátit – nepříteli do 5 stop, u střely do 60 stop.
	var t := state.creature(step["target"])
	if not Creature.is_active(t) or int(t.get("resources", {}).get("focus", {}).get("current", 0)) <= 0:
		return CONT
	var reach := 5 if bool(step.get("melee", true)) else 60
	var opts: Array = state.enemies_of(t).filter(func(o): return Creature.is_active(o) and state.gap_ft(t, o) <= reach and state.can_see(t, o))
	if opts.is_empty():
		return CONT
	if not bool(step.get("_asked", false)):
		step["_asked"] = true
		return eng.ask(state, ctx, "deflect_back", t["id"], {"title": "Vrátit úder?", "text": "Zranění je na nule. Za 1 Focus Point ho pošli dál: záchrana DEX, jinak 2%s %+d." % [
			str(t.get("martial_die", "1d6")).trim_prefix("1"), Creature.amod(t, "dex")], "options": opts.map(func(o): return {"id": str(o["id"]), "name": str(o.get("name", ""))})})
	var pick := str(eng.take_answer(ctx).get("choice", "no"))
	if not opts.any(func(o): return str(o["id"]) == pick):
		return CONT
	eng.spend(state, ctx, t["id"], "res:focus")
	ctx.push_front([{"op": "save.roll", "cid": pick, "ability": "dex", "dc": 8 + int(t.get("pb", 2)) + Creature.amod(t, "wis"), "source": t["id"], "label": "Deflect Attacks",
		"on_fail": [{"op": "magic.dice", "kind": "damage", "cid": t["id"], "target": pick, "spell_id": "", "label": "Deflect Attacks",
			"dice": "2" + str(t.get("martial_die", "1d6")).trim_prefix("1"), "bonus": Creature.amod(t, "dex"), "damage_type": str(step.get("dtype", "bludgeoning"))}]}])
	return CONT


static func damage_reactions(state: CombatState, a: Dictionary, t: Dictionary, parts: Array) -> Array:
	var out: Array = []
	if t.is_empty() or a.is_empty() or not Creature.has_reaction(t) or not parts.any(func(p): return int(p["amount"]) > 0):
		return out
	if Creature.has_feature(t, "uncanny_dodge") and state.can_see(t, a):
		out.append({"id": "uncanny_dodge", "name": "Uncanny Dodge (polovina)"})
	if Creature.has_feature(t, "deflect_attacks") and parts.any(func(p): return ["bludgeoning", "piercing", "slashing"].has(str(p["type"]))):
		out.append({"id": "deflect_attacks", "name": "Deflect Attacks (−1d10 %+d)" % (Creature.amod(t, "dex") + int(t.get("level", 1)))})
	if Creature.has_feature(t, "stones_endurance") and int(t.get("resources", {}).get("giant_ancestry", {}).get("current", 0)) > 0:
		out.append({"id": "stones_endurance", "name": "Stone's Endurance (−1d12 %+d)" % Creature.amod(t, "con")})
	return out


static func retaliations(state: CombatState, a: Dictionary, t: Dictionary) -> Array:
	# Odveta zraněného proti útočníkovi do 60 stop: Hellish Rebuke, Storm's Thunder.
	var out: Array = []
	if a.is_empty() or t.is_empty() or not Creature.has_reaction(t) or not Creature.is_active(a) or state.gap_ft(a, t) > 60 or not state.can_see(t, a):
		return out
	if t.get("spells", []).has("hellish_rebuke") and not Creature.has_effect(t, "rage"):
		if int(t.get("free_casts", {}).get("hellish_rebuke", {}).get("current", 0)) > 0 \
				or (not Creature.flag(state.turn_id(), t, "slot_spent") and Creature.spell_slots_available(t, 1).size() > 0):
			out.append({"id": "hellish_rebuke", "name": "Hellish Rebuke"})
	if Creature.has_feature(t, "storms_thunder") and int(t.get("resources", {}).get("giant_ancestry", {}).get("current", 0)) > 0:
		out.append({"id": "storms_thunder", "name": "Storm's Thunder (1d8)"})
	if Creature.has_feature(t, "retaliation") and state.gap_ft(a, t) <= 5:
		out.append({"id": "retaliation", "name": "Retaliation (úder zblízka)"})
	return out


static func best_melee(c: Dictionary) -> String:
	# Útok zblízka s největším průměrným zraněním (bez obnovy a kouzel); "unarmed", když žádný není.
	var best := "unarmed"
	var top := -1.0
	for m in Creature.melee_attacks(c):
		if bool(m.get("cast_action", false)) or m.has("requires_effect"):
			continue
		var v := 0.0
		for p in m.get("damage", []):
			v += Dice.average(str(p.get("dice", ""))) + float(p.get("bonus", 0))
		if v > top:
			top = v
			best = str(m["id"])
	return best


static func _retaliate(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var t := state.creature(step["target"])
	var a := state.creature(step["attacker"])
	if int(ctx.vars.get("dealt_" + str(step["target"]), 0)) <= 0:
		return CONT
	var opts := retaliations(state, a, t)
	if opts.is_empty():
		return CONT
	if not step.get("_asked", false):
		step["_asked"] = true
		return eng.ask(state, ctx, "retaliate", t["id"], {"title": "Odveta?", "options": opts,
			"text": "%s zranil %s. Oplatit reakcí?" % [a.get("name", ""), t.get("name", "")]})
	var ch := str(eng.take_answer(ctx).get("choice", "no"))
	if not opts.any(func(o): return str(o["id"]) == ch):
		return CONT
	if ch == "retaliation":
		ctx.push_front(opportunity_steps(t["id"], a["id"], best_melee(t)))      # reakci utratí sám útok
		return CONT
	eng.spend(state, ctx, t["id"], "reaction")
	if ch == "storms_thunder":
		eng.spend(state, ctx, t["id"], "res:giant_ancestry")
		ctx.push_front([{"op": "magic.dice", "kind": "damage", "cid": t["id"], "target": a["id"], "spell_id": "", "label": "Storm's Thunder",
			"dice": "1d8", "bonus": 0, "damage_type": "thunder"}])
		return CONT
	var slot := 1
	if int(t.get("free_casts", {}).get("hellish_rebuke", {}).get("current", 0)) > 0:
		eng.spend(state, ctx, t["id"], "free:hellish_rebuke")
	else:
		slot = int(Creature.spell_slots_available(t, 1)[0])
		eng.spend(state, ctx, t["id"], "slot:%d" % slot)
		eng.set_flag(state, ctx, t["id"], "slot_spent")
	eng.emit(state, ctx, EventTypes.SPELL_CAST, {"caster_id": t["id"], "spell_id": "hellish_rebuke", "name": "Hellish Rebuke", "targets": [a["id"]],
		"slot_level": slot, "level": 1, "reaction": true})
	var sp := MagicAction.spell_def(eng, "hellish_rebuke")
	ctx.push_front([{"op": "magic.save_target", "mm": "", "cid": t["id"], "target": a["id"], "spell_id": "hellish_rebuke", "slot": slot, "effect": sp.get("effects", [{}])[0]}])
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
	# Life Drain: maximum HP klesne o právě utržené zranění (dtype = jen o zranění toho typu). Na nule cíl umírá.
	var t := state.creature(step["target"])
	var dealt := int(ctx.vars.get("dealt_" + str(step["target"]), 0))
	if str(step.get("dtype", "")) != "":
		dealt = int(ctx.vars.get("dealt_by_" + str(step["target"]), {}).get(str(step["dtype"]), 0))
	if bool(step.get("heal", false)) and dealt > 0:
		ctx.push_front([{"op": "heal.apply", "target": str(step.get("source", "")), "amount": dealt, "source": str(step.get("source", "")), "reason": "drain"}])
	if t.is_empty() or Creature.is_dead(t) or dealt <= 0:
		return CONT
	var before := int(t.get("hp_max", 1))
	var after := maxi(0, before - dealt)
	eng.emit(state, ctx, EventTypes.HP_MAX_CHANGED, {"target_id": t["id"], "hp_max_before": before, "hp_max_after": maxi(1, after),
		"hp_before": int(t.get("hp", 0)), "hp_after": mini(int(t.get("hp", 0)), maxi(1, after)), "amount": -dealt, "reason": "life_drain"})
	if after <= 0:
		eng.die(state, ctx, t["id"], "hp_max_zero")
	return CONT


static func charge_ready(a: Dictionary, t: Dictionary, atk: Dictionary) -> bool:
	# Rozběh (Gore, Ram, Hooves): aspoň N stop rovně přímo k cíli těsně před útokem, cíl do dané velikosti.
	var ch: Dictionary = atk.get("charge", {})
	var run: Dictionary = a.get("turn", {}).get("run", {})
	if ch.is_empty() or int(run.get("n", 0)) * 5 < int(ch.get("ft", 20)) or not on_hit_applies(ch, t):
		return false
	var dir := Vector2(float(run["dir"][0]), float(run["dir"][1])).normalized()
	var half_a := Vector2.ONE * Creature.size_cells(a) * 0.5
	var half_t := Vector2.ONE * Creature.size_cells(t) * 0.5
	var to := (Vector2(Creature.pos(t)) + half_t) - (Vector2(Creature.pos(a)) + half_a)
	return to.length() > 0.01 and dir.dot(to.normalized()) >= 0.7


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
				var extra := {}
				for k in ["escape_dc", "with", "start_damage"]:
					if oh.has(k):
						extra[k] = oh[k]
				if str(oh.get("condition", "")) == "grappled":
					extra["ft"] = maxi(5, int(atk.get("reach", 5)))
				if not extra.is_empty():
					s["extra"] = extra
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
			"pull":
				out.append({"op": "move.forced", "cid": t["id"], "from": a["id"], "cells": int(int(oh.get("distance_ft", 10)) / 5), "reason": "pull", "toward": true})
			"effect":
				# Obecný účinek: {kind, value, ends, on: "self" = na útočníka}
				out.append({"op": "effect.add", "target": a["id"] if str(oh.get("on", "")) == "self" else t["id"], "kind": str(oh.get("kind", "")),
					"fields": {"name": str(atk.get("name", "")), "value": oh.get("value", 0), "source_id": a["id"], "ends": ends}})
			"hp_max_drain":
				out.append({"op": "attack.hp_max_drain", "target": t["id"], "source": a["id"], "dtype": str(oh.get("dtype", "")), "heal": bool(oh.get("heal", false))})
			"speed_zero":
				out.append({"op": "effect.add", "target": t["id"], "kind": "speed_zero", "fields": {"name": str(atk.get("name", "")), "source_id": a["id"], "ends": ends}})
			"ignite", "drain_str", "curse":
				out.append({"op": "mon." + str(oh["type"]), "target": t["id"], "source": a["id"]})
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
	if t.is_empty() or not can_cast_shield(state, t) or not bool(r.get("hit", false)):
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
	if bool(r.get("hit", false)) and Creature.has_feature(t, "multiattack_defense"):
		eng.set_flag(state, ctx, a["id"], "mad_" + str(t["id"]))
	if bool(r.get("hit", false)):
		var d := base.duplicate(true)
		d["op"] = "attack.damage"
		next.append(d)
		var m := base.duplicate(true)
		m["op"] = "attack.mastery"
		next.append(m)
	elif bool(MagicAction.spell_def(eng, str(atk.get("spell_id", ""))).get("half_on_miss", false)):
		var hd: Dictionary = atk["damage"][0]      # Acid Arrow: i vedle stříkne polovina prvního zranění
		next.append({"op": "magic.dice", "kind": "damage", "cid": a["id"], "target": t["id"], "spell_id": str(atk["spell_id"]),
			"dice": str(hd.get("dice", "1d4")), "bonus": 0, "damage_type": str(hd.get("type", "acid")), "multiplier": 0.5})
	elif str(atk.get("source", "")) == "spell" and Creature.has_feature(a, "potent_cantrip") and int(atk.get("slot", 0)) == 0 \
			and atk.get("damage", []).size() > 0 and int(MagicAction.spell_def(eng, str(atk.get("spell_id", ""))).get("level", 0)) == 0:
		# Potent Cantrip (Evoker): minutí cantripem = polovina zranění, žádný další efekt.
		var pd: Dictionary = atk["damage"][0]
		next.append({"op": "magic.dice", "kind": "damage", "cid": a["id"], "target": t["id"], "spell_id": str(atk.get("spell_id", "")),
			"dice": str(pd.get("dice", "1d4")), "bonus": int(pd.get("bonus", 0)), "damage_type": str(pd.get("type", "force")), "multiplier": 0.5})
		next.append({"op": "emit.event", "type": EventTypes.NOTE, "data": {"text": "Potent Cantrip: polovina zranění i při minutí."}})
	else:
		# Graze: minutí → zranění = modifikátor vlastnosti útoku.
		if tactical(step, a, atk) == "graze" and int(atk.get("ability_mod", 0)) > 0 and step.get("mode", "") != "opportunity_none":
			var dt: String = atk.get("damage", [{}])[0].get("type", "slashing")
			next.append({"op": "emit.event", "type": EventTypes.NOTE, "data": {"text": "Graze: %s utrží %d i při minutí." % [t.get("name", ""), int(atk["ability_mod"])]}})
			next.append({"op": "dmg.apply", "target": t["id"], "source": a["id"],
				"parts": [{"amount": int(atk["ability_mod"]), "type": dt}], "crit": false})
	var af := base.duplicate(true)
	af["op"] = "attack.after"
	next.append(af)
	ctx.push_front(next)
	return CONT


static func tactical(step: Dictionary, a: Dictionary, atk: Dictionary) -> String:
	# Mistrovství zbraně pro tenhle útok; Tactical Master (Fighter 9) ho smí nahradit za Push, Sap nebo Slow.
	var m := str(atk.get("mastery", ""))
	if m != "" and Creature.has_feature(a, "tactical_master"):
		for r in step.get("riders", []):
			if str(r).begins_with("tactical_"):
				return str(r).trim_prefix("tactical_")
	return m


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
	var parts: Array = (atk["damage_bloodied"] if atk.has("damage_bloodied") and Creature.is_bloodied(a) else atk.get("damage", [])).duplicate(true)
	if atk.has("damage_vs_bloodied") and Creature.is_bloodied(t):
		parts = atk["damage_vs_bloodied"].duplicate(true)
	if bool(step.get("charged", false)):
		for cd in atk["charge"].get("damage", []):
			parts.append({"dice": cd.get("dice", ""), "bonus": int(cd.get("bonus", 0)), "type": cd.get("type", "")})
	var is_weapon: bool = str(atk.get("source", "weapon")) in ["weapon", "natural", "unarmed"]
	# Lehká zbraň druhou rukou / Cleave: bez modifikátoru vlastnosti (pokud není záporný).
	var strip_mod: bool = (step["mode"] == "offhand" and not Creature.has_feature(a, "fighting_style_two_weapon")) or step["mode"] == "cleave"
	if strip_mod:
		for p in parts:
			p["bonus"] = mini(int(p.get("bonus", 0)), 0)
	_static_bonuses(a, atk, parts)
	if str(atk.get("source", "")) == "unarmed" and Creature.has_feature(a, "empowered_strikes") and not parts.is_empty():
		parts[0]["type"] = best_type(eng, t, [str(parts[0].get("type", "bludgeoning")), "force"])
	if str(atk.get("source", "")) == "spell" and not parts.is_empty():
		if not step.has("_flat"):
			step["_flat"] = MagicAction.flat_bonus(ctx, a, MagicAction.spell_def(eng, str(atk.get("spell_id", ""))), str(parts[0].get("type", "")))
		parts[0]["bonus"] = int(parts[0].get("bonus", 0)) + int(step["_flat"])
	if mode == "adv":
		for b in atk.get("bonus_if_advantage", []):
			parts.append({"dice": b.get("dice", ""), "bonus": 0, "type": b.get("type", "")})
	if is_weapon and Creature.has_effect(a, "enlarge") and not parts.is_empty():
		parts.append({"dice": "1d4", "bonus": 0, "type": parts[0].get("type", "bludgeoning")})
	if not step.has("_sneak"):
		step["_sneak"] = sneak_attack_eligible(eng, state, a, t, atk, mode)
	if not step.has("_riders"):
		# Volby „při zásahu“ se zaplatí teď (jednou – krok se může po fyzickém hodu opakovat).
		var applied: Array = []
		var cunning := 0
		for rid in step.get("riders", []):
			var ca := state.creature(step["attacker"])
			if str(rid).begins_with("brutal_"):
				if str(step.get("_brutal", "")) == str(rid):
					applied.append({"id": rid, "slot": 0})
				continue
			if str(rid) == "cunning_stealth" and not eng.flag(state, a["id"], "stealth_attack"):
				continue
			if not Riders.fits(rid, atk, t, step["mode"], bool(step["_sneak"])) or Riders.block(eng, state, ca, rid) != "":
				continue
			if str(rid).begins_with("cunning_"):
				if cunning > 0:
					continue
				cunning += 1
			if str(rid).begins_with("open_hand_") and applied.any(func(x): return str(x["id"]).begins_with("open_hand_")):
				continue
			applied.append({"id": rid, "slot": Riders.pay(eng, state, ctx, ca, rid)})
		step["_riders"] = applied
		step["_cunning"] = cunning
		step["_extra"] = _once_per_turn_dice(eng, state, ctx, a, t, atk, step["mode"])
		ctx.vars["riders_%d" % int(step["aid"])] = applied
		a = state.creature(step["attacker"])
	for rp in Riders.damage_parts(t, step["_riders"]) + step["_extra"]:
		if str(rp.get("type", "")) == "weapon":
			rp = rp.merged({"type": parts[0].get("type", "slashing") if parts.size() > 0 else "slashing"}, true)
		parts.append(rp)
	if bool(step["_sneak"]):
		var sd := str(a.get("sneak_dice", "1d6"))
		if int(step.get("_cunning", 0)) > 0:
			sd = "%dd6" % maxi(0, int(sd.get_slice("d", 0)) - 1)
		parts.append({"dice": sd if not sd.begins_with("0") else "", "bonus": 0,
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
	if str(atk.get("source", "")) == "spell":
		res = MagicAction.empower(eng, state, ctx, step, a, all_sides, res)
	var gwf: bool = bool(atk.get("gwf", false))
	if not parts.is_empty() and bool(parts[0].get("explode", false)) and not step.has("_boom"):
		# Sorcerous Burst: za každou hozenou osmičku další d8 (nejvýš modifikátor vlastnosti).
		var boom := 0
		var eights: int = res.count(8)
		for i in mini(eights, maxi(1, int(a.get("spellcasting", {}).get("mod", 1)))):
			boom += eng.dice.roll_die(8)
		step["_boom"] = boom
	if int(step.get("_boom", 0)) > 0:
		parts[0]["bonus"] = int(parts[0].get("bonus", 0)) + int(step["_boom"])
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
	if is_weapon and Creature.has_effect(a, "reduce") and out_parts.size() > 0:
		out_parts[0]["amount"] = maxi(mini(1, int(out_parts[0]["amount"])), int(out_parts[0]["amount"]) - eng.dice.roll_die(4))
	if Creature.has_effect(a, "str_dis") and out_parts.size() > 0:
		out_parts[0]["amount"] = maxi(0, int(out_parts[0]["amount"]) - eng.dice.roll_die(8))
	var next: Array = [{"op": "attack.dmg_react", "target": t["id"], "source": a["id"], "parts": out_parts, "crit": crit, "melee": str(atk.get("kind", "melee")) == "melee"},
		{"op": "attack.retaliate", "attacker": a["id"], "target": t["id"]}]
	for e in Creature.effects_of(t, "fire_shield"):
		if str(atk.get("kind", "melee")) == "melee" and state.gap_ft(a, t) <= 5:
			next.append({"op": "magic.dice", "kind": "damage", "cid": t["id"], "target": a["id"], "spell_id": "", "label": "Fire Shield", "dice": "2d8", "bonus": 0, "damage_type": str(e.get("dtype", "fire"))})
	var hb: Dictionary = t.get("hit_back", {})
	if not hb.is_empty() and str(atk.get("kind", "melee")) == "melee":      # Corrosive Form: kdo ho udeří zblízka, popálí se
		next.append({"op": "magic.dice", "kind": "damage", "cid": t["id"], "target": a["id"], "spell_id": "", "label": str(hb.get("name", "")), "dice": str(hb.get("dice", "1d8")),
			"bonus": 0, "damage_type": str(hb.get("type", "acid"))})
	if str(atk.get("spell_id", "")) == "chromatic_orb":
		# Přeskok koule: na dvou osmistěnkách stejné číslo. Nejvýš tolikrát, kolikátý byl slot, a na každého jen jednou.
		var orb: Dictionary = ctx.vars.get("orb", {"hit": [], "left": maxi(1, int(atk.get("slot", 1)))})
		orb["hit"].append(t["id"])
		ctx.vars["orb"] = orb
		var d8s: Array = detail[0]["results"]
		if int(orb["left"]) > 0 and d8s.any(func(x): return d8s.count(x) > 1):
			next.append({"op": "attack.orb_leap", "attacker": a["id"], "from": t["id"], "atk": step["atk"].duplicate(true)})
	ctx.push_front(next)
	return CONT


static func _orb_leap(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var a := state.creature(step["attacker"])
	var from := state.creature(step["from"])
	var orb: Dictionary = ctx.vars.get("orb", {})
	if a.is_empty() or from.is_empty() or not Creature.is_active(a):
		return CONT
	var opts: Array = state.creatures().filter(func(o): return not (orb.get("hit", []) as Array).has(o["id"]) and Creature.is_hostile(a, o) \
		and not Creature.is_dead(o) and not Creature.is_down(o) and state.gap_ft(from, o) <= 30 and state.can_see(a, o))
	if opts.is_empty():
		return CONT
	if not bool(step.get("_asked", false)):
		step["_asked"] = true
		return eng.ask(state, ctx, "orb_leap", a["id"], {"title": "Koule přeskakuje!", "text": "Chromatic Orb: padla stejná čísla. Kam přeskočí?",
			"options": opts.map(func(o): return {"id": str(o["id"]), "name": str(o.get("name", ""))})})
	var pick := str(eng.take_answer(ctx).get("choice", "no"))
	if not opts.any(func(o): return str(o["id"]) == pick):
		return CONT
	orb["left"] = int(orb["left"]) - 1
	ctx.vars["orb"] = orb
	var aid := int(ctx.vars.get("_aid", 0)) + 1
	ctx.vars["_aid"] = aid
	eng.emit(state, ctx, EventTypes.ATTACK_DECLARED, {"attacker_id": a["id"], "target_id": pick, "attack_id": "chromatic_orb",
		"name": "Chromatic Orb (přeskok)", "mode": "spell", "kind": "ranged"})
	ctx.push_front([{"op": "attack.roll", "attacker": a["id"], "target": pick, "atk": step["atk"], "mode": "spell", "variant": "damage", "aid": aid}])
	return CONT


static func _static_bonuses(a: Dictionary, atk: Dictionary, parts: Array) -> void:
	# Pevné bonusy ke zranění: Rage (útoky Silou), Magic Weapon.
	if parts.is_empty():
		return
	if str(atk.get("ability", "")) == "str" and str(atk.get("source", "")) != "unarmed" and int(parts[0].get("bonus", 0)) > 0:
		parts[0]["bonus"] = int(parts[0]["bonus"]) + Creature.str_shift(a)
	if Creature.has_effect(a, "rage") and str(atk.get("ability", "")) == "str" and str(atk.get("source", "")) != "spell":
		parts[0]["bonus"] = int(parts[0].get("bonus", 0)) + int(a.get("rage_damage", 2))
	if ["weapon", "natural"].has(str(atk.get("source", "weapon"))):
		for e in Creature.effects_of(a, "magic_weapon").slice(0, 1):
			parts[0]["bonus"] = int(parts[0].get("bonus", 0)) + int(e.get("value", 1))


static func _once_per_turn_dice(eng, state: CombatState, ctx: ResolutionContext, a: Dictionary, t: Dictionary, atk: Dictionary, mode: String) -> Array:
	# Kostky navíc bez volby: Hunter's Mark / Hex, Divine Favor, Frenzy, Colossus Slayer.
	var out: Array = []
	for e in Creature.effects_of(t, "mark"):
		if str(e.get("source_id", "")) == a["id"]:
			out.append({"dice": str(e.get("dice", "1d6")), "bonus": 0, "type": str(e.get("damage_type", "force"))})
	for e in Creature.effects_of(a, "aura_strike"):
		# Conjure Minor Elementals: každý zásah cíle v dosahu víření duchů
		if state.gap_ft(a, t) <= int(e.get("radius_ft", 15)):
			out.append({"dice": str(e.get("dice", "2d8")), "bonus": 0, "type": best_type(eng, t, e.get("types", ["fire"]))})
	# Divine Strike (Cleric 7), Primal Strike (Druid 7), Lifedrinker (Warlock 9): jednou za vlastní tah, typ vybere appka podle cíle.
	var src := str(atk.get("source", "weapon"))
	var mine: bool = state.acts_now(a["id"])
	for x in [["divine_strike", src == "weapon", "1d8", ["radiant", "necrotic"]], ["lifedrinker", bool(atk.get("pact", false)), "1d6", ["radiant", "psychic", "necrotic"]],
			["primal_strike", src == "weapon" or (src == "natural" and str(a.get("shape", "")) != ""), "1d8", ["thunder", "lightning", "cold", "fire"]]]:
		if bool(x[1]) and mine and Creature.has_feature(a, x[0]) and not eng.flag(state, a["id"], str(x[0]) + "_used"):
			eng.set_flag(state, ctx, a["id"], str(x[0]) + "_used")
			out.append({"dice": x[2], "bonus": 0, "type": best_type(eng, t, x[3])})
	if str(atk.get("source", "weapon")) == "weapon":
		for e in Creature.effects_of(a, "weapon_damage_dice"):
			out.append({"dice": str(e.get("dice", "1d4")), "bonus": 0, "type": str(e.get("damage_type", "radiant"))})
		if Creature.has_feature(a, "colossus_slayer") and int(t.get("hp", 0)) < int(t.get("hp_max", 1)) and not eng.flag(state, a["id"], "colossus_used"):
			eng.set_flag(state, ctx, a["id"], "colossus_used")
			out.append({"dice": "1d8", "bonus": 0, "type": "weapon"})
	if Creature.has_feature(a, "frenzy") and Creature.has_effect(a, "rage") and Creature.has_effect(a, "reckless") \
			and str(atk.get("ability", "")) == "str" and mode != "opportunity" and not eng.flag(state, a["id"], "frenzy_used"):
		eng.set_flag(state, ctx, a["id"], "frenzy_used")
		out.append({"dice": "%dd6" % int(a.get("rage_damage", 2)), "bonus": 0, "type": "weapon"})
	return out


static func best_type(eng, t: Dictionary, types: Array) -> String:
	# Typ zranění, který na cíl nejvíc platí (při shodě první v seznamu).
	var best := str(types[0])
	for ty in types:
		if eng.damage_after_defenses(t, 10, str(ty)) > eng.damage_after_defenses(t, 10, best):
			best = str(ty)
	return best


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
	if bool(step.get("charged", false)) and bool(atk["charge"].get("prone", false)):
		next.append_array(on_hit_steps(eng, state, a, t, atk, [{"type": "add_condition", "condition": "prone"}]))
		if atk["charge"].has("then"):
			next.append({"op": "mon.follow_up", "attacker": a["id"], "target": t["id"], "attack_id": str(atk["charge"]["then"])})
	if not Creature.is_dead(t):
		next.append_array(Riders.after_steps(eng, state, a, t, ctx.vars.get("riders_%d" % int(step["aid"]), [])))
	# Další efekty kouzla při zásahu (Ray of Frost, Shocking Grasp, Guiding Bolt…).
	if atk.get("spell_effects", []).size() > 0:
		next.append_array(MagicAction.effect_steps(eng, state, ctx, MagicAction.spell_def(eng, str(atk.get("spell_id", ""))),
			a, t["id"], atk["spell_effects"], int(atk.get("slot", 0)), true))
	var m := tactical(step, a, atk)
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
	if step["mode"] == "main" and str(atk.get("source", "")) == "weapon" and Creature.has_feature(a, "horde_breaker") \
			and not eng.flag(state, a["id"], "horde_used"):
		eng.set_flag(state, ctx, a["id"], "horde_ready", {"target": step["target"], "attack_id": str(atk.get("id", ""))})
	return CONT
