# fuzz_combat.gd – zátěžový test pravidel: náhodné postavy všech povolání a druhů proti náhodným monstrům, náhodné
# (i nesmyslné) akce. Po každé akci hlídá chyby skriptů, meze HP, slotů a zdrojů, pozice a pohled hráče;
# na konci porovná přehrání logu se stavem. Nález vypíše i se semínkem, aby šel zopakovat.
# Spuštění: "$GODOT" --headless --path . --script res://tools/fuzz_combat.gd -- --runs=200 [--seed=1] [--rounds=12] [--verbose]
extends SceneTree

const F = preload("res://tests/fixtures.gd")
const Runner = preload("res://tests/run_tests.gd")
const STD := ["dash", "disengage", "dodge", "help", "hide", "search", "study", "utilize", "influence", "ready", "second_wind",
	"adrenaline_rush", "action_surge", "steady_aim", "escape_grapple", "stand_up", "rampage", "charge_dash", "extinguish"]

var catcher := Runner.ErrorCatcher.new()
var last_chars := {}               # id tvora → postava, ze které vznikl (pro společníky)
var rng := RandomNumberGenerator.new()
var db: ContentDB
var problems := {}          # text -> [počet, první kontext]
var stats := {"akcí": 0, "odmítnuto": 0, "kol": 0, "dohráno": 0}
var used := {}              # co všechno se opravdu provedlo
var last_events: Array = []      # s --verbose se vypíšou u prvního výskytu problému
var verbose := false
var autopilot := false      # nepřátele v tomhle souboji hraje Autopilot
var auto_all := false       # --auto: hraje úplně všechny
var tactic := "auto"
var auto_us := 0            # nejdelší rozhodování (µs)
var only := ""              # --class=sorcerer: většina postav tohohle povolání


func _initialize() -> void:
	OS.add_logger(catcher)
	var runs := 100
	var seed0 := 1
	var rounds := 12
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--runs="):
			runs = int(a.substr(7))
		elif a.begins_with("--seed="):
			seed0 = int(a.substr(7))
		elif a.begins_with("--rounds="):
			rounds = int(a.substr(9))
		elif a.begins_with("--class="):
			only = a.substr(8)
		elif a == "--auto":
			auto_all = true
		elif a == "--verbose":
			verbose = true
	db = F.db()
	var t0 := Time.get_ticks_msec()
	for i in runs:
		_combat(seed0 + i, rounds)
	print("Soubojů %d za %.1f s: %s" % [runs, (Time.get_ticks_msec() - t0) / 1000.0, str(stats)])
	print("Různých věcí použito: %d, reakce: %s" % [used.size(), ", ".join(used.keys().filter(func(k): return str(k).begins_with("reakce:")).map(func(k): return str(k).substr(7)))])
	var unused: Array = db.all("spells").filter(func(s): return not used.has("cast:" + str(s["id"])) and s.get("classes", []).size() > 0 and not bool(s.get("utility", false))).map(func(s): return str(s["id"]))
	if verbose:
		print("Použito: ", ", ".join(used.keys().filter(func(k): return str(k).begins_with("volby") or str(k).begins_with("mm:"))))
		print("Kouzla, na která nedošlo: ", unused)
	print("Autopilot: nejdelší rozmyšlení %.0f ms, použil: %s" % [auto_us / 1000.0, ", ".join(used.keys().filter(func(k): return str(k).begins_with("auto:")).map(func(k): return str(k).substr(5)))])
	print("Přetrvalo souboj: %s" % ", ".join(used.keys().filter(func(k): return str(k).begins_with("trvá: ")).map(func(k): return str(k).substr(6))))
	print("Druhů problémů: %d" % problems.size())
	for p in problems:
		print("  %d× %s\n      poprvé: %s" % [problems[p][0], p, problems[p][1]])
	quit(1 if problems.size() > 0 else 0)


func _pick(a: Array):
	return a[rng.randi() % a.size()] if a.size() > 0 else null


