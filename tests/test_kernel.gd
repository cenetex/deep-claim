extends SceneTree

## Headless Blazium / Godot test suite for Deep Claim.
## Run with: blazium --headless --path . -s res://tests/test_kernel.gd

var failures: Array[String] = []


func _init() -> void:
	_test_rng_determinism()
	_test_euchre_bowers()
	_test_full_ai_matches_and_replay_parity()
	_test_snatch_and_kong_royalty()
	_test_horn_knock_and_undercut()
	_test_bomb_cap_and_chronicle_cleanliness()

	if failures.is_empty():
		print("ok: all Deep Claim kernel tests passed")
		quit(0)
	else:
		for f in failures:
			push_error("FAIL: " + f)
		quit(1)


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
	for s in range(1, 11):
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
	while k.phase != RulesKernel.PHASE_MATCH_OVER and safety < 600:
		safety += 1
		var seat: int = k.active_seat
		var choice: Dictionary = BotAI.choose_action(k, seat)
		var res: Dictionary = k.commit_action(seat, String(choice["type"]), choice.get("payload", {}))
		_assert_true(res.get("ok", false), "Bot action failed in phase %s: %s" % [k.phase, String(res.get("reason", ""))])
	_assert_true(safety < 600, "Bot match hit safety step cap on seed %d" % seed_val)
	return k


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
