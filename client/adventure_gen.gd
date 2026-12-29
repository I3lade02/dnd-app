# adventure_gen.gd – výprava na jeden večer z tabulek a pravidel (žádná AI): zápletka, mapa z MapGen, souboje podle rozpočtu XP družiny,
# pasti, stopy a odměna. Texty jsou v data/adventures/themes.json. Stejná semínka = stejná výprava, části jdou přehodit zvlášť.
class_name AdventureGen
extends RefCounted

const KIND_SETS := {      # vybavení, které se na daný druh mapy hodí (ostatní se nahradí)
	"forest": ["camp", "den", "webs", "glade", "tents", "standing_stones", "graves", "prison", "mushrooms"],
	"cave": ["camp", "storage", "crypt", "shrine", "den", "webs", "mess", "prison", "throne", "treasure", "rubble", "mushrooms", "study", "workshop"],
	"dungeon": ["camp", "storage", "crypt", "shrine", "den", "webs", "mess", "study", "prison", "throne", "treasure", "rubble", "workshop"],
	"ruins": ["camp", "storage", "crypt", "shrine", "den", "webs", "mess", "study", "prison", "throne", "treasure", "rubble", "courtyard", "graves", "workshop"]}
const SWAP := {"throne": "tents", "storage": "tents", "mess": "tents", "shrine": "standing_stones", "crypt": "graves", "study": "tents", "treasure": "glade", "rubble": "glade",
	"courtyard": "glade", "workshop": "tents", "glade": "rubble", "tents": "camp", "standing_stones": "shrine", "mushrooms": "rubble", "graves": "crypt"}
const GOLD := [0, 25, 50, 90, 140, 250, 350, 450, 600, 800, 1000]      # zlaťáky na postavu podle úrovně
const TRAP_CLEAR := 3      # kolik políček před místností leží past

