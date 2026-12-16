extends SceneTree

## Headless Blazium / Godot test suite for Deep Claim.
## Run with: blazium --headless --path . -s res://tests/test_kernel.gd

var failures: Array[String] = []
var boot_table: MainTable = null
var boot_frames: int = 0


func _initialize() -> void:
	_test_rng_determinism()
	_test_euchre_bowers()
	_test_full_ai_matches_and_replay_parity()
	_test_dwarf_mood_mechanics()
	_test_empty_hand_clean_escape()
	_test_euchred_payout_and_vault_gas_trap_math()
	_test_trick_summary_and_bot_bower_bury_protection()
	_test_snatch_and_kong_royalty()
	_test_horn_knock_and_undercut()
	_test_bomb_cap_and_chronicle_cleanliness()

	var packed := load("res://scenes/main.tscn") as PackedScene
	_assert_true(packed != null, "Failed to load res://scenes/main.tscn")
	if packed != null:
		boot_table = packed.instantiate() as MainTable
		_assert_true(boot_table != null, "Root of main.tscn must be MainTable")
		if boot_table != null:
			root.add_child(boot_table)


func _process(_delta: float) -> bool:
	boot_frames += 1
	if boot_frames < 2:
		return false

	_verify_booted_main_scene()
	if boot_table != null:
		boot_table.free()
		boot_table = null

	if failures.is_empty():
		print("ok: all Deep Claim kernel and scene boot tests passed")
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
	var a := DeepRng.new(424242)
	var b := DeepRng.new(424242)
	for _i in range(32):
		_assert_true(a.next_u32() == b.next_u32(), "DeepRng sequence diverged on identical seed")
	_assert_true(DeepRng.hash_string("2026-12-15") == DeepRng.hash_string("2026-12-15"), "FNV-1a hash unstable")


func _test_euchre_bowers() -> void:
	var deck: Array[Dictionary] = CardDefs.build_deck()
	_assert_true(deck.size() == 52, "Deck should have 52 cards, got %d" % deck.size())
	var gold_master: Dictionary = {}
	var mithril_master: Dictionary = {}
	for c in deck:
		if c.get("seam", "") == "gold" and int(c.get("rank", 0)) == 7:
			gold_master = c
		elif c.get("seam", "") == "mithril" and int(c.get("rank", 0)) == 7:
			mithril_master = c

	_assert_true(CardDefs.is_right_bower(gold_master, "gold"), "Gold Master must be Right Bower for gold seam")
	_assert_true(CardDefs.is_left_bower(mithril_master, "gold"), "Mithril Master must be Left Bower for gold seam")
	_assert_true(CardDefs.effective_seam(mithril_master, "gold") == "gold", "Left Bower must shift effective seam to gold")
	_assert_true(CardDefs.card_power(gold_master, "gold") == 20, "Right Bower power must be 20")
	_assert_true(CardDefs.card_power(mithril_master, "gold") == 18, "Left Bower power must be 18")


func _test_full_ai_matches_and_replay_parity() -> void:
	# Stress-test 20 distinct seeds end-to-end with strict replay hash parity
	for s in range(1, 21):
		var seed_val: int = 1000 + s * 73
		var k1 := _run_bot_match(seed_val)
		var k2 := _run_bot_match(seed_val)
		_assert_true(k1.phase == RulesKernel.PHASE_MATCH_OVER, "Match seed %d did not reach MATCH_OVER" % seed_val)
		_assert_true(k1.match_winner_seat >= 0 and k1.match_winner_seat < 4, "Invalid match winner seat")
		_assert_true(k1.state_hash() == k2.state_hash(), "Replay hash mismatch on seed %d" % seed_val)
		_assert_true(k1.pot_multiplier <= RulesKernel.MAX_MULTIPLIER, "Pot multiplier exceeded cap")


func _run_bot_match(seed_val: int) -> RulesKernel:
	var k := RulesKernel.new()
	k.start_match(seed_val, [])
	var safety: int = 0
	while k.phase != RulesKernel.PHASE_MATCH_OVER and safety < 700:
		safety += 1
		var seat: int = k.active_seat
		var choice: Dictionary = BotAI.choose_action(k, seat)
		var res: Dictionary = k.commit_action(seat, String(choice["type"]), choice.get("payload", {}))
		_assert_true(res.get("ok", false), "Bot action failed in phase %s: %s" % [k.phase, String(res.get("reason", ""))])
	_assert_true(safety < 700, "Bot match hit safety step cap on seed %d" % seed_val)
	return k


