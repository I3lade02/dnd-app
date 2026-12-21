# fixtures.gd – pomocné funkce pro testy: engine, mřížky, tvorové, spuštění souboje bez iniciativy.
extends RefCounted


static func db() -> ContentDB:
	return ContentDB.load_default()


static func engine() -> RulesEngine:
	return RulesEngine.new(db())


static func dm() -> Dictionary:
	return {"user_id": "dm", "is_dm": true}


static func grid(w: int = 12, h: int = 12, walls: Array = [], difficult: Array = [], doors: Dictionary = {}) -> Dictionary:
	var wl: Array = []
	var df: Array = []
	for i in w * h:
		wl.append(0)
		df.append(0)
	for c in walls:
		wl[int(c[1]) * w + int(c[0])] = 1
	for c in difficult:
		df[int(c[1]) * w + int(c[0])] = 1
	return {"w": w, "h": h, "walls": wl, "difficult": df, "doors": doors}


static func grid2(w: int = 12, h: int = 12, walls: Array = [], regions: Dictionary = {}) -> Dictionary:
	# Mřížka v2 (zdi jako úsečky): walls = [[ax, ay, bx, by, kind?, state?, id?], …], regions = {difficult: [[x, y]…]…}
	var wl: Array = []
	var i := 0
	for s in walls:
		i += 1
		var wd := {"id": str(s[6]) if s.size() > 6 else "w%d" % i, "a": [float(s[0]), float(s[1])], "b": [float(s[2]), float(s[3])],
			"kind": str(s[4]) if s.size() > 4 else "wall"}
		if s.size() > 5:
			wd["state"] = str(s[5])
		wl.append(wd)
	var reg := MapData.empty_regions()
	reg.merge(regions, true)
	return {"version": 2, "w": w, "h": h, "walls": wl, "regions": reg}


static func monster(mid: String, cid: String, pos: Array) -> Dictionary:
	var c := db().monster_to_creature(mid, cid)
	c["pos"] = pos.duplicate()
	return c


static func hero(cid: String, pos: Array, overrides: Dictionary = {}) -> Dictionary:
	# Jednoduchý bojovník: Str 16, AC 16, HP 20, Longsword +5 (1d8+3), bez mastery.
	var c := Creature.blank(cid, cid.capitalize())
	c["kind"] = "pc"
	c["side"] = "party"
	c["controller"] = "u_" + cid
	c["pos"] = pos.duplicate()
	c["hp"] = 20
	c["hp_max"] = 20
	c["ac"] = 16
	c["abilities"] = {"str": 16, "dex": 12, "con": 14, "int": 10, "wis": 10, "cha": 10}
	c["save_bonus"] = {"str": 5, "dex": 1, "con": 4, "int": 0, "wis": 0, "cha": 0}
	c["attacks"] = [{"id": "longsword", "name": "Longsword", "kind": "melee", "reach": 5, "to_hit": 5,
		"damage": [{"dice": "1d8", "bonus": 3, "type": "slashing"}], "properties": ["versatile"], "mastery": "",
		"weapon_id": "longsword", "ability": "str", "ability_mod": 3, "source": "weapon"},
		{"id": "longbow", "name": "Longbow", "kind": "ranged", "range": [150, 600], "to_hit": 3,
		"damage": [{"dice": "1d8", "bonus": 1, "type": "piercing"}], "properties": ["heavy", "two_handed"], "mastery": "",
		"weapon_id": "longbow", "ability": "dex", "ability_mod": 1, "source": "weapon"}]
	c.merge(overrides, true)
	return c


static func premade(id: String, cid: String, pos: Array, owner: String = "") -> Dictionary:
	var arr = JsonUtil.load_file("res://data/demo/premade.json", [])
	for ch in arr:
		if ch["id"] == id:
			var b := CharacterBuilder.build(ch, db())
			var character: Dictionary = b["character"]
			character["owner_user_id"] = owner
			var cr := CharacterBuilder.to_creature(character, db(), cid)
			cr["pos"] = pos.duplicate()
			return cr
	return {}


static func start(eng: RulesEngine, creatures: Array, g: Dictionary, order: Array = []) -> CombatState:
	# Souboj bez hodu iniciativy: pořadí = order (nebo pořadí v seznamu).
	var st := CombatState.new()
	var cs := {}
	for c in creatures:
		cs[c["id"]] = c
	var ctx := ResolutionContext.new()
	ctx.group = "setup"
	eng.dice = Dice.new(1)
	eng._out = []
	eng.emit(st, ctx, EventTypes.COMBAT_STARTED, {"combat_id": "t", "creatures": cs, "grid": g})
	var ord: Array = order if order.size() > 0 else creatures.map(func(c): return c["id"])
	eng.emit(st, ctx, EventTypes.INITIATIVE_REORDERED, {"order": ord})
	eng.emit(st, ctx, EventTypes.ROUND_STARTED, {"round": 1})
	ctx.push_back([{"op": "turn.start", "index": 0}])
	eng.run(st, ctx, false)
	return st


static func act(eng: RulesEngine, st: CombatState, actor: String, action: Dictionary, forced: Array = [], user: Dictionary = {}) -> Dictionary:
	# Validuje a provede akci; vrací {ok, reason, events, pending}.
	var d := Dice.new(7)
	d.force(forced)
	var v := eng.validate(st, user if not user.is_empty() else dm(), actor, action)
	if not v["ok"]:
		return {"ok": false, "reason": v["reason"], "events": [], "pending": null}
	var r := eng.resolve(st, actor, action, d)
	return {"ok": true, "reason": "", "events": r["events"], "pending": r["pending"], "dice": d}


static func answer(eng: RulesEngine, st: CombatState, pending: ResolutionContext, ans: Dictionary, forced: Array = []) -> Dictionary:
	var d := Dice.new(9)
	d.force(forced)
	return eng.resume(st, pending, ans, d)


static func find(events: Array, type: String) -> Array:
	var out: Array = []
	for e in events:
		if e.get("type", "") == type:
			out.append(e)
	return out
