# client_main.gd – vstup klienta: připojení k serveru (WebSocket) nebo lokální hra (server v procesu, hot-seat),
# přihlášení (heslo / token / --dev-user), přepínání obrazovek (přihlášení → kampaně → kampaň ↔ souboj, tvorba
# postavy, karta postavy). Argumenty: --server-url=ws://… --dev-user=dm --local. Na webu se adresa serveru
# odvodí z URL stránky (Protocol.web_server_url).
extends Node

const PREFS_PATH := "user://client_prefs.json"

var args: Dictionary = {}
var conn = null                    # NetClient nebo LoopbackClient
var cs := ClientState.new()
var db: ContentDB
var ui: Control
var screen: Control
var screen_kind := ""
var overlay: Control
var toast: Label
var _toast_t := 0.0
var server_url := ""
var server_dev := false
var local_core: ServerCore = null
var local_data_dir := "user://local_server"
var dev_user := ""
var auto_open := ""
var remember := true
var user: Dictionary = {}
var prefs: Dictionary = {}
var stay_in_lobby := false
var _was_in_combat := false
var _was_exploring := false
var table_mode := false
var _status_text := ""
var _roll_panel: Control = null
var _hb_hash := 0


func _ready() -> void:
	DisplayServer.window_set_title("Tabletop" + ((" – " + str(args["dev-user"])) if args.has("dev-user") else ""))
	db = ContentDB.fresh_with_homebrew({})     # vlastní instance: homebrew kampaně se do ní doplňuje (rebase)
	var juice := Juice.new()
	# V demu se třemi okny je při prvním spuštění slyšet jen DM.
	if args.has("tile") and str(args.get("dev-user", "")) in ["hrac1", "hrac2"]:
		juice.sound = false
		juice.prefs_path = "user://juice_%s.json" % args["dev-user"]
	add_child(juice)
	var loaded = JsonUtil.load_file(PREFS_PATH, {})
	prefs = loaded if loaded is Dictionary else {}
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.theme = UITheme.build()
	layer.add_child(ui)
	var bg := ColorRect.new()
	bg.color = UISkin.BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.add_child(bg)
	toast = UITheme.label("", 17)
	toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.add_theme_constant_override("outline_size", 6)
	toast.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	toast.z_index = 100
	cs.changed.connect(_on_state_changed)
	cs.server_error.connect(_on_server_error)
	cs.campaigns_listed.connect(func(_l):
		if screen is CampaignListScreen:
			(screen as CampaignListScreen).refresh())
	get_tree().root.size_changed.connect(_update_scale)
	if args.has("tile") and not OS.has_feature("web"):
		_apply_tile(str(args["tile"]))
	_update_scale()
	if OS.has_feature("web"):
		# Web: ?dev=dm (jen vývojový server) a ?campaign=<id> jako ekvivalent --dev-user / --campaign
		var q := _web_query()
		if q.has("dev") and not args.has("dev-user"):
			args["dev-user"] = q["dev"]
		if q.has("campaign"):
			args["campaign"] = q["campaign"]
		if q.has("view"):
			args["view"] = q["view"]
	table_mode = str(args.get("view", "")) == "table"
	if table_mode:
		DisplayServer.window_set_title("Tabletop – stůl")
	if args.has("dev-user"):
		dev_user = str(args["dev-user"])
		auto_open = str(args.get("campaign", "demo"))
	_show_login()
	ui.add_child(toast)
	if args.has("local"):
		start_local()
	else:
		_connect(_initial_url())