func _some(pool: Array, n: int) -> Array:
	var a := pool.duplicate()
	for k in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var tmp = a[k]
		a[k] = a[j]
		a[j] = tmp
	return a.slice(0, n)


func _problem(text: String, ctx: String) -> void:
	if not problems.has(text):
		problems[text] = [0, ctx]
		if verbose:
			for e in last_events:
				print("      ", str(e.get("type", "")), " ", str(e.get("data", {})).left(260))
	problems[text][0] += 1


func _hero(i: int) -> Dictionary:
	var cls := only if only != "" and rng.randf() < 0.7 else str(_pick(db.all("classes"))["id"])
	var sp: Dictionary = _pick(db.all("species"))
	var over := {}
	if sp.has("lineages"):
		var l = sp["lineages"]
		over["lineage"] = str(_pick(l.keys())) if l is Dictionary else str(_pick(l).get("id", ""))
	var lvl := rng.randi_range(1, CharacterBuilder.MAX_LEVEL)
	var ch := F.auto_choices(cls, str(sp["id"]), lvl, over)
	var sc = db.klass(cls).get("spellcasting")
	# Náhodné volby povolání a cantripy (metamagie, invokace, styl lovce…); když spolu nejdou, zůstanou ty první
	for attempt in 12:
		var alt: Dictionary = ch.duplicate(true)
		for _round in 3:      # volby na sobě závisí (Pact of the Tome → cantripy, Primal Order → cantrip)
			for p in CharacterBuilder.pick_defs(alt, db):
				var opts: Array = CharacterBuilder.pick_options(alt, db, p).map(func(o): return o["id"])
				var have: Array = alt["picks"].get(str(p["key"]), [])
				if _round == 0 or have.size() != int(p["need"]) or not have.all(func(x): return opts.has(x)):
					alt["picks"][str(p["key"])] = _some(opts, int(p["need"]))
		if sc is Dictionary:
			alt["cantrips"] = _some(db.spells_for_class(sc["list"], 0).map(func(s): return str(s["id"])), CharacterBuilder.cantrip_need(alt, db))
		var made := CharacterBuilder.build(alt, db)
		if made["ok"]:
			ch = alt
			used["volby: " + cls] = true
			break
		if attempt == 11:
			used["volby nešly: %s – %s" % [cls, str(made["errors"]).left(150)]] = true
	# Náhodná kouzla místo prvních v abecedě
	if sc is Dictionary:
		var pool: Array = []
		pool = CharacterBuilder.spell_pool(ch, db)
		for k in range(pool.size() - 1, 0, -1):
			var j := rng.randi_range(0, k)
			var tmp = pool[k]
			pool[k] = pool[j]
			pool[j] = tmp
		var n: int = ch["prepared"].size()
		if cls == "wizard":
			ch["spellbook"] = pool.slice(0, ch["spellbook"].size())
			pool = ch["spellbook"]
		ch["prepared"] = pool.slice(0, n)
	var b := CharacterBuilder.build(ch, db)
	if b["ok"]:
		# Kořist: náhodné předměty, nasazené a naladěné
		for _k in rng.randi_range(0, 5):
			var gear: Dictionary = _pick(db.all("gear").filter(func(g): return g.has("use") or g.has("wear")))
			b["character"]["inventory"].append({"item": gear["id"], "qty": rng.randi_range(1, 3), "equipped": true, "attuned": rng.randf() < 0.8})
		for _k in 2:
			var sc2: Dictionary = _pick(db.all("spells"))
			if Items.scroll_ok(sc2) and int(sc2["level"]) <= CharacterBuilder.MAX_SPELL_CIRCLE:
				b["character"]["inventory"].append({"item": "scroll:" + str(sc2["id"]), "qty": 1})
		var wp: Dictionary = _pick(db.all("weapons"))
		var mk := str(_pick(Items.WEAPON_MODS.keys()))
		if Items.variant_fits(wp, mk, "weapons"):
			b["character"]["inventory"].append({"item": "%s+%s" % [wp["id"], mk], "qty": 1, "attuned": true})
	if not b["ok"]:
		_problem("postava nejde postavit: %s" % str(b["errors"]), "%s %s %d" % [cls, sp["id"], lvl])
		return {}
	var c := CharacterBuilder.to_creature(b["character"], db, "h%d" % i)
	c["name"] = "%s-%s%d" % [cls, sp["id"], lvl]
	c["controller"] = "u%d" % i
	last_chars[c["id"]] = b["character"]
	if sc is Dictionary:
		if rng.randf() < 0.3 and not c["spells"].has("counterspell"):
			c["spells"].append("counterspell")
		# Navíc pár kouzel mimo volby (i z cizích seznamů), aby se vystřídala všechna.
		for _k in 6:
			var s2: Dictionary = _pick(db.all("spells"))
			if int(s2.get("level", 0)) <= CharacterBuilder.MAX_SPELL_CIRCLE and s2.get("classes", []).size() > 0 and not c["spells"].has(s2["id"]):
				c["spells"].append(s2["id"])
	return c


