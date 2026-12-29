# action_panel.gd – panel Akce / Bonusová akce / Reakce / Pohyb pro tvora na tahu. Tlačítka se ověřují lokálně
# (RulesEngine.validate na kopii stavu) – nedostupné jsou zašedlé s důvodem v tooltipu. Server ověřuje znovu.
class_name ActionPanel
extends VBoxContainer

signal begin_attack(attack_id: String, mode: String, variant: String, extra: Dictionary)
signal begin_spell(spell_id: String, slot: int, free: bool, repeat: bool)
signal begin_help
signal begin_class(action: Dictionary, targets: Array)
signal do_action(action: Dictionary)
signal act_as(cid: String)          # přepnout ovládání mezi jezdcem a jeho ořem

var cs: ClientState
var eng: RulesEngine
var actor_id := ""
var slot_pref := 0       # 0 = nejnižší volný slot, jinak chtěný kruh
var riders_on: Array = [] # zapnuté volby „při zásahu“ (Divine Smite, Stunning Strike…)
var metamagic := ""      # metamagie pro příští kouzlo
var empowered := false   # Empowered Spell jde i k jiné metamagii
var _riders_for := ""


func _ready() -> void:
	add_theme_constant_override("separation", 5)


func _user_ctx() -> Dictionary:
	return {"user_id": cs.user_id(), "is_dm": cs.is_dm()}


func _valid(st: CombatState, action: Dictionary) -> String:
	var v := eng.validate(st, _user_ctx(), actor_id, action)
	return "" if v["ok"] else str(v["reason"])


func _section(title: String) -> void:
	var l := UITheme.subhead(title)
	add_child(l)


func _attack_btn(g: GridContainer, st: CombatState, label: String, action: Dictionary, tip: String = "") -> void:
	var a := action.duplicate()
	var id := str(a.get("attack_id", ""))
	g.add_child(_btn(label, first_reason(st, a), func(): begin_attack.emit(id, str(a.get("mode", "main")), str(a.get("variant", "damage")), {}), tip))


func _riders(c: Dictionary) -> void:
	# Volby „při zásahu“ se zapínají předem; platí se až při zásahu a nevyužité zůstávají zapnuté.
	if _riders_for != actor_id:
		riders_on = []
		metamagic = ""
		empowered = false
		_riders_for = actor_id
	var known := Riders.known(c)
	riders_on = riders_on.filter(func(r): return known.has(r))
	if known.is_empty():
		return
	var row := HFlowContainer.new()
	row.add_child(UITheme.label("Při zásahu:", 13, UISkin.TEXT_DIM))
	for r in known:
		var why := Riders.block(eng, cs.combat_state(), c, r)
		var chip := UITheme.chip(str(Riders.NAMES[r]), riders_on.has(r), func(on):
			if on and not riders_on.has(r):
				riders_on.append(r)
			elif not on:
				riders_on.erase(r), str(Riders.DESC[r]) + ("\n(Teď nejde: %s)" % why if why != "" else ""))
		chip.add_theme_font_size_override("font_size", 13)
		row.add_child(chip)
	add_child(row)


func _slot_row(slots: Dictionary) -> void:
	# Kruh slotu pro sesílání: „auto“ = nejnižší volný.
	var row := HFlowContainer.new()
	var keys: Array = slots.keys()
	keys.sort()
	if keys.size() > 1:
		row.add_child(UITheme.chip("auto", slot_pref == 0, func(_v):
			slot_pref = 0
			rebuild(), "Nejnižší volný slot"))
	for k in keys:
		var L := int(k)
		var chip := UITheme.chip("%s. kruh %d/%d" % [k, int(slots[k].get("current", 0)), int(slots[k].get("max", 0))], slot_pref == L and keys.size() > 1, func(_v):
			slot_pref = 0 if slot_pref == L else L
			rebuild(), "Sesílat slotem %d. kruhu (kde to jde)" % L)
		chip.disabled = keys.size() < 2
		chip.add_theme_font_size_override("font_size", 13)
		row.add_child(chip)
	add_child(row)


