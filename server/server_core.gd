# server_core.gd – jádro serveru nezávislé na transportu: spojení, přihlášení, seznam/založení/otevření kampaní,
# rozesílání filtrovaných událostí a stavu, timeouty reakcí. Herní příkazy zpracuje CommandRouter.
# Transport (WebSocket v server_main.gd nebo loopback pro hot-seat) volá connect_client / handle_text / tick
# a předá funkci `sender(conn_id, text)` pro odesílání.
class_name ServerCore
extends RefCounted

const TABLE_UID := "__table__"

const INVITE_ALPHABET := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"  # bez 0/O, 1/l/I

var data_dir: String = ""
var dev: bool = false
var auth: Auth
var campaigns: Dictionary = {}       # id -> Campaign (načtené)
var index: Dictionary = {}           # id -> meta (všechny kampaně na disku)
var conns: Dictionary = {}           # conn_id -> {user: {}, campaign_id, ip, token}
var sender: Callable                 # func(conn_id: int, text: String)
var router: CommandRouter
var now_override: int = -1
var log_enabled: bool = true
var assets: AssetStore
var downloads: Dictionary = {}       # conn_id -> [{asset_id, rid, index, total, size}] – stahování assetů po kouscích
var can_send: Callable               # func(conn_id) -> bool: transport stíhá (volné místo v bufferu); prázdné = vždy
var _crypto := Crypto.new()

const DOWNLOAD_CHUNKS_PER_PUMP := 4  # kousků na spojení za snímek (4 × 256 KiB)


func _init(dir: String, dev_mode: bool = false, send_fn: Callable = Callable()) -> void:
	data_dir = dir
	dev = dev_mode
	sender = send_fn
	DirAccess.make_dir_recursive_absolute(data_dir.path_join("campaigns"))
	auth = Auth.new(data_dir)
	assets = AssetStore.new(data_dir)
	router = CommandRouter.new(self)
	_load_index()
	if dev:
		DevSeed.seed(self)


func log_line(text: String) -> void:
	if log_enabled:
		print("[server] ", text)


func now_ms() -> int:
	return now_override if now_override >= 0 else int(Time.get_unix_time_from_system() * 1000.0)


# --- Kampaně na disku -----------------------------------------------------------------

func _load_index() -> void:
	index = {}
	var base := data_dir.path_join("campaigns")
	var d := DirAccess.open(base)
	if d == null:
		return
	for sub in d.get_directories():
		var meta: Dictionary = JsonUtil.load_file(base.path_join(sub).path_join("campaign.json"), {})
		if not meta.is_empty():
			index[sub] = meta


func campaign_dir(cid: String) -> String:
	return data_dir.path_join("campaigns").path_join(cid)


func get_campaign(cid: String) -> Campaign:
	if campaigns.has(cid):
		return campaigns[cid]
	if not index.has(cid):
		return null
	var c := Campaign.new(cid, campaign_dir(cid))
	if not c.load_from_disk():
		return null
	campaigns[cid] = c
	return c


func create_campaign(name: String, dm_user: Dictionary, cid: String = "") -> Campaign:
	if cid == "":
		cid = "c_" + _crypto.generate_random_bytes(5).hex_encode()
	var c := Campaign.new(cid, campaign_dir(cid))
	DirAccess.make_dir_recursive_absolute(c.dir)
	var st := Campaign.empty_state(cid, name, str(dm_user["id"]), str(dm_user["username"]))
	c.emit(Campaign.CAMPAIGN_CREATED, {"state": st}, "dm")
	c.emit(Campaign.INVITE_CREATED, {"code": new_invite_code()}, "dm")
	c.save_meta()
	campaigns[cid] = c
	index[cid] = c.meta()
	return c


func update_meta(c: Campaign) -> void:
	c.save_meta()
	index[c.id] = c.meta()


func new_invite_code() -> String:
	var b := _crypto.generate_random_bytes(8)
	var s := ""
	for i in 8:
		s += INVITE_ALPHABET[b[i] % INVITE_ALPHABET.length()]
	return s


