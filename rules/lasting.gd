# lasting.gd – účinky delší než souboj: kouzla od 10 minut, kletby, oslabení a vlastní poznámky DM. Žijí na postavě (character.lasting),
# na začátku souboje se vrátí na tvora a po souboji se zase uloží. Herní čas (state.clock, v minutách) je nechá vypršet.
# Záznam: {id, name, kind: spell|curse|note, spell_id, until, conc, mine, effects: [], conditions: [], text, next?}
#   until: minuta herního času | FOREVER (dokud to někdo nezruší) | REST (do dlouhého odpočinku)
#   conc: tvor, na jehož soustředění účinek visí ("" = na ničím), mine: true = soustředí se tahle postava
class_name Lasting
extends RefCounted

const FOREVER := -1
const REST := -2
const DAY := 1440
const START := 480              # kampaň začíná dne 1 v 8:00
const MIN_MINUTES := 10         # kratší účinky končí se soubojem
const SKIP := ["mage_armor", "light", "mark", "aid"]      # řeší se jinde, nebo platí jen na nepřítele
const EID := -100
const ENDS_WITH_FIGHT := ["polymorph", "dominate_beast", "dominate_person", "telekinesis"]      # po souboji si je ohlídá DM


# --- Čas ------------------------------------------------------------------------------------

static func minutes(sp: Dictionary) -> int:
	# Trvání kouzla v minutách; 0 = nestojí za sledování, FOREVER = dokud ho někdo nezruší.
	var d := str(sp.get("duration", ""))
	if d.begins_with("until"):
		return FOREVER
	var m := RegEx.create_from_string("(\\d+) (minute|hour|day)").search(d)
	if m == null:
		return 0
	var n := m.get_string(1).to_int() * int({"minute": 1, "hour": 60, "day": DAY}[m.get_string(2)])
	return n if n >= MIN_MINUTES else 0


static func clock_text(c: int) -> String:
	return "Den %d, %d:%02d" % [c / DAY + 1, (c % DAY) / 60, c % 60]


static func part_of_day(c: int) -> String:
	var h := (c % DAY) / 60
	return "noc" if h < 5 or h >= 22 else ("svítání" if h < 7 else ("dopoledne" if h < 12 else ("odpoledne" if h < 18 else "večer")))


static func span_text(m: int) -> String:
	# 95 → „1 h 35 min“, 2880 → „2 dny“
	if m >= DAY:
		var d := m / DAY
		return "%d %s" % [d, "den" if d == 1 else ("dny" if d < 5 else "dní")] + (" " + span_text(m % DAY) if m % DAY >= 60 else "")
	if m < 60:
		return "%d min" % m
	return "%d h" % (m / 60) + (" %d min" % (m % 60) if m % 60 > 0 else "")


static func left_text(e: Dictionary, clock: int) -> String:
	match int(e.get("until", FOREVER)):
		FOREVER:
			return "dokud to někdo nezruší"
		REST:
			return "do dlouhého odpočinku"
	return "ještě %s" % span_text(maxi(0, int(e["until"]) - clock))


# --- Souboj → postava -------------------------------------------------------------------------

