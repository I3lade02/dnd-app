# autopilot.gd – „Zahraj za mě“: vybere další akci tvora na tahu (pohyb, útok, zvláštní akce, kouzlo, konec tahu) a odpovídá za něj na výzvy.
# Čistá funkce nad stavem souboje: nic nemění, nehází, jen vrací běžnou akci, kterou pak engine ověří a vyhodnotí jako od DM.
# Rozhoduje podle očekávaného zranění. Chytří (Int 8+) doráží raněné a ruší soustředění, zvířata jdou po nejbližším. Postavy na 0 HP nedoráží nikdo.
class_name Autopilot
extends RefCounted

const TACTICS := {"auto": "Podle povahy", "nearest": "Nejbližší cíl", "weakest": "Nejslabší cíl", "hold": "Drží pozici"}
const DM := {"user_id": "dm", "is_dm": true}
# Co stojí za to způsobit: přibližná hodnota stavu ve zranění.
const COND := {"paralyzed": 18.0, "stunned": 15.0, "unconscious": 14.0, "restrained": 9.0, "incapacitated": 9.0, "blinded": 7.0, "frightened": 6.0, "poisoned": 5.0,
	"charmed": 5.0, "grappled": 5.0, "prone": 3.0}
const HANDS := ["humanoid", "giant", "fey", "fiend", "undead", "celestial", "aberration"]      # kdo umí otevřít dveře
const FAR := 600      # jak daleko se hledá cesta (stopy)


static func next(eng, live: CombatState, cid: String, tactic: String = "auto") -> Dictionary:
	# Další akce v tomhle tahu; {"type": "end_turn"} = hotovo.
	var stop := {"type": "end_turn"}
	var c := live.creature(cid)
	if c.is_empty() or Creature.is_down(c) or Creature.is_dead(c) or Conditions.is_incapacitated(c):
		return stop
	var st := live.duplicate_state()      # na kopii se zkouší jiné pozice
	st._grid = live.grid()
	var me := st.creature(cid)
	if ok(eng, st, cid, {"type": "stand_up"}):
		return {"type": "stand_up"}
	var foes := targets(st, me)
	if foes.is_empty():
		if st.enemies_of(me).any(func(e): return Creature.is_active(e)) and ok(eng, st, cid, {"type": "search", "skill": "perception"}):
			return {"type": "search", "skill": "perception"}      # někdo tu je, ale schovaný
		return stop
	var reach := _reach(st, me, tactic)
	for cost in ["action", "bonus"]:
		var plan := best_plan(eng, st, me, foes, reach, tactic, cost)
		if not plan.is_empty():
			return _go(eng, st, me, reach, plan)
	if ok(eng, st, cid, {"type": "rampage"}) and foes.any(func(f): return st.gap_ft(me, f) <= int(Creature.current_speed(me) / 2) + Creature.reach_ft(me)):
		return {"type": "rampage"}
	return _advance(eng, st, me, foes, reach, tactic)


static func ok(eng, st: CombatState, cid: String, a: Dictionary) -> bool:
	return bool(eng.validate(st, DM, cid, a)["ok"])


static func targets(st: CombatState, me: Dictionary) -> Array:
	# Nepřátelé na nohou; schované a neviditelné tvor nehledá poslepu.
	return st.enemies_of(me).filter(func(e): return Creature.is_active(e) and not bool(e.get("hidden", false)) and (not Conditions.has(e, "invisible") or st.can_see(me, e)))


static func smart(me: Dictionary) -> bool:
	return int(me.get("abilities", {}).get("int", 10)) >= 8


# --- Kam se dá dojít ------------------------------------------------------------------------

