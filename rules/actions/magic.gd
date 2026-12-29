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


static func spell_for(eng, ctx: ResolutionContext, spell_id: String, caster: Dictionary) -> Dictionary:
	# Definice kouzla se zvoleným typem zranění ("chosen" → oheň…); dech Dragonborna bere typ z předků.
	var sp := spell_def(eng, spell_id)
	var tr: Dictionary = ctx.vars.get("transmute", {})
	if str(tr.get("spell_id", "-")) == spell_id and str(tr.get("by", "")) == str(caster.get("id", "")):
		sp = transmuted(sp, str(tr["type"]))
	if sp.has("free_at") and str(ctx.vars.get("slot_of", ["", 0])[0]) == spell_id and int(ctx.vars["slot_of"][1]) >= int(sp["free_at"]):
		# Bestow Curse z 5. kruhu: 8 hodin bez koncentrace.
		sp = str_to_var(var_to_str(sp).replace("\"type\": \"concentration\"", "\"type\": \"long\""))
		sp["concentration"] = false
		sp["duration"] = "8 hours"
	var dt := str(caster.get("breath_type", "")) if str(sp.get("dtype_from", "")) == "breath_type" else ""
	var choices: Array = sp.get("choose_type", [])
	if dt == "" and choices.is_empty():
		return sp
	if dt == "":
		dt = str(ctx.vars.get("dtype", ""))
		if not choices.has(dt):
			dt = str(choices[0])
	return str_to_var(var_to_str(sp).replace("\"chosen\"", "\"%s\"" % dt))


const TRANSMUTE := ["acid", "cold", "fire", "lightning", "poison", "thunder"]


static func transmute_options(sp: Dictionary) -> Array:
	# Transmuted Spell: na co jde změnit zranění kouzla (prázdné = kouzlo žádný z těch typů nemá, nebo si typ vybíráš tak jako tak).
	if not sp.get("choose_type", []).is_empty():
		return []
	var txt := var_to_str(sp)
	var has: Array = TRANSMUTE.filter(func(t): return txt.contains("\"damage_type\": \"%s\"" % t))
	return [] if has.is_empty() else TRANSMUTE.filter(func(t): return has.size() > 1 or t != has[0])


static func transmuted(sp: Dictionary, to: String) -> Dictionary:
	var txt := var_to_str(sp)
	for t in TRANSMUTE:
		txt = txt.replace("\"damage_type\": \"%s\"" % t, "\"damage_type\": \"%s\"" % to)
	return str_to_var(txt)


static func empower(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary, c: Dictionary, sides: Array, res: Array) -> Array:
	# Empowered Spell: kostky v dolní polovině (nejvýš Cha) se hodí znovu. Bod se utratí, jen když je co přehazovat, jednou za seslání.
	if step.has("_emp"):
		return step["_emp"]
	step["_emp"] = res
	if str(ctx.vars.get("empowered", "")) != str(c.get("id", "-")) or int(c.get("resources", {}).get("sorcery_points", {}).get("current", 0)) <= 0:
		return res
	var low: Array = range(res.size()).filter(func(i): return int(res[i]) * 2 <= int(sides[i]))
	low.sort_custom(func(x, y): return float(res[x]) / float(sides[x]) < float(res[y]) / float(sides[y]))
	low = low.slice(0, maxi(1, Creature.amod(c, "cha")))
	if low.is_empty():
		return res
	ctx.vars["empowered"] = ""
	eng.spend(state, ctx, c["id"], "res:sorcery_points", 1)
	var out := res.duplicate()
	for i in low:
		out[i] = eng.dice.roll_die(int(sides[i]))
	eng.emit(state, ctx, EventTypes.NOTE, {"text": "Empowered Spell: %s » %s." % [", ".join(low.map(func(i): return str(res[i]))), ", ".join(low.map(func(i): return str(out[i])))]})
	step["_emp"] = out
	return out


const DAMAGE_OPTIONS := {"acid": "kyselina", "bludgeoning": "drtivé", "cold": "chlad", "fire": "oheň", "lightning": "blesk", "necrotic": "nekrotické",
	"piercing": "bodné", "poison": "jed", "radiant": "zářivé", "slashing": "sečné", "thunder": "hrom"}


static func options(sp: Dictionary) -> Array:
	# Volba při seslání [{id, name}]: seznam v kouzle, nebo "skills" (Guidance) | "abilities" (Enhance Ability) | "damage_types" (Resistance).
	var o = sp.get("options", [])
	if o is Array:
		return o
	match str(o):
		"skills":
			return Ability.SKILL_NAMES.keys().map(func(k): return {"id": k, "name": Ability.SKILL_NAMES[k]})
		"abilities":
			return ["str", "dex", "int", "wis", "cha"].map(func(k): return {"id": k, "name": ABILITY_OPTIONS[k]})
		"beasts":
			return SpellEffects.beasts()
		"damage_types":
			return DAMAGE_OPTIONS.keys().map(func(k): return {"id": k, "name": DAMAGE_OPTIONS[k]})
	return []


const ABILITY_OPTIONS := {"str": "Síla", "dex": "Obratnost", "int": "Inteligence", "wis": "Moudrost", "cha": "Charisma"}


static func option_of(sp: Dictionary, picked: String) -> Dictionary:
	# Zvolená možnost; bez volby první v seznamu.
	var all := options(sp)
	for o in all:
		if str(o["id"]) == picked:
			return o
	return all[0] if not all.is_empty() else {}


static func _for_option(e: Dictionary, opt: Dictionary) -> bool:
	# Patří účinek ke zvolené možnosti? option = jedno id nebo seznam; bez něj platí vždycky.
	if not e.has("option") or opt.is_empty():
		return true
	return (e["option"] as Array).has(str(opt["id"])) if e["option"] is Array else str(e["option"]) == str(opt["id"])


static func sid_is_item(sp: Dictionary) -> bool:
	return str(sp.get("id", "")).begins_with("item:")


static func repeat_effect(c: Dictionary, spell_id: String) -> Dictionary:
	# Probíhající kouzlo, které lze každé kolo zopakovat (Spiritual Weapon, Call Lightning, přesun Hex…).
	for e in Creature.effects_of(c, "spell_repeat"):
		if str(e.get("spell_id", "")) == spell_id:
			return e
	return {}


static func has_mm(mm, what: String) -> bool:
	# Metamagie kouzla; se Sorcery Incarnate smí být dvě najednou: "quickened+heightened".
	return str(mm).split("+").has(what)


static func mm_cost(mm: String) -> int:
	var v := 0
	for m in mm.split("+", false):
		v += int(METAMAGIC.get(m, 0))
	return v


static func mm_limit(c: Dictionary) -> int:
	return 2 if Creature.has_feature(c, "sorcery_incarnate") and Creature.has_effect(c, "innate_sorcery") else 1


static func free_source(c: Dictionary, sid: String) -> String:
	# Čím zaplatit seslání zdarma: "will" (bez omezení), "free:<kouzlo>", "res:<společný zdroj>" (Natural Recovery), "" = nejde.
	if (c.get("at_will", []) as Array).has(sid):
		return "will"
	if int(c.get("free_casts", {}).get(sid, {}).get("current", 0)) > 0:
		return "free:" + sid
	var g: Dictionary = c.get("free_group", {})
	if (g.get("spells", []) as Array).has(sid) and int(c.get("resources", {}).get(str(g.get("res", "")), {}).get("current", 0)) > 0:
		return "res:" + str(g["res"])
	return ""


static func intervention_block(eng, c: Dictionary, sp: Dictionary) -> String:
	# Divine Intervention (Cleric 10): kterékoli kouzlo Cleric do 5. kruhu bez reakce, jednou za dlouhý odpočinek.
	if not Creature.has_feature(c, "divine_intervention") or int(c.get("resources", {}).get("divine_intervention", {}).get("current", 0)) <= 0:
		return "Divine Intervention už je vyčerpaná."
	if not sp.get("classes", []).has("cleric") or int(sp.get("level", 0)) < 1 or int(sp.get("level", 0)) > 5 or str(sp.get("casting_time", "")) == "reaction":
		return "Divine Intervention: jen kouzlo Cleric 1.–5. kruhu, které není reakce."
	return ""


