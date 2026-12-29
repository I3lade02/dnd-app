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
	"masteries", "sneak_dice", "concentration", "monster_id", "level", "class_levels", "darkvision", "blindsight", "truesight",
	"multiattack", "recharge", "parry", "regeneration", "senses", "shape", "shape_orig",
	"at_will", "cast_at", "quick", "absorb", "hit_back", "stench", "end_aura", "gaze", "legendary"]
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
# Pohled hráče (sight): {active, mode, visible: {Vector2i: true}, explored: {Vector2i: true}}.
# visible = co družina vidí teď (tokeny monster jen tam), explored = co už někdy viděla (mapa, zdi, dveře).
# Režim „manual“: obojí = buňky odkryté DM. Režim „dynamic“ počítá Vision z pozic postav (kap. 6).

static func revealed_set(fog: Dictionary) -> Dictionary:
	return CellMask.from_list(fog.get("revealed", []))


static func fog_active(fog: Dictionary) -> bool:
	if fog.has("active"):
		return bool(fog["active"])
	return bool(fog.get("enabled", false))


static func sight_of(fog: Dictionary) -> Dictionary:
	# Pohled z uloženého stavu mlhy (bez výpočtu výhledu): visible = odkryté, explored = odkryté + prozkoumané.
	if fog.has("visible") and fog["visible"] is Dictionary:
		return fog
	var rev := revealed_set(fog)
	var ex := rev.duplicate()
	ex.merge(CellMask.from_list(fog.get("explored", [])), true)
	var vis := rev
	if str(fog.get("mode", "manual")) == "dynamic":
		vis = CellMask.from_list(fog.get("visible_now", []))
		vis.merge(rev, true)
	return {"active": fog_active(fog), "mode": str(fog.get("mode", "manual")), "visible": vis, "explored": ex,
		"levels": fog.get("levels", PackedByteArray())}


static func _wall_known(wd: Dictionary, explored: Dictionary) -> bool:
	# Zeď hráč dostane, když sousedí s prozkoumaným políčkem (body po půl políčka a políčka kolem nich –
	# i dveře vedoucí středem políčka jsou vidět z prozkoumané strany).
	var a := MapData.pt(wd.get("a", [0, 0]))
	var b := MapData.pt(wd.get("b", [0, 0]))
	var n := maxi(1, int(ceil(a.distance_to(b) * 2.0)))
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		for o in [Vector2(-0.6, -0.01), Vector2(0.6, -0.01), Vector2(-0.6, 0.01), Vector2(0.6, 0.01),
				Vector2(-0.01, -0.6), Vector2(0.01, -0.6), Vector2(-0.01, 0.6), Vector2(0.01, 0.6)]:
			var q: Vector2 = p + o
			if explored.has(Vector2i(floori(q.x), floori(q.y))):
				return true
	return false


static func player_walls(walls: Array, sight: Dictionary) -> Array:
	# Zdi pro hráče: tajné dveře (zavřené) jako obyčejná zeď bez id, ostatní zdi s neutrálním id, dveře se stavem;
	# s mlhou jen zdi u prozkoumaných políček.
	var out: Array = []
	var active := fog_active(sight)
	var ex: Dictionary = sight.get("explored", {})
	var n := 0
	for wd in walls:
		if active and not _wall_known(wd, ex):
			continue
		n += 1
		var kind := str(wd.get("kind", "wall"))
		var st := str(wd.get("state", "closed"))
		if kind == "secret_door":
			if st == "open":
				kind = "door"
			else:
				out.append({"id": "x%d" % n, "a": wd.get("a", [0, 0]), "b": wd.get("b", [0, 0]), "kind": "wall"})
				continue
		if kind == "door":
			out.append({"id": str(wd.get("id", "")), "a": wd.get("a", [0, 0]), "b": wd.get("b", [0, 0]), "kind": "door", "state": st})
		else:
			out.append({"id": "x%d" % n, "a": wd.get("a", [0, 0]), "b": wd.get("b", [0, 0]), "kind": kind})
	return out


static func player_regions(regions: Dictionary, sight: Dictionary) -> Dictionary:
	var out := MapData.empty_regions()
	out.erase("hazard")
	var active := fog_active(sight)
	var ex: Dictionary = sight.get("explored", {})
	for k in ["difficult", "water", "blocked"]:
		for c in regions.get(k, []):
			if not active or ex.has(Vector2i(int(c[0]), int(c[1]))):
				out[k].append(c)
	return out


