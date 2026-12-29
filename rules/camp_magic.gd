# camp_magic.gd – kouzla mimo souboj (char.cast): léčení, dočasné HP, Aid, Mage Armor, Goodberry a Lay On Hands se spočítají,
# u ostatních kouzel se odečte slot a účinek popíše DM. Čistá pravidla nad daty postav, nic neukládá.
class_name CampMagic
extends RefCounted

const LAY := "lay_on_hands"
const RITUAL_MINUTES := 10
const COMBAT_ONLY := ["reaction"]
const BERRY := "goodberry"
const HANDLED := ["heal", "temp_hp", "hp_max_bonus", "remove_one_of", "remove_condition", "revive", "remove_curses", "restore"]


# --- Nabídka ----------------------------------------------------------------------------------

static func options(ch: Dictionary, db: ContentDB) -> Array:
	# Co postava umí seslat mimo souboj: [{id, name, level, auto, ritual_only}]; auto = účinek spočítá appka.
	var d := CharacterBuilder.derive(ch, db)
	var out: Array = []
	if d["features"].has(LAY):
		out.append({"id": LAY, "name": "Lay On Hands", "level": 0, "auto": true, "ritual_only": false})
	var ids: Array = d["spells"].duplicate()
	for sid in _book_rituals(ch, db):
		if not ids.has(sid):
			ids.append(sid)
	for sid in ids:
		var sp := db.spell(str(sid))
		if not castable(sp):
			continue
		out.append({"id": str(sid), "name": str(sp.get("name", sid)), "level": int(sp.get("level", 0)), "auto": is_auto(sp), "ritual_only": not d["spells"].has(sid)})
	if _divine_left(d):
		# Divine Intervention: k dispozici jsou i kouzla, která nemá připravená.
		for sp2 in db.all("spells"):
			if not ids.has(sp2["id"]) and castable(sp2) and MagicAction.intervention_block(null, d, sp2) == "":
				out.append({"id": str(sp2["id"]), "name": "%s (Divine Intervention)" % str(sp2["name"]), "level": int(sp2["level"]), "auto": is_auto(sp2), "ritual_only": false, "divine": true})
	out.sort_custom(func(a, b):
		if a.has("divine") != b.has("divine"):
			return b.has("divine")
		if a["auto"] != b["auto"]:
			return a["auto"]
		return a["level"] < b["level"] if a["level"] != b["level"] else a["name"] < b["name"])
	return out


static func _divine_left(d: Dictionary) -> bool:
	return d["features"].has("divine_intervention") and int(d["resources"].get("divine_intervention", {}).get("current", 0)) > 0


static func _book_rituals(ch: Dictionary, db: ContentDB) -> Array:
	# Kouzelník sešle jako rituál i kouzlo, které má jen v knize (Ritual Adept).
	if str(ch.get("class", "")) != "wizard":
		return []
	return ch.get("spellbook", []).filter(func(s): return bool(db.spell(str(s)).get("ritual", false)))


static func castable(sp: Dictionary) -> bool:
	# Zraňující kouzla, reakce a volby u útoku mimo souboj nemají smysl; cantripy nic nestojí.
	if sp.is_empty() or bool(sp.get("rider", false)) or bool(sp.get("weapon_cantrip", false)) or COMBAT_ONLY.has(str(sp.get("casting_time", ""))) \
			or str(sp.get("id", "")).contains(":") or Wards.is_damaging(sp):
		return false
	return int(sp.get("level", 0)) > 0 or (sp.has("resource_cost") and is_auto(sp))


static func is_auto(sp: Dictionary) -> bool:
	return str(sp.get("id", "")) == BERRY or sp.get("effects", []).any(func(e): return HANDLED.has(str(e.get("type", ""))) or str(e.get("stat", "")) == "mage_armor") or Lasting.is_buff(sp)


static func on_self(sp: Dictionary) -> bool:
	return str(sp.get("target", {}).get("mode", "self")) != "creature"


