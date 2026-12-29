# zones.gd – oblasti kouzel, které zůstávají na mapě (Darkness, Fog Cloud, Web, Grease, Spike Growth, Moonbeam…).
# Zóna leží v souboji: combat.zones[id] = {id, spell_id, name, source_id, slot, cells: [[x, y]…], obscure, difficult, silence, overgrown,
#   solid, enemies, enter, start, end, per_5ft, color, ends}. Vznikne sesláním (spell.zone), zmizí s koncentrací, novým sesláním nebo rukou DM.
# obscure: "heavy" (mlha – nevidí nikdo dovnitř, ven ani skrz) | "dark" (magická tma – totéž, jen Devil's Sight a truesight ji prohlédnou)
class_name Zones
extends RefCounted

static var _mask_cache: Dictionary = {}     # [oblasti, výhled, token] -> maska bez zakrytých políček


static func all(state: CombatState) -> Array:
	return state.data.get("zones", {}).values()


static func cell_set(z: Dictionary) -> Dictionary:
	return CellMask.from_list(z.get("cells", []))


static func at(state: CombatState, cells: Array) -> Array:
	# Zóny, do kterých zasahuje aspoň jedno z políček.
	var out: Array = []
	for z in all(state):
		var cs := cell_set(z)
		if cells.any(func(c): return cs.has(c)):
			out.append(z)
	return out


static func make(sp: Dictionary, caster_id: String, slot: int, cells: Array, id: String, concentration: bool) -> Dictionary:
	var z: Dictionary = sp["zone"]
	return {"id": id, "spell_id": str(sp.get("id", "")), "name": str(sp.get("name", "")), "source_id": caster_id, "slot": slot, "cells": cells,
		"obscure": str(z.get("obscure", "")), "difficult": bool(z.get("difficult", false)), "silence": bool(z.get("silence", false)), "overgrown": bool(z.get("overgrown", false)),
		"solid": bool(z.get("solid", false)), "enemies": bool(z.get("enemies", false)),
		"enter": bool(z.get("enter", false)), "start": bool(z.get("start", false)), "end": bool(z.get("end", false)),
		"per_5ft": z.get("per_5ft", {}).duplicate(), "color": str(z.get("color", "#8899aa")),
		"ends": {"type": "concentration", "of": caster_id} if concentration else {"type": "long"}}


static func in_silence(state: CombatState, c: Dictionary) -> bool:
	return at(state, Creature.footprint(c)).any(func(z): return bool(z.get("silence", false)))


# --- Zakrytí výhledu ------------------------------------------------------------------------

static func obscured_cells(zones: Array, devils_sight: bool) -> Dictionary:
	# Políčka, přes která tvor nevidí (magickou tmu Devil's Sight prohlédne).
	var out := {}
	for z in zones:
		var o := str(z.get("obscure", ""))
		if o == "heavy" or (o == "dark" and not devils_sight):
			out.merge(cell_set(z))
	return out


static func blocks_sight(cells: Dictionary, a: Vector2, b: Vector2) -> bool:
	# Prochází čára (body v políčkách) některým zakrytým políčkem? Vzorky po čtvrt políčku.
	if cells.is_empty():
		return false
	var n := maxi(1, int(ceil(a.distance_to(b) * 4.0)))
	return _hits(cells, a, b, n, 0, n)


static func _hits(cells: Dictionary, a: Vector2, b: Vector2, n: int, i0: int, i1: int) -> bool:
	for i in range(i0, i1 + 1):
		var p := a.lerp(b, float(i) / n)
		if cells.has(Vector2i(floori(p.x), floori(p.y))):
			return true
	return false


