# visibility.gd – filtrování stavu a událostí podle role (kap. 3.6). Server posílá hráči jen to, co smí vidět:
# - HP monster jen jako hp_status (unhurt/hurt/bloodied/down), žádné AC ani statblok,
# - u cizích postav jen souhrn (HP, stavy), detaily (inventář, kouzla, zdroje) jen vlastník a DM,
# - mapa jen v odkrytých buňkách, skryté dveře jako zeď, pasti a poznámky DM vůbec,
# - skryté tokeny a tokeny v mlze se neposílají, skryté hody jako „DM hází za plentou“.
class_name Visibility
extends RefCounted

const MONSTER_SECRET_KEYS := ["hp", "hp_max", "hp_max_bonus", "temp_hp", "ac", "ac_mage_armor", "abilities", "save_bonus", "skill_bonus",
	"skill_prof", "attacks", "spells", "slots", "resources", "free_casts", "features", "traits_text", "bonus_actions",
	"stealth", "cr", "xp", "initiative_bonus", "resist", "vuln", "immune", "cond_immune", "spellcasting", "pb",
	"masteries", "sneak_dice", "concentration", "monster_id", "level", "class_levels"]
const PC_PRIVATE_KEYS := ["abilities", "save_bonus", "skill_bonus", "skill_prof", "attacks", "spells", "slots", "resources",
	"free_casts", "features", "spellcasting", "masteries", "sneak_dice", "stealth", "bonus_actions", "traits_text"]
const CHAR_SUMMARY_KEYS := ["id", "name", "class", "species", "background", "level", "owner_user_id", "approved", "hp",
	"token_color", "description", "lineage", "dead", "conditions", "safety", "portrait"]


static func hp_status(hp: int, hp_max: int) -> String:
	if hp <= 0:
		return "down"
	if hp >= hp_max:
		return "unhurt"
	if hp * 2 > hp_max:
		return "hurt"
	return "bloodied"


static func vis_allows(vis: String, user_id: String, is_dm: bool) -> bool:
	if vis == "" or vis == "all":
		return true
	if is_dm:
		return true
	if vis == "dm":
		return false
	if vis.begins_with("player:"):
		return vis.substr(7) == user_id
	if vis.begins_with("dm+player:"):
		return vis.substr(10) == user_id
	return false


# --- Mlha a mapa ----------------------------------------------------------------------

static func revealed_set(fog: Dictionary) -> Dictionary:
	var out := {}
	for c in fog.get("revealed", []):
		out[Vector2i(int(c[0]), int(c[1]))] = true
	return out


static func fog_active(fog: Dictionary) -> bool:
	return bool(fog.get("enabled", false))


static func filter_map(m: Dictionary, fog: Dictionary) -> Dictionary:
	# Mapa pro hráče: neodkryté buňky prázdné, skryté dveře jako zeď, bez pastí, oblastí a poznámek.
	var out := {"id": m.get("id", ""), "name": m.get("name", ""), "width": m.get("width", 0), "height": m.get("height", 0),
		"cell_ft": m.get("cell_ft", 5)}
	var w := int(m.get("width", 0))
	var h := int(m.get("height", 0))
	var layers: Dictionary = m.get("layers", {})
	var fl: Array = layers.get("floor", [])
	var wl: Array = layers.get("walls", [])
	var active := fog_active(fog)
	var rev := revealed_set(fog)
	var nfl: Array = []
	var nwl: Array = []
	for y in h:
		var rf: Array = []
		var rw: Array = []
		for x in w:
			var seen := not active or rev.has(Vector2i(x, y))
			rf.append(str(fl[y][x]) if seen and y < fl.size() and x < fl[y].size() else "unknown")
			rw.append(bool(wl[y][x]) if seen and y < wl.size() and x < wl[y].size() else false)
		nfl.append(rf)
		nwl.append(rw)
	var objs: Array = []
	for o in layers.get("objects", []):
		var c: Array = o.get("cell", [0, 0])
		var seen2 := not active or rev.has(Vector2i(int(c[0]), int(c[1])))
		if not seen2:
			continue
		match str(o.get("kind", "")):
			"door":
				if bool(o.get("secret", false)) and str(o.get("state", "closed")) != "open":
					nwl[int(c[1])][int(c[0])] = true
					continue
				objs.append({"id": o["id"], "kind": "door", "cell": c, "state": o.get("state", "closed"), "locked": bool(o.get("locked", false))})
			"trap":
				if not bool(o.get("hidden", true)):
					objs.append({"id": o["id"], "kind": "trap", "cell": c})
			_:
				if not bool(o.get("hidden", false)):
					var oc: Dictionary = o.duplicate(true)
					oc.erase("note")
					objs.append(oc)
	out["layers"] = {"floor": nfl, "walls": nwl, "objects": objs}
	out["fog"] = {"enabled": active, "revealed": fog.get("revealed", []) if active else []}
	return out


