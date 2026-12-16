extends SceneTree

## Headless Blazium / Godot test suite for Deep Claim (Arcade Digging Battler).
## Run with: Blazium --headless --path . -s res://tests/test_kernel.gd

var failures: Array[String] = []
var boot_arcade: MainArcade = null
var boot_frames: int = 0


func _initialize() -> void:
	_test_rng_determinism()
	_test_full_matches_and_replay_parity()
	_test_dash_bump_and_counter_window()
	_test_dynamite_blast_doubles_pot_and_cracks_pillars()
	_test_recall_bank_and_undercut_interrupt()
	_test_foreman_euchre_shutdown()
	_test_soaked_magma_quench()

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
		print("ok: all Deep Claim arcade simulation and scene boot tests passed")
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
		_assert_true(a.vault_unlocked, "Layer-5 Vault should unlock during 90s match")
		_assert_true(a.pot_multiplier <= ArenaSim.MAX_MULTIPLIER, "Pot multiplier exceeded cap")


func _run_bot_match(seed_val: int) -> ArenaSim:
	var sim := ArenaSim.new()
	sim.start_match(seed_val, [])
	# Step at 1/20s for fast deterministic simulation (1800 steps = 90s)
	var steps: int = 0
	while not sim.match_over and steps < 2000:
		steps += 1
		sim.step_tick(0.05)
	return sim


func _test_dash_bump_and_counter_window() -> void:
	var sim := ArenaSim.new()
	sim.start_match(101, [0, 1])
	# Place Seat 0 right next to Seat 1 carrying 40g and dash into them
	sim.grid[2][5]["kind"] = ArenaSim.T_EMPTY
	sim.grid[2][6]["kind"] = ArenaSim.T_EMPTY
	sim.dwarves[0]["x"] = 5.1
	sim.dwarves[0]["y"] = 2.5
	sim.dwarves[0]["fx"] = 1.0
	sim.dwarves[0]["fy"] = 0.0
	sim.dwarves[1]["x"] = 5.7
	sim.dwarves[1]["y"] = 2.5
	sim.dwarves[1]["carry"] = 40
	sim.dwarves[1]["cd_dash"] = 2.0 # Even on cooldown, bump window lets Seat 1 counter-dash!

	_assert_true(sim.trigger_ability(0, "dash"), "Seat 0 dash must trigger")
	sim.step_tick(ArenaSim.TICK_DT)
	_assert_true(int(sim.dwarves[1]["carry"]) < 40, "Dash Bump must pop carried ore off rival")
	_assert_true(sim.gems.size() > 0, "Popped ore must spawn snatchable gems on the floor")
	_assert_true(float(sim.dwarves[1]["bump_window"]) > 0.0, "Bumped dwarf must get counter-dash recovery window")
	_assert_true(sim.trigger_ability(1, "dash"), "Bumped dwarf must be able to counter-dash during recovery window")


func _test_dynamite_blast_doubles_pot_and_cracks_pillars() -> void:
	var sim := ArenaSim.new()
	sim.start_match(202, [0])
	sim.dwarves[0]["x"] = 5.5
	sim.dwarves[0]["y"] = 4.5
	var p_before: int = sim.pillars
	var m_before: int = sim.pot_multiplier
	_assert_true(sim.trigger_ability(0, "blast"), "Blast must drop ticking keg")
	for _i in range(80):
		sim.step_tick(ArenaSim.TICK_DT)
	_assert_true(sim.pillars == maxi(0, p_before - 2), "Blast must crack 2 roof pillars")
	_assert_true(sim.pot_multiplier == mini(ArenaSim.MAX_MULTIPLIER, m_before * 2), "Blast must double Guild Pot")