func _place(c: Dictionary, g: TacticalGrid, taken: Array, x0: int, x1: int) -> bool:
	for _t in 60:
		c["pos"] = [rng.randi_range(x0, x1), rng.randi_range(0, g.h - 4)]
		var ok := true
		for cell in Creature.footprint(c):
			if not g.in_bounds(cell) or taken.has(cell):
				ok = false
		if ok:
			taken.append_array(Creature.footprint(c))
			return true
	return false


func _combat(seed_v: int, rounds: int) -> void:
	rng.seed = seed_v
	var eng := RulesEngine.new(db)
	var dice := Dice.new(seed_v)
	var w := rng.randi_range(12, 24)
	var h := rng.randi_range(10, 18)
	var walls: Array = []
	for _i in rng.randi_range(0, 8):
		var x := rng.randi_range(2, w - 4)
		var y := rng.randi_range(1, h - 4)
		walls.append([x, y, x + rng.randi_range(0, 3), y + rng.randi_range(0, 3)] if rng.randf() < 0.5 else [x, y, x, y + 3])
	walls = walls.filter(func(s): return s[0] != s[2] or s[1] != s[3])
	var gd := F.grid2(w, h, walls, {"difficult": [[w / 2, 2], [w / 2, 3], [w / 2 + 1, 3]]})
	if rng.randf() < 0.35:
		gd["light"] = {"ambient": str(_pick(["dark", "dim"])), "sources": []}
	var g := TacticalGrid.from_data(gd)
	var creatures := {}
	var taken: Array = []
	for i in rng.randi_range(2, 4):
		var c := _hero(i)
		if not c.is_empty() and _place(c, g, taken, 0, 4):
			creatures[c["id"]] = c
	# Společníci hrdinů a občas nepřátelský kouzelník (Counterspell z obou stran)
	for cid0 in creatures.keys():
		if rng.randf() < 0.35:
			var kind := str(_pick(["familiar", "steed", "ally"]))
			var mid := (Companions.STEED if rng.randf() < 0.5 else "warhorse") if kind == "steed" else str(_pick(Companions.FAMILIARS + Companions.CHAIN) if kind == "familiar" else _pick(db.all("monsters"))["id"])
			var co := Companions.make(last_chars[cid0], {"id": "k1", "kind": kind, "monster_id": mid, "name": kind, "form": str(_pick(Companions.FORMS.keys()))}, db)
			co["id"] = "co_" + str(cid0)
			co["controller"] = creatures[cid0]["controller"]
			if _place(co, g, taken, 0, 6):
				creatures[co["id"]] = co
	if rng.randf() < 0.4:
		var foe := _hero(9)
		if not foe.is_empty() and not foe["slots"].is_empty() and _place(foe, g, taken, w - 8, w - 1):
			foe["side"] = "enemy"
			foe["spells"].append("counterspell")
			creatures[foe["id"]] = foe
	for i in rng.randi_range(1, 4):
		var m := F.monster(str(_pick(db.all("monsters"))["id"]), "m%d" % i, [0, 0])
		if _place(m, g, taken, w - 8, w - 1):
			creatures[m["id"]] = m
	var st := CombatState.new()
	autopilot = rng.randf() < 0.5
	tactic = str(_pick(Autopilot.TACTICS.keys())) if rng.randf() < 0.4 else "auto"
	var log: Array = []
	var what := "start"
	var r := eng.start_combat(st, {"combat_id": "f%d" % seed_v, "creatures": creatures, "grid": gd, "map_id": "m",
		"settings": {"physical": false}, "oa_pref": {}, "surprised": []}, dice)
	log.append_array(_finish(eng, st, r, dice))
	_check(st, seed_v, what, log.size())
	var guard := 0
	while st.is_active() and int(st.data.get("round", 0)) <= rounds and guard < 1500:
		guard += 1
		var cid := st.current_id()
		var c := st.creature(cid)
		if c.is_empty():
			_problem("na tahu nikdo", "seed %d po %s" % [seed_v, what])
			break
		var acted := 0
		var auto := autopilot and str(c.get("side", "")) == "enemy" or auto_all
		for _t in 14:
			if st.current_id() != cid or not st.is_active() or Creature.is_down(c):
				break
			if auto:
				var t0 := Time.get_ticks_usec()
				var a3 := Autopilot.next(eng, st, cid, tactic)
				auto_us = maxi(auto_us, Time.get_ticks_usec() - t0)
				stats["autopilot"] = int(stats.get("autopilot", 0)) + 1
				used["auto:%s:%s" % [a3["type"], a3.get("spell_id", a3.get("attack_id", ""))]] = true
				_errors(seed_v, "autopilot " + str(c["name"]))
				if a3["type"] == "end_turn":
					break
				var va := eng.validate(st, {"user_id": "dm", "is_dm": true}, cid, a3)
				if not va["ok"]:
					_problem("autopilot: neplatná akce %s (%s)" % [a3["type"], va["reason"]], "seed %d %s %s" % [seed_v, c["name"], JSON.stringify(a3)])
					break
				what = "auto %s: %s" % [str(c["name"]), JSON.stringify(a3)]
				if verbose:
					print("  ", seed_v, " ", what)
				r = eng.resolve(st, cid, a3, dice)
				var evs4 := _finish(eng, st, r, dice)
				log.append_array(evs4)
				stats["akcí"] += 1
				last_events = evs4
				_check(st, seed_v, what, evs4.size())
				c = st.creature(cid)
				if _t == 13:
					_problem("autopilot: tah nekončí", "seed %d %s" % [seed_v, what])
				if c.is_empty():
					break
				continue
			# Jezdec hraje i za svého oře; občas nasedne nebo sesedne.
			var who := cid
			if c.has("mount") and rng.randf() < 0.45:
				who = str(c["mount"])
			var a := _random_action(eng, st, st.creature(who))
			if c.has("mount") and rng.randf() < 0.06:
				who = cid
				a = {"type": "dismount"}
			elif not c.has("mount") and rng.randf() < 0.5 and not Riding.candidates(st, c).is_empty():
				who = cid
				a = {"type": "mount", "mount_id": str(_pick(Riding.candidates(st, c))["id"])}
			if a.is_empty():
				continue
			var v := eng.validate(st, {"user_id": "dm", "is_dm": true}, who, a)
			if not v["ok"]:
				stats["odmítnuto"] += 1
				_errors(seed_v, "validate " + JSON.stringify(a) + " kdo " + str(c["name"]))
				continue
			what = "%s: %s" % [str(st.creature(who).get("name", who)), JSON.stringify(a)]
			if verbose:
				print("  ", seed_v, " ", what)
			r = eng.resolve(st, who, a, dice)
			var evs := _finish(eng, st, r, dice)
			log.append_array(evs)
			stats["akcí"] += 1
			if a.has("metamagic") or a.has("empowered"):
				used["mm:%s%s" % [a.get("metamagic", ""), "+empowered" if a.has("empowered") else ""]] = true
			used[str(a["type"]) + ":" + str(a.get("spell_id", a.get("attack_id", a.get("form", ""))))] = true
			last_events = evs
			_check(st, seed_v, what, evs.size())
			acted += 1
			c = st.creature(cid)
			if c.is_empty() or acted >= 5:
				break
		if st.is_active() and st.current_id() == cid:
			what = "konec tahu " + str(st.creature(cid).get("name", cid))
			r = eng.resolve(st, cid, {"type": "end_turn"}, dice)
			var evs2 := _finish(eng, st, r, dice)
			log.append_array(evs2)
			last_events = evs2
			_check(st, seed_v, what, evs2.size())
			if st.is_active() and st.current_id() == cid and st.data["creatures"].size() > 1 and evs2.filter(func(e): return e["type"] == EventTypes.TURN_STARTED).is_empty():
				_problem("tah se neposunul", "seed %d %s" % [seed_v, what])
				break
		if not _both_sides(st):
			stats["dohráno"] += 1
			break
	stats["kol"] += int(st.data.get("round", 0))
	# Po souboji: co zůstává na postavě, musí jít zase přenést do dalšího
	for cid2 in last_chars:
		var c9 := st.creature(cid2)
		if c9.is_empty():
			continue
		var ch9 := CharacterBuilder.sync_from_creature(last_chars[cid2], c9)
		Lasting.after_combat(ch9, c9, st.data["creatures"], 500, db)
		var again := CharacterBuilder.to_creature(ch9, db, cid2)
		for x9 in Lasting.list(ch9):
			used["trvá: " + str(x9["name"])] = true
			if (x9["effects"] as Array).size() > again["effects"].size():
				_problem("trvající účinek se do dalšího souboje nepřenesl", "seed %d %s" % [seed_v, x9["name"]])
		Lasting.pass_time(ch9, 500 + 3000, dice)
	_errors(seed_v, "po souboji")
	# Přehrání logu (přes JSON jako ze souboru) musí dát stejný stav.
	var back: Array = JSON.parse_string(JSON.stringify(log)).map(func(e): return JsonUtil.normalize(e))
	var st2 := Replay.replay_combat(back)
	_errors(seed_v, "přehrání")
	if Replay.state_hash(st) != Replay.state_hash(st2):
		_problem("přehrání logu dá jiný stav: %s" % _diff(JsonUtil.normalize(st.data), JsonUtil.normalize(st2.data), ""), "seed %d" % seed_v)