static func filter_grid(grid: Dictionary, fog: Dictionary) -> Dictionary:
	# Mřížka souboje pro hráče: buňky v mlze = zeď (neznámé), skryté zavřené dveře = zeď.
	var g: Dictionary = grid.duplicate(true)
	var w := int(g.get("w", 1))
	var doors: Dictionary = {}
	for did in g.get("doors", {}):
		var d: Dictionary = g["doors"][did]
		if bool(d.get("secret", false)) and not bool(d.get("open", false)):
			var c: Array = d.get("cell", [0, 0])
			g["walls"][int(c[1]) * w + int(c[0])] = 1
		else:
			var dc: Dictionary = d.duplicate()
			dc.erase("secret")
			doors[did] = dc
	g["doors"] = doors
	if fog_active(fog):
		var rev := revealed_set(fog)
		var mask: Array = []
		var h := int(g.get("h", 1))
		for y in h:
			for x in w:
				var seen := rev.has(Vector2i(x, y))
				mask.append(1 if seen else 0)
				if not seen:
					g["walls"][y * w + x] = 1
					g["difficult"][y * w + x] = 0
		g["fog_mask"] = mask
		for did in doors.keys():
			var c2: Array = doors[did].get("cell", [0, 0])
			if not rev.has(Vector2i(int(c2[0]), int(c2[1]))):
				doors.erase(did)
	return g


# --- Souboj ---------------------------------------------------------------------------

static func creature_visible(c: Dictionary, fog: Dictionary) -> bool:
	if bool(c.get("hidden", false)):
		return false
	if c.get("kind", "") == "pc":
		return true
	if not fog_active(fog):
		return true
	var rev := revealed_set(fog)
	for cell in Creature.footprint(c):
		if rev.has(cell):
			return true
	return false


static func filter_creature(c: Dictionary, user_id: String) -> Dictionary:
	var out: Dictionary = c.duplicate(true)
	if str(c.get("controller", "")) == user_id:
		return out
	if c.get("kind", "") == "pc":
		for k in PC_PRIVATE_KEYS:
			out.erase(k)
		return out
	out["hp_status"] = hp_status(int(c.get("hp", 0)), int(c.get("hp_max", 1)))
	for k in MONSTER_SECRET_KEYS:
		out.erase(k)
	var turn: Dictionary = out.get("turn", {})
	out["turn"] = {"reaction": turn.get("reaction", 1)}
	var effs: Array = []
	for e in out.get("effects", []):
		effs.append({"eid": e.get("eid", 0), "kind": e.get("kind", ""), "name": e.get("name", "")})
	out["effects"] = effs
	return out