func _test_recall_bank_and_undercut_interrupt() -> void:
	var sim := ArenaSim.new()
	sim.start_match(303, [0, 1])
	# Case 1: Uninterrupted recall banks carry + Pot Claim
	sim.dwarves[0]["x"] = 3.5
	sim.dwarves[0]["y"] = 5.5
	sim.dwarves[0]["carry"] = 40
	_assert_true(sim.trigger_ability(0, "recall"), "Recall must start channel")
	for _i in range(95):
		sim.step_tick(ArenaSim.TICK_DT)
	_assert_true(int(sim.dwarves[0]["carry"]) == 0, "Completed Recall must bank carried gold")
	_assert_true(int(sim.dwarves[0]["banked"]) > 40, "Recall >= 25g must award a Guild Pot Claim bonus")

	# Case 2: Dash-bumping a recalling rival triggers Claim-Jump Undercut!
	sim.grid[4][6]["kind"] = ArenaSim.T_EMPTY
	sim.grid[4][7]["kind"] = ArenaSim.T_EMPTY
	sim.dwarves[1]["x"] = 6.7
	sim.dwarves[1]["y"] = 4.5
	sim.dwarves[1]["carry"] = 50
	sim.dwarves[1]["cd_recall"] = 0.0
	_assert_true(sim.trigger_ability(1, "recall"), "Seat 1 recall must start")
	sim.dwarves[0]["x"] = 6.1
	sim.dwarves[0]["y"] = 4.5
	sim.dwarves[0]["fx"] = 1.0
	sim.dwarves[0]["fy"] = 0.0
	sim.dwarves[0]["cd_dash"] = 0.0
	_assert_true(sim.trigger_ability(0, "dash"), "Seat 0 interrupt dash must fire")
	sim.step_tick(ArenaSim.TICK_DT)
	_assert_true(float(sim.dwarves[1]["recall_timer"]) <= 0.0, "Dash bump must cancel rival Recall")
	_assert_true(int(sim.dwarves[0]["carry"]) >= 45, "Claim-Jump Undercut must steal half rival sack + 20g bonus")


func _test_foreman_euchre_shutdown() -> void:
	var sim := ArenaSim.new()
	sim.start_match(404, [0, 1])
	sim.grid[3][5]["kind"] = ArenaSim.T_EMPTY
	sim.grid[3][6]["kind"] = ArenaSim.T_EMPTY
	sim.dwarves[1]["x"] = 5.7
	sim.dwarves[1]["y"] = 3.5
	sim.dwarves[1]["carry"] = 60
	sim.foreman_seat = 1
	sim.dwarves[0]["x"] = 5.1
	sim.dwarves[0]["y"] = 3.5
	sim.dwarves[0]["fx"] = 1.0
	sim.dwarves[0]["fy"] = 0.0
	var b0_before: int = int(sim.dwarves[0]["banked"])
	_assert_true(sim.trigger_ability(0, "dash"), "Shutdown dash must fire")
	sim.step_tick(ArenaSim.TICK_DT)
	_assert_true(int(sim.dwarves[0]["banked"]) >= b0_before + 30, "Bumping Foreman must pay Euchre Shutdown bounty")


func _test_soaked_magma_quench() -> void:
	var sim := ArenaSim.new()
	sim.start_match(505, [0])
	sim.grid[5][4]["kind"] = ArenaSim.T_EMPTY
	sim.grid[5][4]["hp"] = 0.0
	sim.grid[5][5]["kind"] = ArenaSim.T_MAGMA
	sim.grid[5][5]["hp"] = 0.01
	sim.grid[5][5]["max_hp"] = 1.0
	sim.dwarves[0]["x"] = 4.95
	sim.dwarves[0]["y"] = 5.5
	sim.dwarves[0]["soaked_timer"] = 5.0
	sim.set_move_input(0, 1.0, 0.0)
	for _i in range(15):
		sim.step_tick(ArenaSim.TICK_DT)
	_assert_true(int(sim.dwarves[0]["carry"]) >= 35, "Soaked dwarf breaking magma must quench it for +35g Obsidian")
	_assert_true(float(sim.dwarves[0]["stun_timer"]) <= 0.0, "Soaked magma quench must inflict zero stun")


func _verify_booted_main_scene() -> void:
	if boot_arcade == null:
		return
	_assert_true(boot_arcade.sim.dwarves.size() == 4, "MainArcade did not spawn 4 dwarves on _ready()")
	_assert_true(boot_arcade.sim.grid.size() == ArenaSim.ROWS, "MainArcade did not generate 10-row mountain")
	_assert_true(boot_arcade.skill_buttons.size() == 4, "MainArcade must have 4 skill buttons")
	_assert_true(boot_arcade.skill_buttons[0].text != "", "First skill button must be labeled on boot")
	_assert_true(boot_arcade.arena != null and boot_arcade.arena.sim == boot_arcade.sim, "ArenaCanvas must be bound to ArenaSim")