func _apply_tile(spec: String) -> void:
	# --tile=i/n: rozmístí okna vedle sebe (run_local.sh). Pro 3 okna: DM vlevo na půl obrazovky,
	# hráči vpravo nad sebou (čitelnější než tři úzké sloupce).
	var parts := spec.split("/")
	if parts.size() != 2:
		return
	var i := int(parts[0])
	var n := maxi(1, int(parts[1]))
	var r := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var title_h := 28
	var rect := Rect2i()
	if n == 3:
		var half := r.size.x / 2
		if i == 0:
			rect = Rect2i(r.position.x, r.position.y + title_h, half, r.size.y - title_h)
		else:
			var hh := (r.size.y - 2 * title_h) / 2
			rect = Rect2i(r.position.x + half, r.position.y + title_h + (i - 1) * (hh + title_h), r.size.x - half, hh)
	else:
		var w := r.size.x / n
		rect = Rect2i(r.position.x + i * w, r.position.y + title_h, w, r.size.y - title_h)
	DisplayServer.window_set_size(rect.size)
	DisplayServer.window_set_position(rect.position)


func _update_scale() -> void:
	# Měřítko UI podle velikosti okna (základ 1600×900); funguje i na Retina, kde má okno víc pixelů.
	var s := Vector2(DisplayServer.window_get_size())
	var f := clampf(minf(s.x / 1600.0, s.y / 900.0), 0.6, 2.5)
	if s.x < s.y * 0.8:
		# Na výšku (telefon): měřítko podle šířky, aby text zůstal čitelný; obrazovky přepnou na úzké rozvržení.
		f = clampf(s.x / 480.0, 0.6, 3.0)
	if absf(get_tree().root.content_scale_factor - f) > 0.01:
		get_tree().root.content_scale_factor = f


func _web_query() -> Dictionary:
	var out := {}
	var href := str(JavaScriptBridge.eval("window.location.search", true))
	for part in href.trim_prefix("?").split("&", false):
		var kv := part.split("=", true, 1)
		out[kv[0].uri_decode()] = kv[1].uri_decode() if kv.size() > 1 else ""
	return out


func _initial_url() -> String:
	if args.has("server-url"):
		return str(args["server-url"])
	if OS.has_feature("web"):
		var href = JavaScriptBridge.eval("window.location.href", true)
		return Protocol.web_server_url(str(href))
	return str(prefs.get("server_url", "ws://127.0.0.1:%d" % Protocol.DEFAULT_PORT))


func _save_prefs() -> void:
	JsonUtil.save_file_atomic(PREFS_PATH, prefs, "\t")


# --- Spojení -------------------------------------------------------------------------------

func _connect(url: String) -> void:
	if conn != null:
		conn.close()
	server_url = url
	var nc := NetClient.new()
	nc.message.connect(_on_message)
	nc.connected.connect(_on_connected)
	nc.disconnected.connect(_on_disconnected)
	conn = nc
	AssetCache.get_shared().conn = nc
	AssetCache.get_shared().local_store = null
	_set_status("Připojuji k %s…" % url)
	nc.connect_to(url)


func start_local() -> void:
	# Lokální hra: server běží uvnitř aplikace (data v user://local_server), přihlásí se dev uživatel DM.
	if conn != null:
		conn.close()
	if local_core == null:
		var dir := ProjectSettings.globalize_path(local_data_dir)
		DirAccess.make_dir_recursive_absolute(dir)
		local_core = ServerCore.new(dir, true)
		local_core.log_enabled = false
		DevSeed.seed(local_core)
	var lc := LoopbackClient.new(local_core)
	lc.message.connect(_on_message)
	lc.connected.connect(_on_connected)
	conn = lc
	AssetCache.get_shared().conn = lc
	AssetCache.get_shared().local_store = local_core.assets
	server_url = "lokálně"
	if dev_user == "":
		dev_user = "dm"
		auto_open = "demo"
	lc.connect_to()


func _process(delta: float) -> void:
	if conn != null:
		conn.poll()
	AssetCache.get_shared().poll()
	if local_core != null:
		local_core.tick()
	if _toast_t > 0.0:
		_toast_t -= delta
		toast.modulate.a = clampf(_toast_t / 0.6, 0.0, 1.0)