func _both_sides(st: CombatState) -> bool:
	var sides := {}
	for c in st.creatures():
		if not Creature.is_down(c) and not Creature.is_dead(c):
			sides["p" if str(c.get("side", "")) == "party" else "e"] = true
	return sides.size() > 1


func _diff(a, b, path: String) -> String:
	if typeof(a) != typeof(b):
		return "%s typ %s/%s" % [path, str(a).left(40), str(b).left(40)]
	if a is Dictionary:
		for k in a:
			if not b.has(k):
				return "%s.%s chybí po přehrání" % [path, k]
			var d := _diff(a[k], b[k], path + "." + str(k))
			if d != "":
				return d
		for k in b:
			if not a.has(k):
				return "%s.%s navíc po přehrání" % [path, k]
		return ""
	if a is Array:
		if a.size() != b.size():
			return "%s délka %d/%d" % [path, a.size(), b.size()]
		for i in a.size():
			var d2 := _diff(a[i], b[i], "%s[%d]" % [path, i])
			if d2 != "":
				return d2
		return ""
	return "" if a == b else "%s %s/%s" % [path, str(a).left(40), str(b).left(40)]


func _finish(eng: RulesEngine, st: CombatState, r: Dictionary, dice: Dice) -> Array:
	# Doběhne akci a na výzvy odpovídá náhodně.
	var evs: Array = r["events"].duplicate()
	var guard := 0
	while r.get("pending") != null and guard < 60:
		guard += 1
		var p: Dictionary = r["pending"].prompt
		var d: Dictionary = p.get("data", {})
		var ans := {"choice": "no"}
		if rng.randf() < 0.65:
			if d.get("options", []).size() > 0:
				ans = {"choice": str(_pick(d["options"])["id"])}
			elif d.get("attacks", []).size() > 0:
				ans = {"choice": "yes", "option": str(_pick(d["attacks"]).get("id", ""))}
			else:
				ans = {"choice": "yes"}
		used["reakce:%s:%s" % [p.get("kind", ""), ans["choice"]]] = true
		# Výzva se cestou ukládá a načítá (restart serveru uprostřed reakce).
		r = eng.resume(st, r["pending"], ans, dice)
		evs.append_array(r["events"])
	if guard >= 60:
		_problem("nekonečné výzvy", str(r["pending"].prompt).left(200))
	return evs


