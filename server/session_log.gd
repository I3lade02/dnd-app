# session_log.gd – sezení kampaně (kap. 4.9, 7.4): během aktivního sezení server ke každé události připíše malý
# záznam (kdo, co, kolik, skupina událostí) a na konci z nich složí automatické shrnutí: účastníci, souboje,
# poražená monstra, utržená a způsobená zranění, léčení, pády, nalezené předměty a zlato, XP, utracené zdroje,
# seslaná kouzla, postupy na úroveň, prozkoumané mapy, handouty. Vrácené skupiny (undo) se nepočítají.
class_name SessionLog
extends RefCounted

const STARTED := "session_started"     # {session: {id, date, goal, characters, participants, seq_start}}
const ENDED := "session_ended"         # {session_id, seq_end, summary}
const RECAP := "session_recap"         # {session_id, text}
const EVENT_TYPES := [STARTED, ENDED, RECAP]
const MAX_LOG := 20000


static func apply(s: Dictionary, ev: Dictionary) -> void:
	var d: Dictionary = ev.get("data", {})
	if not s.has("sessions"):
		s["sessions"] = {}
	match str(ev.get("type", "")):
		STARTED:
			var ss: Dictionary = d.get("session", {}).duplicate(true)
			ss["log"] = []
			ss["undone"] = []
			s["sessions"][ss["id"]] = ss
			s["active_session"] = ss["id"]
		ENDED:
			var se: Dictionary = s["sessions"].get(str(d.get("session_id", "")), {})
			if not se.is_empty():
				se["seq_end"] = int(d.get("seq_end", 0))
				se["auto_summary"] = d.get("summary", {}).duplicate(true)
				se["ended"] = true
				se.erase("log")
				se.erase("undone")
			s["active_session"] = ""
		RECAP:
			var sr: Dictionary = s["sessions"].get(str(d.get("session_id", "")), {})
			if not sr.is_empty():
				sr["dm_summary"] = str(d.get("text", ""))


static func public_view(sess: Dictionary) -> Dictionary:
	# Bez interního záznamu (log) – ten zůstává na serveru.
	var o := sess.duplicate(true)
	o.erase("log")
	o.erase("undone")
	return o


# --- Sledování událostí během sezení ----------------------------------------------------------------

