# fuzz_server.gd – odolnost serveru: tisíce zpráv s chybějícími, nesmyslnými a špatně typovanými daty od hráčů i DM.
# Server nesmí vypsat chybu skriptu, prozradit hráči tajné údaje ani uložit stav, který pak nejde načíst.
# Pracuje jen v dočasné složce s demo daty (v paměti procesu, žádná síť).
# Spuštění: "$GODOT" --headless --path . --script res://tools/fuzz_server.gd -- --n=20000 [--seed=1]
extends SceneTree

const Runner = preload("res://tests/run_tests.gd")
const PLAYER_TYPES := [Protocol.CHAR_CREATE, Protocol.CHAR_UPDATE, Protocol.CHAR_CLAIM, Protocol.CHAR_RELEASE, Protocol.CHAR_ROLL_ABILITIES,
	Protocol.CHAR_RESOURCE, Protocol.CHAR_LIGHT, Protocol.CHAR_LEVEL_UP, Protocol.CHAR_PREPARE, Protocol.CHAR_ITEM, Protocol.CHAR_ITEM, Protocol.CHAR_COMPANION, Protocol.CHAR_COMPANION, Protocol.CHAR_CAST, Protocol.CHAR_CAST, Protocol.ACTION_REQUEST, Protocol.ACTION_REQUEST,
	Protocol.ACTION_REQUEST, Protocol.REACTION_ANSWER, Protocol.ROLL_PHYSICAL_RESULT, Protocol.PREFS_SET, Protocol.CHAT_SEND, Protocol.ROLL_REQUEST_ANSWER,
	Protocol.CHAR_LASTING, Protocol.LOOT_TAKE, Protocol.LOOT_TAKE, Protocol.LOOT_SPLIT, Protocol.SHOP_BUY, Protocol.SHOP_BUY, Protocol.SHOP_SELL, Protocol.EXPLORE_MOVE, Protocol.EXPLORE_DOOR, Protocol.PING, Protocol.ASSET_UPLOAD_BEGIN, Protocol.ASSET_UPLOAD_CHUNK, Protocol.ASSET_UPLOAD_END,
	Protocol.ASSET_GET, Protocol.CAMPAIGN_LIST, Protocol.CAMPAIGN_CREATE, Protocol.CAMPAIGN_JOIN, "neznámá.zpráva"]
const WM := ["availability", "schedule_setting", "plan", "unplan", "board_post", "board_update", "board_interest", "board_delete",
	"downtime_request", "downtime_resolve", "world_save", "pin_reveal", "safety"]
const DM := ["start_combat", "set_hp", "set_temp_hp", "add_condition", "remove_condition", "undo", "move_any_token", "end_turn", "end_turn", "autoplay", "autoplay", "set_autopilot", "reorder_initiative",
	"add_combatant", "set_control", "remove_combatant", "reveal_token", "grant_inspiration", "trigger_ready", "set_reaction_timeout", "set_setting", "force_digital",
	"hidden_roll", "award_xp", "give_item", "short_rest", "long_rest", "approve_character", "delete_character", "create_invite", "revoke_invite",
	"reveal_area", "hide_area", "door", "remove_zone", "light", "save_map", "save_encounter", "session_start", "session_end", "session_recap",
	"homebrew_save", "homebrew_delete", "delete_encounter", "save_adventure", "set_adventure", "delete_adventure", "delete_map", "pass_time", "set_travel", "set_travel", "travel_go", "travel_go", "travel_camp", "roll_weather", "add_lasting", "remove_lasting", "save_loot", "save_loot", "delete_loot", "save_shop", "save_shop", "delete_shop", "request_roll", "explore_start", "explore_end", "explore_token", "explore_remove",
	"send_handout", "save_wiki", "delete_wiki", "edit_roll", "end_combat"]
