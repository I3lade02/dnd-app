# replay.gd – přehrání logu událostí (deterministicky, hody se čtou z událostí), undo (přehrání bez
# vrácených skupin) a snapshoty. Funguje nad souborovými událostmi souboje i nad celým logem kampaně.
class_name Replay
extends RefCounted


static func undone_groups(events: Array) -> Dictionary:
	# Skupiny vrácené událostí "undo" (a undo lze vrátit "redo" – ve v1 jen undo).
	var out := {}
	for e in events:
		if e.get("type", "") == EventTypes.UNDO:
			out[str(e.get("data", {}).get("group", ""))] = true
	return out


static func replay_combat(events: Array, from_state: Dictionary = {}) -> CombatState:
	var st := CombatState.new(from_state.duplicate(true) if not from_state.is_empty() else {})
	var skip := undone_groups(events)
	for e in events:
		if e.get("type", "") == EventTypes.UNDO:
			continue
		if skip.has(str(e.get("group", ""))):
			continue
		EventApplier.apply(st, e)
	return st


static func last_undoable_group(events: Array, stop_types: Array = [EventTypes.COMBAT_STARTED]) -> String:
	# Poslední skupina, kterou lze vrátit (nevrácená, ne start souboje).
	var skip := undone_groups(events)
	for i in range(events.size() - 1, -1, -1):
		var e: Dictionary = events[i]
		var g: String = str(e.get("group", ""))
		if e.get("type", "") == EventTypes.UNDO or g == "" or skip.has(g):
			continue
		if stop_types.has(e.get("type", "")):
			return ""
		# Skupina nesmí obsahovat start souboje.
		for e2 in events:
			if str(e2.get("group", "")) == g and stop_types.has(e2.get("type", "")):
				return ""
		return g
	return ""


static func state_hash(state: CombatState) -> String:
	return JSON.stringify(JsonUtil.normalize(state.data), "", true).sha256_text()
