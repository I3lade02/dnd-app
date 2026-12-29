# combat_state.gd – stav souboje: tvorové, iniciativa, kolo, tah, mřížka, nastavení.
# Data jsou čistý Dictionary (`data`), aby šla ukládat do JSON a posílat po síti.
# Stav mění JEN RulesEngine.apply(state, event) – nikdy přímo UI ani server.
class_name CombatState
extends RefCounted

var data: Dictionary = {}
var _grid: TacticalGrid = null
var _grid_free: TacticalGrid = null


static func empty() -> Dictionary:
	return {
		"id": "", "active": false, "round": 0, "turn_index": -1, "turn_id": 0,
		"order": [], "initiative": {}, "creatures": {}, "grid": {"version": 2, "w": 1, "h": 1, "walls": [], "regions": {}},
		"map_id": "", "encounter_id": "",
		"settings": {"reaction_timeout": 30, "monster_rolls_public": false, "knockout_monsters": false},
		"physical": {}, "oa_pref": {}, "next_eid": 1, "next_prompt": 1,
	}


func _init(d: Dictionary = {}) -> void:
	data = d if not d.is_empty() else CombatState.empty()


static func from_dict(d: Dictionary) -> CombatState:
	return CombatState.new(d)


func to_dict() -> Dictionary:
	return data


func duplicate_state() -> CombatState:
	return CombatState.new(data.duplicate(true))


func grid() -> TacticalGrid:
	if _grid == null:
		_grid = TacticalGrid.from_data(_solid_grid())
		for z in Zones.all(self):
			var bit := TacticalGrid.R_OVERGROWN if bool(z.get("overgrown", false)) else (TacticalGrid.R_DIFFICULT if bool(z.get("difficult", false)) else 0)
			if bit != 0:
				for c in Zones.cell_set(z):
					if _grid.in_bounds(c):
						_grid.regions[_grid.idx(c)] |= bit
	return _grid


func _solid_grid() -> Dictionary:
	# Data mapy i s kouzelnými zdmi (Wall of Stone, Wall of Force): jejich políčka jsou nepřístupná jako skála.
	var gd: Dictionary = data.get("grid", {})
	var solid: Array = []
	for z in Zones.all(self):
		if bool(z.get("solid", false)):
			solid.append_array(z.get("cells", []))
	if solid.is_empty() or not (gd.get("regions") is Dictionary):
		return gd
	var out := gd.duplicate()
	out["regions"] = gd["regions"].duplicate()
	out["regions"]["blocked"] = gd["regions"].get("blocked", []) + solid
	return out


func grid_for(c: Dictionary) -> TacticalGrid:
	# Mřížka pro pohyb tvora; s Freedom of Movement bez obtížného terénu.
	if not Creature.has_effect(c, "free_move"):
		return grid()
	if _grid_free == null:
		_grid_free = TacticalGrid.from_data(_solid_grid())
		for i in _grid_free.regions.size():
			_grid_free.regions[i] &= ~(TacticalGrid.R_DIFFICULT | TacticalGrid.R_WATER | TacticalGrid.R_OVERGROWN)
	return _grid_free


func spell_aura(c: Dictionary, kind: String) -> Dictionary:
	# Účinek kouzla vyzařujícího z tvora na jeho stranu (Aura of Life), v jehož dosahu c stojí; {} = žádný.
	for o in creatures():
		for e in Creature.effects_of(o, kind):
			if (o["id"] == c.get("id") or Creature.is_ally(o, c)) and gap_ft(o, c) <= int(e.get("radius_ft", 30)):
				return e
	return {}


func invalidate_grid() -> void:
	_grid = null
	_grid_free = null


# --- Tvorové ------------------------------------------------------------------

func creature(id: String) -> Dictionary:
	return data.get("creatures", {}).get(id, {})


func has_creature(id: String) -> bool:
	return data.get("creatures", {}).has(id)


func creatures() -> Array:
	return data.get("creatures", {}).values()


func creature_ids() -> Array:
	return data.get("creatures", {}).keys()


func current_id() -> String:
	var order: Array = data.get("order", [])
	var i := int(data.get("turn_index", -1))
	if i < 0 or i >= order.size():
		return ""
	return order[i]


