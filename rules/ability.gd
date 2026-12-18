# ability.gd – vlastnosti, modifikátory, proficiency bonus, dovednosti, velikosti (statické funkce).
class_name Ability
extends RefCounted

const ABILITIES := ["str", "dex", "con", "int", "wis", "cha"]

const ABILITY_NAMES := {
	"str": "Síla", "dex": "Obratnost", "con": "Odolnost",
	"int": "Inteligence", "wis": "Moudrost", "cha": "Charisma",
}

const SKILLS := {
	"acrobatics": "dex", "animal_handling": "wis", "arcana": "int", "athletics": "str",
	"deception": "cha", "history": "int", "insight": "wis", "intimidation": "cha",
	"investigation": "int", "medicine": "wis", "nature": "int", "perception": "wis",
	"performance": "cha", "persuasion": "cha", "religion": "int", "sleight_of_hand": "dex",
	"stealth": "dex", "survival": "wis",
}

const SKILL_NAMES := {
	"acrobatics": "Acrobatics", "animal_handling": "Animal Handling", "arcana": "Arcana",
	"athletics": "Athletics", "deception": "Deception", "history": "History", "insight": "Insight",
	"intimidation": "Intimidation", "investigation": "Investigation", "medicine": "Medicine",
	"nature": "Nature", "perception": "Perception", "performance": "Performance",
	"persuasion": "Persuasion", "religion": "Religion", "sleight_of_hand": "Sleight of Hand",
	"stealth": "Stealth", "survival": "Survival",
}

const SIZES := ["tiny", "small", "medium", "large", "huge", "gargantuan"]


static func mod(score: int) -> int:
	return int(floor((score - 10) / 2.0))


static func prof_bonus(level: int) -> int:
	if level <= 4:
		return 2
	if level <= 8:
		return 3
	if level <= 12:
		return 4
	if level <= 16:
		return 5
	return 6


static func pb_for_cr(cr: String) -> int:
	var v := cr_value(cr)
	if v < 5:
		return 2
	if v < 9:
		return 3
	if v < 13:
		return 4
	if v < 17:
		return 5
	if v < 21:
		return 6
	if v < 25:
		return 7
	if v < 29:
		return 8
	return 9


static func cr_value(cr) -> float:
	var s := str(cr)
	if s.find("/") >= 0:
		var p := s.split("/")
		return float(p[0]) / maxf(1.0, float(p[1]))
	return float(s)


const CR_LIST := ["0", "1/8", "1/4", "1/2", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14",
	"15", "16", "17", "18", "19", "20", "21", "22", "23", "24", "25", "26", "27", "28", "29", "30"]


static func xp_for_cr(cr) -> int:
	var table := {"0": 10, "1/8": 25, "1/4": 50, "1/2": 100, "1": 200, "2": 450, "3": 700, "4": 1100,
		"5": 1800, "6": 2300, "7": 2900, "8": 3900, "9": 5000, "10": 5900, "11": 7200, "12": 8400, "13": 10000,
		"14": 11500, "15": 13000, "16": 15000, "17": 18000, "18": 20000, "19": 22000, "20": 25000, "21": 33000,
		"22": 41000, "23": 50000, "24": 62000, "25": 75000, "26": 90000, "27": 105000, "28": 120000, "29": 135000,
		"30": 155000}
	return int(table.get(str(cr), 0))


static func size_index(size: String) -> int:
	var i := SIZES.find(size.to_lower())
	return 2 if i < 0 else i


static func size_cells(size: String) -> int:
	# Počet buněk na stranu: Tiny/Small/Medium 1, Large 2, Huge 3, Gargantuan 4.
	match size.to_lower():
		"large":
			return 2
		"huge":
			return 3
		"gargantuan":
			return 4
	return 1


static func passive(skill_bonus: int, adv: String = "none") -> int:
	var v := 10 + skill_bonus
	if adv == "adv":
		v += 5
	elif adv == "dis":
		v -= 5
	return v


static func level_for_xp(xp: int) -> int:
	var thresholds := [0, 300, 900, 2700, 6500, 14000, 23000, 34000, 48000, 64000,
		85000, 100000, 120000, 140000, 165000, 195000, 225000, 265000, 305000, 355000]
	var lvl := 1
	for i in thresholds.size():
		if xp >= int(thresholds[i]):
			lvl = i + 1
	return lvl


static func xp_for_level(level: int) -> int:
	var thresholds := [0, 300, 900, 2700, 6500, 14000, 23000, 34000, 48000, 64000,
		85000, 100000, 120000, 140000, 165000, 195000, 225000, 265000, 305000, 355000]
	return int(thresholds[clampi(level - 1, 0, 19)])


static func fmt_mod(v: int) -> String:
	return ("+%d" % v) if v >= 0 else str(v)