func _metamagic_row(c: Dictionary) -> void:
	var opts: Array = MagicAction.METAMAGIC.keys().filter(func(m): return Creature.has_feature(c, "metamagic_" + m))
	var emp := Creature.has_feature(c, "metamagic_empowered")
	if opts.is_empty() and not emp:
		return
	var pts: Dictionary = c.get("resources", {}).get("sorcery_points", {})
	var row := HFlowContainer.new()
	row.add_child(UITheme.label("Metamagic (%d/%d bodů):" % [int(pts.get("current", 0)), int(pts.get("max", 0))], 13, UISkin.TEXT_DIM))
	for m in opts:
		var on_now := MagicAction.has_mm(metamagic, m)
		var chip := UITheme.chip("%s (%d)" % [str(m).capitalize(), int(MagicAction.METAMAGIC[m])], on_now, func(on):
			var l: Array = Array(metamagic.split("+", false)).filter(func(x): return x != m)
			if on:
				l = l.slice(maxi(0, l.size() + 1 - MagicAction.mm_limit(c))) + [m]      # Sorcery Incarnate: vejdou se dvě
			metamagic = "+".join(l)
			rebuild(), "Použije se na příští kouzlo")
		chip.disabled = not on_now and int(pts.get("current", 0)) < int(MagicAction.METAMAGIC[m]) + (MagicAction.mm_cost(metamagic) if MagicAction.mm_limit(c) > 1 else 0)
		chip.add_theme_font_size_override("font_size", 13)
		row.add_child(chip)
	if emp:
		var ec := UITheme.chip("Empowered (1)", empowered, func(on):
			empowered = on
			rebuild(), "Nízké kostky zranění příštího kouzla se hodí znovu. Bod se utratí, jen když je co přehodit.")
		ec.disabled = int(pts.get("current", 0)) < 1 + MagicAction.mm_cost(metamagic)
		ec.add_theme_font_size_override("font_size", 13)
		row.add_child(ec)
	add_child(row)


func _class_button(st: CombatState, c: Dictionary, t: String) -> Button:
	# Akce povolání / druhu; s cílem → vyber na mapě, Wild Shape → nabídka podob.
	var d: Dictionary = ClassActions.DEFS[t]
	var tag := ""
	if str(d.get("res", "")) != "":
		var r: Dictionary = c.get("resources", {}).get(str(d["res"]), {})
		tag = " [%d/%d]" % [int(r.get("current", 0)), int(r.get("max", 0))]
	var act := {"type": t}
	var probe := {"type": t, "_cost_only": true}
	var targets: Array = []
	var reason := _valid(st, probe)
	if reason == "" and str(d.get("target", "")) != "":
		targets = targets_for(st, act)
		if targets.is_empty():
			reason = "Žádný vhodný cíl v dosahu."
	var b := _btn(str(d["name"]) + tag, reason, func(): pass, str(d.get("tip", "")))
	if t == "wild_shape":
		b.pressed.connect(func():
			var m := PopupMenu.new()
			var forms := ClassActions.wild_forms(eng.content, int(c.get("level", 1)))
			for i in forms.size():
				m.add_item("%s (CR %s, AC %d)" % [str(forms[i]["name"]), str(forms[i].get("cr", "0")), int(forms[i].get("ac", 10))], i)
			m.id_pressed.connect(func(i): do_action.emit({"type": t, "form": str(forms[i]["id"])}))
			m.popup_hide.connect(m.queue_free)
			add_child(m)
			m.popup(Rect2i(get_global_mouse_position(), Vector2i(10, 10))))
	elif t == "points_to_slot":
		b.pressed.connect(func():
			var m2 := PopupMenu.new()
			for k in ClassActions.slot_options(c):
				m2.add_item("Slot %d. kruhu za %d bodů" % [k, int(ClassActions.SLOT_COST[k][0])], k)
			m2.id_pressed.connect(func(k): do_action.emit({"type": t, "slot_level": k}))
			m2.popup_hide.connect(m2.queue_free)
			add_child(m2)
			m2.popup(Rect2i(get_global_mouse_position(), Vector2i(10, 10))))
	elif str(d.get("target", "")) != "":
		b.pressed.connect(func(): begin_class.emit(act, targets))
	else:
		b.pressed.connect(func(): do_action.emit(act))
	return b


