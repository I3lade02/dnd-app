# standard.gd – ostatní akce 2024: Dash, Disengage, Dodge, Help, Hide, Ready, Search, Study, Utilize,
# Influence + schopnosti povolání/druhů/monster: Second Wind, Nimble Escape, Cunning Action,
# Adrenaline Rush, Action Surge, Steady Aim, únik z Grappled, dveře (interakce s předmětem).
# (Malé akce jsou v jednom souboru místo dash.gd, dodge.gd… – viz DECISIONS.md.)
class_name StandardActions
extends RefCounted

const CONT := 0
const PAUSE := 1

const ACTION_NAMES := {
	"dash": "Dash", "disengage": "Disengage", "dodge": "Dodge", "help": "Help", "hide": "Hide",
	"ready": "Ready", "search": "Search", "study": "Study", "utilize": "Utilize", "influence": "Influence",
	"second_wind": "Second Wind", "adrenaline_rush": "Adrenaline Rush", "action_surge": "Action Surge",
	"steady_aim": "Steady Aim", "rampage": "Rampage", "charge_dash": "Charge", "extinguish": "Uhasit se", "escape_grapple": "Únik ze sevření", "door": "Dveře",
	"trigger_ready": "Připravená akce",
}

const SEARCH_SKILLS := ["perception", "insight", "medicine", "survival"]
const STUDY_SKILLS := ["arcana", "history", "investigation", "nature", "religion"]


static func reaction_name(id: String) -> String:
	return {"uncanny_dodge": "Uncanny Dodge", "deflect_attacks": "Deflect Attacks", "stones_endurance": "Stone's Endurance"}.get(id, id)


static func bonus_allowed(actor: Dictionary, t: String) -> bool:
	# Může tvor tuto akci provést jako bonusovou akci?
	if t == "dash" and (Creature.has_effect(actor, "expeditious_retreat") or Creature.has_feature(actor, "monks_focus")):
		return true
	if t == "disengage" and (Creature.has_feature(actor, "monks_focus") or Creature.has_effect(actor, "bonus_disengage")):
		return true
	if Creature.has_feature(actor, "nimble_escape") and (t == "disengage" or t == "hide"):
		return true
	if Creature.has_feature(actor, "deathless_agility") and (t == "dash" or t == "disengage"):
		return true
	if Creature.has_feature(actor, "shadow_stealth") and t == "hide":
		return true
	if Creature.has_feature(actor, "cunning_action") and (t == "dash" or t == "disengage" or t == "hide"):
		return true
	# Thief (úr. 3) Fast Hands: Utilize (a Sleight of Hand – ověření řeší DM) bonusovou akcí.
	if Creature.has_feature(actor, "fast_hands") and t == "utilize":
		return true
	return false


static func escape_from(c: Dictionary) -> Dictionary:
	# Z čeho se jde akcí vymanit: Grappled, nebo Restrained z kouzla, které to dovoluje (Web, Entangle, Black Tentacles).
	var g := Conditions.get_entry(c, "grappled")
	if not g.is_empty():
		return g
	var r := Conditions.get_entry(c, "restrained")
	return r if r.has("escape_dc") else {}