func _errors(seed_v: int, what: String) -> void:
	for e in catcher.take():
		_problem("chyba: " + str(e), "seed %d, %s" % [seed_v, what])


func _check(st: CombatState, seed_v: int, what: String, n_events: int) -> void:
	var ctx := "seed %d, kolo %d, %s" % [seed_v, int(st.data.get("round", 0)), what]
	_errors(seed_v, what)
	if n_events > 400:
		_problem("moc událostí najednou", ctx + " (%d)" % n_events)
	var g := st.grid()
	var occ := {}
	for c in st.creatures():
		var nm := str(c.get("name", ""))
		var hp := int(c.get("hp", 0))
		if hp < 0 or hp > int(c.get("hp_max", 0)):
			_problem("HP mimo meze", "%s – %s %d/%d" % [ctx, nm, hp, int(c.get("hp_max", 0))])
		if int(c.get("temp_hp", 0)) < 0:
			_problem("záporné dočasné HP", ctx)
		for k in c.get("slots", {}):
			var s: Dictionary = c["slots"][k]
			if int(s.get("current", 0)) < 0 or int(s.get("current", 0)) > int(s.get("max", 0)):
				_problem("slot mimo meze", "%s – %s %s" % [ctx, nm, str(s)])
		for k in c.get("resources", {}):
			var s2 = c["resources"][k]
			if s2 is Dictionary and (int(s2.get("current", 0)) < 0 or int(s2.get("current", 0)) > int(s2.get("max", 0))):
				_problem("zdroj mimo meze: %s" % k, "%s – %s %s" % [ctx, nm, str(s2)])
		if c.get("turn", {}) is Dictionary:
			for k in ["actions", "bonus", "move_left"]:
				if int(c["turn"].get(k, 0)) < 0:
					_problem("záporné %s v tahu" % k, ctx)
		if c.has("mount"):
			var m := st.creature(str(c["mount"]))
			if m.is_empty() or str(m.get("rider", "")) != str(c["id"]) or m.get("pos") != c.get("pos") or Creature.is_dead(m) or Creature.is_down(c):
				_problem("rozbité spojení jezdce a oře", ctx + " – " + nm)
		if c.has("rider") and str(st.creature(str(c["rider"])).get("mount", "")) != str(c["id"]):
			_problem("oř s jezdcem, který na něm nesedí", ctx + " – " + nm)
		if not Creature.blocks_space(c):
			continue
		for cell in Creature.footprint(c):
			if not g.in_bounds(cell):
				_problem("tvor mimo mapu", ctx + " – " + nm)
			elif occ.has(cell) and not Creature.is_down(c) and not Creature.is_down(occ[cell]):
				_problem("dva tvorové na jednom políčku", "%s – %s a %s na %s" % [ctx, nm, occ[cell]["name"], str(cell)])
			else:
				occ[cell] = c
		if hp == 0 and str(c.get("kind", "")) != "pc" and not Creature.is_dead(c) and not c.has("regeneration"):
			_problem("monstrum na 0 HP není mrtvé", "%s – %s (%s) stavy %s" % [ctx, nm, c.get("monster_id", ""), str(c.get("conditions", []))])
		if c.get("concentration") is Dictionary and not c["concentration"].is_empty() and (Creature.is_down(c) or Conditions.is_incapacitated(c)):
			_problem("koncentrace v bezvědomí", ctx + " – " + nm)
	for z in Zones.all(st):
		var src := st.creature(str(z.get("source_id", "")))
		if str(z.get("ends", {}).get("type", "")) == "concentration" and (src.is_empty() or not (src.get("concentration") is Dictionary) or src["concentration"].is_empty()):
			_problem("oblast bez koncentrace: %s" % str(z.get("spell_id", "")), ctx)
	# Pohled hráče: skrytí tvorové a tajné údaje monster se k němu nesmí dostat.
	if rng.randf() < 0.1:
		var view := Visibility.filter_combat(st.data, {}, "u0", false)
		for id in view.get("creatures", {}):
			var vc: Dictionary = view["creatures"][id]
			var full := st.creature(id)
			if bool(full.get("hidden", false)) and str(full.get("controller", "")) != "u0" and str(full.get("side", "")) != "party":
				_problem("hráč vidí skrytého tvora", ctx)
			if not Visibility.is_open(full):
				for k in Visibility.MONSTER_SECRET_KEYS:
					if vc.has(k):
						_problem("hráč vidí tajný údaj %s" % k, ctx)
		_errors(seed_v, "pohled hráče")


