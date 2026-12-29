# test_travel.gd – herní čas, účinky delší než souboj, kletby, cestování po mapě světa, jídlo, počasí a setkání.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")

var inbox: Dictionary = {}
var core: ServerCore


func _world(rows: Array, pins: Dictionary = {}) -> Dictionary:
	return {"width": str(rows[0]).length(), "height": rows.size(), "terrain": rows, "pins": pins}


func _party(n: int = 3, survival: int = 20) -> Array:
	return range(n).map(func(i): return {"id": "c%d" % i, "name": "P%d" % i, "level": 3, "survival": survival, "con_save": 2, "speed": 30, "armor": false})


# --- Čas a trvání ---------------------------------------------------------------------------

func test_durations_and_clock() -> void:
	var db := F.db()
	assert_eq(["mage_armor", "invisibility", "bless", "animal_messenger", "arcane_lock", "levitate"].map(func(i): return Lasting.minutes(db.spell(i))), [480, 60, 0, 1440, -1, 10])
	assert_eq([Lasting.clock_text(480), Lasting.clock_text(1440 * 2 + 14 * 60 + 5)], ["Den 1, 8:00", "Den 3, 14:05"])
	assert_eq([Lasting.span_text(95), Lasting.span_text(120), Lasting.span_text(2880), Lasting.span_text(1500)], ["1 h 35 min", "2 h", "2 dny", "1 den 1 h"])


func _sheet(cls: String, level: int = 5, over: Dictionary = {}) -> Dictionary:
	var b := CharacterBuilder.build(F.auto_choices(cls, "human", level, over), F.db())
	var ch: Dictionary = b["character"]
	ch["id"] = cls
	ch["name"] = cls.capitalize()
	return ch


func test_buff_outside_combat_carries_into_fight() -> void:
	var db := F.db()
	var wiz := _sheet("wizard")
	wiz["prepared"] = ["longstrider", "invisibility", "fly"] + wiz["prepared"].slice(0, 3)
	wiz["spellbook"] = wiz["prepared"] + wiz["spellbook"]
	var fig := _sheet("fighter")
	var chars := {"wizard": wiz, "fighter": fig}
	var r := CampMagic.cast(chars, "wizard", "longstrider", "slot:1", ["fighter"], db, Dice.new(3), false, 600)
	assert_true(r["ok"], r["reason"])
	fig = r["changed"]["fighter"]
	assert_eq([Lasting.list(fig).size(), Lasting.list(fig)[0]["until"], Lasting.list(fig)[0]["name"]], [1, 660, "Longstrider"])
	assert_eq(int(r["changed"]["wizard"]["slots"]["1"]["current"]), 3, "slot je pryč")
	var speed := Creature.current_speed(CharacterBuilder.to_creature(_sheet("fighter"), db, "pc_fighter"))
	assert_eq(Creature.current_speed(CharacterBuilder.to_creature(fig, db, "pc_fighter")), speed + 10, "v souboji to platí")
	# Soustředění: druhé kouzlo ukončí první i na spojenci
	chars = {"wizard": r["changed"]["wizard"], "fighter": fig}
	r = CampMagic.cast(chars, "wizard", "invisibility", "slot:2", ["fighter"], db, Dice.new(3), false, 600)
	assert_true(r["ok"], r["reason"])
	assert_eq(Lasting.list(r["changed"]["fighter"]).map(func(x): return x["spell_id"]), ["longstrider", "invisibility"])
	assert_true(Lasting.list(r["changed"]["wizard"])[0]["mine"], "kouzelník se soustředí")
	chars = {"wizard": r["changed"]["wizard"], "fighter": r["changed"]["fighter"]}
	r = CampMagic.cast(chars, "wizard", "fly", "slot:3", ["fighter"], db, Dice.new(3), false, 610)
	assert_eq(Lasting.list(r["changed"]["fighter"]).map(func(x): return x["spell_id"]), ["longstrider", "fly"])
	# Čas
	var c: Dictionary = r["changed"]["fighter"].duplicate(true)
	assert_eq(Lasting.pass_time(c, 625, Dice.new(1)), ["končí Fly"])
	assert_eq(Lasting.pass_time(c, 660, Dice.new(1)), ["končí Longstrider"])
	assert_false(c.has("lasting"))


