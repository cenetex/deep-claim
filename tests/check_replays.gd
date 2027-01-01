extends SceneTree

# These are the same four all-bot matches as test_kernel.gd. The only external
# inputs are the seed, empty human seat list and fixed step duration. AI choices
# are part of the simulation under test.
const SEEDS := [2091, 2182, 2273, 2364]
const INPUTS := {"human_seats": [], "step_ms": 50}
const FIXTURE := "res://tests/matches.json"
const ENGINE := "0.6.927"


func _initialize() -> void:
	var write := OS.get_cmdline_user_args().has("--write")
	var result := _check(write)
	if not result.is_empty():
		push_error(result)
		quit(1)
	else:
		print("ok: all four replay baselines ", "written" if write else "verified")
		quit(0)


func _checkpoint(sim: ArenaSim) -> String:
	# Use sorted keys and full precision. Omit presentation-only callouts,
	# camera shake and sound queues. Include all fields that can affect a turn.
	var state := [
		sim.seed_value, sim.tick_count, sim.time_left, sim.match_over,
		sim.winner_seat, sim.player_has_moved, sim.rng.state, sim.next_entity_id,
		sim.pot_gold, sim.pot_multiplier, sim.crown_seat, sim.vault_unlocked,
		sim.vault_cores_left, sim.collapse_active, sim.collapse_cd,
		sim.grid, sim.dwarves, sim.bombs, sim.gems, sim.hazards,
	]
	return JSON.stringify(state, "", true, true).sha256_text()


func _record(match_seed: int) -> Dictionary:
	var sim := ArenaSim.new()
	sim.start_match(match_seed, INPUTS.human_seats)
	var ticks := [_checkpoint(sim)]
	while not sim.match_over and sim.tick_count < 1400:
		sim.step_tick(INPUTS.step_ms / 1000.0)
		ticks.append(_checkpoint(sim))
	if not sim.match_over or sim.winner_seat < 0 or sim.winner_seat >= ArenaSim.MAX_SEATS:
		return {}
	return {"seed": match_seed, "winner": sim.winner_seat, "ticks": ticks}


func _compare(expected: Dictionary, actual: Dictionary) -> String:
	if expected.get("seed") != actual.seed or not expected.get("ticks") is Array:
		return "Missing or invalid fixture for seed %d" % actual.seed
	for tick in range(maxi(expected.ticks.size(), actual.ticks.size())):
		if tick >= expected.ticks.size() or tick >= actual.ticks.size() or expected.ticks[tick] != actual.ticks[tick]:
			return "Seed %d first diverged at tick %d" % [actual.seed, tick]
	if expected.get("winner") != actual.winner:
		return "Seed %d winner changed" % actual.seed
	return ""


func _check(write: bool) -> String:
	var baseline := {"engine": ENGINE, "inputs": INPUTS, "matches": []}
	if not write:
		var data = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
		if not data is Dictionary or data.get("engine") != ENGINE or not data.get("inputs") is Dictionary:
			return "Missing or incompatible match inputs or engine version"
		# JSON numbers load as floats, so compare the scalar values directly.
		if data.inputs.get("step_ms") != INPUTS.step_ms or data.inputs.get("human_seats") != INPUTS.human_seats:
			return "Missing or incompatible match inputs or engine version"
		if not data.get("matches") is Array or data.matches.size() != SEEDS.size():
			return "Expected exactly four match fixtures"
		baseline = data
	for i in range(SEEDS.size()):
		var actual := _record(SEEDS[i])
		if actual.is_empty():
			return "Seed %d did not finish with a winner" % SEEDS[i]
		if write:
			baseline.matches.append(actual)
			continue
		if not baseline.matches[i] is Dictionary:
			return "Invalid match fixture at index %d" % i
		var diff := _compare(baseline.matches[i], actual)
		if not diff.is_empty():
			return diff
		print("seed %d, winner %d, ticks %d" % [actual.seed, actual.winner, actual.ticks.size() - 1])
	if write:
		var file := FileAccess.open(FIXTURE, FileAccess.WRITE)
		if file == null:
			return "Cannot write replay fixtures"
		file.store_line(JSON.stringify(baseline, "\t"))
		file.close()
		return ""
	return _check_tile_change(baseline.matches[0])


func _check_tile_change(expected: Dictionary) -> String:
	# A mutation that the original final-state summary would miss.
	var sim := ArenaSim.new()
	sim.start_match(int(expected.seed), INPUTS.human_seats)
	for i in range(7):
		sim.step_tick(INPUTS.step_ms / 1000.0)
	var changed := expected.duplicate(true)
	sim.grid[1][2].hp += 0.01
	changed.ticks[sim.tick_count] = _checkpoint(sim)
	if _compare(expected, changed) != "Seed %d first diverged at tick 7" % expected.seed:
		return "Failed to locate a changed tile at tick 7"
	return ""
