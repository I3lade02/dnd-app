# event_player.gd – fronta vizuálů: události se přehrávají v pořadí (pohyb tokenu po cestě, kostky, výpad
# útočníka / střela, čísla zranění, bliknutí, jiskry, „Vedle!“ s úhybem, otřes kamery a záblesk při kritickém
# zásahu, zešednutí a zmenšení při smrti, generované zvuky). Stav UI je vždy podle posledního snapshotu,
# animace logiku neblokují. Rychlost (Juice): 1×, 2×, vypnuto (0) – vypnuto = okamžitý stav a zvuky.
class_name EventPlayer
extends Node

signal banner(text: String)

var grid: GridView
var dice: DicePopup
var cs: ClientState
var speed: float:                 # rychlost animací z nastavení (Juice): 1, 2, 0 = vypnuto
	get:
		return Juice.speed()
var _queue: Array = []
var _timeline: Tween


func _ready() -> void:
	cs.live_events.connect(enqueue)
	cs.snapshot_received.connect(clear)
	if Juice.inst != null:
		Juice.inst.settings_changed.connect(_settings_changed)


func _settings_changed() -> void:
	if speed <= 0.0:
		clear()
	elif _timeline != null:
		_timeline.set_speed_scale(speed)


func enqueue(evs: Array) -> void:
	for e in evs:
		var t: String = e.get("type", "")
		var d: Dictionary = e.get("data", {})
		if t in [EventTypes.UNDO, EventTypes.COMBAT_ENDED, EventTypes.COMBAT_STARTED]:
			clear()
		if t == Exploration.TOKEN_MOVED:
			t = EventTypes.MOVED
			d = {"creature_id": d.get("token_id", ""), "path": d.get("path", [])}
			e = {"type": t, "data": d}
		var cid := str(d.get("creature_id", ""))
		if speed > 0.0 and grid.vis_pos.has(cid):
			if t in [EventTypes.MOVED, EventTypes.FORCED_MOVEMENT, EventTypes.RIDE_ENDED]:
				grid.animating[cid] = int(grid.animating.get(cid, 0)) + 1
			elif t == EventTypes.DIED:
				grid.pending_deaths[cid] = true
		_queue.append(e)
	_run()


func clear() -> void:
	_queue.clear()
	if _timeline != null:
		_timeline.kill()
		_timeline = null
	dice.cancel()
	grid.clear_fx()
	grid.sync_from_state()


# Každá událost má nejvýš jeden Tween svázaný s přehrávačem. Lze ho zrychlit
# i zrušit uprostřed pohybu nebo hodu bez čekání na nedokončené korutiny.
func _sequence() -> Tween:
	if _timeline == null:
		_timeline = create_tween().set_speed_scale(speed)
		_timeline.finished.connect(_advance)
	return _timeline


func _advance() -> void:
	_timeline = null
	_run()


func _wait(sec: float) -> void:
	if speed > 0.0:
		_sequence().tween_interval(sec)


func _run() -> void:
	while _timeline == null and not _queue.is_empty():
		_play(_queue.pop_front())


func _set_vis(v: Vector2, cid: String) -> void:
	if grid.vis_pos.has(cid):
		grid.vis_pos[cid] = v
		grid.queue_redraw()


func _done_moving(cid: String) -> void:
	var n := int(grid.animating.get(cid, 0)) - 1
	if n <= 0:
		grid.animating.erase(cid)
		grid.sync_from_state()
	else:
		grid.animating[cid] = n


func _move(cid: String, path: Array, forced: bool) -> void:
	if not grid.animating.has(cid):
		return
	if not grid.vis_pos.has(cid) or path.is_empty():
		_done_moving(cid)
		return
	var tw := _sequence().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var pos: Vector2 = grid.vis_pos[cid]
	for i in path.size():
		var target := Vector2(path[i][0], path[i][1])
		if not forced and i % 2 == 0:
			tw.tween_callback(Juice.play.bind("step", randf_range(0.85, 1.15), -6.0))
		tw.tween_method(_set_vis.bind(cid), pos, target, 0.2 if forced else 0.12)
		pos = target
	tw.tween_callback(_done_moving.bind(cid))