func _on_connected() -> void:
	_set_status("Připojeno k %s" % server_url)
	if not user.is_empty():
		return  # obnovu po výpadku řeší NetClient (token + znovuotevření kampaně)
	if dev_user != "":
		conn.request(Protocol.AUTH_DEV, {"username": dev_user})
	elif str(prefs.get("tokens", {}).get(server_url, "")) != "":
		conn.request(Protocol.AUTH_RESUME, {"token": str(prefs["tokens"][server_url])})


func _on_disconnected() -> void:
	_set_status("Spojení se serverem ztraceno – zkouším znovu…", true)
	show_toast("Spojení přerušeno, obnovuji…", true)


func _set_status(t: String, err: bool = false) -> void:
	_status_text = t
	if screen is LoginScreen:
		(screen as LoginScreen).set_status(t, err)


func send(t: String, p: Dictionary = {}) -> void:
	if conn != null:
		conn.request(t, p)


# --- Zprávy ze serveru ----------------------------------------------------------------------

func _on_message(t: String, p: Dictionary, _id: String) -> void:
	if t == Protocol.ASSET_CHUNK:
		AssetCache.get_shared().on_message(t, p)
		return
	match t:
		Protocol.HELLO:
			server_dev = bool(p.get("dev", false))
			if screen is LoginScreen:
				(screen as LoginScreen).set_dev(server_dev)
		Protocol.AUTH_OK:
			var first := user.is_empty()
			user = p.get("user", {})
			if remember and dev_user == "" and local_core == null:
				var toks: Dictionary = prefs.get("tokens", {})
				toks[server_url] = str(p.get("token", ""))
				prefs["tokens"] = toks
				_save_prefs()
			if first:
				if auto_open != "":
					var cid := auto_open
					auto_open = ""
					conn.request(Protocol.CAMPAIGN_OPEN, {"campaign_id": cid, "last_seq": 0, "view": "table" if table_mode else ""})
				else:
					_show_list()
				conn.request(Protocol.CAMPAIGN_LIST)
		Protocol.OK:
			if p.has("campaign_id") and screen is CampaignListScreen:
				open_campaign(str(p["campaign_id"]))
	cs.handle(t, p)
	if t == Protocol.EVENTS and not table_mode:
		for e in p.get("events", []):
			if e.get("type", "") == Exploration.HANDOUT_SENT and not cs.is_dm() and not bool(p.get("catch_up", false)):
				HandoutView.show_handout(ui, e.get("data", {}).get("handout", {}))
	if t == Protocol.EVENTS and not bool(p.get("catch_up", false)) and not (screen is CombatScreen) and not (screen is ExploreScreen):
		for e in p.get("events", []):
			if e.get("type", "") == Campaign.ROLL_REQUEST_RESULT:
				var d: Dictionary = e.get("data", {})
				var msg := "%s: %s = %d" % [str(d.get("char_name", "")), RollRequest.label_of(str(d.get("kind", "")), str(d.get("key", ""))), int(d.get("total", 0))]
				if d.has("success"):
					msg += " – " + ("úspěch" if bool(d["success"]) else "neúspěch")
				show_toast(msg)
	if t == Protocol.CAMPAIGN_SNAPSHOT:
		# Po (znovu)otevření kampaně: přerušená stahování obrázků map pokračují od posledního kousku.
		AssetCache.get_shared().resume()
		if not (screen_kind in ["campaign", "combat", "creator", "explore", "table"]):
			_show_campaign_or_combat()


func _on_server_error(code: String, message: String) -> void:
	if code == "bad_token":
		var toks: Dictionary = prefs.get("tokens", {})
		toks.erase(server_url)
		prefs["tokens"] = toks
		_save_prefs()
		user = {}
	if screen is LoginScreen:
		(screen as LoginScreen).set_status(message, true)
	elif screen is CampaignListScreen:
		(screen as CampaignListScreen).set_status(message, true)
	elif not (screen is CombatScreen):
		show_toast(message, true)


