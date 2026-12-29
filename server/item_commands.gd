# item_commands.gd – práce s inventářem mimo souboj (char.item): nasadit, sundat, naladit, použít lektvar, opsat svitek do knihy,
# předat jiné postavě, zahodit. V souboji se lektvary a svitky používají jako akce (viz rules/items.gd).
class_name ItemCommands
extends RefCounted


static func handle(r, conn_id: int, camp: Campaign, uid: String, is_dm: bool, p: Dictionary, rid: String) -> void:
	var ch: Dictionary = camp.state["characters"].get(str(p.get("char_id", "")), {})
	if ch.is_empty() or (str(ch.get("owner_user_id", "")) != uid and not is_dm):
		r._err(conn_id, "not_owner", "To není tvoje postava.", rid)
		return
	if camp.combat.is_active() and camp.combat.has_creature("pc_" + str(ch["id"])):
		r._err(conn_id, "in_combat", "V souboji se výbava nemění – lektvary a svitky najdeš v akcích.", rid)
		return
	var db: ContentDB = camp.engine.content
	var item := str(p.get("item", ""))
	var op := str(p.get("op", ""))
	var have := 0
	for it in ch.get("inventory", []):
		if str(it.get("item", "")) == item:
			have += int(it.get("qty", 1))
	if have <= 0:
		r._err(conn_id, "no_item", "Tenhle předmět postava nemá.", rid)
		return
	var g := camp.next_group()
	var res := {}
	match op:
		"equip", "unequip", "attune", "unattune":
			res = Items.change(ch, db, item, op)
		"use":
			res = use(ch, db, item, camp.dice)
		"learn":
			res = learn(ch, db, item)
		"drop":
			res = _taken(ch, item, clampi(int(p.get("qty", 1)), 1, have))
			res["text"] = "odkládá: %s" % db.item_name(item)
		"give":
			var to: Dictionary = camp.state["characters"].get(str(p.get("to_char_id", "")), {})
			if to.is_empty() or to["id"] == ch["id"] or bool(to.get("dead", false)):
				r._err(conn_id, "bad_target", "Vyber postavu, které to předáš.", rid)
				return
			if camp.combat.is_active() and camp.combat.has_creature("pc_" + str(to["id"])):
				r._err(conn_id, "in_combat", "%s je zrovna v souboji." % str(to.get("name", "")), rid)
				return
			var n := clampi(int(p.get("qty", 1)), 1, have)
			res = _taken(ch, item, n)
			var t2 := to.duplicate(true)
			t2["inventory"] = Items.add(to.get("inventory", []), item, n)
			r._commit(camp, [save(camp, db, res["character"], "", g), save(camp, db, t2, "dostává od %s: %s%s" % [str(ch.get("name", "")), db.item_name(item),
				" ×%d" % n if n > 1 else ""], g)])
			r._ok(conn_id, rid)
			return
		_:
			r._err(conn_id, "bad_op", "Neznámá změna inventáře.", rid)
			return
	if not bool(res.get("ok", false)):
		r._err(conn_id, "cannot", str(res.get("reason", "Tohle nejde.")), rid)
		return
	r._commit(camp, [save(camp, db, res["character"], str(res["text"]), g)])
	r._ok(conn_id, rid)


static func save(camp: Campaign, db: ContentDB, ch: Dictionary, text: String, g: String, gain: Dictionary = {}) -> Dictionary:
	# Uloží postavu; maximum HP se může změnit (Amulet of Health). text = řádek do logu, gain = {item, qty, cp} pro souhrn sezení.
	var mx := int(CharacterBuilder.derive(ch, db)["hp_max"])
	if ch.get("hp") is Dictionary and int(ch["hp"].get("max", mx)) != mx:
		var diff := mx - int(ch["hp"].get("max", mx))
		ch["hp"]["max"] = mx
		ch["hp"]["current"] = clampi(int(ch["hp"].get("current", mx)) + maxi(0, diff), 0, mx)
	var d := {"character": ch, "log": text}
	if not gain.is_empty():
		d["gain"] = gain
	return camp.emit(Campaign.CHARACTER_SAVED, d, "all", g)


