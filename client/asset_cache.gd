# asset_cache.gd – obrázky map na klientovi: cache user://assets/<sha256>.<ext> (na webu IndexedDB),
# stahování po kouscích s průběhem a pokračováním po výpadku, nahrávání (jen DM) a textury v paměti.
# V lokální hře čte přímo z AssetStore serveru běžícího v aplikaci (žádná druhá kopie).
class_name AssetCache
extends RefCounted

signal asset_ready(asset_id: String)
signal asset_progress(asset_id: String, got: int, total: int)
signal asset_failed(asset_id: String, message: String)
signal upload_progress(sent: int, total: int)

const EXTS := ["webp", "png", "jpg"]
const UPLOAD_WINDOW := 3            # kolik kousků smí čekat na potvrzení serveru

static var shared: AssetCache = null

var dir := "user://assets"          # testy si nastaví vlastní složku
var conn = null                     # NetClient / LoopbackClient
var local_store: AssetStore = null
var _tex: Dictionary = {}           # asset_id -> Texture2D
var _dl: Dictionary = {}            # asset_id -> {chunks: {index: bytes}, next, total, size, mime, active}
var _failed: Dictionary = {}        # asset_id -> čas posledního selhání (ms), aby se nestahovalo dokola
var _up: Dictionary = {}            # probíhající nahrávání


static func get_shared() -> AssetCache:
	if shared == null:
		shared = AssetCache.new()
	return shared


func _init(cache_dir: String = "user://assets") -> void:
	dir = cache_dir
	DirAccess.make_dir_recursive_absolute(dir)


# --- Čtení -----------------------------------------------------------------------------

func local_path(id: String) -> String:
	if not AssetStore.valid_id(id):
		return ""
	if local_store != null and local_store.has(id):
		return local_store.path(id)
	for e in EXTS:
		var p := dir.path_join("%s.%s" % [id, e])
		if FileAccess.file_exists(p):
			return p
	return ""


func has_local(id: String) -> bool:
	return local_path(id) != ""


func is_downloading(id: String) -> bool:
	return _dl.has(id) and bool(_dl[id].get("active", false))


func progress_of(id: String) -> float:
	var d: Dictionary = _dl.get(id, {})
	if d.is_empty() or int(d.get("total", 0)) <= 0:
		return 0.0
	return float(d.get("next", 0)) / float(d["total"])


func texture(id: String) -> Texture2D:
	# Textura podkladu: z paměti, z disku (kontrola sha256), jinak spustí stahování a vrátí null (asset_ready přijde později).
	if id == "":
		return null
	if _tex.has(id):
		return _tex[id]
	var p := local_path(id)
	if p != "":
		var bytes := FileAccess.get_file_as_bytes(p)
		if AssetStore.sha256_hex(bytes) == id:
			var t := _make_texture(bytes)
			if t != null:
				_tex[id] = t
				return t
		# Poškozený soubor v cache – smazat a stáhnout znovu.
		if not p.begins_with(dir):
			return null
		DirAccess.remove_absolute(p)
	request(id)
	return null


func image_bytes(id: String) -> PackedByteArray:
	var p := local_path(id)
	return FileAccess.get_file_as_bytes(p) if p != "" else PackedByteArray()


static func _make_texture(bytes: PackedByteArray) -> Texture2D:
	var img := AssetStore.load_image(bytes, AssetStore.sniff_mime(bytes))
	if img == null:
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# --- Stahování --------------------------------------------------------------------------

func request(id: String) -> void:
	if conn == null or not AssetStore.valid_id(id) or is_downloading(id) or has_local(id):
		return
	if _failed.has(id) and Time.get_ticks_msec() - int(_failed[id]) < 15000:
		return
	var d: Dictionary = _dl.get(id, {"chunks": {}, "next": 0, "total": 0, "size": 0, "mime": ""})
	d["active"] = true
	_dl[id] = d
	conn.request(Protocol.ASSET_GET, {"asset_id": id, "from": int(d["next"])}, func(t, p): _on_get_reply(id, t, p))


func resume() -> void:
	# Po obnovení spojení: rozběhnutá stahování pokračují od posledního celého kousku.
	for id in _dl.keys():
		_dl[id]["active"] = false
		request(id)


func on_message(t: String, p: Dictionary) -> void:
	if t != Protocol.ASSET_CHUNK:
		return
	var id := str(p.get("asset_id", ""))
	var d: Dictionary = _dl.get(id, {})
	if d.is_empty():
		return
	var i := int(p.get("index", -1))
	d["total"] = int(p.get("total", 0))
	d["size"] = int(p.get("size", 0))
	if i == int(d["next"]):
		d["chunks"][i] = Marshalls.base64_to_raw(str(p.get("data_b64", "")))
		d["next"] = i + 1
		asset_progress.emit(id, int(d["next"]), int(d["total"]))


