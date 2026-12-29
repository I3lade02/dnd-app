# message_schema.gd – očista dat ze sítě dřív, než se k nim dostane router: správné typy, rozumné meze, žádné neznámé klíče
# u voleb postavy a akcí. Špatná hodnota se zahodí (server pak použije výchozí), nic se nevyhazuje jako chyba.
# Důvod: v GDScriptu „for x in 999999999“ server na minuty zasekne a int([]) přeruší funkci uprostřed.
class_name MessageSchema
extends RefCounted

enum {ANY, S, I, B, D, CELL, AS, AI, AC, AD, ACTION, CHOICES, CHANGES, STR_OR_CELL, MAP, ENCOUNTER, ENCOUNTERS}

const MAX_INT := 1000000000
const MAX_LIST := 20000
const MAX_DEPTH := 24

# Klíč zprávy → typ (stejný název znamená ve všech zprávách totéž; "to" je hráč i políčko).
const TOP := {"char_id": S, "to_char_id": S, "op": S, "mod": S, "actor_id": S, "creature_id": S, "target_id": S, "token_id": S, "map_id": S, "encounter_id": S, "campaign_id": S,
	"asset_id": S, "zone_id": S, "wiki_id": S, "post_id": S, "plan_id": S, "pin_id": S, "door_id": S, "area_id": S, "session_id": S, "req_id": S,
	"prompt_id": S, "roll_id": S, "upload_id": S, "user_id": S, "owner_user_id": S, "source_id": S, "monster_id": S, "id": S, "companion_id": S, "companion_of": S, "spell_id": S, "way": S, "controller": S, "form": S,
	"text": S, "title": S, "name": S, "note": S, "notes": S, "label": S, "goal": S, "reward": S, "dm_note": S, "description": S, "username": S,
	"password": S, "token": S, "invite_code": S, "code": S, "kind": S, "key": S, "status": S, "state": S, "adv": S, "choice": S, "option": S,
	"attack_id": S, "condition": S, "dice": S, "date": S, "time": S, "item": S, "resource": S, "response": S, "portrait": S, "token_color": S,
	"ambient": S, "mime": S, "sha256": S, "data_b64": S, "side": S, "view": S, "where": S, "oa_pref": S, "reason": S,
	"amount": I, "hp": I, "temp_hp": I, "xp": I, "gold": I, "qty": I, "dc": I, "delta": I, "levels": I, "seconds": I, "size": I, "from": I,
	"index": I, "last_seq": I, "min_players": I, "result": I, "width_px": I, "height_px": I,
	"public": B, "open": B, "hidden": B, "on": B, "enabled": B, "digital": B, "approved": B, "all": B, "safe": B, "roll_hp": B, "reveal_hidden": B,
	"physical": B, "locked": B, "secret": B, "interested": B, "revealed": B,
	"cells": AC, "cell": CELL, "order": AS, "char_ids": AS, "character_ids": AS, "creature_ids": AS, "tactic": S, "surprised": AS, "results": AI, "monsters": AD,
	"map": MAP, "encounter": ENCOUNTER, "encounters": ENCOUNTERS, "adventure": D, "adventure_id": S, "loot": D, "loot_id": S, "shop": D, "shop_id": S, "travel": D, "wiki": AD, "world": D, "obj": D, "safety": D, "light": D,
	"to": STR_OR_CELL, "action": ACTION, "choices": CHOICES, "changes": CHANGES}

const ACTION_KEYS := {"type": S, "attack_id": S, "target_id": S, "spell_id": S, "variant": S, "shove": S, "mode": S, "form": S, "damage_type": S, "option": S,
	"metamagic": S, "door_id": S, "mount_id": S, "trigger": S, "skill": S, "slot_level": I, "as_bonus": B, "as_haste": B, "free": B, "repeat": B, "empowered": B, "intervention": B,
	"targets": AS, "riders": AS, "point": CELL, "to": CELL, "path": AC}

# Volby postavy (tvorba): nic jiného si hráč poslat nemůže – ani vybavení, zlaťáky nebo zkušenosti.
const CHOICE_KEYS := {"name": S, "class": S, "species": S, "background": S, "lineage": S, "size": S, "ability_method": S, "extra_skill": S,
	"keen_senses": S, "fighting_style": S, "mi_spell": S, "origin_feat": S, "divine_order": S, "scholar": S, "subclass": S, "description": S,
	"portrait": S, "token_color": S, "level": I, "base_abilities": "ints", "background_bonus": "ints", "asi": "ints", "rolled": AI,
	"skills": AS, "expertise": AS, "weapon_masteries": AS, "cantrips": AS, "prepared": AS, "spellbook": AS, "mi_cantrips": AS, "skilled_skills": AS,
	"picks": "picks", "pick:land": AS}