static func filter_combat(cd: Dictionary, fog: Dictionary, user_id: String, is_dm: bool) -> Dictionary:
	var st := CombatState.new(cd)
	if is_dm:
		var full: Dictionary = cd.duplicate(true)
		full["current_id"] = st.current_id() if st.is_active() else ""
		return full
	var out := {"id": cd.get("id", ""), "active": cd.get("active", false), "round": cd.get("round", 0),
		"turn_id": cd.get("turn_id", 0), "map_id": cd.get("map_id", ""), "settings": cd.get("settings", {}).duplicate(true)}
	var creatures := {}
	for cid in cd.get("creatures", {}):
		var c: Dictionary = cd["creatures"][cid]
		if creature_visible(c, fog):
			creatures[cid] = filter_creature(c, user_id)
	out["creatures"] = creatures
	var order: Array = []
	var init := {}
	for cid in cd.get("order", []):
		if creatures.has(cid):
			order.append(cid)
			init[cid] = cd.get("initiative", {}).get(cid, 0)
	out["order"] = order
	out["initiative"] = init
	var cur := st.current_id() if st.is_active() else ""
	out["current_id"] = cur if creatures.has(cur) else ("?" if cur != "" else "")
	out["turn_index"] = order.find(cur)
	out["grid"] = filter_grid(cd.get("grid", {}), fog)
	out["physical"] = {user_id: cd.get("physical", {}).get(user_id, false)}
	out["oa_pref"] = {user_id: cd.get("oa_pref", {}).get(user_id, "ask")}
	return out


# --- Kampaň ---------------------------------------------------------------------------

static func filter_character(ch: Dictionary, user_id: String, is_dm: bool) -> Dictionary:
	if is_dm or str(ch.get("owner_user_id", "")) == user_id:
		return ch.duplicate(true)
	var out := {}
	for k in CHAR_SUMMARY_KEYS:
		if ch.has(k):
			out[k] = ch[k]
	return out.duplicate(true)


static func filter_campaign(s: Dictionary, user_id: String, is_dm: bool) -> Dictionary:
	if is_dm:
		var dm_out := s.duplicate(true)
		dm_out["sessions"] = sessions_view(s, true)
		dm_out.merge(WestMarches.view(s, user_id, true), true)
		return dm_out
	var out := {"id": s.get("id", ""), "name": s.get("name", ""), "description": s.get("description", ""),
		"dm": s.get("dm", ""), "members": s.get("members", {}).duplicate(true), "settings": s.get("settings", {}).duplicate(true)}
	var chars := {}
	for cid in s.get("characters", {}):
		var ch: Dictionary = s["characters"][cid]
		var own := str(ch.get("owner_user_id", "")) == user_id
		if own or bool(ch.get("approved", false)):
			chars[cid] = filter_character(ch, user_id, false)
	out["characters"] = chars
	var maps := {}
	for mid in s.get("maps", {}):
		var fog: Dictionary = s.get("fog", {}).get(mid, s["maps"][mid].get("fog", {}))
		maps[mid] = filter_map(s["maps"][mid], fog)
	out["maps"] = maps
	var wiki := {}
	for wid in s.get("wiki", {}):
		if bool(s["wiki"][wid].get("players_know", false)):
			wiki[wid] = filter_wiki(s["wiki"][wid], s.get("wiki", {}))
	out["wiki"] = wiki
	out["prefs"] = {user_id: s.get("prefs", {}).get(user_id, {}).duplicate(true)}
	var hb: Dictionary = {}
	for k in s.get("homebrew", {}):
		if k != "monsters":
			hb[k] = s["homebrew"][k].duplicate(true)
	out["homebrew"] = hb
	var rr := {}
	for rid in s.get("roll_requests", {}):
		var r: Dictionary = s["roll_requests"][rid]
		if str(r.get("user_id", "")) == user_id:
			var r2 := r.duplicate(true)
			r2.erase("dc")
			rr[rid] = r2
	out["roll_requests"] = rr
	var hos := {}
	for hid in s.get("handouts", {}):
		var ho: Dictionary = s["handouts"][hid]
		if str(ho.get("to", "")) == "" or str(ho.get("to", "")) == user_id:
			hos[hid] = ho.duplicate(true)
	out["handouts"] = hos
	out["sessions"] = sessions_view(s, false)
	out["active_session"] = str(s.get("active_session", ""))
	out.merge(WestMarches.view(s, user_id, false), true)
	return out