func _btn(text: String, reason: String, cb: Callable, tip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 14)
	b.disabled = reason != ""
	b.tooltip_text = reason if reason != "" else tip
	b.pressed.connect(cb)
	return b


func _grid() -> GridContainer:
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	add_child(g)
	return g


func targets_for(st: CombatState, action: Dictionary, key: String = "target_id") -> Array:
	# Platné cíle pro akci (tvorové, pro které validace projde).
	var out: Array = []
	for c in st.creatures():
		if Creature.is_dead(c):
			continue
		var a := action.duplicate(true)
		if key == "targets":
			a["targets"] = [c["id"]]
		else:
			a[key] = c["id"]
		if _valid(st, a) == "":
			out.append(c["id"])
	# Nepřátelé napřed (útočit na spojence pravidla dovolují, ale je to výjimka).
	var actor := st.creature(actor_id)
	out.sort_custom(func(x, y): return int(Creature.is_hostile(actor, st.creature(x))) > int(Creature.is_hostile(actor, st.creature(y))))
	return out


func first_reason(st: CombatState, action: Dictionary, key: String = "target_id") -> String:
	var reason := "Žádný cíl v dosahu."
	var best := 99999
	var actor := st.creature(actor_id)
	for c in st.creatures():
		if Creature.is_dead(c) or c["id"] == actor_id:
			continue
		var a := action.duplicate(true)
		if key == "targets":
			a["targets"] = [c["id"]]
		else:
			a[key] = c["id"]
		var r := _valid(st, a)
		if r == "":
			return ""
		var dist := st.gap_ft(actor, c)
		if Creature.is_hostile(actor, c) and dist < best:
			best = dist
			reason = r
	return reason


