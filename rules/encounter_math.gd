# encounter_math.gd – obtížnost encounteru podle pravidel 2024 (SRD 5.2.1 „XP Budget per Character“).
# Rozpočet party = součet rozpočtů postav; encounter spadá do nejnižší kategorie, jejíž rozpočet nepřekročí.
class_name EncounterMath
extends RefCounted

const BUDGET := {
	1: [50, 75, 100], 2: [100, 150, 200], 3: [150, 225, 400], 4: [250, 375, 500], 5: [500, 750, 1100],
	6: [600, 1000, 1400], 7: [750, 1300, 1700], 8: [1000, 1700, 2100], 9: [1300, 2000, 2600],
	10: [1600, 2300, 3100], 11: [1900, 2900, 4100], 12: [2200, 3700, 4700], 13: [2600, 4200, 5400],
	14: [2900, 4900, 6200], 15: [3300, 5400, 7800], 16: [3800, 6100, 9800], 17: [4500, 7200, 11700],
	18: [5000, 8700, 14200], 19: [5500, 10700, 17200], 20: [6400, 13200, 22000],
}

const LABELS := {"none": "Bez nepřátel", "low": "Low (nízká)", "moderate": "Moderate (střední)",
	"high": "High (vysoká)", "beyond": "Nad High (smrtící)"}


static func party_budget(levels: Array) -> Dictionary:
	var low := 0
	var mod := 0
	var high := 0
	for l in levels:
		var b: Array = BUDGET.get(clampi(int(l), 1, 20), [50, 75, 100])
		low += int(b[0])
		mod += int(b[1])
		high += int(b[2])
	return {"low": low, "moderate": mod, "high": high}


static func monsters_xp(monster_xps: Array) -> int:
	var t := 0
	for x in monster_xps:
		t += int(x)
	return t


static func difficulty(levels: Array, monster_xps: Array) -> Dictionary:
	var b := party_budget(levels)
	var xp := monsters_xp(monster_xps)
	var cat := "none"
	if xp <= 0:
		cat = "none"
	elif xp <= int(b["low"]):
		cat = "low"
	elif xp <= int(b["moderate"]):
		cat = "moderate"
	elif xp <= int(b["high"]):
		cat = "high"
	else:
		cat = "beyond"
	return {"xp": xp, "budget": b, "category": cat, "label": LABELS[cat]}


static func xp_share(total_xp: int, n_characters: int) -> int:
	if n_characters <= 0:
		return 0
	return int(floor(total_xp / float(n_characters)))
