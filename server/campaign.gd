# campaign.gd – jedna kampaň v paměti serveru: stav (řízený událostmi), souboj (CombatState), engine,
# čekající výzva (reakce / fyzický hod) a ukládání do souborů:
#   campaigns/<id>/campaign.json  – metadata (jméno, DM, členové, zvací kódy) pro rychlý seznam
#   campaigns/<id>/events.jsonl   – append-only log všech událostí
#   campaigns/<id>/snapshot.json  – stav každých 200 událostí (rychlé načtení)
#   campaigns/<id>/pending.json   – rozpracovaná akce čekající na odpověď
class_name Campaign
extends RefCounted

const SNAPSHOT_EVERY := 200

# Události kampaně (mimo souboj)
const CAMPAIGN_CREATED := "campaign_created"
const MEMBER_JOINED := "member_joined"
const CAMPAIGN_INFO := "campaign_info"
const INVITE_CREATED := "invite_created"
const INVITE_REVOKED := "invite_revoked"
const CHARACTER_SAVED := "character_saved"
const CHARACTER_APPROVED := "character_approved"
const CHARACTER_CLAIMED := "character_claimed"
const CHARACTER_DELETED := "character_deleted"
const CHARACTER_LEVELED := "character_leveled"     # {char_id, name, level, hp_gain} – jen pro log
const ROLL_REQUESTED := "roll_requested"           # DM žádá hráče o hod (dovednost/záchrana, skryté DC)
const ROLL_REQUEST_RESULT := "roll_request_result"
const CHARACTERS_SYNCED := "characters_synced"
const XP_AWARDED := "xp_awarded"
const ITEM_GIVEN := "item_given"
const REST_TAKEN := "rest_taken"
const PREFS_SET := "prefs_set"
const CAMPAIGN_SETTING := "campaign_setting_changed"
const FOG_CHANGED := "fog_changed"            # {map_id, enabled, revealed} – DM odkrývá štětcem / oblastmi
const LIGHT_CHANGED := "light_changed"        # {map_id, light{ambient, sources}} – osvětlení mapy
const CHARACTER_LIGHT := "character_light"    # {char_id, kind} – postava nese světlo ("" = nic)
const FOG_REVEALED := "fog_revealed"          # {map_id, cells, reason: "vision"} – co družina nově uviděla
const MAP_SAVED := "map_saved"
const MAP_DELETED := "map_deleted"             # {map_id}
const DOOR_TOGGLED := "door_toggled"           # {map_id, door_id, state, kind?, by} – stav dveří na mapě (staré: jen log)
const ENCOUNTER_SAVED := "encounter_saved"
const ENCOUNTER_DELETED := "encounter_deleted"   # {encounter_id}
const WIKI_SAVED := "wiki_saved"
const WIKI_DELETED := "wiki_deleted"     # {wiki_id}
const WIKI_KINDS := ["npc", "location", "faction", "quest", "secret", "item", "lore", "note"]
const CHAT_MESSAGE := "chat_message"
const CHAT_ROLL := "chat_roll"                # {from, from_name, dice, sides, results, total, adv, dropped?, label, secret}
const HIDDEN_ROLL := "hidden_roll"
const ACTION_REQUESTED := "action_requested"

var id: String = ""
var dir: String = ""
var state: Dictionary = {}
var combat: CombatState = CombatState.new()
var combat_events: Array = []
var seq: int = 0
var engine: RulesEngine
var dice: Dice
var pending: ResolutionContext = null
var pending_deadline: int = 0
# Autopilot (AutoDriver): {id tvora: taktika | "off"}, tah zahraný „za mě“, tah převzatý DM, kdy přijde další krok, počet kroků v tahu
var auto: Dictionary = {}
var auto_turn: Dictionary = {}
var auto_hold: int = -1
var auto_at: int = 0
var auto_steps: Dictionary = {}
var _since_snapshot: int = 0
var persist: bool = true


func _init(campaign_id: String = "", campaign_dir: String = "") -> void:
	id = campaign_id
	dir = campaign_dir
	persist = dir != ""
	engine = RulesEngine.new(ContentDB.load_default())
	dice = Dice.new(int(Time.get_ticks_usec()) ^ hash(campaign_id))


