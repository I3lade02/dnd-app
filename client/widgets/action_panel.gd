# action_panel.gd – panel Akce / Bonusová akce / Reakce / Pohyb pro tvora na tahu. Tlačítka se ověřují lokálně
# (RulesEngine.validate na kopii stavu) – nedostupné jsou zašedlé s důvodem v tooltipu. Server ověřuje znovu.
class_name ActionPanel
extends VBoxContainer

signal begin_attack(attack_id: String, mode: String, variant: String, extra: Dictionary)
signal begin_spell(spell_id: String, slot: int, free: bool)
signal begin_help
signal do_action(action: Dictionary)

var cs: ClientState
var eng: RulesEngine
var actor_id := ""
var slot_choice := {}   # spell_id -> slot


func _ready() -> void:
	add_theme_constant_override("separation", 5)


func _user_ctx() -> Dictionary:
	return {"user_id": cs.user_id(), "is_dm": cs.is_dm()}


func _valid(st: CombatState, action: Dictionary) -> String:
	var v := eng.validate(st, _user_ctx(), actor_id, action)
	return "" if v["ok"] else str(v["reason"])


func _section(title: String) -> void:
	var l := UITheme.label(title, 13, UISkin.ACCENT)
	add_child(l)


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


func rebuild() -> void:
	UITheme.clear(self)
	if cs == null or actor_id == "":
		return
	var st := cs.combat_state()
	var c := st.creature(actor_id)
	if c.is_empty():
		return
	var turn: Dictionary = c.get("turn", {})
	var mine_turn := st.current_id() == actor_id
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
	# Útoky
	_section("ÚTOKY")
	var g := _grid()
	for a in c.get("attacks", []):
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
	g.add_child(_btn("Úder pěstí", first_reason(st, {"type": "attack", "attack_id": "unarmed"}), func(): begin_attack.emit("unarmed", "main", "damage", {})))
	g.add_child(_btn("Chvat (grapple)", first_reason(st, {"type": "attack", "variant": "grapple"}), func(): begin_attack.emit("unarmed", "main", "grapple", {})))
	g.add_child(_btn("Odstrčit", first_reason(st, {"type": "attack", "variant": "shove", "shove": "push"}), func(): begin_attack.emit("unarmed", "main", "shove", {"shove": "push"})))
	g.add_child(_btn("Srazit k zemi", first_reason(st, {"type": "attack", "variant": "shove", "shove": "prone"}), func(): begin_attack.emit("unarmed", "main", "shove", {"shove": "prone"})))
	# Kouzla
	var spells: Array = c.get("spells", [])
	if spells.size() > 0:
		_section("KOUZLA")
		var slots: Dictionary = c.get("slots", {})
		if not slots.is_empty():
			var sl := ""
			var keys: Array = slots.keys()
			keys.sort()
			for k in keys:
				sl += "%s. kruh: %d/%d   " % [k, int(slots[k].get("current", 0)), int(slots[k].get("max", 0))]
			add_child(UITheme.label(sl, 13, UISkin.TEXT_DIM))
		var g2 := _grid()
		for sid in spells:
			var sp: Dictionary = eng.content.spell(sid) if eng.content != null else {}
			if sp.is_empty() or str(sp.get("casting_time", "")) == "reaction":
				continue
			var lvl := int(sp.get("level", 0))
			var slot := int(slot_choice.get(sid, _lowest_slot(c, lvl)))
			var act2 := {"type": "cast", "spell_id": sid, "slot_level": slot}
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
			var tag := "" if lvl == 0 else " (%d)" % slot
			if sp.has("resource_cost"):
				var rc: Dictionary = c.get("resources", {}).get(str(sp["resource_cost"]), {})
				tag = " [%d/%d]" % [int(rc.get("current", 0)), int(rc.get("max", 0))]
			if str(sp.get("casting_time", "")) == "bonus":
				tag += " (B)"
			g2.add_child(_btn(nm + tag, reason2, func(): begin_spell.emit(sid, slot if lvl > 0 else 0, false), _spell_tip(sp)))
			if lvl > 0 and int(c.get("free_casts", {}).get(sid, {}).get("current", 0)) > 0:
				var act3 := act2.duplicate()
				act3["free"] = true
				var r3 := ""
				if mode == "creature":
					act3["targets"] = [actor_id]
					r3 = _valid(st, act3)
					if r3 != "":
						r3 = first_reason(st, act3, "targets")
				g2.add_child(_btn(nm + " (zdarma)", r3, func(): begin_spell.emit(sid, lvl, true), "Volné seslání (Magic Initiate)"))
	# Akce
	_section("AKCE")
	var g3 := _grid()
	for t in ["dash", "disengage", "dodge", "hide", "search", "study", "influence", "utilize"]:
		var act4 := {"type": t}
		g3.add_child(_btn(StandardActions.ACTION_NAMES[t], _valid(st, act4), func(): do_action.emit(act4)))
	g3.add_child(_btn("Help", first_reason(st, {"type": "help", "mode": "attack"}), func(): begin_help.emit(), "Výhoda pro spojence proti nepříteli vedle tebe"))
	g3.add_child(_btn("Ready", _valid(st, {"type": "ready", "trigger": "x"}), func(): do_action.emit({"type": "ready", "trigger": "připravená akce"}),
		"Připraví akci; DM ji spustí tlačítkem, když nastane spouštěč"))
	if Conditions.has(c, "grappled"):
		g3.add_child(_btn("Vymanit se", _valid(st, {"type": "escape_grapple"}), func(): do_action.emit({"type": "escape_grapple"})))
	if Conditions.has(c, "prone"):
		g3.add_child(_btn("Vstát", _valid(st, {"type": "stand_up"}), func(): do_action.emit({"type": "stand_up"}), "Stojí polovinu rychlosti"))
	for did in st.data.get("grid", {}).get("doors", {}):
		var dd: Dictionary = st.data["grid"]["doors"][did]
		var act5 := {"type": "door", "door_id": did}
		var r5 := _valid(st, act5)
		if r5 == "" or TacticalGrid.rect_gap(Creature.pos(c), Creature.size_cells(c), TacticalGrid.v2i(dd.get("cell", [0, 0])), 1) <= 1:
			g3.add_child(_btn("Zavřít dveře" if bool(dd.get("open", false)) else "Otevřít dveře", r5, func(): do_action.emit(act5)))
	# Bonusové akce
	var bonus: Array = []
	for t2 in ["second_wind", "action_surge", "adrenaline_rush", "steady_aim"]:
		var a6 := {"type": t2}
		var r6 := _valid(st, a6)
		var has_it: bool = c.get("resources", {}).has(t2) or Creature.has_feature(c, t2)
		if has_it:
			bonus.append(_btn(StandardActions.ACTION_NAMES[t2], r6, func(): do_action.emit(a6)))
	for t3 in ["dash", "disengage", "hide", "utilize"]:
		if StandardActions.bonus_allowed(c, t3):
			var a7 := {"type": t3, "as_bonus": true}
			bonus.append(_btn("%s (bonus)" % StandardActions.ACTION_NAMES[t3], _valid(st, a7), func(): do_action.emit(a7)))
	if bonus.size() > 0:
		_section("BONUSOVÉ AKCE")
		var g4 := _grid()
		for b in bonus:
			g4.add_child(b)
	add_child(UITheme.spacer(6))
	var end := UITheme.button("Konec tahu", func(): do_action.emit({"type": "end_turn"}))
	end.add_theme_font_size_override("font_size", 17)
	end.custom_minimum_size = Vector2(0, 40)
	add_child(end)


func _dot(n: int) -> String:
	return "•" if n > 0 else "·"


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
		t += "\n" + str(sp.get("desc_cs", sp.get("desc", ""))).left(300)
	return t