func current() -> Dictionary:
	return creature(current_id())


func acts_now(cid: String) -> bool:
	# Je na tahu tenhle tvor, nebo oř, kterého vede jezdec na tahu?
	return current_id() == cid or Riding.acts_with_rider(self, creature(cid))


func is_active() -> bool:
	return bool(data.get("active", false))


func turn_id() -> int:
	return int(data.get("turn_id", 0))


func creature_cells(exclude: Array = []) -> Dictionary:
	# Vector2i -> id živých tvorů (mrtví neblokují).
	var out := {}
	for c in creatures():
		if exclude.has(c["id"]) or not Creature.blocks_space(c):
			continue
		for cell in Creature.footprint(c):
			out[cell] = c["id"]
	return out


func fits(c: Dictionary, cell: Vector2i, n: int) -> bool:
	# Vejde se tvor (n×n) na místo? Volná políčka na mapě a žádná zeď uvnitř jeho prostoru.
	var g := grid()
	var others := creature_cells([c["id"]])
	for dy in n:
		for dx in n:
			var p := cell + Vector2i(dx, dy)
			if g.is_blocked(p) or others.has(p):
				return false
			if (dx > 0 and not g.can_step(p - Vector2i(1, 0), p)) or (dy > 0 and not g.can_step(p - Vector2i(0, 1), p)):
				return false
	return true


func nearest_free(c: Dictionary, n: int, max_r: int = 3) -> Vector2i:
	# Nejbližší místo, kam se tvor vejde: nejdřív tak, aby stál i na svém původním políčku. (-1, -1) = není.
	var pos := Creature.pos(c)
	for dy in n:
		for dx in n:
			if fits(c, pos - Vector2i(dx, dy), n):
				return pos - Vector2i(dx, dy)
	for r in range(1, max_r + 1):
		for y in range(pos.y - r, pos.y + r + 1):
			for x in range(pos.x - r, pos.x + r + 1):
				var p := Vector2i(x, y)
				if TacticalGrid.dist_cells(p, pos) == r and fits(c, p, n) and grid().has_los(pos, p):
					return p
	return Vector2i(-1, -1)


func creature_at(cell: Vector2i) -> String:
	for c in creatures():
		if not Creature.blocks_space(c):
			continue
		if Creature.footprint(c).has(cell):
			return c["id"]
	return ""


func occupancy_for(mover: Dictionary) -> Dictionary:
	# Pravidla 2024: projít lze prostorem spojence, tvora Incapacitated, Tiny tvora nebo tvora
	# o 2+ velikosti většího/menšího (Halfling Nimbleness: stačí o 1 větší). Je to obtížný terén.
	var out := {}
	var ms := Ability.size_index(str(mover.get("size", "medium")))
	for c in creatures():
		if c["id"] == mover["id"] or not Creature.blocks_space(c):
			continue
		var cs := Ability.size_index(str(c.get("size", "medium")))
		var passable := false
		if not Creature.is_hostile(mover, c) or Creature.has_feature(mover, "incorporeal") or Creature.has_feature(mover, "swarm") or Creature.has_feature(c, "swarm"):
			passable = true
		elif Conditions.is_incapacitated(c) or Creature.is_down(c):
			passable = true
		elif str(c.get("size", "")) == "tiny" or absi(cs - ms) >= 2:
			passable = true
		elif Creature.has_feature(mover, "halfling_nimbleness") and cs - ms >= 1:
			passable = true
		for cell in Creature.footprint(c):
			out[cell] = "pass" if passable else "block"
	return out


func gap_ft(a: Dictionary, b: Dictionary) -> int:
	# Vzdálenost mezi dvěma tvory ve stopách (sousedící = 5 ft).
	return TacticalGrid.rect_gap(Creature.pos(a), Creature.size_cells(a), Creature.pos(b), Creature.size_cells(b)) * 5


func gap_ft_at(a: Dictionary, a_pos: Vector2i, b: Dictionary) -> int:
	return TacticalGrid.rect_gap(a_pos, Creature.size_cells(a), Creature.pos(b), Creature.size_cells(b)) * 5


