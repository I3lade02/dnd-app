# auto_driver.gd – autopilot na serveru: kdy hraje appka místo DM, tempo kroků, odpovědi na výzvy monster a příkazy dm.autoplay a dm.set_autopilot.
# Rozhodnutí dělá rules/autopilot.gd, akce pak jde úplně stejnou cestou jako od DM (ověření, log, vrácení). Nastavení žije jen po dobu souboje
# v paměti (Campaign.auto…), trvalé je jen „všechna monstra“ v nastavení kampaně (settings.autopilot).
class_name AutoDriver
extends RefCounted

const COMMANDS := ["autoplay", "set_autopilot"]
const FIRST_MS := 700       # nadechnutí na začátku tahu
const MAX_STEPS := 14


static func reset(camp: Campaign) -> void:
	camp.auto = {}
	camp.auto_turn = {}
	camp.auto_hold = -1
	camp.auto_at = 0


static func tactic_of(camp: Campaign, cid: String) -> String:
	# Jak tvora hraje appka; "" = hraje ho DM.
	var c := camp.combat.creature(cid)
	if c.is_empty() or str(c.get("controller", "dm")) != "dm":
		return ""
	var t := str(camp.auto.get(cid, ""))
	if t != "":
		return "" if t == "off" else t
	return "auto" if bool(camp.state.get("settings", {}).get("autopilot", false)) and str(c.get("side", "")) == "enemy" and str(c.get("kind", "")) != "pc" else ""


static func wants(camp: Campaign) -> Dictionary:
	# Má teď hrát appka? {cid, tactic}, nebo {}.
	if not camp.combat.is_active():
		return {}
	var cid := camp.combat.current_id()
	var c := camp.combat.creature(cid)
	if c.is_empty() or str(c.get("controller", "dm")) != "dm":
		return {}
	var turn := camp.combat.turn_id()
	var tactic := ""
	if int(camp.auto_turn.get("turn_id", -1)) == turn and str(camp.auto_turn.get("cid", "")) == cid:
		tactic = str(camp.auto_turn["tactic"])
	elif camp.auto_hold != turn:
		tactic = tactic_of(camp, cid)
	if tactic == "" or not camp.combat.enemies_of(c).any(func(e): return Creature.is_active(e)):
		return {}      # není s kým bojovat: dál rozhodne DM
	return {"cid": cid, "tactic": tactic}


static func view(camp: Campaign) -> Dictionary:
	var on := {}
	for cid in camp.combat.creature_ids():
		var t := tactic_of(camp, cid)
		if t != "":
			on[cid] = t
	return {"all": bool(camp.state.get("settings", {}).get("autopilot", false)), "on": on, "playing": str(wants(camp).get("cid", "")),
		"held": camp.auto_hold == camp.combat.turn_id() and on.has(camp.combat.current_id())}


static func settle(camp: Campaign, r: Dictionary) -> Dictionary:
	# Výzvy pro tvory na autopilota (příležitostný útok, Parry…) appka rovnou zodpoví.
	var evs: Array = r["events"].duplicate()
	var guard := 0
	while r["pending"] != null and guard < 20:
		guard += 1
		var pr: Dictionary = r["pending"].prompt
		var who := str(pr.get("creature_id", ""))
		if str(pr.get("to", "")) != "dm" or (tactic_of(camp, who) == "" and str(wants(camp).get("cid", "")) != who):
			break
		var ans := Autopilot.answer(camp.engine, camp.combat, pr)
		if ans.is_empty():
			break
		r = camp.engine.resume(camp.combat, r["pending"], ans, camp.dice)
		evs.append_array(r["events"])
	return {"events": evs, "pending": r["pending"]}


static func touched(core, camp: Campaign, events: Array) -> void:
	# Po každé změně: další krok až po přehrání animací.
	camp.auto_at = 0 if camp.pending != null or wants(camp).is_empty() else core.now_ms() + Autopilot.pace(events)


static func tick(r, camp: Campaign) -> void:
	if not camp.combat.is_active() or camp.pending != null:
		return
	var w := wants(camp)
	if w.is_empty():
		camp.auto_at = 0
		return
	if camp.auto_at == 0:
		camp.auto_at = r.core.now_ms() + FIRST_MS
	elif r.core.now_ms() >= camp.auto_at and r.core.connected_users(camp).has(str(camp.state.get("dm", ""))):
		step(r, camp)


static func step(r, camp: Campaign) -> void:
	# Jeden krok tahu (pohyb, útok, konec tahu…). Bez DM u stolu se nehraje (viz tick).
	var w := wants(camp)
	if w.is_empty() or camp.pending != null:
		return
	camp.auto_at = 0
	var turn := camp.combat.turn_id()
	if int(camp.auto_steps.get("turn_id", -1)) != turn:
		camp.auto_steps = {"turn_id": turn, "n": 0}
	camp.auto_steps["n"] += 1
	var a := Autopilot.next(camp.engine, camp.combat, w["cid"], w["tactic"]) if int(camp.auto_steps["n"]) <= MAX_STEPS else {"type": "end_turn"}
	if not bool(camp.engine.validate(camp.combat, Autopilot.DM, w["cid"], a)["ok"]):
		a = {"type": "end_turn"}
	r.perform(camp, "auto", w["cid"], a)


static func handle(r, conn_id: int, camp: Campaign, cmd: String, p: Dictionary, rid: String, g: String) -> void:
	var tactic := str(p.get("tactic", "auto"))
	if not Autopilot.TACTICS.has(tactic):
		tactic = "auto"
	var evs: Array = []
	match cmd:
		"autoplay":
			# Zahraj (zbytek) tahu za mě / on: false = přebírám zpátky.
			var cid := camp.combat.current_id()
			if str(camp.combat.creature(cid).get("controller", "dm")) != "dm":
				r._err(conn_id, "bad_target", "Na tahu je postava hráče.", rid)
				return
			if bool(p.get("on", true)):
				camp.auto_hold = -1
				camp.auto_steps = {}
				camp.auto_turn = {"turn_id": camp.combat.turn_id(), "cid": cid, "tactic": tactic}
				if wants(camp).is_empty():
					r._err(conn_id, "no_target", "Není na koho útočit.", rid)
					return
			else:
				camp.auto_turn = {}
				camp.auto_hold = camp.combat.turn_id()
		"set_autopilot":
			if bool(p.get("all", false)):
				camp.auto = {}
				evs.append(camp.emit(Campaign.CAMPAIGN_SETTING, {"key": "autopilot", "value": bool(p.get("on", true))}, "dm", g))
			for cid in p.get("creature_ids", []):
				if camp.combat.has_creature(str(cid)) and str(camp.combat.creature(str(cid)).get("controller", "dm")) == "dm":
					camp.auto[str(cid)] = tactic if bool(p.get("on", true)) else "off"
			if bool(p.get("on", true)):
				camp.auto_hold = -1
	r._commit(camp, evs)
	r._ok(conn_id, rid)