static func ways(ch: Dictionary, db: ContentDB, sid: String) -> Array:
	# Čím seslání zaplatit: [{id: "free" | "ritual" | "slot:N" | "res", name}] – od nejlevnějšího.
	var d := CharacterBuilder.derive(ch, db)
	var sp := db.spell(sid)
	var out: Array = []
	var known: bool = d["spells"].has(sid)
	if sp.has("resource_cost"):
		var rc := str(sp["resource_cost"])
		if known and int(d["resources"].get(rc, {}).get("current", 0)) > 0:
			out.append({"id": "res", "name": "%s (zbývá %d)" % [str(sp.get("resource_name", rc)), int(d["resources"][rc]["current"])]})
		return out
	var free := MagicAction.free_source(d, sid) if known else ""
	if free != "":
		out.append({"id": "free", "name": "zdarma" if free == "will" else "zdarma (zbývá %d)" % RulesEngine.resource_value(d, free)})
	if bool(sp.get("ritual", false)) and (known or _book_rituals(ch, db).has(sid)):
		out.append({"id": "ritual", "name": "rituál (+%d minut, bez slotu)" % RITUAL_MINUTES})
	if known:
		var ks: Array = d["slots"].keys()
		ks.sort_custom(func(a, b): return int(a) < int(b))
		for k in ks:
			if int(k) >= int(sp.get("level", 1)) and int(d["slots"][k]["current"]) > 0:
				out.append({"id": "slot:%s" % k, "name": "slot %s. kruhu (zbývá %d)" % [k, int(d["slots"][k]["current"])]})
	if _divine_left(d) and MagicAction.intervention_block(null, d, sp) == "":
		out.append({"id": "divine", "name": "Divine Intervention (zbývá %d)" % int(d["resources"]["divine_intervention"]["current"])})
	return out


static func max_targets(sp: Dictionary, way: String) -> int:
	return MagicAction.max_targets(sp, slot_of(sp, way)) if not on_self(sp) else 1


static func slot_of(sp: Dictionary, way: String) -> int:
	return int(way.get_slice(":", 1)) if way.begins_with("slot:") else int(sp.get("level", 0))


# --- Seslání ------------------------------------------------------------------------------------

static func cast(chars: Dictionary, caster_id: String, sid: String, way: String, targets: Array, db: ContentDB, dice: Dice, is_dm: bool = false,
		clock: int = Lasting.START, option: String = "") -> Dictionary:
	# chars: {id: postava}. Vrací {ok, reason, changed: {id: postava}, text}. Kouzla od 10 minut si appka pamatuje (viz Lasting).
	var ch: Dictionary = chars.get(caster_id, {})
	var sp := db.spell(sid)
	if ch.is_empty() or not options(ch, db).any(func(o): return o["id"] == sid) or sid == LAY:
		return _no("Tohle kouzlo mimo souboj seslat nejde.")
	if bool(ch.get("dead", false)) or int(ch.get("hp", {}).get("current", 1)) <= 0:
		return _no("Postava teď nemůže sesílat.")
	if not ways(ch, db, sid).any(func(w): return w["id"] == way):
		return _no("Na tohle seslání už nemáš slot ani volné použití.")
	var tids: Array = [caster_id] if on_self(sp) else _unique(targets)
	if tids.is_empty():
		return _no("Vyber cíl.") if is_auto(sp) else _finish(chars, caster_id, sp, way, db, {}, [], clock)
	if tids.size() > max_targets(sp, way):
		return _no("Nejvýš %d cílů." % max_targets(sp, way))
	for t in tids:
		if not chars.has(t):
			return _no("Neznámý cíl.")
	var slot := slot_of(sp, way)
	var me := CharacterBuilder.to_creature(ch, db, "x")
	me["by_slot"] = way.begins_with("slot:")
	var changed := {}
	var notes: Array = []
	if Lasting.is_buff(sp):
		if tids.any(func(t): return bool(chars[t].get("dead", false))):
			return _no("Mrtvému už to nepomůže.")
		var sc := Lasting.scene(chars, caster_id, tids, sp, slot, option, db, dice, clock)
		if sc["reason"] != "":
			return _no(sc["reason"])
		if bool(sp.get("concentration", false)):
			changed = Lasting.drop_concentration(chars, caster_id)
		for id in sc["got"]:
			var c0: Dictionary = changed.get(id, chars[id].duplicate(true))
			for x in sc["got"][id]:
				Lasting.add(c0, x)
				if id != caster_id or tids.has(id):
					notes.append("%s (%s)" % [str(c0.get("name", "")), Lasting.left_text(x, clock)])
			changed[id] = c0
		for t in tids:      # Protection from Poison zároveň léčí otravu
			if sp.get("effects", []).any(func(e): return HANDLED.has(str(e.get("type", "")))):
				var c1: Dictionary = changed.get(t, chars[t].duplicate(true))
				_apply(c1, sp, me, slot, db, dice, is_dm, option)
				changed[t] = c1
		return _finish(chars, caster_id, sp, way, db, changed, notes, clock)
	var healed_other := false
	for t in tids:
		var c: Dictionary = chars[t].duplicate(true)
		var before := int(c.get("hp", {}).get("current", 0))
		var r := _apply(c, sp, me, slot, db, dice, is_dm, option)
		healed_other = healed_other or (t != caster_id and int(c.get("hp", {}).get("current", 0)) > before)
		if r["reason"] != "" and tids.size() == 1:
			return _no(r["reason"])
		if r["note"] != "":
			changed[t] = c
			notes.append("%s %s" % [str(c.get("name", "")), r["note"]])
	if is_auto(sp) and changed.is_empty():
		return _no("Nikdo z vybraných to teď nepotřebuje.")
	if healed_other and Creature.has_feature(me, "blessed_healer") and bool(me["by_slot"]):
		var c2: Dictionary = changed.get(caster_id, ch.duplicate(true))
		var got := _heal(c2, 2 + slot, int(CharacterBuilder.derive(c2, db)["hp_max"]))
		if got > 0:
			changed[caster_id] = c2
			notes.append("Blessed Healer: %s +%d HP" % [str(c2.get("name", "")), got])
	return _finish(chars, caster_id, sp, way, db, changed, notes, clock)