func _on_state_changed() -> void:
	var hbh := hash(JSON.stringify(cs.campaign.get("homebrew", {})))
	if hbh != _hb_hash:
		_hb_hash = hbh
		db.rebase(cs.campaign.get("homebrew", {}))
	_update_roll_request()
	var inc := cs.in_combat()
	var exp := cs.exploring()
	if (inc and not _was_in_combat) or (exp and not _was_exploring):
		stay_in_lobby = false
	var combat_ended := _was_in_combat and not inc
	_was_in_combat = inc
	_was_exploring = exp
	if table_mode:
		if screen_kind in ["campaign", "combat", "explore"]:
			_show_table()
		return
	if not (screen_kind in ["campaign", "combat", "explore"]):
		return
	var want := _wanted_screen()
	if want == screen_kind:
		return
	if combat_ended:
		show_toast("Souboj skončil.")
	match want:
		"combat": _show_combat()
		"explore": _show_explore()
		_: _show_campaign()


func _wanted_screen() -> String:
	if stay_in_lobby:
		return "campaign"
	if cs.in_combat():
		return "combat"
	if cs.exploring():
		return "explore"
	return "campaign"


func _update_roll_request() -> void:
	# Žádost DM o hod pro tohoto hráče: panel nahoře uprostřed, dokud ji hráč nevyřídí.
	var req := {}
	for rid in cs.campaign.get("roll_requests", {}):
		var r: Dictionary = cs.campaign["roll_requests"][rid]
		if str(r.get("user_id", "")) == cs.user_id():
			req = r
			break
	var cur_id := str(_roll_panel.get_meta("req_id", "")) if _roll_panel != null and is_instance_valid(_roll_panel) else ""
	if str(req.get("id", "")) == cur_id:
		return
	if _roll_panel != null and is_instance_valid(_roll_panel):
		_roll_panel.queue_free()
	_roll_panel = null
	if req.is_empty():
		return
	var physical := bool(cs.you.get("prefs", {}).get("physical", false))
	_roll_panel = RollRequest.build_player_panel(req, physical, func(t, p): send(t, p))
	_roll_panel.set_meta("req_id", str(req.get("id", "")))
	ui.add_child(_roll_panel)
	_roll_panel.reset_size()
	_roll_panel.position = Vector2((ui.size.x - _roll_panel.size.x) / 2.0, 110)


# --- Obrazovky -------------------------------------------------------------------------------

func _set_screen(s: Control, kind: String) -> void:
	if screen != null:
		screen.queue_free()
	_close_overlay()
	screen = s
	screen_kind = kind
	ui.add_child(s)
	ui.move_child(s, 1)


func _show_login() -> void:
	var s := LoginScreen.new()
	s.server_url = server_url if server_url != "" else _initial_url()
	s.login.connect(func(u, pw, rem):
		remember = rem
		dev_user = ""
		conn.request(Protocol.AUTH_LOGIN, {"username": u, "password": pw}))
	s.register.connect(func(u, pw, rem):
		remember = rem
		dev_user = ""
		conn.request(Protocol.AUTH_REGISTER, {"username": u, "password": pw}))
	s.dev_login.connect(func(u):
		dev_user = u
		auto_open = "demo"
		conn.request(Protocol.AUTH_DEV, {"username": u}))
	s.change_server.connect(func(url):
		if url == "":
			return
		prefs["server_url"] = url
		_save_prefs()
		local_core = null
		_connect(url))
	s.play_local.connect(func():
		dev_user = ""
		start_local())
	_set_screen(s, "login")
	s.set_dev(server_dev)
	s.set_status(_status_text)