func _attacks(st: CombatState, c: Dictionary, turn: Dictionary) -> void:
	_section("Útoky")
	_riders(c)
	var g := _grid()
	for a in c.get("attacks", []):
		if a.has("requires_effect") and not Creature.has_effect(c, str(a["requires_effect"])):
			continue
		var act := {"type": "attack", "attack_id": a["id"]}
		var reason := first_reason(st, act)
		var dmg := ""
		for p in a.get("damage", []):
			dmg += "%s%s " % [str(p.get("dice", "")), ("+%d" % int(p.get("bonus", 0))) if int(p.get("bonus", 0)) > 0 else ""]
		var label := "%s %s" % [str(a.get("name", a["id"])), Ability.fmt_mod(int(a.get("to_hit", 0)))]
		g.add_child(_btn(label, reason, func(): begin_attack.emit(a["id"], "main", "damage", {}), "%s – %s" % [dmg.strip_edges(), a.get("kind", "")]))
		if a.get("properties", []).has("light") and a.get("kind", "") == "melee":
			var off := {"type": "attack", "attack_id": a["id"], "mode": "offhand"}
			var r2 := first_reason(st, off)
			if r2 == "" or int(turn.get("bonus", 0)) > 0:
				g.add_child(_btn("%s (druhá ruka)" % str(a.get("name", "")), r2, func(): begin_attack.emit(a["id"], "offhand", "damage", {}), "Útok lehkou zbraní bonusovou akcí"))
	var cl = eng.flag_value(st, actor_id, "cleave_ready", {})
	if cl is Dictionary and not cl.is_empty():
		var clv := {"type": "attack", "mode": "cleave"}
		g.add_child(_btn("Cleave (2. cíl)", first_reason(st, clv), func(): begin_attack.emit(str(cl.get("attack_id", "")), "cleave", "damage", {})))
	var hb = eng.flag_value(st, actor_id, "horde_ready", {})
	if hb is Dictionary and not hb.is_empty() and not eng.flag(st, actor_id, "horde_used"):
		_attack_btn(g, st, "Horde Breaker", {"type": "attack", "mode": "horde", "attack_id": str(hb.get("attack_id", ""))}, "Stejnou zbraní jiný tvor do 5 stop od prvního cíle")
	if bool(c.get("martial", false)):
		_attack_btn(g, st, "Úder (bonus)", {"type": "attack", "attack_id": "unarmed", "mode": "martial"}, "Martial Arts: úder beze zbraně bonusovou akcí")
		if Creature.has_feature(c, "monks_focus"):
			var left := int(eng.flag_value(st, actor_id, "flurry_left", 0))
			_attack_btn(g, st, "Flurry of Blows" + (" (ještě %d)" % left if left > 0 else ""), {"type": "attack", "attack_id": "unarmed", "mode": "flurry"},
				"%d údery bonusovou akcí za 1 Focus (%d/%d)" % [3 if Creature.has_feature(c, "heightened_focus") else 2, int(c.get("resources", {}).get("focus", {}).get("current", 0)), int(c.get("resources", {}).get("focus", {}).get("max", 0))])
	if int(turn.get("haste", 0)) > 0:
		for ha in c.get("attacks", []):
			if not bool(ha.get("cast_action", false)) and str(ha.get("kind", "")) == str(c["attacks"][0].get("kind", "")):
				_attack_btn(g, st, "Haste: %s" % str(ha.get("name", "")), {"type": "attack", "attack_id": ha["id"], "mode": "haste"}, "Jeden útok navíc z kouzla Haste")
				break
	g.add_child(_btn("Úder pěstí", first_reason(st, {"type": "attack", "attack_id": "unarmed"}), func(): begin_attack.emit("unarmed", "main", "damage", {})))
	g.add_child(_btn("Chvat (grapple)", first_reason(st, {"type": "attack", "variant": "grapple"}), func(): begin_attack.emit("unarmed", "main", "grapple", {})))
	g.add_child(_btn("Odstrčit", first_reason(st, {"type": "attack", "variant": "shove", "shove": "push"}), func(): begin_attack.emit("unarmed", "main", "shove", {"shove": "push"})))
	g.add_child(_btn("Srazit k zemi", first_reason(st, {"type": "attack", "variant": "shove", "shove": "prone"}), func(): begin_attack.emit("unarmed", "main", "shove", {"shove": "prone"})))