static func flat_bonus(ctx: ResolutionContext, c: Dictionary, sp: Dictionary, dtype: String) -> int:
	# Pevný bonus k hodu na zranění kouzla: Potent Spellcasting (cantripy povolání), Elemental Affinity (+Cha) a Empowered
	# Evocation (+Int); poslední dvě platí jen pro jeden hod za seslání, hlídá to ctx.vars.
	if sp.is_empty() or sp.get("classes", []).is_empty():
		return 0
	var v := 0
	var cls: Array = c.get("class_levels", {}).keys()
	if int(sp.get("level", 0)) == 0 and Creature.has_feature(c, "potent_spellcasting") and cls.any(func(k): return sp["classes"].has(k)):
		v += maxi(0, Creature.amod(c, "wis"))
	if str(c.get("affinity", "")) != "" and str(c["affinity"]) == dtype and not bool(ctx.vars.get("_affinity", false)):
		ctx.vars["_affinity"] = true
		v += maxi(0, Creature.amod(c, "cha"))
	if str(sp.get("school", "")) == "evocation" and Creature.has_feature(c, "empowered_evocation") and sp["classes"].has("wizard") and not bool(ctx.vars.get("_empev", false)):
		ctx.vars["_empev"] = true
		v += maxi(0, Creature.amod(c, "int"))
	return v


static func in_multi(sp: Dictionary, c: Dictionary) -> bool:
	# Jde to použít místo jednoho útoku v Multiattacku (Shield Bash, Vampire Bite, drak a jeho Scorching Ray)?
	return bool(sp.get("replaces_attack", false)) or (not sp.is_empty() and AttackAction.multi_caps(c).has(attack_key(sp)))


static func needs_ok(sp: Dictionary, caster: Dictionary, t: Dictionary) -> bool:
	# Cíl musí být v některém stavu (Trample jen na Prone, Bite jen na sevřeného); needs_mine = ten stav na něm drží sesilatel.
	var need: Array = sp.get("target", {}).get("needs", [])
	if need.is_empty():
		return true
	var mine := bool(sp["target"].get("needs_mine", false))
	return need.any(func(x):
		var e := Conditions.get_entry(t, str(x))
		return not e.is_empty() and (not mine or str(e.get("source", "")) == str(caster.get("id", ""))))


static func cast_level(c: Dictionary, sp: Dictionary, action: Dictionary) -> int:
	# Kruh seslání: monstra mají u některých kouzel pevný vyšší kruh („level 4 version“).
	var lvl := int(sp.get("level", 0))
	if bool(action.get("free", false)) and c.get("cast_at", {}).has(str(sp.get("id", ""))):
		return maxi(lvl, int(c["cast_at"][str(sp["id"])]))
	return int(action.get("slot_level", lvl))


static func casting_time(sp: Dictionary, action: Dictionary, caster: Dictionary = {}) -> String:
	if (caster.get("quick", []) as Array).has(str(sp.get("id", ""))) and str(sp.get("casting_time", "")) == "action":
		return "bonus"
	if bool(action.get("intervention", false)):
		return "action"
	if bool(action.get("repeat", false)):
		return str(sp.get("repeat", {}).get("cast", "action"))
	if has_mm(action.get("metamagic", ""), "quickened") and str(sp.get("casting_time", "")) == "action":
		return "bonus"
	return str(sp.get("casting_time", "action"))


# Vybírá se nejvýš jedna (se Sorcery Incarnate dvě); Empowered (klíč empowered) a Seeking (výzva při minutí) jdou i k ní.
const METAMAGIC := {"quickened": 2, "heightened": 2, "careful": 1, "distant": 1, "twinned": 1, "subtle": 1, "transmuted": 1, "extended": 1}


static func _metamagic_block(actor: Dictionary, sp: Dictionary, action: Dictionary) -> String:
	var mm := str(action.get("metamagic", ""))
	var emp := bool(action.get("empowered", false))
	if mm == "" and not emp:
		return ""
	var list: Array = Array(mm.split("+", false))
	if list.any(func(m): return not METAMAGIC.has(m) or not Creature.has_feature(actor, "metamagic_" + m) or list.count(m) > 1) or (emp and not Creature.has_feature(actor, "metamagic_empowered")):
		return "Tuhle metamagii neovládáš."
	if list.size() > mm_limit(actor):
		return "Na kouzlo jde jen jedna metamagie (dvě až se Sorcery Incarnate a běžící Innate Sorcery)."
	if int(actor.get("resources", {}).get("sorcery_points", {}).get("current", 0)) < mm_cost(mm) + (1 if emp else 0):
		return "Nemáš dost Sorcery Points."
	if sp.get("classes", []).is_empty():
		return "Metamagie je jen pro kouzla."
	if list.has("transmuted"):
		var to := transmute_options(sp)
		if to.is_empty() or (str(action.get("damage_type", "")) != "" and not to.has(str(action["damage_type"]))):
			return "Transmuted jen pro zranění kyselinou, chladem, ohněm, bleskem, jedem nebo hromem."
	if list.has("extended") and ["", "instant", "1 round"].has(str(sp.get("duration", ""))):
		return "Extended jen pro kouzla, která trvají aspoň minutu."
	var saves: bool = sp.get("effects", []).any(func(e): return str(e.get("type", "")) == "save")
	if (list.has("heightened") or list.has("careful")) and not saves:
		return "Tahle metamagie je jen pro kouzla se záchranou."
	if list.has("quickened") and str(sp.get("casting_time", "")) != "action":
		return "Quickened jen pro kouzla sesílaná akcí."
	if list.has("twinned") and int(sp.get("upcast", {}).get("targets_per_level", 0)) <= 0:
		return "Twinned jen pro kouzla, kterým vyšší slot přidává cíl."
	return ""


static func attack_key(sp: Dictionary) -> String:
	# Klíč zvláštní akce v Multiattacku (id "<monstrum>:<akce>" → "<akce>").
	return str(sp.get("id", "")).get_slice(":", 1) if str(sp.get("id", "")).contains(":") else str(sp.get("id", ""))


static func save_dc(sp: Dictionary, caster: Dictionary) -> int:
	# Zvláštní akce monster mají DC ve statblocku, kouzla podle sesilatele.
	if sp.has("save_dc"):
		return int(sp["save_dc"])
	if sp.has("save_dc_ability"):
		return 8 + Creature.amod(caster, str(sp["save_dc_ability"])) + int(caster.get("pb", 2))
	return int(caster.get("spellcasting", {}).get("dc", 10)) + (1 if Creature.has_effect(caster, "innate_sorcery") else 0)


static func range_ft(sp: Dictionary, caster: Dictionary = {}, action: Dictionary = {}) -> int:
	var t: Dictionary = sp.get("target", {})
	var r := int(t["range_ft"]) if t.has("range_ft") else int(sp.get("range_ft", 0))
	if str(sp.get("id", "")) == "eldritch_blast" and Creature.has_feature(caster, "eldritch_spear"):
		r += 30 * int(caster.get("level", 1))
	if has_mm(action.get("metamagic", ""), "distant"):
		r = 30 if r <= 5 else r * 2
	return r


static func beam_count(caster: Dictionary) -> int:
	var cl := int(caster.get("level", 1))
	return 1 + (1 if cl >= 5 else 0) + (1 if cl >= 11 else 0) + (1 if cl >= 17 else 0)