func _show_list() -> void:
	var s := CampaignListScreen.new()
	s.cs = cs
	s.username = str(user.get("username", ""))
	s.open_campaign.connect(open_campaign)
	s.create_campaign.connect(func(n): conn.request(Protocol.CAMPAIGN_CREATE, {"name": n}))
	s.join_campaign.connect(func(code): conn.request(Protocol.CAMPAIGN_JOIN, {"invite_code": code}))
	s.logout.connect(_logout)
	_set_screen(s, "list")
	conn.request(Protocol.CAMPAIGN_LIST)


func open_campaign(cid: String) -> void:
	cs.reset_campaign()
	conn.request(Protocol.CAMPAIGN_OPEN, {"campaign_id": cid, "last_seq": 0, "view": "table" if table_mode else ""})


func _logout() -> void:
	conn.request(Protocol.AUTH_LOGOUT, {"token": str(conn.token)})
	var toks: Dictionary = prefs.get("tokens", {})
	toks.erase(server_url)
	prefs["tokens"] = toks
	_save_prefs()
	user = {}
	dev_user = ""
	cs.reset_campaign()
	_show_login()


func _show_campaign_or_combat() -> void:
	if table_mode:
		_show_table()
		return
	match _wanted_screen():
		"combat": _show_combat()
		"explore": _show_explore()
		_: _show_campaign()


func _show_explore() -> void:
	var s := ExploreScreen.new()
	s.setup(cs)
	s.send.connect(send)
	s.leave.connect(func():
		stay_in_lobby = true
		_show_campaign())
	_set_screen(s, "explore")


func _show_table() -> void:
	var s := TableScreen.new()
	s.setup(cs)
	s.back.connect(func():
		conn.request(Protocol.CAMPAIGN_CLOSE, {})
		cs.reset_campaign()
		_show_list())
	_set_screen(s, "table")


func _show_campaign() -> void:
	var s := CampaignScreen.new()
	s.setup(cs, db)
	s.send.connect(send)
	s.back.connect(func():
		conn.request(Protocol.CAMPAIGN_CLOSE, {})
		cs.reset_campaign()
		_show_list())
	s.to_combat.connect(func():
		stay_in_lobby = false
		_show_campaign_or_combat())
	s.new_character.connect(_show_creator)
	s.show_sheet.connect(_show_sheet)
	s.set_prefs.connect(func(pp): send(Protocol.PREFS_SET, pp))
	s.edit_map.connect(_show_editor)
	s.edit_encounter.connect(_show_encounter_editor)
	s.new_adventure.connect(_show_adventure)
	s.make_ambush.connect(_make_ambush)
	_set_screen(s, "campaign")


func _show_editor(map_id: String) -> void:
	var s := MapEditor.new()
	s.setup(cs, map_id)
	s.save_map.connect(func(m):
		conn.request("dm.save_map", {"map": m}, func(t, p):
			if t == Protocol.OK:
				show_toast("Mapa uložena.")
			else:
				show_toast(str(p.get("message", "Chyba")), true)))
	s.close.connect(_show_campaign)
	_set_screen(s, "editor")


