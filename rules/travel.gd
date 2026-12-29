# travel.gd – cestování po mapě světa: trasa, tempo, orientace, potrava, počasí a náhodná setkání. Čistá pravidla bez oken a sítě.
# Stav (state.travel): {pos: [x, y] | [], pace, climate, season, boat, trail: [[x, y]…], weather, stage, night, dry, report}
# Rychlosti a obtížnosti jsou z SRD (Travel Pace, Travel Terrain), šance na setkání, bloudění a výnos sběru jsou vlastní tabulky.
class_name Travel
extends RefCounted

const PACES := {"fast": "Rychlé", "normal": "Normální", "slow": "Pomalé"}
const PACE_NOTE := {"fast": "30 mil za den, nevýhoda na Perception, Survival a Stealth", "normal": "24 mil za den, nevýhoda na Stealth", "slow": "18 mil za den, výhoda na Perception a Survival"}
const MPD := {"fast": 30.0, "normal": 24.0, "slow": 18.0}      # míle za osm hodin
const ORDER := ["slow", "normal", "fast"]
const CLIMATES := {"temperate": "mírné", "arid": "poušť a sucho", "arctic": "sever a led"}
const SEASONS := {"spring": "jaro", "summer": "léto", "autumn": "podzim", "winter": "zima"}
const TEMPS := ["mráz", "chladno", "příjemně", "horko"]
const WINDS := ["bezvětří", "vítr", "silný vítr"]
const MILES := 6.0              # jedno políčko mapy světa, když DM neurčí jinak
const BLOCK := 4.0              # po kolika hodinách se hází na setkání
const DAY_HOURS := 8.0

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JsonUtil.load_file("res://data/adventures/travel.json", {})
	return _data


static func blank() -> Dictionary:
	return {"pos": [], "pace": "normal", "climate": "temperate", "season": "summer", "boat": false, "miles": MILES, "trail": [], "weather": {}, "stage": 0.0, "dry": 0, "found": 0, "night": false, "goal": [], "report": {}}


static func terrain(t: String) -> Dictionary:
	return data()["terrains"].get(t, data()["terrains"]["p"])


static func terrain_at(world: Dictionary, x: int, y: int) -> String:
	var rows: Array = world.get("terrain", [])
	if y < 0 or y >= rows.size() or x < 0 or x >= str(rows[y]).length():
		return ""
	return str(rows[y])[x]


# --- Trasa ------------------------------------------------------------------------------------

static func pace_on(t: String, want: String, slow_party: bool = false) -> String:
	# Tempo omezené terénem (hory a bažina jen pomalu) a nejpomalejším členem.
	var most := "slow" if slow_party else str(terrain(t)["max"])
	return ORDER[mini(ORDER.find(want), ORDER.find(most))]


static func hours_for(t: String, want: String, miles: float, slow_party: bool = false) -> float:
	return miles / (float(MPD[pace_on(t, want, slow_party)]) / DAY_HOURS)


static func route(world: Dictionary, from: Vector2i, to: Vector2i, want: String, boat: bool, miles: float = MILES, slow_party: bool = false) -> Dictionary:
	# Nejrychlejší cesta po políčkách: {path: [Vector2i] bez startu, miles, hours}; {} = nevede.
	if terrain_at(world, to.x, to.y) == "" or not _passable(world, to, boat):
		return {}
	var best := {from: 0.0}
	var prev := {}
	var len := {from: 0.0}
	var open: Array = [[0.0, from]]
	while not open.is_empty():
		var bi := 0
		for i in open.size():
			if open[i][0] < open[bi][0]:
				bi = i
		var cur: Array = open.pop_at(bi)
		var c: Vector2i = cur[1]
		if c == to:
			break
		if cur[0] > best[c]:
			continue
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var n := c + Vector2i(dx, dy)
				if n == c or not _passable(world, n, boat):
					continue
				var step := miles * (1.4 if dx != 0 and dy != 0 else 1.0)
				var cost: float = best[c] + hours_for(terrain_at(world, n.x, n.y), want, step, slow_party)
				if not best.has(n) or cost < best[n] - 0.0001:
					best[n] = cost
					prev[n] = c
					len[n] = len[c] + step
					open.append([cost, n])
	if not best.has(to):
		return {}
	var path: Array = []
	var x := to
	while x != from:
		path.push_front(x)
		x = prev[x]
	return {"path": path, "miles": len[to], "hours": best[to]}


static func _passable(world: Dictionary, c: Vector2i, boat: bool) -> bool:
	var t := terrain_at(world, c.x, c.y)
	return t != "" and (t != "w" or boat)


# --- Počasí -----------------------------------------------------------------------------------

