# travel_commands.gd – herní čas, cestování a účinky delší než souboj na serveru. Pravidla jsou v rules/travel.gd a rules/lasting.gd.
# DM: dm.pass_time, dm.set_travel, dm.travel_go, dm.travel_camp, dm.roll_weather, dm.add_lasting, dm.remove_lasting. Hráč: char.lasting (ukončí svoje kouzlo).
class_name TravelCommands
extends RefCounted

const TIME := "time_passed"            # {clock, minutes, text}
const SET := "travel_set"              # {fields: {…}}
const STAGE := "travel_stage"          # {miles, hours, terrain, weather, arrived, clock} – jen do logu
const EVENT_TYPES := [TIME, SET, STAGE]
const COMMANDS := ["pass_time", "set_travel", "travel_go", "travel_camp", "roll_weather", "add_lasting", "remove_lasting"]
const MAX_MINUTES := 60 * 24 * 60      # nejvýš 60 dní najednou
const TRAIL_MAX := 2000


static func apply(s: Dictionary, t: String, d: Dictionary) -> void:
	match t:
		TIME:
			s["clock"] = int(d["clock"])
		SET:
			if not s.has("travel"):
				s["travel"] = Travel.blank()
			for k in d.get("fields", {}):
				s["travel"][k] = d["fields"][k].duplicate(true) if d["fields"][k] is Array or d["fields"][k] is Dictionary else d["fields"][k]


static func clock_of(s: Dictionary) -> int:
	return int(s.get("clock", Lasting.START))


static func travel_of(s: Dictionary) -> Dictionary:
	var out := Travel.blank()
	out.merge(s.get("travel", {}), true)
	return out


static func view(s: Dictionary) -> Dictionary:
	# Hráč vidí čas, počasí a kudy se šlo; hody a setkání jen DM.
	var t := travel_of(s)
	var out := {}
	for k in ["pos", "pace", "climate", "season", "boat", "miles", "trail", "weather", "stage"]:
		out[k] = t[k].duplicate(true) if t[k] is Array or t[k] is Dictionary else t[k]
	return {"clock": clock_of(s), "travel": out}


static func on_road(s: Dictionary) -> bool:
	# Je družina venku na mapě světa (ne v bezpečné osadě)? Jen tehdy se hlídá jídlo a noc.
	var pos: Array = travel_of(s)["pos"]
	if pos.size() < 2:
		return false
	return not s.get("world", {}).get("pins", {}).values().any(func(p): return bool(p.get("safe", false)) and TacticalGrid.v2i(p.get("cell", [-1, -1])) == TacticalGrid.v2i(pos))


# --- Čas --------------------------------------------------------------------------------------

static func pass_time(camp: Campaign, minutes: int, text: String, g: String) -> Array:
	var s := camp.state
	var before := clock_of(s)
	var now := before + maxi(0, minutes)
	var evs: Array = [camp.emit(TIME, {"clock": now, "minutes": minutes, "text": text}, "all", g)]
	evs.append_array(expire(camp, now, g))
	if now / Lasting.DAY != before / Lasting.DAY and (travel_of(s)["pos"] as Array).size() == 2:
		var t := travel_of(s)
		var f := {"weather": Travel.roll_weather(str(t["climate"]), str(t["season"]), camp.dice)}
		f["dry"] = int(t["dry"]) + now / Lasting.DAY - before / Lasting.DAY if str(t["climate"]) == "arid" and on_road(s) else 0
		evs.append(camp.emit(SET, {"fields": f}, "dm", g))
	return evs


static func expire(camp: Campaign, now: int, g: String) -> Array:
	# Komu co vypršelo. Kdo je zrovna v souboji, má účinky na tvorovi – vyřeší se po něm.
	var evs: Array = []
	for id in camp.state["characters"].keys():
		var ch: Dictionary = camp.state["characters"][id]
		if Lasting.list(ch).is_empty() or (camp.combat.is_active() and camp.combat.has_creature("pc_" + str(id))):
			continue
		var c := ch.duplicate(true)
		var notes := Lasting.pass_time(c, now, camp.dice)
		if not notes.is_empty():
			evs.append(ItemCommands.save(camp, camp.engine.content, c, "– " + ", ".join(notes), g))
	return evs