func _make_ambush(event: Dictionary) -> void:
	# Setkání na cestě: vygenerovat a namalovat mapu, uložit ji i se soubojem a nabídnout začátek.
	show_toast("Maluju mapu okolí…")
	await get_tree().process_frame
	await get_tree().process_frame
	var ids: Array = TradeCommands.party(cs.campaign)
	var a := AmbushGen.make(event, ids.size(), randi() % 1000000, db)
	var img: Image = await MapPainter.paint(self, a["gen"])
	var fail := func(m): show_toast("Nepovedlo se: " + str(m), true)
	var save := func():
		conn.request("dm.save_map", {"map": a["map"]}, func(t, p):
			if t != Protocol.OK:
				fail.call(p.get("message", ""))
				return
			conn.request("dm.save_encounter", {"encounter": a["encounter"]}, func(t2, p2):
				if t2 != Protocol.OK:
					fail.call(p2.get("message", ""))
					return
				send("dm.set_travel", {"travel": {"clear": "event"}})
				if screen is CampaignScreen:
					(screen as CampaignScreen)._dialog("Souboj je připravený", UITheme.para("Najdeš ho v sekci Souboje. Začít hned?", UITheme.SIZE_BODY, UISkin.TEXT, 320), "Začít", func():
						send("dm.start_combat", {"encounter_id": a["encounter"]["id"], "character_ids": ids}))))
	if img == null:
		save.call()
		return
	var grid: Dictionary = a["map"]["grid"]
	grid["cell_px"] = float(img.get_width()) / float(a["gen"]["cols"])
	var res := MapImport.finalize(img, grid)
	AssetCache.get_shared().upload(str(cs.campaign.get("id", "")), res["bytes"], func(ok: bool, id_or_msg: String, _info: Dictionary):
		if not ok:
			fail.call(id_or_msg)
			return
		a["map"]["background"] = {"asset_id": id_or_msg, "mime": str(res["mime"]), "width_px": int(res["width"]), "height_px": int(res["height"])}
		a["map"]["grid"]["cell_px"] = res["grid"]["cell_px"]
		a["map"]["grid"]["offset_px"] = res["grid"]["offset_px"]
		save.call())


func _show_adventure() -> void:
	var s := AdventureScreen.new()
	s.setup(cs, db)
	s.save_adventure.connect(func(pack):
		conn.request("dm.save_adventure", pack, func(t, p):
			if t == Protocol.OK:
				show_toast("Výprava uložena.")
				_show_campaign()
				(screen as CampaignScreen).open_tab("Výpravy")
			elif is_instance_valid(s):
				s.failed(str(p.get("message", "Chyba")))))
	s.close.connect(_show_campaign)
	_set_screen(s, "adventure")


func _show_encounter_editor(encounter_id: String) -> void:
	var s := EncounterEditor.new()
	s.setup(cs, db, encounter_id)
	s.save_encounter.connect(func(en):
		conn.request("dm.save_encounter", {"encounter": en}, func(t, p):
			if t == Protocol.OK:
				show_toast("Encounter uložen.")
			else:
				show_toast(str(p.get("message", "Chyba")), true)))
	s.close.connect(_show_campaign)
	_set_screen(s, "encounter")


func _show_combat() -> void:
	var s := CombatScreen.new()
	s.setup(cs)
	s.send.connect(send)
	s.leave.connect(func():
		stay_in_lobby = true
		_show_campaign())
	_set_screen(s, "combat")


func _show_creator() -> void:
	var s := CharacterCreator.new()
	s.setup(cs, db)
	s.cancel.connect(_show_campaign)
	s.request_rolls.connect(func(): send(Protocol.CHAR_ROLL_ABILITIES, {}))
	s.submit.connect(func(choices):
		conn.request(Protocol.CHAR_CREATE, {"choices": choices}, func(t, p):
			if t == Protocol.OK:
				show_toast("Postava odeslána." if not cs.is_dm() else "Postava vytvořena.")
				_show_campaign()
			else:
				show_toast(str(p.get("message", "Chyba")), true)))
	_set_screen(s, "creator")


