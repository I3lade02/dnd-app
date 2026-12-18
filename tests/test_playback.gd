# test_playback.gd – klient přehrává serverové výsledky. Ruční posun času bez okna i reproduktorů.
extends "res://tests/test_base.gd"

const F = preload("res://tests/fixtures.gd")

var scene: Node
var player: EventPlayer
var grid: GridView
var dice: DicePopup
var cs: ClientState
var juice: Juice


func _setup() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	scene = Node.new()
	tree.root.add_child(scene)
	juice = Juice.new()
	juice.prefs_path = ""
	juice.sound = false
	scene.add_child(juice)
	cs = ClientState.new()
	cs.combat = {"creatures": {"a": F.hero("a", [1, 1]), "g": F.monster("goblin_warrior", "g", [2, 1])}}
	grid = GridView.new()
	grid.cs = cs
	scene.add_child(grid)
	grid.sync_from_state()
	dice = DicePopup.new()
	scene.add_child(dice)
	player = EventPlayer.new()
	player.cs = cs
	player.dice = dice
	player.grid = grid
	scene.add_child(player)


func _step(sec: float) -> void:
	dice._process(sec)
	grid._tick_fx(sec * Juice.speed())
	if player._timeline != null:
		player._timeline.custom_step(sec)


func test_attack_queue_crit_and_death() -> void:
	await _setup()
	var eng := F.engine()
	var state := F.start(eng, [cs.creature("a"), cs.creature("g")], F.grid())
	var r := F.act(eng, state, "a", {"type": "attack", "attack_id": "longsword", "target_id": "g"}, [20, 3, 4])
	player.enqueue(r["events"])
	cs.combat = state.data
	grid.sync_from_state()
	assert_true(Creature.is_dead(cs.creature("g")))
	assert_has(grid.pending_deaths, "g")
	assert_true(dice._is_nat(20))
	assert_true(dice._text.contains("KRITICKÝ ZÁSAH"))
	_step(1.61)
	assert_has(grid.lunges, "a")
	_step(0.15)
	assert_eq(dice._dice.size(), 2)
	assert_eq(dice._dice[0]["sides"], 8)
	assert_eq(dice._text, "2d8+3 = 10  (kritický zásah)")
	_step(1.16)
	assert_true(grid.cam_shake > 0.0 and grid.screen_flash > 0.0)
	assert_eq(grid.floaters[0]["text"], "-10")
	_step(0.36)
	assert_has(grid.dying, "g")
	assert_not_has(grid.pending_deaths, "g")
	_step(2.0)
	assert_false(grid.fx_active())
	assert_false(dice.is_busy())
	scene.free()


func test_advantage_bless_and_reroll() -> void:
	await _setup()
	var roll := {"kind": "attack", "roller_id": "a", "adv": "adv", "modifier": 5, "bless": 4,
		"results": [1, 20, 4], "kept": [20], "total": 29}
	player.enqueue([{"type": "roll", "data": roll}])
	assert_eq(dice._dice.size(), 2)
	assert_eq(dice._kept, 1)
	assert_true(dice._is_nat(20))
	assert_eq(dice._text, "+5 +4 (Bless) = 29")
	player.clear()
	var reroll := {"kind": "check", "roller_id": "a", "adv": "dis", "results": [1, 9, 3], "kept": [15],
		"modifier": -1, "bonus_dice": 3, "total": 17}
	player.enqueue([{"type": "roll", "data": reroll}])
	assert_eq(dice._dice[dice._kept]["value"], 15)
	assert_false(dice._is_nat(1))
	assert_eq(dice._text, "-1 +3 (Guidance) = 17")
	scene.free()


func test_healing_and_hidden_dice() -> void:
	await _setup()
	var h := {"kind": "heal", "roller_id": "a", "dice": "2d4", "modifier": 3, "results": [1, 3], "total": 7}
	player.enqueue([{"type": "roll", "data": h}])
	assert_eq(dice._text, "2d4+3 = 7")
	_step(1.16)
	var ev := {"type": Campaign.HIDDEN_ROLL, "data": {"dice": "2d12", "results": [11, 9], "total": 20}}
	player.enqueue([Visibility.filter_event(ev, "u", false, {}, {})])
	assert_false(dice.is_busy())
	player.enqueue([ev])
	assert_eq(dice._dice.size(), 2)
	assert_eq(dice._dice[0]["sides"], 12)
	assert_false(dice._is_nat(20))
	scene.free()


