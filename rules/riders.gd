# riders.gd – volby „při zásahu“: Divine Smite a další smity, Stunning Strike, Cunning Strike, Open Hand Technique,
# dary Goliathů. Hráč je zapne předem u útoku (action.riders = [id…]); zaplatí se a projeví až při zásahu.
class_name Riders
extends RefCounted

const SMITES := ["divine_smite", "searing_smite", "shining_smite", "ensnaring_strike"]
const NAMES := {
	"divine_smite": "Divine Smite", "searing_smite": "Searing Smite", "shining_smite": "Shining Smite",
	"ensnaring_strike": "Ensnaring Strike", "stunning_strike": "Stunning Strike", "cunning_trip": "Cunning Strike: Trip",
	"cunning_poison": "Cunning Strike: Poison", "cunning_withdraw": "Cunning Strike: Withdraw",
	"open_hand_topple": "Open Hand: Topple", "open_hand_push": "Open Hand: Push", "open_hand_addle": "Open Hand: Addle",
	"cunning_stealth": "Cunning Strike: Stealth Attack", "brutal_forceful": "Brutal Strike: Forceful Blow", "brutal_hamstring": "Brutal Strike: Hamstring Blow",
	"tactical_push": "Tactical Master: Push", "tactical_sap": "Tactical Master: Sap", "tactical_slow": "Tactical Master: Slow",
	"eldritch_smite": "Eldritch Smite", "fires_burn": "Fire's Burn", "frosts_chill": "Frost's Chill", "hills_tumble": "Hill's Tumble",
}
const DESC := {
	"divine_smite": "+2d8 zářivě (+1d8 za kruh slotu, +1d8 proti nemrtvým a běsům). Slot a bonusová akce.",
	"searing_smite": "+1d6 ohněm a hoření (1d6 na začátku tahu, záchrana CON). Slot a bonusová akce.",
	"shining_smite": "+2d6 zářivě, útoky proti cíli mají výhodu. Slot 2. kruhu a bonusová akce, koncentrace.",
	"ensnaring_strike": "Záchrana STR, jinak Restrained a 1d6 na začátku tahu. Slot a bonusová akce, koncentrace.",
	"stunning_strike": "1 Focus: záchrana CON, jinak Stunned do začátku tvého dalšího tahu. Jednou za tah.",
	"cunning_trip": "Za 1d6 Sneak Attacku: záchrana DEX, jinak Prone (Large a menší).",
	"cunning_poison": "Za 1d6 Sneak Attacku: záchrana CON, jinak Poisoned (na konci tahu záchrana znovu).",
	"cunning_withdraw": "Za 1d6 Sneak Attacku: pohyb o polovinu rychlosti bez příležitostných útoků.",
	"cunning_stealth": "Za 1d6 Sneak Attacku: útok ze skrytí tě neodhalí, když tah skončíš aspoň za ¾ krytím.",
	"brutal_forceful": "S Reckless Attack: vzdáš se výhody, zásah +1d10, cíl odletí o 15 stop a ty se pohneš o polovinu rychlosti. Jednou za tah.",
	"brutal_hamstring": "S Reckless Attack: vzdáš se výhody, zásah +1d10 a rychlost cíle −15 stop. Jednou za tah.",
	"tactical_push": "Místo mistrovství zbraně: cíl (Large a menší) odletí o 10 stop.",
	"tactical_sap": "Místo mistrovství zbraně: cíl má nevýhodu na příští útok.",
	"tactical_slow": "Místo mistrovství zbraně: rychlost cíle −10 stop.",
	"open_hand_topple": "Flurry of Blows: záchrana DEX, jinak Prone.",
	"open_hand_push": "Flurry of Blows: záchrana STR, jinak odstrčení o 15 stop.",
	"open_hand_addle": "Flurry of Blows: cíl nemůže dělat příležitostné útoky.",
	"eldritch_smite": "Pact zbraň: slot za +1d8 silou a +1d8 za jeho kruh, cíl (Huge a menší) padá. Jednou za tah.",
	"fires_burn": "+1d10 ohněm. Zdroj: Giant Ancestry.", "frosts_chill": "+1d6 chladem a rychlost −10 stop. Zdroj: Giant Ancestry.",
	"hills_tumble": "Cíl (Large a menší) padá: Prone. Zdroj: Giant Ancestry.",
}