static func _finish(chars: Dictionary, caster_id: String, sp: Dictionary, way: String, db: ContentDB, changed: Dictionary, notes: Array, clock: int) -> Dictionary:
	if not is_auto(sp) and Lasting.minutes(sp) != 0:
		# Účinek popíše DM, ale jak dlouho trvá, to si appka pamatuje.
		if bool(sp.get("concentration", false)):
			changed.merge(Lasting.drop_concentration(chars, caster_id))
		var c0: Dictionary = changed.get(caster_id, chars[caster_id].duplicate(true))
		var m := Lasting.minutes(sp)
		var conc: String = "pc_" + caster_id if bool(sp.get("concentration", false)) else ""
		Lasting.add(c0, {"id": "", "name": str(sp.get("name", "")), "kind": "spell", "spell_id": str(sp["id"]), "until": m if m < 0 else clock + m, "conc": conc, "mine": conc != "",
			"effects": [], "conditions": [], "text": ""})
		changed[caster_id] = c0
	var c: Dictionary = changed.get(caster_id, chars[caster_id].duplicate(true))
	_pay(c, sp, way, db)
	changed[caster_id] = c
	var how: String = {"free": "zdarma", "divine": "Divine Intervention", "ritual": "rituál, +%d minut" % RITUAL_MINUTES, "res": str(sp.get("resource_name", ""))}.get(way, "slot %d. kruhu" % slot_of(sp, way))
	return {"ok": true, "reason": "", "changed": changed, "text": "sesílá %s (%s)%s" % [str(sp.get("name", "")), how,
		": " + ", ".join(notes) if not notes.is_empty() else ("" if is_auto(sp) else " – účinek popíše DM")]}


static func _pay(c: Dictionary, sp: Dictionary, way: String, db: ContentDB) -> void:
	var d := CharacterBuilder.derive(c, db)
	if way.begins_with("slot:"):
		var k := way.get_slice(":", 1)
		c["slots"] = d["slots"].duplicate(true)
		c["slots"][k]["current"] = int(c["slots"][k]["current"]) - 1
	elif way == "free" and MagicAction.free_source(d, str(sp["id"])).begins_with("free:"):
		c["free_casts"] = d["free_casts"].duplicate(true)
		c["free_casts"][sp["id"]]["current"] = int(c["free_casts"][sp["id"]]["current"]) - 1
	elif way == "res" or way == "divine" or (way == "free" and MagicAction.free_source(d, str(sp["id"])).begins_with("res:")):
		var rc: String = "divine_intervention" if way == "divine" else (str(sp["resource_cost"]) if way == "res" else MagicAction.free_source(d, str(sp["id"])).trim_prefix("res:"))
		var res: Dictionary = c.get("resources", {})
		res[rc] = {"max": int(d["resources"][rc]["max"]), "current": int(d["resources"][rc]["current"]) - 1}
		c["resources"] = res


