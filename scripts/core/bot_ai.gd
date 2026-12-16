class_name BotAI
extends RefCounted

## Deterministic AI decider for rival dwarf clans.
## Uses the exact same RulesKernel.commit_action() contract as human players.
## Zero hidden RNG; every choice derives purely from board state and clan style.


static func choose_action(kernel: RulesKernel, seat: int) -> Dictionary:
	var clan: Dictionary = kernel.clans[seat]
	var style: String = String(clan.get("style", "balanced"))

	match kernel.phase:
		RulesKernel.PHASE_BID:
			return _choose_bid(kernel, seat, style)
		RulesKernel.PHASE_SEAM:
			return _choose_seam(kernel, seat)
		RulesKernel.PHASE_BURY:
			return _choose_bury(kernel, seat)
		RulesKernel.PHASE_SNATCH:
			return _choose_snatch(kernel, seat, style)
		RulesKernel.PHASE_DIG:
			return _choose_dig(kernel, seat, style)
		RulesKernel.PHASE_SIDE_BET:
			return _choose_side_bet(kernel, seat, style)
		RulesKernel.PHASE_ASSAY:
			return {"type": "assay_next", "payload": {}}
		RulesKernel.PHASE_SUMMARY:
			return {"type": "next_expedition", "payload": {}}
		_:
			return {"type": "", "payload": {}}


static func _choose_bid(kernel: RulesKernel, seat: int, style: String) -> Dictionary:
	var hand: Array = kernel.clans[seat]["hand"]
	var best_seam_score: int = 0
	for s in CardDefs.SEAMS:
		var score: int = 0
		for card in hand:
			if CardDefs.is_right_bower(card, s):
				score += 4
			elif CardDefs.is_left_bower(card, s):
				score += 3
			elif CardDefs.effective_seam(card, s) == s:
				score += 1
			elif card.get("is_rocket", false):
				score += 4
		best_seam_score = maxi(best_seam_score, score)

	var threshold_2: int = 5 if style == "bold" else 6
	var threshold_3: int = 8 if style == "bold" else 9
	var threshold_alone: int = 12 if style == "bold" else 13

	if best_seam_score >= threshold_alone and kernel.highest_bid < 4:
		return {"type": "bid_claim", "payload": {"bid": 4, "alone": true}}
	if best_seam_score >= threshold_3 and kernel.highest_bid < 3:
		return {"type": "bid_claim", "payload": {"bid": 3, "alone": false}}
	if best_seam_score >= threshold_2 and kernel.highest_bid < 2:
		return {"type": "bid_claim", "payload": {"bid": 2, "alone": false}}
	return {"type": "bid_pass", "payload": {}}


static func _choose_seam(kernel: RulesKernel, seat: int) -> Dictionary:
	var hand: Array = kernel.clans[seat]["hand"]
	var best_seam: String = "gold"
	var best_score: int = -1
	for s in CardDefs.SEAMS:
		var score: int = 0
		for card in hand:
			score += CardDefs.card_power(card, s)
		if score > best_score:
			best_score = score
			best_seam = s
	return {"type": "pick_seam", "payload": {"seam": best_seam}}


static func _choose_bury(kernel: RulesKernel, seat: int) -> Dictionary:
	## Tractor mind-game: bury Gas Traps (to bait snipers) or low-power cards,
	## while strictly protecting Right/Left Bowers and Magma Drill Rockets in hand.
	var hand: Array = kernel.clans[seat]["hand"].duplicate()
	hand.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa: int = _bury_score(a, kernel.active_seam)
		var sb: int = _bury_score(b, kernel.active_seam)
		if sa != sb:
			return sa > sb
		return int(a["uid"]) < int(b["uid"])
	)
	var uids: Array[int] = [int(hand[0]["uid"]), int(hand[1]["uid"]), int(hand[2]["uid"])]
	return {"type": "bury_vault", "payload": {"uids": uids}}


static func _bury_score(card: Dictionary, active_seam: String) -> int:
	if card.get("is_trap", false):
		return 120 # Best Vault bait for rivals!
	if card.get("is_rocket", false):
		return -200 # Never bury a Magma Drill Rocket
	if CardDefs.is_right_bower(card, active_seam):
		return -180 # Never bury Right Bower
	if CardDefs.is_left_bower(card, active_seam):
		return -160 # Never bury Left Bower
	var pwr: int = CardDefs.card_power(card, active_seam)
	var score: int = 30 - pwr
	# Prefer shedding heavy Rank-6 non-trump Boulder deadwood into the Vault
	if int(card.get("rank", 0)) == 6 and CardDefs.effective_seam(card, active_seam) != active_seam:
		score += 12
	return score


static func _choose_snatch(kernel: RulesKernel, seat: int, style: String) -> Dictionary:
	var kind: String = kernel.can_snatch_tile(seat, kernel.last_dumped_tile)
	if kind == "kong":
		return {"type": "snatch_kong", "payload": {}}
	if kind == "pong" and (style == "snatcher" or kernel.compute_slag(seat) > 14):
		return {"type": "snatch_pong", "payload": {}}
	return {"type": "snatch_skip", "payload": {}}