# Vzory větších objektů od DM: podle typu hodnoty ve vzoru se hodnota přijme, nebo zahodí (null = cokoli).
const MAP_LIKE := {"id": "", "name": "", "version": 2, "cell_ft": 5, "width": 1, "height": 1, "blank": {"color": ""}, "layers": {"objects": [{}]},
	"grid": {"cols": 1, "rows": 1, "cell_px": 1.0, "offset_px": [0.0], "show": true, "opacity": 0.3, "color": ""},
	"walls": [{"id": "", "a": [0.0], "b": [0.0], "kind": "", "state": ""}],
	"regions": {"difficult": [[0]], "water": [[0]], "blocked": [[0]], "hazard": [[0]]},
	"areas": [{"id": "", "name": "", "cells": [[0]], "read_aloud": "", "dm_note": ""}],
	"spawns": [{"id": "", "kind": "", "side": "", "label": "", "cell": [0]}], "objects": [{"id": "", "kind": "", "cell": [0], "note": "", "name": "", "hidden": true, "deco": "", "state": "", "locked": true, "secret": true}],
	"light": {"ambient": "", "sources": [{"id": "", "kind": "", "pos": [0.0], "on": true}]},
	"vision": {"mode": "", "enabled": true, "explored": [], "revealed": []}}
const ENCOUNTER_LIKE := {"id": "", "name": "", "map_id": "", "notes": "", "party_cells": [[0]],
	"monsters": [{"monster_id": "", "name": "", "cell": [0], "hidden": true, "id": ""}]}


static func clean(p: Dictionary) -> Dictionary:
	var out := {}
	for k in p:
		var key := str(k)
		var v = typed(tame(p[k], 0), int(TOP.get(key, ANY)))
		if v != null or not TOP.has(key):
			out[key] = v
	return out


static func tame(v: Variant, depth: int) -> Variant:
	# Obecné meze: konečná a ne obří čísla, omezená hloubka a délka seznamů.
	if v is float or v is int:
		if v is float and not is_finite(v):
			return 0
		return clampf(v, -9.0e15, 9.0e15) if v is float else v
	if v is Array:
		if depth >= MAX_DEPTH:
			return []
		var a: Array = []
		for i in mini(v.size(), MAX_LIST):
			a.append(tame(v[i], depth + 1))
		return a
	if v is Dictionary:
		var d := {}
		if depth < MAX_DEPTH:
			for k in v:
				d[str(k)] = tame(v[k], depth + 1)
		return d
	return v


static func typed(v: Variant, t: int) -> Variant:
	# Hodnota v daném typu, nebo null, když se nehodí.
	match t:
		ANY:
			return v
		S:
			return v if v is String else (str(v) if v is int or v is float or v is bool else null)
		I:
			if v is String and v.is_valid_int():
				v = v.to_int()
			return clampi(int(v), -MAX_INT, MAX_INT) if v is int or v is float else null
		B:
			return bool(v) if v is bool or v is int or v is float else null
		D:
			return v if v is Dictionary else null
		CELL:
			if not (v is Array) or v.size() < 2 or not (v[0] is int or v[0] is float) or not (v[1] is int or v[1] is float):
				return null
			return [clampi(int(v[0]), -100000, 100000), clampi(int(v[1]), -100000, 100000)]
		STR_OR_CELL:
			return typed(v, CELL if v is Array else S)
		AS, AI, AC, AD:
			if not (v is Array):
				return null
			var et: int = {AS: S, AI: I, AC: CELL, AD: D}[t]
			var a: Array = []
			for x in v:
				var y = typed(x, et)
				if y != null:
					a.append(y)
			return a
		MAP:
			return like(v, MAP_LIKE)
		ENCOUNTER:
			return like(v, ENCOUNTER_LIKE)
		ENCOUNTERS:
			return like(v, [ENCOUNTER_LIKE])
		ACTION:
			return by_keys(v, ACTION_KEYS)
		CHOICES, CHANGES:
			return by_keys(v, CHOICE_KEYS)
	return null


static func like(v: Variant, sample: Variant) -> Variant:
	# Hodnota stejného tvaru jako vzor, nebo null. Klíče navíc zůstanou, seznamy přijdou o špatné položky.
	if sample == null:
		return v
	if sample is Dictionary:
		if not (v is Dictionary):
			return null
		var d := {}
		for k in v:
			if not sample.has(k):
				d[k] = v[k]
				continue
			var x = like(v[k], sample[k])
			if x != null:
				d[k] = x
		return d
	if sample is Array:
		if not (v is Array):
			return null
		if sample.is_empty():
			return v
		var a: Array = []
		for x in v:
			var y = like(x, sample[0])
			if y != null:
				a.append(y)
		# Políčko nebo bod bez obou souřadnic je k ničemu.
		return null if (sample[0] is int or sample[0] is float) and a.size() < 2 else a
	if sample is String:
		return typed(v, S)
	if sample is bool:
		return typed(v, B)
	return v if v is int or v is float else null


static func by_keys(v: Variant, keys: Dictionary) -> Variant:
	# Slovník jen se známými klíči ve správných typech.
	if not (v is Dictionary):
		return null
	var out := {}
	for k in keys:
		if not v.has(k):
			continue
		var x = null
		if keys[k] is String:
			x = _table(v[k], str(keys[k]))
		else:
			x = typed(v[k], int(keys[k]))
		if x != null:
			out[k] = x
	return out


static func _table(v: Variant, kind: String) -> Variant:
	# "ints": {klíč: číslo} (vlastnosti), "picks": {klíč: [volby]}.
	if not (v is Dictionary):
		return null
	var out := {}
	for k in v:
		if out.size() >= 40:
			break
		var x = typed(v[k], I if kind == "ints" else AS)
		if x != null:
			out[str(k)] = x
	return out