func find_invite(code: String) -> String:
	code = code.strip_edges().to_upper()
	for cid in index:
		var inv: Dictionary = index[cid].get("invites", {})
		if inv.has(code) and bool(inv[code].get("active", false)):
			return cid
	return ""


# --- Spojení ----------------------------------------------------------------------------

func connect_client(conn_id: int, ip: String = "") -> void:
	conns[conn_id] = {"user": {}, "campaign_id": "", "ip": ip}
	send(conn_id, Protocol.HELLO, {"name": "Tabletop", "version": Protocol.APP_VERSION, "dev": dev})


func disconnect_client(conn_id: int) -> void:
	conns.erase(conn_id)
	downloads.erase(conn_id)


func send(conn_id: int, t: String, p: Dictionary = {}, id: String = "") -> void:
	if sender.is_valid():
		sender.call(conn_id, Protocol.make(t, p, id))


func send_error(conn_id: int, code: String, message: String, ref_id: String = "") -> void:
	send(conn_id, Protocol.ERROR, {"code": code, "message": message, "ref_id": ref_id}, ref_id)


func user_of(conn_id: int) -> Dictionary:
	return conns.get(conn_id, {}).get("user", {})


func handle_text(conn_id: int, text: String) -> void:
	var msg := Protocol.parse(text)
	if msg.is_empty():
		send_error(conn_id, "bad_message", "Neplatná zpráva.")
		return
	handle(conn_id, msg)


func handle(conn_id: int, msg: Dictionary) -> void:
	if not conns.has(conn_id):
		connect_client(conn_id)
	var t: String = msg["t"]
	var p: Dictionary = MessageSchema.clean(msg["p"])
	var rid: String = msg.get("id", "")
	match t:
		Protocol.PING:
			send(conn_id, Protocol.PONG, {"t": p.get("t", 0)}, rid)
			return
		Protocol.AUTH_REGISTER:
			var r := auth.register(str(p.get("username", "")), str(p.get("password", "")))
			if not r["ok"]:
				send_error(conn_id, r["code"], r["message"], rid)
				return
			var l := auth.login(str(p.get("username", "")), str(p.get("password", "")), conns[conn_id]["ip"])
			_auth_ok(conn_id, l["user"], l.get("token", ""), rid)
			return
		Protocol.AUTH_LOGIN:
			var l2 := auth.login(str(p.get("username", "")), str(p.get("password", "")), conns[conn_id]["ip"])
			if not l2["ok"]:
				send_error(conn_id, l2["code"], l2["message"], rid)
				return
			_auth_ok(conn_id, l2["user"], l2["token"], rid)
			return
		Protocol.AUTH_RESUME:
			var u := auth.resume(str(p.get("token", "")))
			if u.is_empty():
				send_error(conn_id, "bad_token", "Přihlášení vypršelo, přihlas se znovu.", rid)
				return
			_auth_ok(conn_id, u, str(p.get("token", "")), rid)
			return
		Protocol.AUTH_DEV:
			if not dev:
				send_error(conn_id, "dev_disabled", "Server neběží v režimu --dev.", rid)
				return
			var name := str(p.get("username", ""))
			if not ["dm", "hrac1", "hrac2", "hrac3"].has(name):
				send_error(conn_id, "bad_dev_user", "Dev uživatelé: dm, hrac1, hrac2, hrac3.", rid)
				return
			var du := auth.ensure_dev_user(name)
			_auth_ok(conn_id, du, auth.issue_token(str(du["id"])), rid)
			return
	var user := user_of(conn_id)
	if user.is_empty():
		send_error(conn_id, "not_logged_in", "Nejdřív se přihlas.", rid)
		return
	match t:
		Protocol.AUTH_LOGOUT:
			auth.revoke(str(p.get("token", "")))
			conns[conn_id]["user"] = {}
			conns[conn_id]["campaign_id"] = ""
			send(conn_id, Protocol.OK, {}, rid)
		Protocol.CAMPAIGN_LIST:
			send(conn_id, Protocol.CAMPAIGN_LIST_RESULT, {"campaigns": list_for(str(user["id"]))}, rid)
		Protocol.CAMPAIGN_CREATE:
			var nm := str(p.get("name", "")).strip_edges()
			if nm == "" or nm.length() > 60:
				send_error(conn_id, "bad_name", "Zadej název kampaně (max 60 znaků).", rid)
				return
			var c := create_campaign(nm, user)
			log_line("kampaň %s založena" % c.id)
			send(conn_id, Protocol.OK, {"campaign_id": c.id}, rid)
			send(conn_id, Protocol.CAMPAIGN_LIST_RESULT, {"campaigns": list_for(str(user["id"]))})
		Protocol.CAMPAIGN_JOIN:
			var cid := find_invite(str(p.get("invite_code", "")))
			if cid == "":
				send_error(conn_id, "bad_invite", "Neplatný zvací kód.", rid)
				return
			var c2 := get_campaign(cid)
			if not c2.is_member(str(user["id"])):
				var ev := c2.emit(Campaign.MEMBER_JOINED, {"user_id": user["id"], "username": user["username"], "role": "player"})
				update_meta(c2)
				broadcast(c2, [ev])
			send(conn_id, Protocol.OK, {"campaign_id": cid}, rid)
			send(conn_id, Protocol.CAMPAIGN_LIST_RESULT, {"campaigns": list_for(str(user["id"]))})
		Protocol.CAMPAIGN_OPEN:
			conns[conn_id]["view"] = "table" if str(p.get("view", "")) == "table" else ""
			open_campaign(conn_id, str(p.get("campaign_id", "")), int(p.get("last_seq", 0)), rid)
		Protocol.CAMPAIGN_CLOSE:
			conns[conn_id]["campaign_id"] = ""
			send(conn_id, Protocol.OK, {}, rid)
		Protocol.ASSET_UPLOAD_BEGIN, Protocol.ASSET_UPLOAD_CHUNK, Protocol.ASSET_UPLOAD_END, Protocol.ASSET_GET:
			_handle_asset(conn_id, user, t, p, rid)
		_:
			var camp := get_campaign(str(conns[conn_id].get("campaign_id", "")))
			if camp == null:
				send_error(conn_id, "no_campaign", "Nejdřív otevři kampaň.", rid)
				return
			router.handle(conn_id, camp, user, t, p, rid)