static func _reach(st: CombatState, me: Dictionary, tactic: String) -> Dictionary:
	var here := Creature.pos(me)
	var none := {here: {"cost": 0, "prev": here, "stop": true}}
	if tactic == "hold" or me.has("mount") or Creature.current_speed(me) <= 0:
		return none
	var r := st.grid().reachable(here, int(me.get("turn", {}).get("move_left", 0)), Creature.size_cells(me), st.occupancy_for(me), Conditions.has(me, "prone"),
		Creature.has_feature(me, "incorporeal"))
	var fear := st.creature(str(Conditions.get_entry(me, "frightened").get("source", "")))
	if not fear.is_empty():      # vystrašený se ke zdroji strachu nepřiblíží
		var d0 := st.gap_ft(me, fear)
		for x in r:
			if st.gap_ft_at(me, x, fear) < d0:
				r[x]["stop"] = false
	return r


static func _sorted_cells(reach: Dictionary) -> Array:
	var out: Array = reach.keys().filter(func(x): return bool(reach[x]["stop"]))
	out.sort_custom(func(a, b): return [reach[a]["cost"], a.y, a.x] < [reach[b]["cost"], b.y, b.x])
	return out


static func _path_risk(eng, st: CombatState, me: Dictionary, reach: Dictionary, to: Vector2i) -> Dictionary:
	# Co cesta stojí: příležitostné útoky a nebezpečné oblasti kouzel.
	var risk := 0.0
	var asked: Array = []
	var from := Creature.pos(me)
	var bad := {}
	for z in Zones.all(st):
		if bool(z.get("enter", false)) or bool(z.get("start", false)) or bool(z.get("end", false)) or not z.get("per_5ft", {}).is_empty():
			bad.merge(Zones.cell_set(z))
	var slip := ok(eng, st, str(me["id"]), {"type": "disengage", "as_bonus": true})
	for x in TacticalGrid.path_to(reach, to):
		for e in MoveAction.oa_candidates(eng, st, me, from, x, asked):
			asked.append(e["id"])
			risk += 0.0 if slip else _oa_damage(eng, me, e)
		if bad.has(x) or st.grid().region_bits(x) & TacticalGrid.R_HAZARD:
			risk += 4.0
		from = x
	if bad.has(to):
		risk += 6.0
	return {"risk": risk, "oa": asked}


static func _oa_damage(eng, me: Dictionary, e: Dictionary) -> float:
	var best := 1.0
	for a in Creature.melee_attacks(e):
		best = maxf(best, 0.6 * _avg_attack(eng, me, a))
	return best


# --- Čím udeřit -----------------------------------------------------------------------------

static func strikes(eng, st: CombatState, me: Dictionary) -> Array:
	# Útoky a zvláštní akce, které jdou v rámci akce Attack: [{key, act, reach, far, melee, atk | sp}]
	var out: Array = []
	for a in me.get("attacks", []):
		if a.has("requires_effect") and not Creature.has_effect(me, str(a["requires_effect"])):
			continue
		if a.has("uses_res") and int(me.get("resources", {}).get(str(a["uses_res"]), {}).get("current", 0)) <= 0:
			continue
		if AttackAction.main_attack_block(eng, st, me, str(a["id"])) != "":
			continue
		var melee: bool = a.get("kind", "melee") == "melee"
		var rng: Array = a.get("range", [80, 320])
		out.append({"key": str(a["id"]), "melee": melee, "reach": int(a.get("reach", 5)) if melee else int(rng[0]), "far": int(a.get("reach", 5)) if melee else int(rng[1]), "atk": a})
	for sid in me.get("spells", []):
		var sp := MagicAction.spell_def(eng, str(sid))
		if MagicAction.in_multi(sp, me) and str(sp.get("target", {}).get("mode", "")) == "creature":
			var base := cast_base(eng, st, me, str(sid), sp)
			if not base.is_empty():
				var r := MagicAction.range_ft(sp, me)
				out.append({"key": MagicAction.attack_key(sp), "melee": r <= 10, "reach": maxi(5, r), "far": maxi(5, r), "sp": sp, "act": base})
	return out