func _test_dwarf_mood_mechanics() -> void:
	# 1. Tipsy mood (+2 dig power consumed on next dig play)
	var k := RulesKernel.new()
	k.start_match(303, [0])
	k.phase = RulesKernel.PHASE_DIG
	k.active_seat = 0
	k.active_seam = "gold"
	k.current_trick.clear()
	k.mountain["trait"] = {"id": "none", "name": "Calm", "boost_rank": -1}
	k.mountain["dwarves"][0]["x"] = 2
	k.mountain["dwarves"][0]["y"] = 1
	k.mountain["dwarves"][0]["mood"] = "tipsy"
	# Surround with plain rock so digging consumes tipsy without re-applying fungus
	for y in range(MountainGen.LAYERS):
		for x in range(MountainGen.COLS):
			k.mountain["grid"][y][x]["kind"] = MountainGen.TILE_ROCK
			k.mountain["grid"][y][x]["surveyed"] = true

	var test_card: Dictionary = {
		"uid": 701, "kind": "seam", "seam": "obsidian", "rank": 4,
		"name": "Obsidian Vein", "short": "Vein", "symbol": "◆", "slag": 4,
		"is_trap": false, "is_rocket": false,
	}
	k.clans[0]["hand"] = [test_card]
	var expected_base: int = CardDefs.card_power(test_card, "gold", -1)
	var res: Dictionary = k.commit_action(0, "play_card", {"uid": 701})
	_assert_true(res.get("ok", false), "Tipsy dig play must succeed")
	_assert_true(k.current_trick.size() == 1, "Trick should contain tipsy play")
	_assert_true(int(k.current_trick[0]["power"]) == expected_base + 2, "Tipsy must add +2 dig power")
	_assert_true(int(k.current_trick[0]["tipsy_bonus"]) == 2, "Trick entry must record tipsy_bonus = 2")
	_assert_true(k.get_dwarf_mood(0) != "tipsy", "Tipsy mood must be consumed after play")

	# 2. Soaked mood quenching Magma into Obsidian Glass (+15g bonus, 0 pillar damage!)
	var k2 := RulesKernel.new()
	k2.start_match(404, [0])
	k2.phase = RulesKernel.PHASE_DIG
	k2.active_seat = 0
	k2.active_seam = "gold"
	k2.current_trick = [{"seat": 3, "dwarf": "Maren", "cards": [], "power": 5, "is_blast": false, "tipsy_bonus": 0}]
	k2.trick_lead_seam = "gold"
	k2.mountain["pillars"] = 9
	k2.mountain["max_pillars"] = 12
	k2.mountain["dwarves"][0]["x"] = 3
	k2.mountain["dwarves"][0]["y"] = 2
	k2.mountain["dwarves"][0]["mood"] = "soaked"
	for y in range(MountainGen.LAYERS):
		for x in range(MountainGen.COLS):
			k2.mountain["grid"][y][x]["kind"] = MountainGen.TILE_ROCK
			k2.mountain["grid"][y][x]["surveyed"] = true
	# Place Magma directly below dwarf 0 at (3, 3)
	k2.mountain["grid"][3][3]["kind"] = MountainGen.TILE_MAGMA
	k2.mountain["grid"][3][3]["surveyed"] = true

	var dig_card: Dictionary = {
		"uid": 702, "kind": "seam", "seam": "gold", "rank": 2,
		"name": "Gold Cart", "short": "Cart", "symbol": "◈", "slag": 2,
		"is_trap": false, "is_rocket": false,
	}
	k2.clans[0]["hand"] = [dig_card]
	var ore_before: int = int(k2.clans[0]["ore_bonus"])
	var pillars_before: int = int(k2.mountain["pillars"])
	var qres: Dictionary = k2.commit_action(0, "play_card", {"uid": 702})
	_assert_true(qres.get("ok", false), "Soaked magma quench dig must succeed")
	_assert_true(int(k2.clans[0]["ore_bonus"]) == ore_before + 15, "Soaked magma quench must grant +15g bonus")
	_assert_true(int(k2.mountain["pillars"]) == pillars_before, "Soaked magma quench must deal 0 pillar damage")
	_assert_true(bool(k2.mountain["grid"][3][3].get("quenched", false)), "Quenched magma tile must be marked quenched")
	_assert_true(k2.get_dwarf_mood(0) == "gleeful", "Dwarf mood after quenching magma must become gleeful")


