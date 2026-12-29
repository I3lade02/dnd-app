# class_actions.gd – akce povolání a druhů, které nejsou útok ani kouzlo: Rage, Reckless Attack, Lay On Hands,
# Bardic Inspiration, Patient Defense, Step of the Wind, Innate Sorcery, Font of Magic, Sacred Weapon, Wild Shape, Large Form…
# Každá akce má v DEFS cenu (bonus/akce/nic), zdroj a potřebnou schopnost; účinek je v _do.
class_name ClassActions
extends RefCounted

const CONT := 0
const PAUSE := 1

# cost: "bonus" | "action" | "" ; res: zdroj, amount: kolik; feature: co musí tvor mít; target: "ally" | "other" | ""
const DEFS := {
	"rage": {"name": "Rage", "cost": "bonus", "res": "rage", "feature": "rage", "tip": "Rezistence vůči fyzickému zranění, +zranění útoky Silou, výhoda na Sílu. Nelze sesílat."},
	"rage_extend": {"name": "Prodloužit Rage", "cost": "bonus", "feature": "rage", "tip": "Rage vydrží další kolo i bez útoku."},
	"reckless": {"name": "Reckless Attack", "cost": "", "feature": "reckless_attack", "tip": "Výhoda na útoky Silou, ale i na útoky proti tobě, do začátku dalšího tahu."},
	"lay_on_hands": {"name": "Lay On Hands", "cost": "bonus", "res": "lay_on_hands", "feature": "lay_on_hands", "target": "ally", "range": 5, "tip": "Dotek: vyléčí z tvé zásoby tolik, kolik cíli chybí."},
	"lay_on_hands_cure": {"name": "Lay On Hands: jed", "cost": "bonus", "res": "lay_on_hands", "amount": 5, "feature": "lay_on_hands", "target": "ally", "range": 5, "tip": "Za 5 HP ze zásoby ukončí Poisoned."},
	"sacred_weapon": {"name": "Sacred Weapon", "cost": "", "res": "channel_divinity", "feature": "sacred_weapon", "tip": "Útoky na blízko +Charisma na zásah (10 minut)."},
	"bardic_inspiration": {"name": "Bardic Inspiration", "cost": "bonus", "res": "bardic_inspiration", "feature": "bardic_inspiration", "target": "other", "range": 60, "tip": "Spojenec dostane kostku, kterou přidá k neúspěšnému hodu."},
	"font_of_inspiration": {"name": "Slot za Inspiraci", "cost": "", "feature": "font_of_inspiration", "tip": "Utratí nejnižší slot a vrátí jednu Bardic Inspiration."},
	"patient_defense": {"name": "Patient Defense", "cost": "bonus", "res": "focus", "feature": "monks_focus", "tip": "Disengage a Dodge za 1 Focus; od 10. úrovně i dočasné HP (dvě kostky bojových umění)."},
	"step_of_the_wind": {"name": "Step of the Wind", "cost": "bonus", "res": "focus", "feature": "monks_focus", "tip": "Disengage a Dash za 1 Focus."},
	"uncanny_metabolism": {"name": "Uncanny Metabolism", "cost": "", "res": "uncanny_metabolism", "feature": "uncanny_metabolism", "tip": "V 1. kole: všechny Focus Points zpět a léčení (kostka bojových umění + úroveň)."},
	"innate_sorcery": {"name": "Innate Sorcery", "cost": "bonus", "res": "innate_sorcery", "feature": "innate_sorcery", "tip": "Minutu: DC kouzel +1 a výhoda na útoky kouzlem. Od 7. úrovně jde po vyčerpání za 2 Sorcery Points."},
	"slot_to_points": {"name": "Slot → body", "cost": "", "feature": "font_of_magic", "tip": "Utratí nejnižší slot za tolik Sorcery Points, jaký má kruh."},
	"points_to_slot": {"name": "Body → slot", "cost": "bonus", "res": "sorcery_points", "amount": 2, "feature": "font_of_magic", "tip": "Slot za Sorcery Points: 1. kruh 2, 2. kruh 3, 3. kruh 5, 4. kruh 6, 5. kruh 7."},
	"wholeness_of_body": {"name": "Wholeness of Body", "cost": "bonus", "res": "wholeness_of_body", "feature": "wholeness_of_body", "tip": "Vyléčíš si kostku bojových umění + Moudrost."},
	"tireless": {"name": "Tireless", "cost": "action", "res": "tireless", "feature": "tireless", "tip": "1d8 + Moudrost dočasných HP."},
	"wild_shape": {"name": "Wild Shape", "cost": "bonus", "res": "wild_shape", "feature": "wild_shape", "tip": "Podoba zvířete: jeho útoky, rychlost a AC, tvoje HP a dočasné HP podle úrovně."},
	"wild_shape_end": {"name": "Zpět do své podoby", "cost": "bonus", "feature": "wild_shape", "tip": "Ukončí Wild Shape."},
	"wild_resurgence": {"name": "Slot → Wild Shape", "cost": "", "feature": "wild_resurgence", "tip": "Bez použití Wild Shape: utratí nejnižší slot za jedno použití (jednou za tah)."},
	"wild_resurgence_slot": {"name": "Wild Shape → slot", "cost": "", "res": "wild_resurgence_slot", "feature": "wild_resurgence", "tip": "Jednou za dlouhý odpočinek: použití Wild Shape za slot 1. kruhu."},
	"large_form": {"name": "Large Form", "cost": "bonus", "res": "large_form", "feature": "large_form", "tip": "10 minut: rychlost +10 stop a výhoda na ověření Síly."},
}
# Zvířata pro Wild Shape: druidova úroveň → nejvyšší CR (bez létání do 8. úrovně).
const WILD_CR := {2: 0.25, 4: 0.5, 8: 1.0}
const WILD_FLY := 8
# Font of Magic: kruh → [cena v bodech, nejnižší úroveň]
const SLOT_COST := {1: [2, 2], 2: [3, 3], 3: [5, 5], 4: [6, 7], 5: [7, 9]}