static func _strike_value(eng, st: CombatState, me: Dictionary, t: Dictionary, s: Dictionary) -> float:
	if s.has("sp"):
		return effects_value(eng, st, me, t, s["sp"].get("effects", []), s["sp"], MagicAction.cast_level(me, s["sp"], s["act"])) if MagicAction.needs_ok(s["sp"], me, t) else 0.0
	return attack_value(eng, st, me, t, s["atk"])


static func attack_value(eng, st: CombatState, me: Dictionary, t: Dictionary, atk: Dictionary) -> float:
	# Očekávané zranění jednoho útoku z místa, kde útočník teď stojí.
	var cover := st.cover_between(me, t)
	if cover >= 3:
		return 0.0
	var p := clampf((21.0 + float(atk.get("to_hit", 0)) - Creature.current_ac(t) - TacticalGrid.cover_bonus(cover)) / 20.0, 0.05, 0.95)
	match str(AttackAction.attack_advantage(eng, st, me, t, atk)["mode"]):
		"adv": p = 1.0 - (1.0 - p) * (1.0 - p)
		"dis": p = p * p
	return p * (_avg_attack(eng, t, atk) + 1.5 * (atk.get("on_hit", []) as Array).size())


static func _avg_attack(eng, t: Dictionary, atk: Dictionary) -> float:
	var sum := 0.0
	for d in atk.get("damage", []):
		sum += eng.damage_after_defenses(t, roundi(avg(str(d.get("dice", ""))) + float(d.get("bonus", 0))), str(d.get("type", "")))
	return sum


static func avg(expr: String) -> float:
	var p := Dice.parse(expr)
	var s := float(p["mod"])
	for t in p["terms"]:
		s += int(t["sign"]) * int(t["count"]) * (int(t["sides"]) + 1) / 2.0
	return s


static func round_value(eng, st: CombatState, me: Dictionary, t: Dictionary, list: Array) -> Dictionary:
	# Celá akce Attack proti jednomu cíli z téhle pozice: nejlepší povolená kombinace. {value, first}
	var gap := st.gap_ft(me, t)
	var can: Array = []
	for s in list:
		if gap <= int(s["far"]) and AttackAction.multi_caps(me).get(s["key"], 99) != 0:
			var v := _strike_value(eng, st, me, t, s)
			if v > 0.0:
				can.append([v, s])
	if can.is_empty():
		return {}
	can.sort_custom(func(a, b): return a[0] > b[0] if a[0] != b[0] else str(a[1]["key"]) < str(b[1]["key"]))
	var left := int(me.get("turn", {}).get("attacks_left", 0))
	var caps := AttackAction.multi_caps(me)
	var used := {}
	if left > 0:
		used = AttackAction._multi_used(eng, st, me).duplicate()
	else:
		left = AttackAction.per_action(me) if caps.is_empty() or caps.has(can[0][1]["key"]) else 1
	var total := 0.0
	var first: Dictionary = can[0][1]
	for x in can:
		var most: int = left if caps.is_empty() or not caps.has(x[1]["key"]) else int(caps[x[1]["key"]]) - int(used.get(x[1]["key"], 0))
		var n := clampi(most, 0, left)
		total += n * float(x[0])
		left -= n
	return {"value": maxf(total, float(can[0][0])), "first": first}


# --- Kouzla a zvláštní akce -----------------------------------------------------------------

static func cast_base(eng, st: CombatState, me: Dictionary, sid: String, sp: Dictionary) -> Dictionary:
	# Jde to vůbec seslat (akce, slot, obnova)? Vrátí rozepsanou akci, nebo {}.
	if sp.is_empty() or ["reaction", "minute", "hour"].has(str(sp.get("casting_time", ""))):
		return {}
	if bool(sp.get("concentration", false)) and not me.get("concentration", {}).is_empty():
		return {}      # běžící soustředění se nepřerušuje
	var tries: Array = [{}]
	var lvl := int(sp.get("level", 0))
	if lvl > 0 and not sp.has("resource_cost"):
		tries = [{"free": true}]
		for l in range(lvl, 10):
			if int(me.get("slots", {}).get(str(l), {}).get("current", 0)) > 0:
				tries.append({"slot_level": l})
				break
	for x in tries:
		var a := {"type": "cast", "spell_id": sid}
		a.merge(x)
		if ok(eng, st, str(me["id"]), a.merged({"_cost_only": true})):
			return a
	return {}