static func empty_state(campaign_id: String, name: String, dm_id: String, dm_name: String) -> Dictionary:
	return {
		"id": campaign_id, "name": name, "description": "", "dm": dm_id, "created": int(Time.get_unix_time_from_system()),
		"members": {dm_id: {"role": "dm", "name": dm_name}},
		"invites": {},
		"settings": {"reaction_timeout": 30, "monster_rolls_public": false, "knockout_monsters": false,
			"lock_player_movement": false, "publish_dc_results": true},
		"characters": {}, "maps": {}, "encounters": {}, "wiki": {}, "prefs": {}, "fog": {},
		"homebrew": {}, "roll_requests": {}, "handouts": {}, "explore": {"map_id": "", "tokens": {}},
		"sessions": {}, "active_session": "",
	}


# --- Aplikace událostí ---------------------------------------------------------------

func apply(ev: Dictionary) -> void:
	# Aplikuje událost na stav (kampaň nebo souboj). Používá se při načtení i pro ruční (DM) události.
	_apply_inner(ev)
	SessionLog.track(state, ev, combat)


func _apply_inner(ev: Dictionary) -> void:
	var t: String = ev.get("type", "")
	if t == EventTypes.UNDO:
		combat_events.append(ev)
		combat.data = Replay.replay_combat(combat_events).data
		combat.invalidate_grid()
		return
	if t == EventTypes.COMBAT_STARTED or EventTypes.COMBAT_SCOPE.has(t) or t == EventTypes.COMBAT_ENDED:
		if t == EventTypes.COMBAT_STARTED and str(ev.get("data", {}).get("map_id", "")) != "":
			# Mapa souboje je od teď „viděná“ – hráči smí stáhnout její obrázek (AssetStore.player_may_see_map).
			if not state.has("maps_seen"):
				state["maps_seen"] = {}
			state["maps_seen"][str(ev["data"]["map_id"])] = true
		EventApplier.apply(combat, ev)
		_track_combat(ev)
		return
	apply_campaign(state, ev)
	if Homebrew.EVENT_TYPES.has(t):
		_refresh_engine()


func _track_combat(ev: Dictionary) -> void:
	var t: String = ev.get("type", "")
	if t == EventTypes.COMBAT_STARTED:
		combat_events = [ev]
	elif t == EventTypes.COMBAT_ENDED:
		combat_events = []
	elif EventTypes.COMBAT_SCOPE.has(t) or t == EventTypes.UNDO:
		combat_events.append(ev)


