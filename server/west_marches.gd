# west_marches.gd – kampaň ve stylu West Marches (kap. 9, M10): plánovač sezení (dostupnost po dnech, vhodné
# termíny, potvrzení DM), nástěnka (pověsti od DM, návrhy výprav od hráčů, zájemci), downtime mezi sezeními
# (žádost hráče → vyřízení DM se změnou postavy), mapa světa (terén po buňkách, piny lokací odkrývané hráčům,
# odkaz do wiki) a „návrat do bezpečí“ (kde postavy skončily). Příkazy „wm.*“, vše jako události kampaně.
class_name WestMarches
extends RefCounted

const AVAIL_SET := "wm_availability_set"        # {user_id, date, value: yes|maybe|""}
const SCHEDULE_SETTING := "wm_schedule_setting"  # {min_players}
const PLANNED := "wm_session_planned"            # {plan: {id, date, time, note}}
const UNPLANNED := "wm_session_unplanned"        # {plan_id}
const BOARD_POSTED := "wm_board_posted"          # {post}
const BOARD_CHANGED := "wm_board_changed"        # {post_id, fields}
const BOARD_INTEREST := "wm_board_interest"      # {post_id, user_id, on}
const BOARD_DELETED := "wm_board_deleted"        # {post_id}
const DT_REQUESTED := "wm_downtime_requested"    # {req}
const DT_RESOLVED := "wm_downtime_resolved"      # {req_id, status, response, changes}
const WORLD_SAVED := "wm_world_saved"            # {world}
const PIN_REVEALED := "wm_pin_revealed"          # {pin_id, revealed}
const SAFETY_SET := "wm_safety_set"              # {char_id, safe, where}
const EVENT_TYPES := [AVAIL_SET, SCHEDULE_SETTING, PLANNED, UNPLANNED, BOARD_POSTED, BOARD_CHANGED, BOARD_INTEREST,
	BOARD_DELETED, DT_REQUESTED, DT_RESOLVED, WORLD_SAVED, PIN_REVEALED, SAFETY_SET]

const DOWNTIME_KINDS := {"buy": "Nákup", "craft": "Výroba", "train": "Trénink", "letter": "Dopis NPC",
	"research": "Pátrání", "other": "Jiné"}
const TERRAINS := {"p": "pláně", "f": "les", "h": "kopce", "m": "hory", "w": "voda", "s": "bažina", "r": "cesta"}
const PIN_KINDS := {"town": "osada", "camp": "tábor", "dungeon": "doupě", "ruin": "ruina", "poi": "místo", "danger": "nebezpečí"}
const SIGHT := 2                                  # hráči vidí terén do 2 buněk od odkrytého pinu
const MAX_TEXT := 4000


static func ensure(s: Dictionary) -> void:
	if not s.has("schedule"):
		s["schedule"] = {"min_players": 2, "avail": {}, "planned": {}}
	if not s.has("board"):
		s["board"] = {}
	if not s.has("downtime"):
		s["downtime"] = {}
	if not s.has("world"):
		s["world"] = {}     # mapu světa vytvoří DM (wm.world_save); do té doby prázdná


# --- Svět -------------------------------------------------------------------------------------

static func default_world(seed: int, w: int = 40, h: int = 26) -> Dictionary:
	return {"width": w, "height": h, "seed": seed, "terrain": generate_terrain(seed, w, h), "pins": {}}


static func generate_terrain(seed: int, w: int, h: int) -> Array:
	# Terén z šumu (vestavěný FastNoiseLite): výška → voda / pláně / kopce / hory, vlhkost → les / bažina.
	var hn := FastNoiseLite.new()
	hn.seed = seed
	hn.frequency = 0.07
	var mn := FastNoiseLite.new()
	mn.seed = seed + 17
	mn.frequency = 0.11
	var rows: Array = []
	for y in h:
		var row := ""
		for x in w:
			var e := hn.get_noise_2d(x, y)
			var m := mn.get_noise_2d(x, y)
			var edge := minf(minf(x, w - 1 - x), minf(y, h - 1 - y))
			if edge < 1.0:
				e -= 0.35
			var t := "p"
			if e < -0.32:
				t = "w"
			elif e > 0.42:
				t = "m"
			elif e > 0.22:
				t = "h"
			elif m > 0.25:
				t = "f"
			elif m < -0.38 and e < -0.1:
				t = "s"
			row += t
		rows.append(row)
	return rows