func test_effects_from_fight_survive_it() -> void:
	var db := F.db()
	var eng := F.engine()
	var wiz := _sheet("wizard")
	wiz["prepared"] = ["invisibility", "web"] + wiz["prepared"].slice(0, 3)
	wiz["spellbook"] = wiz["prepared"] + wiz["spellbook"]
	var a := CharacterBuilder.to_creature(wiz, db, "pc_wizard")
	a["pos"] = [2, 2]
	var b := CharacterBuilder.to_creature(_sheet("fighter"), db, "pc_fighter")
	b["pos"] = [3, 2]
	var st := F.start(eng, [a, b, F.monster("ogre", "m", [9, 9])], F.grid2(12, 12), ["pc_wizard", "pc_fighter", "m"])
	var r := F.act(eng, st, "pc_wizard", {"type": "cast", "spell_id": "invisibility", "slot_level": 2, "targets": ["pc_fighter"]})
	assert_true(r["ok"], r["reason"])
	var chars := {"wizard": wiz, "fighter": _sheet("fighter")}
	var out := {}
	for id in chars:
		out[id] = CharacterBuilder.sync_from_creature(chars[id], st.creature("pc_" + id))
		Lasting.after_combat(out[id], st.creature("pc_" + id), st.data["creatures"], 1000, db)
	assert_eq([Lasting.list(out["fighter"])[0]["name"], Lasting.list(out["fighter"])[0]["until"], Lasting.list(out["fighter"])[0]["conditions"].size()], ["Invisibility", 1060, 1])
	assert_true(Lasting.list(out["wizard"])[0]["mine"])
	# Další souboj: neviditelnost i soustředění jsou zpátky a po ztrátě soustředění zmizí
	var a2 := CharacterBuilder.to_creature(out["wizard"], db, "pc_wizard")
	var b2 := CharacterBuilder.to_creature(out["fighter"], db, "pc_fighter")
	a2["pos"] = [2, 2]
	b2["pos"] = [3, 2]
	assert_eq([str(a2["concentration"]["spell_id"]), Conditions.has(b2, "invisible")], ["invisibility", true])
	var st2 := F.start(eng, [a2, b2], F.grid2(12, 12))
	eng.end_concentration(st2, eng.manual("x"), "pc_wizard", "damage")
	assert_false(Conditions.has(st2.creature("pc_fighter"), "invisible"))
	var c := CharacterBuilder.sync_from_creature(out["fighter"], st2.creature("pc_fighter"))
	Lasting.after_combat(c, st2.creature("pc_fighter"), st2.data["creatures"], 1010, db)
	assert_false(c.has("lasting"))
	# Bez sesilatele v souboji účinek trvá dál
	var solo := {"pc_fighter": CharacterBuilder.to_creature(out["fighter"], db, "pc_fighter")}
	Lasting.settle_combat(solo)
	assert_eq(solo["pc_fighter"]["conditions"][0]["ends"], {"type": "long"})


func test_mummy_curse_and_life_drain() -> void:
	var db := F.db()
	var ch := _sheet("fighter")
	var full := int(CharacterBuilder.derive(ch, db)["hp_max"])
	var cr := CharacterBuilder.to_creature(ch, db, "pc_fighter")
	cr["hp_max"] = full - 7
	cr["hp"] = 5
	cr["effects"].append({"eid": 4, "kind": "no_healing", "name": "Kletba mumie", "curse": true, "source_id": "m", "ends": {"type": "long"}})
	var c := CharacterBuilder.sync_from_creature(ch, cr)
	Lasting.after_combat(c, cr, {"pc_fighter": cr}, 1000, db)
	assert_eq([int(CharacterBuilder.derive(c, db)["hp_max"]), Lasting.blocks_healing(c), Lasting.list(c)[0]["kind"]], [full - 7, true, "curse"])
	assert_eq(CampMagic.cast({"cleric": _sheet("cleric"), "fighter": c}, "cleric", "cure_wounds", "slot:1", ["fighter"], db, Dice.new(1))["ok"], false, "neléčí se")
	var d := c.duplicate(true)
	assert_eq(Lasting.pass_time(d, 1000 + 1440, Dice.new(2)).size(), 1)
	assert_true(int(d["hp_max_loss"]) >= 10)
	Lasting.after_long_rest(d)
	assert_true(d.has("hp_max_loss"), "odpočinek kletbu nezlomí")
	assert_eq(Lasting.remove_curses(d), ["Kletba mumie"])
	Lasting.after_long_rest(d)
	assert_eq(int(CharacterBuilder.derive(d, db)["hp_max"]), full)