static func after_rest(camp: Campaign, long_rest: bool, ids: Array, g: String) -> Array:
	# Odpočinek posune čas; na cestě se přitom sní den zásob.
	var evs: Array = []
	var s := camp.state
	if long_rest and on_road(s):
		var t := travel_of(s)
		var who: Array = (ids if ids.size() > 0 else TradeCommands.party(s)).filter(func(i): return s["characters"].has(str(i)) and not bool(s["characters"][str(i)].get("dead", false)))
		var chars := {}
		for i in who:
			chars[str(i)] = s["characters"][str(i)].duplicate(true)
		var fed := Travel.feed(chars, chars.keys(), int(t.get("found", 0)), int(t["dry"]))
		for i in chars:
			Travel.tire(chars[i], int(fed["tired"].get(i, 0)))
			if chars[i] != s["characters"][i]:
				evs.append(ItemCommands.save(camp, camp.engine.content, chars[i], "– vyčerpání z hladu nebo žízně" if fed["tired"].has(i) else "", g))
		var rep: Dictionary = t["report"].duplicate(true)
		rep["lines"] = rep.get("lines", []) + fed["lines"]
		evs.append(camp.emit(SET, {"fields": {"stage": 0.0, "found": 0, "night": false, "report": rep}}, "dm", g))
	elif long_rest and s.has("travel"):
		evs.append(camp.emit(SET, {"fields": {"stage": 0.0, "found": 0, "night": false, "dry": 0}}, "dm", g))
	evs.append_array(pass_time(camp, 480 if long_rest else 60, "", g))
	return evs


# --- Příkazy DM -------------------------------------------------------------------------------

static func handle_dm(r, conn_id: int, camp: Campaign, cmd: String, p: Dictionary, rid: String, g: String) -> Array:
	# Vrátí události k uložení; prázdné = chyba už odešla.
	var s := camp.state
	match cmd:
		"pass_time":
			var m := int(p.get("amount", 0))
			if m <= 0 or m > MAX_MINUTES:
				r._err(conn_id, "bad_input", "Čas jde posunout o 1 minutu až 60 dní.", rid)
				return []
			return pass_time(camp, m, str(p.get("text", "")).left(200), g)
		"set_travel":
			var f := _clean(camp, p.get("travel", {}))
			if p.get("cell") is Array:
				var c := TacticalGrid.v2i(p["cell"])
				if Travel.terrain_at(s.get("world", {}), c.x, c.y) == "":
					r._err(conn_id, "bad_cell", "To je mimo mapu světa.", rid)
					return []
				f["pos"] = [c.x, c.y]
				f["trail"] = _trail(travel_of(s)["trail"], [[c.x, c.y]])
				if (travel_of(s)["weather"] as Dictionary).is_empty():
					f["weather"] = Travel.roll_weather(str(f.get("climate", travel_of(s)["climate"])), str(f.get("season", travel_of(s)["season"])), camp.dice)
			if f.is_empty():
				r._err(conn_id, "bad_input", "Není co změnit.", rid)
				return []
			return [camp.emit(SET, {"fields": f}, "dm", g)]
		"roll_weather":
			var t := travel_of(s)
			return [camp.emit(SET, {"fields": {"weather": Travel.roll_weather(str(t["climate"]), str(t["season"]), camp.dice)}}, "dm", g)]
		"travel_go":
			return _go(r, conn_id, camp, p, rid, g)
		"travel_camp":
			return _camp(r, conn_id, camp, rid, g)
		"add_lasting":
			var ch: Dictionary = s["characters"].get(str(p.get("char_id", "")), {})
			var nm := str(p.get("name", "")).strip_edges().left(80)
			var cond := str(p.get("condition", ""))
			if ch.is_empty() or nm == "" or (cond != "" and not Conditions.ALL.has(cond)):
				r._err(conn_id, "bad_input", "Vyber postavu a napiš, co ji postihlo.", rid)
				return []
			if camp.combat.is_active() and camp.combat.has_creature("pc_" + str(ch["id"])):
				r._err(conn_id, "in_combat", "Postava je v souboji. Stav jí dej přímo tam, dlouhodobý účinek až potom.", rid)
				return []
			var c2 := ch.duplicate(true)
			var mins := clampi(int(p.get("amount", -1)), Lasting.REST, MAX_MINUTES)
			Lasting.add(c2, {"id": "", "name": nm, "kind": "curse" if str(p.get("kind", "")) == "curse" else "note", "spell_id": "", "until": mins if mins < 0 else clock_of(s) + maxi(1, mins),
				"conc": "", "mine": false, "effects": [], "conditions": [{"id": cond, "source": "", "ends": {}}] if cond != "" else [], "text": str(p.get("text", "")).left(500)})
			return [ItemCommands.save(camp, camp.engine.content, c2, "nese: %s" % nm, g)]
		"remove_lasting":
			return _end_lasting(r, conn_id, camp, p, rid, g)
	return []