func rebuild() -> void:
	UITheme.clear(self)
	if cs == null or actor_id == "":
		return
	var st := cs.combat_state()
	var c := st.creature(actor_id)
	if c.is_empty():
		return
	var turn: Dictionary = c.get("turn", {})
	var mine_turn := st.acts_now(actor_id)
	var head := UITheme.label(("Tah: %s" if mine_turn else "%s") % str(c.get("name", "")), 18, UISkin.ACCENT)
	add_child(head)
	# Zdroje tahu
	var res := "Akce %s   Bonus %s   Reakce %s" % [_dot(int(turn.get("action", 0))), _dot(int(turn.get("bonus", 0))), _dot(int(turn.get("reaction", 0)))]
	add_child(UITheme.label(res, 14))
	var ml := int(turn.get("move_left", 0))
	add_child(UITheme.label("Pohyb: %d / %d ft%s" % [ml, int(turn.get("move_total", Creature.current_speed(c))),
		"  (útoky: %d)" % int(turn.get("attacks_left", 0)) if int(turn.get("attacks_left", 0)) > 0 else ""], 14))
	if Creature.is_down(c):
		add_child(UITheme.label("V bezvědomí – na začátku tahu se hází záchrana před smrtí.", 14, UISkin.DANGER))
	if not mine_turn:
		add_child(UITheme.label("Teď není na tahu.", 13, UISkin.TEXT_DIM))
		return
	if _ride(st, c):
		return
	if Creature.has_feature(c, "no_attacks"):
		add_child(UITheme.label("Familiár neútočí. Může pomoct (Help), odběhnout nebo se schovat.", 13, UISkin.TEXT_DIM))
	else:
		_attacks(st, c, turn)
	# Kouzla
	var is_item := func(s) -> bool: return str(s).begins_with("item:") or str(s).begins_with("scroll:")
	_items(st, c, c.get("spells", []).filter(is_item))
	var spells: Array = c.get("spells", []).filter(func(s): return not is_item.call(s))
	if spells.size() > 0:
		_section("Kouzla")
		var slots: Dictionary = c.get("slots", {})
		if not slots.is_empty():
			_slot_row(slots)
		_metamagic_row(c)
		var g2 := _grid()
		var shown: Array = spells.filter(func(s): return _castable_in_combat(eng.content.spell(s)))
		# Podle kruhu; kouzla, jejichž účinek řeší DM, až na konec.
		var rank := func(s) -> int: return int(eng.content.spell(s).get("level", 0)) + (100 if bool(eng.content.spell(s).get("utility", false)) else 0)
		shown.sort_custom(func(x, y): return rank.call(x) < rank.call(y))
		for sid in shown:
			var sp: Dictionary = eng.content.spell(sid)
			var lvl := int(sp.get("level", 0))
			var slot := _slot_for(c, lvl)
			var act2 := {"type": "cast", "spell_id": sid, "slot_level": slot}
			if metamagic != "":
				act2["metamagic"] = metamagic
			if empowered:
				act2["empowered"] = true
			var mode := str(sp.get("target", {}).get("mode", "creature"))
			var reason2 := ""
			if mode == "creature":
				reason2 = first_reason(st, act2, "targets")
				if reason2 != "":
					var self_act := act2.duplicate()
					self_act["targets"] = [actor_id]
					if _valid(st, self_act) == "":
						reason2 = ""
			elif mode == "area" or mode == "point":
				# Bod/oblast se vybírá až na mapě – tlačítko hlídá jen akci, slot a zdroje.
				var a3 := act2.duplicate()
				a3["_cost_only"] = true
				reason2 = _valid(st, a3)
			else:
				reason2 = _valid(st, act2)
			var nm := str(sp.get("name", sid))
			var tag := (" ·" if bool(sp.get("utility", false)) else "") + ("" if lvl == 0 else " (%d)" % slot)
			if sp.has("resource_cost"):
				var rc: Dictionary = c.get("resources", {}).get(str(sp["resource_cost"]), {})
				tag = " [%d/%d]" % [int(rc.get("current", 0)), int(rc.get("max", 0))]
			if MagicAction.casting_time(sp, act2, c) == "bonus":
				tag += " (B)"
			var rep := MagicAction.repeat_effect(c, sid)
			if not rep.is_empty():
				var ra := {"type": "cast", "spell_id": sid, "repeat": true}
				var rr := _spell_reason(st, ra, mode)
				g2.add_child(_btn("%s: %s%s" % [nm, "přesunout" if str(sp["repeat"].get("when", "")) == "mark_down" else "znovu",
					" (B)" if str(sp["repeat"].get("cast", "")) == "bonus" else ""], rr, func(): begin_spell.emit(sid, int(rep.get("slot", 0)), false, true), "Kouzlo běží – další použití nestojí slot"))
			var fsrc := MagicAction.free_source(c, sid)
			var no_slots: bool = c.get("slots", {}).values().all(func(x): return int(x.get("max", 0)) <= 0)
			if lvl == 0 or fsrc == "" or not no_slots:      # monstra sloty nemají, stačí jim tlačítko „zdarma“
				g2.add_child(_btn(nm + tag, reason2, func(): begin_spell.emit(sid, slot if lvl > 0 else 0, false, false), _spell_tip(sp)))
			if lvl > 0 and fsrc != "":
				var act3 := act2.duplicate()
				act3["free"] = true
				act3["slot_level"] = lvl
				var r3 := ""
				if mode == "creature":
					act3["targets"] = [actor_id]
					r3 = _valid(st, act3)
					if r3 != "":
						r3 = first_reason(st, act3, "targets")
				var at := MagicAction.cast_level(c, sp, act3)
				g2.add_child(_btn(nm + " (zdarma%s%s)%s" % ["" if fsrc == "will" else " %d×" % RulesEngine.resource_value(c, fsrc), ", %d. kruh" % at if at > lvl else "", " (B)" if MagicAction.casting_time(sp, act3, c) == "bonus" else ""], r3,
					func(): begin_spell.emit(sid, at, true, false), "Seslání bez slotu"))
	# Akce
	_section("Akce")
	var g3 := _grid()
	for t in ["dash", "disengage", "dodge", "hide", "search", "study", "influence", "utilize"]:
		var act4 := {"type": t}
		g3.add_child(_btn(StandardActions.ACTION_NAMES[t], _valid(st, act4), func(): do_action.emit(act4)))
	g3.add_child(_btn("Help", first_reason(st, {"type": "help", "mode": "attack"}), func(): begin_help.emit(), "Výhoda pro spojence proti nepříteli vedle tebe"))
	g3.add_child(_btn("Ready", _valid(st, {"type": "ready", "trigger": "x"}), func(): do_action.emit({"type": "ready", "trigger": "připravená akce"}),
		"Připraví akci; DM ji spustí tlačítkem, když nastane spouštěč"))
	if not StandardActions.escape_from(c).is_empty():
		g3.add_child(_btn("Vymanit se", _valid(st, {"type": "escape_grapple"}), func(): do_action.emit({"type": "escape_grapple"})))
	if MonsterTraits.is_burning(c):
		g3.add_child(_btn("Uhasit se", _valid(st, {"type": "extinguish"}), func(): do_action.emit({"type": "extinguish"}), "Válíš se po zemi: oheň zhasne, ale jsi Prone"))
	if Conditions.has(c, "prone"):
		g3.add_child(_btn("Vstát", _valid(st, {"type": "stand_up"}), func(): do_action.emit({"type": "stand_up"}), "Stojí polovinu rychlosti"))
	for dd in st.grid().doors():
		var did := str(dd.get("id", ""))
		var act5 := {"type": "door", "door_id": did}
		var r5 := _valid(st, act5)
		if r5 == "" or st.grid().door_near(Creature.footprint(c), did):
			g3.add_child(_btn("Zavřít dveře" if str(dd.get("state", "")) == "open" else "Otevřít dveře", r5, func(): do_action.emit(act5)))
	# Bonusové akce
	var bonus: Array = []
	for t2 in ["second_wind", "action_surge", "adrenaline_rush", "steady_aim", "rampage", "charge_dash"]:
		var a6 := {"type": t2}
		var r6 := _valid(st, a6)
		var has_it: bool = c.get("resources", {}).has(t2) or Creature.has_feature(c, t2)
		if has_it:
			bonus.append(_btn(StandardActions.ACTION_NAMES[t2], r6, func(): do_action.emit(a6)))
	for t3 in ["dash", "disengage", "hide", "utilize"]:
		if StandardActions.bonus_allowed(c, t3):
			var a7 := {"type": t3, "as_bonus": true}
			bonus.append(_btn("%s (bonus)" % StandardActions.ACTION_NAMES[t3], _valid(st, a7), func(): do_action.emit(a7)))
	if int(turn.get("haste", 0)) > 0:
		for t4 in ["dash", "disengage", "hide"]:
			var a8 := {"type": t4, "as_haste": true}
			bonus.append(_btn("%s (Haste)" % StandardActions.ACTION_NAMES[t4], _valid(st, a8), func(): do_action.emit(a8)))
	var cls_acts := ClassActions.available(c)
	if cls_acts.size() > 0:
		_section("Schopnosti")
		var g5 := _grid()
		for ct in cls_acts:
			g5.add_child(_class_button(st, c, str(ct)))
	if Creature.has_feature(c, "divine_intervention"):
		_intervention(c)
	if bonus.size() > 0:
		_section("Bonusové akce")
		var g4 := _grid()
		for b in bonus:
			g4.add_child(b)
	_end_button()


