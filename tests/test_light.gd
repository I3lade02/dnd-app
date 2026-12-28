# test_light.gd – osvětlení a vidění ve tmě: zdroje na mapě, nesená světla, zdi stíní, darkvision, útoky a skrývání
# ve tmě, mlha hráčů podle světla, příkazy DM a hráče.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _dark(walls: Array = [], sources: Array = [], ambient: String = "dark", w: int = 20, h: int = 10) -> Dictionary:
	var g := F.grid2(w, h, walls)
	g["light"] = {"ambient": ambient, "sources": sources}
	return g


func _lv(gd: Dictionary, carr: Array = []) -> Callable:
	var g := TacticalGrid.from_data(gd)
	var lv := LightMap.levels(gd, g, carr)
	return func(x: int, y: int) -> int: return lv[y * g.w + x]


func test_bright_map_computes_nothing() -> void:
	var gd := F.grid2(5, 5)
	assert_eq(LightMap.levels(gd, TacticalGrid.from_data(gd), []).size(), 0)
	gd["light"] = {"ambient": "bright", "sources": [{"pos": [1, 1], "bright": 5, "dim": 10}]}
	assert_true(LightMap.is_plain(gd["light"]), "za jasna světla nic nemění")


func test_torch_radii_and_walls() -> void:
	# Pochodeň na (2, 5): jasno 4 políčka, šero dalších 4, zeď stíní.
	var at := _lv(_dark([], [{"id": "t", "pos": [2.5, 5.5], "bright": 20, "dim": 40, "on": true}]))
	assert_eq([at.call(2, 5), at.call(6, 5), at.call(7, 5), at.call(10, 5), at.call(11, 5)], [2, 2, 1, 1, 0])
	at = _lv(_dark([[4, 0, 4, 10]], [{"id": "t", "pos": [2.5, 5.5], "bright": 20, "dim": 40, "on": true}]))
	assert_eq([at.call(3, 5), at.call(4, 5)], [2, 0], "za zdí je tma")
	at = _lv(_dark([], [{"id": "t", "pos": [2.5, 5.5], "bright": 20, "dim": 40, "on": false}]))
	assert_eq(at.call(2, 5), 0, "zhasnuté")
	at = _lv(_dark([], [], "dim"))
	assert_eq(at.call(9, 9), 1, "okolní šero")


func test_attack_in_darkness() -> void:
	var eng := F.engine()
	var hero := F.hero("h", [5, 5])            # bez darkvision
	var gob := F.monster("goblin_warrior", "g", [6, 5])   # darkvision 60
	var st := F.start(eng, [hero, gob], _dark())
	assert_false(st.can_see(st.creature("h"), st.creature("g")))
	assert_true(st.can_see(st.creature("g"), st.creature("h")), "goblin vidí ve tmě")
	var r := F.act(eng, st, "h", {"type": "attack", "attack_id": "longsword", "target_id": "g"}, [18, 2])
	assert_eq(F.find(r["events"], "attack_resolved")[0]["data"]["hit"], false, "nevýhoda: 18 a 2")
	F.act(eng, st, "h", {"type": "end_turn"})
	r = F.act(eng, st, "g", {"type": "attack", "attack_id": "scimitar", "target_id": "h"}, [2, 18, 1, 1])
	assert_eq(F.find(r["events"], "attack_resolved")[0]["data"]["hit"], true, "výhoda proti tomu, kdo tě nevidí")
	# S pochodní vidí oba a žádná výhoda není
	eng.emit(st, ResolutionContext.new(), EventTypes.LIGHT_SET, {"creature_id": "h", "light": LightMap.carried("torch")})
	assert_true(st.can_see(st.creature("h"), st.creature("g")))
	assert_eq(AttackAction.attack_advantage(eng, st, st.creature("g"), st.creature("h"), st.creature("g")["attacks"][0])["reasons"], [])