static func known(c: Dictionary) -> Array:
	# Volby, které tvor má (bez ohledu na to, zda je teď může zaplatit).
	var out: Array = []
	for s in SMITES:
		if c.get("spells", []).has(s):
			out.append(s)
	for f in [["stunning_strike", ["stunning_strike"]], ["cunning_strike", ["cunning_trip", "cunning_poison", "cunning_withdraw"]], ["supreme_sneak", ["cunning_stealth"]],
			["brutal_strike", ["brutal_forceful", "brutal_hamstring"]], ["tactical_master", ["tactical_push", "tactical_sap", "tactical_slow"]],
			["open_hand_technique", ["open_hand_topple", "open_hand_push", "open_hand_addle"]],
			["eldritch_smite", ["eldritch_smite"]], ["fires_burn", ["fires_burn"]], ["frosts_chill", ["frosts_chill"]], ["hills_tumble", ["hills_tumble"]]]:
		if Creature.has_feature(c, f[0]):
			out.append_array(f[1])
	return out


static func block(eng, state: CombatState, c: Dictionary, id: String) -> String:
	# Proč volbu teď nejde zaplatit ("" = jde).
	if not known(c).has(id):
		return "Tuhle schopnost nemáš."
	var turn: Dictionary = c.get("turn", {})
	if SMITES.has(id):
		if int(turn.get("bonus", 0)) <= 0:
			return "Nemáš bonusovou akci."
		if Creature.has_effect(c, "rage"):
			return "V Rage nelze sesílat."
		if int(c.get("free_casts", {}).get(id, {}).get("current", 0)) > 0:
			return ""
		if eng.flag(state, c["id"], "slot_spent"):
			return "V jednom tahu lze utratit jen jeden slot kouzla."
		if Creature.spell_slots_available(c, _level(eng, id)).is_empty():
			return "Nemáš volný slot."
	elif id.begins_with("brutal_"):
		if not Creature.has_effect(c, "reckless"):
			return "Nejdřív Reckless Attack."
		if eng.flag(state, c["id"], "brutal_used"):
			return "Brutal Strike jen jednou za tah."
	elif id == "eldritch_smite":
		if eng.flag(state, c["id"], "esmite_used"):
			return "Eldritch Smite jen jednou za tah."
		if Creature.spell_slots_available(c, 1).is_empty():
			return "Nemáš volný slot."
	elif id == "stunning_strike":
		if eng.flag(state, c["id"], "stun_used"):
			return "Stunning Strike jen jednou za tah."
		if int(c.get("resources", {}).get("focus", {}).get("current", 0)) <= 0:
			return "Nemáš Focus Point."
	elif ["fires_burn", "frosts_chill", "hills_tumble"].has(id):
		if int(c.get("resources", {}).get("giant_ancestry", {}).get("current", 0)) <= 0:
			return "Giant Ancestry je vyčerpaná."
	return ""


static func _level(eng, id: String) -> int:
	return maxi(1, int(MagicAction.spell_def(eng, id).get("level", 1)))


static func fits(id: String, atk: Dictionary, t: Dictionary, mode: String, sneak: bool) -> bool:
	# Platí volba pro tenhle útok a cíl?
	var weapon := ["weapon", "unarmed"].has(str(atk.get("source", "weapon")))
	var melee := str(atk.get("kind", "melee")) == "melee"
	var large := Ability.size_index(str(t.get("size", "medium"))) <= Ability.size_index("large")
	match id:
		"divine_smite", "searing_smite", "shining_smite":
			return weapon and melee
		"ensnaring_strike":
			return str(atk.get("source", "")) == "weapon"
		"eldritch_smite":
			return bool(atk.get("pact", false))
		"stunning_strike":
			return bool(atk.get("monk", false))
		"cunning_trip":
			return sneak and large
		"cunning_poison", "cunning_withdraw", "cunning_stealth":
			return sneak
		"brutal_forceful", "brutal_hamstring":
			return str(atk.get("ability", "")) == "str" and weapon
		"tactical_push", "tactical_sap", "tactical_slow":
			return str(atk.get("mastery", "")) != ""
		"open_hand_topple", "open_hand_push", "open_hand_addle":
			return mode == "flurry"
		"hills_tumble":
			return large
	return true


