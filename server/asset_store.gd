# asset_store.gd – obrázky map (assety) na serveru, adresované obsahem: data_dir/assets/<sha256>.<ext>
# + index.json {asset_id: {asset_id, mime, size, width_px, height_px, uploaded_by, campaign_ids, created}}.
# Nahrávání po kouscích (upload_begin / upload_chunk / upload_end) s kontrolou velikosti, sha256 a typu obrázku.
# Úklid nepoužívaných assetů (GC) zatím není – viz PROGRESS.md.
class_name AssetStore
extends RefCounted

const MAX_BYTES := 25 * 1024 * 1024
# Kousek při přenosu: 256 KiB dat = ~350 KB v base64 (+1/3) a JSON obálce. To je ~1/12 limitu zprávy
# (Protocol.MAX_MESSAGE_BYTES = 4 MiB) a ~1/24 bufferu WebSocketu (BUFFER_BYTES = 8 MiB).
const CHUNK_BYTES := 256 * 1024
const MIMES := {"image/webp": "webp", "image/png": "png", "image/jpeg": "jpg"}
const MAX_DIM := 16384
const UPLOAD_TTL_MS := 10 * 60 * 1000
const MAX_UPLOADS_PER_USER := 2

var dir: String = ""
var index: Dictionary = {}
var uploads: Dictionary = {}   # upload_id -> {uid, campaign_id, mime, size, sha256, buf, next, ts}
var _crypto := Crypto.new()


func _init(data_dir: String) -> void:
	dir = data_dir.path_join("assets")
	DirAccess.make_dir_recursive_absolute(dir)
	index = JsonUtil.load_file(dir.path_join("index.json"), {})


static func valid_id(id: String) -> bool:
	# Asset id = sha256 v hex (64 malých hex znaků) – nic jiného (cesty, přípony) se nepřijme.
	if id.length() != 64:
		return false
	for ch in id:
		if not "0123456789abcdef".contains(ch):
			return false
	return true


static func ext_for(mime: String) -> String:
	return str(MIMES.get(mime, ""))


static func sha256_hex(bytes: PackedByteArray) -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(bytes)
	return hc.finish().hex_encode()


static func sniff_mime(bytes: PackedByteArray) -> String:
	# Typ podle obsahu (ne podle přípony): PNG, JPEG, WebP (RIFF....WEBP).
	if bytes.size() >= 8 and bytes[0] == 0x89 and bytes[1] == 0x50 and bytes[2] == 0x4E and bytes[3] == 0x47:
		return "image/png"
	if bytes.size() >= 3 and bytes[0] == 0xFF and bytes[1] == 0xD8 and bytes[2] == 0xFF:
		return "image/jpeg"
	if bytes.size() >= 12 and bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
		return "image/webp"
	return ""


static func load_image(bytes: PackedByteArray, mime: String) -> Image:
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	match mime:
		"image/png":
			err = img.load_png_from_buffer(bytes)
		"image/jpeg":
			err = img.load_jpg_from_buffer(bytes)
		"image/webp":
			err = img.load_webp_from_buffer(bytes)
	return img if err == OK else null


func has(id: String) -> bool:
	return valid_id(id) and index.has(id) and FileAccess.file_exists(path(id))


func info(id: String) -> Dictionary:
	return index.get(id, {})


func path(id: String) -> String:
	return dir.path_join("%s.%s" % [id, ext_for(str(index.get(id, {}).get("mime", "")))])


func read_bytes(id: String) -> PackedByteArray:
	if not has(id):
		return PackedByteArray()
	return FileAccess.get_file_as_bytes(path(id))


func _save_index() -> void:
	JsonUtil.save_file_atomic(dir.path_join("index.json"), index)


func link_campaign(id: String, campaign_id: String) -> void:
	if not index.has(id) or campaign_id == "":
		return
	var cids: Array = index[id].get("campaign_ids", [])
	if not cids.has(campaign_id):
		cids.append(campaign_id)
		index[id]["campaign_ids"] = cids
		_save_index()


func store(bytes: PackedByteArray, mime: String, uploaded_by: String, campaign_id: String, now_ms: int = 0) -> Dictionary:
	# Uloží hotová data (po nahrání, lokální import, test). Vrací {ok, asset_id, info} nebo {ok: false, code, message}.
	if bytes.size() == 0 or bytes.size() > MAX_BYTES:
		return _err("too_big", "Obrázek je větší než %d MB." % (MAX_BYTES / 1024 / 1024))
	if not MIMES.has(mime) or sniff_mime(bytes) != mime:
		return _err("bad_type", "Podporované jsou jen obrázky WebP, PNG a JPEG.")
	var img := load_image(bytes, mime)
	if img == null or img.get_width() < 1 or img.get_height() < 1 or img.get_width() > MAX_DIM or img.get_height() > MAX_DIM:
		return _err("bad_image", "Obrázek se nedá načíst nebo je moc velký (max %d px)." % MAX_DIM)
	var id := sha256_hex(bytes)
	if not has(id):
		index[id] = {"asset_id": id, "mime": mime, "size": bytes.size(), "width_px": img.get_width(),
			"height_px": img.get_height(), "uploaded_by": uploaded_by, "campaign_ids": [], "created": now_ms}
		var tmp := dir.path_join(".%s.part" % id)
		var f := FileAccess.open(tmp, FileAccess.WRITE)
		if f == null:
			index.erase(id)
			return _err("io", "Obrázek se nepodařilo uložit.")
		f.store_buffer(bytes)
		f.close()
		DirAccess.rename_absolute(tmp, path(id))
	if campaign_id != "":
		var cids: Array = index[id].get("campaign_ids", [])
		if not cids.has(campaign_id):
			cids.append(campaign_id)
		index[id]["campaign_ids"] = cids
	_save_index()
	return {"ok": true, "asset_id": id, "info": index[id].duplicate(true)}