func test_hide_in_the_dark_and_darkvision_range() -> void:
	var eng := F.engine()
	var hero := F.hero("h", [1, 5])
	var st := F.start(eng, [hero, F.monster("bandit", "b", [6, 5])], _dark())
	assert_true(eng.validate(st, F.dm(), "h", {"type": "hide"})["ok"], "bandita ve tmě nevidí – jde se skrýt")
	st = F.start(eng, [F.hero("h", [1, 5]), F.monster("goblin_warrior", "g", [6, 5])], _dark())
	assert_false(eng.validate(st, F.dm(), "h", {"type": "hide"})["ok"], "goblin do 60 stop vidí")
	st = F.start(eng, [F.hero("h", [1, 5]), F.monster("goblin_warrior", "g", [16, 5])], _dark())
	assert_false(st.can_see(st.creature("g"), st.creature("h")), "75 stop je mimo dosah darkvision")


func test_light_spells() -> void:
	var eng := F.engine()
	var c := F.pc("cleric", "p", [5, 5], 3, {"cantrips": ["light", "sacred_flame", "guidance"]})
	var st := F.start(eng, [c, F.monster("bandit", "b", [8, 5])], _dark())
	assert_false(eng.validate(st, F.dm(), "p", {"type": "cast", "spell_id": "sacred_flame", "targets": ["b"]})["ok"], "cíl ve tmě nevidí")
	var r := F.act(eng, st, "p", {"type": "cast", "spell_id": "light", "targets": ["p"]})
	assert_true(r["ok"], r["reason"])
	assert_true(st.can_see(st.creature("p"), st.creature("b")), "Light svítí")
	st = F.start(eng, [F.pc("wizard", "p", [5, 5], 3), F.monster("bandit", "b", [8, 5])], _dark())
	st.creature("p")["spells"].append("darkvision")
	assert_true(F.act(eng, st, "p", {"type": "cast", "spell_id": "darkvision", "slot_level": 2, "targets": ["p"]})["ok"])
	assert_true(st.can_see(st.creature("p"), st.creature("b")))


func _state(ambient: String, tokens: Dictionary, chars: Dictionary) -> Dictionary:
	var m := MapData.blank("m1", "Tma", 20, 10)
	m["light"] = {"ambient": ambient, "sources": [{"id": "l1", "name": "", "pos": [15.5, 5.5], "bright": 10, "dim": 10, "on": true, "color": "#ffffff"}]}
	return {"maps": {"m1": MapData.normalize(m)}, "fog": {}, "settings": {}, "characters": chars, "explore": {"map_id": "m1", "tokens": tokens}}


func test_player_fog_follows_light() -> void:
	var tok := {"id": "pc_a", "char_id": "a", "side": "party", "pos": [2, 5], "size": "medium"}
	var goblin := {"id": "n1", "char_id": "", "side": "enemy", "pos": [15, 5], "size": "medium", "name": "x"}
	var lurker := {"id": "n2", "char_id": "", "side": "enemy", "pos": [9, 5], "size": "medium", "name": "y"}
	var human := {"id": "a", "species": "human", "owner_user_id": "u1", "class": "fighter"}
	var s := _state("dark", {"pc_a": tok, "n1": goblin, "n2": lurker}, {"a": human})
	var vis: Dictionary = Vision.sight_for(s, "m1", "u1")["visible"]
	assert_true(vis.has(Vector2i(15, 5)), "osvětlené místo je vidět i zdálky")
	assert_true(vis.has(Vector2i(2, 5)), "vlastní políčko")
	assert_false(vis.has(Vector2i(9, 5)), "tma mezi tím ne")
	var v := Exploration.view(s, "u1", false)
	assert_true(v["tokens"].has("n1") and not v["tokens"].has("n2"), "tvor ve tmě se hráči nepošle")
	assert_true(v["grid"]["light"].has("lit") and not v["grid"]["light"].has("sources"), "hráč dostane masky, ne zdroje")
	# Trpaslík vidí ve tmě na 120 stop, člověk s pochodní na 40
	s["characters"]["a"]["species"] = "dwarf"
	assert_true(Vision.sight_for(s, "m1", "u1")["visible"].has(Vector2i(9, 5)))
	s["characters"]["a"]["species"] = "human"
	s["characters"]["a"]["light"] = "torch"
	assert_true(Vision.sight_for(s, "m1", "u1")["visible"].has(Vector2i(9, 5)))
	assert_false(Vision.sight_for(s, "m1", "u1")["visible"].has(Vector2i(12, 5)))