func _intervention(c: Dictionary) -> void:
	# Divine Intervention: nabídka kouzel Cleric po kruzích; dál se cílí jako u běžného kouzla.
	var r: Dictionary = c.get("resources", {}).get("divine_intervention", {})
	var why := "" if int(r.get("current", 0)) > 0 else "Už je vyčerpaná (vrátí se dlouhým odpočinkem)."
	if why == "" and int(c.get("turn", {}).get("action", 0)) <= 0:
		why = "Nemáš akci."
	var b := _btn("Divine Intervention [%d/%d]" % [int(r.get("current", 0)), int(r.get("max", 1))], why, func(): pass, "Kterékoli kouzlo Cleric do 5. kruhu bez slotu a materiálu")
	b.pressed.connect(func():
		var m := PopupMenu.new()
		for L in range(1, 6):
			var sub := PopupMenu.new()
			var ids: Array = eng.content.spells_for_class("cleric", L).filter(func(s): return str(s.get("casting_time", "")) != "reaction").map(func(s): return str(s["id"]))
			for i in ids.size():
				sub.add_item(str(eng.content.spell(ids[i]).get("name", "")) + (" ·" if bool(eng.content.spell(ids[i]).get("utility", false)) else ""), i)
			sub.id_pressed.connect(func(i): begin_spell.emit("di:" + ids[i], L, false, false))
			m.add_submenu_node_item("%d. kruh" % L, sub)
		m.popup_hide.connect(func(): get_tree().create_timer(0.5).timeout.connect(m.queue_free))
		add_child(m)
		m.popup(Rect2i(get_global_mouse_position(), Vector2i(10, 10))))
	add_child(b)