# --- Cesta ----------------------------------------------------------------------------------

func test_route_prefers_road_and_avoids_water() -> void:
	var w := _world(["pppppp", "pmmmmp", "prrrrp", "wwwwww", "pppppp"])
	var r := Travel.route(w, Vector2i(0, 2), Vector2i(5, 2), "fast", false)
	assert_eq(r["path"].map(func(c): return c.y), [2, 2, 2, 2, 2])
	assert_true(absf(float(r["hours"]) - 8.0) < 0.01 and absf(r["miles"] - 30.0) < 0.01, "30 mil rychle = den")
	assert_eq(Travel.route(w, Vector2i(0, 2), Vector2i(0, 4), "normal", false), {}, "přes vodu bez lodi ne")
	assert_eq(Travel.route(w, Vector2i(0, 2), Vector2i(0, 4), "normal", true)["path"].size(), 2)
	assert_eq([Travel.pace_on("m", "fast"), Travel.pace_on("f", "fast"), Travel.pace_on("p", "slow"), Travel.pace_on("p", "fast", true)], ["slow", "normal", "slow", "slow"])


func test_stage_limits_and_getting_lost() -> void:
	var db := F.db()
	var w := _world(["ffffffffff"])
	var tr := Travel.blank()
	tr["pos"] = [0, 0]
	var path: Array = range(1, 10).map(func(x): return Vector2i(x, 0))
	var seen_event := false
	for i in 40:
		var r := Travel.stage(w, tr, path, 8.0, 480, _party(), ["c1"], Dice.new(i), db)
		assert_true(r["hours"] <= 8.01 and r["cells"].size() <= 4, str(r["hours"]))
		assert_false(r["lost"], "Survival +20 les nezmate")
		assert_true(int(r["food"]["c1"]) >= 2, "a jídlo najde")
		if not r["event"].is_empty():
			seen_event = true
			if r["event"]["kind"] == "fight":
				var xp := 0
				for m in r["event"]["monsters"]:
					xp += int(db.monster(m)["xp"])
				assert_true(xp <= int(EncounterMath.party_budget([3, 3, 3])["high"]) and xp > 0, str(r["event"]))
	assert_true(seen_event, "za 40 dní se něco stane")
	var lost := 0
	for i in 30:
		if Travel.stage(w, tr, path, 8.0, 480, _party(2, -5), [], Dice.new(i), db)["lost"]:
			lost += 1
	assert_true(lost > 20, "kdo to neumí, bloudí (%d)" % lost)
	# Dlouhý pochod
	tr["stage"] = 8.0
	tr["terrain"] = "p"
	var r2 := Travel.stage(_world(["rrrrrrrrrr"]), tr, path, 4.0, 960, _party(), [], Dice.new(4), db)
	assert_true(r2["lines"].any(func(l): return str(l).contains("9. hodina pochodu (CON DC 11)")), str(r2["lines"]))