static func roll_weather(climate: String, season: String, dice: Dice) -> Dictionary:
	# {id, name, temp 0–3, wind 0–2, heavy, extreme: ""|"cold"|"heat"}
	var col: int = 3 if climate == "arctic" else (2 if climate == "arid" else {"spring": 1, "summer": 0, "autumn": 1, "winter": 3}.get(season, 0))
	var bag: Array = []
	for w in data()["weather"]:
		for _i in int(w["w"][col]):
			bag.append(w)
	var pick: Dictionary = bag[dice.roll_die(bag.size()) - 1]
	var base: int = 0 if climate == "arctic" else (3 if climate == "arid" else {"spring": 2, "summer": 2, "autumn": 1, "winter": 0}.get(season, 2))
	var d := dice.roll_die(6)
	var temp := clampi(base + (1 if d == 6 else (-1 if d == 1 else 0)), 0, 3)
	if pick["wet"] in ["snow"] or pick["id"] == "blizzard":
		temp = 0
	var w2 := dice.roll_die(10)
	var wind := 2 if pick["wet"] == "heavy" or w2 == 10 else (1 if w2 >= 6 else 0)
	if pick["wet"] == "fog":
		wind = mini(wind, 1)      # silný vítr by mlhu rozehnal
	var x := dice.roll_die(20)
	var extreme := "cold" if temp == 0 and x <= (8 if climate == "arctic" else 2) else ("heat" if temp == 3 and x <= (8 if climate == "arid" else 2) else "")
	return {"id": pick["id"], "name": pick["name"], "temp": temp, "wind": wind, "heavy": pick["wet"] == "heavy", "fog": pick["wet"] == "fog", "extreme": extreme}


static func weather_text(w: Dictionary) -> String:
	if w.is_empty():
		return ""
	return "%s, %s, %s" % [str(w["name"]), {"cold": "krutý mráz", "heat": "úmorné horko"}.get(str(w.get("extreme", "")), TEMPS[int(w["temp"])]), WINDS[int(w["wind"])]]


static func weather_effects(w: Dictionary) -> Array:
	# Co počasí dělá podle pravidel (pro DM i hráče).
	var out: Array = []
	if bool(w.get("heavy", false)) or bool(w.get("fog", false)):
		out.append("Špatně je vidět: nevýhoda na Perception.")
	if bool(w.get("heavy", false)):
		out.append("Otevřený oheň zhasne.")
	if int(w.get("wind", 0)) >= 2:
		out.append("Silný vítr: nevýhoda na střelbu zbraní, zhasíná plameny, rozhání mlhu.")
	match str(w.get("extreme", "")):
		"cold":
			out.append("Krutý mráz: na cestě záchrana CON DC 10, jinak vyčerpání.")
		"heat":
			out.append("Úmorné horko: na cestě záchrana CON (těžší zbroj s nevýhodou), jinak vyčerpání.")
	return out


# --- Etapa cesty ------------------------------------------------------------------------------

static func check_mode(pace: String, w: Dictionary) -> String:
	# Výhoda nebo nevýhoda na Survival a Perception podle tempa a počasí.
	var adv := pace == "slow"
	var dis := pace == "fast" or bool(w.get("heavy", false)) or bool(w.get("fog", false))
	return Dice.combine_adv(adv, dis)


static func roll_check(dice: Dice, bonus: int, mode: String) -> Dictionary:
	var a := dice.roll_die(20)
	var b := dice.roll_die(20) if mode != "none" else a
	var kept := a if mode == "none" else (maxi(a, b) if mode == "adv" else mini(a, b))
	return {"roll": kept, "total": kept + bonus}