static func _choose_dig(kernel: RulesKernel, seat: int, style: String) -> Dictionary:
	var clan: Dictionary = kernel.clans[seat]
	var hand: Array = clan["hand"]
	if hand.is_empty():
		return {"type": "sound_horn", "payload": {}}

	# 1. Lay down any Rummy meld first to shed Slag
	var melds: Array[Dictionary] = kernel.find_meld_sets(hand)
	if melds.size() > 0:
		return {"type": "meld", "payload": {"uids": melds[0]["uids"]}}

	# 2. Piggyback onto a rival's rail
	var layoffs: Array[Dictionary] = kernel.find_layoff_options(seat)
	if layoffs.size() > 0:
		return {"type": "layoff", "payload": layoffs[0]}

	# 3. Sound the Horn with undercut-aware risk math
	if kernel.can_sound_horn(seat):
		var slag: int = kernel.compute_slag(seat)
		var pillars: int = int(kernel.mountain.get("pillars", 12))
		var min_rival_cards: int = 99
		for s in range(RulesKernel.MAX_SEATS):
			if s != seat and not bool(kernel.clans[s]["escaped"]):
				min_rival_cards = mini(min_rival_cards, kernel.clans[s]["hand"].size())
		var rival_looks_low: bool = (min_rival_cards <= 3)
		if slag <= 2:
			return {"type": "sound_horn", "payload": {}}
		if slag <= 6 and not rival_looks_low:
			return {"type": "sound_horn", "payload": {}}
		if pillars <= 3 and slag <= RulesKernel.KNOCK_SLAG_LIMIT:
			return {"type": "sound_horn", "payload": {}}
		if style == "cautious" and slag <= 8 and not rival_looks_low:
			return {"type": "sound_horn", "payload": {}}

	# 4. Detonate Dynamite/Rocket on key late turns (or when Foreman needs tempo)
	var bomb: Dictionary = kernel.find_bomb_in_hand(hand)
	if not bomb.is_empty() and (kernel.turn_index >= 3 or seat == kernel.foreman_seat):
		return {"type": "blast_bomb", "payload": {}}

	# 5. Pick best card for current turn (leverage tipsy +2, soaked magma quench, hold top trump for Turn 5)
	var chosen: Dictionary = hand[0]
	var best_val: int = -999
	var trick_high: int = 0
	for entry in kernel.current_trick:
		trick_high = maxi(trick_high, int(entry["power"]))

	var mood: String = kernel.get_dwarf_mood(seat)
	var tipsy_bonus: int = 2 if mood == "tipsy" else 0
	var can_quench_magma: bool = (mood == "soaked") and MountainGen.has_adjacent_magma(kernel.mountain, seat)
	var pillars_now: int = int(kernel.mountain.get("pillars", 12))
	var boost_rank: int = int(kernel.mountain["trait"]["boost_rank"])

	for card in hand:
		var base_pwr: int = CardDefs.card_power(card, kernel.active_seam, boost_rank)
		var eff_seam: String = CardDefs.effective_seam(card, kernel.active_seam)
		var eff_pwr: int = base_pwr
		if kernel.current_trick.size() > 0 and eff_seam != kernel.trick_lead_seam and eff_seam != kernel.active_seam and not card.get("is_rocket", false):
			eff_pwr = maxi(1, eff_pwr - 4)
		eff_pwr += tipsy_bonus

		var val: int = eff_pwr
		if kernel.turn_index < 4 and base_pwr >= 18:
			val -= 8 # Save Bowers / Rockets for Turn 5 Vault Break
		if trick_high > 0 and eff_pwr > trick_high:
			val += 12 if tipsy_bonus > 0 else 10 # Capitalize on tipsy +2 swing!
		elif trick_high > 0 and eff_pwr <= trick_high:
			val = 20 - base_pwr # Dump weak card if unable to beat current lead
		if int(card.get("rank", 0)) == 6 and pillars_now <= 4:
			val += 12 # Shed heavy Boulder before collapse!
		# Soaked dwarf next to Magma: avoid Brace (rank 3) so normal dig quenches Magma for +15g & 0 pillar loss
		if can_quench_magma:
			if int(card.get("rank", 0)) == 3 and pillars_now > 3:
				val -= 14
			elif int(card.get("rank", 0)) != 3:
				val += 6
		if val > best_val:
			best_val = val
			chosen = card

	return {"type": "play_card", "payload": {"uid": int(chosen["uid"])}}


static func _choose_side_bet(kernel: RulesKernel, seat: int, style: String) -> Dictionary:
	if int(kernel.clans[seat]["gold"]) < 25:
		return {"type": "bet_none", "payload": {}}
	if int(kernel.mountain["pillars"]) <= 4:
		return {"type": "bet_collapse", "payload": {}}
	var foreman_tricks: int = int(kernel.clans[kernel.foreman_seat]["tricks_won"])
	if foreman_tricks < kernel.foreman_bid and seat != kernel.foreman_seat:
		return {"type": "bet_euchre", "payload": {}}
	if style == "bold":
		return {"type": "bet_gold", "payload": {}}
	return {"type": "bet_none", "payload": {}}