static func collect(cr: Dictionary, creatures: Dictionary, clock: int, db) -> Array:
	# Co z tvora po souboji zůstává.
	var by := {}      # kouzlo|sesilatel → záznam
	var entry := func(sid: String, src: String, sp: Dictionary, until: int, conc: String) -> Dictionary:
		var key := sid + "|" + src
		if not by.has(key):
			by[key] = {"id": "", "name": str(sp.get("name", sid)), "kind": "spell", "spell_id": sid, "until": until, "conc": conc, "mine": conc != "" and conc == str(cr["id"]),
				"effects": [], "conditions": [], "text": ""}
		return by[key]
	var own_conc := str(cr.get("concentration", {}).get("spell_id", ""))
	var out: Array = []
	for e in cr.get("effects", []):
		var ends: Dictionary = e.get("ends", {})
		var sid := str(e.get("spell_id", ""))
		var sp: Dictionary = db.get_def("spells", sid) if sid != "" else {}
		if SKIP.has(str(e.get("kind", ""))):
			continue
		if sp.is_empty():
			if str(ends.get("type", "")) == "long" and bool(e.get("curse", false)):
				out.append({"id": "", "name": str(e.get("name", "Kletba")), "kind": "curse", "spell_id": "", "until": FOREVER, "conc": "", "mine": false, "effects": [_bare(e)], "conditions": [],
					"text": "Neléčí se, dlouhý odpočinek nevrátí maximum HP a každý den klesne o 3d6. Zruší to Remove Curse." if e.get("kind", "") == "no_healing" else "", "next": clock + DAY})
			elif str(e.get("kind", "")) == "str_drain":
				out.append({"id": "", "name": str(e.get("name", "Oslabení")), "kind": "note", "spell_id": "", "until": REST, "conc": "", "mine": false, "effects": [_bare(e)], "conditions": [], "text": ""})
			continue
		var conc := str(ends.get("of", "")) if str(ends.get("type", "")) == "concentration" else ""
		var until := _until(e, sp, clock)
		if until == 0 or sp.has("zone") or SpellEffects.is_summon(sp) or ["polymorphed", "dominated", "banished", "sealed"].has(str(e.get("kind", ""))) or not _still(creatures, conc, sid):
			continue
		entry.call(sid, str(e.get("source_id", conc)), sp, until, conc)["effects"].append(_bare(e))
	for x in cr.get("conditions", []):
		var of := str(x.get("ends", {}).get("of", "")) if str(x.get("ends", {}).get("type", "")) == "concentration" else ""
		var sid2 := str(creatures.get(of, {}).get("concentration", {}).get("spell_id", ""))
		var sp2: Dictionary = db.get_def("spells", sid2) if sid2 != "" else {}
		if of == "" or sp2.is_empty() or sp2.has("zone") or _until(x, sp2, clock) == 0 or not _still(creatures, of, sid2):
			continue
		var c2: Dictionary = x.duplicate(true)
		c2.erase("until")
		entry.call(sid2, of, sp2, _until(x, sp2, clock), of)["conditions"].append(c2)
	# Soustředění na něco, co na sesilateli samotném není vidět (kouzlo na spojenci, neviditelný sluha…)
	var osp: Dictionary = db.get_def("spells", own_conc) if own_conc != "" else {}
	if not osp.is_empty() and minutes(osp) != 0 and not osp.has("zone") and not SpellEffects.is_summon(osp) and not ENDS_WITH_FIGHT.has(own_conc):
		var me := str(cr["id"])
		if not by.has(own_conc + "|" + me):
			entry.call(own_conc, me, osp, int(cr["concentration"].get("until", clock + minutes(osp))), me)
	out.append_array(by.values())
	return out


static func _still(creatures: Dictionary, conc: String, sid: String) -> bool:
	# Drží soustředění dál někdo z družiny? (nepřátelům kouzla s koncem boje padají)
	if conc == "":
		return true
	var c: Dictionary = creatures.get(conc, {})
	return str(c.get("kind", "")) == "pc" and str(c.get("concentration", {}).get("spell_id", "")) == sid


static func _until(e: Dictionary, sp: Dictionary, clock: int) -> int:
	if e.has("until"):
		return int(e["until"])
	var m := minutes(sp)
	return m if m <= 0 else clock + m


static func _bare(e: Dictionary) -> Dictionary:
	var out := e.duplicate(true)
	out.erase("eid")
	out.erase("until")
	return out


static func after_combat(ch: Dictionary, cr: Dictionary, creatures: Dictionary, clock: int, db) -> void:
	# Postava po souboji (mění ch): ruční záznamy DM zůstávají, kouzla a kletby podle toho, co na tvorovi opravdu je.
	var keep: Array = list(ch).filter(func(x): return (x.get("effects", []) as Array).is_empty() and (x.get("spell_id", "") == "" or not bool(x.get("mine", false)) and (x.get("conditions", []) as Array).is_empty()))
	var now := collect(cr, creatures, clock, db)
	for x in now:
		for old in list(ch):
			if x.has("next") and old.has("next") and old["name"] == x["name"]:
				x["next"] = old["next"]      # den se počítá od nakažení, ne od posledního souboje
	set_list(ch, keep + now)


