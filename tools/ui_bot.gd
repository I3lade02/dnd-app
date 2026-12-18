# ui_bot.gd – end-to-end test UI přes skutečný server: okno klienta řízené skriptem (DM nebo hráč).
# DM: otevře demo, schválí čekající postavy, spustí „Hlídku goblinů“, hraje za monstra a volné postavy.
# Hráč: vezme si předpřipravenou postavu (--char=), vytvoří a odešle vlastní postavu, v souboji hraje svůj tah.
# Průběžně ukládá screenshoty. Spuštění (s oknem):
#   "$GODOT" --path . --resolution 1280x760 --script res://tools/ui_bot.gd -- --server-url=ws://127.0.0.1:9080 \
#       --dev-user=hrac1 --role=player --char=ch_pip --out=/tmp/shots --seconds=90
extends SceneTree

var out_dir := "user://ui_bot"
var role := "player"
var user := "hrac1"
var url := "ws://127.0.0.1:9080"
var my_char := ""
var seconds := 90.0
var cm
var shots := 0
var _t0 := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		if kv.size() == 2:
			match kv[0]:
				"out": out_dir = kv[1]
				"role": role = kv[1]
				"dev-user": user = kv[1]
				"server-url": url = kv[1]
				"char": my_char = kv[1]
				"seconds": seconds = float(kv[1])
	DirAccess.make_dir_recursive_absolute(out_dir)
	_t0 = Time.get_ticks_msec()
	var ClientMain = load("res://client/client_main.gd")
	cm = ClientMain.new()
	cm.args = {"server-url": url, "dev-user": user}
	root.add_child(cm)
	await _wait(2.0)
	await _shot("lobby")
	var cs: ClientState = cm.cs
	if role == "player":
		if my_char != "":
			cm.send(Protocol.CHAR_CLAIM, {"char_id": my_char})
		# Vlastní postava přes tvorbu (odešle se DM ke schválení)
		var ch: Dictionary = JsonUtil.load_file("res://data/demo/premade.json")[0].duplicate(true)
		ch.erase("id")
		ch["name"] = "Borek " + user
		cm.send(Protocol.CHAR_CREATE, {"choices": ch})
		await _wait(1.5)
		await _shot("lobby_after_create")
		for k in 12:
			await _wait(0.5)
			if cs.campaign.get("roll_requests", {}).size() > 0:
				await _wait(0.5)
				await _shot("roll_request")
				var rid: String = cs.campaign["roll_requests"].keys()[0]
				cm.send(Protocol.ROLL_REQUEST_ANSWER, {"req_id": rid})
				await _wait(1.0)
				await _shot("roll_request_done")
				break
	else:
		await _wait(4.0)
		# Schválit čekající postavy
		for chid in cs.campaign.get("characters", {}):
			var c: Dictionary = cs.campaign["characters"][chid]
			if not bool(c.get("approved", false)):
				cm.send("dm.approve_character", {"char_id": chid, "approved": true})
		await _wait(1.0)
		await _shot("dm_lobby")
		if cs.campaign.get("characters", {}).has("ch_pip"):
			cm.send("dm.request_roll", {"char_id": "ch_pip", "kind": "skill", "key": "perception", "dc": 13, "label": "Slyšíš za rohem kroky?"})
			await _wait(4.0)
			await _shot("dm_after_request")
		var ids: Array = []
		for chid in cs.campaign.get("characters", {}):
			var c2: Dictionary = cs.campaign["characters"][chid]
			if bool(c2.get("approved", false)) and (str(c2.get("owner_user_id", "")) != "" or chid in ["ch_thorin", "ch_mara"]):
				if not str(c2.get("name", "")).begins_with("Borek"):
					ids.append(chid)
		cm.send("dm.start_combat", {"encounter_id": "enc_goblins", "character_ids": ids, "reveal_hidden": false})
		await _wait(2.0)
	# Herní smyčka
	var last_turn := -1
	var last_shot := 0
	while (Time.get_ticks_msec() - _t0) / 1000.0 < seconds:
		await _wait(0.5)
		if not cs.in_combat():
			continue
		if not (cm.screen is CombatScreen):
			continue
		var sc := cm.screen as CombatScreen
		if Time.get_ticks_msec() - last_shot > 6000:
			last_shot = Time.get_ticks_msec()
			await _shot("combat")
		# Výzvy
		if not cs.prompt.is_empty() and (bool(cs.prompt.get("mine", false)) or role == "dm"):
			await _wait(0.8)
			await _shot("prompt")
			var kind := str(cs.prompt.get("kind", ""))
			var ans := {"prompt_id": cs.prompt.get("prompt_id", ""), "choice": "yes"}
			if kind == "physical_roll":
				ans = {"prompt_id": cs.prompt.get("prompt_id", ""), "choice": "roll", "digital": true}
			cm.send(Protocol.REACTION_ANSWER, ans)
			await _wait(1.0)
			continue
		var cur := cs.current_id()
		var turn_id := int(cs.combat.get("turn_id", 0))
		if turn_id == last_turn or not cs.can_control(cur) or not cs.prompt.is_empty():
			continue
		var c := cs.creature(cur)
		# DM hraje jen za monstra a volné postavy, hráč za svoje
		if role == "dm" and c.get("kind", "") == "pc" and str(c.get("controller", "dm")) != "dm":
			continue
		last_turn = turn_id
		await _wait(1.0)
		await _play_turn(sc, cs, cur)
	await _shot("end")
	print("UI_BOT_DONE ", role, " shots=", shots)
	quit(0)