const KEYS := ["char_id", "kind", "to", "text", "public", "map_id", "username", "token_id", "name", "cell", "cells", "value", "token", "title", "post_id",
	"hidden", "gold", "current", "character_ids", "upload_id", "status", "state", "req_id", "qty", "open", "on", "obj", "note", "label", "key", "item",
	"hp", "encounter_id", "door_id", "dice", "date", "creature_id", "char_ids", "changes", "campaign_id", "asset_id", "zone_id", "xp", "world", "wiki_id",
	"where", "view", "user_id", "token_color", "time", "temp_hp", "t", "surprised", "source_id", "size", "side", "session_id", "seconds", "safe",
	"roll_id", "roll_hp", "reward", "reveal_hidden", "results", "result", "response", "resource", "prompt_id", "portrait", "plan_id", "pin_id",
	"owner_user_id", "order", "monsters", "mime", "map", "light", "levels", "invite_code", "interested", "index", "goal", "encounter", "enabled",
	"dm_note", "digital", "delta", "dc", "condition", "combat", "code", "choices", "choice", "approved", "amount", "ambient", "all", "adv",
	"actor_id", "action", "notes", "sources", "mode", "setting", "homebrew", "op", "to_char_id", "days", "slots", "id", "seq", "data_b64", "sha256",
	"companion_id", "companion_of", "controller", "form", "monster_id", "spell_id", "way", "adventure", "adventure_id", "encounters", "wiki",
	"loot", "loot_id", "shop", "shop_id", "creature_ids", "tactic", "travel", "option"]

const TestBase = preload("res://tests/test_base.gd")      # dočasná složka, po běhu se smaže

var catcher := Runner.ErrorCatcher.new()
var rng := RandomNumberGenerator.new()
var problems := {}
var core: ServerCore
var last_out := {}
var trace: FileAccess = null


func _initialize() -> void:
	OS.add_logger(catcher)
	var n := 20000
	var seed0 := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--n="):
			n = int(a.substr(4))
		elif a.begins_with("--seed="):
			seed0 = int(a.substr(7))
		elif a.begins_with("--trace="):
			trace = FileAccess.open(a.substr(8), FileAccess.WRITE)
	run(n, seed0)
	print("Zpráv %d, druhů problémů: %d" % [n, problems.size()])
	TestBase.remove_tmp()
	for p in problems:
		print("  %d× %s\n      poprvé: %s" % [problems[p][0], p, problems[p][1]])
	quit(1 if problems.size() > 0 else 0)


func run(n: int, seed_v: int) -> void:
	rng.seed = seed_v
	var dir: String = TestBase.tmp_dir("fuzz_srv_%d" % seed_v)
	core = _start(dir)
	for i in n:
		_one()
		if i % 400 == 399:
			_revive()
	# Uložený stav musí jít znovu načíst a dát stejná data.
	var camp := core.get_campaign("demo")
	if camp == null:
		_problem("kampaň zmizela", "")
		return
	var h := hash(JSON.stringify(JsonUtil.normalize(camp.state["characters"]), "", true))
	var seq := camp.seq
	catcher.take()
	var core2 := _start(dir)
	var c2 := core2.get_campaign("demo")
	for e in catcher.take():
		_problem("načtení po zátěži: " + str(e), "")
	if c2 == null or c2.seq < seq:
		_problem("po načtení chybí události", "")
	elif hash(JSON.stringify(JsonUtil.normalize(c2.state["characters"]), "", true)) != h:
		_problem("postavy se po načtení liší", "")


func _start(dir: String) -> ServerCore:
	var c := ServerCore.new(dir, true, func(cid: int, text: String): last_out[cid] = text)
	c.log_enabled = false
	for pair in [[1, "dm"], [2, "hrac1"], [3, "hrac2"], [4, "hrac3"]]:
		c.connect_client(pair[0])
		c.handle(pair[0], {"t": Protocol.AUTH_DEV, "p": {"username": pair[1]}, "id": "q"})
		c.handle(pair[0], {"t": Protocol.CAMPAIGN_OPEN, "p": {"campaign_id": "demo", "last_seq": 0}, "id": "q"})
	return c


