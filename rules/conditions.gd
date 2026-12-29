# conditions.gd – 15 stavů pravidel 2024 a dotazy na jejich dopady (statické funkce nad slovníkem tvora).
class_name Conditions
extends RefCounted

const ALL := ["blinded", "charmed", "deafened", "exhaustion", "frightened", "grappled", "incapacitated",
	"invisible", "paralyzed", "petrified", "poisoned", "prone", "restrained", "stunned", "unconscious"]

# Český popisek + krátká značka pro token.
const INFO := {
	"blinded": {"name": "Blinded", "cs": "oslepený", "icon": "Bl"},
	"charmed": {"name": "Charmed", "cs": "okouzlený", "icon": "Ch"},
	"deafened": {"name": "Deafened", "cs": "ohlušený", "icon": "De"},
	"exhaustion": {"name": "Exhaustion", "cs": "vyčerpání", "icon": "Ex"},
	"frightened": {"name": "Frightened", "cs": "vystrašený", "icon": "Fr"},
	"grappled": {"name": "Grappled", "cs": "chycený", "icon": "Gr"},
	"incapacitated": {"name": "Incapacitated", "cs": "neschopný", "icon": "In"},
	"invisible": {"name": "Invisible", "cs": "neviditelný", "icon": "Iv"},
	"paralyzed": {"name": "Paralyzed", "cs": "paralyzovaný", "icon": "Pa"},
	"petrified": {"name": "Petrified", "cs": "zkamenělý", "icon": "Pe"},
	"poisoned": {"name": "Poisoned", "cs": "otrávený", "icon": "Po"},
	"prone": {"name": "Prone", "cs": "sražený", "icon": "Pr"},
	"restrained": {"name": "Restrained", "cs": "spoutaný", "icon": "Re"},
	"stunned": {"name": "Stunned", "cs": "omráčený", "icon": "St"},
	"unconscious": {"name": "Unconscious", "cs": "v bezvědomí", "icon": "Un"},
}

# Stavy, které v sobě zahrnují Incapacitated.
const INCAPACITATING := ["incapacitated", "paralyzed", "petrified", "stunned", "unconscious"]
const SPEED_ZERO := ["grappled", "paralyzed", "petrified", "restrained", "unconscious"]
const AUTO_FAIL_STR_DEX := ["paralyzed", "petrified", "stunned", "unconscious"]
const ATTACKS_AGAINST_ADV := ["blinded", "paralyzed", "petrified", "restrained", "stunned", "unconscious"]
const AUTO_CRIT_WITHIN_5 := ["paralyzed", "unconscious"]


static func has(c: Dictionary, cond: String) -> bool:
	for e in c.get("conditions", []):
		if e.get("id", "") == cond:
			return true
	return false


static func get_entry(c: Dictionary, cond: String) -> Dictionary:
	for e in c.get("conditions", []):
		if e.get("id", "") == cond:
			return e
	return {}


static func has_any(c: Dictionary, conds: Array) -> bool:
	for e in c.get("conditions", []):
		if conds.has(e.get("id", "")):
			return true
	return false


static func is_incapacitated(c: Dictionary) -> bool:
	return has_any(c, INCAPACITATING)


static func speed_zero(c: Dictionary) -> bool:
	return has_any(c, SPEED_ZERO)


static func auto_fail_save(c: Dictionary, ability: String) -> bool:
	return (ability == "str" or ability == "dex") and has_any(c, AUTO_FAIL_STR_DEX)


static func exhaustion_level(c: Dictionary) -> int:
	var e := get_entry(c, "exhaustion")
	if e.is_empty():
		return 0
	return int(e.get("level", 1))


static func d20_penalty(c: Dictionary) -> int:
	# Exhaustion: D20 Testy −2 × úroveň.
	return -2 * exhaustion_level(c)


static func is_immune(c: Dictionary, cond: String) -> bool:
	if c.get("cond_immune", []).has(cond):
		return true
	if cond == "poisoned" and has(c, "petrified"):
		return true
	if (cond == "charmed" or cond == "frightened") and Creature.has_feature(c, "mindless_rage") and Creature.has_effect(c, "rage"):
		return true
	for e in Creature.effects_of(c, "cond_immune"):
		if str(e.get("condition", "")) == cond:
			return true
	return false


static func label(cond: String) -> String:
	return INFO.get(cond, {}).get("name", cond.capitalize())