static func enter_combat(cr: Dictionary, ch: Dictionary) -> void:
	# Tvor na začátku souboje dostane trvající účinky zpátky.
	var i := 0
	for x in list(ch):
		for e in x.get("effects", []):
			var e2: Dictionary = e.duplicate(true)
			e2["eid"] = EID - i
			e2["until"] = int(x["until"])
			i += 1
			cr["effects"].append(e2)
		for c in x.get("conditions", []):
			var c2: Dictionary = c.duplicate(true)
			c2["until"] = int(x["until"])
			c2["lasting"] = true
			cr["conditions"].append(c2)
		if bool(x.get("mine", false)):
			cr["concentration"] = {"spell_id": str(x["spell_id"]), "name": str(x["name"]), "until": int(x["until"])}


static func settle_combat(creatures: Dictionary) -> void:
	# Kdo se soustředí, ale v souboji není, o tom rozhodovat nebude: účinek prostě trvá.
	for c in creatures.values():
		for e in c.get("effects", []) + c.get("conditions", []):
			var ends: Dictionary = e.get("ends", {})
			if e.has("until") and str(ends.get("type", "")) == "concentration" and str(creatures.get(str(ends.get("of", "")), {}).get("concentration", {}).get("spell_id", "")) == "":
				e["ends"] = {"type": "long"}


# --- Mimo souboj ------------------------------------------------------------------------------

static func list(ch: Dictionary) -> Array:
	return ch.get("lasting", [])


static func set_list(ch: Dictionary, arr: Array) -> void:
	if arr.is_empty():
		ch.erase("lasting")
		return
	var top := 0
	for x in arr:
		top = maxi(top, str(x.get("id", "")).trim_prefix("l").to_int())
	for x in arr:
		if str(x.get("id", "")) == "":
			top += 1
			x["id"] = "l%d" % top
	ch["lasting"] = arr


static func add(ch: Dictionary, e: Dictionary) -> void:
	# Stejné kouzlo podruhé jen prodlouží trvání.
	set_list(ch, list(ch).filter(func(x): return str(x.get("spell_id", "")) == "" or x["spell_id"] != e.get("spell_id", "")) + [e])


static func drop_concentration(chars: Dictionary, caster: String) -> Dictionary:
	# Konec soustředění mimo souboj: účinek zmizí všem. chars = {id: postava}, vrací změněné kopie.
	var cid := "pc_" + caster
	var out := {}
	for id in chars:
		if list(chars[id]).any(func(x): return str(x.get("conc", "")) == cid):
			var c: Dictionary = chars[id].duplicate(true)
			set_list(c, list(c).filter(func(x): return str(x.get("conc", "")) != cid))
			out[id] = c
	return out


static func remove(chars: Dictionary, char_id: String, entry_id: String) -> Dictionary:
	# Zruší jeden záznam; když se na něj někdo soustředil, skončí i ostatním.
	var hit: Array = list(chars.get(char_id, {})).filter(func(x): return str(x["id"]) == entry_id)
	if hit.is_empty():
		return {}
	var conc := str(hit[0].get("conc", ""))
	if conc != "" and bool(hit[0].get("mine", false)):
		return drop_concentration(chars, conc.trim_prefix("pc_"))
	var c: Dictionary = chars[char_id].duplicate(true)
	set_list(c, list(c).filter(func(x): return str(x["id"]) != entry_id))
	return {char_id: c}


static func remove_curses(ch: Dictionary) -> Array:
	var gone: Array = list(ch).filter(func(x): return x["kind"] == "curse").map(func(x): return str(x["name"]))
	set_list(ch, list(ch).filter(func(x): return x["kind"] != "curse"))
	return gone


static func pass_time(ch: Dictionary, clock: int, dice: Dice) -> Array:
	# Účinky, kterým do tohoto okamžiku vypršel čas, a denní dopady kleteb (mění ch). Vrací, co se stalo.
	var out: Array = []
	var keep: Array = []
	for x in list(ch):
		if int(x["until"]) >= 0 and int(x["until"]) <= clock:
			out.append("končí %s" % str(x["name"]))
			continue
		while x.has("next") and int(x["next"]) <= clock and x["kind"] == "curse" and blocks_healing(ch):
			x["next"] = int(x["next"]) + DAY
			var n := int(dice.roll_expr("3d6")["total"])
			ch["hp_max_loss"] = int(ch.get("hp_max_loss", 0)) + n
			out.append("kletba bere dalších %d z maxima HP" % n)
		keep.append(x)
	set_list(ch, keep)
	return out