static func effects_value(eng, st: CombatState, me: Dictionary, t: Dictionary, effs: Array, sp: Dictionary, slot: int) -> float:
	# Přibližná hodnota účinků na nepřítele ve zranění.
	var sum := 0.0
	for e in effs:
		match str(e.get("type", "")):
			"damage":
				var v := avg(MagicAction.scale_dice(str(e.get("dice", "")), sp, me, slot)) + float(e.get("bonus", 0)) + (MagicAction.spell_mod(me) if bool(e.get("add_mod", false)) else 0)
				sum += eng.damage_after_defenses(t, roundi(v * float(e.get("multiplier", 1.0))), str(e.get("damage_type", "")))
			"magic_missile":
				sum += maxi(1, MagicAction.darts(sp, slot)) * avg(str(e.get("dice_per_dart", "1d4+1")))
			"save":
				var fail := clampf((MagicAction.save_dc(sp, me) - Creature.save_bonus(t, str(e.get("ability", "dex"))) - 1) / 20.0, 0.05, 0.95)
				sum += fail * effects_value(eng, st, me, t, e.get("on_fail", []), sp, slot) + (1.0 - fail) * effects_value(eng, st, me, t, e.get("on_success", []), sp, slot)
			"attack":
				var ranged: bool = str(e.get("attack", "")).begins_with("ranged")
				var atk := {"id": "", "kind": "ranged" if ranged else "melee", "source": "spell", "range": [MagicAction.range_ft(sp, me), MagicAction.range_ft(sp, me)],
					"to_hit": int(me.get("spellcasting", {}).get("attack", 0)), "damage": []}
				var hit := attack_chance(eng, st, me, t, atk)
				sum += hit * effects_value(eng, st, me, t, e.get("on_hit", []), sp, slot)
			"add_condition":
				var cond := str(e.get("condition", ""))
				if not Conditions.has(t, cond) and not t.get("cond_immune", []).has(cond) \
						and (not e.has("max_size") or Ability.size_index(str(t.get("size", "medium"))) <= Ability.size_index(str(e["max_size"]))):
					sum += float(COND.get(cond, 0.0))
	return sum


static func attack_chance(eng, st: CombatState, me: Dictionary, t: Dictionary, atk: Dictionary) -> float:
	return attack_value(eng, st, me, t, atk.merged({"damage": [{"dice": "", "bonus": 1000, "type": "bond"}]}, true)) / 1000.0


static func _heals(effs: Array) -> Dictionary:
	for e in effs:
		if str(e.get("type", "")) == "heal":
			return e
	return {}


# --- Nejlepší plán --------------------------------------------------------------------------