static func pay(eng, state: CombatState, ctx: ResolutionContext, c: Dictionary, id: String) -> int:
	# Zaplatí volbu; vrátí kruh slotu (smity), jinak 0.
	var cid: String = c["id"]
	if SMITES.has(id):
		eng.spend(state, ctx, cid, "bonus")
		var lvl := _level(eng, id)
		if int(c.get("free_casts", {}).get(id, {}).get("current", 0)) > 0:
			eng.spend(state, ctx, cid, "free:" + id)
		else:
			lvl = int(Creature.spell_slots_available(c, lvl)[0])
			eng.spend(state, ctx, cid, "slot:%d" % lvl)
			eng.set_flag(state, ctx, cid, "slot_spent")
		eng.emit(state, ctx, EventTypes.SPELL_CAST, {"caster_id": cid, "spell_id": id, "name": NAMES[id], "targets": [], "slot_level": lvl,
			"level": _level(eng, id), "rider": true})
		if bool(MagicAction.spell_def(eng, id).get("concentration", false)):
			eng.end_concentration(state, ctx, cid, "new_spell")
			eng.emit(state, ctx, EventTypes.CONCENTRATION_STARTED, {"creature_id": cid, "spell_id": id, "name": NAMES[id]})
		return lvl
	if id == "eldritch_smite":
		var es := int(Creature.spell_slots_available(c, 1)[0])
		eng.spend(state, ctx, cid, "slot:%d" % es)
		eng.set_flag(state, ctx, cid, "esmite_used")
		return es
	if id == "stunning_strike":
		eng.spend(state, ctx, cid, "res:focus")
		eng.set_flag(state, ctx, cid, "stun_used")
	elif id.begins_with("brutal_"):
		eng.set_flag(state, ctx, cid, "brutal_used")
	elif ["fires_burn", "frosts_chill", "hills_tumble"].has(id):
		eng.spend(state, ctx, cid, "res:giant_ancestry")
	return 0


static func damage_parts(t: Dictionary, applied: Array) -> Array:
	# Kostky zranění navíc: [{dice, bonus, type, rider}]
	var out: Array = []
	for r in applied:
		var slot := int(r.get("slot", 1))
		match str(r["id"]):
			"divine_smite":
				var n := 2 + slot - 1 + (1 if ["undead", "fiend"].has(str(t.get("creature_type", ""))) else 0)
				out.append({"dice": "%dd8" % n, "bonus": 0, "type": "radiant"})
			"searing_smite":
				out.append({"dice": "%dd6" % slot, "bonus": 0, "type": "fire"})
			"shining_smite":
				out.append({"dice": "%dd6" % slot, "bonus": 0, "type": "radiant"})
			"eldritch_smite":
				out.append({"dice": "%dd8" % (1 + slot), "bonus": 0, "type": "force"})
			"brutal_forceful", "brutal_hamstring":
				out.append({"dice": "1d10", "bonus": 0, "type": "weapon"})
			"fires_burn":
				out.append({"dice": "1d10", "bonus": 0, "type": "fire"})
			"frosts_chill":
				out.append({"dice": "1d6", "bonus": 0, "type": "cold"})
	return out