static func track(s: Dictionary, ev: Dictionary, combat: CombatState) -> void:
	var sid := str(s.get("active_session", ""))
	if sid == "":
		return
	var sess: Dictionary = s.get("sessions", {}).get(sid, {})
	if sess.is_empty() or not sess.has("log"):
		return
	var lg: Array = sess["log"]
	if lg.size() >= MAX_LOG:
		return
	var d: Dictionary = ev.get("data", {})
	var g := str(ev.get("group", ""))
	var t := str(ev.get("type", ""))
	var add := func(kind: String, who: String, v, x: String = ""):
		lg.append({"g": g, "k": kind, "n": who, "v": v, "x": x})
	match t:
		EventTypes.UNDO:
			sess["undone"].append(str(d.get("group", "")))
		EventTypes.COMBAT_STARTED:
			var enc: Dictionary = s.get("encounters", {}).get(str(d.get("encounter_id", "")), {})
			var mp: Dictionary = s.get("maps", {}).get(str(d.get("map_id", "")), {})
			sess["_combat_name"] = str(enc.get("name", mp.get("name", "souboj")))
		EventTypes.COMBAT_ENDED:
			add.call("combat", str(sess.get("_combat_name", "souboj")), int(d.get("rounds", 0)), ", ".join(d.get("defeated", [])))
			for nm in d.get("defeated", []):
				add.call("defeated", _base_name(str(nm)), 1)
		EventTypes.DAMAGE_APPLIED:
			var amt := int(d.get("amount", 0))
			var tgt := combat.creature(str(d.get("target_id", "")))
			var src := combat.creature(str(d.get("source_id", "")))
			if amt > 0 and str(tgt.get("kind", "")) == "pc":
				add.call("dmg_taken", str(tgt.get("name", "")), amt)
			if amt > 0 and str(src.get("kind", "")) == "pc":
				add.call("dmg_dealt", str(src.get("name", "")), amt)
		EventTypes.HEALED:
			var src2 := combat.creature(str(d.get("source_id", "")))
			if int(d.get("amount", 0)) > 0 and str(src2.get("kind", "")) == "pc":
				add.call("healing", str(src2.get("name", "")), int(d["amount"]))
		EventTypes.DROPPED_TO_ZERO:
			var c := combat.creature(str(d.get("creature_id", "")))
			if str(c.get("kind", "")) == "pc":
				add.call("down", str(c.get("name", "")), 1)
		EventTypes.DIED:
			var c2 := combat.creature(str(d.get("creature_id", "")))
			if str(c2.get("kind", "")) == "pc":
				add.call("died", str(c2.get("name", "")), 1)
		EventTypes.SPELL_CAST:
			var c3 := combat.creature(str(d.get("caster_id", "")))
			if str(c3.get("kind", "")) == "pc":
				add.call("spell", str(c3.get("name", "")), 1, str(d.get("name", "")))
		EventTypes.RESOURCE_SPENT:
			var c4 := combat.creature(str(d.get("creature_id", "")))
			if str(c4.get("kind", "")) == "pc":
				add.call("res", str(c4.get("name", "")), int(d.get("amount", 1)), str(d.get("resource", "")))
		Campaign.XP_AWARDED:
			for chid in d.get("after", {}):
				add.call("xp", _char_name(s, str(chid)), int(d.get("amount", 0)))
		Campaign.ITEM_GIVEN:
			var nm2 := _char_name(s, str(d.get("char_id", "")))
			if str(d.get("item", "")) != "":
				add.call("item", nm2, int(d.get("qty", 1)), str(d.get("item_name", d.get("item", ""))))
			if int(d.get("gold", 0)) != 0:
				add.call("gold", nm2, int(d["gold"]))
		Campaign.CHARACTER_SAVED:
			var gn: Dictionary = d.get("gain", {})
			var nm3 := str(d.get("character", {}).get("name", ""))
			if str(gn.get("item", "")) != "":
				add.call("item", nm3, int(gn.get("qty", 1)), str(gn.get("item_name", gn["item"])))
			if absi(int(gn.get("cp", 0))) >= 100:
				add.call("gold", nm3, int(int(gn["cp"]) / 100))
		Campaign.CHARACTER_LEVELED:
			add.call("level", str(d.get("name", "")), int(d.get("level", 0)))
		Campaign.REST_TAKEN:
			add.call("rest", "", 1, str(d.get("kind", "")))
		WestMarches.SAFETY_SET:
			if not bool(d.get("safe", true)):
				add.call("unsafe", str(d.get("name", "")), 1, str(d.get("where", "")))
		Campaign.ROLL_REQUEST_RESULT:
			add.call("check", str(d.get("char_name", "")), int(d.get("total", 0)), str(d.get("label", "")))
		Exploration.STARTED:
			add.call("explore", str(d.get("map_name", "")), 1)
		Exploration.HANDOUT_SENT:
			var ho: Dictionary = d.get("handout", {})
			if str(ho.get("to", "")) == "":
				add.call("handout", str(ho.get("title", "")), 1)


static func _char_name(s: Dictionary, chid: String) -> String:
	return str(s.get("characters", {}).get(chid, {}).get("name", chid))


static func _base_name(n: String) -> String:
	# „Goblin 3“ → „Goblin“ (pro počty poražených).
	var parts := n.split(" ")
	if parts.size() > 1 and parts[parts.size() - 1].is_valid_int():
		parts.remove_at(parts.size() - 1)
	return " ".join(parts)


# --- Shrnutí -------------------------------------------------------------------------------------

static func summarize(sess: Dictionary) -> Dictionary:
	var undone: Array = sess.get("undone", [])
	var sums := {}      # kind -> {name -> total}
	var combats: Array = []
	var items: Array = []
	var spells := {}    # name -> {spell -> count}
	var res := {}       # name -> {resource -> amount}
	var levels: Array = []
	var explored: Array = []
	var handouts: Array = []
	var checks: Array = []
	var rests: Array = []
	var unsafe: Array = []
	for e in sess.get("log", []):
		if undone.has(str(e.get("g", ""))):
			continue
		var k := str(e.get("k", ""))
		var n := str(e.get("n", ""))
		match k:
			"combat":
				combats.append({"name": n, "rounds": int(e["v"]), "defeated": str(e.get("x", ""))})
			"item":
				items.append({"who": n, "qty": int(e["v"]), "item": str(e.get("x", ""))})
			"spell":
				if not spells.has(n):
					spells[n] = {}
				spells[n][e["x"]] = int(spells[n].get(e["x"], 0)) + 1
			"res":
				if not res.has(n):
					res[n] = {}
				res[n][e["x"]] = int(res[n].get(e["x"], 0)) + int(e["v"])
			"level":
				levels.append({"who": n, "level": int(e["v"])})
			"explore":
				if not explored.has(n):
					explored.append(n)
			"handout":
				handouts.append(n)
			"check":
				checks.append({"who": n, "total": int(e["v"]), "label": str(e.get("x", ""))})
			"rest":
				rests.append(str(e.get("x", "")))
			"unsafe":
				unsafe.append({"who": n, "where": str(e.get("x", ""))})
			_:
				if not sums.has(k):
					sums[k] = {}
				sums[k][n] = int(sums[k].get(n, 0)) + int(e.get("v", 0))
	return {"combats": combats, "defeated": sums.get("defeated", {}), "damage_taken": sums.get("dmg_taken", {}),
		"damage_dealt": sums.get("dmg_dealt", {}), "healing": sums.get("healing", {}), "downs": sums.get("down", {}),
		"deaths": sums.get("died", {}).keys(), "xp": sums.get("xp", {}), "gold": sums.get("gold", {}), "items": items,
		"spells": spells, "resources": res, "level_ups": levels, "explored": explored, "handouts": handouts,
		"checks": checks.slice(maxi(0, checks.size() - 12)), "rests": rests, "unsafe": unsafe}


