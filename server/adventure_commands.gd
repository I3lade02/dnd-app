# adventure_commands.gd – výpravy: dm.save_adventure uloží naráz mapu, souboje, záznamy wiki a scénář (jedna skupina událostí, nic napůl),
# dm.set_adventure mění stav a texty, dm.delete_adventure uklidí vše, co k výpravě patří, dm.delete_map smaže samotnou mapu.
class_name AdventureCommands
extends RefCounted

const SAVED := "adventure_saved"         # {adventure}
const DELETED := "adventure_deleted"     # {adventure_id}
const EVENT_TYPES := [SAVED, DELETED]
const COMMANDS := ["save_adventure", "set_adventure", "delete_adventure", "delete_map"]
const STATUSES := ["ready", "running", "done"]
const LIKE := {"id": "", "title": "", "theme": "", "theme_name": "", "kind": "", "kind_name": "", "length": "", "difficulty": "", "levels": [0], "hook": "", "goal": "",
	"twist": "", "boss_name": "", "boss_text": "", "status": "", "map_id": "", "encounter_ids": [""], "wiki_ids": [""],
	"npc": {"name": "", "occupation": "", "trait": "", "want": "", "portrait": ""},
	"reward": {"gold": 0, "given": false, "items": [{"item": "", "qty": 1}]},
	"rooms": [{"n": 1, "name": "", "read_aloud": "", "dm_note": "", "role": ""}], "fights": [{"n": 1, "encounter_id": "", "xp": 0, "boss": false}]}


static func apply(s: Dictionary, t: String, d: Dictionary) -> void:
	if not s.has("adventures"):
		s["adventures"] = {}
	match t:
		SAVED:
			s["adventures"][str(d["adventure"]["id"])] = d["adventure"].duplicate(true)
		DELETED:
			s["adventures"].erase(str(d.get("adventure_id", "")))


static func handle(r, conn_id: int, camp: Campaign, uid: String, cmd: String, p: Dictionary, rid: String, g: String) -> Array:
	# Vrátí události k uložení; prázdné = chyba už odešla.
	var advs: Dictionary = camp.state.get("adventures", {})
	match cmd:
		"save_adventure":
			return _save(r, conn_id, camp, uid, p, rid, g)
		"set_adventure":
			var a: Dictionary = advs.get(str(p.get("adventure_id", "")), {})
			if a.is_empty():
				r._err(conn_id, "not_found", "Výprava neexistuje.", rid)
				return []
			var n: Dictionary = a.duplicate(true)
			var ch := clean(p.get("adventure", {}))
			for k in ["title", "hook", "goal", "twist", "boss_text", "rooms", "reward"]:
				if (p.get("adventure", {}) as Dictionary).has(k):
					n[k] = ch[k]
			if STATUSES.has(str(p.get("status", ""))):
				n["status"] = str(p["status"])
			return [camp.emit(SAVED, {"adventure": n}, "dm", g)]
		"delete_adventure":
			var a2: Dictionary = advs.get(str(p.get("adventure_id", "")), {})
			if a2.is_empty():
				r._err(conn_id, "not_found", "Výprava neexistuje.", rid)
				return []
			if in_use(camp, str(a2.get("map_id", ""))):
				r._err(conn_id, "in_use", "Na mapě výpravy se právě hraje. Nejdřív ukonči průzkum nebo souboj.", rid)
				return []
			var evs: Array = []
			for eid in a2.get("encounter_ids", []):
				if camp.state["encounters"].has(str(eid)):
					evs.append(camp.emit(Campaign.ENCOUNTER_DELETED, {"encounter_id": str(eid)}, "dm", g))
			for wid in a2.get("wiki_ids", []):
				if camp.state["wiki"].has(str(wid)) and not bool(camp.state["wiki"][str(wid)].get("players_know", false)):
					evs.append(camp.emit(Campaign.WIKI_DELETED, {"wiki_id": str(wid)}, "dm", g))      # co hráči znají, zůstává
			if camp.state["maps"].has(str(a2.get("map_id", ""))):
				evs.append(camp.emit(Campaign.MAP_DELETED, {"map_id": str(a2["map_id"])}, "all", g))
			evs.append(camp.emit(DELETED, {"adventure_id": str(a2["id"])}, "dm", g))
			return evs
		"delete_map":
			var mid := str(p.get("map_id", ""))
			if not camp.state["maps"].has(mid):
				r._err(conn_id, "not_found", "Mapa neexistuje.", rid)
				return []
			if in_use(camp, mid):
				r._err(conn_id, "in_use", "Na mapě se právě hraje. Nejdřív ukonči průzkum nebo souboj.", rid)
				return []
			var encs: Array = camp.state["encounters"].values().filter(func(e): return str(e.get("map_id", "")) == mid)
			if encs.size() > 0:
				r._err(conn_id, "in_use", "Mapu používají souboje: %s." % ", ".join(encs.map(func(e): return str(e.get("name", "")))), rid)
				return []
			return [camp.emit(Campaign.MAP_DELETED, {"map_id": mid}, "all", g)]
	return []