static func filter_wiki(o: Dictionary, wiki: Dictionary) -> Dictionary:
	# Hráč nevidí poznámku DM, statblok ani odkazy na záznamy, které nezná.
	var w := o.duplicate(true)
	w.erase("dm_note")
	w.erase("statblock_id")
	w["links"] = (o.get("links", []) as Array).filter(func(l): return bool(wiki.get(str(l), {}).get("players_know", false)))
	return w


static func sessions_view(s: Dictionary, is_dm: bool) -> Dictionary:
	# Sezení bez interního záznamu; DM u probíhajícího sezení vidí průběžné shrnutí.
	var out := {}
	for sid in s.get("sessions", {}):
		var ss: Dictionary = s["sessions"][sid]
		var v := SessionLog.public_view(ss)
		if is_dm and ss.has("log"):
			v["live_summary"] = SessionLog.summarize(ss)
		out[sid] = v
	return out


static func fog_of(s: Dictionary, map_id: String) -> Dictionary:
	if s.get("fog", {}).has(map_id):
		return s["fog"][map_id]
	return s.get("maps", {}).get(map_id, {}).get("fog", {"enabled": false})


# --- Události -------------------------------------------------------------------------

static func filter_event(ev: Dictionary, user_id: String, is_dm: bool, cd: Dictionary, s: Dictionary) -> Dictionary:
	# Vrátí upravenou kopii události, nebo {} pokud ji uživatel nemá dostat.
	if not vis_allows(str(ev.get("vis", "all")), user_id, is_dm):
		return {}
	if is_dm:
		return ev
	var t: String = ev.get("type", "")
	var d: Dictionary = ev.get("data", {})
	if Exploration.EVENT_TYPES.has(t):
		return Exploration.filter_event(ev, user_id, s)
	if WestMarches.EVENT_TYPES.has(t):
		return WestMarches.filter_event(ev, user_id, s)
	var out: Dictionary = ev.duplicate(true)
	var od: Dictionary = out["data"]
	var creatures: Dictionary = cd.get("creatures", {})
	var fog := fog_of(s, str(cd.get("map_id", "")))
	# Události týkající se neviditelného tvora hráč nedostane.
	for key in ["creature_id", "attacker_id", "roller_id", "caster_id"]:
		var cid := str(d.get(key, ""))
		if cid != "" and creatures.has(cid) and not creature_visible(creatures[cid], fog):
			if t == EventTypes.ROLL:
				return _hidden_roll(ev)
			return {}
	var tid := str(d.get("target_id", ""))
	if tid != "" and creatures.has(tid) and not creature_visible(creatures[tid], fog):
		return {}
	match t:
		EventTypes.COMBAT_STARTED:
			out["data"] = {"combat_id": d.get("combat_id", ""), "map_id": d.get("map_id", "")}
		EventTypes.COMBATANT_ADDED:
			var cr: Dictionary = d.get("creature", {})
			if not creature_visible(cr, fog):
				return {}
			od["creature"] = filter_creature(cr, user_id)
		EventTypes.ROLL:
			if bool(d.get("hidden", false)):
				return _hidden_roll(ev)
			if creatures.has(tid) and creatures[tid].get("kind", "") != "pc":
				od.erase("ac")
		EventTypes.HP_MAX_CHANGED:
			if creatures.has(tid) and _hp_secret(creatures[tid], user_id):
				out["data"] = {"target_id": tid, "reason": d.get("reason", "")}
		EventTypes.DAMAGE_APPLIED, EventTypes.HEALED, EventTypes.TEMP_HP_SET:
			if creatures.has(tid) and _hp_secret(creatures[tid], user_id):
				var hm := int(creatures[tid].get("hp_max", 1))
				od["hp_status"] = hp_status(int(d.get("hp_after", creatures[tid].get("hp", 0))), hm)
				for k in ["hp_before", "hp_after", "temp_before", "temp_after", "amount_raw", "hp_max"]:
					od.erase(k)
			var src := str(d.get("source_id", ""))
			if src != "" and creatures.has(src) and not creature_visible(creatures[src], fog):
				od.erase("source_id")
		EventTypes.DM_OVERRIDE:
			if creatures.has(tid) and _hp_secret(creatures[tid], user_id):
				out["data"] = {"what": d.get("what", ""), "target_id": tid}
		EventTypes.SPELL_CAST:
			# Ani podle střel a záblesku oblasti nelze zjistit, co je v mlze.
			od["targets"] = d.get("targets", []).filter(func(id):
				return creatures.has(id) and creature_visible(creatures[id], fog))
			if fog_active(fog):
				var seen := revealed_set(fog)
				od["area"] = d.get("area", []).filter(func(cell): return seen.has(Vector2i(cell[0], cell[1])))
				var point = d.get("point")
				if point is Array and point.size() == 2 and not seen.has(Vector2i(point[0], point[1])):
					od.erase("point")
		EventTypes.SAVE_RESOLVED, EventTypes.CHECK_RESOLVED:
			var cid2 := str(d.get("creature_id", ""))
			if creatures.has(cid2) and _hp_secret(creatures[cid2], user_id):
				od.erase("total")
		EventTypes.EFFECT_ADDED:
			if creatures.has(tid) and _hp_secret(creatures[tid], user_id):
				var eff: Dictionary = d.get("effect", {})
				out["data"] = {"target_id": tid, "effect": {"eid": eff.get("eid", 0), "kind": eff.get("kind", ""), "name": eff.get("name", "")}}
		EventTypes.ATTACK_RESOLVED:
			# Součet už je ve veřejném hodu. U skrytého by ho výsledek útoku prozradil.
			od.erase("total")
			if creatures.has(tid) and _hp_secret(creatures[tid], user_id):
				od.erase("ac")
		Campaign.CHARACTER_SAVED:
			od["character"] = filter_character(d.get("character", {}), user_id, false)
		Campaign.ROLL_REQUESTED:
			if od.has("req"):
				var rq: Dictionary = od["req"].duplicate(true)
				rq.erase("dc")
				od["req"] = rq
		Campaign.ROLL_REQUEST_RESULT:
			od.erase("dc")
			if not bool(s.get("settings", {}).get("publish_dc_results", true)):
				od.erase("success")
		Campaign.INVITE_CREATED, Campaign.INVITE_REVOKED, Campaign.MAP_SAVED, Campaign.ENCOUNTER_SAVED, Campaign.ENCOUNTER_DELETED, Campaign.FOG_CHANGED:
			return {}
		Campaign.WIKI_SAVED:
			if not bool(d.get("obj", {}).get("players_know", false)):
				return {}
			od["obj"] = filter_wiki(d["obj"], s.get("wiki", {}))
		Campaign.PREFS_SET:
			if str(d.get("user_id", "")) != user_id:
				return {}
		Campaign.CHARACTERS_SYNCED, Campaign.REST_TAKEN:
			var chs := {}
			for cid3 in d.get("characters", {}):
				chs[cid3] = filter_character(d["characters"][cid3], user_id, false)
			od["characters"] = chs
		Campaign.HIDDEN_ROLL:
			return _hidden_roll(ev)
	return out


static func _hp_secret(c: Dictionary, user_id: String) -> bool:
	# Přesné HP hráči vidí u postav (družina) a u tvorů, které sami ovládají.
	return c.get("kind", "") != "pc" and str(c.get("controller", "")) != user_id


static func _hidden_roll(ev: Dictionary) -> Dictionary:
	var d: Dictionary = ev.get("data", {})
	return {"seq": ev.get("seq", 0), "ts": ev.get("ts", 0), "group": ev.get("group", ""), "type": EventTypes.ROLL,
		"vis": "all", "data": {"hidden": true, "kind": d.get("kind", "other"), "label": "DM hází za plentou",
		"roll_id": d.get("roll_id", "")}}