func _end_button() -> void:
	add_child(UITheme.spacer(6))
	var end := UITheme.primary("Konec tahu", func(): do_action.emit({"type": "end_turn"}))
	end.add_theme_font_size_override("font_size", 17)
	end.custom_minimum_size = Vector2(0, 40)
	add_child(end)


func _ride(st: CombatState, c: Dictionary) -> bool:
	# Jízda: přepínač jezdec / oř, nasednout, sesednout. True = panel patří oři a zbytek nabídky pro něj neplatí.
	var led := Riding.acts_with_rider(st, c)
	if led or c.has("mount"):
		var rider := Riding.rider_of(st, c) if led else c
		var mount := c if led else Riding.mount_of(st, c)
		var row := HFlowContainer.new()
		for o in [rider, mount]:
			var chip := UITheme.chip(str(o.get("name", "")), o["id"] == actor_id, func(_v): act_as.emit(str(o["id"])),
				"Hrát za jezdce" if o["id"] == rider["id"] else "Dash, Disengage, Dodge a schopnosti oře")
			row.add_child(chip)
		add_child(row)
		add_child(UITheme.label("Klik na mapu = jede %s (%d / %d ft)." % [str(mount.get("name", "")), int(mount.get("turn", {}).get("move_left", 0)),
			int(mount.get("turn", {}).get("move_total", Creature.current_speed(mount)))], 13, UISkin.TEXT_DIM))
	if led:
		_section("Akce oře")
		var g := _grid()
		for t in ["dash", "disengage", "dodge"]:
			g.add_child(_btn(str(StandardActions.ACTION_NAMES[t]), _valid(st, {"type": t}), func(): do_action.emit({"type": t})))
		if Conditions.has(c, "prone"):
			g.add_child(_btn("Vstát", _valid(st, {"type": "stand_up"}), func(): do_action.emit({"type": "stand_up"})))
		for sid in c.get("spells", []):
			var sp: Dictionary = eng.content.spell(str(sid))
			if Riding.limit(eng, {"type": "cast", "spell_id": sid}) == "":
				var left := int(c.get("resources", {}).get(str(sp.get("resource_cost", "")), {}).get("current", 1))
				g.add_child(_btn(str(sp.get("name", "")), "" if left > 0 and int(c.get("turn", {}).get("bonus", 0)) > 0 else "Už není k dispozici.",
					func(): begin_spell.emit(str(sid), 0, false), str(sp.get("desc", ""))))
		add_child(UITheme.label("Ovládaný oř neútočí; útočí jezdec.", 13, UISkin.TEXT_DIM))
		_end_button()
		return true
	if c.has("mount"):
		add_child(_btn("Sesednout (%d ft)" % Riding.cost(c), _valid(st, {"type": "dismount"}), func(): do_action.emit({"type": "dismount"}), "Půlka tvé rychlosti; slezeš vedle oře"))
	else:
		for m in Riding.candidates(st, c):
			add_child(_btn("Nasednout: %s (%d ft)" % [str(m.get("name", "")), Riding.cost(c)], _valid(st, {"type": "mount", "mount_id": m["id"]}),
				func(): do_action.emit({"type": "mount", "mount_id": str(m["id"])}), "Půlka tvé rychlosti. Oř pak hraje v tvém tahu."))
	return false