static func best_plan(eng, st: CombatState, me: Dictionary, foes: Array, reach: Dictionary, tactic: String, cost: String) -> Dictionary:
	# Nejlepší dvojice odkud + co: {score, cell, act}. cost = "action" | "bonus".
	var here := Creature.pos(me)
	var cells := _sorted_cells(reach)
	var plans: Array = []
	var risks := {}
	var risk := func(x: Vector2i) -> float:
		if not risks.has(x):
			risks[x] = _path_risk(eng, st, me, reach, x)["risk"] * (0.8 if smart(me) else 0.4)
		return risks[x]
	if cost == "action":
		var list := strikes(eng, st, me)
		if not list.is_empty():
			for t in foes:
				for x in _spots(st, me, t, list, cells, foes):
					me["pos"] = [x.x, x.y]
					var rv := round_value(eng, st, me, t, list)
					me["pos"] = [here.x, here.y]
					if rv.is_empty():
						continue
					var s: Dictionary = rv["first"]
					var act: Dictionary = {"type": "attack", "attack_id": s["key"], "target_id": t["id"], "mode": "main"} if s.has("atk") else (s["act"] as Dictionary).merged({"targets": [t["id"]]})
					plans.append({"score": worth(st, me, t, float(rv["value"]), tactic) - risk.call(x) - 0.02 * int(reach[x]["cost"]), "cell": x, "act": act})
	for sid in me.get("spells", []):
		var sp := MagicAction.spell_def(eng, str(sid))
		if str(MagicAction.casting_time(sp, {}, me)) != cost or (MagicAction.in_multi(sp, me) and str(sp.get("target", {}).get("mode", "")) == "creature") or bool(sp.get("rider", false)) or bool(sp.get("weapon_cantrip", false)):
			continue
		var base := cast_base(eng, st, me, str(sid), sp)
		if not base.is_empty():
			_cast_plans(eng, st, me, foes, reach, cells, tactic, sp, base, plans, risk)
	plans.sort_custom(func(a, b): return a["score"] > b["score"])
	for p in plans.slice(0, 12):
		if p["score"] <= 0.0 and tactic == "auto" and p["cell"] != here:
			break      # za to ten krok nestojí
		me["pos"] = [p["cell"].x, p["cell"].y]
		var good := ok(eng, st, str(me["id"]), p["act"])
		me["pos"] = [here.x, here.y]
		if good:
			return p
	return {}


static func worth(st: CombatState, me: Dictionary, t: Dictionary, dmg: float, tactic: String) -> float:
	# Hodnota zranění podle cíle a taktiky.
	var hp := float(int(t.get("hp", 1)) + int(t.get("temp_hp", 0)))
	var v := minf(dmg, hp) + (4.0 if dmg >= hp else 0.0)
	match tactic:
		"nearest":
			return 100.0 + v * 0.1 - st.gap_ft(me, t)
		"weakest":
			return 100.0 + v * 0.1 - hp
	if smart(me):
		return v * (1.0 + 0.4 * (1.0 - hp / maxf(1.0, float(t.get("hp_max", hp))))) + (2.0 if not t.get("concentration", {}).is_empty() else 0.0)
	return v - 0.1 * st.gap_ft(me, t)


static func _spots(st: CombatState, me: Dictionary, t: Dictionary, list: Array, cells: Array, foes: Array) -> Array:
	# Pár nejlevnějších míst, odkud jde na cíl zblízka a odkud na dálku (tam raději stranou od nepřátel).
	var here := Creature.pos(me)
	var near := 0
	var far := 0
	for s in list:
		if bool(s["melee"]):
			near = maxi(near, int(s["reach"]))
		else:
			far = maxi(far, int(s["reach"]))
	var out: Array = [here]
	var n := [0, 0, 0]
	for x in cells:
		var gap := st.gap_ft_at(me, x, t)
		var kind := -1
		if near > 0 and gap <= near and n[0] < 3:
			kind = 0
		elif far > 0 and gap <= far:
			var calm := not foes.any(func(f): return st.gap_ft_at(me, x, f) <= 5)
			if n[1 if calm else 2] < (3 if calm else 1):
				kind = 1 if calm else 2
		if kind < 0 or x == here:
			continue
		me["pos"] = [x.x, x.y]
		var open := st.cover_between(me, t) < (3 if kind == 0 else 2)
		me["pos"] = [here.x, here.y]
		if open:
			n[kind] += 1
			out.append(x)
		if n[0] >= 3 and (far == 0 or n[1] >= 3):
			break
	return out