static func filter_map(m: Dictionary, fog: Dictionary) -> Dictionary:
	# Mapa pro hráče: podklad a mřížka, zdi a terén jen u prozkoumaných políček, tajné dveře jako zeď,
	# bez pastí (kromě odhalených), oblastí, spawnů a poznámek.
	var nm := MapData.normalize(m) if not MapData.is_v2(m) else m
	var sight := sight_of(fog)
	var active := fog_active(sight)
	var ex: Dictionary = sight.get("explored", {})
	var out := {"id": nm.get("id", ""), "name": nm.get("name", ""), "version": MapData.VERSION, "cell_ft": nm.get("cell_ft", 5),
		"background": nm.get("background"), "blank": (nm.get("blank", {}) as Dictionary).duplicate(true),
		"grid": (nm.get("grid", {}) as Dictionary).duplicate(true)}
	out["walls"] = player_walls(nm.get("walls", []), sight)
	out["regions"] = player_regions(nm.get("regions", {}), sight)
	var objs: Array = []
	for o in nm.get("objects", []):
		var c: Array = o.get("cell", [0, 0])
		if active and not ex.has(Vector2i(int(c[0]), int(c[1]))):
			continue
		match str(o.get("kind", "")):
			"trap":
				if not bool(o.get("hidden", true)):
					objs.append({"id": o["id"], "kind": "trap", "cell": c})
			_:
				if not bool(o.get("hidden", false)):
					var oc: Dictionary = o.duplicate(true)
					oc.erase("note")
					objs.append(oc)
	out["objects"] = objs
	out["vision"] = {"mode": str(sight.get("mode", "manual")), "enabled": active,
		"explored": MapData.cells_to_array(ex) if active else [], "revealed": []}
	return out


static func filter_grid(grid: Dictionary, fog: Dictionary) -> Dictionary:
	# Mřížka souboje / průzkumu pro hráče: zdi a terén jako u mapy; mlha jako bitové masky (neprozkoumaná
	# políčka jsou pro náhled cesty nepřístupná – TacticalGrid.from_data).
	var g0 := MapMigration.normalize_grid(grid)
	var sight := sight_of(fog)
	var w := int(g0.get("w", 1))
	var h := int(g0.get("h", 1))
	var g := {"version": MapData.VERSION, "w": w, "h": h, "walls": player_walls(g0.get("walls", []), sight),
		"regions": player_regions(g0.get("regions", {}), sight)}
	if fog_active(sight):
		g["fog"] = {"active": true, "mode": str(sight.get("mode", "manual")),
			"explored": CellMask.encode(sight.get("explored", {}), w, h), "visible": CellMask.encode(sight.get("visible", {}), w, h)}
	var lv: PackedByteArray = sight.get("levels", PackedByteArray())
	if not lv.is_empty():
		g["light"] = LightMap.player_masks(lv, sight.get("visible", {}), not fog_active(sight), g0.get("light", {}), w, h)
	elif str(g0.get("light", {}).get("ambient", "")) == "sun":
		g["light"] = {"ambient": "sun", "sources": []}
	return g


# --- Souboj ---------------------------------------------------------------------------

static func creature_visible(c: Dictionary, fog: Dictionary) -> bool:
	if bool(c.get("hidden", false)):
		return false
	if is_open(c):
		return true
	var sight := sight_of(fog)
	if not fog_active(sight):
		return true
	var vis: Dictionary = sight.get("visible", {})
	for cell in Creature.footprint(c):
		if vis.has(cell):
			return true
	return false


static func filter_creature(c: Dictionary, user_id: String) -> Dictionary:
	var out: Dictionary = c.duplicate(true)
	if str(c.get("controller", "")) == user_id:
		return out
	if is_open(c):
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


static func filter_combat(cd: Dictionary, fog0: Dictionary, user_id: String, is_dm: bool) -> Dictionary:
	var fog := sight_of(fog0)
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
			# Kdo na tvorovi jede, vede ho – potřebuje vidět jeho tah a možnosti.
			var led := c.has("rider") and str(cd["creatures"].get(str(c["rider"]), {}).get("controller", "")) == user_id
			creatures[cid] = c.duplicate(true) if led else filter_creature(c, user_id)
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
	# Oblasti kouzel: jen části na prozkoumaných políčkách (mlhu a tmu je vidět zvenku, i když dovnitř ne).
	var zones := {}
	for zid in cd.get("zones", {}):
		var z: Dictionary = cd["zones"][zid].duplicate(true)
		if fog_active(fog):
			var ex: Dictionary = fog.get("explored", {})
			z["cells"] = (z["cells"] as Array).filter(func(c): return ex.has(Vector2i(int(c[0]), int(c[1]))))
		if z["cells"].size() > 0:
			if not creatures.has(str(z.get("source_id", ""))):
				z["source_id"] = ""
			zones[zid] = z
	out["zones"] = zones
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
		maps[mid] = filter_map(s["maps"][mid], player_sight(s, mid, user_id))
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
	out.merge(TradeCommands.view(s), true)
	out.merge(TravelCommands.view(s), true)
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