func _dot(n: int) -> String:
	return "•" if n > 0 else "·"


func _items(st: CombatState, c: Dictionary, ids: Array) -> void:
	# Lektvary, svitky a házecí lahvičky z inventáře (stojí kus místo slotu).
	var shown: Array = ids.filter(func(s): return _castable_in_combat(eng.content.spell(s)) and int(c.get("resources", {}).get(s, {}).get("current", 0)) > 0)
	if shown.is_empty():
		return
	_section("Předměty")
	var g := _grid()
	for sid in shown:
		var sp: Dictionary = eng.content.spell(sid)
		var act := {"type": "cast", "spell_id": sid, "slot_level": int(sp.get("level", 0))}
		var mode := str(sp.get("target", {}).get("mode", "creature"))
		var why := _spell_reason(st, act, mode)
		if why != "" and mode == "creature":
			var me := act.duplicate()
			me["targets"] = [actor_id]
			if _valid(st, me) == "":
				why = ""
		g.add_child(_btn("%s ×%d%s" % [str(sp["name"]), int(c["resources"][sid]["current"]), " (B)" if MagicAction.casting_time(sp, act, c) == "bonus" else ""], why,
			func(): begin_spell.emit(sid, int(sp.get("level", 0)), false, false), _spell_tip(sp)))


func _castable_in_combat(sp: Dictionary) -> bool:
	# Reakce mají vlastní výzvu, smity jsou u útoků, dlouhé rituály do souboje nepatří.
	return not sp.is_empty() and not bool(sp.get("rider", false)) and not bool(sp.get("weapon_cantrip", false)) \
		and not ["reaction", "minute", "hour"].has(str(sp.get("casting_time", "")))


func _spell_reason(st: CombatState, act: Dictionary, mode: String) -> String:
	if mode == "creature":
		var r := first_reason(st, act, "targets")
		if r != "":
			var me := act.duplicate()
			me["targets"] = [actor_id]
			if _valid(st, me) == "":
				return ""
		return r
	var a := act.duplicate()
	if mode == "area" or mode == "point":
		a["_cost_only"] = true
	return _valid(st, a)


func _slot_for(c: Dictionary, lvl: int) -> int:
	if lvl > 0 and slot_pref >= lvl and int(c.get("slots", {}).get(str(slot_pref), {}).get("current", 0)) > 0:
		return slot_pref
	return _lowest_slot(c, lvl)


func _lowest_slot(c: Dictionary, lvl: int) -> int:
	if lvl <= 0:
		return 0
	var slots: Dictionary = c.get("slots", {})
	for L in range(lvl, 10):
		if int(slots.get(str(L), {}).get("current", 0)) > 0:
			return L
	return lvl


func _spell_tip(sp: Dictionary) -> String:
	var t := "%s – %s, dosah %d ft" % [str(sp.get("name", "")), "cantrip" if int(sp.get("level", 0)) == 0 else "%d. kruh" % int(sp.get("level", 0)),
		int(sp.get("range_ft", 0))]
	if bool(sp.get("concentration", false)):
		t += ", koncentrace"
	if str(sp.get("desc_cs", sp.get("desc", ""))) != "":
		t += "\n" + PickGrid._wrap(str(sp.get("desc_cs", sp.get("desc", ""))).left(400))
	if bool(sp.get("utility", false)):
		t += "\n(Účinek řeší DM.)"
	return t
