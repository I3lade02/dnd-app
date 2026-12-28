# exploration.gd – režim průzkumu (kap. 7.2): mapa s tokeny postav a NPC mimo souboj, volný pohyb bez tahů
# (cesta jen přes odkryté/prozkoumané políčka, zdi a zavřené dveře ji nepustí), DM může pohyb hráčů zamknout. Handouty (text všem
# nebo jednomu hráči) a „text k přečtení“ z oblasti mapy. Čisté funkce nad stavem kampaně; události vyrábí router.
class_name Exploration
extends RefCounted

const STARTED := "explore_started"            # {map_id, tokens}
const ENDED := "explore_ended"
const TOKEN_MOVED := "explore_token_moved"    # {token_id, from, to, path}
const TOKEN_SET := "explore_token_set"        # {token} – přidání / úprava (NPC, skrytí)
const TOKEN_REMOVED := "explore_token_removed"
const POSITIONS := "explore_positions"        # {positions: {token_id: [x, y]}} – po souboji
const HANDOUT_SENT := "handout_sent"          # {handout: {id, title, text, to, kind}}

const EVENT_TYPES := [STARTED, ENDED, TOKEN_MOVED, TOKEN_SET, TOKEN_REMOVED, POSITIONS, HANDOUT_SENT]


static func is_active(s: Dictionary) -> bool:
	return str(s.get("explore", {}).get("map_id", "")) != ""


static func apply(s: Dictionary, t: String, d: Dictionary) -> void:
	match t:
		STARTED:
			s["explore"] = {"map_id": str(d.get("map_id", "")), "tokens": d.get("tokens", {}).duplicate(true)}
			if str(d.get("map_id", "")) != "":
				if not s.has("maps_seen"):
					s["maps_seen"] = {}
				s["maps_seen"][str(d["map_id"])] = true
		ENDED:
			s["explore"] = {"map_id": "", "tokens": {}}
		TOKEN_MOVED:
			var tk: Dictionary = s.get("explore", {}).get("tokens", {}).get(str(d.get("token_id", "")), {})
			if not tk.is_empty():
				tk["pos"] = d.get("to", tk.get("pos", [0, 0])).duplicate()
		TOKEN_SET:
			if s.has("explore"):
				var tok: Dictionary = d.get("token", {})
				s["explore"]["tokens"][str(tok.get("id", ""))] = tok.duplicate(true)
		TOKEN_REMOVED:
			if s.has("explore"):
				s["explore"]["tokens"].erase(str(d.get("token_id", "")))
		POSITIONS:
			var toks: Dictionary = s.get("explore", {}).get("tokens", {})
			for tid in d.get("positions", {}):
				if toks.has(tid):
					toks[tid]["pos"] = d["positions"][tid].duplicate()
		HANDOUT_SENT:
			if not s.has("handouts"):
				s["handouts"] = {}
			var h: Dictionary = d.get("handout", {})
			s["handouts"][str(h.get("id", ""))] = h.duplicate(true)


# --- Tokeny -------------------------------------------------------------------------------------

static func pc_token(ch: Dictionary, pos: Vector2i) -> Dictionary:
	return {"id": "pc_" + str(ch.get("id", "")), "char_id": str(ch.get("id", "")), "name": str(ch.get("name", "")),
		"side": "party", "token_color": str(ch.get("token_color", "")), "size": str(ch.get("size", "medium")),
		"portrait": CharacterBuilder.portrait_of(ch),
		"owner": str(ch.get("owner_user_id", "")), "pos": [pos.x, pos.y], "hidden": false}


static func companion_token(ch: Dictionary, k: Dictionary, db: ContentDB, pos: Vector2i) -> Dictionary:
	# Společník postavy: patří témuž hráči (char_id), ale nese vlastní vzhled a zrak. V průzkumu zabírá vždy jedno pole.
	var c := Companions.make(ch, k, db)
	var size := str(c.get("size", "small"))
	return {"id": Companions.creature_id(str(ch.get("id", "")), str(k.get("id", ""))), "char_id": str(ch.get("id", "")), "companion": str(k.get("id", "")),
		"name": str(k.get("name", "")), "side": "party", "token_color": str(ch.get("token_color", "")),
		"size": size if size in ["tiny", "small"] else "medium", "portrait": str(c.get("portrait", "")),
		"darkvision": maxi(int(c.get("darkvision", 0)), int(c.get("blindsight", 0))),
		"owner": str(ch.get("owner_user_id", "")), "pos": [pos.x, pos.y], "hidden": false}