func test_missile_dice_and_shield() -> void:
	await _setup()
	var eng := F.engine()
	var state := F.start(eng, [F.premade("ch_elarin", "a", [1, 1], "u2"), cs.creature("g")], F.grid())
	var spell := {"type": "cast", "spell_id": "magic_missile", "targets": ["g", "g", "g"]}
	var r := F.act(eng, state, "a", spell, [1, 2, 3])
	player.enqueue(r["events"])
	assert_eq(grid.bolts.size(), 3)
	assert_ne(grid.bolts[0]["bend"], grid.bolts[1]["bend"])
	_step(0.31)
	assert_eq(dice._dice.map(func(d): return d["sides"]), [4, 4, 4])
	player.clear()
	player.enqueue([{"type": "attack_resolved", "data": {"attacker_id": "g", "target_id": "a", "hit": false, "shielded": true}}])
	_step(0.16)
	assert_false(grid.rings.is_empty())
	assert_true(grid.dodges.is_empty())
	scene.free()


func test_speed_switch_mid_move_and_disabled_fx() -> void:
	await _setup()
	player.enqueue([{"type": Exploration.TOKEN_MOVED, "data": {"token_id": "a", "path": [[1, 2], [1, 3], [1, 4]]}}])
	cs.creature("a")["pos"] = [1, 4]
	grid.sync_from_state()
	assert_eq(grid.vis_pos["a"], Vector2(1, 1))
	assert_eq(Juice.cycle_speed(), 2.0)
	_step(0.08)
	assert_between(grid.vis_pos["a"].y, 2.0, 3.0)
	assert_eq(Juice.cycle_speed(), 0.0)
	assert_eq(grid.vis_pos["a"], Vector2(1, 4))
	assert_true(grid.animating.is_empty())
	player.enqueue([{"type": "damage_applied", "data": {"target_id": "g", "amount": 9, "crit": true}},
		{"type": "roll", "data": {"kind": "attack", "results": [20]}}, {"type": "died", "data": {"creature_id": "g"}}])
	assert_false(grid.fx_active())
	assert_false(dice.is_busy())
	assert_true(player._timeline == null)
	assert_eq(Juice.cycle_speed(), 1.0)
	scene.free()


func test_undo_and_reconnect_cancel_old_visuals() -> void:
	await _setup()
	var roll := {"type": "roll", "seq": 1, "data": {"kind": "attack", "roller_id": "a", "results": [20]}}
	cs.handle(Protocol.EVENTS, {"events": [roll], "catch_up": true})
	assert_eq(cs.log.size(), 1)
	assert_false(dice.is_busy())
	player.enqueue([roll, {"type": "died", "data": {"creature_id": "g"}}])
	assert_true(dice.is_busy())
	player.enqueue([{"type": "undo", "data": {"group": "old"}}])
	assert_false(dice.is_busy())
	assert_true(grid.pending_deaths.is_empty())
	player.enqueue([{"type": "forced_movement", "data": {"creature_id": "a", "to": [9, 3]}}])
	assert_has(grid.animating, "a")
	cs.handle(Protocol.CAMPAIGN_SNAPSHOT, {"combat": cs.combat})
	assert_true(grid.animating.is_empty())
	assert_true(player._timeline == null)
	assert_eq(grid.vis_pos["a"], Vector2(1, 1))
	scene.free()


func test_audio_and_local_controls() -> void:
	await _setup()
	var controls := UITheme.playback_controls()
	scene.add_child(controls)
	for name in ["dice", "land", "hit", "crit", "miss", "heal", "spell", "death", "turn", "nat1", "ping", "step"]:
		var clip: AudioStreamWAV = juice._streams[name]
		assert_true(clip.get_length() > 0.0)
		assert_eq(clip.mix_rate, Juice.RATE)
	Juice.play("hit")
	assert_eq(juice._next, 0)
	controls.get_child(1).pressed.emit()
	assert_true(Juice.sound_on())
	assert_eq(juice._next, 1)
	controls.get_child(1).pressed.emit()
	assert_false(Juice.sound_on())
	assert_false(juice._players[0].playing)
	controls.get_child(0).pressed.emit()
	assert_eq(Juice.speed(), 2.0)
	assert_eq(controls.get_child(0).text, "Animace 2×")
	scene.free()
	assert_true(Juice.inst == null)
	# AudioServer uvolní zastavený stream při dalším mixování.
	await (Engine.get_main_loop() as SceneTree).create_timer(0.1).timeout