static func max_targets(sp: Dictionary, slot_level: int, caster: Dictionary = {}, action: Dictionary = {}) -> int:
	var t: Dictionary = sp.get("target", {})
	var n := int(t.get("count", 1))
	if t.has("count_mod"):
		n = maxi(1, Creature.amod(caster, str(t["count_mod"])))      # Abjure Foes: tolik cílů, kolik Charisma
	var lvl := int(sp.get("level", 0))
	if bool(sp.get("beams", false)):
		return beam_count(caster)
	if has_mm(action.get("metamagic", ""), "twinned"):
		n += int(sp.get("upcast", {}).get("targets_per_level", 0))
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
	var div := bool(action.get("intervention", false))
	if div:
		var dwhy := intervention_block(eng, actor, sp)
		if dwhy != "":
			return dwhy
	elif not actor.get("spells", []).has(sid):
		return "Toto kouzlo nemáš připravené."
	var turn: Dictionary = actor.get("turn", {})
	if bool(sp.get("rider", false)):
		return "Zapíná se u útoku jako volba „Při zásahu“."
	if bool(sp.get("weapon_cantrip", false)):
		return "Najdeš ho mezi útoky zbraní."
	if Creature.has_effect(actor, "rage") and not sid.begins_with("item:"):
		return "V Rage nelze sesílat."
	if sp.get("components", []).has("V") and not bool(action.get("repeat", false)) and Zones.in_silence(state, actor) and not has_mm(action.get("metamagic", ""), "subtle"):
		return "V oblasti Silence nejde vyslovit slova kouzla."
	var repeat := bool(action.get("repeat", false))
	if repeat:
		if repeat_effect(actor, sid).is_empty():
			return "Kouzlo teď neběží."
		if str(sp.get("repeat", {}).get("when", "")) == "mark_down" and mark_alive(state, actor["id"], sid):
			return "Přesunout jde až po smrti cíle."
	var picked := str(action.get("option", ""))
	if picked != "" and not options(sp).any(func(o): return str(o["id"]) == picked):
		return "Neznámá volba kouzla."
	if bool(sp.get("concentration", false)) and not repeat and str(actor.get("concentration", {}).get("spell_id", "")) == "haste" \
			and Creature.effects_of(actor, "haste").any(func(e): return str(e.get("ends", {}).get("of", "")) == str(actor["id"])):
		return "Konec Haste tě vyčerpá (Incapacitated), nové soustředění bys neudržel."
	var mmb := _metamagic_block(actor, sp, action)
	if mmb != "":
		return mmb
	var ct := casting_time(sp, action, actor)
	var on_turn: bool = state.acts_now(actor["id"])
	if ct == "reaction":
		return "Toto kouzlo se sesílá jako reakce (nabídne se samo)."
	if ["minute", "hour"].has(ct):
		return "Sesílá se minuty až hodiny, v souboji na to není čas."
	if not on_turn:
		if not bool(turn.get("ready_window", false)) or int(turn.get("reaction", 0)) <= 0:
			return "Nejsi na tahu."
	elif ct == "bonus" and int(turn.get("bonus", 0)) <= 0:
		return "Nemáš bonusovou akci."
	elif ct == "action" and in_multi(sp, actor):
		var why := AttackAction.main_attack_block(eng, state, actor, attack_key(sp))
		if why != "":
			return why
	elif ct == "action" and int(turn.get("action", 0)) <= 0:
		return "Nemáš akci."
	var lvl := int(sp.get("level", 0))
	var slot := cast_level(actor, sp, action)
	var free := bool(action.get("free", false))
	var rcost := str(sp.get("resource_cost", ""))
	if rcost != "":
		# Schopnost povolání (Channel Divinity…) – místo slotu stojí použití zdroje.
		if int(actor.get("resources", {}).get(rcost, {}).get("current", 0)) <= 0:
			return "Nemáš žádné použití: %s." % str(sp.get("resource_name", rcost))
		lvl = 0
	elif lvl > 0 and not repeat and not div:
		if free:
			if free_source(actor, sid) == "":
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
	var rng := range_ft(sp, actor, action)
	var targets: Array = action.get("targets", [])
	match tmode:
		"self":
			pass
		"creature":
			var mm := darts(sp, slot)
			if targets.is_empty():
				return "Vyber cíl."
			if mm == 0 and targets.size() > max_targets(sp, slot, actor, action):
				return "Příliš mnoho cílů (max %d)." % max_targets(sp, slot, actor, action)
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
				if Wards.is_damaging(sp) and Wards.refused(eng, state, actor, t["id"]) != "":
					return Wards.refused(eng, state, actor, t["id"])
				if Creature.untouchable(t) != "" and t["id"] != actor["id"]:
					return Creature.untouchable(t)
				if Creature.has_effect(actor, "sealed") and t["id"] != actor["id"]:
					return "Z koule ven kouzlo neprojde."
				if str(sp.get("options", "")) == "beasts" and SpellEffects.form_block(t, str(action.get("option", ""))) != "":
					return SpellEffects.form_block(t, str(action.get("option", "")))
				if Creature.is_dead(t) and allow != "dead":
					return "%s je mrtvý." % t.get("name", "")
				if allow == "dead" and not Creature.is_dead(t):
					return "Cíl musí být mrtvý."
				if allow == "down" and not Creature.is_down(t):
					return "Cíl musí mít 0 HP."
				if allow == "ally" and Creature.is_hostile(actor, t):
					return "Cíl musí být spojenec."
				if allow == "unarmored" and int(t.get("ac_mage_armor", 0)) <= 0:
					return "Cíl nesmí mít zbroj."
				if allow == "other" and t["id"] == actor["id"]:
					return "Cíl musí být jiný tvor."
				if not needs_ok(sp, actor, t):
					return "Cíl musí být: %s." % ", ".join((sp["target"]["needs"] as Array).map(func(x): return Conditions.label(str(x))))
				var ctypes: Array = sp.get("target", {}).get("creature_types", [])
				if not ctypes.is_empty() and not ctypes.has(str(t.get("creature_type", "humanoid"))):
					return "Na %s to nefunguje." % t.get("name", "")
				if ctype != "" and str(t.get("creature_type", "humanoid")) != ctype:
					return "%s není %s." % [t.get("name", ""), {"humanoid": "humanoid", "undead": "nemrtvý", "beast": "zvíře"}.get(ctype, ctype)]
				var dist := state.gap_ft(actor, t) if t["id"] != actor["id"] else 0
				if dist > maxi(rng, 5):
					return "%s je mimo dosah kouzla (%d ft)." % [t.get("name", ""), rng]
				if t["id"] != actor["id"]:
					if not state.has_los_between(actor, t):
						return "Na %s nevidíš." % t.get("name", "")
					if state.cover_between(actor, t) >= 3:
						return "%s je za úplným krytím." % t.get("name", "")
					# Kouzla bez útoku míří na tvora, kterého vidíš (ne spojence ani dotek); útok kouzlem jde i poslepu s nevýhodou.
					if Creature.is_hostile(actor, t) and rng > 5 and not sp.get("effects", []).any(func(e): return str(e.get("type", "")) == "attack") \
							and not state.can_see(actor, t):
						return "%s nevidíš (tma nebo neviditelnost)." % t.get("name", "")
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
			var tn := Riding.natural_cells(actor)
			if tn > 1 and not state.fits(actor, pt, tn):
				return "Na to místo se nevejde (potřebuje %d×%d polí, vybrané je levé horní)." % [tn, tn]
			if not bool(sp.get("target", {}).get("no_los", false)) and not state.grid().has_los(Creature.pos(actor), pt):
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


static func mark_alive(state: CombatState, caster_id: String, spell_id: String) -> bool:
	for o in state.creatures():
		for e in Creature.effects_of(o, "mark"):
			if str(e.get("source_id", "")) == caster_id and str(e.get("spell_id", "")) == spell_id and not Creature.is_down(o):
				return true
	return false


static func wall_cells(state: CombatState, actor: Dictionary, sp: Dictionary, at: Vector2i, option: String) -> Array:
	# Kouzelná zeď se středem ve vybraném políčku: napříč (kolmo na sesilatele), podél, nebo do kruhu. Šikmá zeď je schodovitá,
	# ať se mezi políčky nedá proklouznout; pevná zeď vynechá políčka, na kterých někdo stojí.
	var t: Dictionary = sp["target"]
	var g := state.grid()
	var out: Array = []
	var add := func(c: Vector2i) -> bool:
		if not g.in_bounds(c) or g.is_blocked(c):
			return false
		if not out.has(c):
			out.append(c)
		return true
	if option == "ring":
		var r := int(t.get("ring_ft", 10)) / 5.0
		for y in range(at.y - int(r) - 1, at.y + int(r) + 2):
			for x in range(at.x - int(r) - 1, at.x + int(r) + 2):
				var d := Vector2(x - at.x, y - at.y).length()
				if d <= r + 0.5 and d > r - 0.5:
					add.call(Vector2i(x, y))
	else:
		var dir := TacticalGrid._dir8(Creature.pos(actor), at)
		if option != "along":
			dir = Vector2i(-dir.y, dir.x)
		var left := int(int(t.get("size_ft", 60)) / 5)
		if add.call(at):
			left -= 1
		var ends := {1: at, -1: at}      # roste střídavě na obě strany; kde narazí, tam končí a zbytek jde na druhou
		while left > 0 and not ends.is_empty():
			for sgn in ends.keys():
				if left <= 0:
					break
				var cur: Vector2i = ends[sgn]
				var nxt: Vector2i = cur + dir * sgn
				if not g.can_step(cur, nxt) or not add.call(nxt):
					ends.erase(sgn)
					continue
				if dir.x != 0 and dir.y != 0:
					add.call(Vector2i(nxt.x, cur.y))      # schodek
				ends[sgn] = nxt
				left -= 1
	if bool(sp.get("zone", {}).get("solid", false)):
		var taken := state.creature_cells([])
		out = out.filter(func(c): return not taken.has(c))
	return out