static func free_near(s: Dictionary, pos: Array, taken: Dictionary) -> Vector2i:
	return _free_cell(explore_grid(s), [pos], taken)


static func npc_token(tid: String, name: String, color: String, pos: Vector2i, hidden: bool, side: String = "neutral") -> Dictionary:
	return {"id": tid, "char_id": "", "name": name.left(40), "side": side, "token_color": color, "size": "medium", "owner": "",
		"pos": [pos.x, pos.y], "hidden": hidden}


static func start_tokens(s: Dictionary, map_id: String, char_ids: Array, db: ContentDB = null) -> Dictionary:
	# Tokeny pro začátek průzkumu: vybrané postavy (jinak všechny schválené s hráčem) na spawn body mapy.
	# Pokud průzkum na téže mapě už běžel, postavy zůstanou, kde byly.
	var m: Dictionary = s.get("maps", {}).get(map_id, {})
	var prev: Dictionary = s.get("explore", {}).get("tokens", {}) if str(s.get("explore", {}).get("map_id", "")) == map_id else {}
	var ids: Array = char_ids.duplicate()
	if ids.is_empty():
		for chid in s.get("characters", {}):
			var ch: Dictionary = s["characters"][chid]
			if bool(ch.get("approved", false)) and str(ch.get("owner_user_id", "")) != "" and not bool(ch.get("dead", false)):
				ids.append(chid)
	if ids.is_empty():
		# Nikdo nemá postavu (hra jen s DM / lokálně) – na mapu jdou všechny schválené postavy.
		for chid2 in s.get("characters", {}):
			var ch3: Dictionary = s["characters"][chid2]
			if bool(ch3.get("approved", false)) and not bool(ch3.get("dead", false)):
				ids.append(chid2)
	var grid := TacticalGrid.from_data(TacticalGrid.data_from_map(m))
	var cells: Array = []
	for sp in m.get("spawns", []):
		cells.append(sp.get("cell", [0, 0]))
	var taken := {}
	var out := {}
	for tid in prev:
		if str(prev[tid].get("char_id", "")) == "":
			out[tid] = prev[tid].duplicate(true)
	for chid in ids:
		var ch2: Dictionary = s.get("characters", {}).get(str(chid), {})
		if ch2.is_empty():
			continue
		var tid2 := "pc_" + str(chid)
		var pos := Vector2i(-1, -1)
		if prev.has(tid2):
			var pp: Array = prev[tid2].get("pos", [0, 0])
			pos = Vector2i(int(pp[0]), int(pp[1]))
		else:
			pos = _free_cell(grid, cells, taken)
		taken[pos] = true
		out[tid2] = pc_token(ch2, pos)
	if db == null:
		return out
	for chid4 in ids:
		var owner: Dictionary = s.get("characters", {}).get(str(chid4), {})
		for k in Companions.list(owner):
			var cid := Companions.creature_id(str(chid4), str(k.get("id", "")))
			if not Companions.present(k) or db.monster(str(k.get("monster_id", ""))).is_empty():
				continue
			var kp := Vector2i(int(prev[cid]["pos"][0]), int(prev[cid]["pos"][1])) if prev.has(cid) else _free_cell(grid, [out["pc_" + str(chid4)]["pos"]], taken)
			taken[kp] = true
			out[cid] = companion_token(owner, k, db, kp)
	return out


static func _free_cell(grid: TacticalGrid, cells: Array, taken: Dictionary) -> Vector2i:
	for c in cells:
		var v := Vector2i(int(c[0]), int(c[1]))
		if not taken.has(v) and grid.in_bounds(v) and not grid.is_wall(v):
			return v
	# Okolí spawnů, pak cokoli volného.
	var seeds: Array = cells.duplicate()
	if seeds.is_empty():
		seeds = [[0, 0]]
	for r in range(1, 6):
		for c2 in seeds:
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					var v2 := Vector2i(int(c2[0]) + dx, int(c2[1]) + dy)
					if not taken.has(v2) and grid.in_bounds(v2) and not grid.is_wall(v2):
						return v2
	for y in grid.h:
		for x in grid.w:
			var v3 := Vector2i(x, y)
			if not taken.has(v3) and not grid.is_wall(v3):
				return v3
	return Vector2i.ZERO


