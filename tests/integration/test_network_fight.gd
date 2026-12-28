# test_network_fight.gd – integrační test: server (WebSocket na portu 19080) + 3 boti (DM, hrac1, hrac2)
# odehrají souboj „Hlídka goblinů“ včetně příležitostného útoku a reconnectu jednoho hráče; ověří shodu
# stavů se serverem a filtrování viditelnosti.
extends "res://tests/test_base.gd"

const PORT := 19080

var tree: SceneTree
var server_node: Node
var bots: Dictionary = {}     # name -> {net: NetClient, st: ClientState}
var prompts_seen: Array = []
var errors: Array = []


func _start_server() -> void:
	tree = Engine.get_main_loop() as SceneTree
	var dir := tmp_dir("itest")
	server_node = Node.new()
	server_node.set_script(load("res://server/server_main.gd"))
	server_node.args = {"port": PORT, "data-dir": dir, "dev": true, "bind": "127.0.0.1"}
	tree.root.add_child(server_node)
	await tree.process_frame
	if server_node.core != null:
		server_node.core.log_enabled = false


func _bot(name: String) -> Dictionary:
	var net := NetClient.new()
	var st := ClientState.new()
	net.message.connect(func(t, p, _id):
		st.handle(t, p)
		if t == Protocol.ERROR:
			errors.append("%s: %s" % [name, p.get("message", "")])
		if t == Protocol.REACTION_PROMPT:
			prompts_seen.append({"bot": name, "prompt": p}))
	net.connect_to("ws://127.0.0.1:%d" % PORT)
	var b := {"net": net, "st": st, "name": name}
	bots[name] = b
	return b


func _pump(frames: int = 3) -> void:
	for i in frames:
		for n in bots:
			bots[n]["net"].poll()
		await tree.process_frame


func _wait(cond: Callable, max_frames: int = 400) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await _pump(1)
	return cond.call()


func _req(b: Dictionary, t: String, p: Dictionary = {}) -> Dictionary:
	var box := {"done": false, "t": "", "p": {}}
	b["net"].request(t, p, func(rt, rp):
		box["done"] = true
		box["t"] = rt
		box["p"] = rp)
	await _wait(func(): return box["done"])
	return box


func _core() -> ServerCore:
	return server_node.core