func _attack(d: Dictionary) -> void:
	var aid := str(d.get("attacker_id", ""))
	var tid := str(d.get("target_id", ""))
	if speed > 0.0 and grid.vis_pos.has(aid) and grid.vis_pos.has(tid) and aid != tid:
		if str(d.get("kind", "melee")) in ["melee", "melee_weapon"]:
			grid.lunge(aid, tid)
			_wait(0.14)
		else:
			var magic := str(d.get("source", "")) == "spell"
			grid.bolt(aid, tid, Color(0.8, 0.6, 1.0) if magic else Color(0.85, 0.75, 0.55), 0.22, 3.0 if magic else 2.0)
			Juice.play("miss", 1.6, -8.0)
			_wait(0.22)
	if not bool(d.get("hit", false)):
		if speed > 0.0:
			_sequence().tween_callback(_miss.bind(aid, tid, bool(d.get("shielded", false))))
			_wait(0.25)
		else:
			Juice.play("miss")


func _miss(aid: String, tid: String, shielded: bool) -> void:
	if not grid.vis_pos.has(tid):
		return
	if shielded:
		grid.ring(tid, Color(0.6, 0.8, 1.0), 0.9)
	elif grid.vis_pos.has(aid):
		grid.dodge(tid, aid)
	grid.float_text(tid, "Shield" if shielded else tr("Vedle!"), Color(0.85, 0.85, 0.85))
	Juice.play("miss", randf_range(0.9, 1.1))