func _play_turn(sc: CombatScreen, cs: ClientState, cur: String) -> void:
	var st := cs.combat_state()
	var me := st.creature(cur)
	if Creature.is_active(me):
		# Přesun k nejbližšímu viditelnému nepříteli
		var reach := MoveAction.reachable_cells(st, me)
		var best := Vector2i(-1, -1)
		var bestd := TacticalGrid.dist_cells(Creature.pos(me), Vector2i(999, 999))
		var cur_d := 9999
		for e in st.creatures():
			if Creature.is_hostile(me, e) and not Creature.is_dead(e) and not bool(e.get("hidden", false)):
				cur_d = mini(cur_d, TacticalGrid.dist_cells(Creature.pos(me), Creature.pos(e)))
		for cell in reach:
			for e in st.creatures():
				if Creature.is_hostile(me, e) and not Creature.is_dead(e) and not bool(e.get("hidden", false)):
					var d := TacticalGrid.dist_cells(cell, Creature.pos(e))
					if d < bestd and st.creature_at(cell) == "":
						bestd = d
						best = cell
		if best.x >= 0 and bestd < cur_d and cur_d > 1:
			sc._on_cell_clicked(best, MOUSE_BUTTON_LEFT)
			await _wait(0.3)
			sc._on_cell_clicked(best, MOUSE_BUTTON_LEFT)
			await _wait(2.0)
		if not cs.prompt.is_empty():
			return
		st = cs.combat_state()
		me = st.creature(cur)
		for a in me.get("attacks", []):
			sc._begin_attack(str(a["id"]), "main", "damage", {})
			await _wait(0.2)
			if sc.mode == "attack":
				var targets: Array = sc.mode_data.get("targets", [])
				if targets.size() > 0 and Creature.is_hostile(me, cs.creature(targets[0])):
					sc._on_cell_clicked(Creature.pos(cs.creature(targets[0])), MOUSE_BUTTON_LEFT)
					await _wait(1.2)
					await _shot("attack")
					await _wait(1.5)
					break
				sc._set_mode("", {})
	if cs.prompt.is_empty() and cs.current_id() == cur:
		cm.send(Protocol.ACTION_REQUEST, {"actor_id": cur, "action": {"type": "end_turn"}})
		await _wait(1.0)


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	shots += 1
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join("%s_%02d_%s.png" % [role, shots, name]))
