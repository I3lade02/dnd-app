# event_player.gd – fronta vizuálů: události se přehrávají v pořadí (pohyb tokenu po cestě, kostka, čísla
# zranění, bliknutí, „Vedle!“, otřes kamery při kritickém zásahu). Stav UI je vždy podle posledního snapshotu,
# animace logiku neblokují. Rychlost: 1×, 2×, vypnuto (0).
class_name EventPlayer
extends Node

signal banner(text: String)

var grid: GridView
var dice: DicePopup
var cs: ClientState
var speed: float = 1.0
var _queue: Array = []
var _busy := false


func enqueue(evs: Array) -> void:
	for e in evs:
		var t: String = e.get("type", "")
		if t == Exploration.TOKEN_MOVED:
			# Pohyb při průzkumu = stejná animace jako „moved“ v souboji.
			e = {"type": "moved", "data": {"creature_id": str(e.get("data", {}).get("token_id", "")), "path": e.get("data", {}).get("path", [])}}
			t = "moved"
		if t == "moved" or t == "forced_movement":
			var cid := str(e.get("data", {}).get("creature_id", ""))
			grid.animating[cid] = int(grid.animating.get(cid, 0)) + 1
		_queue.append(e)
	if not _busy:
		_run()


func clear() -> void:
	_queue.clear()
	grid.animating.clear()
	grid.sync_from_state()


func _wait(sec: float) -> void:
	if speed <= 0.0 or sec <= 0.0:
		return
	await get_tree().create_timer(sec / speed).timeout


func _run() -> void:
	_busy = true
	while _queue.size() > 0:
		var e: Dictionary = _queue.pop_front()
		await _play(e)
	_busy = false
	grid.sync_from_state()


func _set_vis(v: Vector2, cid: String) -> void:
	grid.vis_pos[cid] = v
	grid.queue_redraw()


func _done_moving(cid: String) -> void:
	var n := int(grid.animating.get(cid, 0)) - 1
	if n <= 0:
		grid.animating.erase(cid)
		var c := grid._cr(cid)
		if not c.is_empty():
			var p: Array = c.get("pos", [0, 0])
			grid.vis_pos[cid] = Vector2(p[0], p[1])
	else:
		grid.animating[cid] = n
	grid.queue_redraw()


func _play(e: Dictionary) -> void:
	var t: String = e.get("type", "")
	var d: Dictionary = e.get("data", {})
	match t:
		"moved":
			var cid := str(d.get("creature_id", ""))
			var pth: Array = d.get("path", [])
			if speed > 0.0 and grid.vis_pos.has(cid):
				for cell in pth:
					var target := Vector2(cell[0], cell[1])
					var tw := create_tween()
					tw.tween_method(_set_vis.bind(cid), grid.vis_pos[cid], target, 0.12 / speed)
					await tw.finished
			elif pth.size() > 0:
				var last: Array = pth[pth.size() - 1]
				grid.vis_pos[cid] = Vector2(last[0], last[1])
			_done_moving(cid)
		"forced_movement":
			var cid2 := str(d.get("creature_id", ""))
			var to: Array = d.get("to", [0, 0])
			if speed > 0.0 and grid.vis_pos.has(cid2):
				var tw2 := create_tween()
				tw2.tween_method(_set_vis.bind(cid2), grid.vis_pos[cid2], Vector2(to[0], to[1]), 0.2 / speed)
				await tw2.finished
			_done_moving(cid2)
		"roll":
			await _roll(e)
		"attack_resolved":
			if not bool(d.get("hit", false)):
				grid.float_text(str(d.get("target_id", "")), "Vedle!", Color(0.85, 0.85, 0.85))
				await _wait(0.25)
		"damage_applied":
			var tid := str(d.get("target_id", ""))
			var col: Color = UISkin.DAMAGE_COLORS.get(str(d.get("damage_type", "")), Color(1, 0.35, 0.3))
			grid.flash(tid)
			grid.float_text(tid, "-%d" % int(d.get("amount", 0)), col, bool(d.get("crit", false)))
			if bool(d.get("crit", false)):
				grid.cam_shake = 1.0
			await _wait(0.35)
		"healed":
			grid.float_text(str(d.get("target_id", "")), "+%d" % int(d.get("amount", 0)), UISkin.OK)
			await _wait(0.3)
		"temp_hp_set":
			grid.float_text(str(d.get("target_id", "")), "+%d dočasné" % int(d.get("temp", 0)), Color(0.6, 0.8, 1.0))
		"died":
			grid.float_text(str(d.get("creature_id", "")), "†", Color(0.9, 0.9, 0.9), true)
			await _wait(0.3)
		"dropped_to_zero":
			grid.float_text(str(d.get("creature_id", "")), "Padá!", UISkin.DANGER, true)
			await _wait(0.3)
		"condition_added":
			grid.float_text(str(d.get("target_id", "")), Conditions.label(str(d.get("condition", ""))), Color(1, 0.8, 0.4))
			await _wait(0.15)
		"spell_cast":
			grid.float_text(str(d.get("caster_id", "")), "* " + str(d.get("name", "")), Color(0.8, 0.65, 1.0))
			await _wait(0.3)
		"turn_started":
			banner.emit("Na tahu: %s" % EventFormat.name_of(cs, str(d.get("creature_id", ""))))
			await _wait(0.2)
		"round_started":
			banner.emit("Kolo %d" % int(d.get("round", 1)))
		"combat_started":
			banner.emit("Souboj začíná!")
			await _wait(0.4)
		"hidden_changed":
			if not bool(d.get("hidden", false)):
				grid.float_text(str(d.get("creature_id", "")), "!", UISkin.ACCENT, true)
		Campaign.ROLL_REQUEST_RESULT:
			if speed > 0.0:
				var txt := "%s%d = %d" % ["+" if int(d.get("bonus", 0)) >= 0 else "", int(d.get("bonus", 0)), int(d.get("total", 0))]
				if d.has("dc"):
					txt += " vs DC %d" % int(d["dc"])
				if d.has("success"):
					txt += "  »  " + ("úspěch" if bool(d["success"]) else "neúspěch")
				dice.show_roll("%s: %s" % [str(d.get("char_name", "")), RollRequest.label_of(str(d.get("kind", "")), str(d.get("key", "")))],
					20, d.get("results", []), int(d.get("kept", 0)), txt, speed)
				await get_tree().create_timer(dice.duration()).timeout
		Campaign.HIDDEN_ROLL:
			if speed > 0.0:
				dice.show_roll("DM hází za plentou", 20, [], int(d.get("total", 0)) if d.has("total") else -1,
					("%s = %d" % [str(d.get("dice", "")), int(d["total"])]) if d.has("total") else "", speed)
				await get_tree().create_timer(dice.duration()).timeout