static func _cast_plans(eng, st: CombatState, me: Dictionary, foes: Array, reach: Dictionary, cells: Array, tactic: String, sp: Dictionary, base: Dictionary, plans: Array, risk: Callable) -> void:
	var here := Creature.pos(me)
	var slot := MagicAction.cast_level(me, sp, base)
	var effs: Array = sp.get("effects", [])
	var mode := str(sp.get("target", {}).get("mode", "creature"))
	var rng := maxi(5, MagicAction.range_ft(sp, me))
	var heal := _heals(effs)
	if not heal.is_empty():
		if mode != "creature":
			return
		for al in st.allies_of(me) + [me]:
			var missing := int(al.get("hp_max", 1)) - int(al.get("hp", 0))
			if missing * 2 < int(al.get("hp_max", 1)) or (al["id"] != me["id"] and st.gap_ft(me, al) > rng):
				continue
			var v := minf(missing, avg(MagicAction.scale_dice(str(heal.get("dice", "")), sp, me, slot)) + (MagicAction.spell_mod(me) if bool(heal.get("add_mod", false)) else 0))
			plans.append({"score": v + (10.0 if Creature.is_down(al) else 0.0), "cell": here, "act": base.merged({"targets": [al["id"]]})})
		return
	if str(sp.get("id", "")) == "bless":
		var al2: Array = ([me] + st.allies_of(me)).filter(func(a): return Creature.is_active(a) and st.gap_ft(me, a) <= rng and not a.get("attacks", []).is_empty())
		if al2.size() >= 2 and int(st.data.get("round", 1)) <= 3:
			var who: Array = al2.slice(0, MagicAction.max_targets(sp, slot, me))
			plans.append({"score": 4.0 * who.size(), "cell": here, "act": base.merged({"targets": who.map(func(a): return a["id"])})})
		return
	match mode:
		"creature":
			if ["ally", "dead", "down"].has(str(sp.get("target", {}).get("allow", "any"))):
				return
			var spot := {}      # políčko -> [[hodnota, cíl]]
			for t in foes:
				if not MagicAction.needs_ok(sp, me, t):
					continue
				for x in [here] + cells.filter(func(y): return st.gap_ft_at(me, y, t) <= rng).slice(0, 3):
					if st.gap_ft_at(me, x, t) > rng:
						continue
					me["pos"] = [x.x, x.y]
					var v2 := effects_value(eng, st, me, t, effs, sp, slot) if st.cover_between(me, t) < 3 else 0.0
					me["pos"] = [here.x, here.y]
					if v2 > 0.0:
						if not spot.has(x):
							spot[x] = []
						spot[x].append([worth(st, me, t, v2, tactic), str(t["id"])])
			for x in spot:
				var arr: Array = spot[x]
				arr.sort_custom(func(a, b): return a[0] > b[0])
				var n := MagicAction.max_targets(sp, slot, me)
				var ids: Array = []
				var sum := 0.0
				if MagicAction.darts(sp, slot) > 0 or bool(sp.get("beams", false)):
					for _i in maxi(1, MagicAction.darts(sp, slot) if MagicAction.darts(sp, slot) > 0 else n):
						ids.append(arr[0][1])
					sum = float(arr[0][0])
				else:
					for y in arr.slice(0, n):
						ids.append(y[1])
						sum += float(y[0])
				plans.append({"score": sum * (1.15 if sp.has("recharge") else 1.0) - risk.call(x) - 0.02 * int(reach[x]["cost"]), "cell": x, "act": base.merged({"targets": ids})})
		"area":
			var from_self := str(sp.get("target", {}).get("origin", "self")) == "self"
			var size := int(sp.get("target", {}).get("size_ft", 5))
			var from: Array = [here]
			var need := size if from_self else rng
			for t in foes:
				for x in cells.filter(func(y): return st.gap_ft_at(me, y, t) <= need).slice(0, 2):
					if not from.has(x):
						from.append(x)
			var aims: Array = foes.map(func(f): return Creature.pos(f))
			for i in foes.size():
				for j in range(i + 1, foes.size()):
					aims.append((Creature.pos(foes[i]) + Creature.pos(foes[j])) / 2)
			for x in from.slice(0, 9):
				me["pos"] = [x.x, x.y]
				for p in aims:
					if p == x or (not from_self and TacticalGrid.dist_ft(x, p) > rng):
						continue
					var sum2 := 0.0
					for id in MagicAction.creatures_in_cells(st, MagicAction.area_cells_for(st, me, sp, [p.x, p.y], slot), str(me["id"])):
						var o := st.creature(id)
						if Creature.is_ally(me, o):
							sum2 -= 1.5 * effects_value(eng, st, me, o, effs, sp, slot)
						elif Creature.is_active(o) and Creature.is_hostile(me, o):
							sum2 += worth(st, me, o, effects_value(eng, st, me, o, effs, sp, slot), "auto")
					if sum2 > 0.0:
						plans.append({"score": sum2 * (1.15 if sp.has("recharge") else 1.0) + (100.0 if tactic in ["nearest", "weakest"] else 0.0) - risk.call(x) - 0.02 * int(reach[x]["cost"]),
							"cell": x, "act": base.merged({"point": [p.x, p.y]})})
				me["pos"] = [here.x, here.y]


