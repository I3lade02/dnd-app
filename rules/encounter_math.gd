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


static func group(t: Dictionary, budget: int, max_n: int, level: int, boss: bool, db: ContentDB, rnd: RandomNumberGenerator) -> Array:
	# Skupina nepřátel do rozpočtu XP: případně velitel, pak 1–3 druhy pěšáků. → [monster_id]
	var xp := func(m) -> int: return int(db.monster(m).get("xp", 0))
	var out: Array = []
	var left := budget
	if boss:
		var can: Array = t["bosses"].filter(func(m): return xp.call(m) <= budget * 0.9 and Ability.cr_value(db.monster(m).get("cr", 0)) <= level + (2 if level < 8 else 3))
		if can.is_empty():
			can = t["grunts"].filter(func(m): return xp.call(m) <= budget)
		can.sort_custom(func(x, y): return xp.call(x) > xp.call(y))
		if can.size() > 0:
			out.append(can[0] if can.size() == 1 or rnd.randf() < 0.65 else can[1])
			left -= xp.call(out[0])
	var pool: Array = t["grunts"].filter(func(m): return xp.call(m) > 0 and Ability.cr_value(db.monster(m).get("cr", 0)) <= maxi(1, level))
	var kinds: Array = []
	while out.size() < max_n:
		var can: Array = pool.filter(func(m): return xp.call(m) <= left and (kinds.size() < 3 or kinds.has(m)))
		if can.is_empty():
			break
		# Ne roj slabochů: zbylý rozpočet se má vejít do zbylých míst
		var need := left / float(max_n - out.size()) * 0.55
		var strong: Array = can.filter(func(m): return xp.call(m) >= need)
		if strong.is_empty():
			can.sort_custom(func(x, y): return xp.call(x) > xp.call(y))
			strong = [can[0]]
		var pick: String = kinds[0] if kinds.size() > 0 and strong.has(kinds[0]) and rnd.randf() < 0.55 else str(strong[rnd.randi() % strong.size()])
		if not kinds.has(pick):
			kinds.append(pick)
		out.append(pick)
		left -= xp.call(pick)
	return out