static func visible_cells(world: Dictionary, trail: Array = []) -> Dictionary:
	# Buňky terénu, které hráči vidí: okolí odkrytých pinů a cesta, kterou už družina prošla.
	var out := {}
	for c0 in trail:
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				out[Vector2i(int(c0[0]) + dx, int(c0[1]) + dy)] = true
	for pid in world.get("pins", {}):
		var pin: Dictionary = world["pins"][pid]
		if not bool(pin.get("revealed", false)):
			continue
		var c: Array = pin.get("cell", [0, 0])
		for dy in range(-SIGHT, SIGHT + 1):
			for dx in range(-SIGHT, SIGHT + 1):
				if absi(dx) + absi(dy) <= SIGHT + 1:
					out[Vector2i(int(c[0]) + dx, int(c[1]) + dy)] = true
	return out


static func player_background(world: Dictionary, trail: Array = []) -> Dictionary:
	# Stejná podmínka pro snapshot, událost i povolení stahování přes asset.get.
	if world.get("background") is Dictionary:
		if not trail.is_empty():
			return world["background"]
		for pin in world.get("pins", {}).values():
			if bool(pin.get("revealed", false)):
				return world["background"]
	return {}


static func world_for_player(world: Dictionary, wiki: Dictionary, trail: Array = []) -> Dictionary:
	if world.is_empty():
		return {}
	var vis := visible_cells(world, trail)
	var rows: Array = []
	var src: Array = world.get("terrain", [])
	for y in src.size():
		var row := ""
		var r: String = str(src[y])
		for x in r.length():
			row += r[x] if vis.has(Vector2i(x, y)) else "?"
		rows.append(row)
	var pins := {}
	for pid in world.get("pins", {}):
		var pin: Dictionary = world["pins"][pid]
		if bool(pin.get("revealed", false)):
			var p2 := pin.duplicate(true)
			p2.erase("dm_note")
			if not bool(wiki.get(str(pin.get("wiki_id", "")), {}).get("players_know", false)):
				p2.erase("wiki_id")
			pins[pid] = p2
	var out := {"width": world.get("width", 0), "height": world.get("height", 0), "terrain": rows, "pins": pins}
	var bg := player_background(world, trail)
	if not bg.is_empty():
		out["background"] = bg.duplicate()
	return out


static func validate_world(w: Dictionary) -> String:
	var ww := int(w.get("width", 0))
	var hh := int(w.get("height", 0))
	if ww < 8 or hh < 8 or ww > 120 or hh > 120:
		return "Mapa světa musí mít 8–120 buněk na šířku i výšku."
	var bg = w.get("background")
	if bg != null and (not (bg is Dictionary) or not AssetStore.valid_id(str(bg.get("asset_id", "")))):
		return "Neplatný obrázek mapy světa."
	var rows: Array = w.get("terrain", [])
	if rows.size() != hh:
		return "Terén neodpovídá výšce mapy."
	for r in rows:
		if str(r).length() != ww:
			return "Terén neodpovídá šířce mapy."
		for ch in str(r):
			if not TERRAINS.has(ch):
				return "Neznámý terén „%s“." % ch
	var pins: Dictionary = w.get("pins", {})
	if pins.size() > 300:
		return "Nejvýš 300 pinů."
	for pid in pins:
		var c: Array = pins[pid].get("cell", [])
		if c.size() != 2 or int(c[0]) < 0 or int(c[1]) < 0 or int(c[0]) >= ww or int(c[1]) >= hh:
			return "Pin %s je mimo mapu." % str(pins[pid].get("name", pid))
		if str(pins[pid].get("name", "")).strip_edges() == "":
			return "Pin musí mít název."
	return ""