func test_network_fight() -> void:
	await _start_server()
	var dm := _bot("dm")
	var p1 := _bot("hrac1")
	var p2 := _bot("hrac2")
	assert_true(await _wait(func(): return dm["net"].is_open() and p1["net"].is_open() and p2["net"].is_open()), "připojení")
	for b in [dm, p1, p2]:
		var r := await _req(b, Protocol.AUTH_DEV, {"username": b["name"]})
		assert_eq(r["t"], Protocol.AUTH_OK, "%s přihlášen" % b["name"])
		var r2 := await _req(b, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo"})
		assert_eq(r2["t"], Protocol.CAMPAIGN_SNAPSHOT)
	# Hráči si vyberou postavy.
	assert_eq((await _req(p1, Protocol.CHAR_CLAIM, {"char_id": "ch_thorin"}))["t"], Protocol.OK)
	assert_eq((await _req(p2, Protocol.CHAR_CLAIM, {"char_id": "ch_pip"}))["t"], Protocol.OK)
	# Hráč nesmí DM příkazy.
	assert_eq((await _req(p1, "dm.start_combat", {"encounter_id": "enc_goblins"}))["t"], Protocol.ERROR)
	errors.clear()  # odmítnutí bylo očekávané
	# DM spustí encounter.
	var rs := await _req(dm, "dm.start_combat", {"encounter_id": "enc_goblins", "reveal_hidden": false})
	assert_eq(rs["t"], Protocol.OK, str(rs["p"]))
	await _pump(5)
	assert_true(dm["st"].in_combat())
	assert_true(p1["st"].in_combat())
	# Viditelnost: hráč nevidí HP goblinů ani skrytého Goblina 4.
	var gob: Dictionary = p1["st"].creature("m1")
	assert_false(gob.has("hp"), "hráč nevidí HP monstra")
	assert_eq(gob.get("hp_status", ""), "unhurt")
	assert_false(p1["st"].combat["creatures"].has("m4"), "skrytý goblin")
	assert_true(dm["st"].combat["creatures"].has("m4"))
	assert_eq(int(dm["st"].creature("m1").get("hp", 0)), 10)
	# Příležitostný útok: DM posune goblina m1 k Thorinovi, Thorin na svém tahu odejde.
	var oa_done := false
	var reconnected := false
	var turns := 0
	var p2_dropped_at := -1
	for step in 120:
		if not dm["st"].in_combat():
			break
		var cur: String = dm["st"].current_id()
		var cr: Dictionary = dm["st"].creature(cur)
		var ctrl := str(cr.get("controller", ""))
		var who: Dictionary = dm
		for b in [p1, p2]:
			if b["net"].user.get("id", "") == ctrl:
				who = b
		if not dm["st"].prompt.is_empty():
			# Někdo čeká na odpověď (reakce): odpoví ten, komu patří (nebo DM).
			var pr: Dictionary = dm["st"].prompt
			var target: Dictionary = dm
			for b in [p1, p2]:
				if b["net"].user.get("id", "") == str(pr.get("to", "")):
					target = b
			await _req(target, Protocol.REACTION_ANSWER, {"prompt_id": pr["prompt_id"], "choice": "yes"})
			await _pump(3)
			continue
		turns += 1
		if cur == "pc_ch_thorin" and not oa_done:
			var tp: Array = cr["pos"]
			# Kostky padají pokaždé jinak, takže se situace připraví: Thorin na nohou, živý goblin s reakcí hned vedle a volné pole
			# přesně na druhé straně (jinak by Thorin z dosahu neodešel).
			if int(cr.get("hp", 0)) <= 0:
				await _req(dm, "dm.set_hp", {"creature_id": cur, "hp": 13})
			var gid := "m1"
			for g in ["m3", "m2", "m1"]:
				if Creature.has_reaction(dm["st"].creature(g)) and int(dm["st"].creature(g).get("hp", 0)) > 0:
					gid = g
			if int(dm["st"].creature(gid).get("hp", 0)) <= 0:
				await _req(dm, "dm.set_hp", {"creature_id": gid, "hp": 10})
			var dir := Vector2i.ZERO
			var spots := [tp]
			for y in dm["st"].combat_state().grid().h:
				for x in dm["st"].combat_state().grid().w:
					if _free(dm["st"], [x, y]) and dm["st"].combat_state().grid().has_los(TacticalGrid.v2i(tp), Vector2i(x, y)):
						spots.append([x, y])
			for sp in spots:
				for dv in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
					if dir == Vector2i.ZERO and _free(dm["st"], [sp[0] + dv.x, sp[1] + dv.y]) and _free(dm["st"], [sp[0] - dv.x, sp[1] - dv.y]):
						dir = dv
						if sp != tp:
							await _req(dm, "dm.move_token", {"creature_id": cur, "to": sp})
							tp = sp
				if dir != Vector2i.ZERO:
					break
			var rm := await _req(dm, "dm.move_token", {"creature_id": gid, "to": [tp[0] + dir.x, tp[1] + dir.y]})
			assert_eq(rm["t"], Protocol.OK, str(rm["p"]))
			await _pump(3)
			var mv := await _req(p1, Protocol.ACTION_REQUEST, {"actor_id": cur, "action": {"type": "move", "to": [tp[0] - dir.x, tp[1] - dir.y]}})
			assert_eq(mv["t"], Protocol.OK, str(mv["p"]))
			await _pump(4)
			assert_false(dm["st"].prompt.is_empty(), "DM dostal výzvu k příležitostnému útoku (goblin %s, Thorin %s → %s)" % [
				str(dm["st"].creature(gid)["pos"]), str(tp), str(dir)])
			assert_eq(str(dm["st"].prompt.get("kind", "")), "opportunity_attack")
			assert_true(p1["st"].prompt.is_empty(), "hráč výzvu DM nevidí")
			var pr2: Dictionary = dm["st"].prompt
			assert_eq((await _req(dm, Protocol.REACTION_ANSWER, {"prompt_id": pr2["prompt_id"], "choice": "yes"}))["t"], Protocol.OK)
			await _pump(4)
			var found := false
			for e in p1["st"].log:
				if e.get("type", "") == "attack_resolved" and str(e["data"].get("attacker_id", "")) == gid:
					found = true
			assert_true(found, "hráč vidí výsledek příležitostného útoku")
			oa_done = true
		elif (cur == "pc_ch_pip" or turns > 6) and not reconnected and p2_dropped_at < 0:
			# Výpadek hráče 2 uprostřed souboje (nejlíp na jeho tahu, ale Pip se ho nemusí dožít).
			p2_dropped_at = dm["st"].seq
			p2["net"].drop_connection()
			await _pump(5)
			await _req(dm, "dm.hidden_roll", {"dice": "1d20+2", "label": "Vnímání goblinů"})
			assert_true(await _wait(func(): return p2["net"].is_open() and p2["net"].reconnects > 0, 600), "reconnect")
			assert_true(await _wait(func(): return p2["st"].seq >= dm["st"].seq, 400), "hráč 2 dohnal stav")
			reconnected = true
		# Tah: útok na nejbližšího nepřítele, jinak pohyb k němu, pak konec tahu.
		await _take_turn(who, cur)
	print("    [itest] tahy=%d kolo=%d seq=%d souboj_aktivní=%s chyby=%d" % [turns, int(dm["st"].combat.get("round", 0)),
		dm["st"].seq, str(dm["st"].in_combat()), errors.size()])
	for c in dm["st"].combat.get("creatures", {}).values():
		print("    [itest]   %s hp=%d pos=%s hidden=%s" % [c["name"], int(c.get("hp", 0)), str(c.get("pos")), str(c.get("hidden", false))])
	for e in errors.slice(0, 5):
		print("    [itest] chyba: ", e)
	assert_true(oa_done, "příležitostný útok proběhl")
	assert_true(reconnected, "reconnect proběhl")
	assert_true(turns > 5, "odehráno víc tahů (%d)" % turns)
	await _pump(5)
	# Shoda stavu: každý bot má přesně to, co pro něj server vyfiltruje.
	var camp: Campaign = _core().get_campaign("demo")
	for b in [dm, p1, p2]:
		var uid := str(b["net"].user["id"])
		var expected: Dictionary = _core().view_for(camp, uid)
		assert_eq(JSON.stringify(b["st"].combat, "", true), JSON.stringify(JsonUtil.normalize(expected["combat"]), "", true), "stav souboje %s" % b["name"])
		assert_eq(b["st"].seq, camp.seq, "seq %s" % b["name"])
	# Skrytý hod: hráč 2 ho po reconnectu dostal jen jako „DM hází za plentou“.
	var hidden_seen := false
	for e in p2["st"].log:
		if e.get("type", "") == "roll" and bool(e["data"].get("hidden", false)):
			hidden_seen = true
			assert_false(e["data"].has("total"))
	assert_true(hidden_seen, "skrytý hod dorazil i po reconnectu")
	# Replay ze souboru = stav na serveru.
	var replayed := Campaign.new("demo", camp.dir)
	replayed.load_from_disk()
	assert_eq(Replay.state_hash(replayed.combat), Replay.state_hash(camp.combat), "load z disku = živý stav")
	await _shutdown()


func test_table_reconnect_keeps_player_view() -> void:
	await _start_server()
	var dm := _bot("dm")
	var table := _bot("table")
	assert_true(await _wait(func(): return dm["net"].is_open() and table["net"].is_open()))
	for b in [dm, table]:
		await _req(b, Protocol.AUTH_DEV, {"username": "dm"})
		await _req(b, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo", "view": "table" if b == table else ""})
	await _req(dm, "dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ["ch_thorin"], "reveal_hidden": false})
	await _pump(5)
	var state: ClientState = table["st"]
	assert_true(state.in_combat())
	assert_false(state.is_dm())
	table["net"].drop_connection()
	await _pump(5)
	await _req(dm, "dm.hidden_roll", {"dice": "2d8+3"})
	assert_true(await _wait(func(): return table["net"].reconnects > 0 and state.seq == dm["st"].seq, 600))
	assert_eq(state.user_id(), ServerCore.TABLE_UID)
	assert_false(state.is_dm())
	assert_not_has(state.creature("m1"), "hp")
	assert_true(state.creature("m4").is_empty())
	assert_true(state.log.back()["data"].get("hidden", false))
	assert_not_has(state.log.back()["data"], "total")
	assert_true(errors.is_empty(), str(errors))
	await _shutdown()


func _shutdown() -> void:
	for b in bots.values():
		b["net"].close()
	bots.clear()
	server_node.queue_free()
	await tree.process_frame


func _free(st: ClientState, cell: Array) -> bool:
	var cs := st.combat_state()
	var v := TacticalGrid.v2i(cell)
	if not cs.grid().in_bounds(v) or cs.grid().is_blocked(v):
		return false
	return cs.creature_at(v) == ""


func _take_turn(b: Dictionary, cur: String) -> void:
	var st: ClientState = bots["dm"]["st"]
	var cr: Dictionary = st.creature(cur)
	if cr.is_empty() or int(cr.get("hp", 1)) <= 0:
		await _req(b, Protocol.ACTION_REQUEST, {"actor_id": cur, "action": {"type": "end_turn"}})
		await _pump(3)
		await _answer_prompts()
		return
	var cs := st.combat_state()
	var enemies := cs.enemies_of(cr).filter(func(e): return not Creature.is_dead(e) and not bool(e.get("hidden", false)))
	if enemies.size() > 0 and cr.get("attacks", []).size() > 0:
		enemies.sort_custom(func(a, c): return cs.gap_ft(cr, a) < cs.gap_ft(cr, c))
		var target: Dictionary = enemies[0]
		var atk: Dictionary = cr["attacks"][0]
		if cs.gap_ft(cr, target) > int(atk.get("reach", 5)):
			var reach := MoveAction.reachable_cells(cs, cr)
			var best = null
			var bd := 9999
			for cell in reach:
				var d := TacticalGrid.dist_cells(cell, Creature.pos(target))
				if d < bd:
					bd = d
					best = cell
			if best != null and best != Creature.pos(cr):
				await _req(b, Protocol.ACTION_REQUEST, {"actor_id": cur, "action": {"type": "move", "to": [best.x, best.y]}})
				await _pump(3)
				await _answer_prompts()
		cs = bots["dm"]["st"].combat_state()
		cr = cs.creature(cur)
		target = cs.creature(target["id"])
		if not cr.is_empty() and not target.is_empty() and cs.gap_ft(cr, target) <= int(atk.get("reach", 5)) and int(cr.get("turn", {}).get("action", 0)) > 0:
			await _req(b, Protocol.ACTION_REQUEST, {"actor_id": cur, "action": {"type": "attack", "attack_id": atk["id"], "target_id": target["id"]}})
			await _pump(3)
			await _answer_prompts()
	if bots["dm"]["st"].current_id() == cur and bots["dm"]["st"].prompt.is_empty():
		await _req(b, Protocol.ACTION_REQUEST, {"actor_id": cur, "action": {"type": "end_turn"}})
		await _pump(3)
		await _answer_prompts()


func _answer_prompts() -> void:
	for i in 10:
		var pr: Dictionary = bots["dm"]["st"].prompt
		if pr.is_empty():
			return
		var target: Dictionary = bots["dm"]
		for n in bots:
			if bots[n]["net"].user.get("id", "") == str(pr.get("to", "")):
				target = bots[n]
		await _req(target, Protocol.REACTION_ANSWER, {"prompt_id": pr["prompt_id"], "choice": "no"})
		await _pump(3)


func test_network_map_image_explore_and_fight() -> void:
	await _start_server()
	var dm := _bot("dm")
	var pl := _bot("hrac1")
	for b in [dm, pl]:
		assert_eq((await _req(b, Protocol.AUTH_DEV, {"username": b["name"]}))["t"], Protocol.AUTH_OK)
		assert_eq((await _req(b, Protocol.CAMPAIGN_OPEN, {"campaign_id": "demo"}))["t"], Protocol.CAMPAIGN_SNAPSHOT)
	assert_eq((await _req(pl, Protocol.CHAR_CLAIM, {"char_id": "ch_pip"}))["t"], Protocol.OK)
	# PNG z původního WebP má jiný hash a více částí. Musí skutečně projít oběma směry přes WebSocket.
	var img := MapImport.load_image(FileAccess.get_file_as_bytes("res://data/demo/map_cave1_bg.bin"))
	var png := img.save_png_to_buffer()
	assert_true(png.size() > AssetStore.CHUNK_BYTES, "obrázek je rozdělen do více zpráv")
	var id := AssetStore.sha256_hex(png)
	var dmc := AssetCache.new(_core().data_dir.path_join("dm_cache"))
	dmc.conn = dm["net"]
	var result := {}
	dmc.upload("demo", png, func(ok, msg, _info): result["id"] = msg if ok else "")
	assert_true(await _wait(func(): return result.has("id")))
	assert_eq(result.get("id"), id)
	var m: Dictionary = dm["st"].campaign["maps"]["map_cave1"].duplicate(true)
	m["background"] = {"asset_id": id}
	assert_eq((await _req(dm, "dm.save_map", {"map": m}))["t"], Protocol.OK)
	assert_eq((await _req(dm, "dm.explore_start", {"map_id": m["id"]}))["t"], Protocol.OK)
	var state: ClientState = pl["st"]
	assert_true(await _wait(func(): return state.explore.get("map_id") == "map_cave1"))
	assert_eq(state.campaign["maps"][m["id"]]["background"]["asset_id"], id)
	var plc := AssetCache.new(_core().data_dir.path_join("player_cache"))
	plc.conn = pl["net"]
	var receive := func(t, p, _id): plc.on_message(t, p)
	plc.conn.message.connect(receive)
	plc.request(id)
	assert_true(await _wait(func(): return plc.has_local(id)))
	assert_true(plc.image_bytes(id) == png)
	plc.conn.message.disconnect(receive)
	var before: String = state.explore["grid"]["fog"]["explored"]
	assert_eq((await _req(pl, Protocol.EXPLORE_MOVE, {"token_id": "pc_ch_pip", "to": [9, 7]}))["t"], Protocol.OK)
	assert_true(await _wait(func(): return state.explore["grid"]["fog"]["explored"] != before))
	assert_eq((await _req(dm, "dm.start_combat", {"encounter_id": "enc_goblins", "reveal_hidden": false}))["t"], Protocol.OK)
	assert_true(await _wait(func(): return state.in_combat()))
	assert_eq(state.creature("pc_ch_pip")["pos"], [9, 7])
	assert_false(state.creature("m1").is_empty())
	assert_true(state.creature("m4").is_empty(), "skrytý goblin")
	assert_true(errors.is_empty(), str(errors))
	await _shutdown()
