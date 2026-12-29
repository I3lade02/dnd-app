# spell_effects.gd – složitější účinky kouzel 4. a 5. kruhu: přivolaní tvorové (Giant Insect, Summon Dragon, Animate Objects),
# proměna (Polymorph), ovládnutí (Dominate), vyhnání (Banishment), zmatení (Confusion) a Greater Restoration.
class_name SpellEffects
extends RefCounted

const CONT := 0
const PAUSE := 1

static var _beasts: Array = []


static func exec(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	match step["op"]:
		"fx.summon":
			_summon(eng, state, ctx, step)
		"fx.polymorph":
			_polymorph(eng, state, ctx, step)
		"fx.confuse":
			return _confuse(eng, state, ctx, step)
		"fx.restore":
			_restore(eng, state, ctx, step)
	return CONT


static func on_removed(eng, state: CombatState, ctx: ResolutionContext, cid: String, e: Dictionary) -> void:
	# Úklid po konci účinku: návrat z proměny, konec ovládnutí, návrat z vyhnání na volné místo.
	var c := state.creature(cid)
	if c.is_empty():
		return
	match str(e.get("kind", "")):
		"polymorphed":
			if str(c.get("shape", "")) != "":
				eng.emit(state, ctx, EventTypes.SHAPE_CHANGED, {"creature_id": cid, "form": "", "name": "", "fields": {}})
				MoveAction.settle_space(eng, state, ctx, cid)
			if int(c.get("temp_hp", 0)) > 0:
				eng.emit(state, ctx, EventTypes.TEMP_HP_SET, {"target_id": cid, "temp": 0, "before": int(c.get("temp_hp", 0))})
		"dominated":
			if str(Conditions.get_entry(c, "charmed").get("source", "")) == str(e.get("source_id", "-")):
				eng.remove_condition(state, ctx, cid, "charmed", "dominate")
		"banished":
			eng.remove_condition(state, ctx, cid, "incapacitated", "banishment")
			MoveAction.settle_space(eng, state, ctx, cid)


# --- Přivolaní tvorové ----------------------------------------------------------------------------

static func is_summon(sp: Dictionary) -> bool:
	return sp.get("effects", []).any(func(e): return str(e.get("type", "")) == "summon")


static func make_summons(eng, c: Dictionary, sp: Dictionary, slot: int, option: String, dtype: String = "") -> Array:
	# Tvorové z kouzla: základ je v monsters.json (summon: true), čísla podle slotu a sesilatele.
	var sc: Dictionary = c.get("spellcasting", {})
	var mod := maxi(0, int(sc.get("mod", 0)))
	var out: Array = []
	var ids: Array = []
	match str(sp.get("id", "")):
		"giant_insect":
			ids = [option if ["summon_centipede", "summon_spider", "summon_wasp"].has(option) else "summon_centipede"]
		"summon_dragon":
			ids = ["summon_dragon_spirit"]
		"animate_objects":
			for i in maxi(1, mod):
				ids.append("summon_object")
	for i in ids.size():
		var m: Dictionary = eng.content.monster_to_creature(ids[i], "x")
		if m.is_empty():
			continue
		m["pb"] = int(c.get("pb", 2))
		m["spellcasting"] = {"ability": str(sc.get("ability", "int")), "mod": mod, "dc": int(sc.get("dc", 10)), "attack": int(sc.get("attack", 2))}
		var over := slot - int(sp.get("level", 0))
		var plus := 3
		match ids[i]:
			"summon_dragon_spirit":
				m["ac"] = 14 + slot
				m["hp_max"] = 50 + 10 * over
				m["breath_type"] = dtype if dtype != "" else "fire"
				m["multiattack"] = {"count": slot / 2 + 1, "attacks": {"rend": slot / 2, "dragon_breath": 1}}
				m["attacks_per_action"] = slot / 2 + 1
				plus = 4 + slot
			"summon_object":
				m["name"] = "%s %d" % [m["name"], i + 1]
				m["attacks"][0]["damage"][0]["dice"] = "%dd4" % (1 + over)
			_:
				m["ac"] = 11 + slot
				m["hp_max"] = 30 + 10 * over
				m["attacks_per_action"] = slot / 2
				m["multiattack"] = {"count": slot / 2, "attacks": {"poison_jab": slot / 2, "web_bolt": slot / 2} if ids[i] == "summon_spider" else {"poison_jab": slot / 2}}
				plus = 3 + slot
		m["hp"] = m["hp_max"]
		for a in m["attacks"]:
			a["to_hit"] = int(sc.get("attack", 2))
			a["damage"][0]["bonus"] = plus
		out.append(m)
	return out


static func _summon(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> void:
	# Tvorové se objeví u vybraného místa, jsou na straně sesilatele, hraje je on a na řadě jsou hned po něm.
	var c := state.creature(str(step["cid"]))
	var sp := MagicAction.spell_def(eng, str(step["spell_id"]))
	var made := make_summons(eng, c, sp, int(step["slot"]), str(step.get("option", "")), str(step.get("dtype", "")))
	var after := str(c["id"])
	var ini: Dictionary = state.data.get("initiative", {}).get(c["id"], {})
	for i in made.size():
		var m: Dictionary = made[i]
		m["id"] = "su_%s_%d_%d" % [c["id"], state.turn_id(), i]
		m["pos"] = step["to"].duplicate()
		m["side"] = c.get("side", "enemy")
		m["controller"] = c.get("controller", "dm")
		m["token_color"] = str(c.get("token_color", ""))
		m["summon"] = {"by": c["id"], "spell_id": str(sp["id"])}
		if str(c.get("char_id", "")) != "":
			m["companion_of"] = str(c["char_id"])
		var at := state.nearest_free(m, Creature.size_cells(m), 5)
		if at.x < 0:
			eng.emit(state, ctx, EventTypes.NOTE, {"text": "%s: není tu dost místa." % str(sp.get("name", ""))})
			break
		m["pos"] = [at.x, at.y]
		var order: Array = state.data.get("order", []).duplicate()
		order.insert(order.find(after) + 1, m["id"])
		after = str(m["id"])
		eng.emit(state, ctx, EventTypes.COMBATANT_ADDED, {"creature": m, "order": order})
		eng.emit(state, ctx, EventTypes.INITIATIVE_SET, {"creature_id": m["id"], "total": int(ini.get("total", 0)), "dex": int(ini.get("dex", 10)), "tiebreak": -1 - i})
	if str(sp["id"]) == "summon_dragon" and str(step.get("dtype", "")) != "":
		eng.add_effect(state, ctx, c["id"], "resist", {"name": "Shared Resistances", "types": [str(step["dtype"])], "source_id": c["id"], "spell_id": sp["id"],
			"ends": {"type": "concentration", "of": c["id"]}})


static func dismiss(eng, state: CombatState, ctx: ResolutionContext, by: String, spell_id: String) -> void:
	# Konec soustředění: přivolaní zmizí. Kdo je zrovna na tahu, jen padne, ať se nerozbije pořadí.
	for o in state.creatures().duplicate():
		var s: Dictionary = o.get("summon", {})
		if str(s.get("by", "")) != by or str(s.get("spell_id", "")) != spell_id:
			continue
		if state.current_id() == str(o["id"]):
			if not Creature.is_dead(o):
				eng.die(state, ctx, str(o["id"]), "summon_end")
		else:
			eng.end_concentration(state, ctx, str(o["id"]), "summon_end")
			eng.emit(state, ctx, EventTypes.COMBATANT_REMOVED, {"creature_id": o["id"]})


# --- Polymorph ---------------------------------------------------------------------------------------

static func beasts() -> Array:
	# Podoby na výběr [{id, name, cr}], od nejsilnější.
	if _beasts.is_empty():
		for m in ContentDB.load_default().all("monsters"):
			if str(m.get("type", "")).begins_with("beast"):
				_beasts.append({"id": str(m["id"]), "name": "%s (CR %s)" % [str(m["name"]), str(m.get("cr", "0"))], "cr": Ability.cr_value(m.get("cr", "0"))})
		_beasts.sort_custom(func(a, b): return a["cr"] > b["cr"] if a["cr"] != b["cr"] else a["name"] < b["name"])
	return _beasts


static func form_block(t: Dictionary, form: String) -> String:
	var hit: Array = beasts().filter(func(b): return b["id"] == form)
	if hit.is_empty():
		return "Vyber podobu zvířete."
	var top := float(t.get("level", 1)) if str(t.get("kind", "")) == "pc" else Ability.cr_value(t.get("cr", "0"))
	return "" if float(hit[0]["cr"]) <= top else "%s: podoba smí mít nejvýš CR %s." % [t.get("name", ""), str(int(top)) if top >= 1.0 else str(t.get("cr", "0"))]


static func _polymorph(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> void:
	var t := state.creature(str(step["target"]))
	var form := str(step.get("form", ""))
	if t.is_empty() or Creature.is_dead(t) or form_block(t, form) != "":
		return
	for e in Creature.effects_of(t, "polymorphed"):
		eng.remove_effect(state, ctx, t["id"], int(e["eid"]), "again")
	if str(t.get("shape", "")) != "":
		eng.emit(state, ctx, EventTypes.SHAPE_CHANGED, {"creature_id": t["id"], "form": "", "name": "", "fields": {}})
	if t.has("mount"):
		return      # jezdec zůstává, jak je (proměnu v sedle vyřeší DM)
	var b: Dictionary = eng.content.monster_to_creature(form, "form")
	eng.emit(state, ctx, EventTypes.SHAPE_CHANGED, {"creature_id": t["id"], "form": form, "name": str(b["name"]), "fields": {
		"abilities": b["abilities"], "save_bonus": b["save_bonus"], "skill_bonus": b["skill_bonus"], "attacks": b["attacks"], "ac": b["ac"], "ac_mage_armor": 0,
		"speed": b["speed"], "size": b["size"], "features": b["features"], "portrait": b["portrait"], "attacks_per_action": maxi(int(b.get("attacks_per_action", 1)), 1),
		"multiattack": b.get("multiattack", {}), "spells": [], "martial": false, "unarmed": {}}})
	eng.add_effect(state, ctx, t["id"], "polymorphed", {"name": "Polymorph (%s)" % str(b["name"]), "source_id": str(step["cid"]), "spell_id": "polymorph",
		"ends": {"type": "concentration", "of": str(step["cid"])}})
	eng.emit(state, ctx, EventTypes.TEMP_HP_SET, {"target_id": t["id"], "temp": maxi(1, int(b["hp_max"])), "before": int(t.get("temp_hp", 0))})
	MoveAction.settle_space(eng, state, ctx, str(t["id"]))


# --- Confusion ---------------------------------------------------------------------------------------

static func _confuse(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> int:
	# Začátek tahu zmateného: d10 rozhodne, co udělá. Reakce ani bonusovou akci nemá.
	var c := state.creature(str(step["cid"]))
	if not Creature.is_active(c) or not Creature.has_effect(c, "confusion"):
		return CONT
	var cid := str(c["id"])
	var r: int = eng.dice.roll_die(10)
	var text := "dělá, co chce"
	var next: Array = []
	eng.restore(state, ctx, cid, "bonus", 0)
	if r <= 8:
		eng.restore(state, ctx, cid, "action", 0)
		if r > 1:
			eng.restore(state, ctx, cid, "move_left", 0)
	if r == 1:
		var dir: Vector2i = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)][eng.dice.roll_die(4) - 1]
		text = "bloudí na %s" % {Vector2i(0, -1): "sever", Vector2i(1, 0): "východ", Vector2i(0, 1): "jih", Vector2i(-1, 0): "západ"}[dir]
		var path: Array = []
		var n := Creature.size_cells(c)
		var cur := Creature.pos(c)
		for _i in int(Creature.current_speed(c) / 5):
			if not state.grid().can_step(cur, cur + dir, n) or not state.fits(c, cur + dir, n):
				break
			cur += dir
			path.append([cur.x, cur.y])
		if not path.is_empty():
			next.append({"op": "move.walk", "cid": cid, "path": path, "asked": []})
	elif r <= 6:
		text = "jen zmateně stojí"
	elif r <= 8:
		var reach := Creature.reach_ft(c)
		var near: Array = state.creatures().filter(func(o): return o["id"] != cid and Creature.is_active(o) and state.gap_ft(c, o) <= reach and state.cover_between(c, o) < 3)
		text = "nemá v dosahu nikoho, koho by praštil"
		if not near.is_empty():
			var o: Dictionary = near[eng.dice.roll_die(near.size()) - 1]
			text = "útočí na nejbližšího: %s" % o.get("name", "")
			next.append({"op": "attack.declare", "attacker": cid, "target": o["id"], "attack_id": AttackAction.best_melee(c), "mode": "free", "variant": "damage"})
	eng.emit(state, ctx, EventTypes.NOTE, {"text": "Confusion d10 [%d]: %s %s." % [r, c.get("name", ""), text]})
	ctx.push_front(next)
	return CONT


# --- Greater Restoration -----------------------------------------------------------------------------

static func _restore(eng, state: CombatState, ctx: ResolutionContext, step: Dictionary) -> void:
	var t := state.creature(str(step["target"]))
	var tid := str(step["target"])
	var ok := false
	match str(step.get("what", "")):
		"charmed", "petrified":
			ok = Conditions.has(t, step["what"])
			eng.remove_condition(state, ctx, tid, step["what"], "greater_restoration")
		"exhaustion":
			var lvl := Conditions.exhaustion_level(t)
			ok = lvl > 0
			if lvl == 1:
				eng.remove_condition(state, ctx, tid, "exhaustion", "greater_restoration")
			elif lvl > 1:
				eng.emit(state, ctx, EventTypes.CONDITION_ADDED, {"target_id": tid, "condition": "exhaustion", "source_id": tid, "ends": {}, "level": lvl - 1})
		"curse":
			ctx.push_front([{"op": "mon.lift_curse", "target": tid}])
			ok = true
		"drain":
			for e in Creature.effects_of(t, "str_drain"):
				eng.remove_effect(state, ctx, tid, int(e["eid"]), "greater_restoration")
				ok = true
			var full := int(t.get("hp_max_full", 0)) + int(t.get("hp_max_bonus", 0)) if t.has("hp_max_full") else 0
			if int(t.get("hp_max_bonus", 0)) < 0:
				full = int(t.get("hp_max", 1)) - int(t["hp_max_bonus"])
			if full > int(t.get("hp_max", 1)):
				ok = true
				eng.emit(state, ctx, EventTypes.HP_MAX_CHANGED, {"target_id": tid, "hp_max_before": int(t["hp_max"]), "hp_max_after": full, "hp_before": int(t.get("hp", 0)),
					"hp_after": int(t.get("hp", 0)), "amount": full - int(t["hp_max"]), "reason": "greater_restoration"})
	if not ok:
		eng.emit(state, ctx, EventTypes.NOTE, {"text": "Greater Restoration: %s nic takového netrápí." % t.get("name", "")})
