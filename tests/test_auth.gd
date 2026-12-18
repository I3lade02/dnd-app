# test_auth.gd – hash hesla, login, tokeny, rate limit, URL serveru pro web.
extends "res://tests/test_base.gd"


func _auth() -> Auth:
	var a := Auth.new("")
	a.iterations = 200  # rychlejší test; produkce 20 000
	return a


func test_register_and_login() -> void:
	var a := _auth()
	var r := a.register("dm_karel", "tajneheslo")
	assert_true(r["ok"], str(r))
	var u: Dictionary = r["user"]
	assert_ne(u["hash"], "tajneheslo")
	assert_eq(str(u["salt"]).length(), 32, "16 B sůl")
	assert_eq(str(u["hash"]).length(), 64, "SHA-256")
	var l := a.login("dm_karel", "tajneheslo", "1.2.3.4")
	assert_true(l["ok"])
	assert_eq(str(l["token"]).length(), 64, "32 B token hex")
	assert_false(a.login("dm_karel", "spatneheslo", "1.2.3.4")["ok"])
	assert_false(a.login("nikdo", "tajneheslo", "1.2.3.4")["ok"])


func test_password_rules() -> void:
	var a := _auth()
	assert_false(a.register("hrac", "kratke")["ok"], "min. 8 znaků")
	assert_false(a.register("x", "dlouheheslo")["ok"], "krátké jméno")
	assert_true(a.register("hrac", "dlouheheslo")["ok"])
	assert_false(a.register("HRAC", "dlouheheslo")["ok"], "jméno už existuje (bez ohledu na velikost)")


func test_same_password_different_hash() -> void:
	var a := _auth()
	var u1: Dictionary = a.register("hrac1", "stejneheslo")["user"]
	var u2: Dictionary = a.register("hrac2", "stejneheslo")["user"]
	assert_ne(u1["hash"], u2["hash"], "různá sůl")


func test_constant_time_compare() -> void:
	assert_true(Auth.constant_time_eq("abc", "abc"))
	assert_false(Auth.constant_time_eq("abc", "abd"))
	assert_false(Auth.constant_time_eq("abc", "abcd"))


func test_tokens_stored_hashed_and_expire() -> void:
	var a := _auth()
	a.register("hrac", "dlouheheslo")
	var l := a.login("hrac", "dlouheheslo")
	var token: String = l["token"]
	for t in a.tokens:
		assert_ne(t["token_hash"], token, "ukládá se jen hash")
	assert_eq(a.resume(token).get("username", ""), "hrac")
	assert_true(a.resume("nesmysl").is_empty())
	a.now_override = a.now_ms() + 31 * 24 * 3600 * 1000
	assert_true(a.resume(token).is_empty(), "token po 30 dnech neplatí")
	a.now_override = -1
	a.revoke(token)
	assert_true(a.resume(token).is_empty())


func test_rate_limit() -> void:
	var a := _auth()
	a.register("hrac", "dlouheheslo")
	for i in 10:
		assert_false(a.login("hrac", "spatne%d" % i, "9.9.9.9")["ok"])
	var r := a.login("hrac", "dlouheheslo", "9.9.9.9")
	assert_false(r["ok"], "po 10 neúspěších blokováno i se správným heslem")
	assert_eq(r["code"], "rate_limited")
	a.now_override = a.now_ms() + 11 * 60 * 1000
	assert_true(a.login("hrac", "dlouheheslo", "9.9.9.9")["ok"], "po 10 minutách znovu")


func test_persistence() -> void:
	var dir := OS.get_user_data_dir().path_join("test_auth_tmp")
	DirAccess.make_dir_recursive_absolute(dir)
	for f in ["users.json", "tokens.json"]:
		if FileAccess.file_exists(dir.path_join(f)):
			DirAccess.remove_absolute(dir.path_join(f))
	var a := Auth.new(dir)
	a.iterations = 100
	a.register("hrac", "dlouheheslo")
	var tok: String = a.login("hrac", "dlouheheslo")["token"]
	var b := Auth.new(dir)
	assert_eq(b.resume(tok).get("username", ""), "hrac")
	assert_true(b.login("hrac", "dlouheheslo")["ok"])
	var txt := FileAccess.get_file_as_string(dir.path_join("users.json")) + FileAccess.get_file_as_string(dir.path_join("tokens.json"))
	assert_false(txt.contains("dlouheheslo"), "heslo není na disku")
	assert_false(txt.contains(tok), "token není na disku")


func test_web_server_url() -> void:
	assert_eq(Protocol.web_server_url("http://localhost:8060/index.html"), "ws://localhost:9080")
	assert_eq(Protocol.web_server_url("http://10.0.1.44:8060/"), "ws://10.0.1.44:9080")
	assert_eq(Protocol.web_server_url("https://dnd.example.ts.net/"), "wss://dnd.example.ts.net/ws")
	assert_eq(Protocol.web_server_url("http://pi:8080/"), "ws://pi:8080/ws")
	assert_eq(Protocol.web_server_url("http://x:8060/?ws=ws%3A%2F%2Fa%3A1"), "ws://a:1")