static func _taken(ch: Dictionary, item: String, n: int) -> Dictionary:
	var out := ch.duplicate(true)
	out["inventory"] = Items.remove(ch.get("inventory", []), item, n)
	return {"ok": true, "character": out, "text": ""}


static func use(ch: Dictionary, db: ContentDB, item: String, dice: Dice) -> Dictionary:
	# Mimo souboj: léčení a dočasné HP se spočítají, ostatní účinky (Speed, Heroism…) platí do dalšího souboje jen slovně.
	if item.begins_with("scroll:"):
		return {"ok": false, "reason": "Svitek mimo souboj sešli po domluvě s DM a pak ho odlož."}
	var sp := db.spell("item:" + item)
	if sp.is_empty():
		return {"ok": false, "reason": "%s se nepoužívá." % db.item_name(item)}
	var hp: Dictionary = ch.get("hp", {})
	var heal: bool = sp.get("effects", []).any(func(e): return str(e.get("type", "")) == "heal")
	if heal and int(hp.get("current", 0)) >= int(hp.get("max", 1)):
		return {"ok": false, "reason": "Máš plné HP."}
	if str(sp.get("target", {}).get("allow", "any")) == "down" or sp.has("replaces_attack"):
		return {"ok": false, "reason": "%s má smysl jen v souboji." % db.item_name(item)}
	var res := _taken(ch, item, 1)
	var out: Dictionary = res["character"]
	var notes: Array = []
	for e in sp.get("effects", []):
		match str(e.get("type", "")):
			"heal":
				var n := int(dice.roll_expr(str(e.get("dice", "0")))["total"])
				var cur := int(out["hp"].get("current", 0))
				out["hp"]["current"] = mini(int(out["hp"].get("max", 1)), cur + n)
				notes.append("+%d HP" % (int(out["hp"]["current"]) - cur))
			"damage":
				var d := int(dice.roll_expr(str(e.get("dice", "0")))["total"])
				out["hp"]["current"] = maxi(0, int(out["hp"].get("current", 0)) - d)
				notes.append("−%d HP" % d)
			"temp_hp":
				var t := int(dice.roll_expr(str(e.get("dice", "0")))["total"])
				out["hp"]["temp"] = maxi(int(out["hp"].get("temp", 0)), t)
				notes.append("%d dočasných HP" % t)
			_:
				if not notes.has("další účinek hlídá DM"):
					notes.append("další účinek hlídá DM")
	res["text"] = "používá: %s%s" % [db.item_name(item), " (%s)" % ", ".join(notes) if notes.size() > 0 else ""]
	return res


static func learn(ch: Dictionary, db: ContentDB, item: String) -> Dictionary:
	# Kouzelník opíše kouzlo ze svitku do knihy: 50 zlaťáků a 2 hodiny za kruh, svitek se spotřebuje.
	if str(ch.get("class", "")) != "wizard" or not item.begins_with("scroll:"):
		return {"ok": false, "reason": "Do knihy kouzel opisuje svitky jen kouzelník."}
	var sid := item.substr(7)
	var sp := db.get_def("spells", sid)
	if not Items.can_read(ch, db, item):
		return {"ok": false, "reason": "Tohle kouzlo zatím neumíš zapsat (jiný seznam nebo vyšší kruh)."}
	if ch.get("spellbook", []).has(sid):
		return {"ok": false, "reason": "Tohle kouzlo už v knize máš."}
	var cost := 50 * int(sp.get("level", 1))
	if Money.total(ch) < cost * 100:
		return {"ok": false, "reason": "Opsání stojí %d zlaťáků." % cost}
	var res := _taken(ch, item, 1)
	var out: Dictionary = res["character"]
	out["spellbook"] = ch.get("spellbook", []) + [sid]
	out["copied_spells"] = CharacterBuilder.copied_spells(ch) + [sid]
	Money.put(out, Money.total(ch) - cost * 100)
	res["text"] = "opisuje do knihy: %s (%d zl, %d h)" % [str(sp["name"]), cost, 2 * int(sp.get("level", 1))]
	return res