static func has(t: String) -> bool:
	return DEFS.has(t)


static func available(c: Dictionary) -> Array:
	# Akce, které tvor má (pro panel akcí); proměnlivé (prodloužit Rage, návrat z podoby) jen když dávají smysl.
	var out: Array = []
	for t in DEFS:
		if not Creature.has_feature(c, str(DEFS[t]["feature"])):
			continue
		if t == "rage" and Creature.has_effect(c, "rage"):
			continue
		if t == "rage_extend" and not Creature.has_effect(c, "rage"):
			continue
		if (t == "wild_shape") == (str(c.get("shape", "")) != "") and t.begins_with("wild_shape"):
			continue
		if t == "lay_on_hands_cure" and int(c.get("resources", {}).get("lay_on_hands", {}).get("current", 0)) < 5:
			continue
		out.append(t)
	return out


static func wild_forms(db, level: int) -> Array:
	var cr := 0.0
	for l in WILD_CR:
		if level >= int(l):
			cr = maxf(cr, float(WILD_CR[l]))
	var out: Array = []
	if db == null:
		return out
	for m in db.all("monsters"):
		if str(m.get("type", "")).begins_with("beast") and Ability.cr_value(m.get("cr", "0")) <= cr and (level >= WILD_FLY or not m.get("speed", {}).has("fly")):
			out.append(m)
	return out


static func slot_options(c: Dictionary) -> Array:
	# Kruhy, na které jde teď směnit Sorcery Points: volné místo ve slotech, dost bodů a úroveň.
	var out: Array = []
	var pts := int(c.get("resources", {}).get("sorcery_points", {}).get("current", 0))
	for k in SLOT_COST:
		var s: Dictionary = c.get("slots", {}).get(str(k), {})
		if not s.is_empty() and int(s.get("current", 0)) < int(s.get("max", 0)) and pts >= int(SLOT_COST[k][0]) and int(c.get("level", 1)) >= int(SLOT_COST[k][1]):
			out.append(k)
	return out


static func incarnate(c: Dictionary) -> bool:
	# Sorcery Incarnate: Innate Sorcery za 2 body, když už nemá použití.
	return Creature.has_feature(c, "sorcery_incarnate") and int(c.get("resources", {}).get("innate_sorcery", {}).get("current", 0)) <= 0 \
		and int(c.get("resources", {}).get("sorcery_points", {}).get("current", 0)) >= 2