func _on_get_reply(id: String, t: String, p: Dictionary) -> void:
	var d: Dictionary = _dl.get(id, {})
	if t == Protocol.ERROR:
		_dl.erase(id)
		_failed[id] = Time.get_ticks_msec()
		asset_failed.emit(id, str(p.get("message", "Obrázek mapy se nepodařilo stáhnout.")))
		return
	if t != Protocol.ASSET_DONE or d.is_empty():
		return
	if int(d["next"]) < int(p.get("total", 0)):
		# Chybí kousky (např. přerušené spojení) – pokračovat od posledního.
		d["active"] = false
		request(id)
		return
	var buf := PackedByteArray()
	for i in int(d["next"]):
		buf.append_array(d["chunks"].get(i, PackedByteArray()))
	_dl.erase(id)
	if buf.size() != int(p.get("size", -1)) or AssetStore.sha256_hex(buf) != id:
		_failed[id] = Time.get_ticks_msec()
		asset_failed.emit(id, "Obrázek mapy dorazil poškozený, zkusím to znovu.")
		return
	_save(id, buf, str(p.get("mime", AssetStore.sniff_mime(buf))))
	var tex := _make_texture(buf)
	if tex != null:
		_tex[id] = tex
	asset_ready.emit(id)


func _save(id: String, bytes: PackedByteArray, mime: String) -> void:
	if local_store != null:
		return
	var ext := AssetStore.ext_for(mime)
	if ext == "":
		return
	var f := FileAccess.open(dir.path_join("%s.%s" % [id, ext]), FileAccess.WRITE)
	if f != null:
		f.store_buffer(bytes)
		f.close()


# --- Nahrávání (DM) ---------------------------------------------------------------------

func upload(campaign_id: String, bytes: PackedByteArray, on_complete: Callable) -> void:
	# Záložku světa nebo editor lze zavřít ještě před odpovědí serveru.
	var done := func(ok: bool, asset_id_or_message: String, info: Dictionary):
		if on_complete.is_valid():
			on_complete.call(ok, asset_id_or_message, info)
	var mime := AssetStore.sniff_mime(bytes)
	var img := AssetStore.load_image(bytes, mime)
	if img == null:
		done.call(false, "Obrázek se nedá načíst (podporované jsou WebP, PNG a JPEG).", {})
		return
	if bytes.size() > AssetStore.MAX_BYTES:
		done.call(false, "Obrázek je větší než %d MB." % (AssetStore.MAX_BYTES / 1024 / 1024), {})
		return
	if conn == null:
		done.call(false, "Nejsi připojený k serveru.", {})
		return
	var sha := AssetStore.sha256_hex(bytes)
	var begin := {"campaign_id": campaign_id, "mime": mime, "size": bytes.size(), "sha256": sha,
		"width_px": img.get_width(), "height_px": img.get_height()}
	conn.request(Protocol.ASSET_UPLOAD_BEGIN, begin, func(t, p):
		if t == Protocol.ERROR:
			done.call(false, str(p.get("message", "Nahrání selhalo.")), {})
			return
		if bool(p.get("exists", false)):
			_after_upload(sha, bytes, mime, img)
			done.call(true, sha, p.get("info", {}))
			return
		var cb := int(p.get("chunk_bytes", AssetStore.CHUNK_BYTES))
		_up = {"id": str(p.get("upload_id", "")), "sha": sha, "bytes": bytes, "mime": mime, "img": img, "chunk": cb,
			"next": 0, "acked": 0, "inflight": 0, "total": int(ceil(bytes.size() / float(cb))), "done": done, "failed": false}
		_pump_upload())


func is_uploading() -> bool:
	return not _up.is_empty()


func poll() -> void:
	if not _up.is_empty():
		_pump_upload()


func _pump_upload() -> void:
	var u := _up
	if u.is_empty() or bool(u["failed"]):
		return
	while int(u["inflight"]) < UPLOAD_WINDOW and int(u["next"]) < int(u["total"]):
		var i := int(u["next"])
		var part: PackedByteArray = u["bytes"].slice(i * int(u["chunk"]), mini((i + 1) * int(u["chunk"]), u["bytes"].size()))
		u["next"] = i + 1
		u["inflight"] = int(u["inflight"]) + 1
		conn.request(Protocol.ASSET_UPLOAD_CHUNK, {"upload_id": u["id"], "index": i, "data_b64": Marshalls.raw_to_base64(part)},
			func(t, p): _on_chunk_ack(u, t, p))


func _on_chunk_ack(u: Dictionary, t: String, p: Dictionary) -> void:
	if bool(u["failed"]) or _up != u:
		return
	if t == Protocol.ERROR:
		u["failed"] = true
		_up = {}
		u["done"].call(false, str(p.get("message", "Nahrání selhalo.")), {})
		return
	u["inflight"] = int(u["inflight"]) - 1
	u["acked"] = int(u["acked"]) + 1
	upload_progress.emit(int(u["acked"]), int(u["total"]))
	if int(u["acked"]) >= int(u["total"]):
		conn.request(Protocol.ASSET_UPLOAD_END, {"upload_id": u["id"]}, func(t2, p2):
			_up = {}
			if t2 == Protocol.ERROR:
				u["done"].call(false, str(p2.get("message", "Nahrání selhalo.")), {})
				return
			_after_upload(str(u["sha"]), u["bytes"], str(u["mime"]), u["img"])
			u["done"].call(true, str(p2.get("asset_id", u["sha"])), p2.get("info", {})))
	else:
		_pump_upload()


func _after_upload(id: String, bytes: PackedByteArray, mime: String, img: Image) -> void:
	# DM má nahraný obrázek hned v cache (nestahuje ho zpátky).
	_save(id, bytes, mime)
	if not _tex.has(id):
		var im := img.duplicate() as Image
		im.generate_mipmaps()
		_tex[id] = ImageTexture.create_from_image(im)
	asset_ready.emit(id)