static func stage(world: Dictionary, tr: Dictionary, path: Array, hours: float, clock: int, party: Array, foragers: Array, dice: Dice, db) -> Dictionary:
	# Jede po cestě nejvýš daný počet hodin. party = [{id, name, survival, perception, con_save, speed, armor}], foragers = id těch, kdo cestou shání jídlo.
	# Vrací {cells, hours, miles, lines: [text], lost, arrived, food: {id: počet porcí}, tired: {id: stupňů}, event}
	var out := {"cells": [], "hours": 0.0, "miles": 0.0, "lines": [], "lost": false, "arrived": false, "food": {}, "tired": {}, "event": {}}
	if path.is_empty() or party.is_empty():
		return out
	var w: Dictionary = tr.get("weather", {})
	var want := str(tr.get("pace", "normal"))
	var slow: bool = party.any(func(m): return int(m["speed"]) <= 15)
	var miles := float(tr.get("miles", MILES))
	var at := TacticalGrid.v2i(tr["pos"])
	var first := terrain_at(world, path[0].x, path[0].y)
	# Orientace: hází nejlepší stopař, po cestě se bloudit nedá.
	var nav := int(terrain(first)["nav"])
	if nav > 0:
		var best: Dictionary = party[0]
		for m in party:
			if int(m["survival"]) > int(best["survival"]):
				best = m
		var r := roll_check(dice, int(best["survival"]), check_mode(want, w))
		var good: bool = r["total"] >= nav
		out["lines"].append("%s hledá cestu: Survival %d proti DC %d, %s." % [best["name"], r["total"], nav, "drží směr" if good else "družina zabloudila"])
		if not good:
			var lose := minf(hours, float(dice.roll_die(4)))
			out["lost"] = true
			out["hours"] = lose
			out["lines"].append("Než našli zpátky, uběhlo %s." % Lasting.span_text(roundi(lose * 60)))
	# Sběr jídla: ne v rychlém tempu.
	var dc := int(terrain(first)["forage"]) + (5 if str(tr.get("climate", "")) != "temperate" else 0)
	for m in party:
		if foragers.has(m["id"]) and want != "fast":
			var r2 := roll_check(dice, int(m["survival"]), check_mode(want, w))
			var n := 0 if r2["total"] < dc else 2 + int((r2["total"] - dc) / 5)
			out["food"][m["id"]] = n
			out["lines"].append("%s shání jídlo: Survival %d proti DC %d, %s." % [m["name"], r2["total"], dc, "porcí: %d" % n if n > 0 else "nic nenašel"])
	# Pohyb po políčkách a setkání každé čtyři hodiny
	var since := float(tr.get("stage", 0.0))
	var before := since
	since += float(out["hours"])
	for c in path:
		var t := terrain_at(world, c.x, c.y)
		var step := miles * (1.4 if c.x != at.x and c.y != at.y else 1.0)
		var need := hours_for(t, want, step, slow)
		if out["hours"] + need > hours + 0.01:
			break
		out["hours"] += need
		out["miles"] += step
		out["cells"].append([c.x, c.y])
		since += need
		at = c
		if int(since / BLOCK) > int(before / BLOCK):
			before = since
			var ev := encounter_check(t, str(tr.get("climate", "temperate")), clock + roundi(float(out["hours"]) * 60), party.size(), party.map(func(m): return int(m["level"])), dice, db)
			if not ev.is_empty():
				out["event"] = ev
				break
	out["arrived"] = not out["cells"].is_empty() and at == path.back()
	if out["cells"].is_empty() and not out["lost"]:
		out["lines"].append("Na další políčko dnes hodiny nestačí.")
	# Dlouhý pochod: za každou hodinu nad osm záchrana CON DC 10 + 1 za hodinu
	var total := float(tr.get("stage", 0.0)) + float(out["hours"])
	for h in range(maxi(9, int(tr.get("stage", 0.0)) + 1), int(total) + 1):
		_saves(out, party, 10 + h - 8, false, dice, "%d. hodina pochodu" % h)
	# Počasí: jednou za etapu, ne každou hodinu
	if float(out["hours"]) >= 1.0 and str(w.get("extreme", "")) != "":
		_saves(out, party, 10 if w["extreme"] == "cold" else 5 + int(out["hours"]), w["extreme"] == "heat", dice, "Mráz" if w["extreme"] == "cold" else "Horko")
	return out


static func _saves(out: Dictionary, party: Array, dc: int, armor_dis: bool, dice: Dice, why: String) -> void:
	var bad: Array = []
	for m in party:
		var r := roll_check(dice, int(m["con_save"]), "dis" if armor_dis and bool(m["armor"]) else "none")
		if r["total"] < dc:
			out["tired"][m["id"]] = int(out["tired"].get(m["id"], 0)) + 1
			bad.append(m["name"])
	out["lines"].append("%s (CON DC %d): %s." % [why, dc, "všichni zvládli" if bad.is_empty() else "vyčerpání " + ", ".join(bad)])


# --- Setkání ----------------------------------------------------------------------------------