func _revive() -> void:
	# Občas vrátí hru do rozumného stavu, ať zprávy mají co dělat.
	for c in [1, 2, 3, 4]:
		core.handle(c, {"t": Protocol.CAMPAIGN_OPEN, "p": {"campaign_id": "demo", "last_seq": 0}, "id": "q"})
	core.handle(2, {"t": Protocol.CHAR_CLAIM, "p": {"char_id": "ch_pip"}, "id": "q"})
	core.handle(3, {"t": Protocol.CHAR_CLAIM, "p": {"char_id": "ch_elarin"}, "id": "q"})
	if not core.get_campaign("demo").combat.is_active():
		core.handle(1, {"t": "dm.start_combat", "p": {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin", "ch_pip", "ch_mara", "ch_elarin"]}, "id": "q"})
	_take("oživení")


func _take(what: String) -> void:
	for e in catcher.take():
		_problem(str(e), what.left(420))


func _problem(text: String, ctx: String) -> void:
	if not problems.has(text):
		problems[text] = [0, ctx]
	problems[text][0] += 1


func _pick(a: Array):
	return a[rng.randi() % a.size()] if a.size() > 0 else null


func _one() -> void:
	var conn := int(_pick([1, 1, 2, 2, 2, 3, 3, 4]))
	var t := ""
	var x := rng.randf()
	if conn == 1 and x < 0.6:
		t = "dm." + str(_pick(DM))
	elif x < 0.75:
		t = str(_pick(PLAYER_TYPES))
	elif x < 0.95:
		t = "wm." + str(_pick(WM))
	else:
		t = "dm." + str(_pick(DM))
	var p := {}
	var good := rng.randf() < 0.6
	for k in KEYS:
		if rng.randf() < 0.75:
			p[k] = _good(k) if good or rng.randf() < 0.55 else _junk(0)
	if t == Protocol.ACTION_REQUEST:
		p["actor_id"] = core.get_campaign("demo").combat.current_id() if rng.randf() < 0.8 else _junk(0)
	if t == "dm.save_adventure" and rng.randf() < 0.8:
		var pack := AdventureGen.package(AdventureGen.make({"levels": [rng.randi_range(1, CharacterBuilder.MAX_LEVEL), 2], "length": "short", "seeds": {"story": rng.randi() % 99, "map": rng.randi() % 99, "fights": rng.randi() % 99}},
			core.get_campaign("demo").engine.content), "f%d" % (rng.randi() % 5), core.get_campaign("demo").engine.content)
		for k in pack:
			p[k] = _mutate(pack[k]) if rng.randf() < 0.3 else pack[k]
	var text := JSON.stringify({"t": t, "id": "q" if rng.randf() < 0.95 else _junk(1), "p": p if rng.randf() < 0.98 else _junk(1)})
	if trace != null:
		trace.seek(0)
		trace.store_string(("%d %s" % [conn, text]).rpad(20000))      # kdyby se server zasekl, je tu poslední zpráva
		trace.flush()
	var t0 := Time.get_ticks_msec()
	core.handle_text(conn, text)
	if rng.randf() < 0.3:
		core.get_campaign("demo").auto_at = mini(1, core.get_campaign("demo").auto_at)
		core.tick()      # kroky autopilota
	var dt := Time.get_ticks_msec() - t0
	if dt > 400:
		_problem("pomalá zpráva %s (přes 0,4 s)" % t, "%d ms: %s" % [dt, text.left(500)])
	_take(t + " " + JSON.stringify(p))


func _junk(depth: int):
	match rng.randi() % 13:
		0: return null
		1: return -1
		2: return 0
		3: return 999999999
		4: return 1.5e300
		5: return ""
		6: return "x".repeat(rng.randi_range(1, 300))
		7: return "[b]../../etc\t\n"
		8: return []
		9: return {}
		10: return true
		11: return [_junk(depth + 1), _junk(depth + 1)] if depth < 3 else 3
		_: return {"id": _junk(depth + 1), "type": _junk(depth + 1), "w": _junk(depth + 1)} if depth < 3 else "y"


func _good(k: String):
	var camp := core.get_campaign("demo")
	var s: Dictionary = camp.state
	var cr: Array = camp.combat.data.get("creatures", {}).keys()
	var cell := [rng.randi_range(-1, 26), rng.randi_range(-1, 18)]
	match k:
		"op": return _pick(["add", "add", "restore", "away", "back", "rename", "remove", "equip", "unequip", "attune", "unattune", "use", "learn", "give", "drop"])
		"char_id", "to_char_id", "owner": return _pick(s["characters"].keys())
		"char_ids", "character_ids":
			var ids: Array = s["characters"].keys()
			var at := rng.randi() % ids.size()      # ne shuffle(): běh má být opakovatelný podle semínka
			ids = ids.slice(at) + ids.slice(0, at)
			return ids.slice(0, rng.randi_range(1, ids.size())) if rng.randf() < 0.6 else s["characters"].keys()
		"spell_id":
			var opt := CampMagic.options(_pick(s["characters"].values()), camp.engine.content)
			return str(_pick(opt)["id"]) if not opt.is_empty() else "cure_wounds"
		"way": return _pick(["slot:1", "slot:1", "slot:1", "slot:2", "free", "ritual", "res", "slot:x"])
		"creature_id", "actor_id", "target_id": return _pick(cr) if cr.size() > 0 else "m1"
		"order": return camp.combat.data.get("order", []).duplicate()
		"map_id": return _pick(s["maps"].keys())
		"encounter_id": return _pick(s["encounters"].keys())
		"encounter": return _mutate(_pick(s["encounters"].values()))
		"map": return _mutate(_pick(s["maps"].values()))
		"world": return _mutate(s.get("world", {}))
		"cell": return cell
		"to": return cell if rng.randf() < 0.7 else _pick(s["members"].keys())
		"cells": return [cell, [1, 1], [2, 2]]
		"token_id": return _pick(s.get("explore", {}).get("tokens", {}).keys() + ["pc_ch_pip"])
		"user_id", "owner_user_id": return _pick(s["members"].keys() + [""])
		"door_id": return _pick(["d1", "door_1", "w1"])
		"zone_id": return "z1"
		"adventure_id": return _pick(s.get("adventures", {}).keys() + ["adv_x"])
		"adventure": return {"title": "Něco", "hook": "text", "rooms": [{"n": 1, "name": "A"}], "reward": {"gold": 5, "items": [{"item": "torch", "qty": 2}]}}
		"travel": return _mutate({"pace": _pick(Travel.PACES.keys()), "climate": _pick(Travel.CLIMATES.keys()), "season": _pick(Travel.SEASONS.keys()), "boat": rng.randf() < 0.5, "miles": rng.randi_range(1, 20)})
		"option": return _pick(["str", "wis", "fire", ""])
		"creature_ids": return cr.slice(0, 3)
		"tactic": return _pick(Autopilot.TACTICS.keys())
		"loot_id": return _pick(s.get("loots", {}).keys() + ["loot_x"])
		"shop_id": return _pick(s.get("shops", {}).keys() + ["shop_x"])
		"loot": return _mutate({"id": _pick(s.get("loots", {}).keys() + ["", ""]), "title": "Truhla", "cp": rng.randi_range(0, 99999), "open": rng.randf() < 0.8,
			"items": [{"item": "torch", "qty": 3}, {"item": _pick(["longsword+1", "val:500:Zub", "scroll:shield"]), "qty": 1}]})
		"shop":
			var sh := Shop.make(str(_pick(Shop.KINDS.keys())), str(_pick(Shop.SIZES.keys())), camp.engine.content, rng)
			sh["id"] = _pick(s.get("shops", {}).keys() + ["", ""])
			sh["open"] = rng.randf() < 0.8
			return _mutate(sh)
		"wiki_id": return _pick(s["wiki"].keys()) if s["wiki"].size() > 0 else "w1"
		"obj" when rng.randf() < 0.6:
			var db := camp.engine.content as ContentDB
			var o: Dictionary = _pick(db.all(_pick(["monsters", "spells", "weapons", "gear"])))
			return _mutate(o.merged({"id": "hb_x%d" % rng.randi_range(1, 3), "title": "Něco", "kind": _pick(["npc", "lore", str(o.get("kind", ""))])}, true))
		"obj": return {"id": "x1", "title": "Něco", "name": "Něco", "kind": _pick(["npc", "lore", "spell", "monster", "item"]), "body": "text", "public": true, "level": 1}
		"companion_id": return "k%d" % rng.randi_range(1, 3)
		"side": return _pick(["party", "enemy", "neutral", "x"])
		"companion_of": return _pick(s["characters"].keys())
		"controller": return _pick(s["members"].keys() + ["dm", "nikdo"])
		"form": return _pick(["fey", "celestial", "fiend", "x"])
		"kind": return _pick(Homebrew.KINDS.keys() + ["familiar", "familiar", "steed", "ally", "ally","npc", "skill", "save", "spells", "monsters", "subclasses", "torch", "read_aloud", "rumor", "craft", "attack"])
		"key": return _pick(["perception", "dex", "str", "initiative"])
		"condition": return _pick(Conditions.ALL if Conditions.ALL is Array else ["prone"])
		"dice": return _pick(["1d20+3", "2d6", "d8"])
		"date": return "2026-12-30"
		"time": return "18:00"
		"hp", "temp_hp", "amount", "xp", "qty", "dc", "seconds", "levels", "delta", "gold", "value", "index", "size": return rng.randi_range(-2, 30)
		"text", "title", "name", "note", "notes", "label", "goal", "reward", "dm_note": return _pick(["Ahoj", "/r 2d6+3", "/rs 1d20 adv", "/s tajné", "/s hrac1 ahoj", "Něco"])
		"public", "open", "hidden", "on", "enabled", "digital", "approved", "all", "safe", "interested", "reveal_hidden", "roll_hp": return rng.randf() < 0.5
		"item": return _pick(["longsword", "torch", "shield", "potion_of_healing", "scroll:sleep", "longsword+1", "cloak_of_protection", "chain_mail+9", "potion_of_heroism"])
		"status": return _pick(["done", "rejected", "approved"])
		"adv": return _pick(["none", "adv", "dis"])
		"choice": return _pick(["yes", "no", "roll"])
		"prompt_id": return camp.pending.prompt.get("prompt_id", "") if camp.pending != null else "x"
		"results": return [rng.randi_range(1, 20), rng.randi_range(1, 20)]
		"result": return rng.randi_range(1, 20)
		"req_id": return _pick(s["roll_requests"].keys()) if s["roll_requests"].size() > 0 else "r1"
		"roll_id": return "g1:r1"
		"monsters": return [{"id": "goblin_warrior", "count": 1, "pos": cell}]
		"monster_id": return _pick(["goblin_warrior", "wolf", "owl", "cat", "warhorse", Companions.STEED, "x"])
		"id": return _pick(["goblin_warrior", "wolf", "x"])
		"ambient": return _pick(["bright", "dim", "dark"])
		"light": return {"ambient": "dim", "sources": [{"pos": cell, "kind": "torch"}]}
		"sources": return [{"pos": cell, "kind": "torch"}]
		"surprised": return [_pick(cr)] if cr.size() > 0 else []
		"changes": return {"prepared": ["bless"], "weapon_masteries": ["longsword"], "asi": {"str": 2}, "picks": {"land": ["arid"]}, "spellbook": ["sleep"], "scholar": "arcana"}
		"choices": return _choices()
		"campaign_id": return "demo"
		"action": return _action(cell, cr)
		"slots", "days": return [{"date": "2026-12-30", "from": "18:00", "to": "22:00"}]
		"resource": return _pick(["second_wind", "rage", "x"])
		"mime": return "image/png"
		"mode": return _pick(["party", "dynamic", "manual"])
		"portrait": return "pc_elf_wizard"
		"token_color": return "#ff0000"
	return _pick(["x", 1, true])


func _mutate(v) -> Variant:
	# Platný objekt, kterému se občas rozbije jedna (i vnořená) hodnota.
	if not (v is Dictionary) or v.is_empty():
		return v
	var d: Dictionary = v.duplicate(true)
	if rng.randf() < 0.3:
		return d
	var node: Variant = d
	for _i in 4:
		var ks: Array = node.keys() if node is Dictionary else range(node.size())
		if ks.is_empty():
			break
		var k = _pick(ks)
		if (node[k] is Dictionary or node[k] is Array) and node[k].size() > 0 and rng.randf() < 0.7:
			node = node[k]
			continue
		node[k] = _junk(0)
		break
	return d


func _choices() -> Dictionary:
	var arr = JsonUtil.load_file("res://data/demo/premade.json", [])
	return _mutate(_pick(arr))


func _action(cell: Array, cr: Array) -> Dictionary:
	var camp := core.get_campaign("demo")
	var c := camp.combat.creature(camp.combat.current_id())
	var a := {"type": _pick(["move", "attack", "cast", "end_turn", "dash", "hide", "help", "rage", "wild_shape", "ready", "door", "stand_up", "mount", "dismount"]),
		"mount_id": _pick(cr),
		"to": cell, "target_id": _pick(cr), "targets": [_pick(cr)], "point": cell, "slot_level": rng.randi_range(0, 3)}
	if c.get("attacks", []).size() > 0:
		a["attack_id"] = str(_pick(c["attacks"])["id"])
	if c.get("spells", []).size() > 0:
		a["spell_id"] = _pick(c["spells"])
	if rng.randf() < 0.35:
		a[_pick(a.keys() + ["riders", "metamagic", "mode", "variant", "path", "form", "free", "repeat", "damage_type", "trigger", "skill"])] = _junk(0)
	return a
