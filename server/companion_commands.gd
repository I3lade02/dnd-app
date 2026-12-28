# companion_commands.gd – společníci postavy (char.companion): přivolat, vyvolat znovu, poslat pryč a zpátky, propustit.
# Hráč smí jen to, na co má jeho postava kouzlo; DM komukoli cokoli. V souboji přivolává DM (tvor se rovnou postaví na mapu).
class_name CompanionCommands
extends RefCounted


static func handle(r, conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	var ch: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
	if ch.is_empty() or (str(ch.get("owner_user_id", "")) != uid and not is_dm):
		r._err(conn_id, "not_owner", "To není tvoje postava.", rid)
		return
	var fighting: bool = camp.combat.is_active() and camp.combat.has_creature("pc_" + str(ch["id"]))
	if fighting and not is_dm:
		r._err(conn_id, "in_combat", "V souboji společníka přivolá DM.", rid)
		return
	if fighting and camp.pending != null:
		r._err(conn_id, "waiting", "Nejdřív se musí vyřešit výzva.", rid)
		return
	var db: ContentDB = camp.engine.content
	var res := change(ch, db, p, is_dm)
	if not bool(res["ok"]):
		r._err(conn_id, "cannot", str(res["reason"]), rid)
		return
	var g := camp.next_group()
	var out: Dictionary = res["character"]
	var evs: Array = [ItemCommands.save(camp, db, out, str(res["text"]), g)]
	# Kdo zmizel z karty nebo odešel, zmizí i z mapy; kdo přibyl, postaví se vedle pána.
	for k in Companions.list(ch):
		var now := Companions.find(out, str(k["id"]))
		if Companions.present(k) and (now.is_empty() or not Companions.present(now)):
			evs.append_array(_leave(camp, Companions.creature_id(str(ch["id"]), str(k["id"])), g))
	for k2 in Companions.list(out):
		var was := Companions.find(ch, str(k2["id"]))
		if Companions.present(k2) and (was.is_empty() or not Companions.present(was)):
			evs.append_array(_arrive(r, camp, db, out, k2, fighting, g))
	r._commit(camp, evs)
	r._ok(conn_id, rid)


static func change(ch: Dictionary, db: ContentDB, p: Dictionary, is_dm: bool) -> Dictionary:
	# Čistá změna karty: {ok, character, text} nebo {ok: false, reason}.
	var out := ch.duplicate(true)
	var arr: Array = Companions.list(out)
	out["companions"] = arr
	var k := Companions.find(out, str(p.get("companion_id", "")))
	var op := str(p.get("op", ""))
	if op != "add" and k.is_empty():
		return _no("Takového společníka postava nemá.")
	match op:
		"add":
			var kind := str(p.get("kind", ""))
			var mid := str(p.get("monster_id", ""))
			var m := db.monster(mid)
			if m.is_empty() or not Companions.KIND_NAMES.has(kind) or (kind == "steed") != (mid == Companions.STEED):
				return _no("Vyber, koho přivolat.")
			if not is_dm and not Companions.options(ch, db).any(func(o): return o["kind"] == kind and o["monster_id"] == mid):
				return _no("Na to postava nemá kouzlo – požádej DM.")
			# Familiár i oř je vždy jen jeden: nové kouzlo změní podobu toho starého.
			if kind != "ally":
				arr.assign(arr.filter(func(x): return str(x.get("kind", "")) != kind))
			if arr.size() >= Companions.MAX:
				return _no("Víc než %d společníků mít nejde." % Companions.MAX)
			var n := 1
			while arr.any(func(x): return x["id"] == "k%d" % n) or not Companions.find(ch, "k%d" % n).is_empty():
				n += 1
			var nm := clean_name(str(p.get("name", "")), str(m.get("name", mid)))
			var form := str(p.get("form", ""))
			var e := {"id": "k%d" % n, "kind": kind, "monster_id": mid, "name": nm}
			if kind != "ally":
				e["form"] = form if Companions.FORMS.has(form) else ("fey" if kind == "familiar" else "celestial")
			arr.append(e)
			return _yes(out, "přivolává: %s (%s)" % [nm, Companions.KIND_NAMES[kind].to_lower()])
		"restore":
			k.erase("dead")
			k.erase("away")
			k.erase("hp")
			return _yes(out, "znovu vyvolává: %s" % str(k["name"]))
		"away":
			if not Companions.present(k):
				return _no("%s tu není." % str(k["name"]))
			k["away"] = true
			return _yes(out, "posílá pryč: %s" % str(k["name"]))
		"back":
			if bool(k.get("dead", false)):
				return _no("%s zmizel(a) – je potřeba kouzlo seslat znovu." % str(k["name"]))
			k.erase("away")
			return _yes(out, "volá zpátky: %s" % str(k["name"]))
		"rename":
			var old := str(k["name"])
			k["name"] = clean_name(str(p.get("name", "")), old)
			return _yes(out, "" if k["name"] == old else "přejmenovává společníka: %s → %s" % [old, str(k["name"])])
		"remove":
			arr.erase(k)
			return _yes(out, "propouští: %s" % str(k["name"]))
	return _no("Neznámá změna společníka.")


static func clean_name(s: String, fallback: String) -> String:
	var n := s.replace("[", "(").replace("]", ")").strip_edges().left(40)
	return n if n != "" else fallback


static func _yes(ch: Dictionary, text: String) -> Dictionary:
	return {"ok": true, "character": ch, "text": text}


static func _no(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


static func _leave(camp: Campaign, cid: String, g: String) -> Array:
	var evs: Array = []
	if camp.combat.is_active() and camp.combat.has_creature(cid):
		if camp.combat.current_id() == cid:
			var res: Dictionary = camp.engine.resolve(camp.combat, cid, {"type": "end_turn", "_group": g}, camp.dice)
			evs.append_array(camp.record(res["events"]))
		camp.engine.end_concentration(camp.combat, camp.engine.manual(g), cid, "removed")
		evs.append_array(camp.record(camp.engine.take_events()))
		evs.append(camp.emit(EventTypes.COMBATANT_REMOVED, {"creature_id": cid}, "all", g))
	if camp.state.get("explore", {}).get("tokens", {}).has(cid):
		evs.append(camp.emit(Exploration.TOKEN_REMOVED, {"token_id": cid}, "all", g))
	return evs


static func _arrive(r, camp: Campaign, db: ContentDB, ch: Dictionary, k: Dictionary, fighting: bool, g: String) -> Array:
	var evs: Array = []
	if fighting:
		var pos: Array = camp.combat.creature("pc_" + str(ch["id"])).get("pos", [0, 0])
		var res: Dictionary = r.add_combatant(camp, {"companion_of": str(ch["id"]), "companion_id": str(k["id"]), "cell": pos}, g)
		if bool(res["ok"]):
			evs.append_array(res["events"])
	var toks: Dictionary = camp.state.get("explore", {}).get("tokens", {})
	if Exploration.is_active(camp.state) and toks.has("pc_" + str(ch["id"])):
		var taken := {}
		for tid in toks:
			taken[Vector2i(int(toks[tid]["pos"][0]), int(toks[tid]["pos"][1]))] = true
		var tok := Exploration.companion_token(ch, k, db, Exploration.free_near(camp.state, toks["pc_" + str(ch["id"])]["pos"], taken))
		evs.append(camp.emit(Exploration.TOKEN_SET, {"token": tok}, "all", g))
	return evs