static func encounter_check(t: String, climate: String, at_clock: int, size: int, levels: Array, dice: Dice, db, bonus: int = 0) -> Dictionary:
	# {} = klid. Jinak {kind: fight|event, monsters, text, dist_ft, terrain, night}
	var night: bool = Lasting.part_of_day(at_clock) == "noc"
	if dice.roll_die(100) > int(terrain(t)["chance"]) + bonus:
		return {}
	if dice.roll_die(100) <= (40 if not night else 15):
		var pool: Array = data()["events"]["any"] + data()["events"].get(t, [])
		return {"kind": "event", "monsters": [], "text": pool[dice.roll_die(pool.size()) - 1], "dist_ft": 0, "terrain": t, "night": night}
	var list: Array = terrain(t)["monsters"].duplicate()
	if climate != "temperate":
		list = data()["climates"][climate]["monsters"].duplicate()
	if night:
		list.append_array(data()["night"])
	var bud := EncounterMath.party_budget(levels)
	var cat: String = ["low", "low", "moderate", "moderate", "moderate", "high"][dice.roll_die(6) - 1]
	var rnd := RandomNumberGenerator.new()
	rnd.seed = dice.roll_die(1000000)
	var lvl := roundi(levels.reduce(func(a, b): return a + b, 0) / float(maxi(1, levels.size())))
	# Jeden druh, nebo pár z jednoho hnízda: vylosuj dva druhy, ať se nepotkají lvi s goblinem.
	var fit: Array = list.filter(func(m): return int(db.monster(m).get("xp", 0)) > 0 and int(db.monster(m).get("xp", 0)) <= int(bud[cat]) and Ability.cr_value(db.monster(m).get("cr", 0)) <= maxi(1, lvl + 1))
	if fit.is_empty():
		return {}
	var kind: String = fit[rnd.randi() % fit.size()]
	var ids := EncounterMath.group({"grunts": [kind], "bosses": []}, int(bud[cat]), clampi(size * 2, 2, 8), lvl + 1, false, db, rnd)
	if ids.is_empty():
		ids = [kind]
	var dist := int(dice.roll_expr(str(terrain(t)["dist"]))["total"]) * 10
	return {"kind": "fight", "monsters": ids, "text": "", "dist_ft": dist / 2 if night else dist, "terrain": t, "night": night}


# --- Jídlo a voda -----------------------------------------------------------------------------

static func feed(chars: Dictionary, ids: Array, found: int, dry_days: int) -> Dictionary:
	# Den jídla pro družinu: nejdřív nasbírané, pak vlastní zásoby, pak zásoby ostatních. Mění chars (kopie). Vrací {lines, tired: {id: 1}}
	var out := {"lines": [], "tired": {}}
	var hungry: Array = []
	var ate := {"nasbírané": 0, "zásoby": 0, "bobule": 0}
	for id in ids:
		var ch: Dictionary = chars[id]
		if found > 0:
			found -= 1
			ate["nasbírané"] += 1
			ch.erase("hunger")
		elif _eat(ch, "goodberry"):
			ate["bobule"] += 1
			ch.erase("hunger")
		elif _eat(ch, "rations"):
			ate["zásoby"] += 1
			ch.erase("hunger")
		else:
			hungry.append(id)
	for id in hungry.duplicate():
		for o in ids:
			if _eat(chars[o], "rations"):
				ate["zásoby"] += 1
				chars[id].erase("hunger")
				hungry.erase(id)
				break
	var parts: Array = ate.keys().filter(func(k): return ate[k] > 0).map(func(k): return "%s ×%d" % [k, ate[k]])
	if parts.size() > 0:
		out["lines"].append("K jídlu: %s." % ", ".join(parts))
	for id in hungry:
		var ch2: Dictionary = chars[id]
		ch2["hunger"] = int(ch2.get("hunger", 0)) + 1
		if int(ch2["hunger"]) >= 5:
			out["tired"][id] = 1
	if hungry.size() > 0:
		out["lines"].append("Bez jídla: %s. Pátým dnem začne vyčerpání." % ", ".join(hungry.map(func(i): return "%s (%d. den)" % [chars[i]["name"], int(chars[i]["hunger"])])))
	# Sucho: měch vydrží den, pak žízeň
	if dry_days > 0:
		var thirsty: Array = ids.filter(func(i): return Items.count(chars[i].get("inventory", []), "waterskin") < dry_days)
		for id in thirsty:
			out["tired"][id] = int(out["tired"].get(id, 0)) + 1
		if thirsty.size() > 0:
			out["lines"].append("Došla voda: %s." % ", ".join(thirsty.map(func(i): return str(chars[i]["name"]))))
	return out


static func _eat(ch: Dictionary, item: String) -> bool:
	if Items.count(ch.get("inventory", []), item) <= 0:
		return false
	ch["inventory"] = Items.remove(ch["inventory"], item, 1)
	return true


static func rations(chars: Array) -> int:
	return chars.reduce(func(a, c): return a + Items.count(c.get("inventory", []), "rations"), 0)


static func tire(ch: Dictionary, n: int) -> void:
	# Přidá stupně vyčerpání (šestý = smrt).
	if n <= 0:
		return
	var lvl := 0
	var rest: Array = []
	for x in ch.get("conditions", []):
		var d: Dictionary = x if x is Dictionary else {"id": str(x)}
		if str(d.get("id", "")) == "exhaustion":
			lvl = int(d.get("level", 1))
		else:
			rest.append(d)
	lvl = mini(6, lvl + n)
	rest.append({"id": "exhaustion", "source": "", "ends": {}, "level": lvl})
	ch["conditions"] = rest
	if lvl >= 6:
		ch["dead"] = true