func _test_empty_hand_clean_escape() -> void:
	# 1. Empty-hand Clean Escape via Meld
	var k := RulesKernel.new()
	k.start_match(505, [0])
	k.phase = RulesKernel.PHASE_DIG
	k.active_seat = 0
	k.current_trick.clear()
	k.pot_gold = 120
	k.clans[0]["hand"] = [
		{"uid": 801, "kind": "seam", "seam": "gold", "rank": 2, "name": "Gold Cart", "slag": 2},
		{"uid": 802, "kind": "seam", "seam": "mithril", "rank": 2, "name": "Mithril Cart", "slag": 2},
		{"uid": 803, "kind": "seam", "seam": "obsidian", "rank": 2, "name": "Obsidian Cart", "slag": 2},
	]
	for s in [1, 2, 3]:
		k.clans[s]["hand"] = [{"uid": 810 + s, "kind": "seam", "seam": "gold", "rank": 6, "slag": 18}]
	var g0_before: int = int(k.clans[0]["gold"])
	var mres: Dictionary = k.commit_action(0, "meld", {"uids": [801, 802, 803]})
	_assert_true(mres.get("ok", false), "Meld clearing hand must succeed")
	_assert_true(k.clans[0]["hand"].is_empty(), "Hand must be empty after meld")
	_assert_true(bool(k.clans[0]["escaped"]), "Empty hand after meld must trigger Clean Escape")
	_assert_true(int(k.clans[0]["gold"]) > g0_before, "Clean Escape after meld must award pot share")

	# 2. Empty-hand Clean Escape via Layoff
	var k2 := RulesKernel.new()
	k2.start_match(606, [0])
	k2.phase = RulesKernel.PHASE_DIG
	k2.active_seat = 0
	k2.current_trick.clear()
	k2.pot_gold = 120
	k2.clans[1]["rails"] = [{
		"kind": "trio",
		"cards": [
			{"uid": 820, "kind": "seam", "seam": "gold", "rank": 3, "name": "Gold Brace", "slag": 3},
			{"uid": 821, "kind": "seam", "seam": "mithril", "rank": 3, "name": "Mithril Brace", "slag": 3},
			{"uid": 822, "kind": "seam", "seam": "obsidian", "rank": 3, "name": "Obsidian Brace", "slag": 3},
		],
	}]
	k2.clans[0]["hand"] = [
		{"uid": 823, "kind": "seam", "seam": "crystal", "rank": 3, "name": "Crystal Brace", "slag": 3},
	]
	for s in [1, 2, 3]:
		k2.clans[s]["hand"] = [{"uid": 830 + s, "kind": "seam", "seam": "gold", "rank": 6, "slag": 18}]
	var lres: Dictionary = k2.commit_action(0, "layoff", {"card_uid": 823, "target_seat": 1, "rail_index": 0})
	_assert_true(lres.get("ok", false), "Layoff clearing hand must succeed")
	_assert_true(k2.clans[0]["hand"].is_empty(), "Hand must be empty after layoff")
	_assert_true(bool(k2.clans[0]["escaped"]), "Empty hand after layoff must trigger Clean Escape")