static func _err(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "message": message}


# --- Nahrávání po kouscích -------------------------------------------------------------

func upload_begin(uid: String, campaign_id: String, p: Dictionary, now_ms: int) -> Dictionary:
	_expire(now_ms)
	var mime := str(p.get("mime", ""))
	var size := int(p.get("size", 0))
	var sha := str(p.get("sha256", "")).to_lower()
	if not MIMES.has(mime):
		return _err("bad_type", "Podporované jsou jen obrázky WebP, PNG a JPEG.")
	if size <= 0 or size > MAX_BYTES:
		return _err("too_big", "Obrázek je větší než %d MB." % (MAX_BYTES / 1024 / 1024))
	if not valid_id(sha):
		return _err("bad_hash", "Chybí kontrolní součet obrázku.")
	if has(sha):
		link_campaign(sha, campaign_id)
		return {"ok": true, "asset_id": sha, "exists": true, "info": index[sha].duplicate(true)}
	var mine := 0
	for u in uploads.values():
		if u["uid"] == uid:
			mine += 1
	if mine >= MAX_UPLOADS_PER_USER:
		return _err("busy", "Už nahráváš jiné obrázky, počkej na jejich dokončení.")
	var upload_id := "up_" + _crypto.generate_random_bytes(8).hex_encode()
	uploads[upload_id] = {"uid": uid, "campaign_id": campaign_id, "mime": mime, "size": size, "sha256": sha,
		"buf": PackedByteArray(), "next": 0, "ts": now_ms}
	return {"ok": true, "upload_id": upload_id, "chunk_bytes": CHUNK_BYTES}


func upload_chunk(uid: String, p: Dictionary, now_ms: int) -> Dictionary:
	var upid := str(p.get("upload_id", ""))
	var u: Dictionary = uploads.get(upid, {})
	if u.is_empty() or u["uid"] != uid:
		return _err("bad_upload", "Nahrávání neexistuje nebo vypršelo, začni znovu.")
	var i := int(p.get("index", -1))
	if i >= 0 and i < int(u["next"]):
		return {"ok": true, "received": u["buf"].size(), "duplicate": true}
	if i != int(u["next"]):
		return _err("bad_chunk", "Kousek %d přišel mimo pořadí (čekám %d)." % [i, u["next"]])
	var data := Marshalls.base64_to_raw(str(p.get("data_b64", "")))
	if data.size() == 0 or data.size() > CHUNK_BYTES or u["buf"].size() + data.size() > int(u["size"]):
		uploads.erase(upid)
		return _err("bad_chunk", "Kousek obrázku má špatnou velikost, nahrávání je zrušené.")
	u["buf"].append_array(data)
	u["next"] = i + 1
	u["ts"] = now_ms
	return {"ok": true, "received": u["buf"].size()}


func upload_end(uid: String, p: Dictionary, now_ms: int) -> Dictionary:
	var upid := str(p.get("upload_id", ""))
	var u: Dictionary = uploads.get(upid, {})
	if u.is_empty() or u["uid"] != uid:
		return _err("bad_upload", "Nahrávání neexistuje nebo vypršelo, začni znovu.")
	uploads.erase(upid)
	var buf: PackedByteArray = u["buf"]
	if buf.size() != int(u["size"]):
		return _err("bad_size", "Obrázek nedorazil celý (%d z %d B)." % [buf.size(), u["size"]])
	if sha256_hex(buf) != str(u["sha256"]):
		return _err("bad_hash", "Kontrolní součet nesouhlasí, obrázek se při přenosu poškodil.")
	return store(buf, str(u["mime"]), uid, str(u["campaign_id"]), now_ms)


func _expire(now_ms: int) -> void:
	for k in uploads.keys():
		if now_ms - int(uploads[k]["ts"]) > UPLOAD_TTL_MS:
			uploads.erase(k)


# --- Kdo smí stáhnout -----------------------------------------------------------------

static func map_ids_using(s: Dictionary, asset_id: String) -> Array:
	var out: Array = []
	for mid in s.get("maps", {}):
		var bg = s["maps"][mid].get("background")
		if bg is Dictionary and str(bg.get("asset_id", "")) == asset_id:
			out.append(mid)
	var wm = s.get("world_map", {})
	if wm is Dictionary and wm.get("background") is Dictionary and str(wm["background"].get("asset_id", "")) == asset_id:
		out.append("__world__")
	return out


static func player_may_see_map(s: Dictionary, mid: String, combat_map_id: String = "") -> bool:
	# Hráč stáhne obrázek jen mapy, která je teď aktivní (průzkum, souboj) nebo ji družina už viděla.
	if mid == "__world__":
		return true
	if str(s.get("explore", {}).get("map_id", "")) == mid or (combat_map_id != "" and combat_map_id == mid):
		return true
	if bool(s.get("maps_seen", {}).get(mid, false)):
		return true
	var f: Dictionary = s.get("fog", {}).get(mid, {})
	return not (f.get("explored", []) as Array).is_empty()