static func summary_text(sess: Dictionary, chars: Dictionary = {}) -> String:
	# Čitelné shrnutí (česky) pro deník party a pro DM jako základ recapu.
	var sm: Dictionary = sess.get("auto_summary", {})
	var lines: Array = []
	var names: Array = []
	for chid in sess.get("characters", []):
		names.append(str(chars.get(chid, {}).get("name", chid)))
	if names.size() > 0:
		lines.append("Výprava: " + ", ".join(names))
	if str(sess.get("goal", "")) != "":
		lines.append("Cíl: " + str(sess["goal"]))
	if sm.get("explored", []).size() > 0:
		lines.append("Prozkoumáno: " + ", ".join(sm["explored"]))
	for c in sm.get("combats", []):
		lines.append("Souboj: %s (%d kol)%s" % [str(c.get("name", "")), int(c.get("rounds", 0)),
			(" – poraženi: " + str(c["defeated"])) if str(c.get("defeated", "")) != "" else ""])
	var df: Dictionary = sm.get("defeated", {})
	if df.size() > 0:
		lines.append("Poražená monstra: " + _counts(df))
	if sm.get("damage_dealt", {}).size() > 0:
		lines.append("Způsobená zranění: " + _pairs(sm["damage_dealt"]))
	if sm.get("damage_taken", {}).size() > 0:
		lines.append("Utržená zranění: " + _pairs(sm["damage_taken"]))
	if sm.get("healing", {}).size() > 0:
		lines.append("Léčení: " + _pairs(sm["healing"]))
	if sm.get("downs", {}).size() > 0:
		lines.append("V bezvědomí: " + _counts(sm["downs"]))
	if sm.get("deaths", []).size() > 0:
		lines.append("Padli: " + ", ".join(sm["deaths"]))
	var it: Array = []
	for i in sm.get("items", []):
		it.append("%s%s (%s)" % [str(i.get("item", "")), (" ×%d" % int(i["qty"])) if int(i.get("qty", 1)) > 1 else "", str(i.get("who", ""))])
	if it.size() > 0:
		lines.append("Předměty: " + ", ".join(it))
	if sm.get("gold", {}).size() > 0:
		lines.append("Zlaťáky: " + _pairs(sm["gold"]))
	if sm.get("xp", {}).size() > 0:
		lines.append("XP: " + _pairs(sm["xp"]))
	for lv in sm.get("level_ups", []):
		lines.append("%s postupuje na úroveň %d" % [str(lv.get("who", "")), int(lv.get("level", 0))])
	var sp: Array = []
	for who in sm.get("spells", {}):
		sp.append("%s: %s" % [who, _counts(sm["spells"][who])])
	if sp.size() > 0:
		lines.append("Kouzla: " + "; ".join(sp))
	var rs: Array = []
	for who2 in sm.get("resources", {}):
		rs.append("%s: %s" % [who2, _counts(sm["resources"][who2])])
	if rs.size() > 0:
		lines.append("Utracené zdroje: " + "; ".join(rs))
	if sm.get("rests", []).size() > 0:
		lines.append("Odpočinky: " + ", ".join(sm["rests"].map(func(r): return "dlouhý" if r == "long_rest" else "krátký")))
	if sm.get("handouts", []).size() > 0:
		lines.append("Handouty: " + ", ".join(sm["handouts"]))
	for u in sm.get("unsafe", []):
		lines.append("Mimo bezpečí zůstává: %s%s" % [str(u.get("who", "")), (" (" + str(u["where"]) + ")") if str(u.get("where", "")) != "" else ""])
	return "\n".join(lines)


static func _pairs(d: Dictionary) -> String:
	var out: Array = []
	for k in d:
		out.append("%s %d" % [k, int(d[k])])
	return ", ".join(out)


static func _counts(d: Dictionary) -> String:
	var out: Array = []
	for k in d:
		out.append(("%s ×%d" % [k, int(d[k])]) if int(d[k]) > 1 else str(k))
	return ", ".join(out)
