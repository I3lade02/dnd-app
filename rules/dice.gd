# dice.gd – hody kostkami: notace "2d6+3", d20 s výhodou/nevýhodou, kritické zdvojení kostek.
# Hody se generují JEDNOU na serveru a ukládají do událostí "roll"; replay je čte z událostí.
# Pro testy lze vynutit konkrétní výsledky přes force([..]).
class_name Dice
extends RefCounted

var rng := RandomNumberGenerator.new()
var forced: Array = []  # fronta vynucených výsledků (testy); bere se popořadě
var log: Array = []     # co padlo (popořadě); engine si sem podstrčí záznam právě řešené akce


func _init(seed_value: int = -1) -> void:
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()


func force(values: Array) -> void:
	forced.append_array(values)


func roll_die(sides: int) -> int:
	if sides <= 1:
		return maxi(sides, 0)
	var v := clampi(int(forced.pop_front()), 1, sides) if forced.size() > 0 else rng.randi_range(1, sides)
	log.append(v)
	return v


func roll_many(sides_list: Array) -> Array:
	var out: Array = []
	for s in sides_list:
		out.append(roll_die(int(s)))
	return out


# --- Notace ---------------------------------------------------------------

static func is_valid(expr: String) -> bool:
	# Platný zápis: součet/rozdíl členů „NdS“ (N 1–100, S 1–100) a celých čísel, např. „2d6+3“, „1d8+1d4“, „5“.
	var e := expr.replace(" ", "").to_lower()
	if e == "" or e.length() > 60:
		return false
	var re := RegEx.create_from_string("^[+-]?(\\d{0,3}d\\d{1,3}|\\d{1,4})([+-](\\d{0,3}d\\d{1,3}|\\d{1,4}))*$")
	if re.search(e) == null:
		return false
	for t in parse(e)["terms"]:
		if int(t["count"]) > 100 or int(t["sides"]) > 100:
			return false
	return not e.contains("d0") and not e.begins_with("0d") and not e.contains("+0d") and not e.contains("-0d")


static func parse(expr: String) -> Dictionary:
	# "2d6+1d4-1" -> {terms: [{count: 2, sides: 6, sign: 1}, {count: 1, sides: 4, sign: 1}], mod: -1}
	var e := expr.replace(" ", "").to_lower()
	var terms: Array = []
	var mod := 0
	if e == "":
		return {"terms": terms, "mod": 0}
	var tokens: Array = []
	var cur := ""
	for i in e.length():
		var ch := e[i]
		if (ch == "+" or ch == "-") and cur != "":
			tokens.append(cur)
			cur = ch
		else:
			cur += ch
	if cur != "":
		tokens.append(cur)
	for t in tokens:
		var sign := 1
		var s: String = t
		if s.begins_with("+"):
			s = s.substr(1)
		elif s.begins_with("-"):
			sign = -1
			s = s.substr(1)
		var d := s.find("d")
		if d >= 0:
			var count := 1 if d == 0 else int(s.substr(0, d))
			var sides := int(s.substr(d + 1))
			if count > 0 and sides > 0:
				terms.append({"count": count, "sides": sides, "sign": sign})
		elif s.is_valid_int():
			mod += sign * int(s)
	return {"terms": terms, "mod": mod}


static func sides_list(expr: String, crit: bool = false) -> Array:
	# Seznam stran jednotlivých kostek (pro fyzický hod i pro roll). Krit zdvojí počet kostek.
	var p := parse(expr)
	var out: Array = []
	for t in p["terms"]:
		var n: int = t["count"] * (2 if crit else 1)
		for i in n:
			out.append(t["sides"])
	return out


static func expr_mod(expr: String) -> int:
	return int(parse(expr)["mod"])


static func sum_with_signs(expr: String, results: Array, crit: bool = false) -> int:
	# Sečte výsledky kostek (ve stejném pořadí jako sides_list) se znaménky termů + modifikátor.
	var p := parse(expr)
	var total := 0
	var idx := 0
	for t in p["terms"]:
		var n: int = t["count"] * (2 if crit else 1)
		for i in n:
			if idx < results.size():
				total += int(t["sign"]) * int(results[idx])
			idx += 1
	return total + int(p["mod"])


func roll_expr(expr: String, crit: bool = false) -> Dictionary:
	var sl := sides_list(expr, crit)
	var res := roll_many(sl)
	return {"dice": expr, "sides": sl, "results": res, "total": sum_with_signs(expr, res, crit), "mod": expr_mod(expr)}


static func average(expr: String) -> int:
	var p := parse(expr)
	var total := 0.0
	for t in p["terms"]:
		total += t["sign"] * t["count"] * (t["sides"] + 1) / 2.0
	return int(floor(total)) + int(p["mod"])


static func max_value(expr: String) -> int:
	var p := parse(expr)
	var total := 0
	for t in p["terms"]:
		total += t["sign"] * t["count"] * t["sides"]
	return total + int(p["mod"])


# --- d20 -------------------------------------------------------------------

static func combine_adv(adv: bool, dis: bool) -> String:
	# Výhoda + nevýhoda se ruší; víc zdrojů se neskládá.
	if adv and not dis:
		return "adv"
	if dis and not adv:
		return "dis"
	return "none"


static func d20_count(mode: String) -> int:
	return 2 if mode == "adv" or mode == "dis" else 1


static func pick_d20(results: Array, mode: String) -> int:
	if results.is_empty():
		return 0
	if mode == "adv":
		return maxi(int(results[0]), int(results[1]))
	if mode == "dis":
		return mini(int(results[0]), int(results[1]))
	return int(results[0])


func d20(mode: String = "none") -> Dictionary:
	var res := roll_many([20] if d20_count(mode) == 1 else [20, 20])
	return {"results": res, "kept": pick_d20(res, mode), "adv": mode}


static func ability_rolls_4d6(dice: Dice) -> Array:
	# Tvorba postavy: 6× (4d6, zahodit nejnižší). Vrací [{rolls:[...], total}].
	var out: Array = []
	for i in 6:
		var r := dice.roll_many([6, 6, 6, 6])
		var sorted := r.duplicate()
		sorted.sort()
		out.append({"rolls": r, "total": int(sorted[1]) + int(sorted[2]) + int(sorted[3])})
	return out
