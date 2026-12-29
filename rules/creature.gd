# creature.gd – runtime model tvora (postava i monstrum). Tvor je čistý Dictionary (snadno se ukládá
# a posílá po síti); tahle třída obsahuje statické pomocné funkce nad ním.
#
# Hlavní pole tvora (viz také CharacterBuilder.to_creature a Creature.from_monster):
#   id, name, kind ("pc"|"monster"|"npc"), side ("party"|"enemy"|"neutral"), controller (user_id|"dm"),
#   char_id, monster_id, pos [x,y], size, hp, hp_max, temp_hp, ac, ac_mage_armor, abilities{}, pb, level,
#   save_bonus{}, skill_bonus{}, skill_prof[], initiative_bonus, speed, attacks[], spellcasting{}, spells[],
#   free_casts{}, slots{"1":{max,current}}, resources{}, features[], resist[], vuln[], immune[], cond_immune[],
#   conditions[], effects[], concentration{}, death{s,f,stable,dead}, turn{}, turns_taken, flags{},
#   hidden, stealth, masteries[], inspiration, xp, cr, attacks_per_action, multiattack{count, attacks{id: max}},
#   recharge{zdroj: nejnižší hod d6}, parry, regeneration{amount, stopped_by[]}, species
class_name Creature
extends RefCounted


static func blank(id: String, cname: String) -> Dictionary:
	return {
		"id": id, "name": cname, "kind": "monster", "side": "enemy", "controller": "dm",
		"char_id": "", "monster_id": "", "pos": [0, 0], "size": "medium",
		"hp": 1, "hp_max": 1, "temp_hp": 0, "ac": 10, "ac_mage_armor": 0,
		"abilities": {"str": 10, "dex": 10, "con": 10, "int": 10, "wis": 10, "cha": 10},
		"pb": 2, "level": 1, "save_bonus": {}, "skill_bonus": {}, "skill_prof": [],
		"initiative_bonus": 0, "speed": 30, "attacks": [], "spellcasting": {}, "spells": [],
		"free_casts": {}, "slots": {}, "resources": {}, "features": [],
		"resist": [], "vuln": [], "immune": [], "cond_immune": [],
		"conditions": [], "effects": [], "concentration": {},
		"death": {"s": 0, "f": 0, "stable": false, "dead": false},
		"turn": {}, "turns_taken": 0, "flags": {}, "hidden": false, "stealth": 0,
		"masteries": [], "inspiration": false, "xp": 0, "cr": "0",
		"bonus_actions": [], "traits_text": [], "token_color": "",
	}


static func str_score(c: Dictionary) -> int:
	# Síla po vysátí (Shadow).
	var v := int(c.get("abilities", {}).get("str", 10))
	for e in effects_of(c, "str_drain"):
		v -= int(e.get("value", 0))
	return maxi(0, v)


static func str_shift(c: Dictionary) -> int:
	# O kolik je kvůli vysáté Síle horší oprava u hodnot spočítaných předem (útoky, záchrany, Athletics). Nula nebo míň.
	return Ability.mod(str_score(c)) - Ability.mod(int(c.get("abilities", {}).get("str", 10))) if has_effect(c, "str_drain") else 0


static func amod(c: Dictionary, ability: String) -> int:
	if ability == "str":
		return Ability.mod(str_score(c))
	return Ability.mod(int(c.get("abilities", {}).get(ability, 10)))


static func save_bonus(c: Dictionary, ability: String) -> int:
	var sb: Dictionary = c.get("save_bonus", {})
	if sb.has(ability):
		return int(sb[ability]) + (str_shift(c) if ability == "str" else 0)
	return amod(c, ability)


static func skill_bonus(c: Dictionary, skill: String) -> int:
	var sk: Dictionary = c.get("skill_bonus", {})
	if sk.has(skill):
		return int(sk[skill]) + (str_shift(c) if skill == "athletics" else 0)
	return amod(c, Ability.SKILLS.get(skill, "str"))


static func has_feature(c: Dictionary, f: String) -> bool:
	return c.get("features", []).has(f)


static func is_dead(c: Dictionary) -> bool:
	return bool(c.get("death", {}).get("dead", false))


