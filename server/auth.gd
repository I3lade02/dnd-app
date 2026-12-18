# auth.gd – účty a přihlášení: hash hesla (16 B sůl + iterovaný SHA-256), porovnání v konstantním čase,
# tokeny (32 B hex, ukládá se jen hash, platnost 30 dní), omezení pokusů (10 neúspěchů / 10 min na jméno i IP),
# dev účty bez hesla (jen server --dev). Nikdy neloguje hesla ani tokeny.
class_name Auth
extends RefCounted

const ITERATIONS := 20000
const MIN_PASSWORD := 8
const TOKEN_DAYS := 30
const RATE_LIMIT := 10
const RATE_WINDOW_MS := 10 * 60 * 1000

var data_dir: String = ""
var users: Array = []           # [{id, username, salt, hash, iterations, created, dev}]
var tokens: Array = []          # [{token_hash, user_id, expires}]
var _failures: Dictionary = {}  # klíč (jméno/IP) -> [časy ms]
var _crypto := Crypto.new()
var iterations: int = ITERATIONS
var now_override: int = -1      # pro testy


func _init(dir: String = "") -> void:
	data_dir = dir
	if dir != "":
		load_data()


func now_ms() -> int:
	return now_override if now_override >= 0 else int(Time.get_unix_time_from_system() * 1000.0)


func load_data() -> void:
	users = JsonUtil.load_file(data_dir.path_join("users.json"), [])
	tokens = JsonUtil.load_file(data_dir.path_join("tokens.json"), [])
	_prune_tokens()


func save_users() -> void:
	if data_dir != "":
		JsonUtil.save_file_atomic(data_dir.path_join("users.json"), users, " ")


func save_tokens() -> void:
	if data_dir != "":
		JsonUtil.save_file_atomic(data_dir.path_join("tokens.json"), tokens)


# --- Hesla ------------------------------------------------------------------------

func hash_password(password: String, salt_hex: String, iters: int) -> String:
	var salt := salt_hex.hex_decode()
	var digest := salt + password.to_utf8_buffer()
	for i in iters:
		var hc := HashingContext.new()
		hc.start(HashingContext.HASH_SHA256)
		hc.update(digest)
		if i == 0:
			hc.update(salt)
		digest = hc.finish()
	return digest.hex_encode()


static func constant_time_eq(a: String, b: String) -> bool:
	var ab := a.to_utf8_buffer()
	var bb := b.to_utf8_buffer()
	var diff := ab.size() ^ bb.size()
	var n := maxi(ab.size(), bb.size())
	for i in n:
		var x := ab[i] if i < ab.size() else 0
		var y := bb[i] if i < bb.size() else 0
		diff |= x ^ y
	return diff == 0


static func valid_username(name: String) -> bool:
	if name.length() < 3 or name.length() > 24:
		return false
	var re := RegEx.new()
	re.compile("^[A-Za-z0-9_.\\-]+$")
	return re.search(name) != null


func find_user(username: String) -> Dictionary:
	var key := username.to_lower()
	for u in users:
		if str(u.get("username", "")).to_lower() == key:
			return u
	return {}


func user_by_id(uid: String) -> Dictionary:
	for u in users:
		if u.get("id", "") == uid:
			return u
	return {}


func public_user(u: Dictionary) -> Dictionary:
	return {"id": u.get("id", ""), "username": u.get("username", ""), "dev": bool(u.get("dev", false))}


func register(username: String, password: String) -> Dictionary:
	username = username.strip_edges()
	if not valid_username(username):
		return {"ok": false, "code": "bad_username", "message": "Jméno: 3–24 znaků, písmena, čísla, _ . -"}
	if password.length() < MIN_PASSWORD:
		return {"ok": false, "code": "weak_password", "message": "Heslo musí mít aspoň %d znaků." % MIN_PASSWORD}
	if not find_user(username).is_empty():
		return {"ok": false, "code": "taken", "message": "Toto jméno už existuje."}
	var salt := _crypto.generate_random_bytes(16).hex_encode()
	var u := {"id": "u_" + _crypto.generate_random_bytes(6).hex_encode(), "username": username, "salt": salt,
		"hash": hash_password(password, salt, iterations), "iterations": iterations, "created": now_ms()}
	users.append(u)
	save_users()
	return {"ok": true, "user": u}


func ensure_dev_user(username: String) -> Dictionary:
	var u := find_user(username)
	if not u.is_empty():
		return u
	u = {"id": "u_" + username, "username": username, "salt": "", "hash": "", "iterations": 0,
		"created": now_ms(), "dev": true}
	users.append(u)
	save_users()
	return u


func rate_limited(keys: Array) -> bool:
	var now := now_ms()
	for k in keys:
		var arr: Array = _failures.get(k, [])
		arr = arr.filter(func(t): return now - int(t) < RATE_WINDOW_MS)
		_failures[k] = arr
		if arr.size() >= RATE_LIMIT:
			return true
	return false


func _record_failure(keys: Array) -> void:
	var now := now_ms()
	for k in keys:
		var arr: Array = _failures.get(k, [])
		arr.append(now)
		_failures[k] = arr


func login(username: String, password: String, ip: String = "") -> Dictionary:
	var keys := ["name:" + username.to_lower(), "ip:" + ip]
	if rate_limited(keys):
		return {"ok": false, "code": "rate_limited", "message": "Příliš mnoho pokusů. Zkus to za 10 minut."}
	var u := find_user(username)
	var ok := false
	if not u.is_empty() and str(u.get("hash", "")) != "" and not bool(u.get("dev", false)):
		var h := hash_password(password, str(u["salt"]), int(u.get("iterations", ITERATIONS)))
		ok = constant_time_eq(h, str(u["hash"]))
	else:
		# Stejná práce i pro neexistující účet (ztěžuje zjišťování jmen).
		hash_password(password, "00000000000000000000000000000000", iterations)
	if not ok:
		_record_failure(keys)
		return {"ok": false, "code": "bad_login", "message": "Špatné jméno nebo heslo."}
	return {"ok": true, "user": u, "token": issue_token(str(u["id"]))}


# --- Tokeny -----------------------------------------------------------------------

static func token_hash(token: String) -> String:
	return token.sha256_text()


func issue_token(user_id: String) -> String:
	var token := _crypto.generate_random_bytes(32).hex_encode()
	tokens.append({"token_hash": token_hash(token), "user_id": user_id,
		"expires": now_ms() + TOKEN_DAYS * 24 * 3600 * 1000})
	save_tokens()
	return token


func resume(token: String) -> Dictionary:
	if token == "":
		return {}
	var th := token_hash(token)
	var now := now_ms()
	for t in tokens:
		if constant_time_eq(str(t.get("token_hash", "")), th) and int(t.get("expires", 0)) > now:
			return user_by_id(str(t.get("user_id", "")))
	return {}


func revoke(token: String) -> void:
	var th := token_hash(token)
	tokens = tokens.filter(func(t): return t.get("token_hash", "") != th)
	save_tokens()


func _prune_tokens() -> void:
	var now := now_ms()
	tokens = tokens.filter(func(t): return int(t.get("expires", 0)) > now)