static func area_cells_for(state: CombatState, actor: Dictionary, sp: Dictionary, point, slot: int = 0, option: String = "") -> Array:
	var t: Dictionary = sp.get("target", {})
	if str(t.get("shape", "")) == "wall":
		return wall_cells(state, actor, sp, TacticalGrid.v2i(point), option)
	var from_self := str(t.get("origin", "self")) == "self"
	# Fog Cloud: vyšší slot zvětší oblast.
	var size := int(t.get("size_ft", 5)) + int(sp.get("upcast", {}).get("size_per_level", 0)) * maxi(0, slot - int(sp.get("level", 0)))
	var at := TacticalGrid.v2i(point)
	var from := Creature.pos(actor)
	var body: Array = Creature.footprint(actor)
	if from_self and body.size() > 1:
		if str(t.get("shape", "")) == "emanation":
			# Aura velkého tvora se měří od okraje jeho prostoru, ne z levého horního rohu.
			var all := {}
			for b in body:
				for x in state.grid().area_cells("emanation", size, b, b, true):
					all[x] = true
			return all.keys().filter(func(x): return not body.has(x))
		for b in body:      # dech vychází z políčka nejblíž k cíli
			if Vector2(b - at).length() < Vector2(from - at).length() - 0.01:
				from = b
		return state.grid().area_cells(str(t["shape"]), size, from, at, true, int(t.get("width_ft", 5))).filter(func(x): return not body.has(x))
	return state.grid().area_cells(str(t.get("shape", "sphere")), size, from, at, from_self, int(t.get("width_ft", 5)))


static func creatures_in_cells(state: CombatState, cells: Array, exclude: String = "") -> Array:
	var set := {}
	for c in cells:
		set[c] = true
	var out: Array = []
	for cr in state.creatures():
		if cr["id"] == exclude or Creature.is_dead(cr) or Creature.untouchable(cr) != "":
			continue
		for fc in Creature.footprint(cr):
			if set.has(fc):
				out.append(cr["id"])
				break
	out.sort()
	return out


static func begin(eng, state: CombatState, ctx: ResolutionContext) -> void:
	ctx.push_back([{"op": "ward.spell", "cid": ctx.actor_id, "action": ctx.action}, {"op": "magic.counter", "cid": ctx.actor_id, "action": ctx.action}, {"op": "magic.cast", "cid": ctx.actor_id, "action": ctx.action}])