static func filter_mask(mask: PackedByteArray, w: int, zones: Array, cell: Vector2i, size: int, devils_sight: bool, blind_ft: int) -> PackedByteArray:
	# Políčka viditelná z tokenu po odečtení mlhy a magické tmy; vlastní prostor a dosah blindsight zůstanou.
	var obs := obscured_cells(zones, devils_sight)
	if obs.is_empty():
		return mask
	var key := [hash(obs), hash(mask), w, cell, size, blind_ft]
	if _mask_cache.has(key):
		return _mask_cache[key]
	var out := mask.duplicate()
	var o := Vector2(cell) + Vector2(size, size) * 0.5
	var box := Rect2(Vector2(obs.keys()[0]), Vector2.ONE)
	for c0 in obs:
		box = box.expand(Vector2(c0)).expand(Vector2(c0) + Vector2.ONE)
	for i in out.size():
		if out[i] == 0:
			continue
		var c := Vector2i(i % w, i / w)
		if TacticalGrid.rect_gap(cell, size, c, 1) * 5 <= blind_ft or Rect2i(cell, Vector2i(size, size)).has_point(c):
			continue
		var e := Vector2(c) + Vector2(0.5, 0.5)
		var t := _clip(o, e, box)
		if t.x > t.y:
			continue        # čára oblast úplně míjí
		var n := maxi(1, int(ceil(o.distance_to(e) * 4.0)))
		if _hits(obs, o, e, n, floori(t.x * n), mini(n, ceili(t.y * n))):
			out[i] = 0
	if _mask_cache.size() > 128:
		_mask_cache.clear()
	_mask_cache[key] = out
	return out


static func _clip(a: Vector2, b: Vector2, box: Rect2) -> Vector2:
	# Úsek čáry a → b (0–1) uvnitř obdélníku; x > y = mimo.
	var t := Vector2(0, 1)
	for k in 2:
		var d := b[k] - a[k]
		if absf(d) < 1e-9:
			if a[k] < box.position[k] or a[k] > box.end[k]:
				return Vector2(1, 0)
			continue
		var t1 := (box.position[k] - a[k]) / d
		var t2 := (box.end[k] - a[k]) / d
		t.x = maxf(t.x, minf(t1, t2))
		t.y = minf(t.y, maxf(t1, t2))
	return t


# --- Spouštění účinků --------------------------------------------------------------------------

static func hit_step(z: Dictionary, cid: String) -> Dictionary:
	return {"op": "magic.zone_hit", "zone": z["id"], "target": cid}


static func trigger_steps(state: CombatState, cid: String, when: String) -> Array:
	# when: "start" | "end" – tvor začíná / končí tah v zóně.
	var c := state.creature(cid)
	if not Creature.is_active(c):
		return []
	return at(state, Creature.footprint(c)).filter(func(z): return bool(z.get(when, false)) and applies(state, z, c)).map(func(z): return hit_step(z, cid))


static func applies(state: CombatState, z: Dictionary, c: Dictionary) -> bool:
	# Zóny jen proti nepřátelům sesilatele (Guardian of Faith, Faithful Hound, Conjure Elemental).
	return not bool(z.get("enemies", false)) or Creature.is_hostile(state.creature(str(z.get("source_id", ""))), c)


static func entered(state: CombatState, c: Dictionary, from: Vector2i, to: Vector2i) -> Array:
	# Zóny s účinkem při vstupu, do kterých tvor krokem from → to právě vešel.
	var before := Creature.footprint(c, from)
	var out: Array = []
	for z in at(state, Creature.footprint(c, to)):
		if bool(z.get("enter", false)) and applies(state, z, c):
			var cs := cell_set(z)
			if not before.any(func(x): return cs.has(x)):
				out.append(z)
	return out


static func path_warning(state: CombatState, c: Dictionary, path: Array) -> Array:
	# Názvy zón, které cesta zasáhne (varování v náhledu pohybu).
	var out: Array = []
	var from := Creature.pos(c)
	for p in path:
		var hits := entered(state, c, from, p)
		hits.append_array(at(state, Creature.footprint(c, p)).filter(func(z): return not z.get("per_5ft", {}).is_empty()))
		for z in hits:
			if not out.has(str(z["name"])):
				out.append(str(z["name"]))
		from = p
	return out