# --- Náhodné akce ---------------------------------------------------------------------------

func _random_action(eng: RulesEngine, st: CombatState, c: Dictionary) -> Dictionary:
	var foes: Array = st.creatures().filter(func(o): return o["id"] != c["id"] and Creature.is_hostile(c, o) and not Creature.is_dead(o))
	var all: Array = st.creatures().filter(func(o): return not Creature.is_dead(o))
	var tgt: Dictionary = _pick(foes) if foes.size() > 0 and rng.randf() < 0.9 else _pick(all)
	var x := rng.randf()
	if x < 0.25:
		return _move(st, c, tgt)
	if x < 0.55:
		return _attack(st, c, tgt)
	if x < 0.8 and c.get("spells", []).size() > 0:
		return _cast(eng, st, c, tgt, all)
	if x < 0.92:
		var av := ClassActions.available(c)
		if av.size() > 0:
			var t := str(_pick(av))
			var a := {"type": t}
			if str(ClassActions.DEFS[t].get("target", "")) != "":
				a["target_id"] = str(_pick(all)["id"])
			if t == "points_to_slot" and rng.randf() < 0.7:
				a["slot_level"] = rng.randi_range(1, 5)
			if t == "wild_shape":
				var forms := ClassActions.wild_forms(db, int(c.get("level", 1)))
				if forms.size() > 0:
					a["form"] = str(_pick(forms)["id"])
			return a
	var s := str(_pick(STD))
	var a2 := {"type": s}
	match s:
		"help":
			a2["mode"] = "attack"
			a2["target_id"] = tgt["id"]
		"ready":
			a2["trigger"] = "x"
		"search", "study", "influence":
			a2["skill"] = str(_pick(["perception", "arcana", "persuasion"]))
	if rng.randf() < 0.3:
		a2["as_bonus"] = true
	elif rng.randf() < 0.1:
		a2["as_haste"] = true
	return a2