func nearest_cells(a: Dictionary, b: Dictionary) -> Array:
	# Dvojice buněk (útočník, cíl) s nejmenší vzdáleností – pro výhled/krytí u velkých tvorů.
	var best: Array = [Creature.pos(a), Creature.pos(b)]
	var bd := 1 << 30
	for ca in Creature.footprint(a):
		for cb in Creature.footprint(b):
			var d := TacticalGrid.dist_cells(ca, cb)
			if d < bd:
				bd = d
				best = [ca, cb]
	return best


func has_los_between(a: Dictionary, b: Dictionary) -> bool:
	for ca in Creature.footprint(a):
		for cb in Creature.footprint(b):
			if grid().has_los(ca, cb):
				return true
	return false


func light_levels() -> PackedByteArray:
	# Osvětlení políček (prázdné = všude jasno) – LightMap si výsledek pamatuje.
	if LightMap.is_plain(data.get("grid", {}).get("light")):
		return PackedByteArray()
	return LightMap.levels(data["grid"], grid(), LightMap.carriers(creatures()))


func in_shadow(c: Dictionary) -> bool:
	# Celý v přítmí, tmě nebo magické tmě?
	var lv := light_levels()
	var dark := {}
	for z in Zones.all(self):
		if str(z.get("obscure", "")) == "dark":
			dark.merge(Zones.obscured_cells([z], false))
	for x in Creature.footprint(c):
		var i: int = x.y * grid().w + x.x
		if not dark.has(x) and (lv.is_empty() or i < 0 or i >= lv.size() or lv[i] == LightMap.BRIGHT):
			return false
	return true


func in_sunlight(c: Dictionary) -> bool:
	# Stojí tvor na slunci (mapa pod sluncem, kouzlo Daylight)? Magická tma a hustá mlha ho zastíní.
	if c.is_empty():
		return false
	var cells := Creature.footprint(c)
	if not data.get("zones", {}).is_empty():
		var obs := Zones.obscured_cells(Zones.all(self), false)
		cells = cells.filter(func(x): return not obs.has(x))
	return LightMap.in_sun(data.get("grid", {}), grid(), LightMap.sun_carriers(creatures()), cells)


func sun_hurts(c: Dictionary, save: bool = false) -> bool:
	# Nevýhoda na slunci: Sunlight Sensitivity (útoky a ověření), Sunlight Weakness (i záchrany).
	return (Creature.has_feature(c, "sunlight_weakness") or (not save and Creature.has_feature(c, "sunlight_sensitivity"))) and in_sunlight(c)


func can_see(viewer: Dictionary, target: Dictionary) -> bool:
	# Vidí, když je výhled, tvor není oslepený, cíl není neviditelný a není ve tmě mimo dosah darkvision.
	# Blindsight a truesight platí ve svém dosahu i bez světla a proti neviditelným (blindsight i pro oslepené).
	if viewer.is_empty() or target.is_empty():
		return false
	if not has_los_between(viewer, target):
		return false
	var dist := gap_ft(viewer, target)
	if dist <= int(viewer.get("blindsight", 0)):
		return true
	if Conditions.has(viewer, "blinded"):
		return false
	var truesight := Creature.has_feature(viewer, "truesight") or dist <= int(viewer.get("truesight", 0))
	if Conditions.has(target, "invisible") and not truesight and not Creature.has_effect(viewer, "see_invisible"):
		return false
	if not data.get("zones", {}).is_empty():
		# Mlha a magická tma: dovnitř, ven ani skrz není vidět.
		var obs := Zones.obscured_cells(Zones.all(self), truesight or Creature.has_feature(viewer, "devils_sight"))
		if not obs.is_empty():
			var cells := nearest_cells(viewer, target)
			if Zones.blocks_sight(obs, TacticalGrid.center(cells[0]), TacticalGrid.center(cells[1])):
				return false
	return truesight or target_lit(viewer, target)


func target_lit(viewer: Dictionary, target: Dictionary) -> bool:
	# Je aspoň jedno políčko cíle osvětlené, nebo v dosahu darkvision?
	var lv := light_levels()
	if lv.is_empty():
		return true
	var dv := Creature.darkvision(viewer)
	for cell in Creature.footprint(target):
		if grid().in_bounds(cell) and LightMap.seen_at(lv[grid().idx(cell)],
				TacticalGrid.rect_gap(Creature.pos(viewer), Creature.size_cells(viewer), cell, 1) * 5, dv):
			return true
	return false