static func _clean(camp: Campaign, raw) -> Dictionary:
	var out := {}
	if not (raw is Dictionary):
		return out
	for pair in [["pace", Travel.PACES], ["climate", Travel.CLIMATES], ["season", Travel.SEASONS]]:
		if pair[1].has(str(raw.get(pair[0], ""))):
			out[pair[0]] = str(raw[pair[0]])
	if raw.has("boat") and raw["boat"] is bool:
		out["boat"] = raw["boat"]
	if raw.get("miles") is int or raw.get("miles") is float:
		out["miles"] = clampf(float(raw["miles"]), 0.5, 60.0)
	if raw.has("report") and raw["report"] == null or str(raw.get("clear", "")) == "event":
		var rep: Dictionary = travel_of(camp.state)["report"].duplicate(true)
		rep.erase("event")
		out["report"] = rep
	return out


static func _trail(old: Array, add: Array) -> Array:
	var out := old.duplicate(true)
	var seen := {}
	for c in out:
		seen[TacticalGrid.v2i(c)] = true
	for c in add:
		if not seen.has(TacticalGrid.v2i(c)) and out.size() < TRAIL_MAX:
			seen[TacticalGrid.v2i(c)] = true
			out.append([int(c[0]), int(c[1])])
	return out


static func members(camp: Campaign) -> Array:
	# Družina pro hody na cestě.
	var db: ContentDB = camp.engine.content
	return TradeCommands.party(camp.state).map(func(id):
		var ch: Dictionary = camp.state["characters"][id]
		var d := CharacterBuilder.derive(ch, db)
		var ex := 0
		for x in ch.get("conditions", []):
			if x is Dictionary and str(x.get("id", "")) == "exhaustion":
				ex = int(x.get("level", 1))
		var worn := ""
		for it in ch.get("inventory", []):
			if bool(it.get("equipped", false)):
				worn += str(db.armor(str(it["item"])).get("category", ""))
		return {"id": id, "name": str(ch["name"]), "level": int(d["level"]), "survival": int(d["skills"]["survival"]) - 2 * ex, "con_save": int(d["saves"]["con"]) - 2 * ex,
			"speed": int(d["speed"]) - 5 * ex, "armor": worn.contains("medium") or worn.contains("heavy")})


static func _go(r, conn_id: int, camp: Campaign, p: Dictionary, rid: String, g: String) -> Array:
	var s := camp.state
	var t := travel_of(s)
	var party := members(camp)
	if camp.combat.is_active() or (t["pos"] as Array).size() < 2 or party.is_empty():
		r._err(conn_id, "cannot", "Nejdřív dohrajte souboj." if camp.combat.is_active() else ("Postav družinu na mapu světa." if party.size() > 0 else "Není koho poslat na cestu."), rid)
		return []
	if not (p.get("to") is Array):
		r._err(conn_id, "bad_cell", "Vyber na mapě cíl.", rid)
		return []
	var to := TacticalGrid.v2i(p["to"])
	var slow: bool = party.any(func(m): return int(m["speed"]) <= 15)
	var way := Travel.route(s.get("world", {}), TacticalGrid.v2i(t["pos"]), to, str(t["pace"]), bool(t["boat"]), float(t["miles"]), slow)
	if way.is_empty() or way["path"].is_empty():
		r._err(conn_id, "no_route", "Tam se pěšky nedostanou. Přes vodu potřebují loď.", rid)
		return []
	var hours := clampf(float(int(p.get("amount", 8))), 1.0, 16.0)
	var res := Travel.stage(s["world"], t, way["path"], hours, clock_of(s), party, p.get("char_ids", []), camp.dice, camp.engine.content)
	var evs: Array = []
	for id in res["tired"]:
		var c: Dictionary = s["characters"][id].duplicate(true)
		Travel.tire(c, int(res["tired"][id]))
		evs.append(ItemCommands.save(camp, camp.engine.content, c, "je vyčerpanější (stupeň +%d)" % int(res["tired"][id]), g))
	var food: int = res["food"].values().reduce(func(a, b): return a + b, 0)
	var pos: Array = res["cells"].back() if res["cells"].size() > 0 else t["pos"]
	evs.append(camp.emit(SET, {"fields": {"pos": pos, "trail": _trail(t["trail"], res["cells"]), "stage": float(t["stage"]) + float(res["hours"]), "found": int(t.get("found", 0)) + food,
		"goal": [] if res["arrived"] else [to.x, to.y],
		"report": {"lines": res["lines"], "event": res["event"], "hours": res["hours"], "miles": res["miles"], "arrived": res["arrived"], "lost": res["lost"]}}}, "dm", g))
	evs.append_array(pass_time(camp, roundi(float(res["hours"]) * 60.0), "", g))
	var pin := {}
	for x in s["world"].get("pins", {}).values():
		if res["arrived"] and TacticalGrid.v2i(x.get("cell", [-1, -1])) == to:
			pin = x
	if not pin.is_empty() and not bool(pin.get("revealed", false)):
		evs.append(camp.emit(WestMarches.PIN_REVEALED, {"pin_id": pin["id"], "revealed": true, "name": str(pin.get("name", ""))}, "all", g))
	var here := Travel.terrain_at(s["world"], int(pos[0]), int(pos[1]))
	evs.append(camp.emit(STAGE, {"miles": roundi(float(res["miles"])), "hours": float(res["hours"]), "terrain": str(Travel.terrain(here)["name"]), "weather": Travel.weather_text(travel_of(s)["weather"]),
		"arrived": str(pin.get("name", "")) if res["arrived"] else "", "clock": clock_of(s)}, "all", g))
	return evs