func _test_euchred_payout_and_vault_gas_trap_math() -> void:
	var k := RulesKernel.new()
	k.start_match(707, [0])
	k.phase = RulesKernel.PHASE_ASSAY
	k.expedition = 1
	k.foreman_seat = 0
	k.foreman_bid = 3
	k.last_turn_winner = 1
	k.pot_gold = 90
	k.pot_multiplier = 2
	k.mountain["vault_big_break"] = false
	k.mountain["pillars"] = 6
	for s in range(RulesKernel.MAX_SEATS):
		k.clans[s]["gold"] = 100
		k.clans[s]["ore_bonus"] = 0
		k.clans[s]["side_bet"] = "bet_none"
		k.clans[s]["tricks_won"] = 1 if s == 0 else 1

	k.sealed_vault = [
		{"uid": 950, "kind": "trap", "seam": "gas", "rank": 0, "short": "Gas", "relic_value": -20, "is_trap": true, "face": "face_down"},
		{"uid": 951, "kind": "seam", "seam": "gold", "rank": 5, "short": "Smelter", "relic_value": 15, "is_trap": false, "face": "face_down"},
		{"uid": 952, "kind": "seam", "seam": "mithril", "rank": 5, "short": "Smelter", "relic_value": 15, "is_trap": false, "face": "face_down"},
	]
	k.assay_reveal_index = 0
	k.assay_results.clear()

	# Crack 3 tiles one-by-one
	var r1: Dictionary = k.commit_action(0, "assay_next", {})
	_assert_true(r1.get("ok", false) and r1.get("events", []).has("assay_trap"), "Gas Trap reveal must emit assay_trap")
	_assert_true(int(k.assay_results[0]["delta"]) == -20, "Gas Trap delta must be -20 (unmultiplied)")

	var r2: Dictionary = k.commit_action(0, "assay_next", {})
	_assert_true(r2.get("ok", false) and int(k.assay_results[1]["delta"]) == 30, "Relic #1 delta must be 15 * 2 = +30")

	var r3: Dictionary = k.commit_action(0, "assay_next", {})
	_assert_true(r3.get("ok", false) and int(k.assay_results[2]["delta"]) == 30, "Relic #2 delta must be 15 * 2 = +30")

	# Settle expedition:
	# Vault net for breaker (seat 1) = -20 + 30 + 30 = +40g
	# Euchred pot = 90 * min(8, 2 * 2) = 360 -> 120g split to each rival (seats 1, 2, 3)
	var r4: Dictionary = k.commit_action(0, "assay_next", {})
	_assert_true(r4.get("ok", false), "Final assay settle must succeed")
	_assert_true(int(k.clans[0]["gold"]) == 100, "Euchred Foreman should gain 0 pot gold")
	_assert_true(int(k.clans[1]["gold"]) == 100 + 40 + 120, "Breaker rival seat 1 must get +40g Vault + 120g Euchre split")
	_assert_true(int(k.clans[2]["gold"]) == 100 + 120, "Rival seat 2 must get +120g Euchre split")
	_assert_true(int(k.clans[3]["gold"]) == 100 + 120, "Rival seat 3 must get +120g Euchre split")


func _test_trick_summary_and_bot_bower_bury_protection() -> void:
	var k := RulesKernel.new()
	k.start_match(808, [0])
	k.active_seam = "gold"
	var right_bower := {"uid": 1, "kind": "seam", "seam": "gold", "rank": 7, "name": "Gold Master", "short": "Master", "symbol": "◈", "is_trap": false, "is_rocket": false}
	var left_bower := {"uid": 2, "kind": "seam", "seam": "mithril", "rank": 7, "name": "Mithril Master", "short": "Master", "symbol": "◇", "is_trap": false, "is_rocket": false}
	var weak1 := {"uid": 3, "kind": "seam", "seam": "obsidian", "rank": 1, "name": "Obsidian Pick", "short": "Pick", "symbol": "◆", "is_trap": false, "is_rocket": false}
	var weak2 := {"uid": 4, "kind": "seam", "seam": "crystal", "rank": 1, "name": "Crystal Pick", "short": "Pick", "symbol": "✦", "is_trap": false, "is_rocket": false}
	var trap := {"uid": 5, "kind": "trap", "seam": "gas", "rank": 0, "name": "Gas Pocket", "short": "Gas", "symbol": "☁", "is_trap": true, "is_rocket": false}

	# Verify BotAI never buries Right/Left Bowers when other cards exist
	k.phase = RulesKernel.PHASE_BURY
	k.foreman_seat = 1
	k.active_seat = 1
	k.clans[1]["hand"] = [right_bower, left_bower, weak1, weak2, trap]
	var bury_choice: Dictionary = BotAI.choose_action(k, 1)
	var buried: Array = bury_choice.get("payload", {}).get("uids", [])
	_assert_true(buried.size() == 3, "Bot must bury 3 cards")
	_assert_true(not buried.has(1), "Bot must not bury Right Bower")
	_assert_true(not buried.has(2), "Bot must not bury Left Bower")
	_assert_true(buried.has(5), "Bot should bury Gas Trap into Vault")

	# Verify get_trick_summary() highlights winning entry and formats Bower crest
	k.current_trick = [
		{"seat": 0, "dwarf": "Bori", "cards": [weak1], "power": 1, "is_blast": false, "tipsy_bonus": 0},
		{"seat": 1, "dwarf": "Tova", "cards": [right_bower], "power": 20, "is_blast": false, "tipsy_bonus": 0},
	]
	var summary: Array[Dictionary] = k.get_trick_summary()
	_assert_true(summary.size() == 2, "Trick summary must match current_trick size")
	_assert_true(not bool(summary[0]["is_winning"]), "Lower power card should not be marked winning")
	_assert_true(bool(summary[1]["is_winning"]), "Right Bower entry must be marked winning")
	_assert_true(String(summary[1]["summary"]).contains("*RIGHT"), "Trick summary must label Right Bower crest")