func _show_sheet(char_id: String) -> void:
	var ch: Dictionary = cs.campaign.get("characters", {}).get(char_id, {})
	if ch.is_empty():
		return
	_close_overlay()
	var sh := CharacterSheet.new()
	ui.add_child(sh)
	ui.move_child(sh, ui.get_child_count() - 2)
	sh.dm = cs.is_dm()
	sh.clock = int(cs.campaign.get("clock", Lasting.START))
	sh.in_combat = cs.in_combat() and cs.combat.get("creatures", {}).has("pc_" + char_id)
	for oid in cs.campaign.get("characters", {}):
		var oc: Dictionary = cs.campaign["characters"][oid]
		if oid != char_id and bool(oc.get("approved", false)) and not bool(oc.get("dead", false)):
			sh.party.append({"id": oid, "name": str(oc.get("name", ""))})
	var editable := cs.is_dm() or str(ch.get("owner_user_id", "")) == cs.user_id()
	sh.show_character(ch, db, editable, _live_resources(char_id))
	sh.close.connect(_close_overlay)
	sh.resource_change.connect(func(cid, res, delta): send(Protocol.CHAR_RESOURCE, {"char_id": cid, "resource": res, "delta": delta}))
	# Karta se překreslí, když se postava (nebo její tvor v souboji) změní.
	var last := [hash(JSON.stringify([ch, _live_resources(char_id)]))]
	var upd := func():
		if is_instance_valid(sh) and overlay == sh:
			var ch3: Dictionary = cs.campaign.get("characters", {}).get(char_id, {})
			var h := hash(JSON.stringify([ch3, _live_resources(char_id)]))
			if not ch3.is_empty() and h != last[0] and not UITheme.editing_inside(sh):
				last[0] = h
				sh.show_character(ch3, db, editable, _live_resources(char_id))
	cs.changed.connect(upd)
	sh.tree_exiting.connect(func(): cs.changed.disconnect(upd))
	sh.save_notes.connect(func(cid, notes):
		send(Protocol.CHAR_UPDATE, {"char_id": cid, "notes": notes})
		show_toast("Poznámky uloženy."))
	sh.portrait_change.connect(func(cid, id):
		send(Protocol.CHAR_UPDATE, {"char_id": cid, "portrait": id})
		show_toast("Portrét změněn."))
	sh.item_op.connect(func(p): send(Protocol.CHAR_ITEM, p))
	sh.companion_op.connect(func(p): send(Protocol.CHAR_COMPANION, p))
	sh.lasting_op.connect(func(t, p): send(t, p))
	sh.companion_add.connect(func(cid):
		CompanionDialog.open(ui, db, cs.campaign.get("characters", {}).get(cid, {}), cs.is_dm(), func(t, p): send(t, p)))
	sh.camp_cast.connect(func(cid):
		var people: Array = []
		for oid2 in cs.campaign.get("characters", {}):
			var o2: Dictionary = cs.campaign["characters"][oid2]
			var busy: bool = cs.in_combat() and cs.combat.get("creatures", {}).has("pc_" + str(oid2))
			if (oid2 == cid or bool(o2.get("approved", false))) and not busy and (cs.is_dm() or not bool(o2.get("dead", false))):
				people.insert(0 if oid2 == cid else people.size(), {"id": oid2, "name": str(o2.get("name", "")), "hp": o2.get("hp", {})})
		CampCastDialog.open(ui, db, cs.campaign.get("characters", {}).get(cid, {}), people, func(t, p): send(t, p)))
	sh.rest_prep.connect(func(cid):
		var ch4: Dictionary = cs.campaign.get("characters", {}).get(cid, {})
		_close_overlay()
		RestPrepDialog.open(ui, db, ch4, func(t, p): send(t, p)))
	sh.level_up.connect(func(cid):
		var ch2: Dictionary = cs.campaign.get("characters", {}).get(cid, {})
		_close_overlay()
		LevelUpDialog.open(ui, db, ch2, func(t, p): send(t, p)))
	overlay = sh


func _live_resources(char_id: String) -> Dictionary:
	var cr: Dictionary = cs.combat.get("creatures", {}).get("pc_" + char_id, {}) if cs.in_combat() else {}
	return cr.get("resources", {}) if cr.get("resources") is Dictionary else {}


func _close_overlay() -> void:
	if overlay != null and is_instance_valid(overlay):
		overlay.queue_free()
	overlay = null


func show_toast(t: String, err: bool = false) -> void:
	toast.text = t
	toast.add_theme_color_override("font_color", Color(1, 0.55, 0.5) if err else UISkin.TEXT)
	toast.modulate.a = 1.0
	_toast_t = 3.5
	toast.reset_size()
	toast.position = Vector2((ui.size.x - toast.size.x) / 2.0, 60)