func test_food_and_exhaustion() -> void:
	var chars := {"a": {"name": "A", "inventory": [{"item": "rations", "qty": 3}]}, "b": {"name": "B", "inventory": []}, "c": {"name": "C", "inventory": [{"item": "goodberry", "qty": 1}]}}
	var r := Travel.feed(chars, ["a", "b", "c"], 0, 0)
	assert_eq([Items.count(chars["a"]["inventory"], "rations"), Items.count(chars["c"]["inventory"], "goodberry"), r["tired"]], [1, 0, {}], "B jí ze zásob A")
	for day in 5:
		r = Travel.feed(chars, ["a", "b", "c"], 0, 0)
	assert_eq(chars["b"]["hunger"], 5)
	assert_true(r["tired"].has("b"))
	Travel.tire(chars["b"], 1)
	Travel.tire(chars["b"], 2)
	assert_eq(chars["b"]["conditions"], [{"id": "exhaustion", "source": "", "ends": {}, "level": 3}])
	Travel.tire(chars["b"], 5)
	assert_true(chars["b"]["dead"])
	Travel.feed(chars, ["a"], 1, 0)
	assert_false(chars["a"].has("hunger"), "kdo se nají, hlad počítá znovu")


func test_weather_fits_climate() -> void:
	var d := Dice.new(5)
	for i in 200:
		var s := Travel.roll_weather("temperate", "summer", d)
		assert_false(["snow", "blizzard"].has(s["id"]), "v létě nesněží")
		assert_true(int(Travel.roll_weather("arctic", "summer", d)["temp"]) <= 1)
		assert_true(Travel.weather_text(s).length() > 5)


func test_strong_wind_in_fight() -> void:
	var eng := F.engine()
	var st := F.start(eng, [F.monster("scout", "m", [1, 1]), F.hero("h", [8, 1])], F.grid2(12, 12), ["m", "h"])
	var bow := Creature.find_attack(st.creature("m"), "longbow")
	assert_eq(AttackAction.attack_advantage(eng, st, st.creature("m"), st.creature("h"), bow)["mode"], "none")
	st.data["settings"]["strong_wind"] = true
	assert_eq(AttackAction.attack_advantage(eng, st, st.creature("m"), st.creature("h"), bow)["mode"], "dis")


# --- Server ---------------------------------------------------------------------------------

func _msg(conn: int, t: String, p: Dictionary) -> String:
	core.handle(conn, {"t": t, "p": p, "id": "q"})
	var got: Array = inbox.get(conn, []).filter(func(m): return m.get("t", "") in [Protocol.OK, Protocol.ERROR])
	return "" if got.is_empty() or got.back()["t"] == Protocol.OK else str(got.back()["p"]["code"]) + ": " + str(got.back()["p"].get("message", ""))


