# test_undo.gd – undo poslední akce = přehrání logu bez vrácené skupiny.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _fight() -> Dictionary:
	var eng := F.engine()
	var setup := {"combat_id": "u", "grid": F.grid(), "creatures": {
		"hero": F.hero("hero", [1, 1]), "g": F.monster("goblin_warrior", "g", [2, 1])}}
	var st := CombatState.new()
	var evs: Array = []
	evs.append_array(eng.start_combat(st, setup, Dice.new(5))["events"])
	return {"eng": eng, "st": st, "events": evs}


func _do(f: Dictionary, actor: String, action: Dictionary, forced: Array) -> void:
	var d := Dice.new(3)
	d.force(forced)
	var r: Dictionary = f["eng"].resolve(f["st"], actor, action, d)
	f["events"].append_array(r["events"])


func test_undo_last_attack() -> void:
	var f := _fight()
	var st: CombatState = f["st"]
	var cur := st.current_id()
	var other := "g" if cur == "hero" else "hero"
	var atk: String = st.creature(cur)["attacks"][0]["id"]
	var hp_before := int(st.creature(other)["hp"])
	var hash_before := Replay.state_hash(Replay.replay_combat(f["events"]))
	_do(f, cur, {"type": "attack", "attack_id": atk, "target_id": other}, [19, 2])
	assert_true(int(st.creature(other)["hp"]) < hp_before)
	var g := Replay.last_undoable_group(f["events"])
	assert_ne(g, "")
	f["events"].append({"type": EventTypes.UNDO, "group": "undo1", "data": {"group": g}})
	var after := Replay.replay_combat(f["events"])
	assert_eq(int(after.creature(other)["hp"]), hp_before)
	assert_eq(Replay.state_hash(after), hash_before, "stav jako před útokem")


func test_undo_move_and_cannot_undo_start() -> void:
	var f := _fight()
	var st: CombatState = f["st"]
	var cur := st.current_id()
	var pos0: Array = st.creature(cur)["pos"].duplicate()
	_do(f, cur, {"type": "dash"}, [])
	f["events"].append({"type": EventTypes.UNDO, "group": "u1", "data": {"group": Replay.last_undoable_group(f["events"])}})
	var after := Replay.replay_combat(f["events"])
	assert_eq(after.creature(cur)["turn"]["move_left"], 30, "Dash vrácen")
	assert_eq(after.creature(cur)["pos"], pos0)
	# Další undo: start souboje (včetně iniciativy) vrátit nejde.
	assert_eq(Replay.last_undoable_group(f["events"]), "")


func test_double_undo() -> void:
	var f := _fight()
	var st: CombatState = f["st"]
	var cur := st.current_id()
	_do(f, cur, {"type": "dodge"}, [])
	_do(f, cur, {"type": "end_turn"}, [])
	var g1 := Replay.last_undoable_group(f["events"])
	f["events"].append({"type": EventTypes.UNDO, "group": "u1", "data": {"group": g1}})
	var g2 := Replay.last_undoable_group(f["events"])
	assert_ne(g1, g2)
	f["events"].append({"type": EventTypes.UNDO, "group": "u2", "data": {"group": g2}})
	var after := Replay.replay_combat(f["events"])
	assert_eq(after.current_id(), cur)
	assert_false(Creature.has_effect(after.creature(cur), "dodge"))