func _move(st: CombatState, c: Dictionary, tgt: Dictionary) -> Dictionary:
	var cells := MoveAction.reachable_cells(st, c)
	if cells.is_empty():
		return {}
	var best = _pick(cells.keys())
	if rng.randf() < 0.75:
		var bd := 1 << 30
		for k in cells:
			var d := TacticalGrid.rect_gap(k, Creature.size_cells(c), Creature.pos(tgt), Creature.size_cells(tgt))
			if d < bd:
				bd = d
				best = k
	return {"type": "move", "to": [best.x, best.y]}


func _attack(st: CombatState, c: Dictionary, tgt: Dictionary) -> Dictionary:
	var a := {"type": "attack", "target_id": tgt["id"]}
	var atks: Array = c.get("attacks", [])
	a["attack_id"] = str(_pick(atks)["id"]) if atks.size() > 0 and rng.randf() < 0.85 else "unarmed"
	if rng.randf() < 0.35:
		a["mode"] = str(_pick(["offhand", "cleave", "horde", "martial", "flurry", "haste"]))
	if a["attack_id"] == "unarmed" and rng.randf() < 0.6:
		a["variant"] = str(_pick(["grapple", "shove"]))
		if a["variant"] == "shove":
			a["shove"] = str(_pick(["push", "prone"]))
	var kn := Riders.known(c)
	if kn.size() > 0 and rng.randf() < 0.6:
		a["riders"] = [str(_pick(kn))]
		if rng.randf() < 0.3 and kn.size() > 1:
			a["riders"].append(str(_pick(kn)))
	return a