static func validate(eng, state: CombatState, actor: Dictionary, action: Dictionary) -> String:
	var t: String = action.get("type", "")
	var d: Dictionary = DEFS[t]
	var turn: Dictionary = actor.get("turn", {})
	if not Creature.has_feature(actor, str(d["feature"])):
		return "Tuhle schopnost nemáš."
	if str(d["cost"]) == "bonus" and int(turn.get("bonus", 0)) <= 0:
		return "Nemáš bonusovou akci."
	if str(d["cost"]) == "action" and int(turn.get("action", 0)) <= 0:
		return "Nemáš akci."
	var res := str(d.get("res", ""))
	if res != "" and not (t == "innate_sorcery" and incarnate(actor)) and int(actor.get("resources", {}).get(res, {}).get("current", 0)) < int(d.get("amount", 1)):
		return "%s: nemáš dost použití." % str(d["name"])
	match t:
		"rage":
			if Creature.has_effect(actor, "rage"):
				return "Rage už trvá."
			if bool(actor.get("heavy_armor", false)):
				return "Rage nejde v těžké zbroji."
		"rage_extend":
			if not Creature.has_effect(actor, "rage"):
				return "Nejsi v Rage."
		"reckless":
			if eng.flag(state, actor["id"], "attacked"):
				return "Reckless Attack se volí před prvním útokem v tahu."
			if Creature.has_effect(actor, "reckless"):
				return "Už útočíš bezhlavě."
		"font_of_inspiration", "slot_to_points", "wild_resurgence":
			if Creature.spell_slots_available(actor, 1).is_empty():
				return "Nemáš volný slot."
			var key: String = {"font_of_inspiration": "bardic_inspiration", "slot_to_points": "sorcery_points", "wild_resurgence": "wild_shape"}[t]
			var r: Dictionary = actor.get("resources", {}).get(key, {})
			if int(r.get("current", 0)) >= int(r.get("max", 0)):
				return "Zdroj máš plný."
			if t == "wild_resurgence" and (int(r.get("current", 0)) > 0 or eng.flag(state, actor["id"], "resurgence_used")):
				return "Jen bez použití Wild Shape, jednou za tah."
		"wild_resurgence_slot", "points_to_slot":
			if t == "wild_resurgence_slot" and int(actor.get("resources", {}).get("wild_shape", {}).get("current", 0)) <= 0:
				return "Nemáš použití Wild Shape."
			if t == "points_to_slot":
				var can := slot_options(actor)
				if can.is_empty() or (int(action.get("slot_level", can[0])) not in can):
					return "Na slot nemáš body nebo volné místo."
				return ""
			var s1: Dictionary = actor.get("slots", {}).get("1", {})
			if s1.is_empty() or int(s1.get("current", 0)) >= int(s1.get("max", 0)):
				return "Sloty 1. kruhu máš plné."
		"uncanny_metabolism":
			if int(state.data.get("round", 1)) > 1:
				return "Jen v prvním kole souboje."
		"innate_sorcery":
			if Creature.has_effect(actor, "innate_sorcery"):
				return "Už běží."
		"wild_shape":
			if str(actor.get("shape", "")) != "":
				return "Už jsi ve zvířecí podobě."
			if actor.has("mount"):
				return "Nejdřív sesedni."
			if bool(action.get("_cost_only", false)):
				return ""
			var form := str(action.get("form", ""))
			if not wild_forms(eng.content, int(actor.get("level", 1))).any(func(m): return str(m["id"]) == form):
				return "Vyber podobu zvířete."
			var fn := Creature.size_cells({"size": str(eng.content.monster_to_creature(form, "form").get("size", "medium"))})
			if fn > Creature.size_cells(actor) and state.nearest_free(actor, fn, 0).x < 0:
				return "Na tuhle podobu tu není dost místa."
	if str(d.get("target", "")) != "" and not bool(action.get("_cost_only", false)):
		var tg := state.creature(str(action.get("target_id", "")))
		if tg.is_empty() or Creature.is_dead(tg):
			return "Vyber cíl."
		if Creature.is_hostile(actor, tg):
			return "Cíl musí být spojenec."
		if str(d["target"]) == "other" and tg["id"] == actor["id"]:
			return "Cíl musí být někdo jiný."
		if tg["id"] != actor["id"] and state.gap_ft(actor, tg) > int(d.get("range", 5)):
			return "%s je moc daleko (%d stop)." % [tg.get("name", ""), int(d.get("range", 5))]
		if t == "lay_on_hands" and int(tg.get("hp", 0)) >= int(tg.get("hp_max", 1)):
			return "%s nic nechybí." % tg.get("name", "")
		if t == "lay_on_hands_cure" and not Conditions.has(tg, "poisoned"):
			return "%s není Poisoned." % tg.get("name", "")
		if t == "bardic_inspiration" and Creature.has_effect(tg, "bardic_inspiration"):
			return "%s už inspiraci má." % tg.get("name", "")
	return ""


static func begin(eng, state: CombatState, ctx: ResolutionContext) -> void:
	ctx.push_back([{"op": "class.do", "cid": ctx.actor_id, "action": ctx.action}])