func _test_snatch_and_kong_royalty() -> void:
	var k := RulesKernel.new()
	k.start_match(77, [0])
	# Construct a controlled Kong snatch scenario
	k.phase = RulesKernel.PHASE_SNATCH
	k.last_dumper_seat = 0
	k.last_dumped_tile = {"uid": 900, "kind": "seam", "seam": "gold", "rank": 4, "name": "Gold Vein", "slag": 4}
	k.tailings_belt = [k.last_dumped_tile]
	k.clans[1]["hand"] = [
		{"uid": 901, "kind": "seam", "seam": "mithril", "rank": 4, "name": "Mithril Vein", "slag": 4},
		{"uid": 902, "kind": "seam", "seam": "obsidian", "rank": 4, "name": "Obsidian Vein", "slag": 4},
		{"uid": 903, "kind": "seam", "seam": "crystal", "rank": 4, "name": "Crystal Vein", "slag": 4},
	]
	k.snatch_queue = [1]
	k.active_seat = 1
	var before_gold: int = int(k.clans[1]["gold"])
	var before_mult: int = k.pot_multiplier
	var res: Dictionary = k.commit_action(1, "snatch_kong", {})
	_assert_true(res.get("ok", false), "Kong snatch must succeed")
	_assert_true(int(k.clans[1]["gold"]) > before_gold, "Kong snatch must pay Strike Royalty")
	_assert_true(k.pot_multiplier == mini(RulesKernel.MAX_MULTIPLIER, before_mult * 2), "Kong must double Pot multiplier")


func _test_horn_knock_and_undercut() -> void:
	var k := RulesKernel.new()
	k.start_match(88, [0])
	k.phase = RulesKernel.PHASE_DIG
	k.active_seat = 0
	k.current_trick.clear()
	k.pot_gold = 100
	# Seat 0 knocks with Slag 8, while Seat 2 quietly holds Slag 5 -> Claim-Jump Undercut!
	k.clans[0]["hand"] = [{"uid": 1, "kind": "seam", "seam": "gold", "rank": 4, "slag": 8}]
	k.clans[2]["hand"] = [{"uid": 2, "kind": "seam", "seam": "gold", "rank": 2, "slag": 5}]
	k.clans[1]["hand"] = [{"uid": 3, "kind": "seam", "seam": "gold", "rank": 6, "slag": 20}]
	k.clans[3]["hand"] = [{"uid": 4, "kind": "seam", "seam": "gold", "rank": 6, "slag": 20}]
	var s2_before: int = int(k.clans[2]["gold"])
	var res: Dictionary = k.commit_action(0, "sound_horn", {})
	_assert_true(res.get("ok", false), "Sound Horn should be legal at Slag 8")
	_assert_true(bool(k.clans[2]["escaped"]), "Undercutter Seat 2 should escape and claim the undercut")
	_assert_true(int(k.clans[2]["gold"]) > s2_before, "Undercutter Seat 2 should collect stolen Pot + bonus")


func _test_bomb_cap_and_chronicle_cleanliness() -> void:
	var k := _run_bot_match(9999)
	var banned: Array[String] = ["as if", "seems to", "meant for"]
	for line in k.chronicle:
		var lower: String = line.to_lower()
		for b in banned:
			_assert_true(not lower.contains(b), "Banned slop phrase in chronicle: %s" % line)


func _verify_booted_main_scene() -> void:
	## Runs after real Godot SceneTree _ready() + deferred layout frames so runtime
	## signal/type bugs (like Array -> Array[int]) can NEVER reach Web export!
	if boot_table == null:
		return
	_assert_true(boot_table.kernel.clans.size() == 4, "MainTable did not initialize 4 clans on _ready()")
	_assert_true(not boot_table.kernel.mountain.is_empty(), "MainTable did not generate mountain on _ready()")
	_assert_true(boot_table.hand_tray != null and boot_table.hand_tray.get_child_count() == 7, "MainTable should deal 7 visible cards on boot")
	_assert_true(boot_table.action_buttons.size() == 4, "MainTable must have 4 action buttons")
	_assert_true(boot_table.action_buttons[0].visible and boot_table.action_buttons[0].text != "", "First action button must have non-empty label on boot")
	_assert_true(boot_table.turn_label != null and boot_table.turn_label.text != "", "Turn prompt banner must be populated on boot")