# --- Assety (obrázky map) --------------------------------------------------------------

func _handle_asset(conn_id: int, user: Dictionary, t: String, p: Dictionary, rid: String) -> void:
	var uid := str(user["id"])
	var r: Dictionary
	match t:
		Protocol.ASSET_UPLOAD_BEGIN:
			var camp := get_campaign(str(p.get("campaign_id", "")))
			if camp == null or not camp.is_dm(uid):
				send_error(conn_id, "dm_only", "Obrázky map nahrává jen DM kampaně.", rid)
				return
			r = assets.upload_begin(uid, camp.id, p, now_ms())
		Protocol.ASSET_UPLOAD_CHUNK:
			r = assets.upload_chunk(uid, p, now_ms())
		Protocol.ASSET_UPLOAD_END:
			r = assets.upload_end(uid, p, now_ms())
			if r.get("ok", false):
				log_line("asset %s nahrán (%d B)" % [str(r["asset_id"]).left(12), int(r["info"].get("size", 0))])
		Protocol.ASSET_GET:
			var aid := str(p.get("asset_id", ""))
			if not assets.has(aid) or not asset_allowed(uid, aid):
				send_error(conn_id, "no_asset", "Obrázek mapy není k dispozici.", rid)
				return
			queue_download(conn_id, aid, int(p.get("from", 0)), rid)
			return
	if not r.get("ok", false):
		send_error(conn_id, str(r.get("code", "error")), str(r.get("message", "Chyba.")), rid)
		return
	r.erase("ok")
	send(conn_id, Protocol.OK, r, rid)