func wall_cover_between(attacker: Dictionary, target: Dictionary) -> int:
	# Krytí jen od zdí (bez tvorů) – útok na blízko ani příležitostný útok přes zeď či okno nejde.
	var cells := nearest_cells(attacker, target)
	return grid().wall_cover(cells[0], cells[1])


func someone_in_doorway(door_id: String) -> bool:
	# Stojí někdo přímo v průchodu dveří (políčko, kterým úsečka dveří vede)?
	var d := grid().door(door_id)
	if d.is_empty():
		return false
	var a := MapData.pt(d.get("a", [0, 0]))
	var b := MapData.pt(d.get("b", [0, 0]))
	for c in creatures():
		if Creature.is_dead(c):
			continue
		for cell in Creature.footprint(c):
			if TacticalGrid.seg_dist(TacticalGrid.center(cell), a, b) < 0.45:
				return true
	return false


func cover_between(attacker: Dictionary, target: Dictionary) -> int:
	var cells := nearest_cells(attacker, target)
	# Jezdec a jeho oř si navzájem nekryjí výhled
	var others := creature_cells([attacker["id"], target["id"], attacker.get("mount", ""), target.get("mount", ""), attacker.get("rider", ""), target.get("rider", "")])
	var blockers := {}
	for k in others:
		blockers[k] = true
	return grid().cover(cells[0], cells[1], blockers)


func enemies_of(c: Dictionary) -> Array:
	var out: Array = []
	for o in creatures():
		if Creature.is_hostile(c, o) and not Creature.is_dead(o):
			out.append(o)
	return out


func allies_of(c: Dictionary) -> Array:
	var out: Array = []
	for o in creatures():
		if Creature.is_ally(c, o) and not Creature.is_dead(o):
			out.append(o)
	return out


func in_trace_aura(c: Dictionary) -> bool:
	# Pass without Trace: sesilatel a jeho spojenci do 30 stop mají +10 ke Stealth.
	for o in creatures():
		if Creature.has_effect(o, "trace_aura") and (o["id"] == c.get("id") or (Creature.is_ally(o, c) and gap_ft(o, c) <= 30)):
			return true
	return false


func in_authority_aura(c: Dictionary) -> bool:
	# Aura of Authority (Hobgoblin Captain): velitel a spojenci do 10 stop, pokud není Incapacitated.
	return not aura_sources(c, "aura_of_authority").is_empty()


func aura_sources(c: Dictionary, feature: String) -> Array:
	# Tvorové, v jejichž auře (10 stop, jen pro ně a spojence) tvor stojí. Incapacitated nositel auru nemá.
	var out: Array = []
	for o in creatures():
		if Creature.has_feature(o, feature) and Creature.is_active(o) and not Conditions.is_incapacitated(o) \
				and (o["id"] == c.get("id") or (Creature.is_ally(o, c) and gap_ft(o, c) <= 10)):
			out.append(o)
	return out


func protection_aura(c: Dictionary) -> int:
	# Aura of Protection (Paladin 6): +Charisma na záchrany, aspoň +1; víc paladinů se nesčítá.
	var best := 0
	for o in aura_sources(c, "aura_of_protection"):
		best = maxi(best, maxi(1, Creature.amod(o, "cha")))
	return best


func aura_immune(c: Dictionary, cond: String) -> bool:
	# Aura of Devotion (Charmed) a Aura of Courage (Frightened).
	var f: String = {"charmed": "aura_of_devotion", "frightened": "aura_of_courage"}.get(cond, "")
	return f != "" and not aura_sources(c, f).is_empty()


func setting(key: String, default_value = null):
	return data.get("settings", {}).get(key, default_value)


func is_physical(user_id: String) -> bool:
	return bool(data.get("physical", {}).get(user_id, false))


func oa_pref(user_id: String) -> String:
	return str(data.get("oa_pref", {}).get(user_id, "ask"))
