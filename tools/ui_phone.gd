# ui_phone.gd – UI test hráče na telefonu: okno 412×892 ovládané skutečnými dotykovými událostmi (klepnutí, posun,
# dva prsty) proti běžícímu serveru --dev. Souboj spustí a za ostatní hraje tools/ui_bot.gd --role=dm.
# Spuštění: "$GODOT" --path . --resolution 412x892 --script res://tools/ui_phone.gd -- --server-url=ws://127.0.0.1:9080 \
#       --dev-user=hrac1 --char=ch_elarin --out=/cesta
extends SceneTree

var out_dir := "user://ui_phone"
var url := "ws://127.0.0.1:9080"
var user := "hrac1"
var my_char := "ch_elarin"
var cm
var shots := 0
var fails := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		if kv.size() == 2:
			match kv[0]:
				"out": out_dir = kv[1]
				"dev-user": user = kv[1]
				"server-url": url = kv[1]
				"char": my_char = kv[1]
	DirAccess.make_dir_recursive_absolute(out_dir)
	create_timer(150.0).timeout.connect(func():          # pojistka: chyba skriptu nesmí nechat okno viset
		print("PHONE: vypršel čas")
		quit(1))
	cm = load("res://client/client_main.gd").new()
	cm.args = {"server-url": url, "dev-user": user}
	root.add_child(cm)
	await _wait(2.0)
	var cs: ClientState = cm.cs
	cm.send(Protocol.CHAR_CLAIM, {"char_id": my_char})
	var sc: CombatScreen = null
	for i in 120:
		await _wait(0.5)
		sc = _find(CombatScreen)
		if sc != null and cs.in_combat() and sc.grid._centered_map != "":
			break
	if sc == null:
		print("PHONE: souboj nezačal")
		quit(1)
		return
	await _wait(0.6)
	await _shot("start")
	_check(sc.grid.zoom * GridView.CELL >= 40.0, "políčka jsou dost velká na prst")
	for i in 120:
		if cs.can_control(cs.current_id()) and cs.prompt.is_empty():
			break
		await _wait(0.5)
	await _wait(1.0)
	var me := cs.current_id()
	_check(cs.can_control(me), "hráč je na tahu")
	if not Creature.is_active(cs.creature(me)):
		print("PHONE: postava padla dřív, než přišla na řadu – spusť znovu")
		quit(2)
		return
	await _shot("turn")
	# Posun jedním prstem
	var g := sc.grid
	var mid := g.get_global_rect().get_center()
	var cam := g.cam
	_touch(0, mid, true)
	for k in 6:
		_drag(0, mid + Vector2(-15 * k, 6 * k))
		await process_frame
	_touch(0, mid + Vector2(-75, 30), false)
	await process_frame
	_check(g.cam.distance_to(cam) > 40.0, "posun prstem hýbe mapou")
	_check(sc.pending_move.x < 0, "posun nic nevybral")
	# Dva prsty
	var z := g.zoom
	_touch(0, mid + Vector2(-30, 0), true)
	_touch(1, mid + Vector2(30, 0), true)
	for k in 6:
		_drag(0, mid + Vector2(-30 - 8 * k, 0))
		_drag(1, mid + Vector2(30 + 8 * k, 0))
		await process_frame
	_touch(0, mid + Vector2(-70, 0), false)
	_touch(1, mid + Vector2(70, 0), false)
	await process_frame
	_check(g.zoom > z * 1.5, "dva prsty přibližují")
	await _shot("pinch")
	# Celá mapa a zpět
	if g._fit_btn != null:
		await _tap_control(g._fit_btn)
		await _shot("whole")
		await _tap_control(g._fit_btn)
	await _wait(0.3)
	# Pohyb: klepnutí na pole, potvrzení tlačítkem
	var best := Vector2i(-1, -1)
	var pos := Creature.pos(cs.creature(me))
	for c in g.move_cells:
		var on_screen := g.get_global_rect().grow(-30).has_point(g.get_global_transform() * g.world_to_screen((Vector2(c) + Vector2(0.5, 0.5)) * GridView.CELL))
		if on_screen and cs.combat_state().creature_at(c) == "" and TacticalGrid.dist_cells(pos, c) in [1, 2] and g.door_at(g.world_to_screen((Vector2(c) + Vector2(0.5, 0.5)) * GridView.CELL)) == "":
			best = c
	_check(best.x >= 0, "je kam jít")
	if best.x >= 0:
		await _tap_cell(g, best)
		_check(sc.pending_move == best, "klepnutí vybralo pole")
		await _shot("move_bar")
		await _tap_text(sc._touch_bar, "Jít")
		await _wait(1.5)
		_check(Creature.pos(cs.creature(me)) != pos, "postava se pohnula")
	# Plošné kouzlo: zamířit, zrušit, znovu zamířit, seslat
	var area_spell := ""
	for entry in cs.creature(me).get("spells", []):
		var sid := str(entry.get("id", "")) if entry is Dictionary else str(entry)
		var sp: Dictionary = sc.eng.content.spell(str(sid))
		if str(sp.get("target", {}).get("mode", "")) == "area" and int(sp.get("level", 0)) == 1:
			area_spell = str(sid)
	print("plošné kouzlo: ", area_spell)
	if area_spell != "":
		sc._begin_spell(area_spell, 1, false)
		await _wait(0.3)
		await _shot("aim_hint")
		var aim := Creature.pos(cs.creature(me)) + Vector2i(1, 0)
		await _tap_cell(g, aim)
		_check(sc.mode == "spell" and sc.mode_data.get("aim") == aim, "první klepnutí jen zamíří")
		await _shot("aim")
		await _tap_text(sc._touch_bar, "Zrušit")
		_check(sc.mode == "", "Zrušit vrátí výchozí režim")
		sc._begin_spell(area_spell, 1, false)
		await _wait(0.2)
		await _tap_cell(g, aim)
		await _tap_text(sc._touch_bar, "Seslat")
		await _wait(1.0)
		await _shot("cast")
	for i in 20:
		if cs.prompt.is_empty() and sc._end_btn.visible:
			break
		await _wait(0.5)
	_check(sc._end_btn.visible, "Konec tahu je v horní liště")
	if sc._end_btn.visible:
		await _tap_control(sc._end_btn)
		await _wait(1.5)
		_check(cs.current_id() != me, "tah skončil")
	await _wait(1.0)
	await _shot("next")
	print("UI_PHONE_DONE chyb: ", fails)
	quit(0 if fails == 0 else 1)