static func exec(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	var c := state.creature(step["cid"])
	var a: Dictionary = step["action"]
	var t: String = a.get("type", "")
	var d: Dictionary = DEFS[t]
	var cid: String = c["id"]
	if str(d["cost"]) != "":
		eng.spend(state, ctx, cid, str(d["cost"]))
	var res := str(d.get("res", ""))
	if t == "innate_sorcery" and incarnate(c):
		eng.spend(state, ctx, cid, "res:sorcery_points", 2)
	elif res != "" and not ["lay_on_hands", "points_to_slot"].has(t):
		eng.spend(state, ctx, cid, "res:" + res, int(d.get("amount", 1)))
	eng.emit(state, ctx, EventTypes.ACTION_TAKEN, {"creature_id": cid, "action": t, "name": str(d["name"]), "as_bonus": str(d["cost"]) == "bonus",
		"skill": "", "target_id": a.get("target_id", ""), "trigger": "", "mode": ""})
	var long := {"type": "long"}
	match t:
		"rage":
			eng.end_concentration(state, ctx, cid, "rage")
			eng.add_effect(state, ctx, cid, "rage", {"name": "Rage", "source_id": cid, "started": state.turn_id(), "ends": long})
			if Creature.has_feature(c, "mindless_rage"):
				for cond in ["charmed", "frightened"]:
					eng.remove_condition(state, ctx, cid, cond, "mindless_rage")
			if Creature.has_feature(c, "instinctive_pounce"):
				eng.restore(state, ctx, cid, "move_left", int(c["turn"].get("move_left", 0)) + int(Creature.current_speed(c) / 2))
		"rage_extend":
			eng.set_flag(state, ctx, cid, "rage_keep")
		"reckless":
			eng.add_effect(state, ctx, cid, "reckless", {"name": "Reckless", "source_id": cid, "ends": eng.ends_start_next(state, cid)})
		"lay_on_hands":
			var tg := state.creature(str(a["target_id"]))
			var pool := int(c["resources"]["lay_on_hands"]["current"])
			var want := int(tg.get("hp_max", 1)) - int(tg.get("hp", 0))
			if int(a.get("amount", 0)) > 0:
				want = mini(want, int(a["amount"]))
			var amt := mini(pool, want)
			eng.spend(state, ctx, cid, "res:lay_on_hands", amt)
			ctx.push_front([{"op": "heal.apply", "target": tg["id"], "amount": amt, "source": cid, "reason": "Lay On Hands"}])
		"lay_on_hands_cure":
			eng.remove_condition(state, ctx, str(a["target_id"]), "poisoned", "lay_on_hands")
		"sacred_weapon":
			for k in ["sacred_weapon", "light"]:
				for e in Creature.effects_of(c, k):
					if str(e.get("source_id", "")) == cid and str(e.get("spell_id", "")) == "":
						eng.remove_effect(state, ctx, cid, int(e["eid"]), "again")
			eng.add_effect(state, ctx, cid, "sacred_weapon", {"name": "Sacred Weapon", "value": maxi(1, Creature.amod(c, "cha")), "source_id": cid, "ends": long})
			eng.add_effect(state, ctx, cid, "light", {"name": "", "bright": 20, "dim": 40, "source_id": cid, "ends": long})
		"bardic_inspiration":
			eng.add_effect(state, ctx, str(a["target_id"]), "bardic_inspiration", {"name": "Inspirace d%d" % int(c.get("bardic_die", 6)),
				"value": int(c.get("bardic_die", 6)), "source_id": cid, "ends": long})
		"font_of_inspiration", "slot_to_points", "wild_resurgence":
			var slot := int(Creature.spell_slots_available(c, 1)[0])
			eng.spend(state, ctx, cid, "slot:%d" % slot)
			var key: String = {"font_of_inspiration": "bardic_inspiration", "slot_to_points": "sorcery_points", "wild_resurgence": "wild_shape"}[t]
			var r: Dictionary = c["resources"][key]
			eng.restore(state, ctx, cid, "res:" + key, mini(int(r["max"]), int(r["current"]) + (slot if t == "slot_to_points" else 1)))
			if t == "wild_resurgence":
				eng.set_flag(state, ctx, cid, "resurgence_used")
		"wild_resurgence_slot":
			eng.spend(state, ctx, cid, "res:wild_shape")
			eng.restore(state, ctx, cid, "slot:1", int(c["slots"]["1"]["current"]) + 1)
		"points_to_slot":
			var into := int(a.get("slot_level", slot_options(c)[0]))
			eng.spend(state, ctx, cid, "res:sorcery_points", int(SLOT_COST[into][0]))
			eng.restore(state, ctx, cid, "slot:%d" % into, int(c["slots"][str(into)]["current"]) + 1)
		"wholeness_of_body":
			ctx.push_front([{"op": "std.heal_roll", "cid": cid, "dice": str(c.get("martial_die", "1d8")), "bonus": Creature.amod(c, "wis"), "label": "Wholeness of Body"}])
		"tireless":
			ctx.push_front([{"op": "magic.dice", "kind": "temp_hp", "cid": cid, "target": cid, "spell_id": "", "dice": "1d8", "bonus": Creature.amod(c, "wis"), "label": "Tireless"}])
		"patient_defense":
			eng.add_effect(state, ctx, cid, "disengage", {"name": "Disengage", "source_id": cid, "ends": eng.ends_end_this(state, cid)})
			eng.add_effect(state, ctx, cid, "dodge", {"name": "Dodge", "source_id": cid, "ends": eng.ends_start_next(state, cid)})
			if Creature.has_feature(c, "heightened_focus"):
				ctx.push_front([{"op": "magic.dice", "kind": "temp_hp", "cid": cid, "target": cid, "spell_id": "", "dice": "2" + str(c.get("martial_die", "1d8")).trim_prefix("1"),
					"bonus": 0, "label": "Heightened Focus"}])
		"step_of_the_wind":
			eng.add_effect(state, ctx, cid, "disengage", {"name": "Disengage", "source_id": cid, "ends": eng.ends_end_this(state, cid)})
			eng.restore(state, ctx, cid, "move_left", int(c["turn"].get("move_left", 0)) + Creature.current_speed(c))
		"uncanny_metabolism":
			eng.restore(state, ctx, cid, "res:focus", int(c["resources"].get("focus", {}).get("max", 0)))
			ctx.push_front([{"op": "std.heal_roll", "cid": cid, "dice": str(c.get("martial_die", "1d6")), "bonus": int(c.get("level", 1)), "label": "Uncanny Metabolism"}])
		"innate_sorcery":
			eng.add_effect(state, ctx, cid, "innate_sorcery", {"name": "Innate Sorcery", "source_id": cid, "ends": long})
		"large_form":
			eng.add_effect(state, ctx, cid, "large_form", {"name": "Large Form", "source_id": cid, "ends": long})
			eng.add_effect(state, ctx, cid, "speed_bonus", {"name": "Large Form", "value": 10, "source_id": cid, "ends": long})
		"wild_shape":
			_shape(eng, state, ctx, c, str(a["form"]))
		"wild_shape_end":
			eng.emit(state, ctx, EventTypes.SHAPE_CHANGED, {"creature_id": cid, "form": "", "name": "", "fields": {}})
	return CONT


static func _shape(eng, state: CombatState, ctx: ResolutionContext, c: Dictionary, form: String) -> void:
	# Wild Shape 2024: zvířecí statblok, ale vlastní HP, Int/Wis/Cha, zdatnost a schopnosti; k tomu dočasné HP = úroveň druida.
	var b: Dictionary = eng.content.monster_to_creature(form, "form")
	var ab: Dictionary = c.get("abilities", {}).duplicate()
	var saves: Dictionary = c.get("save_bonus", {}).duplicate()
	for k in ["str", "dex", "con"]:
		saves[k] = maxi(int(b["save_bonus"][k]), int(b["save_bonus"][k]) + int(saves.get(k, 0)) - Creature.amod(c, k))
		ab[k] = b["abilities"][k]
	var skills: Dictionary = c.get("skill_bonus", {}).duplicate()
	for s in b["skill_bonus"]:
		skills[s] = maxi(int(b["skill_bonus"][s]), int(skills.get(s, 0)))
	var feats: Array = c.get("features", []).duplicate()
	for f in b["features"]:
		if not feats.has(f):
			feats.append(f)
	eng.emit(state, ctx, EventTypes.SHAPE_CHANGED, {"creature_id": c["id"], "form": form, "name": str(b["name"]), "fields": {
		"abilities": ab, "save_bonus": saves, "skill_bonus": skills, "attacks": b["attacks"], "ac": b["ac"], "ac_mage_armor": 0, "speed": b["speed"],
		"size": b["size"], "features": feats, "portrait": b["portrait"], "attacks_per_action": maxi(int(b.get("attacks_per_action", 1)), 1),
		"multiattack": b.get("multiattack", {}), "spells": []}})
	MoveAction.settle_space(eng, state, ctx, str(c["id"]))
	var lvl := int(c.get("level", 1))
	if lvl > int(c.get("temp_hp", 0)):
		eng.emit(state, ctx, EventTypes.TEMP_HP_SET, {"target_id": c["id"], "temp": lvl, "before": int(c.get("temp_hp", 0))})