func _roll(e: Dictionary) -> void:
	var d: Dictionary = e.get("data", {})
	var kind := str(d.get("kind", ""))
	if bool(d.get("hidden", false)) and not d.has("total"):
		var who := str(d.get("roller_id", ""))
		if who != "" and grid.vis_pos.has(who):
			grid.float_text(who, "?", Color(0.8, 0.8, 0.8))
		return
	if kind in ["damage", "heal", "initiative", "other"] or speed <= 0.0:
		return
	var res: Array = d.get("results", [])
	if res.is_empty():
		return
	var kept: Array = d.get("kept", [res[0]])
	var nat := int(kept[0]) if kept.size() > 0 else int(res[0])
	var mod := int(d.get("modifier", 0)) + int(d.get("bless", 0))
	var total := int(d.get("total", nat + mod))
	var text := "%s%d = %d" % ["+" if mod >= 0 else "", mod, total]
	var title := "%s: %s" % [EventFormat.name_of(cs, str(d.get("roller_id", ""))), EventFormat.ROLL_KIND.get(kind, kind)]
	if str(d.get("label", "")) != "":
		title += " (%s)" % str(d["label"])
	match kind:
		"attack":
			if d.has("ac"):
				text += " proti AC %d" % int(d["ac"])
			var res_ev := _find_next("attack_resolved", str(e.get("group", "")))
			if not res_ev.is_empty():
				var rd: Dictionary = res_ev["data"]
				text += "  »  " + ("KRITICKÝ ZÁSAH!" if bool(rd.get("crit", false)) else ("ZÁSAH" if bool(rd.get("hit", false)) else "VEDLE"))
		"save", "check", "death_save":
			var sv := _find_next("save_resolved" if kind == "save" else "check_resolved", str(e.get("group", "")))
			if kind == "death_save":
				text += "  »  " + ("úspěch" if total >= 10 else "neúspěch")
			elif not sv.is_empty() and sv["data"].get("success") != null:
				if sv["data"].has("dc"):
					text += " vs DC %d" % int(sv["data"]["dc"])
				text += "  »  " + ("úspěch" if bool(sv["data"]["success"]) else "neúspěch")
	var adv := str(d.get("adv", "none"))
	if adv == "adv":
		title += " – výhoda"
	elif adv == "dis":
		title += " – nevýhoda"
	dice.show_roll(title, 20, res, nat, text, speed)
	await get_tree().create_timer(dice.duration()).timeout


func _find_next(type: String, group: String) -> Dictionary:
	for e in _queue:
		if e.get("type", "") == type and str(e.get("group", "")) == group:
			return e
	return {}