func asset_allowed(uid: String, asset_id: String) -> bool:
	# DM kampaně, ke které asset patří, vždycky; hráč jen u map, které jsou aktivní nebo je družina už viděla,
	# a u obrázků z handoutů, které dostal.
	for cid in assets.info(asset_id).get("campaign_ids", []):
		var camp := get_campaign(str(cid))
		if camp == null or not camp.is_member(uid):
			continue
		if camp.is_dm(uid):
			return true
		var world: Dictionary = camp.state.get("world", {})
		if WestMarches.player_background(world, camp.state.get("travel", {}).get("trail", [])).get("asset_id") == asset_id:
			return true
		for ho in camp.state.get("handouts", {}).values():
			if ho.get("image") is Dictionary and str(ho["image"].get("asset_id", "")) == asset_id and str(ho.get("to", "")) in ["", uid]:
				return true
		var cmid := str(camp.combat.data.get("map_id", "")) if camp.combat.is_active() else ""
		for mid in AssetStore.map_ids_using(camp.state, asset_id):
			if AssetStore.player_may_see_map(camp.state, mid, cmid):
				return true
	return false


func map_background(uid: String, campaign_id: String, aid: String) -> Dictionary:
	# Bitevní mapa i svět používají ověřené rozměry a typ obrázku z indexu.
	if not assets.has(aid) or not asset_allowed(uid, aid):
		return {}
	var ai := assets.info(aid)
	assets.link_campaign(aid, campaign_id)
	return {"asset_id": aid, "mime": ai["mime"], "width_px": int(ai["width_px"]), "height_px": int(ai["height_px"])}


func queue_download(conn_id: int, asset_id: String, from: int, rid: String) -> void:
	var size := int(assets.info(asset_id).get("size", 0))
	var total := int(ceil(size / float(AssetStore.CHUNK_BYTES)))
	var q: Array = downloads.get(conn_id, [])
	q = q.filter(func(d): return d["asset_id"] != asset_id)
	q.append({"asset_id": asset_id, "rid": rid, "index": clampi(from, 0, total), "total": total, "size": size})
	downloads[conn_id] = q


func pump_downloads() -> void:
	# Volá transport každý snímek: pošle pár kousků na spojení, jen když transport stíhá (can_send).
	for conn_id in downloads.keys():
		if not conns.has(conn_id):
			downloads.erase(conn_id)
			continue
		var q: Array = downloads[conn_id]
		var sent := 0
		var f: FileAccess = null
		var open_id := ""
		while not q.is_empty() and sent < DOWNLOAD_CHUNKS_PER_PUMP:
			if can_send.is_valid() and not bool(can_send.call(conn_id)):
				break
			var d: Dictionary = q[0]
			if int(d["index"]) >= int(d["total"]):
				send(conn_id, Protocol.ASSET_DONE, {"asset_id": d["asset_id"], "size": d["size"], "total": d["total"],
					"mime": str(assets.info(d["asset_id"]).get("mime", ""))}, str(d["rid"]))
				q.pop_front()
				continue
			if open_id != d["asset_id"]:
				f = FileAccess.open(assets.path(d["asset_id"]), FileAccess.READ)
				open_id = d["asset_id"]
			if f == null:
				send_error(conn_id, "no_asset", "Obrázek mapy se nepodařilo načíst.", str(d["rid"]))
				q.pop_front()
				open_id = ""
				continue
			f.seek(int(d["index"]) * AssetStore.CHUNK_BYTES)
			var part := f.get_buffer(AssetStore.CHUNK_BYTES)
			send(conn_id, Protocol.ASSET_CHUNK, {"asset_id": d["asset_id"], "index": d["index"], "total": d["total"],
				"size": d["size"], "data_b64": Marshalls.raw_to_base64(part)})
			d["index"] = int(d["index"]) + 1
			sent += 1
		if q.is_empty():
			downloads.erase(conn_id)