func _play(e: Dictionary) -> void:
	var t: String = e.get("type", "")
	var d: Dictionary = e.get("data", {})
	match t:
		"moved":
			_move(str(d["creature_id"]), d.get("path", []), false)
		"forced_movement", "ride_ended":
			_move(str(d["creature_id"]), [d["to"]], true)
		"roll":
			_roll(e)
		"attack_resolved":
			_attack(d)
		"damage_applied":
			var tid := str(d.get("target_id", ""))
			var crit := bool(d.get("crit", false))
			var col: Color = UISkin.DAMAGE_COLORS.get(str(d.get("damage_type", "")), Color(1, 0.35, 0.3))
			var amount := int(d.get("amount", 0))
			grid.float_text(tid, "-%d" % amount, col, crit or amount >= 15)
			if speed > 0.0 and grid.vis_pos.has(tid):
				grid.flash(tid)
				if crit:
					grid.cam_shake = 1.0
					grid.screen_flash = 1.0
				grid.burst(tid, col.lightened(0.2), 18 if crit else 10, 260.0 if crit else 200.0, 420.0, str(d.get("source_id", "")))
			if crit:
				Juice.play("crit")
			else:
				Juice.play("hit", randf_range(0.9, 1.1))
			_wait(0.35)
		"healed":
			var hid := str(d.get("target_id", ""))
			grid.float_text(hid, "+%d" % int(d.get("amount", 0)), UISkin.OK)
			if speed > 0.0:
				grid.sparkle(hid, Color(0.5, 1.0, 0.6))
				grid.ring(hid, Color(0.5, 1.0, 0.6, 0.8), 0.9, 0.5)
			Juice.play("heal")
			_wait(0.3)
		"temp_hp_set":
			grid.float_text(str(d.get("target_id", "")), tr("+%d dočasné") % int(d.get("temp", 0)), Color(0.6, 0.8, 1.0))
		"died":
			var did := str(d.get("creature_id", ""))
			grid.float_text(did, "†", Color(0.9, 0.9, 0.9), true)
			grid.pending_deaths.erase(did)
			if speed > 0.0 and grid.vis_pos.has(did):
				grid.die_anim(did)
			Juice.play("death")
			_wait(0.3)
		"dropped_to_zero":
			var zid := str(d.get("creature_id", ""))
			grid.float_text(zid, tr("Padá!"), UISkin.DANGER, true)
			if speed > 0.0:
				grid.ring(zid, Color(1, 0.3, 0.25), 1.0)
			Juice.play("death", 1.25, -3.0)
			_wait(0.3)
		"condition_added":
			grid.float_text(str(d.get("target_id", "")), Conditions.label(str(d.get("condition", ""))), Color(1, 0.8, 0.4))
			if speed > 0.0:
				grid.ring(str(d.get("target_id", "")), Color(1, 0.8, 0.4, 0.8), 0.8, 0.35)
			_wait(0.15)
		"spell_cast":
			var caster := str(d.get("caster_id", ""))
			var scol := Color(0.8, 0.65, 1.0)
			grid.float_text(caster, "* " + str(d.get("name", "")), scol)
			Juice.play("spell", randf_range(0.95, 1.05))
			if speed > 0.0 and grid.vis_pos.has(caster):
				grid.ring(caster, scol, 1.1)
				grid.sparkle(caster, scol, 8)
				var area: Array = d.get("area", []) if d.get("area", []) is Array else []
				if area.size() > 0:
					grid.area_flash(area, Color(1.0, 0.55, 0.2), 0.6)
				elif not bool(d.get("reaction", false)) and not bool(d.get("attack_roll", false)):
					var counts := {}
					for target in d.get("targets", []):
						counts[target] = int(counts.get(target, 0)) + 1
					for target in counts:
						if str(target) == caster or not grid.vis_pos.has(target):
							continue
						var n := int(counts[target])
						for i in n:
							grid.bolt(caster, str(target), scol, 0.25, 3.0, (i - (n - 1) * 0.5) * 0.55)
			_wait(0.3)
		"turn_started":
			var who := str(d.get("creature_id", ""))
			banner.emit(tr("Na tahu: %s") % EventFormat.name_of(cs, who))
			if cs != null and cs.my_creature_ids().has(who):
				Juice.play("turn")
				if speed > 0.0:
					grid.ring(who, UISkin.ACCENT, 1.0, 0.6)
			_wait(0.2)
		"round_started":
			banner.emit(tr("Kolo %d") % int(d.get("round", 1)))
		"combat_started":
			banner.emit(tr("Souboj začíná!"))
			_wait(0.4)
		"hidden_changed":
			if not bool(d.get("hidden", false)):
				grid.float_text(str(d.get("creature_id", "")), "!", UISkin.ACCENT, true)
		Campaign.ROLL_REQUEST_RESULT:
			if speed > 0.0:
				var txt := "%s = %d" % [Ability.fmt_mod(int(d.get("bonus", 0))), int(d.get("total", 0))]
				if d.has("dc"):
					txt += " vs DC %d" % int(d["dc"])
				if d.has("success"):
					txt += "  »  " + (tr("úspěch") if bool(d["success"]) else tr("neúspěch"))
				dice.show_roll("%s: %s" % [str(d.get("char_name", "")), RollRequest.label_of(str(d.get("kind", "")), str(d.get("key", "")))],
					20, d.get("results", []), int(d.get("kept", 0)), txt)
				_wait(dice.duration())
		Campaign.CHAT_ROLL:
			if speed > 0.0:
				_roll_multi(d, "chat")
		Campaign.HIDDEN_ROLL:
			if speed > 0.0 and d.has("total"):
				_roll_multi(d, "hidden")