static func apply_campaign(s: Dictionary, ev: Dictionary) -> void:
	var d: Dictionary = ev.get("data", {})
	if SessionLog.EVENT_TYPES.has(str(ev.get("type", ""))):
		SessionLog.apply(s, ev)
		return
	if WestMarches.EVENT_TYPES.has(str(ev.get("type", ""))):
		WestMarches.apply(s, str(ev["type"]), d)
		return
	if Homebrew.EVENT_TYPES.has(str(ev.get("type", ""))):
		Homebrew.apply(s, str(ev["type"]), d)
		return
	match ev.get("type", ""):
		CAMPAIGN_CREATED:
			s.clear()
			s.merge(d.get("state", {}).duplicate(true), true)
		CAMPAIGN_INFO:
			s["name"] = str(d.get("name", s.get("name", "")))
			s["description"] = str(d.get("description", s.get("description", "")))
		MEMBER_JOINED:
			s["members"][d["user_id"]] = {"role": d.get("role", "player"), "name": d.get("username", "")}
		INVITE_CREATED:
			s["invites"][d["code"]] = {"active": true, "created": int(ev.get("ts", 0))}
		INVITE_REVOKED:
			if s["invites"].has(d["code"]):
				s["invites"][d["code"]]["active"] = false
		CHARACTER_SAVED:
			var ch: Dictionary = d["character"].duplicate(true)
			s["characters"][ch["id"]] = ch
		CHARACTER_APPROVED:
			var c: Dictionary = s["characters"].get(d["char_id"], {})
			if not c.is_empty():
				c["approved"] = bool(d.get("approved", true))
				c["review_note"] = str(d.get("note", ""))
		CHARACTER_CLAIMED:
			var c2: Dictionary = s["characters"].get(d["char_id"], {})
			if not c2.is_empty():
				c2["owner_user_id"] = str(d.get("user_id", ""))
		CHARACTER_LIGHT:
			var cl: Dictionary = s["characters"].get(str(d.get("char_id", "")), {})
			if not cl.is_empty():
				cl["light"] = str(d.get("kind", ""))
		LIGHT_CHANGED:
			var lm: Dictionary = s["maps"].get(str(d.get("map_id", "")), {})
			if not lm.is_empty():
				lm["light"] = LightMap.normalize(d.get("light"))
		CHARACTER_DELETED:
			s["characters"].erase(d["char_id"])
		CHARACTERS_SYNCED, REST_TAKEN:
			for cid in d.get("characters", {}):
				s["characters"][cid] = d["characters"][cid].duplicate(true)
		XP_AWARDED:
			for cid in d.get("after", {}):
				if s["characters"].has(cid):
					s["characters"][cid]["xp"] = int(d["after"][cid])
		ITEM_GIVEN:
			var c3: Dictionary = s["characters"].get(d["char_id"], {})
			if not c3.is_empty():
				c3["inventory"] = d.get("inventory_after", c3.get("inventory", [])).duplicate(true)
				c3["gold"] = int(d.get("gold_after", c3.get("gold", 0)))
		PREFS_SET:
			s["prefs"][d["user_id"]] = d.get("prefs", {}).duplicate(true)
		CAMPAIGN_SETTING:
			s["settings"][d["key"]] = d["value"]
		FOG_CHANGED:
			var f: Dictionary = s["fog"].get(d["map_id"], {})
			f["enabled"] = bool(d.get("enabled", true))
			f["revealed"] = d.get("revealed", []).duplicate(true)
			s["fog"][d["map_id"]] = f
		FOG_REVEALED:
			var f2: Dictionary = s["fog"].get(str(d.get("map_id", "")), {})
			if not s["fog"].has(str(d.get("map_id", ""))):
				var mv: Dictionary = s["maps"].get(str(d.get("map_id", "")), {}).get("vision", {})
				f2 = {"enabled": bool(mv.get("enabled", true)), "revealed": (mv.get("revealed", []) as Array).duplicate(true),
					"explored": (mv.get("explored", []) as Array).duplicate(true)}
			var ex: Array = f2.get("explored", [])
			ex.append_array(d.get("cells", []))
			f2["explored"] = ex
			s["fog"][str(d.get("map_id", ""))] = f2
		MAP_SAVED:
			var nm := MapData.normalize(d["map"])
			s["maps"][nm["id"]] = nm
		MAP_DELETED:
			for k in ["maps", "fog"]:
				if s.has(k):      # hráč mlhu ve stavu nemá
					s[k].erase(str(d.get("map_id", "")))
		AdventureCommands.SAVED, AdventureCommands.DELETED:
			AdventureCommands.apply(s, str(ev.get("type", "")), d)
		TravelCommands.TIME, TravelCommands.SET:
			TravelCommands.apply(s, str(ev.get("type", "")), d)
		TradeCommands.LOOT_SAVED, TradeCommands.LOOT_TAKEN, TradeCommands.LOOT_DELETED, TradeCommands.SHOP_SAVED, TradeCommands.SHOP_STOCK, TradeCommands.SHOP_DELETED:
			TradeCommands.apply(s, str(ev.get("type", "")), d)
		DOOR_TOGGLED:
			var dm: Dictionary = s["maps"].get(str(d.get("map_id", "")), {})
			var wd := MapData.find_wall(dm.get("walls", []), str(d.get("door_id", "")))
			if not wd.is_empty() and d.has("state"):
				wd["state"] = str(d["state"])
				if d.has("kind") and MapData.DOOR_KINDS.has(str(d["kind"])):
					wd["kind"] = str(d["kind"])
		ENCOUNTER_SAVED:
			s["encounters"][d["encounter"]["id"]] = d["encounter"].duplicate(true)
		ENCOUNTER_DELETED:
			s["encounters"].erase(str(d.get("encounter_id", "")))
		WIKI_SAVED:
			s["wiki"][d["obj"]["id"]] = d["obj"].duplicate(true)
		WIKI_DELETED:
			s["wiki"].erase(str(d.get("wiki_id", "")))
		Exploration.STARTED, Exploration.ENDED, Exploration.TOKEN_MOVED, Exploration.TOKEN_SET, Exploration.TOKEN_REMOVED, \
				Exploration.POSITIONS, Exploration.HANDOUT_SENT:
			Exploration.apply(s, str(ev.get("type", "")), d)
		ROLL_REQUESTED:
			if not s.has("roll_requests"):
				s["roll_requests"] = {}
			s["roll_requests"][d["req"]["id"]] = d["req"].duplicate(true)
		ROLL_REQUEST_RESULT:
			if s.has("roll_requests"):
				s["roll_requests"].erase(str(d.get("req_id", "")))


# --- Zápis událostí --------------------------------------------------------------------

func next_group() -> String:
	return "g%d" % (seq + 1)


func record(events: Array) -> Array:
	# Zapíše už aplikované události (z enginu) do logu: přidělí seq a čas.
	var out: Array = []
	for ev in events:
		seq += 1
		ev["seq"] = seq
		ev["ts"] = int(Time.get_unix_time_from_system() * 1000.0)
		_track_combat(ev)
		SessionLog.track(state, ev, combat)
		_persist_event(ev)
		out.append(ev)
	_maybe_snapshot()
	return out