# --- Pohyb ----------------------------------------------------------------------------------

static func _go(eng, st: CombatState, me: Dictionary, reach: Dictionary, plan: Dictionary) -> Dictionary:
	var to: Vector2i = plan["cell"]
	if to == Creature.pos(me):
		return plan["act"]
	return _move(eng, st, me, reach, to)


static func _move(eng, st: CombatState, me: Dictionary, reach: Dictionary, to: Vector2i) -> Dictionary:
	# Než odejde od nepřítele, stáhne se bonusovou akcí, když to umí (goblini).
	var slip := {"type": "disengage", "as_bonus": true}
	if not _path_risk(eng, st, me, reach, to)["oa"].is_empty() and ok(eng, st, str(me["id"]), slip):
		return slip
	var path := TacticalGrid.path_to(reach, to).map(func(x): return [x.x, x.y])
	return {"type": "move", "path": path, "to": [to.x, to.y]}


static func _advance(eng, st: CombatState, me: Dictionary, foes: Array, reach: Dictionary, tactic: String) -> Dictionary:
	# Není na koho dosáhnout: přiblížit se, otevřít dveře, přidat Dash, nebo se aspoň krýt.
	var cid := str(me["id"])
	var stop := {"type": "end_turn"}
	var has_action := int(me.get("turn", {}).get("action", 0)) > 0
	var dodge := {"type": "dodge"} if has_action and ok(eng, st, cid, {"type": "dodge"}) else stop
	if not StandardActions.escape_from(me).is_empty() and ok(eng, st, cid, {"type": "escape_grapple"}):
		return {"type": "escape_grapple"}
	if MonsterTraits.is_burning(me) and ok(eng, st, cid, {"type": "extinguish"}):
		return {"type": "extinguish"}
	if tactic == "hold" or me.has("mount") or Creature.current_speed(me) <= 0 or Conditions.has(me, "frightened"):
		return dodge
	var melee := Creature.melee_attacks(me)
	var shooter: bool = me.get("attacks", []).any(func(a): return a.get("kind", "melee") != "melee")
	if not has_action and (melee.is_empty() or shooter):
		return stop      # střelec se po útoku netlačí dopředu
	var hit := Creature.reach_ft(me) if not melee.is_empty() else 60
	if foes.any(func(f): return st.gap_ft(me, f) <= hit and st.wall_cover_between(me, f) < 3):
		return dodge if has_action else stop
	var wide := st.grid().reachable(Creature.pos(me), FAR, Creature.size_cells(me), st.occupancy_for(me), false, Creature.has_feature(me, "incorporeal"))
	var goal := _nearest_goal(st, me, foes, wide, hit, tactic)
	if goal == Vector2i(-1, -1):
		goal = _door_goal(eng, st, me, wide)
		if goal == Creature.pos(me):
			for d in st.grid().doors():
				if str(d.get("state", "")) == "closed" and ok(eng, st, cid, {"type": "door", "door_id": str(d["id"])}):
					return {"type": "door", "door_id": str(d["id"])}
			return dodge
		if goal == Vector2i(-1, -1):
			return dodge
	var path := TacticalGrid.path_to(wide, goal)
	for i in range(path.size() - 1, -1, -1):
		var x: Vector2i = path[i]
		if reach.has(x) and bool(reach[x]["stop"]):
			if smart(me) and _path_risk(eng, st, me, reach, x)["risk"] > float(me.get("hp", 1)):
				return dodge
			return _move(eng, st, me, reach, x)
	if path.is_empty():
		return dodge
	for a in [{"type": "charge_dash"}, {"type": "dash", "as_bonus": true}, {"type": "dash"}]:
		if int(me["turn"].get("move_left", 0)) < Creature.current_speed(me) and ok(eng, st, cid, a):
			return a
	return dodge