static func blocks_healing(ch: Dictionary) -> bool:
	return list(ch).any(func(x): return (x.get("effects", []) as Array).any(func(e): return str(e.get("kind", "")) == "no_healing"))


static func after_long_rest(ch: Dictionary) -> void:
	set_list(ch, list(ch).filter(func(x): return int(x["until"]) != REST))
	if not blocks_healing(ch):
		ch.erase("hp_max_loss")


# --- Kouzlo mimo souboj -----------------------------------------------------------------------

static func is_buff(sp: Dictionary) -> bool:
	# Účinek na postavu, který appka umí držet i mimo souboj (Longstrider, Invisibility, Enhance Ability…).
	return minutes(sp) != 0 and not sp.has("zone") and sp.get("effects", []).any(func(e): return (str(e.get("type", "")) == "modifier" and not SKIP.has(str(e.get("stat", "")))) or str(e.get("type", "")) == "add_condition")


static func scene(chars: Dictionary, caster_id: String, tids: Array, sp: Dictionary, slot: int, option: String, db, dice: Dice, clock: int) -> Dictionary:
	# Seslání se odehraje na zkušební scéně stejnými pravidly jako v souboji a co po něm na postavách zůstane, to se uloží.
	# Vrací {reason, got: {id postavy: [záznamy]}}
	var eng := RulesEngine.new(db)
	eng.dice = dice
	var st := CombatState.new()
	var cs := {}
	var ids: Array = [caster_id] + tids.filter(func(t): return t != caster_id)
	var level := int(sp.get("level", 0))
	for i in ids.size():
		var cr := CharacterBuilder.to_creature(chars[ids[i]], db, "pc_" + str(ids[i]))
		cr["pos"] = [5 + [0, 1, 1, 1, 0, -1, -1, -1, 0][i % 9], 5 + [0, -1, 0, 1, 1, 1, 0, -1, -1][i % 9]]
		cr["side"] = "party"
		cr["concentration"] = {}
		cr["effects"] = []
		cs[cr["id"]] = cr
	var me: Dictionary = cs["pc_" + caster_id]
	me["slots"] = {str(slot): {"max": 1, "current": 1}} if level > 0 else {}
	if not me["spells"].has(sp["id"]):
		me["spells"].append(sp["id"])
	var ctx := ResolutionContext.new()
	ctx.group = "scene"
	eng._out = []
	eng.emit(st, ctx, EventTypes.COMBAT_STARTED, {"combat_id": "scene", "creatures": cs, "grid": {"version": 2, "w": 12, "h": 12, "walls": [], "regions": MapData.empty_regions()}})
	eng.emit(st, ctx, EventTypes.INITIATIVE_REORDERED, {"order": ids.map(func(x): return "pc_" + str(x))})
	eng.emit(st, ctx, EventTypes.ROUND_STARTED, {"round": 1})
	ctx.push_back([{"op": "turn.start", "index": 0}])
	eng.run(st, ctx, false)
	var a := {"type": "cast", "spell_id": str(sp["id"]), "option": option}
	if level > 0:
		a["slot_level"] = slot
	if str(sp.get("target", {}).get("mode", "self")) == "creature":
		a["targets"] = tids.map(func(x): return "pc_" + str(x))
	var v := eng.validate(st, {"user_id": "dm", "is_dm": true}, "pc_" + caster_id, a)
	if not v["ok"]:
		return {"reason": str(v["reason"]), "got": {}}
	var r := eng.resolve(st, "pc_" + caster_id, a, dice)
	for _i in 10:
		if r["pending"] == null:
			break
		r = eng.resume(st, r["pending"], {"choice": "no"}, dice)
	var got := {}
	for id in ids:
		var arr := collect(st.creature("pc_" + str(id)), st.data["creatures"], clock, db).filter(func(x): return x["spell_id"] == sp["id"])
		if arr.size() > 0:
			got[id] = arr
	return {"reason": "" if got.size() > 0 else "Nemělo by to žádný účinek.", "got": got}