static func validate(eng, state: CombatState, actor: Dictionary, action: Dictionary) -> String:
	var t: String = action.get("type", "")
	var turn: Dictionary = actor.get("turn", {})
	var as_bonus := bool(action.get("as_bonus", false))
	if not ACTION_NAMES.has(t):
		return "Neznámá akce: %s" % t
	if as_bonus and not bonus_allowed(actor, t):
		return "Tuto akci nemůžeš provést bonusovou akcí."
	var needs := "action"
	match t:
		"second_wind", "adrenaline_rush", "steady_aim", "rampage", "charge_dash":
			needs = "bonus"
		"action_surge":
			needs = ""
		"door":
			needs = "object_or_action"
	if as_bonus:
		needs = "bonus"
	if bool(action.get("as_haste", false)):
		if not ["dash", "disengage", "hide", "utilize"].has(t):
			return "Akce z Haste je jen na útok, Dash, Disengage, Hide nebo Utilize."
		if int(turn.get("haste", 0)) <= 0:
			return "Akce z Haste už je pryč."
		needs = ""
	if needs == "action" and int(turn.get("action", 0)) <= 0:
		return "Nemáš akci."
	if needs == "bonus" and int(turn.get("bonus", 0)) <= 0:
		return "Nemáš bonusovou akci."
	if needs == "object_or_action" and int(turn.get("object", 0)) <= 0 and int(turn.get("action", 0)) <= 0:
		return "Nemáš volnou interakci ani akci."
	match t:
		"second_wind":
			if int(actor.get("resources", {}).get("second_wind", {}).get("current", 0)) <= 0:
				return "Second Wind je vyčerpaný."
		"adrenaline_rush":
			if int(actor.get("resources", {}).get("adrenaline_rush", {}).get("current", 0)) <= 0:
				return "Adrenaline Rush je vyčerpaný."
		"action_surge":
			if int(actor.get("resources", {}).get("action_surge", {}).get("current", 0)) <= 0:
				return "Action Surge je vyčerpaný."
			if eng.flag(state, actor["id"], "action_surge_used"):
				return "Action Surge jen jednou za tah."
		"rampage":
			if not Creature.has_feature(actor, "rampage") or int(actor.get("resources", {}).get("rampage", {}).get("current", 0)) <= 0:
				return "Rampage už je pryč (1/den)."
			if not eng.flag(state, actor["id"], "hurt_bloodied"):
				return "Až potom, co v tomhle tahu zraní zkrvaveného tvora."
		"steady_aim":
			if not Creature.has_feature(actor, "steady_aim"):
				return "Nemáš Steady Aim."
			if bool(turn.get("moved", false)):
				return "Steady Aim jen pokud ses v tomto tahu nepohnul."
		"help":
			var tgt := state.creature(str(action.get("target_id", "")))
			if tgt.is_empty() or tgt["id"] == actor["id"]:
				return "Vyber cíl pomoci."
			if str(action.get("mode", "attack")) == "attack":
				if not Creature.is_hostile(actor, tgt):
					return "Pomoc s útokem: vyber nepřítele do 5 stop."
				if state.gap_ft(actor, tgt) > 5:
					return "Nepřítel musí být do 5 stop od tebe."
			else:
				if Creature.is_hostile(actor, tgt):
					return "Pomoc s ověřením: vyber spojence."
		"extinguish":
			if not MonsterTraits.is_burning(actor):
				return "Nehoříš."
		"charge_dash":
			if not Creature.has_feature(actor, "charge_dash"):
				return "Nemáš Charge."
		"hide":
			if as_bonus and Creature.has_feature(actor, "shadow_stealth") and not state.in_shadow(actor):
				return "Shadow Stealth jde jen v přítmí nebo ve tmě."
			for e in state.enemies_of(actor):
				if not Creature.is_active(e) or Conditions.is_incapacitated(e):
					continue
				if state.can_see(e, actor) and state.cover_between(e, actor) < 2:
					return "Na skrytí potřebuješ ¾ krytí a být mimo výhled nepřátel (%s tě vidí)." % e.get("name", "")
		"escape_grapple":
			if escape_from(actor).is_empty():
				return "Nejsi chycený."
		"door":
			var did := str(action.get("door_id", ""))
			var dd: Dictionary = state.grid().door(did)
			if dd.is_empty():
				return "Neznámé dveře."
			if not state.grid().door_near(Creature.footprint(actor), did):
				return "Dveře musí být vedle tebe."
			if str(dd.get("state", "closed")) == "locked":
				return "Dveře jsou zamčené."
			if str(dd.get("state", "closed")) == "open" and state.someone_in_doorway(did):
				return "Ve dveřích někdo stojí."
	return ""


static func begin(eng, state: CombatState, ctx: ResolutionContext) -> void:
	ctx.push_back([{"op": "std.do", "cid": ctx.actor_id, "action": ctx.action}])


