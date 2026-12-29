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
			cr["inspiration"] = false      # výzvy na Heroic Inspiration si zapne jen test, který je zkouší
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


# --- Postavy všech povolání -----------------------------------------------------------------

static func auto_choices(cls_id: String, species: String = "human", level: int = 1, over: Dictionary = {}) -> Dictionary:
	# Platné volby pro libovolné povolání, druh a úroveň (první povolené možnosti); over je přepíše předem.
	var d := db()
	var cls := d.klass(cls_id)
	var vals := [15, 14, 13, 12, 10, 8]
	var order: Array = (cls["primary"] as Array).duplicate()
	for ab in ["con", "dex", "wis", "str", "cha", "int"]:
		if not order.has(ab):
			order.append(ab)
	var base := {}
	for i in 6:
		base[order[i]] = vals[i]
	var ch := {"id": "t_" + cls_id, "name": cls_id.capitalize(), "class": cls_id, "species": species, "background": "criminal", "level": level,
		"ability_method": "standard_array", "base_abilities": base, "background_bonus": {"dex": 2, "con": 1}, "skills": [], "picks": {}}
	var sp := d.species_def(species)
	if sp.has("default_lineage"):
		ch["lineage"] = sp["default_lineage"]
	if species == "elf":
		ch["keen_senses"] = "insight"
	if species == "human":
		ch["extra_skill"] = "arcana"
		ch["origin_feat"] = "skilled"
		ch["skilled_skills"] = ["medicine", "nature", "performance"]
	if cls_id == "cleric":
		ch["divine_order"] = "protector"
	var asi_n := CharacterBuilder.asi_count(cls, level)
	if asi_n > 0:
		# První zvýšení do hlavní vlastnosti, další do té druhé v pořadí (žádná nepřesáhne 20).
		ch["asi"] = {}
		for i in asi_n:
			var into := str(order[1 if int(ch["asi"].get(order[0], 0)) >= 2 else 0]) if i < 2 else str(order[2])
			ch["asi"][into] = int(ch["asi"].get(into, 0)) + 2
	ch.merge(over, true)
	for s in CharacterBuilder.skill_list(cls):
		if ch["skills"].size() < int(cls["skill_choices"]["count"]) and not CharacterBuilder.proficient_skills(ch, d).has(s):
			ch["skills"].append(s)
	var fso := CharacterBuilder.fighting_style_options(cls, level)
	if fso.size() > 0 and not ch.has("fighting_style"):
		ch["fighting_style"] = fso[1]
	if cls_id == "wizard" and level >= 2:
		ch["scholar"] = "arcana" if CharacterBuilder.proficient_skills(ch, d).has("arcana") else "history"
	if not ch.has("weapon_masteries"):
		ch["weapon_masteries"] = []
		for w in d.all("weapons"):
			if ch["weapon_masteries"].size() < CharacterBuilder.mastery_need(cls, level) and CharacterBuilder.weapon_proficient(cls, w, ch):
				ch["weapon_masteries"].append(w["id"])
	var sc = cls.get("spellcasting")
	if sc is Dictionary and not ch.has("cantrips"):
		ch["cantrips"] = []
		for s in d.spells_for_class(sc["list"], 0):
			if ch["cantrips"].size() < CharacterBuilder.cantrip_need(ch, d):
				ch["cantrips"].append(s["id"])
	for round_i in 3:   # volby na sobě mohou záviset (Pact of the Tome → cantripy)
		for p in CharacterBuilder.pick_defs(ch, d):
			var key := str(p["key"])
			if not ch["picks"].has(key):
				ch["picks"][key] = []
			for o in CharacterBuilder.pick_options(ch, d, p):
				if ch["picks"][key].size() < int(p["need"]) and not ch["picks"][key].has(o["id"]):
					ch["picks"][key].append(o["id"])
	if sc is Dictionary:
		var need_c := CharacterBuilder.cantrip_need(ch, d)
		for s in d.spells_for_class(sc["list"], 0):
			if ch["cantrips"].size() < need_c and not ch["cantrips"].has(s["id"]):
				ch["cantrips"].append(s["id"])
		var pool := CharacterBuilder.spell_pool(ch, d)
		if cls_id == "wizard":
			var book: Array = ch.get("spellbook", []).duplicate()
			for s in pool:
				if book.size() < CharacterBuilder.spellbook_size(cls, level) and not book.has(s):
					book.append(s)
			ch["spellbook"] = book
			pool = book
		var prep: Array = ch.get("prepared", []).duplicate()
		for s in pool:
			if prep.size() < int(sc["prepared"][str(level)]) and not prep.has(s):
				prep.append(s)
		ch["prepared"] = prep
	var prof := CharacterBuilder.proficient_skills(ch, d)
	if not ch.has("expertise"):
		ch["expertise"] = prof.slice(0, CharacterBuilder.expertise_need(cls, level))
	return ch


static func pc(cls_id: String, cid: String, pos: Array, level: int = 1, over: Dictionary = {}, species: String = "human") -> Dictionary:
	# Tvor z postavy daného povolání (selže-li stavba, vrátí {} a vypíše chyby).
	var b := CharacterBuilder.build(auto_choices(cls_id, species, level, over), db())
	if not b["ok"]:
		printerr("F.pc %s %d: %s" % [cls_id, level, str(b["errors"])])
		return {}
	var c := CharacterBuilder.to_creature(b["character"], db(), cid)
	c["pos"] = pos.duplicate()
	c["inspiration"] = false
	return c


static func settle(eng: RulesEngine, st: CombatState, r: Dictionary, choice: String = "no") -> Array:
	# Doběhne akci: na každou výzvu odpoví choice; vrací všechny události.
	var evs: Array = r["events"].duplicate()
	var guard := 0
	while r.get("pending") != null and guard < 30:
		guard += 1
		r = eng.resume(st, r["pending"], {"choice": choice}, Dice.new(100 + guard))
		evs.append_array(r["events"])
	return evs