func emit(type: String, data: Dictionary, vis: String = "all", group: String = "") -> Dictionary:
	# Vytvoří událost, aplikuje ji a zapíše.
	seq += 1
	var ev := {"seq": seq, "ts": int(Time.get_unix_time_from_system() * 1000.0), "group": group if group != "" else "g%d" % seq,
		"type": type, "data": data, "vis": vis}
	apply(ev)
	_persist_event(ev)
	_maybe_snapshot()
	return ev


func _persist_event(ev: Dictionary) -> void:
	if persist:
		JsonUtil.append_line(dir.path_join("events.jsonl"), ev)


func _maybe_snapshot() -> void:
	_since_snapshot += 1
	if _since_snapshot >= SNAPSHOT_EVERY:
		save_snapshot()


func save_snapshot() -> void:
	_since_snapshot = 0
	if persist:
		JsonUtil.save_file_atomic(dir.path_join("snapshot.json"), {"seq": seq, "state": state, "combat": combat.data})


func save_meta() -> void:
	if persist:
		JsonUtil.save_file_atomic(dir.path_join("campaign.json"), meta(), " ")


func meta() -> Dictionary:
	return {"id": id, "name": state.get("name", ""), "dm": state.get("dm", ""), "members": state.get("members", {}),
		"invites": state.get("invites", {}), "settings": state.get("settings", {}), "seq": seq}


func save_pending() -> void:
	if not persist:
		return
	var p := dir.path_join("pending.json")
	if pending == null:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	else:
		JsonUtil.save_file_atomic(p, {"ctx": pending.to_dict(), "deadline": pending_deadline})


# --- Načtení ---------------------------------------------------------------------------

func load_from_disk() -> bool:
	JsonUtil.repair_lines(dir.path_join("events.jsonl"))
	var lines := JsonUtil.load_lines(dir.path_join("events.jsonl"))
	var snap: Dictionary = JsonUtil.load_file(dir.path_join("snapshot.json"), {})
	var start_seq := 0
	if not snap.is_empty():
		state = snap.get("state", {})
		combat = CombatState.new(snap.get("combat", {}))
		start_seq = int(snap.get("seq", 0))
	# Události před snapshotem jen sledujeme (kvůli undo v probíhajícím souboji), novější aplikujeme.
	combat_events = []
	for ev in lines:
		var s := int(ev.get("seq", 0))
		if s <= start_seq:
			_track_combat(ev)
		else:
			apply(ev)
		seq = maxi(seq, s)
	if not combat.is_active():
		combat_events = []
	normalize_maps()
	combat.invalidate_grid()
	_refresh_engine()
	var pend: Dictionary = JsonUtil.load_file(dir.path_join("pending.json"), {})
	if not pend.is_empty() and combat.is_active():
		pending = ResolutionContext.from_dict(pend.get("ctx", {}))
		pending_deadline = int(pend.get("deadline", 0))
	return not state.is_empty()


func normalize_maps() -> void:
	# Starý snapshot může nést mapy v1 a mřížku souboje v1 – převedou se na v2 (MapMigration).
	var maps: Dictionary = state.get("maps", {})
	for mid in maps.keys():
		if not MapData.is_v2(maps[mid]):
			maps[mid] = MapData.normalize(maps[mid])
	if combat.data.has("grid"):
		combat.data["grid"] = MapMigration.normalize_grid(combat.data["grid"])


func _refresh_engine() -> void:
	var hb: Dictionary = state.get("homebrew", {})
	engine.content = ContentDB.fresh_with_homebrew(hb) if not hb.is_empty() else ContentDB.load_default()


# --- Pomocné dotazy --------------------------------------------------------------------

func role_of(user_id: String) -> String:
	return str(state.get("members", {}).get(user_id, {}).get("role", ""))


func is_dm(user_id: String) -> bool:
	return role_of(user_id) == "dm"


func is_member(user_id: String) -> bool:
	return role_of(user_id) != ""


func characters_of(user_id: String) -> Array:
	var out: Array = []
	for cid in state.get("characters", {}):
		if str(state["characters"][cid].get("owner_user_id", "")) == user_id:
			out.append(cid)
	return out


func prefs_of(user_id: String) -> Dictionary:
	var p: Dictionary = {"physical": false, "oa_pref": "ask"}
	p.merge(state.get("prefs", {}).get(user_id, {}), true)
	return p


func fog_for(map_id: String) -> Dictionary:
	return Visibility.fog_of(state, map_id)