static func player_sight(s: Dictionary, map_id: String, user_id: String, cd: Dictionary = {}) -> Dictionary:
	# Co hráč na mapě vidí teď a co už je prozkoumané (s výpočtem výhledu v režimu „dynamic“).
	return Vision.sight_for(s, map_id, user_id, cd)


static func fog_of(s: Dictionary, map_id: String) -> Dictionary:
	# Stav mlhy mapy: režim z mapy (vision.mode), odkryté a prozkoumané buňky z kampaně (nebo výchozí z mapy).
	var m: Dictionary = s.get("maps", {}).get(map_id, {})
	var v: Dictionary = m.get("vision", {})
	if v.is_empty() and m.has("fog"):
		v = {"mode": "manual", "enabled": bool(m["fog"].get("enabled", false)), "revealed": m["fog"].get("revealed", [])}
	var out := {"mode": str(v.get("mode", "manual")), "enabled": bool(v.get("enabled", false)),
		"revealed": v.get("revealed", []), "explored": v.get("explored", [])}
	var f: Dictionary = s.get("fog", {}).get(map_id, {})
	for k in ["enabled", "revealed", "explored"]:
		if f.has(k):
			out[k] = f[k]
	return out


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
	var fog := player_sight(s, str(cd.get("map_id", "")), user_id, cd)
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
		EventTypes.ZONE_ADDED:
			out["data"] = {"zone": {"id": d["zone"]["id"], "name": d["zone"]["name"]}}
		EventTypes.COMBAT_ENDED:
			od.erase("monster_ids")
		EventTypes.COMBAT_STARTED:
			out["data"] = {"combat_id": d.get("combat_id", ""), "map_id": d.get("map_id", "")}
		EventTypes.MOVED:
			# Cizí tvor: z cesty jen políčka ve výhledu (poslední = kde stojí, ten je vidět, jinak by událost nepřišla).
			var mc: Dictionary = creatures.get(str(d.get("creature_id", "")), {})
			if fog_active(fog) and not is_open(mc) and str(mc.get("controller", "")) != user_id:
				var seen2: Dictionary = sight_of(fog).get("visible", {})
				var path: Array = d.get("path", [])
				var kept: Array = []
				for i in path.size():
					var pc: Array = path[i]
					if i == path.size() - 1 or seen2.has(Vector2i(int(pc[0]), int(pc[1]))):
						kept.append(pc)
				od["path"] = kept
		EventTypes.COMBATANT_ADDED:
			var cr: Dictionary = d.get("creature", {})
			if not creature_visible(cr, fog):
				return {}
			od["creature"] = filter_creature(cr, user_id)
		EventTypes.ROLL:
			if bool(d.get("hidden", false)):
				return _hidden_roll(ev)
			if creatures.has(tid) and not is_open(creatures[tid]):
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
		EventTypes.SHAPE_CHANGED:
			# Proměna monstra: jméno a portrét ano, statistiky a původní podoba ne.
			var sc := str(d.get("creature_id", ""))
			if creatures.has(sc) and _hp_secret(creatures[sc], user_id):
				out["data"] = {"creature_id": sc, "form": d.get("form", ""), "name": d.get("name", ""),
					"look": {"name": creatures[sc].get("name", ""), "portrait": creatures[sc].get("portrait", "")}}
		EventTypes.DM_OVERRIDE:
			if creatures.has(tid) and _hp_secret(creatures[tid], user_id):
				out["data"] = {"what": d.get("what", ""), "target_id": tid}
		EventTypes.SPELL_CAST:
			# Ani podle střel a záblesku oblasti nelze zjistit, co je v mlze.
			od["targets"] = d.get("targets", []).filter(func(id):
				return creatures.has(id) and creature_visible(creatures[id], fog))
			if fog_active(fog):
				var seen: Dictionary = sight_of(fog).get("visible", {})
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


static func is_open(c: Dictionary) -> bool:
	# Postavy a jejich společníci: družina o nich ví totéž co o sobě navzájem.
	return c.get("kind", "") == "pc" or c.has("companion_of")


static func _hp_secret(c: Dictionary, user_id: String) -> bool:
	# Přesné HP hráči vidí u postav (družina) a u tvorů, které sami ovládají.
	return not is_open(c) and str(c.get("controller", "")) != user_id


static func _hidden_roll(ev: Dictionary) -> Dictionary:
	var d: Dictionary = ev.get("data", {})
	return {"seq": ev.get("seq", 0), "ts": ev.get("ts", 0), "group": ev.get("group", ""), "type": EventTypes.ROLL,
		"vis": "all", "data": {"hidden": true, "kind": d.get("kind", "other"), "label": "DM hází za plentou",
		"roll_id": d.get("roll_id", "")}}
