extends SceneTree

## Headless Blazium / Godot test suite for Deep Claim (Minimal 2-button Arcade Digging Battler).

var failures: Array[String] = []
var boot_arcade: MainArcade = null
var boot_frames: int = 0


func _initialize() -> void:
	_test_rng_determinism()
	_test_full_matches_and_replay_parity()
	_test_dash_smash_and_counter_window()
	_test_bomb_doubles_pot()
	_test_lift_banking_and_crown_bounty()

	var packed := load("res://scenes/main.tscn") as PackedScene
	_assert_true(packed != null, "Failed to load res://scenes/main.tscn")
	if packed != null:
		boot_arcade = packed.instantiate() as MainArcade
		_assert_true(boot_arcade != null, "Root of main.tscn must be MainArcade")
		if boot_arcade != null:
			root.add_child(boot_arcade)


func _process(_delta: float) -> bool:
	boot_frames += 1
	if boot_frames < 2:
		return false

	_verify_booted_main_scene()
	if boot_arcade != null:
		boot_arcade.free()
		boot_arcade = null

	if failures.is_empty():
		print("ok: all Deep Claim 0.4 arcade and scene boot tests passed")
		quit(0)
	else:
		for f in failures:
			push_error("FAIL: " + f)
		quit(1)
	return true


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)


func _test_rng_determinism() -> void:
	var a := DeepRng.new(77777)
	var b := DeepRng.new(77777)
	for _i in range(32):
		_assert_true(a.next_u32() == b.next_u32(), "DeepRng sequence diverged on identical seed")


func _test_full_matches_and_replay_parity() -> void:
	for s in range(1, 5):
		var seed_val: int = 2000 + s * 91
		var a := _run_bot_match(seed_val)
		var b := _run_bot_match(seed_val)
		_assert_true(a.match_over, "Match seed %d did not finish" % seed_val)
		_assert_true(a.winner_seat >= 0 and a.winner_seat < 4, "Invalid winner seat on seed %d" % seed_val)
		_assert_true(a.state_hash() == b.state_hash(), "Replay hash mismatch on seed %d" % seed_val)
		_assert_true(a.vault_unlocked, "Bottom Vault should unlock during 60s match")
		_assert_true(a.pot_multiplier <= ArenaSim.MAX_MULTIPLIER, "Pot multiplier exceeded cap")


func _run_bot_match(seed_val: int) -> ArenaSim:
	var sim := ArenaSim.new()
	sim.start_match(seed_val, [])
	var steps: int = 0
	while not sim.match_over and steps < 1400:
		steps += 1
		sim.step_tick(0.05)
	return sim


func _test_dash_smash_and_counter_window() -> void:
	var sim := ArenaSim.new()
	sim.start_match(101, [0, 1])
	sim.grid[2][4]["kind"] = ArenaSim.T_EMPTY
	sim.grid[2][5]["kind"] = ArenaSim.T_EMPTY
	sim.dwarves[0]["x"] = 4.1
	sim.dwarves[0]["y"] = 2.5
	sim.dwarves[0]["fx"] = 1.0
	sim.dwarves[0]["fy"] = 0.0
	sim.dwarves[1]["x"] = 4.7
	sim.dwarves[1]["y"] = 2.5
	sim.dwarves[1]["carry"] = 40
	sim.dwarves[1]["cd_dash"] = 1.5

	_assert_true(sim.trigger_ability(0, "dash"), "Seat 0 dash must trigger")
	sim.step_tick(ArenaSim.TICK_DT)
	_assert_true(int(sim.dwarves[1]["carry"]) < 40, "Dash smash must pop gold off rival")
	_assert_true(sim.gems.size() > 0, "Popped gold must spawn snatchable gems")
	_assert_true(float(sim.dwarves[1]["bump_window"]) > 0.0, "Smashed dwarf must receive counter-dash window")
	_assert_true(sim.trigger_ability(1, "dash"), "Smashed dwarf must be able to counter-dash")


func _test_bomb_doubles_pot() -> void:
	var sim := ArenaSim.new()
	sim.start_match(202, [0, 1, 2, 3])
	sim.dwarves[0]["x"] = 4.5
	sim.dwarves[0]["y"] = 4.5
	var m_before: int = sim.pot_multiplier
	_assert_true(sim.trigger_ability(0, "blast"), "Boom x2 must drop bomb")
	for _i in range(70):
		sim.step_tick(ArenaSim.TICK_DT)
	_assert_true(sim.pot_multiplier == mini(ArenaSim.MAX_MULTIPLIER, m_before * 2), "Boom x2 must double Guild Pot")


func _test_lift_banking_and_crown_bounty() -> void:
	var sim := ArenaSim.new()
	sim.start_match(303, [0, 1])
	# Walk into top LIFT with 40g carry -> banks gold + Pot slice
	sim.dwarves[0]["x"] = 5.5
	sim.dwarves[0]["y"] = 0.5
	sim.dwarves[0]["carry"] = 40
	sim.step_tick(ArenaSim.TICK_DT)
	_assert_true(int(sim.dwarves[0]["carry"]) == 0, "Entering LIFT must bank carry")
	_assert_true(int(sim.dwarves[0]["banked"]) > 40, "Banking >= 30g at LIFT must claim Pot bonus")

	# Smash Crown leader for bounty
	sim.grid[3][4]["kind"] = ArenaSim.T_EMPTY
	sim.grid[3][5]["kind"] = ArenaSim.T_EMPTY
	sim.dwarves[1]["x"] = 4.7
	sim.dwarves[1]["y"] = 3.5
	sim.dwarves[1]["carry"] = 50
	sim.crown_seat = 1
	sim.dwarves[0]["x"] = 4.1
	sim.dwarves[0]["y"] = 3.5
	sim.dwarves[0]["fx"] = 1.0
	sim.dwarves[0]["fy"] = 0.0
	sim.dwarves[0]["cd_dash"] = 0.0
	var b_before: int = int(sim.dwarves[0]["banked"])
	_assert_true(sim.trigger_ability(0, "dash"), "Crown smash dash must trigger")
	sim.step_tick(ArenaSim.TICK_DT)
	_assert_true(int(sim.dwarves[0]["banked"]) >= b_before + 30, "Smashing Crown leader must pay bounty")


func _verify_booted_main_scene() -> void:
	if boot_arcade == null:
		return
	_assert_true(boot_arcade.sim.dwarves.size() == 4, "MainArcade did not spawn 4 dwarves")
	_assert_true(boot_arcade.sim.grid.size() == ArenaSim.ROWS, "MainArcade did not generate 8-row mountain")
	_assert_true(boot_arcade.skill_buttons.size() == 2, "MainArcade must have 2 big arcade buttons (DASH, BOOM x2)")
	_assert_true(boot_arcade.skill_buttons[0].text == "DASH", "First button must be DASH")
	_assert_true(boot_arcade.arena != null and boot_arcade.arena.sim == boot_arcade.sim, "ArenaCanvas must bind ArenaSim")