func test_normalize_and_uvtt_lights() -> void:
	var l := LightMap.normalize({"ambient": "???", "sources": [{"pos": [1, 2], "bright": 30}, {"pos": [1, 2], "bright": 99999, "dim": 5, "color": "zz"}, 5]})
	assert_eq(l["ambient"], "bright")
	assert_eq(l["sources"].size(), 2)
	assert_eq([l["sources"][0]["dim"], l["sources"][1]["bright"], l["sources"][1]["dim"]], [60, 600, 600])
	assert_true(l["sources"][0]["id"] != l["sources"][1]["id"])


func _sunny(ambient: String, extra: Array = [], order: Array = ["a", "k"]) -> Array:
	var g := F.grid2(30, 10)
	g["light"] = {"ambient": ambient, "sources": []}
	var eng := F.engine()
	return [eng, F.start(eng, [F.monster("kobold_warrior", "k", [2, 2]), F.hero("a", [3, 2])] + extra, g, order)]


func _mode(s: Array) -> String:
	var k: Dictionary = s[1].creature("k")
	return str(AttackAction.attack_advantage(s[0], s[1], k, s[1].creature("a"), Creature.melee_attacks(k)[0])["mode"])


func test_sunlight_hurts_the_sensitive() -> void:
	assert_eq(_mode(_sunny("bright")), "none")
	var s := _sunny("sun")
	assert_eq(_mode(s), "dis", "kobold na slunci")
	assert_eq(s[0].check_mode(s[1], s[1].creature("k"), "stealth")["mode"], "dis")
	assert_eq(s[0].check_mode(s[1], s[1].creature("a"), "stealth")["mode"], "none", "člověku slunce nevadí")
	assert_false(s[1].sun_hurts(s[1].creature("k"), true), "Sensitivity neplatí na záchrany")
	assert_true(F.db().monster("shadow")["features"].has("sunlight_weakness"))
	assert_true(s[1].light_levels().is_empty(), "výhled se kvůli slunci nepočítá")


func test_sun_reaches_the_combat_grid() -> void:
	var m: Dictionary = MapData.normalize({"version": 2, "grid": {"cols": 6, "rows": 6}, "light": {"ambient": "sun", "sources": []}})
	assert_eq(MapData.grid_data(m).get("light", {}).get("ambient", ""), "sun")
	m["light"]["ambient"] = "bright"
	assert_false(MapData.grid_data(m).has("light"), "obyčejné jasno se nepřenáší")
	assert_eq(LightMap.normalize({"ambient": "bright", "sources": [{"pos": [1, 1], "sun": true}]})["sources"][0]["sun"], true)


func test_daylight_is_sunlight_and_kills_darkness() -> void:
	var c := F.pc("cleric", "p", [8, 2], 5)
	c["spells"].append("daylight")
	var w := F.pc("warlock", "w", [14, 5], 5)
	w["spells"].append("darkness")
	w["side"] = "enemy"
	var s := _sunny("bright", [w, c], ["w", "p", "a", "k"])
	var r := F.act(s[0], s[1], "w", {"type": "cast", "spell_id": "darkness", "slot_level": 3, "point": [12, 5]})
	assert_true(r["ok"], str(r["reason"]))
	F.settle(s[0], s[1], r)
	assert_eq(Zones.all(s[1]).size(), 1)
	F.act(s[0], s[1], "w", {"type": "end_turn"})
	assert_eq(_mode(s), "none")
	r = F.act(s[0], s[1], "p", {"type": "cast", "spell_id": "daylight", "slot_level": 3, "targets": ["p"]})
	assert_true(r["ok"], str(r["reason"]))
	F.settle(s[0], s[1], r)
	assert_eq(Zones.all(s[1]).size(), 0, "tma se rozptýlila")
	assert_true(s[1].creature("w").get("concentration", {}).is_empty())
	assert_eq(_mode(s), "dis", "Daylight je slunce i pro kobolda")