static func _apply(c: Dictionary, sp: Dictionary, me: Dictionary, slot: int, db: ContentDB, dice: Dice, is_dm: bool, option: String = "") -> Dictionary:
	# Účinek na jednu postavu (mění c). {reason: proč to na ni nejde, note: co se stalo}
	var nm := str(c.get("name", ""))
	var dead := bool(c.get("dead", false))
	var mx := int(CharacterBuilder.derive(c, db)["hp_max"])
	var hp: Dictionary = c.get("hp", {"max": mx, "current": mx, "temp": 0})
	c["hp"] = hp
	var over := maxi(0, slot - int(sp.get("level", 0)))
	if str(sp.get("id", "")) == BERRY:
		c["inventory"] = Items.add(c.get("inventory", []), BERRY, 10)
		return {"reason": "", "note": "má 10 bobulí"}
	var reason := ""
	var notes: Array = []
	for e in sp.get("effects", []):
		if e.has("option") and not MagicAction._for_option(e, MagicAction.option_of(sp, option)):
			continue
		var t := str(e.get("type", ""))
		if dead and t != "revive":
			reason = "%s je po smrti." % nm
			continue
		match t:
			"heal":
				if Lasting.blocks_healing(c):
					reason = "%s nese kletbu a neléčí se." % nm
					continue
				if int(hp.get("current", 0)) >= mx:
					reason = "%s má plné HP." % nm
					continue
				var n := int(dice.roll_expr(MagicAction.scale_dice(str(e.get("dice", "")), sp, me, slot))["total"]) + (MagicAction.spell_mod(me) if bool(e.get("add_mod", true)) else 0)
				if Creature.has_feature(me, "disciple_of_life") and bool(me.get("by_slot", false)):
					n += 2 + slot
				notes.append("+%d HP" % _heal(c, maxi(1, n), mx))
			"temp_hp":
				var tn := int(dice.roll_expr(MagicAction.scale_dice(str(e.get("dice", "")), sp, me, slot))["total"]) + int(sp.get("upcast", {}).get("flat_per_level", 0)) * over
				hp["temp"] = maxi(int(hp.get("temp", 0)), tn)
				notes.append("má %d dočasných HP" % int(hp["temp"]))
			"hp_max_bonus":
				# Aid: do dlouhého odpočinku; víc seslání se nesčítá.
				var v := int(e.get("value", 5)) + int(sp.get("upcast", {}).get("value_per_level", 0)) * over
				var more := v - int(c.get("aid", 0))
				if more <= 0:
					reason = "%s už Aid má." % nm
					continue
				c["aid"] = v
				hp["max"] = mx + more
				_heal(c, more, mx + more)
				notes.append("+%d k maximu i aktuálním HP" % more)
			"remove_one_of", "remove_condition":
				var want: Array = e.get("conditions", [e.get("condition", "")])
				var hit := ""
				var rest: Array = []
				for x in c.get("conditions", []):
					var xid := str(x.get("id", "")) if x is Dictionary else str(x)
					if hit == "" and want.has(xid):
						hit = xid
					else:
						rest.append(x)
				if hit == "":
					reason = "%s nemá žádný stav, který by šel zrušit." % nm
					continue
				c["conditions"] = rest
				notes.append("už není %s" % hit.capitalize())
			"revive":
				if not dead:
					reason = "%s žije." % nm
				elif not is_dm:
					reason = "Oživení mimo souboj potvrdí DM na své obrazovce."
				else:
					c["dead"] = false
					hp["current"] = 0
					_heal(c, 1, mx)
					notes.append("ožívá s 1 HP")
			"restore":
				var did := _restore(c, str(e.get("what", "")))
				if did == "":
					reason = "%s nic takového netrápí." % nm
					continue
				notes.append(did)
			"remove_curses":
				var gone := Lasting.remove_curses(c)
				if gone.is_empty():
					reason = "%s žádnou kletbu nemá." % nm
					continue
				notes.append("už netrápí %s" % ", ".join(gone))
			"modifier":
				if str(e.get("stat", "")) == "mage_armor":
					if int(CharacterBuilder.derive(c, db).get("ac_mage_armor", 0)) <= 0:
						reason = "%s nosí zbroj." % nm
						continue
					if bool(c.get("mage_armor", false)):
						reason = "%s už Mage Armor má." % nm
						continue
					c["mage_armor"] = true
					notes.append("má AC 13 + Dex do dlouhého odpočinku")
	return {"reason": reason if notes.is_empty() else "", "note": ", ".join(notes)}