func _auth_ok(conn_id: int, u: Dictionary, token: String, rid: String) -> void:
	conns[conn_id]["user"] = u
	log_line("přihlášen %s" % u.get("username", "?"))
	send(conn_id, Protocol.AUTH_OK, {"token": token, "user": auth.public_user(u), "dev": dev}, rid)


func list_for(uid: String) -> Array:
	var out: Array = []
	for cid in index:
		var m: Dictionary = index[cid]
		var mem: Dictionary = m.get("members", {})
		if mem.has(uid):
			out.append({"id": cid, "name": m.get("name", ""), "role": mem[uid].get("role", "player"),
				"dm_name": mem.get(m.get("dm", ""), {}).get("name", ""), "members": mem.size()})
	out.sort_custom(func(a, b): return str(a["name"]) < str(b["name"]))
	return out


func open_campaign(conn_id: int, cid: String, last_seq: int, rid: String = "") -> void:
	var user := user_of(conn_id)
	var camp := get_campaign(cid)
	if camp == null or not camp.is_member(str(user["id"])):
		send_error(conn_id, "no_access", "Kampaň neexistuje nebo k ní nemáš přístup.", rid)
		return
	conns[conn_id]["campaign_id"] = cid
	var uid := view_uid(conn_id)
	var is_dm := camp.is_dm(uid)
	# Události od last_seq (reconnect) – jen ty, které uživatel smí vidět.
	if last_seq > 0 and last_seq < camp.seq:
		var evs: Array = []
		for ev in JsonUtil.load_lines(camp.dir.path_join("events.jsonl")) if camp.persist else []:
			if int(ev.get("seq", 0)) > last_seq:
				var f := Visibility.filter_event(ev, uid, is_dm, camp.combat.data, camp.state)
				if not f.is_empty():
					evs.append(f)
		if evs.size() > 0 and evs.size() < 500:
			send(conn_id, Protocol.EVENTS, {"events": evs, "catch_up": true})
	send(conn_id, Protocol.CAMPAIGN_SNAPSHOT, view_for(camp, uid), rid)


# --- Pohled na stav a rozesílání ------------------------------------------------------------

func prompt_for(camp: Campaign, uid: String) -> Dictionary:
	if camp.pending == null or camp.pending.prompt.is_empty():
		return {}
	var p: Dictionary = camp.pending.prompt
	if str(p.get("to", "")) != uid and not camp.is_dm(uid):
		return {}
	var out: Dictionary = p.duplicate(true)
	out["remaining_ms"] = maxi(0, camp.pending_deadline - now_ms()) if camp.pending_deadline > 0 else 0
	out["mine"] = str(p.get("to", "")) == uid or (str(p.get("to", "")) == "dm" and camp.is_dm(uid))
	return out


func view_uid(conn_id: int) -> String:
	# Režim stolu (?view=table) vidí hru jako hráč bez postav – pod zvláštním id, které není členem kampaně.
	var cinfo: Dictionary = conns.get(conn_id, {})
	if str(cinfo.get("view", "")) == "table":
		return TABLE_UID
	return str(cinfo.get("user", {}).get("id", ""))


func view_for(camp: Campaign, uid: String) -> Dictionary:
	var is_dm := camp.is_dm(uid)
	var map_id := str(camp.combat.data.get("map_id", ""))
	var fog := Visibility.player_sight(camp.state, map_id, uid, camp.combat.data) if map_id != "" and not is_dm else {}
	var camp_view := Visibility.filter_campaign(camp.state, uid, is_dm)
	camp_view.erase("explore")
	return {"seq": camp.seq, "campaign": camp_view, "explore": Exploration.view(camp.state, uid, is_dm),
		"combat": combat_view(camp, fog, uid, is_dm),
		"you": {"user_id": uid, "role": camp.role_of(uid), "is_dm": is_dm, "characters": camp.characters_of(uid),
			"prefs": camp.prefs_of(uid)},
		"prompt": prompt_for(camp, uid)}


func combat_view(camp: Campaign, fog: Dictionary, uid: String, is_dm: bool) -> Dictionary:
	var out := Visibility.filter_combat(camp.combat.data, fog, uid, is_dm)
	if is_dm and camp.combat.is_active():
		out["auto"] = AutoDriver.view(camp)
	return out


