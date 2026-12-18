# test_concentration.gd – koncentrace: záchrana Con při zranění (DC max(10, polovina)), ztráta ukončí
# efekty, nové soustředné kouzlo ukončí staré, Incapacitated ji ruší.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")


func _setup() -> Array:
	var eng := F.engine()
	var mara := F.premade("ch_mara", "mara", [1, 1], "u3")
	var st := F.start(eng, [mara, F.hero("ally", [2, 2]), F.monster("goblin_warrior", "g", [2, 1])], F.grid())
	var r := F.act(eng, st, "mara", {"type": "cast", "spell_id": "bless", "targets": ["ally", "mara"]})
	assert_true(r["ok"], r["reason"])
	return [eng, st]


func _goblin_turn(s: Array) -> void:
	var st: CombatState = s[1]
	st.data["turn_index"] = 2
	st.data["turn_id"] = 50
	st.creature("g")["turn"] = {"action": 1, "bonus": 1, "reaction": 1, "move_left": 30, "attacks_left": 0}


func test_damage_triggers_save_and_loss_ends_effects() -> void:
	var s := _setup()
	_goblin_turn(s)
	# zásah 6 → DC 10; hod 2 + Con 2 (+ bless 1) = 5 → ztráta
	var r := F.act(s[0], s[1], "g", {"type": "attack", "attack_id": "scimitar", "target_id": "mara"}, [18, 4, 2, 1])
	assert_true(r["ok"], r["reason"])
	var sv := F.find(r["events"], "save_resolved")
	assert_eq(sv.size(), 1)
	assert_eq(sv[0]["data"]["dc"], 10)
	assert_true(s[1].creature("mara")["concentration"].is_empty())
	assert_false(Creature.has_effect(s[1].creature("ally"), "bless"), "bless zmizel i ze spojence")
	assert_eq(F.find(r["events"], "concentration_ended").size(), 1)


func test_successful_save_keeps() -> void:
	var s := _setup()
	_goblin_turn(s)
	F.act(s[0], s[1], "g", {"type": "attack", "attack_id": "scimitar", "target_id": "mara"}, [18, 4, 15, 1])
	assert_eq(s[1].creature("mara")["concentration"].get("spell_id", ""), "bless")
	assert_true(Creature.has_effect(s[1].creature("ally"), "bless"))


func test_dc_half_damage() -> void:
	var s := _setup()
	var eng: RulesEngine = s[0]
	var ctx := ResolutionContext.new()
	ctx.push_back([{"op": "dmg.apply", "target": "mara", "parts": [{"amount": 9, "type": "fire"}], "source": "g"}])
	s[1].creature("mara")["hp"] = 50
	s[1].creature("mara")["hp_max"] = 50
	ctx.steps[0]["parts"][0]["amount"] = 24
	eng.dice = Dice.new(1)
	eng.dice.force([20])
	var r := eng.run(s[1], ctx)
	assert_eq(F.find(r["events"], "save_resolved")[0]["data"]["dc"], 12, "polovina z 24")


func test_new_concentration_spell_ends_old() -> void:
	var s := _setup()
	var mara: Dictionary = s[1].creature("mara")
	mara["turn"]["bonus"] = 1
	s[0].set_flag(s[1], ResolutionContext.new(), "mara", "slot_spent", false)
	var r := F.act(s[0], s[1], "mara", {"type": "cast", "spell_id": "shield_of_faith", "targets": ["mara"], "free": true})
	assert_true(r["ok"], r["reason"])
	assert_eq(s[1].creature("mara")["concentration"].get("spell_id", ""), "shield_of_faith")
	assert_false(Creature.has_effect(s[1].creature("ally"), "bless"))


func test_incapacitated_ends() -> void:
	var s := _setup()
	s[0].add_condition(s[1], ResolutionContext.new(), "mara", "stunned", "g")
	assert_true(s[1].creature("mara")["concentration"].is_empty())
	assert_false(Creature.has_effect(s[1].creature("ally"), "bless"))