func _check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "CHYBA ") + what)
	if not ok:
		fails += 1


func _find(type) -> Node:
	var todo: Array = [root]
	while not todo.is_empty():
		var n: Node = todo.pop_back()
		if is_instance_of(n, type):
			return n
		todo.append_array(n.get_children())
	return null


func _touch(i: int, at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = root.get_final_transform() * at
	e.pressed = down
	Input.parse_input_event(e)


func _drag(i: int, at: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i
	e.position = root.get_final_transform() * at
	Input.parse_input_event(e)


func _tap(at: Vector2) -> void:
	_touch(0, at, true)
	await process_frame
	await process_frame
	_touch(0, at, false)
	await _wait(0.25)


func _tap_cell(g: GridView, c: Vector2i) -> void:
	await _tap(g.get_global_transform() * g.world_to_screen((Vector2(c) + Vector2(0.5, 0.5)) * GridView.CELL))


func _tap_control(c: Control) -> void:
	await _tap(c.get_global_rect().get_center())


func _tap_text(under: Node, text: String) -> void:
	for b in under.find_children("*", "Button", true, false):
		if (b as Button).text == text and (b as Button).is_visible_in_tree():
			await _tap_control(b)
			return
	_check(false, "tlačítko „%s“" % text)


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	shots += 1
	root.get_texture().get_image().save_png(out_dir.path_join("%02d_%s.png" % [shots, name]))