# --- Pohyb ----------------------------------------------------------------------------------------

static func explore_grid(s: Dictionary) -> TacticalGrid:
	var m: Dictionary = s.get("maps", {}).get(str(s.get("explore", {}).get("map_id", "")), {})
	return TacticalGrid.from_data(TacticalGrid.data_from_map(m))


static func find_path(s: Dictionary, token_id: String, to: Vector2i, as_player: bool) -> Dictionary:
	# BFS (8 směrů, krok nesmí projít zdí ani zavřenými dveřmi); hráč jen přes odkryté buňky.
	# Vrátí {ok, path: [[x, y]…], reason}.
	var ex: Dictionary = s.get("explore", {})
	var tok: Dictionary = ex.get("tokens", {}).get(token_id, {})
	if tok.is_empty():
		return {"ok": false, "reason": "Neznámý token."}
	var grid := explore_grid(s)
	if not grid.in_bounds(to):
		return {"ok": false, "reason": "Mimo mapu."}
	var sight := Vision.sight_for(s, str(ex.get("map_id", "")), "")
	var fog_on := as_player and Visibility.fog_active(sight)
	var rev: Dictionary = sight.get("explored", {}) if fog_on else {}
	var occupied := {}
	for tid in ex.get("tokens", {}):
		if tid != token_id:
			var p: Array = ex["tokens"][tid].get("pos", [0, 0])
			occupied[Vector2i(int(p[0]), int(p[1]))] = true
	var fp: Array = tok.get("pos", [0, 0])
	var from := Vector2i(int(fp[0]), int(fp[1]))
	return bfs(grid, from, to, occupied, rev, fog_on)


static func bfs(grid: TacticalGrid, from: Vector2i, to: Vector2i, occupied: Dictionary, rev: Dictionary, fog_on: bool) -> Dictionary:
	# Nejkratší cesta po polích (8 směrů; krok nesmí projít zdí, zavřenými dveřmi ani se dotknout rohu zdi);
	# s mlhou jen přes odkryté buňky. Sdílí server (validace) i klient (náhled cesty).
	var passable := func(c: Vector2i) -> bool:
		if not grid.in_bounds(c) or grid.is_blocked(c):
			return false
		return not (fog_on and not rev.has(c))
	if not passable.call(to):
		return {"ok": false, "reason": "Tam se nedá jít."}
	if occupied.has(to):
		return {"ok": false, "reason": "Pole je obsazené."}
	if from == to:
		return {"ok": true, "path": []}
	var prev := {from: from}
	var queue: Array = [from]
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	var found := false
	var head := 0
	while head < queue.size() and not found:
		var cur: Vector2i = queue[head]
		head += 1
		for d in dirs:
			var nx: Vector2i = cur + d
			if prev.has(nx) or not passable.call(nx):
				continue
			if not grid.can_step(cur, nx, 1):
				continue
			prev[nx] = cur
			if nx == to:
				found = true
				break
			queue.append(nx)
	if not found:
		return {"ok": false, "reason": "Cesta tam nevede."}
	var path: Array = []
	var c2 := to
	while c2 != from:
		path.push_front([c2.x, c2.y])
		c2 = prev[c2]
	return {"ok": true, "path": path}


static func can_move(s: Dictionary, token_id: String, user_id: String, is_dm: bool) -> String:
	# Prázdný řetězec = smí; jinak důvod.
	if not is_active(s):
		return "Neprobíhá průzkum."
	var tok: Dictionary = s["explore"].get("tokens", {}).get(token_id, {})
	if tok.is_empty():
		return "Neznámý token."
	if is_dm:
		return ""
	var ch: Dictionary = s.get("characters", {}).get(str(tok.get("char_id", "")), {})
	if ch.is_empty() or str(ch.get("owner_user_id", "")) != user_id:
		return "To není tvůj token."
	if bool(s.get("settings", {}).get("lock_player_movement", false)):
		return "DM zamkl pohyb hráčů."
	return ""