static func _restore(c: Dictionary, what: String) -> String:
	# Greater Restoration na kartě postavy; "" = nebylo co léčit.
	var conds: Array = c.get("conditions", [])
	match what:
		"charmed", "petrified":
			var rest := conds.filter(func(x): return (str(x.get("id", "")) if x is Dictionary else str(x)) != what)
			if rest.size() == conds.size():
				return ""
			c["conditions"] = rest
			return "už není %s" % what.capitalize()
		"exhaustion":
			for x in conds:
				if x is Dictionary and str(x.get("id", "")) == "exhaustion":
					x["level"] = int(x.get("level", 1)) - 1
					c["conditions"] = conds.filter(func(y): return not (y is Dictionary and str(y.get("id", "")) == "exhaustion" and int(y["level"]) <= 0))
					return "vyčerpání −1"
		"curse":
			var gone := Lasting.remove_curses(c)
			return "" if gone.is_empty() else "už netrápí %s" % ", ".join(gone)
		"drain":
			var had := int(c.get("hp_max_loss", 0))
			var weak := Lasting.list(c).filter(func(x): return (x.get("effects", []) as Array).any(func(e): return str(e.get("kind", "")) == "str_drain"))
			if had <= 0 and weak.is_empty():
				return ""
			c.erase("hp_max_loss")
			Lasting.set_list(c, Lasting.list(c).filter(func(x): return not weak.has(x)))
			return "maximum HP a Síla jsou zpátky"
	return ""


static func _heal(c: Dictionary, n: int, mx: int) -> int:
	# Přidá HP; kdo byl na nule, přijde k sobě. Vrací, kolik se opravdu vyléčilo.
	var before := int(c["hp"].get("current", 0))
	c["hp"]["current"] = mini(mx, before + n)
	if before <= 0 and int(c["hp"]["current"]) > 0:
		c["conditions"] = c.get("conditions", []).filter(func(x): return (str(x.get("id", "")) if x is Dictionary else str(x)) != "unconscious")
		c["death_saves"] = {"s": 0, "f": 0}
	return int(c["hp"]["current"]) - before


static func lay_on_hands(chars: Dictionary, caster_id: String, target_id: String, amount: int, db: ContentDB) -> Dictionary:
	# Paladin: léčení ze zásoby (5× úroveň za dlouhý odpočinek).
	var ch: Dictionary = chars.get(caster_id, {})
	if ch.is_empty() or not chars.has(target_id):
		return _no("Vyber cíl.")
	var d := CharacterBuilder.derive(ch, db)
	var pool := int(d["resources"].get(LAY, {}).get("current", 0))
	if not d["features"].has(LAY) or pool <= 0:
		return _no("Zásoba Lay On Hands je prázdná.")
	if bool(ch.get("dead", false)) or int(ch.get("hp", {}).get("current", 1)) <= 0:
		return _no("Postava teď nemůže léčit.")
	var t: Dictionary = chars[target_id].duplicate(true)
	var mx := int(CharacterBuilder.derive(t, db)["hp_max"])
	if bool(t.get("dead", false)):
		return _no("%s je po smrti." % str(t.get("name", "")))
	var n := mini(clampi(amount, 1, pool), mx - int(t.get("hp", {}).get("current", mx)))
	if n <= 0:
		return _no("%s má plné HP." % str(t.get("name", "")))
	if Lasting.blocks_healing(t):
		return _no("%s nese kletbu a neléčí se." % str(t.get("name", "")))
	_heal(t, n, mx)
	var changed := {target_id: t}
	var c: Dictionary = changed.get(caster_id, ch.duplicate(true))
	var res: Dictionary = c.get("resources", {})
	res[LAY] = {"max": int(d["resources"][LAY]["max"]), "current": pool - n}
	c["resources"] = res
	changed[caster_id] = c
	return {"ok": true, "reason": "", "changed": changed, "text": "používá Lay On Hands: %s +%d HP (v zásobě zbývá %d)" % [str(t.get("name", "")), n, pool - n]}


static func after_long_rest(c: Dictionary) -> void:
	# Kouzla na 8–24 hodin vyprchají: Aid, Mage Armor, bobule.
	c.erase("aid")
	Lasting.after_long_rest(c)
	c["mage_armor"] = false
	for it in c.get("inventory", []).duplicate():
		if str(it.get("item", "")) == BERRY:
			c["inventory"] = Items.remove(c["inventory"], BERRY, int(it.get("qty", 1)))


static func _unique(a: Array) -> Array:
	var out: Array = []
	for x in a:
		if not out.has(str(x)):
			out.append(str(x))
	return out


static func _no(why: String) -> Dictionary:
	return {"ok": false, "reason": why, "changed": {}, "text": ""}
