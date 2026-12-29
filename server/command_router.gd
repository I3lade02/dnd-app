# command_router.gd – herní příkazy v otevřené kampani: postavy, akce v souboji, reakce, nastavení, chat
# a příkazy DM (dm.*). Každá změna = události v logu kampaně; po každé změně se rozešle filtrovaný stav.
# Neplatný požadavek → error, žádná událost.
class_name CommandRouter
extends RefCounted

const SHORT_REST_RESOURCES := {"second_wind": 1, "adrenaline_rush": -1, "action_surge": -1, "channel_divinity": 1,
	"rage": 1, "wild_shape": 1, "focus": -1}

# ServerCore vlastní router. Slabý zpětný odkaz umožní uvolnit server i kampaně.
var _server: WeakRef
var core:
	get:
		return _server.get_ref()
var ability_rolls: Dictionary = {}  # "<campaign>:<user>" -> poslední hody 4d6 (pro validaci metody „hod“)


func _init(server_core) -> void:
	_server = weakref(server_core)


func _err(conn_id: int, code: String, msg: String, rid: String) -> void:
	core.send_error(conn_id, code, msg, rid)


func _ok(conn_id: int, rid: String, p: Dictionary = {}) -> void:
	core.send(conn_id, Protocol.OK, p, rid)


func handle(conn_id: int, camp: Campaign, user: Dictionary, t: String, p: Dictionary, rid: String) -> void:
	var uid := str(user["id"])
	if not camp.is_member(uid):
		_err(conn_id, "no_access", "Nejsi členem kampaně.", rid)
		return
	var is_dm := camp.is_dm(uid)
	if t.begins_with("dm.") and not is_dm:
		_err(conn_id, "not_dm", "Tohle smí jen DM.", rid)
		return
	match t:
		Protocol.CHAR_ROLL_ABILITIES:
			var d := Dice.new(int(Time.get_ticks_usec()))
			var rolls := Dice.ability_rolls_4d6(d)
			var totals: Array = rolls.map(func(r): return r["total"])
			ability_rolls[camp.id + ":" + uid] = totals
			core.send(conn_id, Protocol.ABILITY_ROLLS, {"rolls": rolls, "totals": totals}, rid)
		Protocol.CHAR_CREATE:
			_char_create(conn_id, camp, uid, is_dm, p, rid)
		Protocol.CHAR_UPDATE:
			_char_update(conn_id, camp, uid, is_dm, p, rid)
		Protocol.CHAR_LEVEL_UP:
			_char_level_up(conn_id, camp, uid, is_dm, p, rid)
		Protocol.CHAR_PREPARE:
			_char_prepare(conn_id, camp, uid, is_dm, p, rid)
		Protocol.CHAR_ITEM:
			ItemCommands.handle(self, conn_id, camp, uid, is_dm, p, rid)
		Protocol.CHAR_LASTING:
			TravelCommands.end_own(self, conn_id, camp, uid, is_dm, p, rid)
		Protocol.LOOT_TAKE, Protocol.LOOT_SPLIT, Protocol.SHOP_BUY, Protocol.SHOP_SELL:
			TradeCommands.handle(self, conn_id, camp, uid, is_dm, t, p, rid)
		Protocol.CHAR_CAST:
			CampCommands.handle(self, conn_id, camp, uid, is_dm, p, rid)
		Protocol.CHAR_COMPANION:
			CompanionCommands.handle(self, conn_id, camp, uid, is_dm, p, rid)
		Protocol.CHAR_LIGHT:
			_char_light(conn_id, camp, uid, is_dm, p, rid)
		Protocol.CHAR_RESOURCE:
			_char_resource(conn_id, camp, uid, is_dm, p, rid)
		Protocol.CHAR_CLAIM:
			var ch: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
			if ch.is_empty() or not bool(ch.get("approved", false)) or str(ch.get("owner_user_id", "")) != "":
				_err(conn_id, "cannot_claim", "Tuto postavu si nelze vzít.", rid)
				return
			_commit(camp, [camp.emit(Campaign.CHARACTER_CLAIMED, {"char_id": ch["id"], "user_id": uid})])
			_ok(conn_id, rid)
		Protocol.CHAR_RELEASE:
			var ch2: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
			if ch2.is_empty() or (str(ch2.get("owner_user_id", "")) != uid and not is_dm):
				_err(conn_id, "not_owner", "To není tvoje postava.", rid)
				return
			_commit(camp, [camp.emit(Campaign.CHARACTER_CLAIMED, {"char_id": ch2["id"], "user_id": ""})])
			_ok(conn_id, rid)
		Protocol.ACTION_REQUEST:
			_action(conn_id, camp, uid, is_dm, p, rid)
		Protocol.REACTION_ANSWER, Protocol.ROLL_PHYSICAL_RESULT:
			_answer(conn_id, camp, uid, is_dm, p, rid)
		Protocol.PREFS_SET:
			_prefs(conn_id, camp, uid, p, rid)
		Protocol.ROLL_REQUEST_ANSWER:
			_roll_request_answer(conn_id, camp, uid, is_dm, p, rid)
		Protocol.EXPLORE_MOVE:
			_explore_move(conn_id, camp, uid, is_dm, p, rid)
		Protocol.EXPLORE_DOOR:
			_explore_door(conn_id, camp, uid, is_dm, p, rid)
		Protocol.CHAT_SEND:
			var text := str(p.get("text", "")).strip_edges().left(500)
			if text == "":
				return
			_chat(conn_id, camp, uid, is_dm, text, str(p.get("to", "")), rid)
		_:
			if t.begins_with("wm."):
				WMCommands.handle(self, conn_id, camp, uid, is_dm, t.substr(3), p, rid)
			elif t.begins_with("dm."):
				_dm(conn_id, camp, uid, t.substr(3), p, rid)
			else:
				_err(conn_id, "unknown", "Neznámý příkaz %s." % t, rid)


func _chat(conn_id: int, camp: Campaign, uid: String, is_dm: bool, text: String, to: String, rid: String) -> void:
	var who := {"from": uid, "from_name": camp.state["members"][uid].get("name", "")}
	var cmd := ChatCommand.parse(text)
	match str(cmd["kind"]):
		"error":
			_err(conn_id, "bad_command", str(cmd["msg"]), rid)
			return
		"roll":
			var d := who.merged(ChatCommand.roll(camp.dice, cmd))
			d["secret"] = bool(cmd["secret"])
			_commit(camp, [camp.emit(Campaign.CHAT_ROLL, d, ("dm" if is_dm else "dm+player:" + uid) if d["secret"] else "all")])
			_ok(conn_id, rid)
			return
		"whisper":
			text = str(cmd["text"])
			to = str(camp.state.get("dm", ""))
			if is_dm:
				var target := ChatCommand.whisper_target(text, camp.state["members"], uid)
				if target.is_empty() or str(target["text"]) == "":
					_err(conn_id, "bad_target", "Napiš /s jméno hráče a text.", rid)
					return
				to = str(target["uid"])
				text = str(target["text"])
	_commit(camp, [camp.emit(Campaign.CHAT_MESSAGE, who.merged({"text": text, "to": to}),
		"all" if to == "" else "dm+player:" + (to if is_dm else uid))])
	_ok(conn_id, rid)


func _commit(camp: Campaign, events: Array) -> void:
	core.broadcast(camp, events)
	AutoDriver.touched(core, camp, events)


# --- Postavy -----------------------------------------------------------------------------