# --- Plánovač ---------------------------------------------------------------------------------

static func good_dates(s: Dictionary) -> Array:
	# Termíny, kdy může DM a aspoň min_players hráčů („yes“), seřazené podle data.
	var sch: Dictionary = s.get("schedule", {})
	var avail: Dictionary = sch.get("avail", {})
	var dm := str(s.get("dm", ""))
	var need := int(sch.get("min_players", 2))
	var dates := {}
	for uid in avail:
		for d in avail[uid]:
			dates[d] = true
	var out: Array = []
	for d in dates:
		if str(avail.get(dm, {}).get(d, "")) != "yes":
			continue
		var n := 0
		var maybe := 0
		for uid in avail:
			if uid == dm:
				continue
			var v := str(avail[uid].get(d, ""))
			if v == "yes":
				n += 1
			elif v == "maybe":
				maybe += 1
		if n >= need:
			out.append({"date": d, "players": n, "maybe": maybe})
	out.sort_custom(func(a, b): return str(a["date"]) < str(b["date"]))
	return out


static func valid_date(d: String) -> bool:
	var parts := d.split("-")
	if parts.size() != 3 or parts[0].length() != 4 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or not parts[2].is_valid_int():
		return false
	var m := int(parts[1])
	var day := int(parts[2])
	return m >= 1 and m <= 12 and day >= 1 and day <= 31


# --- Aplikace událostí ------------------------------------------------------------------------

static func apply(s: Dictionary, t: String, d: Dictionary) -> void:
	ensure(s)
	match t:
		AVAIL_SET:
			var uid := str(d.get("user_id", ""))
			if not s["schedule"]["avail"].has(uid):
				s["schedule"]["avail"][uid] = {}
			if str(d.get("value", "")) == "":
				s["schedule"]["avail"][uid].erase(str(d.get("date", "")))
			else:
				s["schedule"]["avail"][uid][str(d.get("date", ""))] = str(d["value"])
		SCHEDULE_SETTING:
			s["schedule"]["min_players"] = int(d.get("min_players", 2))
		PLANNED:
			var plan: Dictionary = d.get("plan", {})
			s["schedule"]["planned"][str(plan.get("id", ""))] = plan.duplicate(true)
		UNPLANNED:
			s["schedule"]["planned"].erase(str(d.get("plan_id", "")))
		BOARD_POSTED:
			var post: Dictionary = d.get("post", {})
			s["board"][str(post.get("id", ""))] = post.duplicate(true)
		BOARD_CHANGED:
			var bp: Dictionary = s["board"].get(str(d.get("post_id", "")), {})
			if not bp.is_empty():
				bp.merge(d.get("fields", {}), true)
		BOARD_INTEREST:
			var ip: Dictionary = s["board"].get(str(d.get("post_id", "")), {})
			if not ip.is_empty():
				var lst: Array = ip.get("interested", [])
				var u := str(d.get("user_id", ""))
				if bool(d.get("on", true)) and not lst.has(u):
					lst.append(u)
				elif not bool(d.get("on", true)):
					lst.erase(u)
				ip["interested"] = lst
		BOARD_DELETED:
			s["board"].erase(str(d.get("post_id", "")))
		DT_REQUESTED:
			var req: Dictionary = d.get("req", {})
			s["downtime"][str(req.get("id", ""))] = req.duplicate(true)
		DT_RESOLVED:
			var rq: Dictionary = s["downtime"].get(str(d.get("req_id", "")), {})
			if rq.is_empty():
				return
			rq["status"] = str(d.get("status", "done"))
			rq["response"] = str(d.get("response", ""))
			rq["changes"] = d.get("changes", {}).duplicate(true)
			var ch: Dictionary = s.get("characters", {}).get(str(rq.get("char_id", "")), {})
			if not ch.is_empty() and rq["status"] == "done":
				_apply_changes(ch, d.get("changes", {}))
		WORLD_SAVED:
			s["world"] = d.get("world", {}).duplicate(true)
		PIN_REVEALED:
			var pin: Dictionary = s["world"].get("pins", {}).get(str(d.get("pin_id", "")), {})
			if not pin.is_empty():
				pin["revealed"] = bool(d.get("revealed", true))
		SAFETY_SET:
			var c2: Dictionary = s.get("characters", {}).get(str(d.get("char_id", "")), {})
			if not c2.is_empty():
				c2["safety"] = {"safe": bool(d.get("safe", true)), "where": str(d.get("where", ""))}