static func _nearest_goal(st: CombatState, me: Dictionary, foes: Array, wide: Dictionary, hit: int, tactic: String) -> Vector2i:
	# Nejlevnější políčko, odkud dosáhne na cíl (u „nejslabšího“ na toho s nejméně HP, ke komu vede cesta).
	var order := foes.duplicate()
	if tactic == "weakest":
		order.sort_custom(func(a, b): return int(a.get("hp", 0)) < int(b.get("hp", 0)))
	var best := Vector2i(-1, -1)
	var best_cost := 1 << 30
	for t in order:
		for x in wide:
			if bool(wide[x]["stop"]) and int(wide[x]["cost"]) < best_cost and st.gap_ft_at(me, x, t) <= hit and st.grid().has_los(x, Creature.pos(t)):
				best = x
				best_cost = int(wide[x]["cost"])
		if tactic == "weakest" and best_cost < 1 << 30:
			break
	return best


static func _door_goal(eng, st: CombatState, me: Dictionary, wide: Dictionary) -> Vector2i:
	# Cesta nikam nevede: nejbližší zavřené (ne zamčené) dveře, ke kterým dojde.
	var best := Vector2i(-1, -1)
	if not HANDS.has(str(me.get("creature_type", "humanoid"))) or int(me.get("abilities", {}).get("int", 10)) < 5:
		return best
	var best_cost := 1 << 30
	for d in st.grid().doors():
		if str(d.get("state", "")) != "closed":
			continue
		for x in wide:
			if bool(wide[x]["stop"]) and int(wide[x]["cost"]) < best_cost and st.grid().door_near(Creature.footprint(me, x), str(d["id"])):
				best = x
				best_cost = int(wide[x]["cost"])
	return best


# --- Reakce ---------------------------------------------------------------------------------

static func answer(eng, st: CombatState, prompt: Dictionary) -> Dictionary:
	# Odpověď na výzvu za tvora na autopilota; {} = nechat na DM (fyzická kostka).
	var d: Dictionary = prompt.get("data", {})
	var me := st.creature(str(prompt.get("creature_id", "")))
	match str(prompt.get("kind", "")):
		"physical_roll":
			return {}
		"legendary":
			return {"choice": LegendaryActions.best(eng, st, me, d.get("options", []))}
		"opportunity_attack":
			var t := st.creature(str(d.get("mover_id", "")))
			var best := ""
			var best_v := -1.0
			for a in d.get("attacks", []):
				var v := _avg_attack(eng, t, Creature.find_attack(me, str(a["id"])))
				if v > best_v:
					best_v = v
					best = str(a["id"])
			return {"choice": "yes", "option": best}
	if (d.get("options", []) as Array).size() > 0:
		return {"choice": str(d["options"][0]["id"])}
	return {"choice": "yes"}


static func pace(events: Array) -> int:
	# Kolik milisekund nechat hráčům na přehrání, než přijde další krok.
	var ms := 450
	for e in events:
		match str(e.get("type", "")):
			EventTypes.MOVED:
				ms += 130 * (e.get("data", {}).get("path", []) as Array).size()
			EventTypes.ROLL:
				ms += 900
			EventTypes.DAMAGE_APPLIED, EventTypes.SPELL_CAST, EventTypes.DIED, EventTypes.CONDITION_ADDED:
				ms += 350
	return mini(ms, 7000)