func _char_create(conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	var choices: Dictionary = p.get("choices", {})
	if str(choices.get("ability_method", "")) == "roll":
		choices["rolled"] = ability_rolls.get(camp.id + ":" + uid, [])
	var db := camp.engine.content as ContentDB
	var b := CharacterBuilder.build(choices, db)
	if not b["ok"]:
		_err(conn_id, "invalid_character", "\n".join(b["errors"]), rid)
		return
	var ch: Dictionary = b["character"]
	ch["id"] = "ch_" + Crypto.new().generate_random_bytes(4).hex_encode()
	ch["owner_user_id"] = str(p.get("owner_user_id", "")) if is_dm else uid
	ch["approved"] = is_dm
	ch["description"] = str(choices.get("description", "")).left(1000)
	ch["token_color"] = str(choices.get("token_color", "#4a7fc0"))
	if CharacterBuilder.valid_portrait(choices.get("portrait", "")):
		ch["portrait"] = str(choices["portrait"])
	_commit(camp, [camp.emit(Campaign.CHARACTER_SAVED, {"character": ch})])
	_ok(conn_id, rid, {"char_id": ch["id"]})


func _char_update(conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	var old: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
	if old.is_empty() or (str(old.get("owner_user_id", "")) != uid and not is_dm):
		_err(conn_id, "not_owner", "To není tvoje postava.", rid)
		return
	var ch: Dictionary = old.duplicate(true)
	# Popis a poznámky smí měnit vlastník vždy; celé volby jen před schválením (nebo DM).
	for k in ["notes", "description", "token_color"]:
		if p.has(k):
			ch[k] = str(p[k]).left(4000)
	if p.has("portrait"):
		if str(p["portrait"]) == "":
			ch.erase("portrait")
		elif CharacterBuilder.valid_portrait(p["portrait"]):
			ch["portrait"] = str(p["portrait"])
	if p.has("choices") and (is_dm or not bool(old.get("approved", false))):
		var b := CharacterBuilder.build(p["choices"], camp.engine.content)
		if not b["ok"]:
			_err(conn_id, "invalid_character", "\n".join(b["errors"]), rid)
			return
		var nc: Dictionary = b["character"]
		for k in ["id", "owner_user_id", "description", "token_color", "notes", "xp", "portrait"]:
			if ch.has(k):
				nc[k] = ch[k]
		nc["approved"] = is_dm and bool(old.get("approved", false))
		ch = nc
	_commit(camp, [camp.emit(Campaign.CHARACTER_SAVED, {"character": ch})])
	_ok(conn_id, rid)


# Volby, které smí změnit postup na úroveň, a jejich typ (ze sítě může přijít cokoli).
const LEVEL_UP_KEYS := {"spellbook": TYPE_ARRAY, "prepared": TYPE_ARRAY, "cantrips": TYPE_ARRAY, "scholar": TYPE_STRING, "subclass": TYPE_STRING,
	"expertise": TYPE_ARRAY, "fighting_style": TYPE_STRING, "weapon_masteries": TYPE_ARRAY, "picks": TYPE_DICTIONARY, "asi": TYPE_DICTIONARY}


func _char_resource(conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	# Ruční počitadlo zdroje (např. zdroje homebrew podtřídy): utratit / vrátit. V souboji se mění tvor postavy
	# (po souboji se stav přenese na kartu), jinak karta.
	var ch: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
	if ch.is_empty() or (str(ch.get("owner_user_id", "")) != uid and not is_dm):
		_err(conn_id, "not_owner", "To není tvoje postava.", rid)
		return
	var r := str(p.get("resource", ""))
	var delta := clampi(int(p.get("delta", -1)), -20, 20)
	var cid := "pc_" + str(ch["id"])
	var d := CharacterBuilder.derive(ch, camp.engine.content)
	var label := str(d.get("resource_info", {}).get(r, {}).get("name", r))
	if camp.combat.is_active() and camp.combat.has_creature(cid):
		var cr := camp.combat.creature(cid)
		var cur = cr.get("resources", {}).get(r)
		if cur == null:
			_err(conn_id, "bad_input", "Neznámý zdroj.", rid)
			return
		var before := int(cur.get("current", 0)) if cur is Dictionary else int(cur)
		var mx := int(cur.get("max", before)) if cur is Dictionary else before
		var after := clampi(before + delta, 0, mx)
		if after == before:
			_ok(conn_id, rid)
			return
		_commit(camp, [camp.emit(EventTypes.RESOURCE_SPENT if delta < 0 else EventTypes.RESOURCE_RESTORED,
			{"creature_id": cid, "resource": "res:" + r, "label": label, "amount": absi(after - before), "before": before, "after": after, "manual": true}, "all")])
		_ok(conn_id, rid)
		return
	if not d["resources"].has(r):
		_err(conn_id, "bad_input", "Neznámý zdroj.", rid)
		return
	var c2: Dictionary = ch.duplicate(true)
	var res: Dictionary = c2.get("resources", {})
	var mx2 := int(d["resources"][r]["max"])
	var cur2 := int(d["resources"][r]["current"])
	res[r] = {"max": mx2, "current": clampi(cur2 + delta, 0, mx2)}
	c2["resources"] = res
	if r == "magical_cunning" and delta < 0 and cur2 > 0:
		# Magical Cunning (minutový rituál mimo souboj): vrátí polovinu slotů Pact Magic, zaokrouhleno nahoru.
		var sl: Dictionary = d["slots"].duplicate(true)
		for k in sl:
			sl[k]["current"] = mini(int(sl[k]["max"]), int(sl[k]["current"]) + int(ceil(int(sl[k]["max"]) / 2.0)))
		c2["slots"] = sl
	_commit(camp, [camp.emit(Campaign.CHARACTER_SAVED, {"character": c2}, "all")])
	_ok(conn_id, rid)


func _char_prepare(conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	# Nová příprava po dlouhém odpočinku (kouzla, Weapon Mastery, krajina druida). Hráč jednou za odpočinek, DM kdykoli.
	var old: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
	if old.is_empty() or (str(old.get("owner_user_id", "")) != uid and not is_dm):
		_err(conn_id, "not_owner", "To není tvoje postava.", rid)
		return
	if not is_dm and not bool(old.get("rest_open", false)):
		_err(conn_id, "no_rest", "Přípravu jde změnit po dlouhém odpočinku.", rid)
		return
	if camp.combat.is_active() and camp.combat.has_creature("pc_" + str(old["id"])):
		_err(conn_id, "in_combat", "Přípravu jde změnit až po souboji.", rid)
		return
	var db: ContentDB = camp.engine.content
	var changes: Dictionary = p["changes"] if p.get("changes") is Dictionary else {}
	var ch := CharacterBuilder.with_rest_changes(old, changes, db)
	var errs := CharacterBuilder.rest_change_errors(old, ch, db)
	if errs.size() > 0:
		_err(conn_id, "invalid_character", "\n".join(errs), rid)
		return
	ch.erase("rest_open")
	ch.erase("rest_short")
	_commit(camp, [camp.emit(Campaign.CHARACTER_SAVED, {"character": ch}, "all")])
	_ok(conn_id, rid)


func _char_light(conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	# Postava rozsvítí nebo zhasne světlo, které má ve výbavě (nebo umí cantrip Light); DM může dát jakékoli.
	var ch: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
	if ch.is_empty() or (str(ch.get("owner_user_id", "")) != uid and not is_dm):
		_err(conn_id, "not_owner", "To není tvoje postava.", rid)
		return
	var kind := str(p.get("kind", ""))
	if kind != "" and not (LightMap.CARRIED.has(kind) if is_dm else CharacterBuilder.light_kinds(ch, camp.engine.content).has(kind)):
		_err(conn_id, "no_light", "Takové světlo postava nemá.", rid)
		return
	var g := camp.next_group()
	var evs: Array = [camp.emit(Campaign.CHARACTER_LIGHT, {"char_id": ch["id"], "kind": kind}, "all", g)]
	var cid := "pc_" + str(ch["id"])
	if camp.combat.is_active() and camp.combat.has_creature(cid):
		evs.append(camp.emit(EventTypes.LIGHT_SET, {"creature_id": cid, "light": LightMap.carried(kind)}, "all", g))
	_commit(camp, evs)
	_ok(conn_id, rid)


func _char_level_up(conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	# Postup na další úroveň: hráč s dost XP, nebo DM kdykoli (milníky). Nové volby (kniha kouzel, připravená
	# kouzla, Scholar) se ověří stejně jako při tvorbě; HP max se zvýší o průměr kostky + Con.
	var old: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
	if old.is_empty() or (str(old.get("owner_user_id", "")) != uid and not is_dm):
		_err(conn_id, "not_owner", "To není tvoje postava.", rid)
		return
	var lvl := CharacterBuilder.level_of(old)
	if lvl >= CharacterBuilder.MAX_LEVEL:
		_err(conn_id, "max_level", "Nejvyšší úroveň je zatím %d." % CharacterBuilder.MAX_LEVEL, rid)
		return
	if not is_dm and not CharacterBuilder.can_level_up(old):
		_err(conn_id, "no_xp", "Na další úroveň je potřeba %d XP." % Ability.xp_for_level(lvl + 1), rid)
		return
	if camp.combat.is_active() and camp.combat.has_creature("pc_" + str(old["id"])):
		_err(conn_id, "in_combat", "Postup na úroveň až po souboji.", rid)
		return
	var db: ContentDB = camp.engine.content
	var raw = p.get("changes", {})
	var changes := {}
	if raw is Dictionary:
		for k in LEVEL_UP_KEYS:
			if raw.has(k) and typeof(raw[k]) == LEVEL_UP_KEYS[k]:
				changes[k] = raw[k]
	var ch := CharacterBuilder.with_level_changes(old, changes, db)
	if lvl + 1 != Homebrew.SUBCLASS_LEVEL:
		# Podtřída se volí jen při postupu na její úroveň.
		if old.has("subclass"):
			ch["subclass"] = old["subclass"]
		else:
			ch.erase("subclass")
	var errs := CharacterBuilder.validate(ch, db)
	if errs.size() > 0:
		_err(conn_id, "invalid_character", "\n".join(errs), rid)
		return
	var d_old := CharacterBuilder.derive(old, db)
	var d_new := CharacterBuilder.derive(ch, db)
	var gain := int(d_new["hp_max"]) - int(d_old["hp_max"])
	var hp: Dictionary = ch.get("hp", {"max": d_old["hp_max"], "current": d_old["hp_max"], "temp": 0}).duplicate()
	hp["max"] = int(d_new["hp_max"])
	hp["current"] = mini(int(d_new["hp_max"]), int(hp.get("current", 0)) + gain)
	ch["hp"] = hp
	var hd: Dictionary = ch.get("hit_dice", {}).duplicate()
	hd["total"] = lvl + 1
	ch["hit_dice"] = hd
	# Nové zdroje a sloty: přírůstek maxima se přičte k aktuálnímu stavu.
	var res := {}
	for r in d_new["resources"]:
		var mx := int(d_new["resources"][r]["max"])
		var old_max := int(d_old["resources"].get(r, {}).get("max", 0))
		var cur := int(old.get("resources", {}).get(r, {}).get("current", old_max))
		res[r] = {"max": mx, "current": clampi(cur + mx - old_max, 0, mx)}
	ch["resources"] = res
	var slots := {}
	for k2 in d_new["slots"]:
		var mx2 := int(d_new["slots"][k2]["max"])
		var old_max2 := int(d_old["slots"].get(k2, {}).get("max", 0))
		var cur2 := int(old.get("slots", {}).get(k2, {}).get("current", old_max2))
		slots[k2] = {"max": mx2, "current": clampi(cur2 + mx2 - old_max2, 0, mx2)}
	ch["slots"] = slots
	var free := {}
	for s in d_new["free_casts"]:
		var mx3 := int(d_new["free_casts"][s]["max"])
		var o3: Dictionary = d_old["free_casts"].get(s, {"max": 0, "current": 0})
		free[s] = {"max": mx3, "current": clampi(int(o3["current"]) + mx3 - int(o3["max"]), 0, mx3)}
	ch["free_casts"] = free
	var g := camp.next_group()
	_commit(camp, [camp.emit(Campaign.CHARACTER_SAVED, {"character": ch}, "all", g),
		camp.emit(Campaign.CHARACTER_LEVELED, {"char_id": ch["id"], "name": ch.get("name", ""), "level": lvl + 1, "hp_gain": gain}, "all", g)])
	_ok(conn_id, rid)


# --- Souboj: akce a reakce ------------------------------------------------------------------

func _action(conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	if not camp.combat.is_active():
		_err(conn_id, "no_combat", "Neprobíhá souboj.", rid)
		return
	if camp.pending != null:
		_err(conn_id, "waiting", "Čeká se na odpověď (reakce nebo hod).", rid)
		return
	var actor_id := str(p.get("actor_id", ""))
	var action: Dictionary = p.get("action", {}).duplicate(true)
	for k in action.keys():
		if str(k).begins_with("_"):
			action.erase(k)   # interní klíče (např. _cost_only pro náhled v klientu) ze sítě nepřijímáme
	var v := camp.engine.validate(camp.combat, {"user_id": uid, "is_dm": is_dm}, actor_id, action)
	if not v["ok"]:
		_err(conn_id, "invalid_action", v["reason"], rid)
		return
	if is_dm and str(AutoDriver.wants(camp).get("cid", "")) == actor_id:
		camp.auto_hold = camp.combat.turn_id()      # DM sáhl na tvora na autopilota: tenhle tah si dohraje sám
		camp.auto_turn = {}
	perform(camp, uid, actor_id, action)
	_ok(conn_id, rid)


func perform(camp: Campaign, uid: String, actor_id: String, action: Dictionary) -> void:
	# Provede už ověřenou akci (hráče, DM nebo autopilota).
	var group := camp.next_group()
	var evs: Array = []
	evs.append(camp.emit(Campaign.ACTION_REQUESTED, {"actor_id": actor_id, "action": action, "user_id": uid}, "dm", group))
	var actor := camp.combat.creature(actor_id)
	if bool(actor.get("hidden", false)) and ["attack", "cast"].has(str(action.get("type", ""))):
		evs.append(camp.emit(EventTypes.HIDDEN_CHANGED, {"creature_id": actor_id, "hidden": false}, "all", group))
	var a2: Dictionary = action.duplicate(true)
	a2["_group"] = group
	var r := AutoDriver.settle(camp, camp.engine.resolve(camp.combat, actor_id, a2, camp.dice))
	evs.append_array(camp.record(r["events"]))
	_set_pending(camp, r["pending"])
	_commit(camp, evs)


func _roll_request_answer(conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	var req: Dictionary = camp.state.get("roll_requests", {}).get(str(p.get("req_id", "")), {})
	if req.is_empty():
		_err(conn_id, "no_request", "Žádost o hod už neplatí.", rid)
		return
	if str(req.get("user_id", "")) != uid and not is_dm:
		_err(conn_id, "not_yours", "Tahle žádost není pro tebe.", rid)
		return
	var phys := -1
	if p.has("result") and p["result"] != null:
		phys = clampi(int(p["result"]), 1, 20)
	_commit(camp, [roll_request_result(camp, req, phys, camp.next_group())])
	_ok(conn_id, rid)


func roll_request_result(camp: Campaign, req: Dictionary, physical: int, g: String) -> Dictionary:
	# Vyhodnotí žádost o hod: d20 (+ výhoda/nevýhoda) + bonus postavy (v souboji z tvora, jinak z karty).
	var ch: Dictionary = camp.state["characters"].get(str(req.get("char_id", "")), {})
	var bonus := 0
	var kind := str(req.get("kind", "skill"))
	var key := str(req.get("key", ""))
	var cr := camp.combat.creature("pc_" + str(req.get("char_id", ""))) if camp.combat.is_active() else {}
	if not cr.is_empty():
		match kind:
			"skill": bonus = int(cr.get("skill_bonus", {}).get(key, 0))
			"save": bonus = int(cr.get("save_bonus", {}).get(key, 0))
			_: bonus = Creature.amod(cr, key)
	elif not ch.is_empty():
		var d := CharacterBuilder.derive(ch, camp.engine.content)
		match kind:
			"skill": bonus = int(d["skills"].get(key, 0))
			"save": bonus = int(d["saves"].get(key, 0))
			_: bonus = int(d["mods"].get(key, 0))
	var results: Array = []
	if physical > 0:
		results = [physical]
	else:
		results = [camp.dice.roll_die(20)]
		if str(req.get("adv", "none")) != "none":
			results.append(camp.dice.roll_die(20))
	var kept := int(results[0])
	if results.size() > 1:
		kept = maxi(int(results[0]), int(results[1])) if str(req.get("adv", "")) == "adv" else mini(int(results[0]), int(results[1]))
	var total := kept + bonus
	var owner := str(req.get("user_id", ""))
	return camp.emit(Campaign.ROLL_REQUEST_RESULT, {"req_id": req["id"], "char_id": req.get("char_id", ""), "char_name": req.get("char_name", ""),
		"kind": kind, "key": key, "label": req.get("label", ""), "results": results, "kept": kept, "bonus": bonus, "total": total,
		"dc": int(req.get("dc", 10)), "success": total >= int(req.get("dc", 10)), "physical": physical > 0},
		("dm+player:" + owner) if owner != "" else "dm", g)


func _explore_move(conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	var tid := str(p.get("token_id", ""))
	var why := Exploration.can_move(camp.state, tid, uid, is_dm)
	if why == "" and camp.combat.is_active():
		why = "Probíhá souboj."
	if why != "":
		_err(conn_id, "cannot_move", why, rid)
		return
	var to_a: Array = p["to"] if p.get("to") is Array else [0, 0]
	var to := Vector2i(int(to_a[0]), int(to_a[1]))
	var res := Exploration.find_path(camp.state, tid, to, not is_dm)
	if not res["ok"]:
		_err(conn_id, "cannot_move", res["reason"], rid)
		return
	if res["path"].is_empty():
		_ok(conn_id, rid)
		return
	var tok: Dictionary = camp.state["explore"]["tokens"][tid]
	var vis := "dm" if bool(tok.get("hidden", false)) else "all"
	_commit(camp, [camp.emit(Exploration.TOKEN_MOVED, {"token_id": tid, "name": tok.get("name", ""), "from": tok.get("pos", [0, 0]).duplicate(),
		"to": [to.x, to.y], "path": res["path"]}, vis)])
	_ok(conn_id, rid)


func _explore_door(conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	if not Exploration.is_active(camp.state) or camp.combat.is_active():
		_err(conn_id, "no_explore", "Neprobíhá průzkum.", rid)
		return
	var did := str(p.get("door_id", ""))
	var mid := str(camp.state["explore"]["map_id"])
	var door := MapData.find_wall(camp.state["maps"].get(mid, {}).get("walls", []), did)
	if door.is_empty() or not MapData.is_door(door):
		_err(conn_id, "bad_door", "Neznámé dveře.", rid)
		return
	var state := str(door.get("state", "closed"))
	if not is_dm:
		if str(door.get("kind", "")) == "secret_door" and state != "open":
			_err(conn_id, "bad_door", "Neznámé dveře.", rid)
			return
		if not Exploration.door_adjacent(camp.state, did, uid):
			_err(conn_id, "too_far", "Musíš stát u dveří.", rid)
			return
		if state == "locked":
			_err(conn_id, "locked", "Dveře jsou zamčené.", rid)
			return
	var opening := bool(p.get("open", true))
	_commit(camp, [camp.emit(Campaign.DOOR_TOGGLED, {"map_id": mid, "door_id": did, "state": "open" if opening else "closed",
		"open": opening, "by": camp.state["members"].get(uid, {}).get("name", "")}, "all")])
	_ok(conn_id, rid)


func _set_pending(camp: Campaign, pending) -> void:
	camp.pending = pending
	camp.pending_deadline = 0
	if pending != null:
		var to := int(pending.prompt.get("timeout", 0))
		if to > 0:
			camp.pending_deadline = core.now_ms() + to * 1000
	camp.save_pending()


func _answer(conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	if camp.pending == null:
		_err(conn_id, "no_prompt", "Na nic se nečeká.", rid)
		return
	var pr: Dictionary = camp.pending.prompt
	if str(p.get("prompt_id", "")) != str(pr.get("prompt_id", "")):
		_err(conn_id, "stale_prompt", "Tahle výzva už neplatí.", rid)
		return
	if str(pr.get("to", "")) != uid and not is_dm:
		_err(conn_id, "not_yours", "Tahle výzva není pro tebe.", rid)
		return
	var ans := {"choice": str(p.get("choice", "no"))}
	if p.has("results"):
		ans["results"] = p["results"]
	if bool(p.get("digital", false)):
		ans["digital"] = true
	if p.has("option"):
		ans["option"] = p["option"]
		ans["attack_id"] = str(p["option"])
	answer_pending(camp, ans)
	_ok(conn_id, rid)


func answer_pending(camp: Campaign, ans: Dictionary) -> void:
	var r := AutoDriver.settle(camp, camp.engine.resume(camp.combat, camp.pending, ans, camp.dice))
	var evs := camp.record(r["events"])
	_set_pending(camp, r["pending"])
	_commit(camp, evs)


func _prefs(conn_id: int, camp: Campaign, uid: String, p: Dictionary, rid: String) -> void:
	var prefs := camp.prefs_of(uid)
	if p.has("physical"):
		prefs["physical"] = bool(p["physical"])
	if p.has("oa_pref") and ["ask", "never", "always"].has(str(p["oa_pref"])):
		prefs["oa_pref"] = str(p["oa_pref"])
	var evs: Array = [camp.emit(Campaign.PREFS_SET, {"user_id": uid, "prefs": prefs}, "player:" + uid)]
	if camp.combat.is_active():
		evs.append(camp.emit(EventTypes.DICE_MODE_SET, {"user_id": uid, "physical": prefs["physical"], "oa_pref": prefs["oa_pref"]}, "dm+player:" + uid))
	_commit(camp, evs)
	_ok(conn_id, rid)


# --- Příkazy DM ---------------------------------------------------------------------------

func _dm(conn_id: int, camp: Campaign, uid: String, cmd: String, p: Dictionary, rid: String) -> void:
	var cs := camp.combat
	var in_combat := cs.is_active()
	var cid := str(p.get("creature_id", ""))
	var needs_combat := ["set_hp", "set_temp_hp", "add_condition", "remove_condition", "undo", "move_any_token",
		"move_token", "end_turn", "reorder_initiative", "add_combatant", "remove_combatant", "reveal_token",
		"grant_inspiration", "trigger_ready", "end_combat", "edit_roll", "force_digital", "remove_zone", "set_control", "autoplay"]
	if needs_combat.has(cmd) and not in_combat:
		_err(conn_id, "no_combat", "Neprobíhá souboj.", rid)
		return
	if ["set_hp", "set_temp_hp", "add_condition", "remove_condition", "move_any_token", "move_token", "remove_combatant",
			"reveal_token", "trigger_ready", "set_control"].has(cmd) and not cs.has_creature(cid):
		_err(conn_id, "bad_target", "Neznámý tvor.", rid)
		return
	var blocked_by_pending := ["set_hp", "set_temp_hp", "add_condition", "remove_condition", "move_any_token", "move_token",
		"end_turn", "reorder_initiative", "add_combatant", "remove_combatant", "trigger_ready", "end_combat", "start_combat",
		"edit_roll", "set_control"]
	if camp.pending != null and blocked_by_pending.has(cmd):
		_err(conn_id, "waiting", "Nejdřív se musí vyřešit výzva (nebo ji zruš přes Vrátit).", rid)
		return
	var g := camp.next_group()
	var evs: Array = []
	match cmd:
		"start_combat":
			var res := start_combat(camp, p)
			if not res["ok"]:
				_err(conn_id, "cannot_start", res["reason"], rid)
				return
			evs = res["events"]
		"set_hp":
			var c := cs.creature(cid)
			var hp := clampi(int(p.get("hp", 0)), 0, maxi(int(c.get("hp_max", 1)), int(p.get("hp", 0))))
			var hp_was := int(c.get("hp", 0))      # c je živý stav – po události už má novou hodnotu
			evs.append(camp.emit(EventTypes.DM_OVERRIDE, {"what": "hp", "target_id": cid, "before": hp_was, "after": hp}, "all", g))
			if hp > 0 and Conditions.has(c, "unconscious"):
				evs.append(camp.emit(EventTypes.CONDITION_REMOVED, {"target_id": cid, "condition": "unconscious", "reason": "dm"}, "all", g))
			elif hp == 0 and hp_was > 0:
				var ctx0 := camp.engine.manual(g)
				if c.get("kind", "") == "pc":
					camp.engine.add_condition(cs, ctx0, cid, "unconscious", "dm", {}, {"tag": "dying"})
				else:
					camp.engine.die(cs, ctx0, cid, "dm")
				evs.append_array(camp.record(camp.engine.take_events()))
		"set_temp_hp":
			var c2 := cs.creature(cid)
			evs.append(camp.emit(EventTypes.DM_OVERRIDE, {"what": "temp_hp", "target_id": cid, "before": c2.get("temp_hp", 0), "after": maxi(0, int(p.get("temp_hp", 0)))}, "all", g))
		"add_condition", "remove_condition":
			var cond := str(p.get("condition", ""))
			if not Conditions.ALL.has(cond):
				_err(conn_id, "bad_condition", "Neznámý stav.", rid)
				return
			var ctx := camp.engine.manual(g)
			if cmd == "add_condition":
				var extra := {}
				if cond == "exhaustion":
					extra["levels"] = int(p.get("levels", 1))
				camp.engine.add_condition(cs, ctx, cid, cond, "dm", {}, extra)
			else:
				camp.engine.remove_condition(cs, ctx, cid, cond, "dm")
			evs = camp.record(camp.engine.take_events())
		"undo":
			var grp := ""
			if camp.pending != null:
				grp = camp.pending.group
				_set_pending(camp, null)
			else:
				grp = Replay.last_undoable_group(camp.combat_events)
			if grp == "":
				_err(conn_id, "nothing_to_undo", "Není co vrátit.", rid)
				return
			evs.append(camp.emit(EventTypes.UNDO, {"group": grp}, "all", g))
			camp.auto_hold = cs.turn_id()      # vrácenou akci by autopilot hned zopakoval, tah teď patří DM
			camp.auto_turn = {}
		"move_any_token", "move_token":
			var to: Array = p["to"] if p.get("to") is Array else []
			var cell := TacticalGrid.v2i(to) if to.size() == 2 else Vector2i(-1, -1)
			if to.size() != 2 or not cs.grid().in_bounds(cell):
				_err(conn_id, "bad_cell", "Neplatné pole.", rid)
				return
			# Nikdo neskončí na někom jiném ani napůl ve zdi: když se tvor na pole nevejde, postaví se vedle.
			var mv := cs.creature(cid).duplicate()
			mv.erase("ride_n")
			var taken := {}
			for o in cs.creatures():
				if o["id"] != cid and Creature.blocks_space(o):
					for f in Creature.footprint(o):
						taken[f] = true
			var dest: Array = _free_area(cs.grid(), [cell.x, cell.y], taken, mv) if not Creature.is_dead(mv) else [cell.x, cell.y]
			evs.append(camp.emit(EventTypes.DM_OVERRIDE, {"what": "pos", "target_id": cid, "before": cs.creature(cid).get("pos", [0, 0]), "after": dest}, "all", g))
		"end_turn":
			var cur := cs.current_id()
			var r := AutoDriver.settle(camp, camp.engine.resolve(cs, cur, {"type": "end_turn", "_group": g}, camp.dice))
			evs = camp.record(r["events"])
			_set_pending(camp, r["pending"])
		"reorder_initiative":
			var order: Array = p.get("order", [])
			var have: Array = cs.data.get("order", []).duplicate()
			var o2: Array = order.duplicate()
			have.sort()
			o2.sort()
			if have != o2:
				_err(conn_id, "bad_order", "Pořadí musí obsahovat všechny účastníky.", rid)
				return
			evs.append(camp.emit(EventTypes.INITIATIVE_REORDERED, {"order": order, "by_dm": true}, "all", g))
		"add_combatant":
			var res2 := add_combatant(camp, p, g)
			if not res2["ok"]:
				_err(conn_id, "cannot_add", res2["reason"], rid)
				return
			evs = res2["events"]
		"remove_combatant":
			if cs.current_id() == cid:
				var r2 := camp.engine.resolve(cs, cid, {"type": "end_turn", "_group": g}, camp.dice)
				evs.append_array(camp.record(r2["events"]))
				if r2["pending"] != null:
					_set_pending(camp, r2["pending"])
			camp.engine.end_concentration(cs, camp.engine.manual(g), cid, "removed")
			evs.append_array(camp.record(camp.engine.take_events()))
			evs.append(camp.emit(EventTypes.COMBATANT_REMOVED, {"creature_id": cid}, "all", g))
		"reveal_token":
			evs.append(camp.emit(EventTypes.HIDDEN_CHANGED, {"creature_id": cid, "hidden": bool(p.get("hidden", false))}, "all", g))
		"set_control":
			# Kdo tvora ovládá a na čí je straně (spojenec, okouzlené monstrum, najatý žoldnéř).
			var side := str(p.get("side", cs.creature(cid).get("side", "enemy")))
			var ctrl := str(p.get("controller", "dm"))
			if not ["enemy", "neutral", "party"].has(side) or (ctrl != "dm" and not camp.is_member(ctrl)):
				_err(conn_id, "bad_target", "Neznámá strana nebo hráč.", rid)
				return
			for ov in [["side", side], ["controller", ctrl]]:
				if str(cs.creature(cid).get(ov[0], "")) != ov[1]:
					evs.append(camp.emit(EventTypes.DM_OVERRIDE, {"what": ov[0], "target_id": cid, "before": cs.creature(cid).get(ov[0], ""), "after": ov[1]}, "all", g))
		"grant_inspiration":
			if cs.has_creature(cid):
				evs.append(camp.emit(EventTypes.DM_OVERRIDE, {"what": "field", "field": "inspiration", "target_id": cid, "before": cs.creature(cid).get("inspiration", false), "after": true}, "all", g))
			else:
				var ch: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
				if ch.is_empty():
					_err(conn_id, "bad_target", "Neznámý tvor nebo postava.", rid)
					return
				var c3: Dictionary = ch.duplicate(true)
				c3["heroic_inspiration"] = true
				evs.append(camp.emit(Campaign.CHARACTER_SAVED, {"character": c3}, "all", g))
		"trigger_ready":
			var v := camp.engine.validate(cs, {"user_id": uid, "is_dm": true}, cid, {"type": "trigger_ready"})
			if not v["ok"]:
				_err(conn_id, "invalid_action", v["reason"], rid)
				return
			var r3 := camp.engine.resolve(cs, cid, {"type": "trigger_ready", "_group": g}, camp.dice)
			evs = camp.record(r3["events"])
			_set_pending(camp, r3["pending"])
		"set_reaction_timeout":
			var secs := clampi(int(p.get("seconds", 30)), 5, 600)
			evs.append(camp.emit(Campaign.CAMPAIGN_SETTING, {"key": "reaction_timeout", "value": secs}, "all", g))
			if in_combat:
				evs.append(camp.emit(EventTypes.SETTING_CHANGED, {"key": "reaction_timeout", "value": secs}, "all", g))
		"set_setting":
			var key := str(p.get("key", ""))
			if key == "strong_wind" and in_combat:      # počasí jen pro tenhle souboj
				_commit(camp, [camp.emit(EventTypes.SETTING_CHANGED, {"key": key, "value": bool(p.get("value", false))}, "all", g)])
				_ok(conn_id, rid)
				return
			if not ["monster_rolls_public", "knockout_monsters", "lock_player_movement", "publish_dc_results", "vision_own_only", "autopilot"].has(key):
				_err(conn_id, "bad_setting", "Neznámé nastavení.", rid)
				return
			evs.append(camp.emit(Campaign.CAMPAIGN_SETTING, {"key": key, "value": bool(p.get("value", false))}, "all", g))
			if in_combat:
				evs.append(camp.emit(EventTypes.SETTING_CHANGED, {"key": key, "value": bool(p.get("value", false))}, "all", g))
		"force_digital":
			var target_user := str(p.get("user_id", ""))
			evs.append(camp.emit(EventTypes.DICE_MODE_SET, {"user_id": target_user, "physical": false}, "dm+player:" + target_user, g))
			if camp.pending != null and str(camp.pending.prompt.get("kind", "")) == "physical_roll" and str(camp.pending.prompt.get("to", "")) == target_user:
				_commit(camp, evs)
				answer_pending(camp, {"choice": "roll", "digital": true})
				_ok(conn_id, rid)
				return
		"end_combat":
			evs = end_combat(camp, g)
		"hidden_roll":
			var expr := str(p.get("dice", "1d20"))
			if not Dice.is_valid(expr) or Dice.parse(expr)["terms"].is_empty():
				_err(conn_id, "bad_dice", "Neplatný zápis kostek.", rid)
				return
			var rr := camp.dice.roll_expr(expr)
			evs.append(camp.emit(Campaign.HIDDEN_ROLL, {"dice": expr, "results": rr["results"], "total": rr["total"],
				"label": str(p.get("label", "")).left(80), "public": bool(p.get("public", false))}, "all", g))
		"award_xp":
			var amount := int(p.get("amount", 0))
			var ids: Array = p.get("char_ids", [])
			var after := {}
			for chid in ids:
				var ch2: Dictionary = camp.state["characters"].get(str(chid), {})
				if not ch2.is_empty():
					after[chid] = maxi(0, int(ch2.get("xp", 0)) + amount)
			if after.is_empty():
				_err(conn_id, "bad_target", "Vyber postavy.", rid)
				return
			evs.append(camp.emit(Campaign.XP_AWARDED, {"char_ids": ids, "amount": amount, "after": after}, "all", g))
		"give_item":
			var ch3: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
			if ch3.is_empty():
				_err(conn_id, "bad_target", "Neznámá postava.", rid)
				return
			var inv: Array = ch3.get("inventory", []).duplicate(true)
			var item := str(p.get("item", "")).strip_edges()
			var qty := int(p.get("qty", 1))
			var gdb: ContentDB = camp.engine.content
			var known_base: bool = item.contains("+") and not Items.def_of(gdb, Items.base_id(item)).is_empty()
			if (known_base and Items.def_of(gdb, item).is_empty()) or (item.begins_with("scroll:") and gdb.spell(item).is_empty()):
				_err(conn_id, "bad_item", "Takový kouzelný předmět neznám.", rid)
				return
			if item != "":
				var found := false
				for it in inv:
					if it.get("item", "") == item:
						it["qty"] = int(it.get("qty", 1)) + qty
						found = true
				if not found:
					inv.append({"item": item, "qty": qty})
				inv = inv.filter(func(it): return int(it.get("qty", 1)) > 0)
			evs.append(camp.emit(Campaign.ITEM_GIVEN, {"char_id": ch3["id"], "item": item, "qty": qty, "gold": int(p.get("gold", 0)),
				"item_name": (camp.engine.content as ContentDB).item_name(item) if item != "" else "",
				"inventory_after": inv, "gold_after": maxi(0, int(ch3.get("gold", 0)) + int(p.get("gold", 0)))}, "all", g))
		"short_rest", "long_rest":
			if in_combat:
				_err(conn_id, "in_combat", "Odpočinek nejde během souboje.", rid)
				return
			evs.append(camp.emit(Campaign.REST_TAKEN, {"kind": cmd, "characters": rest_result(camp, cmd == "long_rest", p.get("char_ids", []))}, "all", g))
			evs.append_array(TravelCommands.after_rest(camp, cmd == "long_rest", p.get("char_ids", []), g))
		"approve_character":
			var ch4: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
			if ch4.is_empty():
				_err(conn_id, "bad_target", "Neznámá postava.", rid)
				return
			evs.append(camp.emit(Campaign.CHARACTER_APPROVED, {"char_id": ch4["id"], "approved": bool(p.get("approved", true)), "note": str(p.get("note", ""))}, "all", g))
		"delete_character":
			evs.append(camp.emit(Campaign.CHARACTER_DELETED, {"char_id": str(p.get("char_id", ""))}, "all", g))
		"create_invite":
			evs.append(camp.emit(Campaign.INVITE_CREATED, {"code": core.new_invite_code()}, "dm", g))
			core.update_meta(camp)
		"revoke_invite":
			evs.append(camp.emit(Campaign.INVITE_REVOKED, {"code": str(p.get("code", ""))}, "dm", g))
			core.update_meta(camp)
		"reveal_area", "hide_area":
			var res3 := fog_change(camp, p, cmd == "reveal_area")
			if not res3["ok"]:
				_err(conn_id, "bad_area", res3["reason"], rid)
				return
			evs.append(camp.emit(Campaign.FOG_CHANGED, res3["data"], "dm", g))
		"door":
			# {door_id, open?, locked?, secret?, map_id?} nebo {door_id, state, kind?}: DM mění dveře v souboji i na mapě.
			var did := str(p.get("door_id", ""))
			var mid := str(p.get("map_id", cs.data.get("map_id", "") if in_combat else camp.state.get("explore", {}).get("map_id", "")))
			var mdoor := MapData.find_wall(camp.state["maps"].get(mid, {}).get("walls", []), did)
			var cdoor: Dictionary = cs.grid().door(did) if in_combat and str(cs.data.get("map_id", "")) == mid else {}
			var cur: Dictionary = cdoor if not cdoor.is_empty() else mdoor
			if cur.is_empty() or not MapData.is_door(cur):
				_err(conn_id, "bad_door", "Neznámé dveře.", rid)
				return
			var nstate := str(p.get("state", ""))
			if not MapData.DOOR_STATES.has(nstate):
				var open_now := str(cur.get("state", "closed")) == "open"
				var opening := bool(p.get("open", open_now)) if p.has("open") else open_now
				var locked := bool(p["locked"]) if p.has("locked") else str(cur.get("state", "")) == "locked"
				nstate = "open" if opening else ("locked" if locked else "closed")
			var dd: Dictionary = {"door_id": did, "state": nstate, "open": nstate == "open"}
			if p.has("secret"):
				dd["kind"] = "secret_door" if bool(p["secret"]) else "door"
			elif p.has("kind") and MapData.DOOR_KINDS.has(str(p["kind"])):
				dd["kind"] = str(p["kind"])
			if not cdoor.is_empty():
				evs.append(camp.emit(EventTypes.DOOR_CHANGED, dd.duplicate(), "all", g))
			if not mdoor.is_empty():
				var md := dd.duplicate()
				md["map_id"] = mid
				evs.append(camp.emit(Campaign.DOOR_TOGGLED, md, "dm" if in_combat else "all", g))
		"remove_zone":
			var zid := str(p.get("zone_id", ""))
			if not cs.data.get("zones", {}).has(zid):
				_err(conn_id, "bad_zone", "Neznámá oblast.", rid)
				return
			evs.append(camp.emit(EventTypes.ZONE_REMOVED, {"zone_id": zid, "name": cs.data["zones"][zid]["name"], "reason": "dm"}, "all", g))
		"light":
			# Osvětlení: {map_id?, ambient} | {map_id?, source_id, on} | {creature_id, kind} | {token_id, kind} (NPC, monstra).
			var lkind := str(p.get("kind", ""))
			if p.has("kind") and lkind != "" and not LightMap.CARRIED.has(lkind):
				_err(conn_id, "bad_light", "Neznámé světlo.", rid)
				return
			if str(p.get("creature_id", "")) != "":
				if not cs.has_creature(cid):
					_err(conn_id, "bad_creature", "Neznámý tvor.", rid)
					return
				evs.append(camp.emit(EventTypes.LIGHT_SET, {"creature_id": cid, "light": LightMap.carried(lkind)}, "all", g))
				var lch := str(cs.creature(cid).get("char_id", ""))
				if camp.state["characters"].has(lch):
					evs.append(camp.emit(Campaign.CHARACTER_LIGHT, {"char_id": lch, "kind": lkind}, "all", g))
			elif str(p.get("token_id", "")) != "":
				var ltok: Dictionary = camp.state.get("explore", {}).get("tokens", {}).get(str(p["token_id"]), {}).duplicate(true)
				if ltok.is_empty():
					_err(conn_id, "bad_token", "Neznámý token.", rid)
					return
				if str(ltok.get("char_id", "")) != "":
					evs.append(camp.emit(Campaign.CHARACTER_LIGHT, {"char_id": str(ltok["char_id"]), "kind": lkind}, "all", g))
				else:
					ltok["light_kind"] = lkind
					evs.append(camp.emit(Exploration.TOKEN_SET, {"token": ltok}, "dm" if bool(ltok.get("hidden", false)) else "all", g))
			else:
				var lmid := str(p.get("map_id", cs.data.get("map_id", "") if in_combat else camp.state.get("explore", {}).get("map_id", "")))
				var lmap: Dictionary = camp.state["maps"].get(lmid, {})
				if lmap.is_empty():
					_err(conn_id, "bad_map", "Neznámá mapa.", rid)
					return
				var nl := LightMap.normalize(lmap.get("light"))
				if LightMap.AMBIENT.has(str(p.get("ambient", ""))):
					nl["ambient"] = str(p["ambient"])
				for ls in nl["sources"]:
					if ls["id"] == str(p.get("source_id", "")):
						ls["on"] = bool(p.get("on", not bool(ls["on"])))
				evs.append(camp.emit(Campaign.LIGHT_CHANGED, {"map_id": lmid, "light": nl}, "dm", g))
				if in_combat and str(cs.data.get("map_id", "")) == lmid:
					evs.append(camp.emit(EventTypes.MAP_LIGHT, {"light": nl}, "dm", g))
		"save_map":
			var mr := check_map(camp, uid, p.get("map", {}))
			if mr.has("error"):
				_err(conn_id, str(mr.get("code", "bad_map")), mr["error"], rid)
				return
			evs.append(camp.emit(Campaign.MAP_SAVED, {"map": mr["map"]}, "dm", g))
		"save_adventure", "set_adventure", "delete_adventure", "delete_map":
			evs = AdventureCommands.handle(self, conn_id, camp, uid, cmd, p, rid, g)
			if evs.is_empty():
				return
		"autoplay", "set_autopilot":
			AutoDriver.handle(self, conn_id, camp, cmd, p, rid, g)
			return
		"pass_time", "set_travel", "travel_go", "travel_camp", "roll_weather", "add_lasting", "remove_lasting":
			evs = TravelCommands.handle_dm(self, conn_id, camp, cmd, p, rid, g)
			if evs.is_empty():
				return
		"save_loot", "delete_loot", "save_shop", "delete_shop":
			evs = TradeCommands.handle_dm(self, conn_id, camp, cmd, p, rid, g)
			if evs.is_empty():
				return
		"save_encounter":
			var en: Dictionary = p.get("encounter", {})
			var eerrs := ContentValidator.check_encounter(en, camp.state["maps"].get(str(en.get("map_id", "")), {}), camp.engine.content)
			if eerrs.size() > 0:
				_err(conn_id, "bad_encounter", "\n".join(eerrs), rid)
				return
			evs.append(camp.emit(Campaign.ENCOUNTER_SAVED, {"encounter": en}, "dm", g))
		"session_start":
			if str(camp.state.get("active_session", "")) != "":
				_err(conn_id, "session_active", "Sezení už probíhá.", rid)
				return
			var sch: Array = []
			for chid2 in p.get("character_ids", []):
				if camp.state["characters"].has(str(chid2)):
					sch.append(str(chid2))
			if sch.is_empty():
				for chid3 in camp.state["characters"]:
					var c5: Dictionary = camp.state["characters"][chid3]
					if bool(c5.get("approved", false)) and str(c5.get("owner_user_id", "")) != "" and not bool(c5.get("dead", false)):
						sch.append(chid3)
			if sch.is_empty():
				# Žádná postava nemá hráče (hra u stolu s předpřipravenými) → všechny schválené.
				for chid5 in camp.state["characters"]:
					var c6: Dictionary = camp.state["characters"][chid5]
					if bool(c6.get("approved", false)) and not bool(c6.get("dead", false)):
						sch.append(chid5)
			var parts: Array = [str(camp.state.get("dm", ""))]
			for chid4 in sch:
				var ow := str(camp.state["characters"][chid4].get("owner_user_id", ""))
				if ow != "" and not parts.has(ow):
					parts.append(ow)
			var date := Time.get_date_string_from_system()
			var sid := "s_" + date.replace("-", "_")
			var nsfx := 2
			while camp.state.get("sessions", {}).has(sid):
				sid = "s_%s_%d" % [date.replace("-", "_"), nsfx]
				nsfx += 1
			evs.append(camp.emit(SessionLog.STARTED, {"session": {"id": sid, "date": date, "goal": str(p.get("goal", "")).left(300),
				"characters": sch, "participants": parts, "seq_start": camp.seq + 1, "number": camp.state.get("sessions", {}).size() + 1}}, "all", g))
		"session_end":
			var asid := str(camp.state.get("active_session", ""))
			if asid == "":
				_err(conn_id, "no_session", "Žádné sezení neprobíhá.", rid)
				return
			# Návrat do bezpečí: DM označí, kdo skončil mimo bezpečí (výchozí: všichni se vrátili s ostatními).
			# Události jdou před koncem sezení, aby se dostaly do jeho shrnutí.
			var safety: Dictionary = p.get("safety", {})
			for chs in camp.state["sessions"][asid].get("characters", []):
				var ch7: Dictionary = camp.state["characters"].get(str(chs), {})
				if ch7.is_empty():
					continue
				var sf: Dictionary = safety.get(str(chs), {"safe": true, "where": ""})
				var was: Dictionary = ch7.get("safety", {"safe": true})
				if bool(sf.get("safe", true)) != bool(was.get("safe", true)) or not bool(sf.get("safe", true)):
					evs.append(camp.emit(WestMarches.SAFETY_SET, {"char_id": ch7["id"], "name": ch7.get("name", ""),
						"safe": bool(sf.get("safe", true)), "where": str(sf.get("where", "")).left(200)}, "all", g))
			var summary := SessionLog.summarize(camp.state["sessions"][asid])
			evs.append(camp.emit(SessionLog.ENDED, {"session_id": asid, "seq_end": camp.seq, "summary": summary}, "all", g))
		"session_recap":
			var rsid := str(p.get("session_id", ""))
			if not camp.state.get("sessions", {}).has(rsid):
				_err(conn_id, "not_found", "Sezení neexistuje.", rid)
				return
			evs.append(camp.emit(SessionLog.RECAP, {"session_id": rsid, "text": str(p.get("text", "")).left(20000)}, "all", g))
		"homebrew_save":
			var kind := str(p.get("kind", ""))
			if not Homebrew.KINDS.has(kind) or not (p.get("obj") is Dictionary):
				_err(conn_id, "bad_input", "Neznámý druh homebrew.", rid)
				return
			var hbs: Dictionary = camp.state.get("homebrew", {}).get(kind, {})
			var o: Dictionary = p["obj"].duplicate(true)
			if str(o.get("id", "")) == "" or not hbs.has(str(o["id"])) and not str(o["id"]).begins_with("hb_"):
				o["id"] = Homebrew.new_id(kind, str(o.get("name", "")), hbs)
			if not hbs.has(str(o["id"])) and hbs.size() >= Homebrew.MAX_PER_KIND:
				_err(conn_id, "too_many", "Nejvýš %d položek jednoho druhu." % Homebrew.MAX_PER_KIND, rid)
				return
			o = Homebrew.normalize(kind, o)
			var herrs := Homebrew.validate(kind, o, camp.engine.content)
			if herrs.size() > 0:
				_err(conn_id, "bad_homebrew", "\n".join(herrs), rid)
				return
			evs.append(camp.emit(Homebrew.SAVED, {"kind": kind, "obj": o}, "dm" if kind == "monsters" else "all", g))
		"homebrew_delete":
			var kind2 := str(p.get("kind", ""))
			var hid := str(p.get("id", ""))
			if not camp.state.get("homebrew", {}).get(kind2, {}).has(hid):
				_err(conn_id, "not_found", "Položka neexistuje.", rid)
				return
			var used := Homebrew.usage(camp.state, kind2, hid)
			if camp.combat.is_active() and kind2 == "monsters":
				for cr in camp.combat.data.get("creatures", {}).values():
					if str(cr.get("monster_id", "")) == hid:
						used.append("probíhající souboj")
						break
			if used.size() > 0:
				_err(conn_id, "in_use", "Položku používá: %s. Nejdřív ji tam odeber." % ", ".join(used.slice(0, 5)), rid)
				return
			evs.append(camp.emit(Homebrew.DELETED, {"kind": kind2, "id": hid,
				"name": str(camp.state["homebrew"][kind2][hid].get("name", ""))}, "dm" if kind2 == "monsters" else "all", g))
		"delete_encounter":
			if not camp.state["encounters"].has(str(p.get("encounter_id", ""))):
				_err(conn_id, "not_found", "Encounter neexistuje.", rid)
				return
			evs.append(camp.emit(Campaign.ENCOUNTER_DELETED, {"encounter_id": str(p["encounter_id"])}, "dm", g))
		"request_roll":
			var rch: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
			var rkind := str(p.get("kind", "skill"))
			var rkey := str(p.get("key", ""))
			if rch.is_empty() or not ["skill", "save", "ability"].has(rkind) or (rkind == "skill" and not Ability.SKILLS.has(rkey)) \
					or (rkind != "skill" and not Ability.ABILITIES.has(rkey)):
				_err(conn_id, "bad_request", "Vyber postavu a dovednost / záchranu.", rid)
				return
			var owner := str(rch.get("owner_user_id", ""))
			var req := {"id": "rr_%d" % (camp.seq + 1), "char_id": rch["id"], "char_name": rch.get("name", ""),
				"user_id": owner, "kind": rkind, "key": rkey, "dc": clampi(int(p.get("dc", 10)), 1, 40),
				"label": str(p.get("label", "")).left(80), "adv": str(p.get("adv", "none"))}
			evs.append(camp.emit(Campaign.ROLL_REQUESTED, {"req": req}, ("dm+player:" + owner) if owner != "" else "dm", g))
			if owner == "":
				# Volná postava (ovládá DM) – hodí se hned digitálně.
				_commit(camp, evs)
				evs = [roll_request_result(camp, req, -1, g)]
		"explore_start":
			var emid := str(p.get("map_id", ""))
			if not camp.state["maps"].has(emid):
				_err(conn_id, "bad_map", "Neznámá mapa.", rid)
				return
			var toks := Exploration.start_tokens(camp.state, emid, p.get("character_ids", []), camp.engine.content)
			evs.append(camp.emit(Exploration.STARTED, {"map_id": emid, "map_name": camp.state["maps"][emid].get("name", ""),
				"tokens": toks}, "all", g))
		"explore_end":
			if not Exploration.is_active(camp.state):
				_err(conn_id, "no_explore", "Neprobíhá průzkum.", rid)
				return
			evs.append(camp.emit(Exploration.ENDED, {}, "all", g))
		"explore_token":
			if not Exploration.is_active(camp.state):
				_err(conn_id, "no_explore", "Neprobíhá průzkum.", rid)
				return
			var etoks: Dictionary = camp.state["explore"]["tokens"]
			var tid := str(p.get("token_id", ""))
			var tok: Dictionary
			if tid != "" and etoks.has(tid):
				tok = etoks[tid].duplicate(true)
				for k in ["name", "token_color", "side"]:
					if p.has(k):
						tok[k] = str(p[k]).left(40)
				if p.has("portrait") and (str(p["portrait"]) == "" or CharacterBuilder.valid_portrait(p["portrait"])):
					tok["portrait"] = str(p["portrait"])
				if p.has("hidden"):
					tok["hidden"] = bool(p["hidden"])
				if p.has("cell"):
					tok["pos"] = [int(p["cell"][0]), int(p["cell"][1])]
			else:
				var ec: Array = p.get("cell", [0, 0])
				tok = Exploration.npc_token("npc_%d" % (camp.seq + 1), str(p.get("name", "NPC")), str(p.get("token_color", "")),
					Vector2i(int(ec[0]), int(ec[1])), bool(p.get("hidden", false)), str(p.get("side", "neutral")))
				if CharacterBuilder.valid_portrait(p.get("portrait", "")):
					tok["portrait"] = str(p["portrait"])
			evs.append(camp.emit(Exploration.TOKEN_SET, {"token": tok}, "dm" if bool(tok.get("hidden", false)) else "all", g))
		"explore_remove":
			if not camp.state.get("explore", {}).get("tokens", {}).has(str(p.get("token_id", ""))):
				_err(conn_id, "bad_token", "Neznámý token.", rid)
				return
			evs.append(camp.emit(Exploration.TOKEN_REMOVED, {"token_id": str(p["token_id"])}, "all", g))
		"send_handout":
			var htext := str(p.get("text", "")).strip_edges().left(4000)
			var himg := {}
			if str(p.get("asset_id", "")) != "":
				himg = core.map_background(uid, camp.id, str(p["asset_id"]))
				if himg.is_empty():
					_err(conn_id, "no_asset", "Obrázek handoutu na serveru není – nahraj ho znovu.", rid)
					return
			if htext == "" and himg.is_empty():
				_err(conn_id, "empty", "Handout je prázdný.", rid)
				return
			var hto := str(p.get("to", ""))
			if hto != "" and not camp.is_member(hto):
				_err(conn_id, "bad_user", "Neznámý hráč.", rid)
				return
			var ho := {"id": "ho_%d" % (camp.seq + 1), "title": str(p.get("title", "")).strip_edges().left(80), "text": htext,
				"to": hto, "kind": "read_aloud" if str(p.get("kind", "")) == "read_aloud" else "handout",
				"ts": int(Time.get_unix_time_from_system())}
			if not himg.is_empty():
				ho["image"] = himg
			evs.append(camp.emit(Exploration.HANDOUT_SENT, {"handout": ho}, "all" if hto == "" else "dm+player:" + hto, g))
		"save_wiki":
			var wo := clean_wiki(p.get("obj", {}))
			if wo.is_empty():
				_err(conn_id, "bad_wiki", "Záznam musí mít id a název.", rid)
				return
			evs.append(camp.emit(Campaign.WIKI_SAVED, {"obj": wo}, "all" if bool(wo.get("players_know", false)) else "dm", g))
		"delete_wiki":
			if not camp.state["wiki"].has(str(p.get("wiki_id", ""))):
				_err(conn_id, "not_found", "Záznam neexistuje.", rid)
				return
			var known := bool(camp.state["wiki"][str(p["wiki_id"])].get("players_know", false))
			evs.append(camp.emit(Campaign.WIKI_DELETED, {"wiki_id": str(p["wiki_id"])}, "all" if known else "dm", g))
		"edit_roll":
			var res4 := edit_roll(camp, str(p.get("roll_id", "")), p.get("results", []))
			if not res4["ok"]:
				_err(conn_id, "cannot_edit", res4["reason"], rid)
				return
			evs = res4["events"]
		_:
			_err(conn_id, "unknown", "Neznámý příkaz DM: %s" % cmd, rid)
			return
	_commit(camp, evs)
	_ok(conn_id, rid)


func check_map(camp: Campaign, uid: String, raw: Dictionary) -> Dictionary:
	# Mapa od DM: doplněná a ověřená, podklad jen z dostupných obrázků. → {map} nebo {error}
	var mp: Dictionary = MapData.normalize(raw)
	var errs := ContentValidator.validate_map(mp)
	if errs.size() > 0:
		return {"error": "\n".join(errs)}
	if mp.get("background") is Dictionary:
		mp["background"] = core.map_background(uid, camp.id, str(mp["background"].get("asset_id", "")))
		if mp["background"].is_empty():
			return {"error": "Obrázek mapy není k dispozici, nahraj ho znovu.", "code": "no_asset"}
	return {"map": mp}


static func clean_wiki(raw: Dictionary) -> Dictionary:
	# Záznam wiki v bezpečném tvaru; {} = chybí id nebo název.
	var wo: Dictionary = raw.duplicate(true)
	if str(wo.get("id", "")) == "" or str(wo.get("title", "")).strip_edges() == "":
		return {}
	if not Campaign.WIKI_KINDS.has(str(wo.get("kind", "note"))):
		wo["kind"] = "note"
	var wl: Array = []
	for l in wo.get("links", []) if wo.get("links") is Array else []:
		if str(l) != str(wo["id"]) and not wl.has(str(l)):
			wl.append(str(l))
	wo["links"] = wl
	wo["tags"] = (wo.get("tags", []) as Array if wo.get("tags") is Array else []).map(func(x): return str(x).strip_edges().left(40)).filter(func(x): return x != "")
	wo["title"] = str(wo["title"]).strip_edges().left(200)
	wo["body"] = str(wo.get("body", "")).left(20000)
	wo["dm_note"] = str(wo.get("dm_note", "")).left(20000)
	return wo


# --- Start a konec souboje ------------------------------------------------------------------------

func start_combat(camp: Campaign, p: Dictionary) -> Dictionary:
	if camp.combat.is_active():
		return {"ok": false, "reason": "Souboj už probíhá."}
	AutoDriver.reset(camp)
	var db: ContentDB = camp.engine.content
	var enc: Dictionary = camp.state["encounters"].get(str(p.get("encounter_id", "")), {})
	var map_id := str(enc.get("map_id", p.get("map_id", "")))
	var m: Dictionary = camp.state["maps"].get(map_id, {})
	if m.is_empty():
		return {"ok": false, "reason": "Encounter nebo mapa neexistuje."}
	var grid := TacticalGrid.data_from_map(m)
	var tg := TacticalGrid.from_data(grid)
	var creatures := {}
	var taken := {}
	# Monstra
	var n := 0
	var monsters: Array = enc.get("monsters", []).duplicate(true)
	monsters.append_array(p.get("monsters", []))
	for mon in monsters:
		n += 1
		var mcid := "m%d" % n
		var cr := db.monster_to_creature(str(mon.get("monster_id", "")), mcid, str(mon.get("name", "")), not bool(p.get("roll_hp", false)), camp.dice)
		if cr.is_empty():
			continue
		cr["pos"] = mon.get("cell", [0, 0]).duplicate()
		cr["hidden"] = bool(mon.get("hidden", false)) and not bool(p.get("reveal_hidden", true))
		for cell in Creature.footprint(cr):
			taken[cell] = true
		creatures[mcid] = cr
	# Postavy: vybrané, jinak všechny schválené s vlastníkem.
	var char_ids: Array = p.get("character_ids", [])
	if char_ids.is_empty():
		for chid in camp.state["characters"]:
			var ch: Dictionary = camp.state["characters"][chid]
			if bool(ch.get("approved", false)) and str(ch.get("owner_user_id", "")) != "" and not bool(ch.get("dead", false)):
				char_ids.append(chid)
	if char_ids.is_empty():
		return {"ok": false, "reason": "Žádná postava – hráči si musí vybrat postavy (nebo je vyber ručně)."}
	var cells: Array = enc.get("party_cells", []).duplicate()
	for sp in m.get("spawns", []):
		cells.append(sp.get("cell", [0, 0]))
	for chid in char_ids:
		var ch2: Dictionary = camp.state["characters"].get(str(chid), {})
		if ch2.is_empty():
			continue
		var pcid := "pc_" + str(chid)
		var cr2 := CharacterBuilder.to_creature(ch2, db, pcid)
		cr2["token_color"] = str(ch2.get("token_color", ""))
		var pos := Vector2i(-1, -1)
		var ex: Dictionary = camp.state.get("explore", {})
		if str(ex.get("map_id", "")) == map_id and ex.get("tokens", {}).has(pcid):
			var ep: Array = ex["tokens"][pcid].get("pos", [0, 0])
			var epv := Vector2i(int(ep[0]), int(ep[1]))
			if not taken.has(epv) and tg.in_bounds(epv) and not tg.is_wall(epv):
				pos = epv
		if pos.x < 0:
			pos = _free_cell(tg, cells, taken)
		cr2["pos"] = [pos.x, pos.y]
		taken[pos] = true
		creatures[pcid] = cr2
	# Společníci vedle svých postav (nebo tam, kde stáli v průzkumu)
	for chid5 in char_ids:
		var owner: Dictionary = camp.state["characters"].get(str(chid5), {})
		for k in Companions.list(owner):
			var co := Companions.make(owner, k, db) if Companions.present(k) else {}
			if co.is_empty():
				continue
			var ex2: Dictionary = camp.state.get("explore", {})
			var from: Array = creatures["pc_" + str(chid5)]["pos"]
			if str(ex2.get("map_id", "")) == map_id and ex2.get("tokens", {}).has(co["id"]):
				from = ex2["tokens"][co["id"]].get("pos", from)
			co["pos"] = _free_area(tg, from, taken, co)
			for cell2 in Creature.footprint(co):
				taken[cell2] = true
			creatures[co["id"]] = co
	Lasting.settle_combat(creatures)
	var physical := {}
	var oa := {}
	for uid in camp.state.get("members", {}):
		var pr := camp.prefs_of(uid)
		physical[uid] = bool(pr.get("physical", false))
		oa[uid] = str(pr.get("oa_pref", "ask"))
	var settings: Dictionary = camp.state.get("settings", {}).duplicate()
	# Setkání na cestě: silný vítr, který fouká na mapě světa, fouká i tady
	settings["strong_wind"] = map_id.begins_with("map_t") and int(TravelCommands.travel_of(camp.state)["weather"].get("wind", 0)) >= 2
	var g := camp.next_group()
	var setup := {"combat_id": "combat_%d" % (camp.seq + 1), "creatures": creatures, "grid": grid, "map_id": map_id,
		"encounter_id": enc.get("id", ""), "settings": settings, "physical": physical, "oa_pref": oa,
		"surprised": p.get("surprised", []), "_group": g}
	var r := camp.engine.start_combat(camp.combat, setup, camp.dice)
	var evs := camp.record(r["events"])
	_set_pending(camp, r["pending"])
	return {"ok": true, "events": evs}


func _free_cell(tg: TacticalGrid, preferred: Array, taken: Dictionary) -> Vector2i:
	for c in preferred:
		var v := TacticalGrid.v2i(c)
		if tg.in_bounds(v) and not tg.is_blocked(v) and not taken.has(v):
			return v
	# Nejbližší volné pole k prvnímu preferovanému (nebo k [1,1]).
	var origin := TacticalGrid.v2i(preferred[0]) if preferred.size() > 0 else Vector2i(1, 1)
	var best := origin
	var bd := 99999
	for y in tg.h:
		for x in tg.w:
			var v2 := Vector2i(x, y)
			if tg.is_blocked(v2) or taken.has(v2):
				continue
			var d := TacticalGrid.dist_cells(origin, v2)
			if d < bd:
				bd = d
				best = v2
	return best


func _free_area(tg: TacticalGrid, from: Array, taken: Dictionary, c: Dictionary) -> Array:
	# Nejbližší místo k danému poli, kam se tvor vejde celý (velký oř potřebuje 2×2).
	var o := TacticalGrid.v2i(from)
	var probe := c.duplicate()
	for r in range(0, 9):
		for y in range(o.y - r, o.y + r + 1):
			for x in range(o.x - r, o.x + r + 1):
				if maxi(absi(x - o.x), absi(y - o.y)) != r or not tg.in_bounds(Vector2i(x, y)) or not tg.has_los(o, Vector2i(x, y)):
					continue
				probe["pos"] = [x, y]
				if Creature.footprint(probe).all(func(f): return tg.in_bounds(f) and not tg.is_blocked(f) and not taken.has(f)):
					return [x, y]
	var v := _free_cell(tg, [from], taken)
	return [v.x, v.y]


func add_combatant(camp: Campaign, p: Dictionary, g: String) -> Dictionary:
	var cs := camp.combat
	var db: ContentDB = camp.engine.content
	var cr := {}
	if p.has("companion_of"):
		var owner: Dictionary = camp.state["characters"].get(str(p["companion_of"]), {})
		var entry := Companions.find(owner, str(p.get("companion_id", "")))
		if not entry.is_empty() and not cs.has_creature(Companions.creature_id(str(owner["id"]), str(entry["id"]))):
			cr = Companions.make(owner, entry, db)
	elif p.has("monster_id"):
		var k := 1
		while cs.has_creature("m%d" % k):
			k += 1
		cr = db.monster_to_creature(str(p["monster_id"]), "m%d" % k, str(p.get("name", "")), true, camp.dice)
	elif p.has("char_id"):
		var ch: Dictionary = camp.state["characters"].get(str(p["char_id"]), {})
		if not ch.is_empty() and not cs.has_creature("pc_" + str(ch["id"])):
			cr = CharacterBuilder.to_creature(ch, db, "pc_" + str(ch["id"]))
			cr["token_color"] = str(ch.get("token_color", ""))
	if cr.is_empty():
		return {"ok": false, "reason": "Neznámé monstrum nebo postava."}
	var cell := TacticalGrid.v2i(p.get("cell", [1, 1]))
	var taken := {}
	for c in cs.creatures():
		for f in Creature.footprint(c):
			taken[f] = true
	cr["pos"] = _free_area(cs.grid(), [cell.x, cell.y], taken, cr)
	cr["hidden"] = bool(p.get("hidden", false))
	if ["party", "neutral"].has(str(p.get("side", ""))):
		cr["side"] = str(p["side"])
	if camp.is_member(str(p.get("controller", ""))):
		cr["controller"] = str(p["controller"])
	var roll := camp.dice.roll_die(20)
	var total := roll + int(cr.get("initiative_bonus", 0))
	var order: Array = cs.data.get("order", []).duplicate()
	var idx := order.size()
	for i in order.size():
		if int(cs.data.get("initiative", {}).get(order[i], {}).get("total", 0)) < total:
			idx = i
			break
	order.insert(idx, cr["id"])
	var evs: Array = []
	evs.append(camp.emit(EventTypes.COMBATANT_ADDED, {"creature": cr, "order": order}, "all", g))
	evs.append(camp.emit(EventTypes.ROLL, {"roll_id": g + ":init", "roller_id": cr["id"], "kind": "initiative", "dice": "1d20",
		"results": [roll], "kept": [roll], "modifier": int(cr.get("initiative_bonus", 0)), "total": total, "adv": "none",
		"physical": false, "hidden": cr.get("kind", "") != "pc" and str(cr.get("controller", "dm")) == "dm"}, "all", g))
	evs.append(camp.emit(EventTypes.INITIATIVE_SET, {"creature_id": cr["id"], "total": total,
		"dex": int(cr.get("abilities", {}).get("dex", 10)), "tiebreak": 0}, "all", g))
	return {"ok": true, "events": evs}


func end_combat(camp: Campaign, g: String) -> Array:
	var cs := camp.combat
	var synced := {}
	var xp := 0
	var defeated: Array = []
	var mids: Array = []
	for c in cs.creatures():
		var chid := str(c.get("char_id", ""))
		if c.get("kind", "") == "pc" and chid != "" and camp.state["characters"].has(chid):
			synced[chid] = CharacterBuilder.sync_from_creature(camp.state["characters"][chid], c)
			Lasting.after_combat(synced[chid], c, cs.data["creatures"], TravelCommands.clock_of(camp.state), camp.engine.content)
		elif c.get("side", "") == "enemy" and (Creature.is_dead(c) or int(c.get("hp", 1)) <= 0):
			var m := (camp.engine.content as ContentDB).monster(str(c.get("monster_id", "")))
			xp += int(m.get("xp", 0))
			defeated.append(c.get("name", ""))
			mids.append(str(c.get("monster_id", "")))
	for chid in camp.state["characters"]:
		var owner: Dictionary = synced.get(chid, camp.state["characters"][chid])
		if not Companions.list(owner).is_empty():
			var after := Companions.after_combat(owner, cs.creatures())
			if after != owner:
				synced[chid] = after
	# Kdo v souboji nebyl, ale žil z cizího soustředění, které v něm padlo, o účinek přijde taky.
	for chid in camp.state["characters"]:
		var away: Dictionary = camp.state["characters"][chid]
		var gone: Array = Lasting.list(away).filter(func(x): return x["conc"] != "" and cs.has_creature(x["conc"]) and str(cs.creature(x["conc"]).get("concentration", {}).get("spell_id", "")) != str(x["spell_id"]))
		if not synced.has(chid) and not gone.is_empty():
			var c3 := away.duplicate(true)
			Lasting.set_list(c3, Lasting.list(c3).filter(func(x): return not gone.has(x)))
			synced[chid] = c3
	var evs: Array = []
	evs.append(camp.emit(EventTypes.COMBAT_ENDED, {"xp_total": xp, "defeated": defeated, "monster_ids": mids, "rounds": cs.data.get("round", 0),
		"participants": synced.keys()}, "all", g))
	evs.append(camp.emit(Campaign.CHARACTERS_SYNCED, {"characters": synced}, "all", g))
	evs.append_array(TravelCommands.expire(camp, TravelCommands.clock_of(camp.state), g))
	# Průzkum na téže mapě pokračuje: postavy zůstanou tam, kde souboj skončil.
	var ex: Dictionary = camp.state.get("explore", {})
	if str(ex.get("map_id", "")) != "" and str(ex.get("map_id", "")) == str(cs.data.get("map_id", "")):
		var posd := {}
		for c2 in cs.creatures():
			var tid := str(c2.get("id", ""))
			if ex.get("tokens", {}).has(tid):
				posd[tid] = c2.get("pos", [0, 0]).duplicate()
		if posd.size() > 0:
			evs.append(camp.emit(Exploration.POSITIONS, {"positions": posd}, "all", g))
	_set_pending(camp, null)
	return evs


# --- Odpočinek, mlha, úprava hodu ---------------------------------------------------------------

func rest_result(camp: Campaign, long_rest: bool, ids: Array) -> Dictionary:
	var out := {}
	var db: ContentDB = camp.engine.content
	var all_ids: Array = ids if ids.size() > 0 else camp.state["characters"].keys()
	for chid in all_ids:
		var ch: Dictionary = camp.state["characters"].get(str(chid), {})
		if ch.is_empty() or bool(ch.get("dead", false)):
			continue
		var c: Dictionary = ch.duplicate(true)
		if long_rest:
			CampMagic.after_long_rest(c)
			c.erase("rest_short")
		var d := CharacterBuilder.derive(c, db)
		var hpmax := int(d["hp_max"])
		var hp: Dictionary = c.get("hp", {"max": hpmax, "current": hpmax, "temp": 0})
		var hd: Dictionary = c.get("hit_dice", {"die": "d8", "total": 1, "spent": 0})
		var res: Dictionary = c.get("resources", {})
		for r0 in d["resources"]:
			if not res.has(r0):
				res[r0] = d["resources"][r0].duplicate()
		var rinfo: Dictionary = d.get("resource_info", {})
		if long_rest:
			if not Lasting.blocks_healing(c):
				hp["current"] = hpmax
			hp["temp"] = 0
			hd["spent"] = 0   # pravidla 2024: dlouhý odpočinek vrací všechny kostky životů
			for r in res:
				if res[r] is Dictionary:
					res[r]["current"] = int(res[r].get("max", 0))
			c["slots"] = _refilled(d["slots"])
			c["free_casts"] = _refilled(d["free_casts"])
			var conds: Array = []
			for x in c.get("conditions", []):
				var cx: Dictionary = x if x is Dictionary else {"id": str(x)}
				if cx.get("id", "") == "exhaustion":
					if int(cx.get("level", 1)) > 1:
						cx["level"] = int(cx.get("level", 1)) - 1
						conds.append(cx)
				elif not ["unconscious", "prone"].has(cx.get("id", "")):
					conds.append(cx)
			c["conditions"] = conds
			c["death_saves"] = {"s": 0, "f": 0}
			Companions.after_long_rest(c)
			if not CharacterBuilder.rest_changes(c, db).is_empty():
				c["rest_open"] = true      # hráč si může změnit přípravu
		else:
			# Krátký: utratí kostky životů, dokud chybí HP (výchozí chování, DM může HP upravit).
			var die := int(str(hd.get("die", "d8")).substr(1))
			var con := Ability.mod(int(d["abilities"].get("con", 10)))
			while not Lasting.blocks_healing(c) and int(hp.get("current", 0)) < hpmax and int(hd.get("spent", 0)) < int(hd.get("total", 1)):
				var roll := camp.dice.roll_die(die)
				hp["current"] = mini(hpmax, int(hp["current"]) + maxi(1, roll + con))
				hd["spent"] = int(hd.get("spent", 0)) + 1
			for r in res:
				if str(rinfo.get(r, {}).get("recharge", "")) == "short" and res[r] is Dictionary:
					res[r]["current"] = int(res[r].get("max", 0))
				elif SHORT_REST_RESOURCES.has(r) and res[r] is Dictionary:
					var amt := int(SHORT_REST_RESOURCES[r])
					var mx := int(res[r].get("max", 0))
					res[r]["current"] = mx if amt < 0 else mini(mx, int(res[r].get("current", 0)) + amt)
			_short_rest_magic(c, d, res, camp.engine.content)
			if (d["features"] as Array).has("memorize_spell") and not bool(c.get("rest_open", false)):
				c["rest_open"] = true
				c["rest_short"] = true
		hp["max"] = hpmax
		c["hp"] = hp
		c["hit_dice"] = hd
		c["resources"] = res
		out[chid] = c
	return out


static func _refilled(src: Dictionary) -> Dictionary:
	var out := {}
	for k in src:
		out[k] = {"max": int(src[k].get("max", 0)), "current": int(src[k].get("max", 0))}
	return out


static func _regain_slots(slots: Dictionary, budget: int) -> int:
	# Vrátí sloty v součtu kruhů nejvýš budget (od nejvyššího kruhu, nejvýš 5.); vrací, kolik kruhů obnovil.
	var used := 0
	var keys: Array = slots.keys()
	keys.sort_custom(func(a, b): return int(a) > int(b))
	for k in keys:
		while int(k) <= budget - used and int(slots[k].get("current", 0)) < int(slots[k].get("max", 0)):
			slots[k]["current"] = int(slots[k].get("current", 0)) + 1
			used += int(k)
	return used


static func _short_rest_magic(c: Dictionary, d: Dictionary, res: Dictionary, db: ContentDB) -> void:
	# Krátký odpočinek a kouzelníci: Pact Magic (všechny sloty), Arcane Recovery a Sorcerous Restoration (jednou za
	# dlouhý odpočinek, použijí se samy, když je co obnovit), Font of Inspiration.
	var lvl := int(d["level"])
	var feats: Array = d["features"]
	var slots: Dictionary = d["slots"].duplicate(true)
	var sc = db.klass(str(c.get("class", ""))).get("spellcasting")
	if sc is Dictionary and bool(sc.get("pact_magic", false)):
		slots = _refilled(slots)
	if feats.has("arcane_recovery") and int(res.get("arcane_recovery", {}).get("current", 0)) > 0:
		if _regain_slots(slots, int(ceil(lvl / 2.0))) > 0:
			res["arcane_recovery"]["current"] = 0
	if feats.has("natural_recovery") and int(res.get("natural_recovery_slots", {}).get("current", 0)) > 0:
		if _regain_slots(slots, int(ceil(lvl / 2.0))) > 0:
			res["natural_recovery_slots"]["current"] = 0
	if feats.has("tireless"):
		# Tireless (Ranger 10): krátký odpočinek sníží vyčerpání o jeden stupeň.
		var rest: Array = []
		for x in c.get("conditions", []):
			if x is Dictionary and str(x.get("id", "")) == "exhaustion":
				if int(x.get("level", 1)) <= 1:
					continue
				x["level"] = int(x["level"]) - 1
			rest.append(x)
		c["conditions"] = rest
	c["slots"] = slots
	if feats.has("font_of_inspiration") and res.has("bardic_inspiration"):
		res["bardic_inspiration"]["current"] = int(res["bardic_inspiration"].get("max", 0))
	if feats.has("sorcerous_restoration") and int(res.get("sorcerous_restoration", {}).get("current", 0)) > 0:
		var sp: Dictionary = res.get("sorcery_points", {})
		if int(sp.get("current", 0)) < int(sp.get("max", 0)):
			sp["current"] = mini(int(sp["max"]), int(sp["current"]) + int(lvl / 2))
			res["sorcerous_restoration"]["current"] = 0


func fog_change(camp: Campaign, p: Dictionary, reveal: bool) -> Dictionary:
	var mid := str(p.get("map_id", camp.combat.data.get("map_id", "")))
	var m: Dictionary = camp.state["maps"].get(mid, {})
	if m.is_empty():
		return {"ok": false, "reason": "Neznámá mapa."}
	var fog := camp.fog_for(mid)
	var rev := {}
	for c in fog.get("revealed", []):
		rev[Vector2i(int(c[0]), int(c[1]))] = true
	var cells: Array = []
	if bool(p.get("all", false)):
		for y in MapData.rows(m):
			for x in MapData.cols(m):
				cells.append([x, y])
	elif p.has("area_id"):
		for a in m.get("areas", []):
			if a.get("id", "") == str(p["area_id"]):
				cells = a.get("cells", [])
	else:
		cells = p.get("cells", [])
	for c in cells:
		var v := Vector2i(int(c[0]), int(c[1]))
		if reveal:
			rev[v] = true
		else:
			rev.erase(v)
	var out: Array = []
	for v2 in rev:
		out.append([v2.x, v2.y])
	out.sort()
	var enabled := bool(p.get("enabled", fog.get("enabled", true)))
	return {"ok": true, "data": {"map_id": mid, "enabled": enabled, "revealed": out}}


func edit_roll(camp: Campaign, roll_id: String, new_results: Array) -> Dictionary:
	# Úprava výsledku hodu: vrátí celou skupinu (akci) a přehraje ji znovu se stejnými hody,
	# jen upravený hod má nové hodnoty. Odpovědi na výzvy se použijí stejné.
	var evs: Array = camp.combat_events
	var group := ""
	for e in evs:
		if e.get("type", "") == EventTypes.ROLL and str(e.get("data", {}).get("roll_id", "")) == roll_id:
			group = str(e.get("group", ""))
	if group == "":
		return {"ok": false, "reason": "Hod nenalezen (lze upravit jen hody v aktuálním souboji)."}
	if Replay.last_undoable_group(evs) != group:
		return {"ok": false, "reason": "Upravit lze jen hod z poslední akce."}
	var action: Dictionary = {}
	var actor := ""
	for e2 in JsonUtil.load_lines(camp.dir.path_join("events.jsonl")) if camp.persist else []:
		if str(e2.get("group", "")) == group and e2.get("type", "") == Campaign.ACTION_REQUESTED:
			action = e2["data"]["action"]
			actor = str(e2["data"]["actor_id"])
	if action.is_empty():
		return {"ok": false, "reason": "Tuto akci nelze přehrát znovu."}
	var forced: Array = []
	var answers: Array = []
	# Záznam všech kostek akce (i těch mimo hody: Deflect Attacks, přehozy…); po restartu serveru zbývají jen hody z událostí.
	var rec: Dictionary = camp.engine.rolled
	var full: Array = rec["values"].duplicate() if str(rec["group"]) == group and rec["at"].has(roll_id) else []
	for e3 in evs:
		if str(e3.get("group", "")) != group:
			continue
		if e3.get("type", "") == EventTypes.ROLL:
			var res: Array = e3["data"].get("results", [])
			if str(e3["data"].get("roll_id", "")) == roll_id:
				if new_results.size() != res.size():
					return {"ok": false, "reason": "Počet kostek nesouhlasí (%d)." % res.size()}
				res = new_results
				for i in new_results.size() if not full.is_empty() else 0:
					full[int(rec["at"][roll_id]) + i] = new_results[i]
			forced.append_array(res)
		elif e3.get("type", "") == EventTypes.REACTION_ANSWERED and str(e3["data"].get("kind", "")) != "physical_roll":
			answers.append({"choice": e3["data"].get("choice", "no"), "option": e3["data"].get("option", "")})
	var out: Array = []
	var g := camp.next_group()
	out.append(camp.emit(EventTypes.UNDO, {"group": group, "reason": "edit_roll"}, "all", g))
	var d := Dice.new(1)
	d.force(forced if full.is_empty() else full)
	var a2: Dictionary = action.duplicate(true)
	a2["_group"] = g
	out.append(camp.emit(Campaign.ACTION_REQUESTED, {"actor_id": actor, "action": action, "user_id": "dm", "edited": true}, "dm", g))
	var saved_phys: Dictionary = camp.combat.data.get("physical", {}).duplicate()
	camp.combat.data["physical"] = {}
	var r := camp.engine.resolve(camp.combat, actor, a2, d)
	var collected: Array = r["events"]
	var guard := 0
	while r["pending"] != null and guard < 20:
		guard += 1
		var ans: Dictionary = answers.pop_front() if answers.size() > 0 else {"choice": "no"}
		r = camp.engine.resume(camp.combat, r["pending"], ans, d)
		collected.append_array(r["events"])
	camp.combat.data["physical"] = saved_phys
	out.append_array(camp.record(collected))
	camp.dice = Dice.new(int(Time.get_ticks_usec()))
	return {"ok": true, "events": out}