func broadcast(camp: Campaign, events: Array) -> void:
	# Každému připojenému členovi kampaně pošle jeho filtrované události a aktuální stav.
	events = events + reveal_vision(camp)
	var combat_only := true
	for ev in events:
		var t: String = ev.get("type", "")
		if not (EventTypes.COMBAT_SCOPE.has(t) or t == EventTypes.UNDO):
			combat_only = false
	for conn_id in conns:
		var cinfo: Dictionary = conns[conn_id]
		if cinfo.get("campaign_id", "") != camp.id or cinfo.get("user", {}).is_empty():
			continue
		var uid := view_uid(conn_id)
		var is_dm := camp.is_dm(uid)
		var evs: Array = []
		for ev in events:
			var f := Visibility.filter_event(ev, uid, is_dm, camp.combat.data, camp.state)
			if not f.is_empty():
				evs.append(f)
		if evs.size() > 0:
			send(conn_id, Protocol.EVENTS, {"events": evs})
		if combat_only:
			var map_id := str(camp.combat.data.get("map_id", ""))
			var fog := Visibility.player_sight(camp.state, map_id, uid, camp.combat.data) if map_id != "" and not is_dm else {}
			send(conn_id, Protocol.STATE_PATCH, {"seq": camp.seq,
				"combat": combat_view(camp, fog, uid, is_dm), "prompt": prompt_for(camp, uid)})
		else:
			send(conn_id, Protocol.STATE_PATCH, view_for(camp, uid))
	if camp.pending != null and not camp.pending.prompt.is_empty():
		_notify_prompt(camp)


func reveal_vision(camp: Campaign) -> Array:
	# Dynamický výhled: co družina nově uviděla (průzkum i souboj), se zapíše jako prozkoumané (fog_revealed).
	var out: Array = []
	var maps := {}
	if str(camp.state.get("explore", {}).get("map_id", "")) != "":
		maps[str(camp.state["explore"]["map_id"])] = true
	var cd: Dictionary = camp.combat.data
	if bool(cd.get("active", false)) and str(cd.get("map_id", "")) != "":
		maps[str(cd["map_id"])] = true
	for mid in maps:
		var cells := Vision.newly_seen(camp.state, mid, cd)
		if cells.size() > 0:
			out.append(camp.emit(Campaign.FOG_REVEALED, {"map_id": mid, "cells": cells, "reason": "vision"}, "all"))
	return out


func _notify_prompt(camp: Campaign) -> void:
	var p: Dictionary = camp.pending.prompt
	for conn_id in conns:
		var cinfo: Dictionary = conns[conn_id]
		if cinfo.get("campaign_id", "") != camp.id or cinfo.get("user", {}).is_empty():
			continue
		var uid := view_uid(conn_id)
		if str(p.get("to", "")) == uid or camp.is_dm(uid):
			send(conn_id, Protocol.REACTION_PROMPT, prompt_for(camp, uid))


func connected_users(camp: Campaign) -> Array:
	var out: Array = []
	for conn_id in conns:
		var cinfo: Dictionary = conns[conn_id]
		if cinfo.get("campaign_id", "") == camp.id and not cinfo.get("user", {}).is_empty():
			var uid := str(cinfo["user"]["id"])
			if not out.has(uid):
				out.append(uid)
	return out


# --- Čas ------------------------------------------------------------------------------------

func tick() -> void:
	# Volá se pravidelně: výzvy po timeoutu = automaticky „ne“.
	var now := now_ms()
	for cid in campaigns:
		var camp: Campaign = campaigns[cid]
		if camp.pending != null and camp.pending_deadline > 0 and now >= camp.pending_deadline:
			var kind := str(camp.pending.prompt.get("kind", ""))
			log_line("timeout výzvy %s v kampani %s" % [kind, cid])
			router.answer_pending(camp, {"choice": "no", "timeout": true})
		AutoDriver.tick(router, camp)