static func _camp(r, conn_id: int, camp: Campaign, rid: String, g: String) -> Array:
	# Tábor: v noci může někdo přijít (jednou za noc), jinak dlouhý odpočinek.
	var s := camp.state
	var t := travel_of(s)
	var party := members(camp)
	if camp.combat.is_active() or party.is_empty():
		r._err(conn_id, "cannot", "Teď se tábořit nedá.", rid)
		return []
	if on_road(s) and not bool(t.get("night", false)):
		var tr := Travel.terrain_at(s["world"], int(t["pos"][0]), int(t["pos"][1]))
		var night := clock_of(s) - clock_of(s) % Lasting.DAY + (Lasting.DAY if clock_of(s) % Lasting.DAY > 300 else 0)      # nejbližší půlnoc
		var ev := Travel.encounter_check(tr, str(t["climate"]), night, party.size(), party.map(func(m): return int(m["level"])), camp.dice, camp.engine.content)
		if not ev.is_empty():
			var wait := camp.dice.roll_die(6) * 45
			var evs: Array = [camp.emit(SET, {"fields": {"night": true, "report": {"lines": ["Noční hlídka: něco se děje. Odpočinek se přerušil, po vyřešení se utáboř znovu."], "event": ev}}}, "dm", g)]
			evs.append_array(pass_time(camp, wait, "Tábor, první hlídka", g))
			return evs
	var ids: Array = party.map(func(m): return m["id"])
	var out: Array = [camp.emit(SET, {"fields": {"report": {"lines": ["Noc proběhla v klidu."]}}}, "dm", g),
		camp.emit(Campaign.REST_TAKEN, {"kind": "long_rest", "characters": r.rest_result(camp, true, ids)}, "all", g)]
	out.append_array(after_rest(camp, true, ids, g))
	return out


static func _end_lasting(r, conn_id: int, camp: Campaign, p: Dictionary, rid: String, g: String) -> Array:
	var chars: Dictionary = camp.state["characters"]
	var cid := str(p.get("char_id", ""))
	if camp.combat.is_active() and camp.combat.has_creature("pc_" + cid):
		r._err(conn_id, "in_combat", "V souboji se účinky ruší přímo tam.", rid)
		return []
	var what: Array = Lasting.list(chars.get(cid, {})).filter(func(x): return str(x["id"]) == str(p.get("id", "")))
	if what.is_empty():
		r._err(conn_id, "not_found", "Tenhle účinek už netrvá.", rid)
		return []
	var evs: Array = []
	var changed := Lasting.remove(chars, cid, str(p["id"]))
	for id in changed:
		evs.append(ItemCommands.save(camp, camp.engine.content, changed[id], "– končí %s" % str(what[0]["name"]) if id == cid else "", g))
	return evs


static func end_own(r, conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	# Hráč může kdykoli ukončit kouzlo na svojí postavě (kletbu a poznámku DM ne).
	var ch: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
	if ch.is_empty() or (str(ch.get("owner_user_id", "")) != uid and not is_dm):
		r._err(conn_id, "not_owner", "To není tvoje postava.", rid)
		return
	if not is_dm and Lasting.list(ch).any(func(x): return str(x["id"]) == str(p.get("id", "")) and str(x["kind"]) != "spell"):
		r._err(conn_id, "cannot", "Tohle samo nezmizí. Zeptej se DM.", rid)
		return
	var evs := _end_lasting(r, conn_id, camp, p, rid, camp.next_group())
	if evs.is_empty():
		return
	r._commit(camp, evs)
	r._ok(conn_id, rid)
