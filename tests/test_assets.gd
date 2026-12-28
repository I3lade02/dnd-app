# test_assets.gd – obrázky map na serveru (kap. 4 zadání map): uložení podle sha256, kontrola typu a velikosti,
# nahrávání po kouscích (jen DM, pořadí, kontrolní součet), stahování (DM vždy, hráč jen aktivní/viděné mapy),
# pokračování od kousku, zpětný tlak transportu a klientská cache přes loopback (DM nahraje, hráč stáhne).
extends "res://tests/test_base.gd"

var inbox: Dictionary = {}


func _core() -> ServerCore:
	var dir := OS.get_user_data_dir().path_join("test_assets_%d" % Time.get_ticks_usec())
	inbox = {}
	var c := ServerCore.new(dir, true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	c.log_enabled = false
	return c


func _msg(core: ServerCore, conn: int, t: String, p: Dictionary) -> Dictionary:
	core.handle(conn, {"t": t, "p": p, "id": "q"})
	var l: Array = inbox.get(conn, [])
	return l[l.size() - 1] if l.size() > 0 else {}


func _setup() -> ServerCore:
	var core := _core()
	for i in 2:
		core.connect_client(i + 1)
	_msg(core, 1, Protocol.AUTH_DEV, {"username": "dm"})
	_msg(core, 2, Protocol.AUTH_DEV, {"username": "hrac1"})
	for i in 2:
		_msg(core, i + 1, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	return core


static func _png(w: int, h: int, seed_v: int = 1) -> PackedByteArray:
	# Šum se skoro nedá zkomprimovat → PNG má víc kousků.
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var data := PackedByteArray()
	data.resize(w * h * 3)
	for i in data.size():
		data[i] = rng.randi() & 255
	img.set_data(w, h, false, Image.FORMAT_RGB8, data)
	return img.save_png_to_buffer()


func _upload(core: ServerCore, conn: int, bytes: PackedByteArray, sha: String = "") -> Dictionary:
	var r := _msg(core, conn, Protocol.ASSET_UPLOAD_BEGIN, {"campaign_id": "demo", "mime": "image/png", "size": bytes.size(),
		"sha256": sha if sha != "" else AssetStore.sha256_hex(bytes), "width_px": 1, "height_px": 1})
	if r["t"] != Protocol.OK or r["p"].has("asset_id"):
		return r
	var upid := str(r["p"]["upload_id"])
	var cb := int(r["p"]["chunk_bytes"])
	var i := 0
	while i * cb < bytes.size():
		var c := _msg(core, conn, Protocol.ASSET_UPLOAD_CHUNK, {"upload_id": upid, "index": i,
			"data_b64": Marshalls.raw_to_base64(bytes.slice(i * cb, mini((i + 1) * cb, bytes.size())))})
		if c["t"] != Protocol.OK:
			return c
		i += 1
	return _msg(core, conn, Protocol.ASSET_UPLOAD_END, {"upload_id": upid})


func test_store_checks() -> void:
	var st := AssetStore.new(OS.get_user_data_dir().path_join("test_assets_st_%d" % Time.get_ticks_usec()))
	var png := _png(40, 30)
	assert_eq(AssetStore.sniff_mime(png), "image/png")
	var r := st.store(png, "image/png", "u1", "c1")
	assert_true(r["ok"], str(r))
	var id := str(r["asset_id"])
	assert_true(AssetStore.valid_id(id))
	assert_eq(id, AssetStore.sha256_hex(png), "id = sha256 obsahu")
	assert_eq(int(r["info"]["width_px"]), 40, "rozměry zjistí server sám")
	assert_eq(int(r["info"]["height_px"]), 30)
	assert_true(st.path(id).ends_with(id + ".png"))
	assert_eq(st.read_bytes(id), png)
	assert_false(st.store(png, "image/jpeg", "u1", "c1")["ok"], "typ musí odpovídat obsahu")
	assert_false(st.store("ahoj".to_utf8_buffer(), "image/png", "u1", "c1")["ok"], "text není obrázek")
	var webp := Image.create(8, 8, false, Image.FORMAT_RGB8).save_webp_to_buffer(true, 0.85)
	assert_eq(AssetStore.sniff_mime(webp), "image/webp")
	assert_true(st.store(webp, "image/webp", "u1", "c1")["ok"])
	assert_false(AssetStore.valid_id("../" + id.substr(3)), "žádné cesty")
	assert_false(AssetStore.valid_id(id.to_upper()))
	var st2 := AssetStore.new(st.dir.get_base_dir())
	assert_true(st2.has(id), "index přežije restart")
	var big := PackedByteArray()
	big.resize(AssetStore.MAX_BYTES + 1)
	assert_eq(st.store(big, "image/png", "u1", "c1")["code"], "too_big")


func test_chunk_size_fits_limits() -> void:
	var b64 := int(ceil(AssetStore.CHUNK_BYTES / 3.0)) * 4
	assert_true(b64 + 1024 < Protocol.MAX_MESSAGE_BYTES / 8, "kousek v base64 je hluboko pod limitem zprávy")
	assert_true(b64 * ServerCore.DOWNLOAD_CHUNKS_PER_PUMP < NetClient.BUFFER_BYTES / 4, "snímek kousků se vejde do bufferu")


func test_upload_rules() -> void:
	var core := _setup()
	var png := _png(600, 600)
	assert_true(png.size() > 3 * AssetStore.CHUNK_BYTES, "test má víc kousků (%d B)" % png.size())
	var rp := _upload(core, 2, png)
	assert_eq(rp["p"].get("code", ""), "dm_only", "hráč nenahrává")
	var bad := _upload(core, 1, png, AssetStore.sha256_hex("jiný".to_utf8_buffer()))
	assert_eq(bad["p"].get("code", ""), "bad_hash", "kontrolní součet se ověří")
	var r := _msg(core, 1, Protocol.ASSET_UPLOAD_BEGIN, {"campaign_id": "demo", "mime": "image/png", "size": png.size(),
		"sha256": AssetStore.sha256_hex(png)})
	var c1 := _msg(core, 1, Protocol.ASSET_UPLOAD_CHUNK, {"upload_id": r["p"]["upload_id"], "index": 1, "data_b64": "AAAA"})
	assert_eq(c1["p"].get("code", ""), "bad_chunk", "kousky jdou po pořadí")
	_msg(core, 1, Protocol.ASSET_UPLOAD_END, {"upload_id": r["p"]["upload_id"]})
	var ok := _upload(core, 1, png)
	assert_eq(ok["t"], Protocol.OK, str(ok))
	var id := str(ok["p"]["asset_id"])
	assert_eq(id, AssetStore.sha256_hex(png))
	assert_true(core.assets.has(id))
	assert_has(core.assets.info(id)["campaign_ids"], "demo")
	assert_eq(str(core.assets.info(id)["uploaded_by"]), str(core.user_of(1)["id"]))
	var again := _upload(core, 1, png)
	assert_true(bool(again["p"].get("exists", false)), "stejný obrázek se nenahrává znovu")
	var big := _msg(core, 1, Protocol.ASSET_UPLOAD_BEGIN, {"campaign_id": "demo", "mime": "image/png",
		"size": AssetStore.MAX_BYTES + 1, "sha256": id})
	assert_ne(big["t"], Protocol.OK)
	var gif := _msg(core, 1, Protocol.ASSET_UPLOAD_BEGIN, {"campaign_id": "demo", "mime": "image/gif", "size": 10, "sha256": id.left(63) + "0"})
	assert_eq(gif["p"].get("code", ""), "bad_type")


func _drain(core: ServerCore, conn: int) -> Array:
	var got: Array = []
	for _i in 200:
		core.pump_downloads()
		if not core.downloads.has(conn):
			break
	for m in inbox.get(conn, []):
		if m["t"] == Protocol.ASSET_CHUNK or m["t"] == Protocol.ASSET_DONE:
			got.append(m)
	inbox[conn] = []
	return got


func test_download_access_and_resume() -> void:
	var core := _setup()
	var png := _png(600, 600, 7)
	var id := str(_upload(core, 1, png)["p"]["asset_id"])
	# Mapa s podkladem
	var m := MapData.blank("map_img", "Sklep", 10, 10)
	m["background"] = {"asset_id": id}
	assert_eq(_msg(core, 1, "dm.save_map", {"map": m})["t"], Protocol.OK)
	var saved: Dictionary = core.get_campaign("demo").state["maps"]["map_img"]
	assert_eq(int(saved["background"]["width_px"]), 600, "rozměry podkladu doplní server")
	var m2 := MapData.blank("map_x", "Bez obrázku", 5, 5)
	m2["background"] = {"asset_id": "0".repeat(64)}
	assert_eq(_msg(core, 1, "dm.save_map", {"map": m2})["p"].get("code", ""), "no_asset", "neexistující podklad")
	# Hráč mapu ještě neviděl
	var e := _msg(core, 2, Protocol.ASSET_GET, {"asset_id": id})
	assert_eq(e["p"].get("code", ""), "no_asset", "hráč nestáhne obrázek mapy, kterou neviděl")
	# DM vždycky
	inbox[1] = []
	_msg(core, 1, Protocol.ASSET_GET, {"asset_id": id})
	var dm_got := _drain(core, 1)
	assert_eq(dm_got[dm_got.size() - 1]["t"], Protocol.ASSET_DONE)
	# Po spuštění průzkumu na mapě ji hráč stáhne – po kouscích, poskládá a ověří.
	_msg(core, 1, "dm.explore_start", {"map_id": "map_img"})
	inbox[2] = []
	_msg(core, 2, Protocol.ASSET_GET, {"asset_id": id})
	assert_true(core.downloads.has(2))
	core.can_send = func(_c): return false
	core.pump_downloads()
	assert_eq(inbox.get(2, []).size(), 0, "transport nestíhá → nic se neposílá")
	core.can_send = Callable()
	core.pump_downloads()
	assert_eq(inbox[2].size(), ServerCore.DOWNLOAD_CHUNKS_PER_PUMP, "jen pár kousků za snímek")
	var got := _drain(core, 2)
	var buf := PackedByteArray()
	var chunks := 0
	for g in got:
		if g["t"] == Protocol.ASSET_CHUNK:
			buf.append_array(Marshalls.base64_to_raw(g["p"]["data_b64"]))
			chunks += 1
	assert_eq(chunks, int(ceil(png.size() / float(AssetStore.CHUNK_BYTES))))
	assert_eq(AssetStore.sha256_hex(buf), id)
	assert_eq(got[got.size() - 1]["t"], Protocol.ASSET_DONE)
	assert_eq(got[got.size() - 1]["id"], "q", "asset.done nese id požadavku")
	# Pokračování od kousku 2 (po výpadku)
	_msg(core, 2, Protocol.ASSET_GET, {"asset_id": id, "from": 2})
	var rest := _drain(core, 2)
	assert_eq(int(rest[0]["p"]["index"]), 2)
	var full := PackedByteArray()
	var first := png.slice(0, 2 * AssetStore.CHUNK_BYTES)
	full.append_array(first)
	for g in rest:
		if g["t"] == Protocol.ASSET_CHUNK:
			full.append_array(Marshalls.base64_to_raw(g["p"]["data_b64"]))
	assert_eq(AssetStore.sha256_hex(full), id, "poskládaný obrázek sedí")
	# Po skončení průzkumu ho hráč stáhne dál (mapu už viděl).
	_msg(core, 1, "dm.explore_end", {})
	_msg(core, 2, Protocol.ASSET_GET, {"asset_id": id})
	assert_true(core.downloads.has(2), "viděná mapa")
	core.downloads.erase(2)
	# Asset jiné kampaně hráč nestáhne.
	var other := core.assets.store(_png(10, 10, 3), "image/png", "x", "jina_kampan")
	assert_eq(_msg(core, 2, Protocol.ASSET_GET, {"asset_id": other["asset_id"]})["p"].get("code", ""), "no_asset")
	assert_eq(_msg(core, 1, Protocol.ASSET_GET, {"asset_id": other["asset_id"]})["p"].get("code", ""), "no_asset", "ani DM cizí kampaně")


func test_client_cache_loopback() -> void:
	# DM nahraje přes AssetCache (loopback), hráč stáhne do vlastní cache a dostane texturu; přerušené stahování
	# pokračuje po resume().
	var dir := OS.get_user_data_dir().path_join("test_assets_lb_%d" % Time.get_ticks_usec())
	var core := ServerCore.new(dir, true)
	core.log_enabled = false
	var dm := LoopbackClient.new(core)
	var pl := LoopbackClient.new(core)
	dm.connect_to()
	pl.connect_to()
	dm.request(Protocol.AUTH_DEV, {"username": "dm"})
	pl.request(Protocol.AUTH_DEV, {"username": "hrac1"})
	dm.request(Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	pl.request(Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	var dmc := AssetCache.new(dir.path_join("cache_dm"))
	dmc.conn = dm
	var plc := AssetCache.new(dir.path_join("cache_pl"))
	plc.conn = pl
	pl.message.connect(plc.on_message.unbind(1))
	var png := _png(700, 500, 11)
	var result := {}
	dmc.upload("demo", png, func(ok, idm, info): result["ok"] = ok; result["id"] = idm; result["info"] = info)
	for _i in 100:
		dm.poll()
		dmc.poll()
		if result.has("ok"):
			break
	assert_true(bool(result.get("ok", false)), str(result))
	var id := str(result["id"])
	assert_true(dmc.has_local(id), "DM má obrázek hned v cache")
	assert_true(dmc.texture(id) != null)
	var m := MapData.blank("map_lb", "Jeskyně", 10, 8)
	m["background"] = {"asset_id": id}
	dm.request("dm.save_map", {"map": m})
	dm.request("dm.explore_start", {"map_id": "map_lb"})
	var ready := []
	plc.asset_ready.connect(func(a): ready.append(a))
	var prog := []
	plc.asset_progress.connect(func(_a, g, t): prog.append([g, t]))
	assert_eq(plc.texture(id), null, "hráč ho ještě nemá – začne stahovat")
	assert_true(plc.is_downloading(id))
	pl.poll()
	assert_true(prog.size() > 0 and prog[prog.size() - 1][0] < prog[prog.size() - 1][1], "průběh po kouscích")
	# Výpadek: server zapomene rozběhnuté stahování, klient pokračuje od posledního kousku.
	core.downloads.clear()
	var had := int(prog[prog.size() - 1][0])
	plc.resume()
	for _i in 100:
		pl.poll()
		if ready.size() > 0:
			break
	assert_eq(ready, [id])
	assert_true(plc.has_local(id), "uloženo v cache hráče")
	assert_true(FileAccess.file_exists(dir.path_join("cache_pl").path_join(id + ".png")))
	var tex := plc.texture(id)
	assert_true(tex != null)
	assert_eq(tex.get_width(), 700)
	assert_true(had > 0, "resume nezačal od nuly")
	# Poškozená cache se pozná podle sha256 a stáhne znovu.
	var f := FileAccess.open(dir.path_join("cache_pl").path_join(id + ".png"), FileAccess.WRITE)
	f.store_string("rozbité")
	f.close()
	var plc2 := AssetCache.new(dir.path_join("cache_pl"))
	plc2.conn = pl
	pl.message.connect(plc2.on_message.unbind(1))
	assert_eq(plc2.texture(id), null)
	assert_false(FileAccess.file_exists(dir.path_join("cache_pl").path_join(id + ".png")), "rozbitý soubor smazán")
	assert_true(plc2.is_downloading(id))
	for _i in 100:
		pl.poll()
		if not plc2.is_downloading(id):
			break
	assert_true(plc2.image_bytes(id) == png, "poškozený obrázek se stáhl znovu")
	plc.conn = null
	plc2.conn = null
	dm.close()
	pl.close()


func test_demo_background_is_seeded_once() -> void:
	var core := _setup()
	var camp := core.get_campaign("demo")
	var bg: Dictionary = camp.state["maps"]["map_cave1"]["background"]
	var id := str(bg["asset_id"])
	assert_eq(core.assets.read_bytes(id), FileAccess.get_file_as_bytes("res://data/demo/map_cave1_bg.bin"))
	assert_false(core.asset_allowed(core.user_of(2)["id"], id))
	_msg(core, 1, "dm.explore_start", {"map_id": "map_cave1"})
	assert_true(core.asset_allowed(core.user_of(2)["id"], id))
	_msg(core, 1, "dm.door", {"door_id": "door1", "open": true})
	var restarted := ServerCore.new(core.data_dir, true)
	var restored: Dictionary = restarted.get_campaign("demo").state["maps"]["map_cave1"]
	assert_eq(restored["background"]["asset_id"], id)
	assert_true(restarted.assets.has(id))
	assert_eq(MapData.find_wall(restored["walls"], "door1")["state"], "open", "restart nepřepsal rozehranou hru")


func test_unrelated_campaign_cannot_link_background_by_id() -> void:
	var core := _setup()
	var bytes := _png(20, 20, 9)
	var aid: String = core.assets.store(bytes, "image/png", "cizi", "jina_kampan")["asset_id"]
	var world := WestMarches.default_world(13)
	world["background"] = {"asset_id": aid}
	assert_eq(_msg(core, 1, "wm.world_save", {"world": world})["p"]["code"], "no_asset")
	var map := MapData.blank("test", "Test", 4, 4)
	map["background"] = world["background"]
	assert_eq(_msg(core, 1, "dm.save_map", {"map": map})["p"]["code"], "no_asset")
	var up := _msg(core, 1, Protocol.ASSET_UPLOAD_BEGIN, {"campaign_id": "demo", "mime": "image/png",
		"size": bytes.size(), "sha256": aid})
	assert_has(up["p"], "upload_id")
	assert_false(core.asset_allowed(core.user_of(1)["id"], aid))
	assert_eq(_upload(core, 1, bytes)["t"], Protocol.OK)
	assert_true(core.asset_allowed(core.user_of(1)["id"], aid))


func test_handout_image_access() -> void:
	var core := _setup()
	core.connect_client(3)
	_msg(core, 3, Protocol.AUTH_DEV, {"username": "hrac2"})
	_msg(core, 3, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	var id := str(_upload(core, 1, _png(40, 30, 21))["p"]["asset_id"])
	var p1 := str(core.user_of(2)["id"])
	assert_eq(_msg(core, 2, Protocol.ASSET_GET, {"asset_id": id})["p"].get("code", ""), "no_asset", "před odesláním nic")
	assert_eq(_msg(core, 1, "dm.send_handout", {"title": "x", "text": ""})["p"].get("code", ""), "empty")
	assert_eq(_msg(core, 1, "dm.send_handout", {"title": "x", "asset_id": "0".repeat(64)})["p"].get("code", ""), "no_asset")
	assert_eq(_msg(core, 1, "dm.send_handout", {"title": "Mapa k pokladu", "asset_id": id, "to": p1})["t"], Protocol.OK, "stačí obrázek bez textu")
	var h: Dictionary = core.get_campaign("demo").state["handouts"].values().back()
	assert_eq([int(h["image"]["width_px"]), int(h["image"]["height_px"])], [40, 30])
	assert_true(core.asset_allowed(p1, id), "adresát obrázek stáhne")
	assert_false(core.asset_allowed(str(core.user_of(3)["id"]), id), "jiný hráč ne")
	_msg(core, 1, "dm.send_handout", {"title": "Všem", "asset_id": id})
	assert_true(core.asset_allowed(str(core.user_of(3)["id"]), id))


func test_handout_shrink() -> void:
	var img := Image.create(3200, 800, false, Image.FORMAT_RGB8)
	var out := AssetStore.load_image(HandoutView.shrink(img), "image/webp")
	assert_eq([out.get_width(), out.get_height()], [1600, 400])