func _cast(eng: RulesEngine, st: CombatState, c: Dictionary, tgt: Dictionary, all: Array) -> Dictionary:
	var sid := str(_pick(c["spells"]))
	var div := Creature.has_feature(c, "divine_intervention") and rng.randf() < 0.2
	if div:
		sid = str(_pick(db.all("spells").filter(func(s): return s.get("classes", []).has("cleric") and int(s["level"]) > 0))["id"])
	var sp := db.spell(sid)
	if sp.is_empty():
		return {}
	var lvl := int(sp.get("level", 0))
	var slot := 0 if lvl == 0 else rng.randi_range(lvl, CharacterBuilder.MAX_SPELL_CIRCLE)
	var a := {"type": "cast", "spell_id": sid, "slot_level": slot}
	if div:
		a["intervention"] = true
	if rng.randf() < 0.2:
		a["free"] = true
	if rng.randf() < 0.15:
		a = {"type": "cast", "spell_id": sid, "repeat": true}
	elif rng.randf() < 0.3 and MagicAction.METAMAGIC.keys().any(func(m): return Creature.has_feature(c, "metamagic_" + str(m))):
		a["metamagic"] = str(_pick(MagicAction.METAMAGIC.keys()))
		if MagicAction.mm_limit(c) > 1 and rng.randf() < 0.5:
			a["metamagic"] += "+" + str(_pick(MagicAction.METAMAGIC.keys()))
		if a["metamagic"] == "transmuted" and rng.randf() < 0.8:
			a["damage_type"] = str(_pick(MagicAction.TRANSMUTE))
	if Creature.has_feature(c, "metamagic_empowered") and rng.randf() < 0.4:
		a["empowered"] = true
	if sp.get("choose_type", []).size() > 0:
		a["damage_type"] = str(_pick(sp["choose_type"]))
	if not MagicAction.options(sp).is_empty() and rng.randf() < 0.9:
		a["option"] = str(_pick(MagicAction.options(sp))["id"])
	match str(sp.get("target", {}).get("mode", "creature")):
		"self":
			a["targets"] = [c["id"]]
		"area", "point":
			var p := Creature.pos(tgt)
			a["point"] = [clampi(p.x + rng.randi_range(-1, 1), 0, st.grid().w - 1), clampi(p.y + rng.randi_range(-1, 1), 0, st.grid().h - 1)]
			a["targets"] = []
		_:
			var darts := MagicAction.darts(sp, maxi(slot, lvl))
			if darts > 0:
				a["targets"] = range(darts).map(func(_i): return tgt["id"])
				return a
			var n := maxi(1, MagicAction.max_targets(sp, maxi(slot, lvl), c, a))
			var ts: Array = []
			var friendly: bool = sp.get("effects", []).any(func(e): return ["heal", "temp_hp", "modifier"].has(str(e.get("type", ""))))
			for _i in rng.randi_range(1, n):
				var o: Dictionary = _pick(all) if friendly or rng.randf() < 0.3 else tgt
				if not ts.has(o["id"]) or bool(sp.get("target", {}).get("allow_repeat", false)):
					ts.append(o["id"])
			a["targets"] = ts
	return a