static func is_down(c: Dictionary) -> bool:
	# Na 0 HP (živý v bezvědomí nebo mrtvý).
	return int(c.get("hp", 0)) <= 0


static func is_active(c: Dictionary) -> bool:
	# Stojí na nohou a může jednat (ne mrtvý, ne na 0 HP, ne vyhnaný do jiné sféry).
	return not is_dead(c) and not is_down(c) and not has_effect(c, "banished")


static func untouchable(c: Dictionary) -> String:
	# Proč na tvora nejde nijak působit ("" = jde): Banishment, Resilient Sphere.
	if has_effect(c, "banished"):
		return "%s je v jiné sféře (Banishment)." % c.get("name", "")
	if has_effect(c, "sealed"):
		return "%s je v neproniknutelné kouli (Resilient Sphere)." % c.get("name", "")
	return ""


static func is_bloodied(c: Dictionary) -> bool:
	var hp := int(c.get("hp", 0))
	return hp > 0 and hp * 2 <= int(c.get("hp_max", 1))


static func blocks_space(c: Dictionary) -> bool:
	# Mrtví tvorové neblokují pohyb (jsou to předměty). Jezdec stojí v prostoru svého oře.
	return not is_dead(c) and not c.has("mount") and not has_effect(c, "banished")


static func is_hostile(a: Dictionary, b: Dictionary) -> bool:
	var sa: String = a.get("side", "enemy")
	var sb: String = b.get("side", "enemy")
	if sa == "neutral" or sb == "neutral":
		return false
	return sa != sb


static func is_ally(a: Dictionary, b: Dictionary) -> bool:
	return a.get("id") != b.get("id") and a.get("side", "") == b.get("side", "") and a.get("side", "") != "neutral"


static func pos(c: Dictionary) -> Vector2i:
	var p: Array = c.get("pos", [0, 0])
	return Vector2i(int(p[0]), int(p[1]))


static func size_cells(c: Dictionary) -> int:
	if c.has("ride_n"):
		return int(c["ride_n"])      # jezdec je „všude“ v prostoru oře (dosah, oblasti)
	return Ability.size_cells(str(c.get("size", "medium")))


static func footprint(c: Dictionary, at: Vector2i = Vector2i(-99999, -99999)) -> Array:
	var p := pos(c) if at.x == -99999 else at
	var n := size_cells(c)
	var out: Array = []
	for dy in n:
		for dx in n:
			out.append(Vector2i(p.x + dx, p.y + dy))
	return out


static func effects_of(c: Dictionary, kind: String) -> Array:
	var out: Array = []
	for e in c.get("effects", []):
		if e.get("kind", "") == kind:
			out.append(e)
	return out


static func has_effect(c: Dictionary, kind: String) -> bool:
	return effects_of(c, kind).size() > 0


static func current_ac(c: Dictionary) -> int:
	# AC = základ (zbroj/štít/Defense spočítané při tvorbě) + dočasné bonusy (Shield, Shield of Faith).
	var ac := int(c.get("ac", 10))
	if has_effect(c, "mage_armor") and int(c.get("ac_mage_armor", 0)) > 0:
		ac = maxi(ac, int(c["ac_mage_armor"]))
	for e in effects_of(c, "ac_bonus"):
		ac += int(e.get("value", 0))
	for e in effects_of(c, "ac_min"):
		ac = maxi(ac, int(e.get("value", 0)))
	if has_effect(c, "slow"):
		ac -= 2
	if has_effect(c, "warding_bond"):
		ac += 1
	return ac


static func base_speed(c: Dictionary) -> int:
	return int(c.get("speed", 30))