static func _apply_changes(ch: Dictionary, chg: Dictionary) -> void:
	ch["gold"] = maxi(0, int(ch.get("gold", 0)) + int(chg.get("gold", 0)))
	ch["xp"] = maxi(0, int(ch.get("xp", 0)) + int(chg.get("xp", 0)))
	var item := str(chg.get("item", ""))
	var qty := int(chg.get("qty", 1))
	if item != "" and qty != 0:
		var inv: Array = ch.get("inventory", [])
		var found := false
		for it in inv:
			if str(it.get("item", "")) == item:
				it["qty"] = int(it.get("qty", 1)) + qty
				found = true
		if not found and qty > 0:
			inv.append({"item": item, "qty": qty})
		ch["inventory"] = inv.filter(func(it): return int(it.get("qty", 1)) > 0)


# --- Viditelnost ------------------------------------------------------------------------------

static func view(s: Dictionary, uid: String, is_dm: bool) -> Dictionary:
	# Část stavu kampaně pro daného uživatele (doplní se do filtrovaného stavu kampaně).
	var st := {"schedule": s.get("schedule", {"min_players": 2, "avail": {}, "planned": {}}), "board": s.get("board", {}),
		"downtime": s.get("downtime", {}), "world": s.get("world", {})}
	if is_dm:
		return {"schedule": st["schedule"].duplicate(true), "board": st["board"].duplicate(true),
			"downtime": st["downtime"].duplicate(true), "world": st["world"].duplicate(true)}
	var board := {}
	for pid in st["board"]:
		var p: Dictionary = st["board"][pid]
		if str(p.get("kind", "")) == "proposal" or bool(p.get("public", false)):
			var p2 := p.duplicate(true)
			p2.erase("dm_note")
			board[pid] = p2
	var dt := {}
	for rid in st["downtime"]:
		if str(st["downtime"][rid].get("user_id", "")) == uid:
			dt[rid] = st["downtime"][rid].duplicate(true)
	return {"schedule": st["schedule"].duplicate(true), "board": board, "downtime": dt,
		"world": world_for_player(st["world"], s.get("wiki", {}), s.get("travel", {}).get("trail", []))}


static func filter_event(ev: Dictionary, uid: String, s: Dictionary) -> Dictionary:
	# Hráčská kopie události (nebo {}). DM dostává vše beze změny.
	var t := str(ev.get("type", ""))
	var d: Dictionary = ev.get("data", {})
	var out := ev.duplicate(true)
	match t:
		BOARD_POSTED:
			var p: Dictionary = d.get("post", {})
			if str(p.get("kind", "")) != "proposal" and not bool(p.get("public", false)):
				return {}
			out["data"]["post"].erase("dm_note")
		BOARD_CHANGED, BOARD_INTEREST, BOARD_DELETED:
			var bp: Dictionary = s.get("board", {}).get(str(d.get("post_id", "")), {})
			if t != BOARD_DELETED and not bp.is_empty() and str(bp.get("kind", "")) != "proposal" and not bool(bp.get("public", false)):
				return {}
			if out["data"].has("fields"):
				out["data"]["fields"].erase("dm_note")
		WORLD_SAVED:
			out["data"] = {"world": world_for_player(d.get("world", {}), s.get("wiki", {}), s.get("travel", {}).get("trail", []))}
		PIN_REVEALED:
			var pin: Dictionary = s.get("world", {}).get("pins", {}).get(str(d.get("pin_id", "")), {})
			out["data"]["name"] = str(pin.get("name", "")) if bool(d.get("revealed", true)) else ""
	return out