static func in_use(camp: Campaign, mid: String) -> bool:
	return mid != "" and ((camp.combat.is_active() and str(camp.combat.data.get("map_id", "")) == mid) or str(camp.state.get("explore", {}).get("map_id", "")) == mid)


static func clean(a) -> Dictionary:
	# Jen známé klíče, správné typy a rozumné délky.
	var out: Dictionary = {}
	var x: Dictionary = MessageSchema.like(a, LIKE) if a is Dictionary else {}
	for k in LIKE:
		out[k] = x.get(k, LIKE[k] if not (LIKE[k] is Array) else [])
		if out[k] is String:
			out[k] = str(out[k]).strip_edges().left(4000)
	out["title"] = str(out["title"]).left(120)
	out["levels"] = (a.get("levels", []) if a is Dictionary and a.get("levels") is Array else []).slice(0, 12).filter(func(l): return l is int or l is float).map(func(l): return clampi(int(l), 1, 20))
	out["rooms"] = (out["rooms"] as Array).slice(0, 60).map(func(r): return {"n": int(r.get("n", 1)), "name": str(r.get("name", "")).left(120),
		"read_aloud": str(r.get("read_aloud", "")).left(4000), "dm_note": str(r.get("dm_note", "")).left(4000), "role": str(r.get("role", "")).left(20)})
	out["fights"] = (out["fights"] as Array).slice(0, 30).map(func(f): return {"n": int(f.get("n", 1)), "encounter_id": str(f.get("encounter_id", "")).left(64), "xp": int(f.get("xp", 0)), "boss": bool(f.get("boss", false))})
	var npc: Dictionary = out["npc"]
	out["npc"] = {}
	for k in LIKE["npc"]:
		out["npc"][k] = str(npc.get(k, "")).left(120)
	if out["npc"]["portrait"] != "" and not CharacterBuilder.valid_portrait(out["npc"]["portrait"]):
		out["npc"]["portrait"] = ""
	var rw: Dictionary = out["reward"]
	out["reward"] = {"gold": clampi(int(rw.get("gold", 0)), 0, 1000000), "given": bool(rw.get("given", false)),
		"items": (rw.get("items", []) as Array).slice(0, 40).map(func(i): return {"item": str(i.get("item", "")).left(80), "qty": clampi(int(i.get("qty", 1)), 1, 999)})}
	if not STATUSES.has(str(out["status"])):
		out["status"] = "ready"
	return out


static func _save(r, conn_id: int, camp: Campaign, uid: String, p: Dictionary, rid: String, g: String) -> Array:
	var a := clean(p.get("adventure", {}))
	var re := RegEx.create_from_string("^adv_[a-z0-9_]{1,40}$")
	if re.search(str(a["id"])) == null or a["title"] == "" or camp.state.get("adventures", {}).has(a["id"]):
		r._err(conn_id, "bad_adventure", "Výprava potřebuje název a volné id.", rid)
		return []
	var mr: Dictionary = r.check_map(camp, uid, p.get("map", {}))
	if mr.has("error"):
		r._err(conn_id, str(mr.get("code", "bad_map")), mr["error"], rid)
		return []
	var mp: Dictionary = mr["map"]
	if camp.state["maps"].has(mp["id"]):
		r._err(conn_id, "bad_map", "Mapa s tímhle id už existuje.", rid)
		return []
	a["map_id"] = mp["id"]
	a["encounter_ids"] = []
	a["wiki_ids"] = []
	var encs: Array = []
	for en in p.get("encounters", []):
		var errs := ContentValidator.check_encounter(en, mp, camp.engine.content)
		if str(en.get("map_id", "")) != mp["id"] or camp.state["encounters"].has(str(en.get("id", ""))) or a["encounter_ids"].has(str(en.get("id", ""))):
			errs.append("%s: nepatří k mapě výpravy, nebo už existuje." % str(en.get("name", "")))
		if errs.size() > 0:
			r._err(conn_id, "bad_encounter", "\n".join(errs), rid)
			return []
		encs.append(en)
		a["encounter_ids"].append(str(en["id"]))
	var wikis: Array = []
	for o in p.get("wiki", []):
		var w: Dictionary = r.clean_wiki(o)
		if w.is_empty() or camp.state["wiki"].has(str(w["id"])):
			r._err(conn_id, "bad_wiki", "Záznam wiki musí mít název a volné id.", rid)
			return []
		w["players_know"] = false
		wikis.append(w)
		a["wiki_ids"].append(str(w["id"]))
	var evs: Array = [camp.emit(Campaign.MAP_SAVED, {"map": mp}, "dm", g)]
	for en in encs:
		evs.append(camp.emit(Campaign.ENCOUNTER_SAVED, {"encounter": en}, "dm", g))
	for w in wikis:
		evs.append(camp.emit(Campaign.WIKI_SAVED, {"obj": w}, "dm", g))
	evs.append(camp.emit(SAVED, {"adventure": a}, "dm", g))
	return evs