func _roll(e: Dictionary) -> void:
	var d: Dictionary = e.get("data", {})
	var kind := str(d.get("kind", ""))
	if bool(d.get("hidden", false)) and not d.has("total"):
		var who := str(d.get("roller_id", ""))
		if who != "" and grid.vis_pos.has(who):
			grid.float_text(who, "?", Color(0.8, 0.8, 0.8))
		return
	if speed <= 0.0:
		return
	var res: Array = d.get("results", [])
	if res.is_empty():
		return
	if kind == "damage" or kind == "heal":
		_roll_multi(d, kind)
		return
	if kind in ["initiative", "other"]:
		return
	var kept: Array = d.get("kept", [res[0]])
	var nat := int(kept[0]) if kept.size() > 0 else int(res[0])
	var adv := str(d.get("adv", "none"))
	# Bless a Guidance přidávají k výsledkům d4. Luck může změnit ponechanou d20.
	var d20s := res.slice(0, Dice.d20_count(adv))
	var mod := int(d.get("modifier", 0))
	var extra := int(d.get("bless", 0)) + int(d.get("bonus_dice", 0))
	var total := int(d.get("total", nat + mod + extra))
	var text := Ability.fmt_mod(mod)
	if extra > 0:
		text += " +%d (%s)" % [extra, "Bless" if int(d.get("bless", 0)) > 0 else "Guidance"]
	text += " = %d" % total
	var title := "%s: %s" % [EventFormat.name_of(cs, str(d.get("roller_id", ""))), EventFormat.ROLL_KIND.get(kind, kind)]
	if str(d.get("label", "")) != "":
		title += " (%s)" % str(d["label"])
	match kind:
		"attack":
			if d.has("ac"):
				text += tr(" proti AC %d") % int(d["ac"])
			var res_ev := _find_next("attack_resolved", str(e.get("group", "")))
			if not res_ev.is_empty():
				var rd: Dictionary = res_ev["data"]
				text += "  »  " + (tr("KRITICKÝ ZÁSAH!") if bool(rd.get("crit", false)) else (tr("ZÁSAH") if bool(rd.get("hit", false)) else tr("VEDLE")))
		"save", "check", "death_save":
			var sv := _find_next("save_resolved" if kind == "save" else "check_resolved", str(e.get("group", "")))
			if kind == "death_save":
				text += "  »  " + (tr("úspěch") if total >= 10 else tr("neúspěch"))
			elif not sv.is_empty() and sv["data"].get("success") != null:
				if sv["data"].has("dc"):
					text += " vs DC %d" % int(sv["data"]["dc"])
				text += "  »  " + (tr("úspěch") if bool(sv["data"]["success"]) else tr("neúspěch"))
	if not d20s.has(nat):
		d20s.append(nat)
		title += tr(" – přehoz")
	if adv == "adv":
		title += tr(" – výhoda")
	elif adv == "dis":
		title += tr(" – nevýhoda")
	dice.show_roll(title, 20, d20s, nat, text)
	_wait(dice.duration())


func _roll_multi(d: Dictionary, kind: String) -> void:
	# Hod zranění / léčení: řada menších kostek (strany podle částí hodu), krátce.
	var sides: Array = []
	var vals: Array = []
	var crit := bool(d.get("crit", false))
	var parts: Array = d.get("parts", []) if d.get("parts", []) is Array else []
	if parts.size() > 0:
		for p in parts:
			var sl := Dice.sides_list(str(p.get("dice", "")), crit)
			var rv: Array = p.get("results", [])
			for i in mini(sl.size(), rv.size()):
				sides.append(sl[i])
				vals.append(rv[i])
	else:
		sides = d["sides"] if d.has("sides") else Dice.sides_list(str(d.get("dice", "")))
		vals = d.get("results", [])
	if vals.is_empty() or vals.size() > 24 or sides.size() != vals.size():
		return
	var total := int(d.get("total", 0))
	var label := str(d.get("label", ""))
	var title := "%s: %s" % [EventFormat.name_of(cs, str(d.get("roller_id", ""))), tr("léčení") if kind == "heal" else tr("zranění")]
	if kind == "hidden":
		title = tr("DM hází za plentou")
	elif kind == "chat":
		title = str(d.get("from_name", ""))
	if label != "":
		title += " (%s)" % label
	var expr := str(d.get("dice", ""))
	var mod := int(d.get("modifier", 0))
	if mod != 0:
		expr += Ability.fmt_mod(mod)
	var text := "%s = %d" % [expr, total]
	if crit:
		text += tr("  (kritický zásah)")
	var tint := Color(0.16, 0.36, 0.22) if kind == "heal" else Color(0.38, 0.14, 0.14)
	if kind == "hidden" and sides == [20]:
		dice.show_roll(title, 20, vals, int(vals[0]), text)
	else:
		dice.show_multi(title, sides, vals, text, Color(0.21, 0.19, 0.34) if kind == "hidden" or kind == "chat" else tint)
	_wait(dice.duration())


func _find_next(type: String, group: String) -> Dictionary:
	for e in _queue:
		if e.get("type", "") == type and str(e.get("group", "")) == group:
			return e
	return {}
