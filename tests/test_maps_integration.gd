# test_maps_integration.gd – mapa s obrázkem od začátku do konce (zadání map, kap. 9): DM připraví obrázek
# (zmenšení do WebP) a nahraje ho, uloží mapu s dynamickým výhledem, hráč obrázek stáhne, průzkum s mlhou
# a pak souboj – hráč dostane jen tvory, které jeho družina vidí.
extends "res://tests/test_base.gd"


func _pump(clients: Array, caches: Array, n: int = 60) -> void:
	for _i in n:
		for c in clients:
			c.poll()
		for k in caches:
			k.poll()


func test_image_map_end_to_end() -> void:
	Vision.clear_cache()
	var dir := OS.get_user_data_dir().path_join("test_maps_int_%d" % Time.get_ticks_usec())
	var core := ServerCore.new(dir, true)
	core.log_enabled = false
	var dm := LoopbackClient.new(core)
	var pl := LoopbackClient.new(core)
	dm.connect_to()
	pl.connect_to()
	dm.request(Protocol.AUTH_DEV, {"username": "dm"})
	pl.request(Protocol.AUTH_DEV, {"username": "hrac1"})
	dm.request(Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	pl.request(Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "last_seq": 0})
	pl.request(Protocol.CHAR_CLAIM, {"char_id": "ch_pip"})
	var patches: Array = []
	var dmc := AssetCache.new(dir.path_join("cache_dm"))
	dmc.conn = dm
	var plc := AssetCache.new(dir.path_join("cache_pl"))
	plc.conn = pl
	pl.message.connect(plc.on_message.unbind(1))
	pl.message.connect(func(t, p, _id):
		if t == Protocol.STATE_PATCH:
			patches.append(p))
	dm.message.connect(dmc.on_message.unbind(1))
	_pump([dm, pl], [], 2)
	# 1) DM: obrázek 24 × 16 políček po 120 px s okrajem → zmenší se na 100 px/políčko, WebP.
	var img := Image.create(24 * 120 + 40, 16 * 120 + 30, false, Image.FORMAT_RGB8)
	img.fill(Color(0.45, 0.4, 0.35))
	for i in 24:
		img.fill_rect(Rect2i(40 + i * 120, 30, 2, 16 * 120), Color(0.1, 0.1, 0.1))
	var g := MapData.default_grid(24, 16)
	g["cell_px"] = 120.0
	g["offset_px"] = [40.0, 30.0]
	var fin := MapImport.finalize(img, g)
	assert_true(absf(float(fin["grid"]["cell_px"]) - 100.0) < 0.05, "políčko po zmenšení ~100 px")
	var up := {}
	dmc.upload("demo", fin["bytes"], func(ok, idm, info): up["ok"] = ok; up["id"] = idm; up["info"] = info)
	for _i in 200:
		dm.poll()
		dmc.poll()
		if up.has("ok"):
			break
	assert_true(bool(up.get("ok", false)), str(up))
	var aid := str(up["id"])
	# 2) Mapa: geometrie demo jeskyně, obrázek, dynamický výhled; encounter s goblinem za zavřenými dveřmi.
	var camp := core.get_campaign("demo")
	var m: Dictionary = camp.state["maps"]["map_cave1"].duplicate(true)
	m["background"] = {"asset_id": aid}
	m["grid"]["cell_px"] = fin["grid"]["cell_px"]
	m["grid"]["offset_px"] = fin["grid"]["offset_px"]
	m["vision"] = MapData.default_vision("dynamic")
	var saved := {}
	dm.request("dm.save_map", {"map": m}, func(t, _p): saved["t"] = t)
	camp.state["fog"].erase("map_cave1")
	_pump([dm, pl], [], 2)
	assert_eq(saved.get("t", ""), Protocol.OK)
	var sm: Dictionary = camp.state["maps"]["map_cave1"]
	assert_eq(str(sm["background"]["mime"]), "image/webp", "server doplní typ a rozměry")
	assert_eq(int(sm["background"]["width_px"]), int(fin["width"]))
	var enc := {"id": "enc_int", "name": "Za dveřmi", "map_id": "map_cave1", "party_cells": [[3, 7], [3, 8]],
		"monsters": [{"monster_id": "goblin_warrior", "cell": [12, 8], "name": "Goblin venku", "hidden": false},
			{"monster_id": "goblin_warrior", "cell": [21, 8], "name": "Goblin za dveřmi", "hidden": false}]}
	var es := {}
	dm.request("dm.save_encounter", {"encounter": enc}, func(t, p): es["t"] = t; es["p"] = p)
	_pump([dm], [], 2)
	assert_eq(es.get("t", ""), Protocol.OK, str(es.get("p", {})))
	# 3) Průzkum: hráč dostane mapu s obrázkem a mlhou, obrázek si stáhne.
	dm.request("dm.explore_start", {"map_id": "map_cave1", "char_ids": ["ch_pip"]})
	_pump([dm, pl], [], 2)
	var last: Dictionary = patches[patches.size() - 1]
	var pmap: Dictionary = last["campaign"]["maps"]["map_cave1"]
	assert_eq(str(pmap["background"]["asset_id"]), aid, "hráč vidí podklad")
	assert_has(last["explore"]["grid"], "fog")
	assert_eq(str(last["explore"]["grid"]["fog"]["mode"]), "dynamic")
	assert_eq(plc.texture(aid), null, "začne stahovat")
	var ready := []
	plc.asset_ready.connect(func(a): ready.append(a))
	for _i in 300:
		pl.poll()
		if ready.size() > 0:
			break
	assert_eq(ready, [aid])
	assert_eq(plc.texture(aid).get_width(), int(fin["width"]))
	var explored: Array = camp.state["fog"]["map_cave1"]["explored"]
	assert_true(explored.size() > 20, "družina prozkoumala, co vidí")
	assert_false(explored.has([21, 8]), "za zavřenými dveřmi nic")
	# Hráčovy zdi: jen ty u prozkoumaných políček.
	assert_true((pmap["walls"] as Array).size() < (sm["walls"] as Array).size())
	# 4) Souboj: goblin venku je vidět, goblin za zavřenými dveřmi ne (DM vidí oba).
	dm.request("dm.explore_end", {})
	dm.request("dm.start_combat", {"encounter_id": "enc_int", "character_ids": ["ch_pip"], "reveal_hidden": false})
	_pump([dm, pl], [], 2)
	var cd: Dictionary = camp.combat.data
	var names_dm := []
	for cid in cd["creatures"]:
		names_dm.append(str(cd["creatures"][cid]["name"]))
	assert_true(names_dm.has("Goblin za dveřmi"))
	var pc: Dictionary = patches[patches.size() - 1]["combat"]
	var names_pl := []
	for cid in pc["creatures"]:
		names_pl.append(str(pc["creatures"][cid]["name"]))
	assert_true(names_pl.has("Goblin venku"), str(names_pl))
	assert_false(names_pl.has("Goblin za dveřmi"), "mimo výhled ho hráč nedostane")
	assert_true(names_pl.has("Pip") or names_pl.size() >= 2)
	dmc.conn = null
	plc.conn = null
	dm.close()
	pl.close()