static func after_steps(eng, state: CombatState, a: Dictionary, t: Dictionary, applied: Array) -> Array:
	# Následky po zranění.
	var out: Array = []
	var aid: String = a["id"]
	var tid: String = t["id"]
	var spell_dc := int(a.get("spellcasting", {}).get("dc", 10))
	var pb := int(a.get("pb", 2))
	var conc := {"type": "concentration", "of": aid}
	for r in applied:
		var slot := int(r.get("slot", 1))
		var nm: String = NAMES[r["id"]]
		var sv := {"op": "save.roll", "cid": tid, "source": aid, "label": nm}
		match str(r["id"]):
			"searing_smite":
				out.append({"op": "effect.add", "target": tid, "kind": "start_turn_damage", "fields": {"name": nm, "source_id": aid,
					"dice": "%dd6" % slot, "damage_type": "fire", "ends": {"type": "long"}, "save": {"ability": "con", "dc": spell_dc}}})
			"shining_smite":
				out.append({"op": "effect.add", "target": tid, "kind": "attackers_adv", "fields": {"name": nm, "source_id": aid, "ends": conc}})
			"ensnaring_strike":
				out.append(sv.merged({"ability": "str", "dc": spell_dc, "magic": true, "vs_condition": "restrained",
					"adv": Ability.size_index(str(t.get("size", "medium"))) >= Ability.size_index("large"),
					"on_fail": [{"op": "cond.add", "target": tid, "condition": "restrained", "source": aid, "ends": conc, "extra": {"escape_dc": spell_dc}},
						{"op": "effect.add", "target": tid, "kind": "start_turn_damage", "fields": {"name": nm, "source_id": aid,
							"dice": "%dd6" % slot, "damage_type": "piercing", "ends": conc}}],
					"on_success": [{"op": "conc.end", "cid": aid}]}))
			"stunning_strike":
				var ends: Dictionary = eng.ends_start_next(state, aid)
				out.append(sv.merged({"ability": "con", "dc": 8 + pb + Creature.amod(a, "wis"), "vs_condition": "stunned",
					"on_fail": [{"op": "cond.add", "target": tid, "condition": "stunned", "source": aid, "ends": ends}],
					"on_success": [{"op": "effect.add", "target": tid, "kind": "speed_half", "fields": {"name": nm, "source_id": aid, "ends": ends}},
						{"op": "effect.add", "target": tid, "kind": "adv_next_attack_against", "fields": {"name": nm, "source_id": aid, "ends": ends}}]}))
			"cunning_trip":
				out.append(sv.merged({"ability": "dex", "dc": 8 + pb + Creature.amod(a, "dex"),
					"on_fail": [{"op": "cond.add", "target": tid, "condition": "prone", "source": aid}]}))
			"cunning_poison":
				var dc := 8 + pb + Creature.amod(a, "dex")
				out.append(sv.merged({"ability": "con", "dc": dc, "vs_condition": "poisoned",
					"on_fail": [{"op": "cond.add", "target": tid, "condition": "poisoned", "source": aid, "ends": {"type": "long"},
						"extra": {"repeat_save": {"ability": "con", "dc": dc, "label": nm}}}]}))
			"cunning_withdraw":
				out.append({"op": "std.withdraw", "cid": aid, "label": nm})
			"brutal_forceful":
				out.append({"op": "move.forced", "cid": tid, "from": aid, "cells": 3, "reason": "push"})
				out.append({"op": "std.withdraw", "cid": aid, "label": nm})
			"brutal_hamstring":
				out.append({"op": "effect.add", "target": tid, "kind": "speed_penalty", "fields": {"name": "Hamstring Blow", "value": 15,
					"source_id": aid, "ends": eng.ends_start_next(state, aid)}})
			"open_hand_topple":
				out.append(sv.merged({"ability": "dex", "dc": 8 + pb + Creature.amod(a, "wis"),
					"on_fail": [{"op": "cond.add", "target": tid, "condition": "prone", "source": aid}]}))
			"open_hand_push":
				out.append(sv.merged({"ability": "str", "dc": 8 + pb + Creature.amod(a, "wis"),
					"on_fail": [{"op": "move.forced", "cid": tid, "from": aid, "cells": 3, "reason": "push"}]}))
			"open_hand_addle":
				out.append({"op": "effect.add", "target": tid, "kind": "no_opportunity_attacks", "fields": {"name": nm, "source_id": aid,
					"ends": eng.ends_start_next(state, tid)}})
			"frosts_chill":
				out.append({"op": "effect.add", "target": tid, "kind": "speed_penalty", "fields": {"name": "frosts_chill", "value": 10,
					"source_id": aid, "ends": eng.ends_start_next(state, aid)}})
			"eldritch_smite":
				if Ability.size_index(str(t.get("size", "medium"))) <= Ability.size_index("huge"):
					out.append({"op": "cond.add", "target": tid, "condition": "prone", "source": aid})
			"hills_tumble":
				out.append({"op": "cond.add", "target": tid, "condition": "prone", "source": aid})
	return out