func _start(name: String) -> Campaign:
	inbox = {}
	core = ServerCore.new(tmp_dir(name), true, func(cid: int, text: String):
		if not inbox.has(cid):
			inbox[cid] = []
		inbox[cid].append(Protocol.parse(text)))
	core.log_enabled = false
	for pair in [[1, "dm"], [2, "hrac1"]]:
		core.connect_client(pair[0])
		_msg(pair[0], Protocol.AUTH_DEV, {"username": pair[1]})
		_msg(pair[0], Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	_msg(2, Protocol.CHAR_CLAIM, {"char_id": "ch_mara"})
	return core.get_campaign("demo")


func _state(conn: int) -> Dictionary:
	var out := {}
	for m in inbox[conn]:
		if m.get("p", {}).get("campaign") is Dictionary:
			out = m["p"]["campaign"]
	return out


func test_server_travel_rest_and_view() -> void:
	var camp := _start("travel_a")
	var rows: Array = []
	for y in 10:
		rows.append("pppppppppppp")
	_msg(1, "wm.world_save", {"world": {"width": 12, "height": 10, "terrain": rows, "pins": {
		"a": {"id": "a", "name": "Lhota", "kind": "town", "cell": [1, 1], "revealed": true, "safe": true, "wiki_id": "", "dm_note": ""},
		"b": {"id": "b", "name": "Věž", "kind": "ruin", "cell": [9, 1], "revealed": false, "safe": false, "wiki_id": "", "dm_note": "tajné"}}}})
	assert_true(_msg(1, "dm.travel_go", {"to": [9, 1]}).begins_with("cannot"), "družina ještě nikde nestojí")
	assert_eq(_msg(1, "dm.set_travel", {"cell": [1, 1], "travel": {"pace": "normal", "season": "summer"}}), "")
	assert_eq(TravelCommands.on_road(camp.state), false, "ve vsi")
	camp.dice = Dice.new(3)
	var c0 := TravelCommands.clock_of(camp.state)
	assert_eq(_msg(1, "dm.travel_go", {"to": [9, 1], "amount": 8, "char_ids": ["ch_mara"]}), "")
	var t: Dictionary = camp.state["travel"]
	assert_true(t["pos"][0] > 1 and TravelCommands.clock_of(camp.state) > c0, str(t["pos"]))
	var seen := _state(2)
	assert_eq([seen["travel"].has("report"), seen["travel"]["pos"], seen["clock"]], [false, t["pos"], camp.state["clock"]])
	assert_true(str(seen["world"]["terrain"][1])[int(t["pos"][0])] == "p", "kudy šli, to vidí")
	assert_false(JSON.stringify(seen).contains("tajné"))
	# Tábor sní den zásob a posune čas
	_msg(1, "dm.give_item", {"char_id": "ch_mara", "item": "rations", "qty": 2})
	var n := Items.count(camp.state["characters"]["ch_mara"]["inventory"], "rations")
	var found := int(t.get("found", 0))
	_msg(1, "dm.long_rest", {"char_ids": ["ch_mara"]})
	assert_eq(Items.count(camp.state["characters"]["ch_mara"]["inventory"], "rations"), n if found > 0 else n - 1)
	assert_eq(camp.state["travel"]["stage"], 0.0)
	# Dojdou až do věže a ta se odkryje
	for _i in 12:
		if camp.state["travel"]["pos"] == [9, 1]:
			break
		assert_eq(_msg(1, "dm.travel_go", {"to": [9, 1], "amount": 8}), "")
		var before := TravelCommands.clock_of(camp.state)
		assert_eq(_msg(1, "dm.travel_camp", {}), "")
		assert_true(TravelCommands.clock_of(camp.state) > before)
	assert_eq(camp.state["travel"]["pos"], [9, 1])
	assert_true(_state(2)["world"]["pins"].has("b"))
	assert_eq(_msg(2, "dm.travel_go", {"to": [1, 1]}).get_slice(":", 0), "not_dm")


func test_server_lasting_notes_and_time() -> void:
	var camp := _start("travel_b")
	assert_eq(_msg(1, "dm.add_lasting", {"char_id": "ch_mara", "name": "Kletba havrana", "kind": "curse", "condition": "poisoned", "amount": 120, "text": "Krákorá ze spaní."}), "")
	var x: Dictionary = Lasting.list(camp.state["characters"]["ch_mara"])[0]
	assert_true(_msg(2, Protocol.CHAR_LASTING, {"char_id": "ch_mara", "id": x["id"]}).begins_with("cannot"), "kletbu si hráč sám nezruší")
	assert_eq(_msg(1, "dm.pass_time", {"amount": 60}), "")
	assert_eq(Lasting.list(camp.state["characters"]["ch_mara"]).size(), 1)
	# V souboji je otrávená
	_msg(1, "dm.start_combat", {"encounter_id": camp.state["encounters"].keys()[0], "character_ids": ["ch_mara"]})
	assert_true(Conditions.has(camp.combat.creature("pc_ch_mara"), "poisoned"))
	_msg(1, "dm.end_combat", {})
	assert_eq([Lasting.list(camp.state["characters"]["ch_mara"]).size(), camp.state["characters"]["ch_mara"].get("conditions", [])], [1, []], "stav se nezdvojí")
	assert_eq(_msg(1, "dm.short_rest", {}), "")
	assert_false(camp.state["characters"]["ch_mara"].has("lasting"), "dvě hodiny uběhly")
	assert_true(_msg(1, "dm.pass_time", {"amount": -5}).begins_with("bad_input"))
	# Kampaň bez cestování a bez času funguje dál (staré uložení)
	var old := Campaign.empty_state("c", "C", "u", "DM")
	assert_eq([TravelCommands.clock_of(old), TravelCommands.on_road(old), TravelCommands.view(old)["travel"]["pos"]], [480, false, []])