static func exec(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	match step["op"]:
		"magic.cast":
			return _cast(eng, state, ctx, step)
		"magic.counter":
			return _counter(eng, state, ctx, step)
		"magic.countered":
			ctx.vars["countered"] = true
			return CONT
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
			var amt := int(step.get("amount", 5)) - int(ht.get("aid", 0))      # Aid z doby před soubojem se nesčítá
			if amt <= 0:
				return CONT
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
		"magic.burst":
			return _burst(eng, state, ctx, step)
		"magic.aura_save":
			return _aura_save(eng, state, ctx, step)
		"magic.zone_hit":
			# Tvor v zóně (vstup, začátek nebo konec tahu): účinek kouzla nejvýš jednou za tah.
			var z: Dictionary = state.data.get("zones", {}).get(str(step["zone"]), {})
			var zt := state.creature(step["target"])
			var fl := "zone_" + str(step["zone"])
			if z.is_empty() or not Creature.is_active(zt) or Creature.untouchable(zt) != "" or eng.flag(state, zt["id"], fl):
				return CONT
			eng.set_flag(state, ctx, zt["id"], fl)
			ctx.vars["metamagic"] = ""
			ctx.vars["_affinity"] = true      # „jeden hod za seslání“ už padl
			ctx.vars["_empev"] = true
			ctx.vars.erase("sculpt_left")
			ctx.vars["transmute"] = {"spell_id": str(z["spell_id"]), "by": str(z["source_id"]), "type": str(z["transmute"])} if z.has("transmute") else {}
			eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: %s." % [str(z["name"]), str(zt.get("name", ""))]})
			ctx.vars["dtype"] = str(z.get("dtype", ""))
			var zsp := spell_for(eng, ctx, str(z["spell_id"]), state.creature(str(z["source_id"])))
			if zsp.get("zone", {}).has("effects"):
				# Účinek zóny jiný než při seslání (Wall of Fire: zranění bez záchrany).
				ctx.push_front(effect_steps(eng, state, ctx, zsp, state.creature(str(z["source_id"])), str(zt["id"]), zsp["zone"]["effects"], int(z.get("slot", 0)), false))
				return CONT
			ctx.push_front([{"op": "magic.area", "cid": str(z["source_id"]), "spell_id": str(z["spell_id"]), "slot": int(z.get("slot", 0)), "targets": [zt["id"]]}])
			return CONT
		"magic.heal_half":
			var dealt := int(ctx.vars.get("dealt_" + str(step["target"]), 0))
			if dealt >= 2:
				ctx.push_front([{"op": "heal.apply", "target": step["cid"], "amount": int(dealt / 2), "source": step["cid"], "reason": str(step.get("spell_id", ""))}])
			return CONT
		"magic.revive":
			var dt := state.creature(step["target"])
			if not dt.is_empty() and Creature.is_dead(dt):
				eng.emit(state, ctx, EventTypes.REVIVED, {"creature_id": dt["id"], "hp_after": 1})
				eng.remove_condition(state, ctx, dt["id"], "unconscious", "revivify")
			return CONT
		"magic.dispel":
			return _dispel(eng, state, ctx, step)
		"magic.dash":
			var dc := state.creature(step["cid"])
			eng.restore(state, ctx, dc["id"], "move_left", int(dc["turn"].get("move_left", 0)) + Creature.current_speed(dc))
			return CONT
		"magic.end_conc":
			eng.end_concentration(state, ctx, str(step["target"]), str(step.get("spell_id", "")))
			return CONT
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
		# Škálují jen skutečné cantripy a dech Dragonborna – ne Divine Spark, Land's Aid, lektvary a akce monster.
		if not bool(sp.get("beams", false)) and (sp.get("classes", []).size() > 0 or sp.has("dtype_from")):
			count *= beam_count(caster)
		for k in sp.get("level_dice", {}):
			if int(caster.get("level", 1)) >= int(k):
				count += int(sp["level_dice"][k])      # Divine Spark, Land's Aid: kostky navíc podle úrovně povolání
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
		"end_of_this_turn":
			return eng.ends_end_this(state, who)
		"end_of_turn":
			return eng.ends_end_next(state, who)
		"long":
			return {"type": "long"}
	return {}


static func _dispel_darkness(eng, state: CombatState, ctx: ResolutionContext, sp: Dictionary, targets: Array) -> void:
	# Daylight: magická tma z kouzla do 3. kruhu, která zasahuje do jeho světla, zmizí.
	for tid in targets:
		var t := state.creature(str(tid))
		for z in Zones.all(state).duplicate():
			if str(z.get("obscure", "")) != "dark" or int(z.get("slot", 0)) > 3 or t.is_empty():
				continue
			if not Zones.cell_set(z).keys().any(func(c): return TacticalGrid.rect_gap(Creature.pos(t), Creature.size_cells(t), c, 1) * 5 <= int(sp["dispels_dark"])):
				continue
			eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s rozptýlil(a) tmu." % str(sp.get("name", ""))})
			if str(z.get("ends", {}).get("type", "")) == "concentration":
				eng.end_concentration(state, ctx, str(z["source_id"]), "dispelled")
			if state.data.get("zones", {}).has(z["id"]):
				eng.emit(state, ctx, EventTypes.ZONE_REMOVED, {"zone_id": z["id"], "name": z["name"], "reason": "dispelled"})


static func counterable(sp: Dictionary, action: Dictionary) -> bool:
	# Counterspell: jen skutečná kouzla se složkami. Na cantripy se neptáme (výzva by skákala při každém útoku).
	return not sp.is_empty() and int(sp.get("level", 0)) > 0 and not bool(sp.get("monster_action", false)) and not sid_is_item(sp) \
		and not bool(action.get("repeat", false)) and not has_mm(action.get("metamagic", ""), "subtle") and sp.get("components", []).size() > 0


static func can_counter(state: CombatState, o: Dictionary, caster: Dictionary) -> bool:
	if o.is_empty() or not o.get("spells", []).has("counterspell") or not Creature.is_hostile(o, caster) or not Creature.is_active(o) \
			or not Creature.has_reaction(o) or Creature.has_effect(o, "rage") or state.gap_ft(o, caster) > 60 or not state.can_see(o, caster):
		return false
	if int(o.get("free_casts", {}).get("counterspell", {}).get("current", 0)) > 0:
		return true
	return not Creature.flag(state.turn_id(), o, "slot_spent") and Creature.spell_slots_available(o, 3).size() > 0


static func _counter(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Než kouzlo začne platit, dostanou protivníci s Counterspellem výzvu; ptá se postupně, dokud ho někdo nezruší.
	var c := state.creature(step["cid"])
	if c.is_empty() or bool(ctx.vars.get("countered", false)) or ctx.vars.has("warded"):
		return CONT
	var sp := spell_for(eng, ctx, str(step["action"].get("spell_id", "")), c)
	if not counterable(sp, step["action"]):
		return CONT
	var who := str(step.get("_asked", ""))
	if who != "":
		step["_asked"] = ""
		var o := state.creature(who)
		if str(eng.take_answer(ctx).get("choice", "no")) == "counterspell" and can_counter(state, o, c):
			eng.spend(state, ctx, who, "reaction")
			if int(o.get("free_casts", {}).get("counterspell", {}).get("current", 0)) > 0:
				eng.spend(state, ctx, who, "free:counterspell")
			else:
				eng.spend(state, ctx, who, "slot:%d" % int(Creature.spell_slots_available(o, 3)[0]))
				eng.set_flag(state, ctx, who, "slot_spent")
			eng.emit(state, ctx, EventTypes.SPELL_CAST, {"caster_id": who, "spell_id": "counterspell", "name": "Counterspell", "targets": [c["id"]],
				"level": 3, "reaction": true})
			ctx.push_front([{"op": "save.roll", "cid": c["id"], "ability": "con", "dc": save_dc(spell_def(eng, "counterspell"), o), "source": who,
				"label": "Counterspell", "vs_condition": "", "magic": true, "on_fail": [{"op": "magic.countered"}], "on_success": []},
				{"op": "magic.counter", "cid": step["cid"], "action": step["action"], "done": step.get("done", []).duplicate()}])
			return CONT
	var done: Array = step.get("done", [])
	for o2 in state.creatures():
		if done.has(o2["id"]) or not can_counter(state, o2, c):
			continue
		done.append(o2["id"])
		step["done"] = done
		step["_asked"] = o2["id"]
		return eng.ask(state, ctx, "counterspell", o2["id"], {"title": "Counterspell?", "options": [{"id": "counterspell", "name": "Seslat Counterspell"}],
			"text": "%s sesílá %s (%d. kruh). Přerušit ho reakcí? Hází záchranu CON proti DC %d." % [c.get("name", ""), sp.get("name", ""),
			maxi(int(sp.get("level", 0)), int(step["action"].get("slot_level", 0))), save_dc(spell_def(eng, "counterspell"), o2)]})
	return CONT


static func _cast(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	if ctx.vars.has("warded"):
		return CONT      # Sanctuary: sesilatel si musí vybrat jiný cíl, nic neutratil
	var c := state.creature(step["cid"])
	var a: Dictionary = step["action"]
	var sid: String = a.get("spell_id", "")
	var repeat := bool(a.get("repeat", false))
	var rep := repeat_effect(c, sid) if repeat else {}
	ctx.vars["dtype"] = str(rep.get("dtype", a.get("damage_type", "")))
	ctx.vars["option"] = str(a["option"]) if str(a.get("option", "")) != "" else str(rep.get("option", ""))
	var mm := str(a.get("metamagic", ""))
	ctx.vars["metamagic"] = mm
	ctx.vars["empowered"] = str(c["id"]) if bool(a.get("empowered", false)) else ""
	for once in ["_affinity", "_empev", "_healer", "sculpt_left"]:
		ctx.vars.erase(once)
	var div := bool(a.get("intervention", false))
	var tr_to := str(rep.get("transmute", ""))
	if has_mm(mm, "transmuted"):
		tr_to = str(a.get("damage_type", ""))
		if tr_to == "":
			tr_to = str(transmute_options(spell_def(eng, sid))[0])
	ctx.vars["transmute"] = {"spell_id": sid, "by": str(c["id"]), "type": tr_to} if tr_to != "" else {}
	var paid := not bool(step.get("legendary", false))      # legendární akce už je zaplacená
	ctx.vars["slot_of"] = [sid, int(rep.get("slot", 0)) if repeat else int(a.get("slot_level", 0))]
	var sp := spell_for(eng, ctx, sid, c)
	var cid: String = c["id"]
	var lvl := int(sp.get("level", 0))
	var slot := cast_level(c, sp, a)
	if repeat:
		slot = int(rep.get("slot", lvl))
	if lvl == 0:
		slot = 0
	var on_turn: bool = state.acts_now(cid)
	var ct := casting_time(sp, a, c)
	if mm != "":
		eng.spend(state, ctx, cid, "res:sorcery_points", mm_cost(mm))
	if not paid:
		pass
	elif not on_turn:
		eng.spend(state, ctx, cid, "reaction")
		eng.restore(state, ctx, cid, "ready_window", 0)
	elif ct == "bonus":
		eng.spend(state, ctx, cid, "bonus")
	elif in_multi(sp, c):
		AttackAction.spend_main_attack(eng, state, ctx, c, attack_key(sp))
	else:
		eng.spend(state, ctx, cid, "action")
	if bool(ctx.vars.get("countered", false)):
		# Přerušené kouzlo: akce je pryč, slot zůstává. Svitek nebo seslání zdarma se spotřebuje.
		if str(sp.get("resource_cost", "")) != "":
			eng.spend(state, ctx, cid, "res:" + str(sp["resource_cost"]))
		elif div:
			eng.spend(state, ctx, cid, "res:divine_intervention")
		elif bool(a.get("free", false)) and not ["", "will"].has(free_source(c, sid)):
			eng.spend(state, ctx, cid, free_source(c, sid))
		eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: %s se rozplyne bez účinku." % [c.get("name", ""), sp.get("name", sid)]})
		return CONT
	if str(sp.get("resource_cost", "")) != "":
		eng.spend(state, ctx, cid, "res:" + str(sp["resource_cost"]))
		slot = 0
	elif div:
		eng.spend(state, ctx, cid, "res:divine_intervention")
	elif lvl > 0 and not repeat and paid:
		if bool(a.get("free", false)):
			if free_source(c, sid) != "will":
				eng.spend(state, ctx, cid, free_source(c, sid))
		else:
			eng.spend(state, ctx, cid, "slot:%d" % slot)
			eng.set_flag(state, ctx, cid, "slot_spent")
	var targets: Array = a.get("targets", [])
	var tmode: String = sp.get("target", {}).get("mode", "creature")
	if tmode == "self":
		targets = [cid]
	var area: Array = []
	if tmode == "area":
		var cells := area_cells_for(state, c, sp, a.get("point", [0, 0]), slot, option_of(sp, str(ctx.vars["option"])).get("id", ""))
		for cc in cells:
			area.append([cc.x, cc.y])
		targets = creatures_in_cells(state, cells, cid if str(sp.get("target", {}).get("origin", "self")) == "self" else "")
		var atype := str(sp.get("target", {}).get("creature_type", ""))
		if atype != "":
			targets = targets.filter(func(x): return str(state.creature(str(x)).get("creature_type", "humanoid")) == atype)
		if bool(sp.get("enemies_only", false)):
			targets = targets.filter(func(x): return Creature.is_hostile(c, state.creature(str(x))))
	if bool(sp.get("target", {}).get("allow_repeat", false)) and targets.size() > 0:
		# Paprsky bez vlastního cíle letí na poslední vybraný (Eldritch Blast, Scorching Ray).
		while targets.size() < max_targets(sp, slot, c, a):
			targets = targets + [targets[targets.size() - 1]]
	var effects: Array = sp.get("effects", [])
	eng.emit(state, ctx, EventTypes.SPELL_CAST, {"caster_id": cid, "spell_id": sid, "name": sp.get("name", sid),
		"attack_roll": effects.any(func(effect): return effect.get("type") == "attack"),
		"slot_level": slot, "targets": targets, "area": area, "point": a.get("point", null), "level": lvl,
		"shape": sp.get("target", {}).get("shape", ""), "free": bool(a.get("free", false)), "repeat": repeat, "metamagic": mm})
	if effects.any(func(effect): return str(effect.get("type", "")) == "save"):
		eng.set_flag(state, ctx, cid, "rage_keep")
	# Verbální složka ruší skrytí.
	if sp.get("components", []).has("V") and not has_mm(mm, "subtle"):
		var inv := Conditions.get_entry(c, "invisible")
		if not inv.is_empty() and str(inv.get("tag", "")) == "hide":
			eng.remove_condition(state, ctx, cid, "invisible", "cast")
	if not sid.begins_with("item:"):
		break_invisibility(eng, state, ctx, cid)
	if bool(sp.get("concentration", false)) and not repeat:
		eng.end_concentration(state, ctx, cid, "new_spell")
		var conc := {"creature_id": cid, "spell_id": sid, "name": sp.get("name", sid)}
		if has_mm(mm, "extended"):
			conc["extended"] = true      # výhoda na záchrany koncentrace
		eng.emit(state, ctx, EventTypes.CONCENTRATION_STARTED, conc)
	if sp.has("repeat") and not repeat:
		for old in Creature.effects_of(state.creature(cid), "spell_repeat"):
			if str(old.get("spell_id", "")) == sid:
				eng.remove_effect(state, ctx, cid, int(old["eid"]), "new_spell")
		eng.add_effect(state, ctx, cid, "spell_repeat", {"name": "", "spell_id": sid, "slot": slot, "dtype": ctx.vars["dtype"], "option": ctx.vars["option"], "transmute": tr_to, "source_id": cid,
			"ends": {"type": "concentration", "of": cid} if bool(sp.get("concentration", false)) else {"type": "long"}})
	if sp.has("dispels_dark"):
		_dispel_darkness(eng, state, ctx, sp, targets)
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
	if tmode == "area" and sp.has("zone"):
		# Oblast zůstane na mapě; stará stejného kouzla (přesun Moonbeam, nové seslání) zmizí.
		for z0 in Zones.all(state).duplicate():
			if str(z0["source_id"]) == cid and str(z0["spell_id"]) == sid:
				eng.emit(state, ctx, EventTypes.ZONE_REMOVED, {"zone_id": z0["id"], "name": z0["name"], "reason": "moved"})
		var zone := Zones.make(sp, cid, slot, area, "z%d" % eng.next_eid(state, ctx), bool(sp.get("concentration", false)))
		if tr_to != "":
			zone["transmute"] = tr_to
		if ctx.vars["dtype"] != "":
			zone["dtype"] = ctx.vars["dtype"]
		eng.emit(state, ctx, EventTypes.ZONE_ADDED, {"zone": zone})
		if not bool(sp["zone"].get("cast", false)):
			ctx.push_front(steps)
			return CONT
		for tz in targets:
			eng.set_flag(state, ctx, str(tz), "zone_" + str(zone["id"]))
	if tmode == "area":
		steps.append({"op": "magic.area", "cid": cid, "spell_id": sid, "slot": slot, "targets": targets})
		if str(sp.get("area_heal", "")) != "":
			# Land's Aid: vyléčí se nejvíc zraněný spojenec (i sesilatel) v oblasti.
			var worst := {}
			for o in state.creatures():
				if Creature.is_dead(o) or not (o["id"] == cid or Creature.is_ally(c, o)) or int(o.get("hp", 0)) >= int(o.get("hp_max", 1)):
					continue
				if not Creature.footprint(o).any(func(x): return area.has([x.x, x.y])):
					continue
				if worst.is_empty() or int(o["hp_max"]) - int(o["hp"]) > int(worst["hp_max"]) - int(worst["hp"]):
					worst = o
			if not worst.is_empty():
				steps.append({"op": "magic.dice", "kind": "heal", "cid": cid, "target": worst["id"], "spell_id": sid, "dice": scale_dice(str(sp["area_heal"]), sp, c, 0), "bonus": 0})
		ctx.push_front(steps)
		return CONT
	if SpellEffects.is_summon(sp):
		ctx.push_front([{"op": "fx.summon", "cid": cid, "to": a.get("point", [0, 0]), "spell_id": sid, "slot": maxi(slot, lvl), "option": ctx.vars["option"], "dtype": ctx.vars["dtype"]}])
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


static func break_invisibility(eng, state: CombatState, ctx: ResolutionContext, cid: String) -> void:
	# Kouzlo Invisibility končí, jakmile neviditelný zaútočí nebo sešle kouzlo. Sanctuary taky.
	Wards.end_sanctuary(eng, state, ctx, cid)
	var inv := Conditions.get_entry(state.creature(cid), "invisible")
	if inv.is_empty() or str(inv.get("tag", "")) != "invisibility":
		return
	eng.remove_condition(state, ctx, cid, "invisible", "attack")


static func effect_steps(eng, state: CombatState, ctx: ResolutionContext, sp: Dictionary, caster: Dictionary, tid: String,
		effects: Array, slot: int, skip_damage: bool) -> Array:
	# Převede seznam primitivních efektů na kroky pro jeden cíl.
	var out: Array = []
	var cid: String = caster["id"]
	var sid: String = sp.get("id", "")
	for e in effects:
		var et: String = e.get("type", "")
		if e.has("option") and not _for_option(e, option_of(sp, str(ctx.vars.get("option", "")))):
			continue      # účinek patří k jiné volbě
		match et:
			"attack":
				var dmg_parts: Array = []
				var other: Array = []
				for h in e.get("on_hit", []):
					if h.get("type", "") == "damage":
						var add := bool(h.get("add_mod", false)) or (sid == "eldritch_blast" and Creature.has_feature(caster, "agonizing_blast"))
						dmg_parts.append({"dice": scale_dice(str(h.get("dice", "")), sp, caster, slot),
							"bonus": spell_mod(caster) if add else 0, "type": h.get("damage_type", "force"), "explode": bool(h.get("explode", false))})
					else:
						other.append(h)
				if sid == "eldritch_blast" and Creature.has_feature(caster, "repelling_blast"):
					other.append({"type": "push", "distance_ft": 10, "max_size": "large"})
				var rng := maxi(range_ft(sp, caster, ctx.action), 5)
				var atk := {"id": sid, "name": sp.get("name", sid), "kind": "melee" if str(e.get("attack", "")).begins_with("melee") else "ranged",
					"to_hit": int(sp.get("attack_bonus", caster.get("spellcasting", {}).get("attack", 0))), "reach": rng, "range": [rng, rng],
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
					"dice": scale_dice(str(e.get("dice", "")), sp, caster, slot), "bonus": (spell_mod(caster) if bool(e.get("add_mod", false)) else 0) \
						+ int(sp.get("upcast", {}).get("flat_per_level", 0)) * maxi(0, slot - int(sp.get("level", 0)))})
			"note":
				out.append({"op": "emit.event", "type": EventTypes.NOTE, "data": {"text": "%s: %s %s." % [sp.get("name", sid),
					state.creature(tid).get("name", ""), str(e.get("text", ""))]}})
			"next_attack_disadvantage":
				out.append({"op": "effect.add", "target": tid, "kind": "dis_next_attack", "fields": {"name": sp.get("name", sid), "source_id": cid,
					"ends": convert_ends(eng, state, e.get("ends", {}), cid, tid)}})
			"burst":
				var bd := str(e.get("dice", "2d6"))
				var up := str(sp.get("upcast", {}).get("burst_dice_per_level", ""))
				if up != "" and slot > int(sp.get("level", 0)):
					bd = "%dd%d" % [int(bd.get_slice("d", 0)) + int(up.get_slice("d", 0)) * (slot - int(sp.get("level", 0))), int(bd.get_slice("d", 1))]
				out.append({"op": "magic.burst", "cid": cid, "target": tid, "spell_id": sid, "dice": bd, "effect": e})
			"heal_half":
				out.append({"op": "magic.heal_half", "cid": cid, "target": tid, "spell_id": sid})
			"revive":
				out.append({"op": "magic.revive", "target": tid})
			"dispel":
				out.append({"op": "magic.dispel", "cid": cid, "target": tid, "slot": slot})
			"dash":
				out.append({"op": "magic.dash", "cid": tid})
			"end_concentration":
				out.append({"op": "magic.end_conc", "target": tid, "spell_id": sid})
			"immune_after":
				out.append({"op": "effect.add", "target": tid, "kind": "special_immune", "fields": {"name": "", "spell_id": sid, "source_id": cid, "ends": {"type": "long"}}})
			"pull":
				out.append({"op": "move.forced", "cid": tid, "from": cid, "cells": int(int(e.get("distance_ft", 10)) / 5), "reason": sid, "toward": true})
			"add_condition":
				var extra := {}
				for k0 in ["with", "ft", "start_damage"]:
					if e.has(k0):
						extra[k0] = e[k0]
				if e.has("repeat_save"):
					extra["repeat_save"] = {"ability": str(e["repeat_save"].get("ability", "wis")),
						"dc": save_dc(sp, caster), "label": str(sp.get("name", sid))}
					for k in ["on_fail", "once", "no_los", "again"]:
						if e["repeat_save"].has(k):
							extra["repeat_save"][k] = e["repeat_save"][k]
				if e.has("escape_dc"):
					extra["escape_dc"] = int(e["escape_dc"])
				elif bool(e.get("escape", false)):
					extra["escape_dc"] = save_dc(sp, caster)
				if e.has("tag"):
					extra["tag"] = str(e["tag"])
				if bool(e.get("ends_on_damage", false)):
					extra["ends_on_damage"] = true
				var ca := {"op": "cond.add", "target": tid, "condition": e.get("condition", ""), "source": cid,
					"ends": convert_ends(eng, state, e.get("ends", {}), cid, tid), "extra": extra}
				if e.has("max_size"):
					ca["max_size"] = str(e["max_size"])
				out.append(ca)
			"hp_max_drain":
				out.append({"op": "attack.hp_max_drain", "target": tid, "source": cid, "dtype": str(e.get("dtype", "")), "heal": bool(e.get("heal", false))})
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
					"attack":
						kind = "attack_bonus"
						fields["value"] = int(e.get("value", 0))
					_:
						kind = stat
						fields["value"] = e.get("value", 0)
				var opt := option_of(sp, str(ctx.vars.get("option", "")))
				if not opt.is_empty():
					fields["name"] = "%s (%s)" % [sp.get("name", sid), opt["name"]]
				for k in e.get("fields", {}):
					fields[k] = str(opt.get("id", "")) if str(e["fields"][k]) == "$option" else e["fields"][k]
				if fields.has("dice") and ["aura_damage", "aura_strike"].has(stat):
					fields["dice"] = scale_dice(str(fields["dice"]), sp, caster, slot)
				elif bool(e.get("scale", false)):
					fields["dice"] = scale_dice(str(fields.get("dice", "")), sp, caster, slot)
				if stat == "start_turn_temp":
					fields["value"] = maxi(1, spell_mod(caster))
				if stat == "warding_bond":
					out.append({"op": "ward.unbond", "target": tid})
				if ["sanctuary", "curse_dodge"].has(stat):
					fields["dc"] = save_dc(sp, caster)
				if stat == "shillelagh":
					fields["value"] = spell_mod(caster)
				var at: Dictionary = sp.get("upcast", {}).get("value_at_level", {})
				for k in at:
					if slot >= int(k):
						fields["value"] = at[k]
				if fields.has("repeat_save"):
					var rs: Dictionary = fields["repeat_save"]
					fields["repeat_save"] = {"ability": str(rs.get("ability", "wis")), "dc": save_dc(sp, caster)}
					if rs.has("dice"):
						fields["repeat_save"]["dice"] = scale_dice(str(rs["dice"]), sp, caster, slot)
						fields["repeat_save"]["damage_type"] = str(rs.get("damage_type", "psychic"))
				out.append({"op": "effect.add", "target": tid, "kind": kind, "fields": fields})
			"push":
				if e.has("max_size") and Ability.size_index(str(state.creature(tid).get("size", "medium"))) > Ability.size_index(str(e["max_size"])):
					continue
				out.append({"op": "move.forced", "cid": tid, "from": cid, "cells": int(int(e.get("distance_ft", 10)) / 5), "reason": sid})
			"next_attack_advantage":
				out.append({"op": "effect.add", "target": tid, "kind": "adv_next_attack_against",
					"fields": {"name": sp.get("name", sid), "source_id": cid,
						"ends": convert_ends(eng, state, e.get("ends", {"type": "end_of_turn", "of": "caster"}), cid, tid)}})
			"no_opportunity_attacks":
				out.append({"op": "effect.add", "target": tid, "kind": "no_opportunity_attacks",
					"fields": {"name": sp.get("name", sid), "source_id": cid,
						"ends": convert_ends(eng, state, e.get("ends", {"type": "start_of_turn", "of": "target"}), cid, tid)}})
			"form":
				out.append({"op": "mon.form", "target": tid, "form": str(e.get("form", "")), "fields": e.get("fields", {})})
			"remove_curses":
				out.append({"op": "mon.lift_curse", "target": tid})
			"polymorph":
				out.append({"op": "fx.polymorph", "cid": cid, "target": tid, "form": str(ctx.vars.get("option", ""))})
			"restore":
				out.append({"op": "fx.restore", "target": tid, "what": str(e.get("what", ""))})
			"dominate":
				out.append({"op": "effect.add", "target": tid, "kind": "dominated", "fields": {"name": sp.get("name", sid), "source_id": cid, "spell_id": sid,
					"side": caster.get("side", ""), "controller": caster.get("controller", "dm"), "save_on_damage": {"ability": "wis", "dc": save_dc(sp, caster)},
					"ends": convert_ends(eng, state, e.get("ends", {"type": "concentration"}), cid, tid)}})
			"stabilize":
				out.append({"op": "magic.stabilize", "target": tid})
	return out


static func _dice_effect(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var c := state.creature(step["cid"])
	var expr: String = step["dice"]
	var res = eng.roll_cached(state, ctx, step, "r", c["id"], Dice.sides_list(expr), step.get("kind", ""))
	if res == null:
		return PAUSE
	var kind: String = step["kind"]
	if kind == "damage" and str(step.get("spell_id", "")) != "":
		res = empower(eng, state, ctx, step, c, Dice.sides_list(expr), res)
	if kind == "heal" and Creature.has_effect(state.creature(step["target"]), "max_healing"):
		res = Dice.sides_list(expr)   # Beacon of Hope: léčení vždy na maximum
	if kind == "damage" and not step.has("_flat"):
		step["_flat"] = flat_bonus(ctx, c, spell_def(eng, str(step.get("spell_id", ""))), str(step.get("damage_type", ""))) if not step.has("label") else 0
	var mod := int(step.get("bonus", 0)) + int(step.get("_flat", 0))
	var total := maxi(0, Dice.sum_with_signs(expr, res) + mod)
	eng.emit_roll(state, ctx, step, "r", {"roller_id": c["id"], "kind": "heal" if kind != "damage" else "damage",
		"dice": expr, "results": res, "modifier": mod, "total": total, "target_id": step["target"],
		"label": str(step.get("label", spell_def(eng, str(step.get("spell_id", ""))).get("name", "")))})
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
			var heals: Array = [{"op": "heal.apply", "target": step["target"], "amount": total + extra, "source": c["id"], "reason": step.get("spell_id", "")}]
			if int(step.get("slot", 0)) > 0 and step["target"] != c["id"] and Creature.has_feature(c, "blessed_healer") and not bool(ctx.vars.get("_healer", false)):
				ctx.vars["_healer"] = true      # Blessed Healer: jednou za seslání 2 + kruh slotu i sobě
				heals.append({"op": "heal.apply", "target": c["id"], "amount": 2 + int(step["slot"]), "source": c["id"], "reason": "Blessed Healer"})
			if int(step.get("slot", 0)) > 0:
				# Life Bond: kouzlo, které vyléčí pána, vyléčí o stejně i jeho oře do 5 stop.
				var healed := state.creature(str(step["target"]))
				for o in state.creatures():
					if str(o.get("monster_id", "")) == Companions.STEED and str(o.get("companion_of", "")) == str(healed.get("char_id", "-")) \
							and Creature.is_active(o) and state.gap_ft(o, healed) <= 5:
						heals.append({"op": "heal.apply", "target": o["id"], "amount": total + extra, "source": c["id"], "reason": "life_bond"})
			ctx.push_front(heals)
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
	var sp := spell_for(eng, ctx, step["spell_id"], c)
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
	res = empower(eng, state, ctx, step, c, sides, res)
	var idx := 0
	var shared := {}
	var flat := 0
	var total_all := 0
	for i in keys.size():
		var n := Dice.sides_list(exprs[i]).size()
		if not step.has("_flat_%d" % i):
			step["_flat_%d" % i] = flat_bonus(ctx, c, sp, str(dmg[keys[i]].get("damage_type", "")))
		flat += int(step["_flat_%d" % i])
		var v := Dice.sum_with_signs(exprs[i], res.slice(idx, idx + n)) + int(step["_flat_%d" % i])
		idx += n
		shared[keys[i]] = v
		total_all += v
	if sides.size() > 0:
		eng.emit_roll(state, ctx, step, "r", {"roller_id": c["id"], "kind": "damage", "dice": "+".join(exprs), "results": res,
			"modifier": flat, "total": total_all, "label": sp.get("name", ""), "area": true})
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
	var sp := spell_for(eng, ctx, step["spell_id"], c)
	var e: Dictionary = step["effect"]
	if Creature.effects_of(t, "special_immune").any(func(x): return str(x.get("spell_id", "")) == str(sp.get("id", "")) and str(x.get("source_id", "")) == str(c.get("id", ""))):
		return CONT      # jednou odolal (Horrific Visage, Moan), teď už se toho nebojí
	if (e.get("not_species", []) as Array).has(str(t.get("species", ""))) or (e.has("not_immune") and Conditions.is_immune(t, str(e["not_immune"]))):
		eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: na %s kouzlo nepůsobí." % [sp.get("name", ""), t.get("name", "")]})
		return CONT
	var mm := str(step.get("mm", ctx.vars.get("metamagic", "")))
	var careful_left := int(ctx.vars.get("careful_left", maxi(1, spell_mod(c))))
	if has_mm(mm, "careful") and Creature.is_ally(c, t) and careful_left > 0:
		ctx.vars["careful_left"] = careful_left - 1
		eng.emit(state, ctx, EventTypes.NOTE, {"text": "Careful Spell chrání %s." % t.get("name", "")})
		return CONT
	var slot := int(step.get("slot", 0))
	var sculpt := int(ctx.vars.get("sculpt_left", 1 + maxi(slot, int(sp.get("level", 0)))))
	if str(sp.get("school", "")) == "evocation" and Creature.has_feature(c, "sculpt_spells") and Creature.is_ally(c, t) and sculpt > 0 and state.can_see(c, t):
		ctx.vars["sculpt_left"] = sculpt - 1
		eng.emit(state, ctx, EventTypes.NOTE, {"text": "Sculpt Spells: %s je mimo účinek." % t.get("name", "")})
		return CONT
	if str(e.get("ability", "")) == "dex" and Creature.has_feature(t, "evasion") and not Conditions.is_incapacitated(t):
		e = _evade(e)
	var heightened: bool = has_mm(mm, "heightened") and not bool(ctx.vars.get("heightened_used", false)) and Creature.is_hostile(c, t)
	if heightened:
		ctx.vars["heightened_used"] = true
	if bool(e.get("willing_ok", false)) and not Creature.is_hostile(c, t):
		# Spojenec se kouzlu nebrání (Enlarge/Reduce).
		ctx.push_front(effect_steps(eng, state, ctx, sp, c, t["id"], e.get("on_fail", []), slot, false))
		return CONT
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
	if str(sp.get("id", "")) == "turn_undead" and Creature.has_feature(c, "sear_undead"):
		# Sear Undead: neúspěch = navíc (Wis)d8 zářivého zranění; zranění odvrácení neruší, proto jde první.
		on_fail = [{"op": "magic.dice", "kind": "damage", "cid": c["id"], "target": t["id"], "spell_id": "turn_undead", "label": "Sear Undead",
			"dice": "%dd8" % maxi(1, Creature.amod(c, "wis")), "bonus": 0, "damage_type": "radiant"}] + on_fail
	var vs := ""
	for fe2 in e.get("on_fail", []):
		if str(fe2.get("type", "")) == "add_condition" and vs == "":
			vs = str(fe2.get("condition", ""))
	ctx.push_front([{"op": "save.roll", "cid": t["id"], "ability": str(e.get("ability", "dex")),
		"dc": save_dc(sp, c), "source": c["id"], "label": sp.get("name", ""), "vs_condition": vs,
		"magic": not bool(sp.get("monster_action", false)) and not sid_is_item(sp), "dis": heightened,
		"adv": bool(e.get("adv_if_hostile", false)) and Creature.is_hostile(c, t), "cover": cover, "ignore_cover": bool(e.get("ignore_cover", false)), "on_fail": on_fail, "on_success": on_succ}])
	return CONT


static func _evade(e: Dictionary) -> Dictionary:
	# Evasion (Monk a Rogue 7): kde úspěch znamená půlku, tam úspěch nic a neúspěch půlka.
	var halves: bool = e.get("on_success", []).any(func(x): return str(x.get("type", "")) == "damage" and float(x.get("multiplier", 1.0)) < 1.0)
	if not halves:
		return e
	var out := e.duplicate(true)
	out["on_success"] = out["on_success"].filter(func(x): return str(x.get("type", "")) != "damage")
	for x in out.get("on_fail", []):
		if str(x.get("type", "")) == "damage":
			x["multiplier"] = 0.5 * float(x.get("multiplier", 1.0))
	return out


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


static func _burst(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Výbuch kolem cíle (Ice Knife): cíl i tvorové do N stop hází záchranu, zranění se hází jednou.
	var c := state.creature(step["cid"])
	var t := state.creature(step["target"])
	if t.is_empty():
		return CONT
	var e: Dictionary = step["effect"]
	var sp := spell_def(eng, str(step["spell_id"]))
	var res = eng.roll_cached(state, ctx, step, "r", c["id"], Dice.sides_list(step["dice"]), str(sp.get("name", "")))
	if res == null:
		return PAUSE
	var total := Dice.sum_with_signs(step["dice"], res)
	eng.emit_roll(state, ctx, step, "r", {"roller_id": c["id"], "kind": "damage", "dice": step["dice"], "results": res, "modifier": 0,
		"total": total, "label": sp.get("name", ""), "area": true})
	var steps: Array = []
	for o in state.creatures():
		if Creature.is_dead(o) or (o["id"] != t["id"] and state.gap_ft(o, t) > int(e.get("radius_ft", 5))):
			continue
		steps.append({"op": "save.roll", "cid": o["id"], "ability": str(e.get("ability", "dex")), "dc": save_dc(sp, c), "source": c["id"],
			"label": sp.get("name", ""), "magic": true, "on_fail": [{"op": "dmg.apply", "target": o["id"], "source": c["id"],
				"parts": [{"amount": total, "type": str(e.get("damage_type", "cold"))}], "crit": false}]})
	ctx.push_front(steps)
	return CONT


static func _aura_save(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var c := state.creature(step["cid"])
	var t := state.creature(step["target"])
	if c.is_empty() or t.is_empty() or Creature.is_dead(t):
		return CONT
	var res = eng.roll_cached(state, ctx, step, "r", c["id"], Dice.sides_list(step["dice"]), str(step.get("label", "")))
	if res == null:
		return PAUSE
	var total := Dice.sum_with_signs(step["dice"], res)
	eng.emit_roll(state, ctx, step, "r", {"roller_id": c["id"], "kind": "damage", "dice": step["dice"], "results": res, "modifier": 0,
		"total": total, "label": str(step.get("label", "")), "target_id": t["id"]})
	var part := func(v: int): return [{"op": "dmg.apply", "target": t["id"], "source": c["id"], "parts": [{"amount": v, "type": step["damage_type"]}], "crit": false}]
	ctx.push_front([{"op": "save.roll", "cid": t["id"], "ability": str(step["ability"]), "dc": int(c.get("spellcasting", {}).get("dc", 10)),
		"source": c["id"], "label": str(step.get("label", "")), "magic": true, "on_fail": part.call(total), "on_success": part.call(int(total / 2))}])
	return CONT


static func _dispel(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Dispel Magic: ukončí na cíli kouzla (efekty a stavy z kouzel) a jeho vlastní koncentraci.
	var t := state.creature(step["target"])
	if t.is_empty():
		return CONT
	var n := 0
	var c := state.creature(str(step.get("cid", "")))
	var tried := {}
	var breaks := func(sid: String) -> bool:
		# Kouzlo do 3. kruhu (nebo do kruhu slotu) končí samo, silnější jen po ověření sesílací vlastnosti proti DC 10 + kruh.
		var lvl := int(spell_def(eng, sid).get("level", 0))
		if lvl <= maxi(3, int(step.get("slot", 3))):
			return true
		if not tried.has(sid):
			var r: int = eng.dice.roll_die(20)
			var tot := r + spell_mod(c)
			tried[sid] = tot >= 10 + lvl
			eng.emit(state, ctx, EventTypes.NOTE, {"text": "Dispel Magic na %s: d20 [%d] %+d proti DC %d, %s." % [str(spell_def(eng, sid).get("name", sid)), r, spell_mod(c), 10 + lvl,
				"povedlo se" if tried[sid] else "kouzlo drží"]})
		return tried[sid]
	for e in t.get("effects", []).duplicate():
		if str(e.get("spell_id", "")) != "" and str(e.get("kind", "")) != "spell_repeat" and breaks.call(str(e["spell_id"])):
			eng.remove_effect(state, ctx, t["id"], int(e["eid"]), "dispel")
			n += 1
	for cond in t.get("conditions", []).duplicate():
		if str(cond.get("ends", {}).get("type", "")) == "concentration" or not cond.get("repeat_save", {}).is_empty():
			eng.remove_condition(state, ctx, t["id"], cond["id"], "dispel")
			n += 1
	if not t.get("concentration", {}).is_empty() and breaks.call(str(t["concentration"].get("spell_id", ""))):
		eng.end_concentration(state, ctx, t["id"], "dispel")
		n += 1
	eng.emit(state, ctx, EventTypes.NOTE, {"text": "Dispel Magic: ukončeno kouzel: %d." % n if n > 0 else "Dispel Magic: na cíli nic neběží."})
	return CONT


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
	res = empower(eng, state, ctx, step, c, sides, res)
	var per := Dice.sides_list(expr).size()
	var by_target := {}
	var total := 0
	for i in assign.size():
		var v := Dice.sum_with_signs(expr, res.slice(i * per, (i + 1) * per))
		if i == 0:
			if not step.has("_flat"):
				step["_flat"] = flat_bonus(ctx, c, spell_def(eng, str(step.get("spell_id", ""))), str(step.get("damage_type", "force")))
			v += int(step["_flat"])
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