static var _data := {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JsonUtil.load_file("res://data/adventures/themes.json", {})
	return _data


static func theme(id: String) -> Dictionary:
	for t in data().get("themes", []):
		if t["id"] == id:
			return t
	return {}


static func party(levels: Array) -> Array:
	return levels if levels.size() > 0 else [1, 1, 1]


static func avg_level(levels: Array) -> int:
	var s := 0
	for l in party(levels):
		s += int(l)
	return maxi(1, roundi(s / float(party(levels).size())))


static func fits(t: Dictionary, levels: Array, db: ContentDB) -> bool:
	# Dá se pro tuhle družinu postavit závěrečný souboj? (hlavní nepřítel v rozpočtu)
	if avg_level(levels) < int(t.get("min_level", 1)):
		return false
	var cap := float(EncounterMath.party_budget(party(levels))["high"]) * 0.9
	return t["bosses"].any(func(m): return float(db.monster(m).get("xp", 0)) <= cap)


static func themes_for(levels: Array, db: ContentDB, kind: String = "") -> Array:
	return data().get("themes", []).filter(func(t): return fits(t, levels, db) and (kind == "" or t["maps"].has(kind)))


static func make(opts: Dictionary, db: ContentDB) -> Dictionary:
	# opts: theme, kind, difficulty, length, levels, seeds {story, map, fights}; prázdné téma nebo místo se vylosuje.
	var seeds: Dictionary = opts.get("seeds", {})
	var levels := party(opts.get("levels", []))
	var rs := _rng(int(seeds.get("story", 1)))
	var t := theme(str(opts.get("theme", "")))
	var kind := str(opts.get("kind", ""))
	if t.is_empty():
		var can := themes_for(levels, db, kind)
		if can.is_empty():
			can = themes_for(levels, db)
		if can.is_empty():
			can = data()["themes"]
		t = _pick(can, rs)
	if kind == "":
		kind = str(_pick(t["maps"], rs))
	var length: Dictionary = data()["length"][str(opts.get("length", "standard"))]
	var diff: Dictionary = data()["difficulty"][str(opts.get("difficulty", "normal"))]
	var a := {"theme": t["id"], "theme_name": t["name"], "kind": kind, "kind_name": MapGen.KINDS[kind], "length": str(opts.get("length", "standard")),
		"difficulty": str(opts.get("difficulty", "normal")), "levels": levels, "seeds": seeds.duplicate()}
	_story(a, t, rs)
	var gen := MapGen.make(kind, str(length["size"]), int(seeds.get("map", 1)), {"id": "map_gen", "name": a["title"], "ambient": str(opts.get("ambient", MapGen.AMBIENT[kind]))})
	_rooms(a, t, gen, int(length["fights"]), _rng(int(seeds.get("map", 1)) + 17))
	_fights(a, t, gen, diff, db, _rng(int(seeds.get("fights", 1)) + 31))
	_traps(a, gen, _rng(int(seeds.get("map", 1)) + 53))
	_reward(a, db, _rng(int(seeds.get("story", 1)) + 71))
	_areas(a, gen)
	a["gen"] = gen
	return a


static func _rng(s: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = s
	return r


static func _pick(arr: Array, rnd: RandomNumberGenerator):
	return arr[rnd.randi() % arr.size()] if arr.size() > 0 else null


# --- Zápletka -----------------------------------------------------------------------------

static func _story(a: Dictionary, t: Dictionary, rnd: RandomNumberGenerator) -> void:
	var npc := NpcGen.giver(rnd)
	a["npc"] = npc
	a["title"] = str(_pick(t["titles"], rnd))
	a["hook"] = str(_pick(t["hooks"], rnd)).replace("{npc}", str(npc["name"]))
	a["goal"] = str(_pick(t["goals"], rnd))
	a["twist"] = str(_pick(t["twists"], rnd))
	a["boss_name"] = str(_pick(t["names"], rnd)) if t.has("names") else ""
	a["boss_text"] = str(_pick(t["bosses_text"], rnd))
	var cl: Array = t["clues"].duplicate()
	for i in range(cl.size() - 1, 0, -1):
		var j := rnd.randi_range(0, i)
		var tmp = cl[i]
		cl[i] = cl[j]
		cl[j] = tmp
	a["clues"] = cl


# --- Místnosti ----------------------------------------------------------------------------

static func fit_set(s: String, kind: String) -> String:
	for _i in 3:
		if (KIND_SETS[kind] as Array).has(s):
			return s
		s = str(SWAP.get(s, "den"))
	return KIND_SETS[kind][0]


static func _rooms(a: Dictionary, t: Dictionary, gen: Dictionary, fights: int, rnd: RandomNumberGenerator) -> void:
	var kind: String = gen["kind"]
	var order: Array = gen["rooms"].duplicate()
	order.sort_custom(func(x, y): return [int(x["depth"]), int(x["center"].x), int(x["center"].y)] < [int(y["depth"]), int(y["center"].x), int(y["center"].y)])
	# Souboje: prostorné místnosti rozložené po cestě k cíli
	var can: Array = order.filter(func(r): return r["role"] == "" and r["cells"].size() >= 18)
	can.sort_custom(func(x, y): return int(x["depth"]) < int(y["depth"]))
	var fight_ids := {}
	for i in mini(fights, can.size()):
		fight_ids[int(can[clampi(int((i + 0.5) * can.size() / float(fights)), 0, can.size() - 1)]["id"])] = true
	for r in can:
		if fight_ids.size() < mini(fights, can.size()):
			fight_ids[int(r["id"])] = true
	var texts: Dictionary = data()["rooms"]
	var clues: Array = a["clues"].duplicate()
	var last := ""
	var used := {}
	var out: Array = []
	var n := 0
	for r in order:
		n += 1
		var set_name := ""
		match str(r["role"]):
			"entry":
				set_name = "entry_" + kind
			"goal":
				set_name = fit_set(str(t["goal_set"]), kind)
			"secret":
				set_name = "treasure"
			_:
				var pool: Array = t["sets"].map(func(s): return fit_set(str(s), kind)).filter(func(s): return s != last and int(used.get(s, 0)) < 2)
				set_name = str(_pick(pool, rnd)) if pool.size() > 0 else fit_set(str(_pick(t["sets"], rnd)), kind)
		last = set_name
		used[set_name] = int(used.get(set_name, 0)) + 1
		var tx: Dictionary = texts.get(set_name, texts["rubble"])
		var names: Array = tx["name"]
		var nm := str(names[(int(used[set_name]) - 1 + rnd.randi()) % names.size()])
		var role := "fight" if fight_ids.has(int(r["id"])) else str(r["role"])
		var room := {"room": int(r["id"]), "n": n, "name": nm, "read_aloud": str(_pick(tx["text"], rnd)), "dm_note": "", "role": role if role != "" else "quiet"}
		if set_name.begins_with("entry_"):
			MapGen.dress(gen, int(r["id"]), {"forest": "glade", "cave": "rubble", "dungeon": "rubble", "ruins": ""}[kind], rnd)
		else:
			MapGen.dress(gen, int(r["id"]), set_name, rnd)
		var notes: Array = []
		match room["role"]:
			"entry":
				notes.append("Tady družina začíná.")
			"secret":
				notes.append(str(data()["secret"]).replace("{dc}", str(dc(a["levels"]))))
			"quiet":
				notes.append(str(_pick(data()["quiet"], rnd)))
		if ["quiet", "fight"].has(room["role"]) and clues.size() > 0 and (rnd.randf() < 0.7 or order.size() - n <= clues.size()):
			notes.append("Stopa: " + str(clues.pop_front()))
		room["dm_note"] = "\n".join(notes)
		if bool(t.get("torches", false)) and ["fight", "goal"].has(room["role"]) and kind != "forest" and kind != "ruins":
			MapGen.add_torches(gen, int(r["id"]), rnd.randi_range(1, 2), rnd)
		out.append(room)
	a["rooms"] = out


static func dc(levels: Array) -> int:
	return 12 + int((avg_level(levels) - 1) / 3)


static func trap_damage(levels: Array, hard: bool) -> String:
	# Zranění pastí podle SRD: úrovně 1–4 5 (1d10) nebo 11 (2d10), 5–10 11 (2d10) nebo 22 (4d10).
	return ("2d10" if hard else "1d10") if avg_level(levels) < 5 else ("4d10" if hard else "2d10")


static func _traps(a: Dictionary, gen: Dictionary, rnd: RandomNumberGenerator) -> void:
	var kind: String = gen["kind"]
	var pool: Array = data()["traps"].filter(func(x): return x["maps"].has(kind))
	var rooms: Array = a["rooms"].filter(func(r): return r["role"] != "entry")
	var want := 1 + (1 if rooms.size() > 5 else 0) + (1 if a["difficulty"] == "hard" else 0)
	var objs: Array = gen["map"]["objects"]
	var taken := {}
	for _i in want * 4:
		if objs.size() >= want or pool.is_empty():
			break
		var room: Dictionary = _pick(rooms, rnd)
		var way := MapGen.approach(gen, int(room["room"]), 8)
		if way.is_empty():
			continue
		var c: Vector2i = way[mini(rnd.randi_range(0, TRAP_CLEAR), way.size() - 1)]
		if taken.has(c) or gen["entry_cells"].has(c) or int(gen["dist"].get(c, 0)) < 5:
			continue
		var tr: Dictionary = pool[rnd.randi() % pool.size()]
		pool.erase(tr)
		taken[c] = true
		var text := str(tr["text"]).replace("{dc}", str(dc(a["levels"]))).replace("{dmg}", trap_damage(a["levels"], a["difficulty"] == "hard")).replace("{cover}", str(data()["covers"][kind]))
		objs.append({"id": "trap%d" % (objs.size() + 1), "kind": "trap", "cell": [c.x, c.y], "hidden": true, "name": str(tr["name"]), "note": "%s: %s" % [tr["name"], text]})
		room["dm_note"] = (str(room["dm_note"]) + "\nPast před místností – %s: %s" % [tr["name"], text]).strip_edges()


# --- Souboje ------------------------------------------------------------------------------

static func group(t: Dictionary, budget: int, max_n: int, level: int, boss: bool, db: ContentDB, rnd: RandomNumberGenerator) -> Array:
	# Skupina nepřátel do rozpočtu XP: případně velitel, pak 1–3 druhy pěšáků. → [monster_id]
	var xp := func(m) -> int: return int(db.monster(m).get("xp", 0))
	var out: Array = []
	var left := budget
	if boss:
		var can: Array = t["bosses"].filter(func(m): return xp.call(m) <= budget * 0.9 and Ability.cr_value(db.monster(m).get("cr", 0)) <= level + 2)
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


static func _fights(a: Dictionary, t: Dictionary, gen: Dictionary, diff: Dictionary, db: ContentDB, rnd: RandomNumberGenerator) -> void:
	var levels: Array = a["levels"]
	var lvl := avg_level(levels)
	var bud := EncounterMath.party_budget(levels)
	var max_n := clampi(levels.size() * 2, 3, 9)
	var out: Array = []
	var i := 0
	for room in a["rooms"]:
		if not ["fight", "goal"].has(room["role"]):
			continue
		var boss: bool = room["role"] == "goal"
		var cat: String = str(diff["boss"]) if boss else str(diff["fights"][i % diff["fights"].size()])
		var ids := group(t, int(bud[cat]), max_n, lvl, boss, db, rnd)
		if ids.is_empty():
			ids = [str(t["grunts"][0])]
		if not boss:
			i += 1
		var sizes: Array = ids.map(func(m): return Creature.size_cells({"size": str(db.monster(m).get("size", "medium"))}))
		var at := MapGen.spots(gen, int(room["room"]), sizes, rnd)
		var mons: Array = []
		var count := {}
		for m in ids:
			count[m] = int(count.get(m, 0)) + 1
		var seen := {}
		var xp := 0
		for k in ids.size():
			if at[k] == null:
				continue
			var md := db.monster(ids[k])
			xp += int(md.get("xp", 0))
			seen[ids[k]] = int(seen.get(ids[k], 0)) + 1
			var nm := str(md.get("name", ids[k])) + (" %d" % int(seen[ids[k]]) if int(count[ids[k]]) > 1 else "")
			if boss and k == 0:
				if a["boss_name"] == "":
					a["boss_name"] = nm
				nm = a["boss_name"]
			mons.append({"monster_id": ids[k], "cell": [at[k].x, at[k].y], "name": nm, "hidden": (not boss or k > 0) and rnd.randf() < float(t.get("hidden", 0.0))})
		var note := ""
		if boss:
			a["boss_text"] = str(a["boss_text"]).replace("{boss}", str(a["boss_name"]))
			note = str(a["boss_text"])
		else:
			note = str(_pick(["Když padne polovina, zbytek ustoupí hlouběji a varuje ostatní.", "Bojují, dokud mají přesilu. Poslední se vzdá nebo uteče.", "Nečekají návštěvu: kdo se přiblíží potichu, má výhodu prvního tahu.",
				"Jeden z nich se po prvním zranění pokusí utéct pro pomoc."], rnd))
		var cat2 := EncounterMath.difficulty(levels, [xp])
		out.append({"name": "%d. %s" % [int(room["n"]), str(room["name"])], "n": int(room["n"]), "room": int(room["room"]), "boss": boss, "monsters": mons, "notes": note, "xp": xp, "label": cat2["label"],
			"party_cells": MapGen.approach(gen, int(room["room"]), maxi(6, levels.size() + 2)).map(func(c): return [c.x, c.y])})
		room["dm_note"] = ("Souboj: %s.\n%s" % [", ".join(names_of(mons, db)), str(room["dm_note"])]).strip_edges()
	a["fights"] = out


static func names_of(mons: Array, db: ContentDB) -> Array:
	# „3× Goblin Warrior, Lžička (Goblin Boss)“
	var count := {}
	var out: Array = []
	for m in mons:
		var nm := str(db.monster(m["monster_id"]).get("name", m["monster_id"]))
		if not str(m["name"]).begins_with(nm):
			out.append("%s (%s)" % [m["name"], nm])
		else:
			count[nm] = int(count.get(nm, 0)) + 1
	for nm in count:
		out.append(("%d× %s" % [count[nm], nm]) if count[nm] > 1 else nm)
	return out


# --- Odměna a oblasti na mapě ---------------------------------------------------------------

static func _reward(a: Dictionary, db: ContentDB, rnd: RandomNumberGenerator) -> void:
	var lvl := avg_level(a["levels"])
	var k: float = {"easy": 0.8, "normal": 1.0, "hard": 1.3}[a["difficulty"]] * {"short": 0.7, "standard": 1.0, "long": 1.5}[a["length"]]
	var gold := int(GOLD[mini(lvl, GOLD.size() - 1)] * a["levels"].size() * k * rnd.randf_range(0.8, 1.2) / 5.0) * 5
	var items: Array = [{"item": "potion_of_healing" if lvl < 5 else "potion_of_greater_healing", "qty": rnd.randi_range(1, 2) + (1 if a["length"] == "long" else 0)}]
	var by := func(rarity: String) -> Array: return db.all("gear").filter(func(g): return str(g.get("rarity", "")) == rarity and g["id"] != "potion_of_poison" and not str(g["id"]).begins_with("potion_of_healing"))
	if lvl >= 2 or a["length"] != "short":
		items.append({"item": str(_pick(by.call("rare" if lvl >= 5 and rnd.randf() < 0.35 else "uncommon"), rnd)["id"]), "qty": 1})
	if a["length"] == "long" or (a["difficulty"] == "hard" and lvl >= 3):
		items.append({"item": str(_pick(by.call("uncommon"), rnd)["id"]), "qty": 1})
	a["reward"] = {"gold": maxi(10, gold), "items": items}


static func _areas(a: Dictionary, gen: Dictionary) -> void:
	for room in a["rooms"]:
		var r: Dictionary = gen["rooms"][int(room["room"])]
		gen["map"]["areas"].append({"id": "area_%d" % int(room["n"]), "name": "%d. %s" % [int(room["n"]), room["name"]], "cells": r["cells"].map(func(c): return [c.x, c.y]),
			"read_aloud": room["read_aloud"], "dm_note": room["dm_note"]})


# --- Uložení ------------------------------------------------------------------------------

static func reward_text(a: Dictionary, db: ContentDB) -> String:
	var parts: Array = ["%d zl." % int(a["reward"]["gold"])]
	for it in a["reward"]["items"]:
		var nm := str(db.get_def("gear", str(it["item"])).get("name", it["item"]))
		parts.append(nm if int(it["qty"]) == 1 else "%d× %s" % [int(it["qty"]), nm])
	return ", ".join(parts)


static func package(a: Dictionary, uid: String, db: ContentDB) -> Dictionary:
	# Zpráva dm.save_adventure: {adventure, map, encounters, wiki}. uid = jedinečná přípona, ať se id netlučou s jinou výpravou.
	var map: Dictionary = a["gen"]["map"].duplicate(true)
	map["id"] = "map_" + uid
	map["name"] = a["title"]
	for ar in map["areas"]:      # úpravy z náhledu
		for room in a["rooms"]:
			if ar["id"] == "area_%d" % int(room["n"]):
				ar["name"] = "%d. %s" % [int(room["n"]), room["name"]]
				ar["read_aloud"] = room["read_aloud"]
				ar["dm_note"] = room["dm_note"]
	var encs: Array = []
	for f in a["fights"]:
		encs.append({"id": "enc_%s_%d" % [uid, int(f["n"])], "name": "%s: %s" % [a["title"], f["name"]], "map_id": map["id"], "monsters": f["monsters"].duplicate(true),
			"party_cells": f["party_cells"], "notes": f["notes"]})
	var npc: Dictionary = a["npc"]
	var q := "wq_" + uid
	var l := "wl_" + uid
	var n := "wn_" + uid
	var wiki: Array = [
		{"id": q, "kind": "quest", "title": a["title"], "body": "%s\n\nÚkol: %s" % [a["hook"], a["goal"]], "dm_note": "Zvrat: %s\n\nHlavní nepřítel: %s\n\nOdměna: %s" % [a["twist"], a["boss_text"], reward_text(a, db)],
			"links": [l, n], "players_know": false, "tags": ["výprava"]},
		{"id": l, "kind": "location", "title": "%s (%s)" % [a["title"], str(a["kind_name"]).to_lower()], "body": str(a["rooms"][0]["read_aloud"]), "dm_note": "", "links": [q], "players_know": false, "tags": ["výprava"]},
		{"id": n, "kind": "npc", "title": "%s, %s" % [npc["name"], npc["occupation"]], "body": "Zadal výpravu „%s“." % a["title"], "dm_note": NpcGen.describe(npc), "links": [q], "players_know": false,
			"tags": ["výprava"], "portrait": str(npc.get("portrait", ""))}]
	var adv := {"id": "adv_" + uid, "map_id": map["id"], "encounter_ids": encs.map(func(e): return e["id"]), "wiki_ids": [q, l, n], "status": "ready"}
	for k in ["title", "theme", "theme_name", "kind", "kind_name", "length", "difficulty", "levels", "hook", "goal", "twist", "boss_name", "boss_text", "npc", "reward"]:
		adv[k] = a[k]
	adv["rooms"] = a["rooms"].map(func(r): return {"n": int(r["n"]), "name": r["name"], "read_aloud": r["read_aloud"], "dm_note": r["dm_note"], "role": r["role"]})
	adv["fights"] = a["fights"].map(func(f): return {"n": int(f["n"]), "encounter_id": "enc_%s_%d" % [uid, int(f["n"])], "xp": int(f["xp"]), "boss": bool(f["boss"])})
	return {"adventure": adv, "map": map, "encounters": encs, "wiki": wiki}