static func current_speed(c: Dictionary) -> int:
	if Conditions.speed_zero(c) or has_effect(c, "speed_zero"):
		return 0
	var base := base_speed(c)
	for e in effects_of(c, "fly_speed"):
		base = maxi(base, int(e.get("value", 60)))
	var sp := base - 5 * Conditions.exhaustion_level(c)
	# Snížení rychlosti: efekty stejného jména se neskládají (max), různé se sčítají.
	var by_name := {}
	var free := has_effect(c, "free_move")      # Freedom of Movement: magie rychlost nesníží
	for e in ([] if free else effects_of(c, "speed_penalty")):
		var n: String = e.get("name", "x")
		by_name[n] = maxi(int(by_name.get(n, 0)), int(e.get("value", 0)))
	for n in by_name:
		sp -= int(by_name[n])
	var plus := {}
	for e in effects_of(c, "speed_bonus"):
		var n2: String = e.get("name", "x")
		plus[n2] = maxi(int(plus.get(n2, 0)), int(e.get("value", 0)))
	for n in plus:
		sp += int(plus[n])
	if has_effect(c, "haste"):
		sp *= 2
	if not free and (has_effect(c, "slow") or has_effect(c, "speed_half")):
		sp = int(sp / 2)
	return maxi(0, sp)


static func reach_ft(c: Dictionary) -> int:
	var r := 5
	for a in c.get("attacks", []):
		if a.get("kind", "") == "melee":
			r = maxi(r, int(a.get("reach", 5)))
	return r


static func melee_attacks(c: Dictionary) -> Array:
	var out: Array = []
	for a in c.get("attacks", []):
		# Útok čekající na obnovu (Gore) se nenabízí.
		if a.get("kind", "") == "melee" and (not a.has("uses_res") or int(c.get("resources", {}).get(str(a["uses_res"]), {}).get("current", 0)) > 0):
			out.append(a)
	return out


static func find_attack(c: Dictionary, attack_id: String) -> Dictionary:
	for a in c.get("attacks", []):
		if a.get("id", "") == attack_id:
			return a
	return {}


static func unarmed_attack(c: Dictionary) -> Dictionary:
	# Unarmed Strike 2024: útok Str mod + PB, zranění 1 + Str mod (bludgeoning).
	# Monk (Martial Arts) má vlastní úder s kostkou bojových umění.
	if not c.get("unarmed", {}).is_empty():
		return c["unarmed"]
	var m := amod(c, "str")
	return {"id": "unarmed", "name": "Unarmed Strike", "kind": "melee", "reach": 5,
		"to_hit": m + int(c.get("pb", 2)), "ability": "str", "ability_mod": m,
		"damage": [{"dice": "", "bonus": 1 + m, "type": "bludgeoning"}], "properties": [], "mastery": "",
		"weapon_id": "", "source": "unarmed"}


static func darkvision(c: Dictionary) -> int:
	# Dosah vidění ve tmě ve stopách: vrozený, nebo z kouzla Darkvision.
	var dv := int(c.get("darkvision", 0))
	for e in effects_of(c, "darkvision"):
		dv = maxi(dv, int(e.get("value", 0)))
	return dv


static func turn_value(c: Dictionary, key: String, default_value = 0):
	return c.get("turn", {}).get(key, default_value)


static func has_reaction(c: Dictionary) -> bool:
	return int(c.get("turn", {}).get("reaction", 1)) > 0 and not Conditions.is_incapacitated(c) and is_active(c) and not has_effect(c, "slow") and not has_effect(c, "confusion")


static func flag(state_turn_id: int, c: Dictionary, key: String) -> bool:
	# Příznaky "jednou za tah" (Sneak Attack, Savage Attacker, slot za tah…) – platí jen v aktuálním tahu.
	var f: Dictionary = c.get("flags", {})
	if int(f.get("turn_id", -1)) != state_turn_id:
		return false
	return bool(f.get(key, false))


static func hp_status(c: Dictionary) -> String:
	# Co hráč vidí o zdraví monstra.
	var hp := int(c.get("hp", 0))
	var mx := maxi(1, int(c.get("hp_max", 1)))
	if is_dead(c) or hp <= 0:
		return "down"
	if hp >= mx:
		return "unhurt"
	if hp * 2 > mx:
		return "hurt"
	return "bloodied"


static func spell_slots_available(c: Dictionary, min_level: int) -> Array:
	var out: Array = []
	for k in c.get("slots", {}):
		var lvl := int(k)
		if lvl >= min_level and int(c["slots"][k].get("current", 0)) > 0:
			out.append(lvl)
	out.sort()
	return out