static func exec(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	match step["op"]:
		"std.do":
			return _do(eng, state, ctx, step)
		"std.withdraw":
			# Pohyb o polovinu rychlosti bez příležitostných útoků (zjednodušeně do konce tahu).
			var w := state.creature(step["cid"])
			eng.restore(state, ctx, w["id"], "move_left", int(w["turn"].get("move_left", 0)) + int(Creature.current_speed(w) / 2))
			eng.add_effect(state, ctx, w["id"], "disengage", {"name": str(step.get("label", "")), "source_id": w["id"], "ends": eng.ends_end_this(state, w["id"])})
			return CONT
		"std.hide_result":
			var c := state.creature(step["cid"])
			var total := int(ctx.vars.get("hide_total", 0))
			if total >= 15:
				eng.add_condition(state, ctx, c["id"], "invisible", c["id"], {}, {"tag": "hide"})
				eng.restore(state, ctx, c["id"], "stealth", total)
				eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s se skryl (Stealth %d)." % [c.get("name", ""), total]})
			else:
				eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s se nepodařilo skrýt (%d < 15)." % [c.get("name", ""), total]})
			return CONT
		"std.search_result":
			var c2 := state.creature(step["cid"])
			var total2 := int(ctx.vars.get("search_total", 0))
			for e in state.enemies_of(c2):
				var inv := Conditions.get_entry(e, "invisible")
				if inv.is_empty() or str(inv.get("tag", "")) != "hide":
					continue
				if state.has_los_between(c2, e) and total2 >= int(e.get("stealth", 0)):
					eng.remove_condition(state, ctx, e["id"], "invisible", "found")
					eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s našel %s!" % [c2.get("name", ""), e.get("name", "")]})
			return CONT
		"std.heal_roll":
			var c3 := state.creature(step["cid"])
			var res = eng.roll_cached(state, ctx, step, "r", c3["id"], Dice.sides_list(step["dice"]), step.get("label", "Léčení"))
			if res == null:
				return PAUSE
			var amt := Dice.sum_with_signs(step["dice"], res) + int(step.get("bonus", 0))
			eng.emit_roll(state, ctx, step, "r", {"roller_id": c3["id"], "kind": "heal", "dice": step["dice"], "results": res,
				"modifier": int(step.get("bonus", 0)), "total": amt, "label": step.get("label", "")})
			ctx.push_front([{"op": "heal.apply", "target": str(step.get("target", c3["id"])), "amount": amt, "source": c3["id"],
				"reason": step.get("label", "")}])
			return CONT
	return CONT


static func _do(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var c := state.creature(step["cid"])
	var a: Dictionary = step["action"]
	var t: String = a.get("type", "")
	var cid: String = c["id"]
	var as_bonus := bool(a.get("as_bonus", false))
	# Spotřeba zdroje
	match t:
		"second_wind", "adrenaline_rush", "steady_aim", "rampage", "charge_dash":
			eng.spend(state, ctx, cid, "bonus")
		"action_surge":
			pass
		"door":
			if int(c["turn"].get("object", 0)) > 0:
				eng.spend(state, ctx, cid, "object")
			else:
				eng.spend(state, ctx, cid, "action")
		"trigger_ready":
			pass
		_:
			eng.spend(state, ctx, cid, "haste" if bool(a.get("as_haste", false)) else ("bonus" if as_bonus else "action"))
	eng.emit(state, ctx, EventTypes.ACTION_TAKEN, {"creature_id": cid, "action": t, "name": ACTION_NAMES.get(t, t),
		"as_bonus": as_bonus, "skill": a.get("skill", ""), "target_id": a.get("target_id", ""),
		"trigger": a.get("trigger", ""), "mode": a.get("mode", "")})
	match t:
		"dash":
			var sp := Creature.current_speed(c)
			eng.restore(state, ctx, cid, "move_left", int(c["turn"].get("move_left", 0)) + sp)
		"disengage":
			eng.add_effect(state, ctx, cid, "disengage", {"name": "Disengage", "source_id": cid, "ends": eng.ends_end_this(state, cid)})
		"dodge":
			eng.add_effect(state, ctx, cid, "dodge", {"name": "Dodge", "source_id": cid, "ends": eng.ends_start_next(state, cid)})
		"help":
			var tid: String = str(a.get("target_id", ""))
			if str(a.get("mode", "attack")) == "attack":
				eng.add_effect(state, ctx, tid, "help_attack", {"name": "Help", "side": c.get("side", ""), "source_id": cid,
					"ends": eng.ends_start_next(state, cid)})
			else:
				eng.add_effect(state, ctx, tid, "help_check", {"name": "Help", "skill": a.get("skill", ""), "source_id": cid,
					"ends": eng.ends_start_next(state, cid)})
		"hide":
			ctx.push_front([{"op": "check.roll", "cid": cid, "skill": "stealth", "label": "Hide (Stealth)", "key": "hide_total"},
				{"op": "std.hide_result", "cid": cid}])
		"search":
			var sk: String = str(a.get("skill", "perception"))
			if not SEARCH_SKILLS.has(sk):
				sk = "perception"
			ctx.push_front([{"op": "check.roll", "cid": cid, "skill": sk, "label": "Search", "key": "search_total"},
				{"op": "std.search_result", "cid": cid}])
		"study":
			var sk2: String = str(a.get("skill", "investigation"))
			if not STUDY_SKILLS.has(sk2):
				sk2 = "investigation"
			ctx.push_front([{"op": "check.roll", "cid": cid, "skill": sk2, "label": "Study"}])
		"utilize":
			if str(a.get("skill", "")) != "":
				ctx.push_front([{"op": "check.roll", "cid": cid, "skill": str(a["skill"]), "label": "Utilize"}])
		"influence":
			var sk3: String = str(a.get("skill", "persuasion"))
			ctx.push_front([{"op": "check.roll", "cid": cid, "skill": sk3, "label": "Influence"}])
		"ready":
			eng.add_effect(state, ctx, cid, "readied", {"name": "Ready", "trigger": str(a.get("trigger", "")), "source_id": cid,
				"ends": eng.ends_start_next(state, cid)})
		"trigger_ready":
			for e in Creature.effects_of(c, "readied"):
				eng.remove_effect(state, ctx, cid, int(e["eid"]), "triggered")
			eng.restore(state, ctx, cid, "ready_window", 1)
		"second_wind":
			eng.spend(state, ctx, cid, "res:second_wind")
			ctx.push_front([{"op": "std.heal_roll", "cid": cid, "dice": "1d10", "bonus": int(c.get("class_levels", {}).get("fighter", c.get("level", 1))),
				"label": "Second Wind"}])
			if Creature.has_feature(c, "tactical_shift"):
				ctx.push_back([{"op": "std.withdraw", "cid": cid, "label": "Tactical Shift"}])
		"extinguish":
			MonsterTraits.extinguish(eng, state, ctx, cid)
		"charge_dash":
			var cc := state.creature(cid)
			eng.restore(state, ctx, cid, "move_left", int(cc["turn"].get("move_left", 0)) + int(Creature.current_speed(cc) / 2))
		"rampage":
			eng.spend(state, ctx, cid, "res:rampage")
			eng.set_flag(state, ctx, cid, "rampage_on")
			var rc := state.creature(cid)
			eng.restore(state, ctx, cid, "move_left", int(rc["turn"].get("move_left", 0)) + int(Creature.current_speed(rc) / 2))
			eng.restore(state, ctx, cid, "attacks_left", int(rc["turn"].get("attacks_left", 0)) + 1)
		"adrenaline_rush":
			eng.spend(state, ctx, cid, "res:adrenaline_rush")
			var sp2 := Creature.current_speed(c)
			eng.restore(state, ctx, cid, "move_left", int(c["turn"].get("move_left", 0)) + sp2)
			ctx.push_front([{"op": "temp.set", "target": cid, "amount": int(c.get("pb", 2))}])
		"action_surge":
			eng.spend(state, ctx, cid, "res:action_surge")
			eng.set_flag(state, ctx, cid, "action_surge_used")
			eng.restore(state, ctx, cid, "action", int(c["turn"].get("action", 0)) + 1)
		"steady_aim":
			eng.add_effect(state, ctx, cid, "adv_next_attack", {"name": "Steady Aim", "source_id": cid, "ends": eng.ends_end_this(state, cid)})
			eng.restore(state, ctx, cid, "move_left", 0)
		"escape_grapple":
			var gr := escape_from(c)
			var src := state.creature(str(gr.get("source", "")))
			var dc := 8 + Creature.amod(src, "str") + int(src.get("pb", 2)) if not src.is_empty() else 10
			dc = int(gr.get("escape_dc", dc))
			var sk4: String = str(a.get("skill", ""))
			if str(gr["id"]) == "restrained":
				sk4 = "athletics"      # pavučina, chapadla, úponky: jen Síla
			elif sk4 == "":
				sk4 = "athletics" if Creature.skill_bonus(c, "athletics") >= Creature.skill_bonus(c, "acrobatics") else "acrobatics"
			ctx.push_front([{"op": "check.roll", "cid": cid, "skill": sk4, "dc": dc, "label": "Únik ze sevření",
				"on_success": [{"op": "cond.remove", "target": cid, "condition": str(gr["id"]), "reason": "escaped"}]}])
		"door":
			var did: String = str(a.get("door_id", ""))
			var dd: Dictionary = state.grid().door(did)
			var opening := str(dd.get("state", "closed")) != "open"
			eng.emit(state, ctx, EventTypes.DOOR_CHANGED, {"door_id": did, "state": "open" if opening else "closed",
				"open": opening, "by": cid})
	return CONT