static func door_adjacent(s: Dictionary, door_id: String, user_id: String) -> bool:
	# Hráč může otevřít/zavřít dveře, u kterých stojí některá jeho postava (do 1 políčka od úsečky dveří).
	var grid := explore_grid(s)
	if grid.door(door_id).is_empty():
		return false
	for tid in s["explore"].get("tokens", {}):
		var tok: Dictionary = s["explore"]["tokens"][tid]
		var ch: Dictionary = s.get("characters", {}).get(str(tok.get("char_id", "")), {})
		if ch.is_empty() or str(ch.get("owner_user_id", "")) != user_id:
			continue
		var p: Array = tok.get("pos", [0, 0])
		if grid.door_near([Vector2i(int(p[0]), int(p[1]))], door_id):
			return true
	return false


# --- Viditelnost ------------------------------------------------------------------------------------

static func view(s: Dictionary, user_id: String, is_dm: bool) -> Dictionary:
	# Pohled na průzkum: mřížka (pro hráče s mlhou) a tokeny (hráč nevidí skryté ani tokeny v mlze kromě svých).
	if not is_active(s):
		return {}
	var ex: Dictionary = s["explore"]
	var mid := str(ex.get("map_id", ""))
	var m: Dictionary = s.get("maps", {}).get(mid, {})
	var grid := TacticalGrid.data_from_map(m)
	var sight := Vision.sight_for(s, mid, "" if is_dm else user_id)
	var rev: Dictionary = sight.get("visible", {})
	var fog_on := Visibility.fog_active(sight)
	var toks := {}
	for tid in ex.get("tokens", {}):
		var t: Dictionary = ex["tokens"][tid]
		if not is_dm:
			var own := str(s.get("characters", {}).get(str(t.get("char_id", "")), {}).get("owner_user_id", "")) == user_id
			var p: Array = t.get("pos", [0, 0])
			if bool(t.get("hidden", false)) and not own:
				continue
			if fog_on and not own and not rev.has(Vector2i(int(p[0]), int(p[1]))):
				continue
		toks[tid] = Vision.with_light(s, t).duplicate(true)
	return {"map_id": mid, "tokens": toks, "grid": grid if is_dm else Visibility.filter_grid(grid, sight)}


static func filter_event(ev: Dictionary, user_id: String, s: Dictionary) -> Dictionary:
	# Úprava události průzkumu pro hráče ({} = nedostane).
	var t := str(ev.get("type", ""))
	var d: Dictionary = ev.get("data", {})
	match t:
		STARTED:
			var out := ev.duplicate(true)
			out["data"].erase("tokens")
			return out
		TOKEN_SET:
			var tk: Dictionary = d.get("token", {})
			if bool(tk.get("hidden", false)):
				return {}
			if str(tk.get("side", "")) != "party":
				var fs := Vision.sight_for(s, str(s.get("explore", {}).get("map_id", "")), user_id)
				var tp: Array = tk.get("pos", [0, 0])
				if Visibility.fog_active(fs) and not fs.get("visible", {}).has(Vector2i(int(tp[0]), int(tp[1]))):
					return {}
		TOKEN_MOVED:
			var tok: Dictionary = s.get("explore", {}).get("tokens", {}).get(str(d.get("token_id", "")), {})
			var own := str(s.get("characters", {}).get(str(tok.get("char_id", "")), {}).get("owner_user_id", "")) == user_id
			if own:
				return ev
			if bool(tok.get("hidden", false)):
				return {}
			var fog := Vision.sight_for(s, str(s.get("explore", {}).get("map_id", "")), user_id)
			if Visibility.fog_active(fog):
				var rev: Dictionary = fog.get("visible", {})
				var to: Array = d.get("to", [0, 0])
				if not rev.has(Vector2i(int(to[0]), int(to[1]))):
					return {}
				var out2 := ev.duplicate(true)
				out2["data"]["path"] = d.get("path", []).filter(func(c): return rev.has(Vector2i(int(c[0]), int(c[1]))))
				return out2
	return ev
