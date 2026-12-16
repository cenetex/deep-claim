class_name RulesKernel
extends RefCounted

## Pure deterministic simulation kernel for Deep Claim.
## Zero UI dependencies. All human, AI, and Blazium lobby commands pass through commit_action().
## Strict double-entry accounting: pot, bank, and side bets reconcile to the exact coin.

const MAX_SEATS: int = 4
const MAX_TURNS: int = 5
const MAX_MULTIPLIER: int = 8
const ANTE_GOLD: int = 20
const STARTING_GOLD: int = 120
const KNOCK_SLAG_LIMIT: int = 10
const READY_SLAG_LIMIT: int = 12
const EXPEDITIONS_PER_MATCH: int = 3

# Phases
const PHASE_BID := "bid"
const PHASE_SEAM := "seam"
const PHASE_BURY := "bury"
const PHASE_DIG := "dig"
const PHASE_SNATCH := "snatch"
const PHASE_SIDE_BET := "side_bet"
const PHASE_ASSAY := "assay"
const PHASE_SUMMARY := "summary"
const PHASE_MATCH_OVER := "match_over"

var seed_value: int = 1
var rng: DeepRng
var expedition: int = 0
var phase: String = PHASE_BID
var turn_index: int = 0 # 0..4 (5 turns per expedition)
var active_seat: int = 0
var leader_seat: int = 0

var mountain: Dictionary = {}
var deck: Array[Dictionary] = []
var kitty: Array[Dictionary] = []        # 3 hidden strata tiles before bury
var sealed_vault: Array[Dictionary] = [] # 3 buried tiles revealed on Turn 5
var tailings_belt: Array[Dictionary] = []

var pot_gold: int = 0
var pot_multiplier: int = 1
var foreman_seat: int = -1
var foreman_bid: int = 0
var delve_alone: bool = false
var active_seam: String = "gold"
var highest_bid: int = 0
var highest_bidder: int = -1
var bids_cast: int = 0

# Trick / turn state
var current_trick: Array[Dictionary] = [] # [{seat, cards, power, is_blast}]
var trick_lead_seam: String = ""
var last_turn_winner: int = 0
var last_dumped_tile: Dictionary = {}
var last_dumper_seat: int = -1
var snatch_queue: Array[int] = []
var side_bets_cast: int = 0
var assay_reveal_index: int = 0
var assay_results: Array[Dictionary] = []

var clans: Array[Dictionary] = []
var chronicle: Array[String] = []
var action_log: Array[Dictionary] = []
var pending_callouts: Array[Dictionary] = []
var last_math_note: String = ""
var match_winner_seat: int = -1


func start_match(match_seed: int, human_seats: Array[int] = [0]) -> void:
	seed_value = match_seed
	rng = DeepRng.new(match_seed)
	expedition = 0
	clans.clear()
	chronicle.clear()
	action_log.clear()
	pending_callouts.clear()
	match_winner_seat = -1

	for seat in range(MAX_SEATS):
		var roster: Dictionary = CardDefs.CLAN_ROSTER[seat]
		clans.append({
			"seat": seat,
			"clan": roster["clan"],
			"style": roster["style"],
			"is_human": human_seats.has(seat),
			"gold": STARTING_GOLD,
			"hand": [] as Array[Dictionary],
			"rails": [] as Array[Dictionary], # Exposed Rummy melds [{kind, cards}]
			"tricks_won": 0,
			"escaped": false,
			"escape_rank": 0,
			"pot_claimed": 0,
			"passed_bid": false,
			"side_bet": "",
			"side_stake": 0,
			"last_emote": "",
			"ore_bonus": 0,
		})

	start_expedition()


func start_expedition() -> void:
	expedition += 1
	turn_index = 0
	pot_gold = 0
	pot_multiplier = 1
	foreman_seat = -1
	foreman_bid = 0
	delve_alone = false
	active_seam = CardDefs.SEAMS[rng.next_int(CardDefs.SEAMS.size())]
	highest_bid = 1
	highest_bidder = -1
	bids_cast = 0
	current_trick.clear()
	trick_lead_seam = ""
	tailings_belt.clear()
	sealed_vault.clear()
	kitty.clear()
	snatch_queue.clear()
	side_bets_cast = 0
	assay_reveal_index = 0
	assay_results.clear()
	last_dumped_tile = {}
	last_dumper_seat = -1

	mountain = MountainGen.generate(rng, expedition)
	deck = CardDefs.build_deck()
	rng.shuffle_array(deck)

	# Collect ante from all clans into the Guild Pot + mountain bounty
	var mountain_bounty: int = 20 + (expedition * 10)
	pot_gold += mountain_bounty

	for seat in range(MAX_SEATS):
		var c: Dictionary = clans[seat]
		c["hand"] = [] as Array[Dictionary]
		c["rails"] = [] as Array[Dictionary]
		c["tricks_won"] = 0
		c["escaped"] = false
		c["escape_rank"] = 0
		c["pot_claimed"] = 0
		c["passed_bid"] = false
		c["side_bet"] = ""
		c["side_stake"] = 0
		c["ore_bonus"] = 0
		var paid: int = mini(ANTE_GOLD, int(c["gold"]))
		c["gold"] = int(c["gold"]) - paid
		pot_gold += paid
		# Deal 7 cards to each clan (28 dealt, 3 kitty, 21 deep strata draw pile)
		for _i in range(7):
			if deck.size() > 0:
				var card: Dictionary = deck.pop_back()
				card["face"] = "face_up"
				c["hand"].append(card)
		_sort_hand(c["hand"])

	# 3 face-down hidden Strata tiles (the Kitty)
	for _k in range(3):
		if deck.size() > 0:
			var kcard: Dictionary = deck.pop_back()
			kcard["face"] = "face_down"
			kitty.append(kcard)

	leader_seat = (expedition - 1) % MAX_SEATS
	active_seat = leader_seat
	phase = PHASE_BID

	_log_chronicle("Expedition %d opened at %s (%s). Guild Pot started at %dg." % [
		expedition, mountain["mountain_name"], mountain["trait"]["name"], pot_gold
	])
	last_math_note = "Pot: 4 x %dg ante + %dg bounty = %dg" % [ANTE_GOLD, mountain_bounty, pot_gold]


func compute_slag(seat: int) -> int:
	## Gin Rummy deadwood: sum of unmelded Slag values in hand.
	## Cards already placed on exposed Minecart Rails contribute 0 Slag.
	var total: int = 0
	for card in clans[seat]["hand"]:
		total += int(card.get("slag", 1))
	return total


func get_dwarf_mood(seat: int) -> String:
	var dwarves: Array = mountain.get("dwarves", [])
	if seat >= 0 and seat < dwarves.size():
		return String(dwarves[seat].get("mood", "keen"))
	return "keen"


func pop_callouts() -> Array[Dictionary]:
	var out: Array[Dictionary] = pending_callouts.duplicate(true)
	pending_callouts.clear()
	return out


func get_trick_summary() -> Array[Dictionary]:
	## Clean UI-ready projection of current_trick with exact power and winning badge.
	var out: Array[Dictionary] = []
	if current_trick.is_empty():
		return out

	var best_idx: int = 0
	var best_pwr: int = int(current_trick[0].get("power", 0))
	for i in range(1, current_trick.size()):
		var p: int = int(current_trick[i].get("power", 0))
		if p > best_pwr:
			best_pwr = p
			best_idx = i

	var dwarves: Array = mountain.get("dwarves", [])
	for i in range(current_trick.size()):
		var entry: Dictionary = current_trick[i]
		var s: int = int(entry.get("seat", 0))
		var cards: Array = entry.get("cards", [])
		var pwr: int = int(entry.get("power", 0))
		var is_blast: bool = bool(entry.get("is_blast", false))
		var tipsy_bonus: int = int(entry.get("tipsy_bonus", 0))
		var dwarf_name: String = String(entry.get("dwarf", ""))
		if dwarf_name == "" and s >= 0 and s < dwarves.size():
			dwarf_name = String(dwarves[s].get("name", clans[s]["clan"]))

		var card_label: String = "Dig"
		var sym: String = "◈"
		if is_blast:
			card_label = "ROCKET" if cards.size() == 2 else "BLAST x4"
			sym = "▲"
		elif cards.size() > 0:
			var c: Dictionary = cards[0]
			sym = String(c.get("symbol", "◈"))
			if CardDefs.is_right_bower(c, active_seam):
				card_label = "★RIGHT"
			elif CardDefs.is_left_bower(c, active_seam):
				card_label = "★LEFT"
			else:
				card_label = String(c.get("name", c.get("short", "Card")))

		var suffix: String = " (+2)" if tipsy_bonus > 0 else ""
		out.append({
			"seat": s,
			"clan": String(clans[s]["clan"]) if s >= 0 and s < clans.size() else "",
			"dwarf": dwarf_name,
			"card_name": card_label,
			"symbol": sym,
			"power": pwr,
			"is_blast": is_blast,
			"is_winning": (i == best_idx),
			"tipsy_bonus": tipsy_bonus,
			"summary": "%s: %s %d%s" % [dwarf_name, card_label, pwr, suffix],
		})
	return out


func can_sound_horn(seat: int) -> bool:
	var c: Dictionary = clans[seat]
	if phase != PHASE_DIG or seat != active_seat or bool(c["escaped"]):
		return false
	if c["hand"].is_empty():
		return true # Empty hand Clean Escape is always legal, even mid-trick
	if current_trick.size() > 0:
		return false # Normal Horn Knock requires the start of a turn
	return compute_slag(seat) <= KNOCK_SLAG_LIMIT


func find_meld_sets(hand: Array) -> Array[Dictionary]:
	## Finds legal Rummy melds: Vein Trios (3 same rank) or Tunnel Runs (3 consecutive same seam).
	var found: Array[Dictionary] = []

	# 1. Vein Trios (same rank, >= 3 cards)
	var by_rank: Dictionary = {}
	for card in hand:
		if card.get("kind", "") != "seam":
			continue
		var r: int = int(card["rank"])
		if not by_rank.has(r):
			by_rank[r] = []
		by_rank[r].append(card)

	for r in by_rank.keys():
		var group: Array = by_rank[r]
		if group.size() >= 3:
			var uids: Array[int] = [int(group[0]["uid"]), int(group[1]["uid"]), int(group[2]["uid"])]
			found.append({
				"kind": "trio",
				"label": "Vein Trio (%s x3)" % CardDefs.RANK_NAMES[r],
				"uids": uids,
			})

	# 2. Tunnel Runs (same seam, 3 consecutive ranks)
	var by_seam: Dictionary = {}
	for card in hand:
		if card.get("kind", "") != "seam":
			continue
		var s: String = String(card["seam"])
		if not by_seam.has(s):
			by_seam[s] = {}
		var r: int = int(card["rank"])
		if not by_seam[s].has(r):
			by_seam[s][r] = card

	for s in by_seam.keys():
		var rank_map: Dictionary = by_seam[s]
		for start_r in range(1, 6):
			if rank_map.has(start_r) and rank_map.has(start_r + 1) and rank_map.has(start_r + 2):
				var uids: Array[int] = [
					int(rank_map[start_r]["uid"]),
					int(rank_map[start_r + 1]["uid"]),
					int(rank_map[start_r + 2]["uid"]),
				]
				found.append({
					"kind": "run",
					"label": "%s Tunnel (%d-%d-%d)" % [CardDefs.SEAM_LABEL[s], start_r, start_r + 1, start_r + 2],
					"uids": uids,
				})

	return found


func find_layoff_options(seat: int) -> Array[Dictionary]:
	## 500 Rummy Piggyback Rails: find cards in hand that legally extend any clan's exposed rail.
	var options: Array[Dictionary] = []
	for target_seat in range(MAX_SEATS):
		var rails: Array = clans[target_seat]["rails"]
		for r_idx in range(rails.size()):
			var rail: Dictionary = rails[r_idx]
			for card in clans[seat]["hand"]:
				if _card_fits_rail(card, rail):
					options.append({
						"card_uid": int(card["uid"]),
						"target_seat": target_seat,
						"rail_index": r_idx,
						"label": "Lay %s on %s rail" % [card["name"], clans[target_seat]["clan"]],
					})
	return options


func find_bomb_in_hand(hand: Array) -> Dictionary:
	## Dou Dizhu Bomb (4 same rank) or Twin Magma Drill Rocket (both rockets).
	var rockets: Array[int] = []
	var by_rank: Dictionary = {}
	for card in hand:
		if card.get("is_rocket", false):
			rockets.append(int(card["uid"]))
		elif card.get("kind", "") == "seam":
			var r: int = int(card["rank"])
			if not by_rank.has(r):
				by_rank[r] = []
			by_rank[r].append(int(card["uid"]))

	if rockets.size() == 2:
		return {"kind": "rocket", "uids": rockets, "label": "Magma Rocket (x2 Pot!)"}
	for r in by_rank.keys():
		if by_rank[r].size() >= 4:
			return {
				"kind": "bomb",
				"uids": by_rank[r].slice(0, 4),
				"label": "Dynamite x4 (x2 Pot!)",
			}
	return {}


func can_snatch_tile(seat: int, tile: Dictionary) -> String:
	## Checks if seat can shout SNATCH! (Mahjong Pong or Kong) on a dumped Tailings Belt tile.
	if seat == last_dumper_seat or bool(clans[seat]["escaped"]):
		return ""
	if tile.is_empty() or tile.get("kind", "") != "seam":
		return ""
	var target_rank: int = int(tile["rank"])
	var matches: int = 0
	for card in clans[seat]["hand"]:
		if card.get("kind", "") == "seam" and int(card["rank"]) == target_rank:
			matches += 1
	if matches >= 3:
		return "kong"
	if matches >= 2:
		return "pong"
	return ""


func get_legal_offers(seat: int) -> Array[Dictionary]:
	## RankedActionOffer contract (UX_GUIDE §1.4): max 4 choices, never dead buttons.
	var offers: Array[Dictionary] = []

	if phase == PHASE_BID and seat == active_seat:
		offers.append({"id": "bid_pass", "label": "Pass", "detail": "Stay challenger", "disabled_reason": ""})
		for target in [2, 3]:
			var disabled: String = "" if target > highest_bid else "Need > %d" % highest_bid
			offers.append({
				"id": "bid_%d" % target,
				"label": "Bid %d Turns" % target,
				"detail": "Claim Foreman + Vault",
				"disabled_reason": disabled,
			})
		var alone_disabled: String = "" if 4 > highest_bid else "Already top bid"
		offers.append({
			"id": "bid_alone",
			"label": "Delve Alone (4)",
			"detail": "2x Pot, no rescue",
			"disabled_reason": alone_disabled,
		})
		return offers

	if phase == PHASE_SEAM and seat == foreman_seat:
		for s in CardDefs.SEAMS:
			var sister: String = CardDefs.SISTER_SEAM[s]
			offers.append({
				"id": "seam_%s" % s,
				"label": "%s %s" % [CardDefs.SEAM_SYMBOL[s], CardDefs.SEAM_LABEL[s]],
				"detail": "Left Bower: %s" % CardDefs.SEAM_LABEL[sister],
				"disabled_reason": "",
			})
		return offers

	if phase == PHASE_SNATCH and snatch_queue.size() > 0 and snatch_queue[0] == seat:
		var kind: String = can_snatch_tile(seat, last_dumped_tile)
		if kind == "kong":
			offers.append({"id": "snatch_kong", "label": "SNATCH KONG!", "detail": "+10g each + 2x Pot", "disabled_reason": ""})
		elif kind == "pong":
			offers.append({"id": "snatch_pong", "label": "SNATCH PONG!", "detail": "Complete Vein Trio", "disabled_reason": ""})
		offers.append({"id": "snatch_skip", "label": "Skip", "detail": "Keep hand hidden", "disabled_reason": ""})
		return offers

	if phase == PHASE_SIDE_BET and seat == active_seat:
		offers.append({"id": "bet_gold", "label": "Vault Gold (10g)", "detail": "Pays 25g if Relic", "disabled_reason": ""})
		offers.append({"id": "bet_euchre", "label": "Foreman Fails (10g)", "detail": "Pays 25g if Euchred", "disabled_reason": ""})
		offers.append({"id": "bet_collapse", "label": "Roof Drops (10g)", "detail": "Pays 25g if <=3 Pillars", "disabled_reason": ""})
		offers.append({"id": "bet_none", "label": "Hold Coins", "detail": "No side wager", "disabled_reason": ""})
		return offers

	return offers


func commit_action(seat: int, action_type: String, payload: Dictionary = {}) -> Dictionary:
	## Single validated entry point for all actions. Returns {ok, reason, events}.
	if seat < 0 or seat >= MAX_SEATS:
		return {"ok": false, "reason": "Invalid seat"}

	if action_type == "emote":
		var stamp: String = String(payload.get("stamp", "mug"))
		clans[seat]["last_emote"] = stamp
		action_log.append({"seat": seat, "type": "emote", "stamp": stamp})
		return {"ok": true, "reason": "", "events": ["emote"]}

	var res: Dictionary
	match phase:
		PHASE_BID:
			res = _handle_bid(seat, action_type, payload)
		PHASE_SEAM:
			res = _handle_seam(seat, action_type, payload)
		PHASE_BURY:
			res = _handle_bury(seat, action_type, payload)
		PHASE_DIG:
			res = _handle_dig(seat, action_type, payload)
		PHASE_SNATCH:
			res = _handle_snatch(seat, action_type)
		PHASE_SIDE_BET:
			res = _handle_side_bet(seat, action_type)
		PHASE_ASSAY:
			res = _handle_assay_step(action_type)
		PHASE_SUMMARY:
			res = _handle_next_expedition(action_type)
		_:
			res = {"ok": false, "reason": "Match already finished"}

	if res.get("ok", false):
		action_log.append({
			"seq": action_log.size() + 1,
			"seat": seat,
			"type": action_type,
			"payload": payload.duplicate(true),
		})
	return res


func _handle_bid(seat: int, action_type: String, payload: Dictionary) -> Dictionary:
	if seat != active_seat:
		return {"ok": false, "reason": "Wait for your turn to bid"}

	var clan_name: String = clans[seat]["clan"]
	var bid_events: Array[String] = []
	if action_type == "bid_pass":
		clans[seat]["passed_bid"] = true
		_log_chronicle("%s passed on the Foreman lantern." % clan_name)
	elif action_type == "bid_claim":
		var bid_val: int = int(payload.get("bid", 2))
		var alone: bool = bool(payload.get("alone", false))
		if bid_val <= highest_bid or bid_val > 4:
			return {"ok": false, "reason": "Bid must beat %d (up to 4)" % highest_bid}
		highest_bid = bid_val
		highest_bidder = seat
		delve_alone = alone
		if alone:
			if _double_pot("Delve Alone"):
				bid_events.append("pot_double")
			_log_chronicle("%s slammed DELVE ALONE for %d turns! Pot doubled to %dg (x%d)." % [
				clan_name, bid_val, pot_gold, pot_multiplier
			])
		else:
			_log_chronicle("%s bid %d turns for Foreman." % [clan_name, bid_val])
	else:
		return {"ok": false, "reason": "Unknown bid action"}

	bids_cast += 1
	if bids_cast >= MAX_SEATS or (highest_bid == 4 and delve_alone):
		# Resolve auction; if everyone passed, dealer/leader takes default 2-turn contract
		if highest_bidder == -1:
			foreman_seat = leader_seat
			foreman_bid = 2
			delve_alone = false
			_log_chronicle("All clans passed. %s took the default 2-turn Foreman contract." % clans[foreman_seat]["clan"])
		else:
			foreman_seat = highest_bidder
			foreman_bid = highest_bid

		# Give the 3 hidden Kitty tiles to Foreman
		for k in kitty:
			k["face"] = "face_up"
			clans[foreman_seat]["hand"].append(k)
		kitty.clear()
		_sort_hand(clans[foreman_seat]["hand"])
		last_turn_winner = foreman_seat
		active_seat = foreman_seat
		phase = PHASE_SEAM
		bid_events.append("auction_won")
		return {"ok": true, "reason": "", "events": bid_events}

	active_seat = (active_seat + 1) % MAX_SEATS
	bid_events.append("bid")
	return {"ok": true, "reason": "", "events": bid_events}


func _handle_seam(seat: int, action_type: String, payload: Dictionary) -> Dictionary:
	if seat != foreman_seat or action_type != "pick_seam":
		return {"ok": false, "reason": "Only Foreman picks the Active Seam"}
	var seam: String = String(payload.get("seam", "gold"))
	if not CardDefs.SEAMS.has(seam):
		return {"ok": false, "reason": "Invalid seam"}

	active_seam = seam
	for c in clans:
		_sort_hand(c["hand"])
	_log_chronicle("%s set %s as Active Seam. %s Master promoted to Left Bower." % [
		clans[foreman_seat]["clan"],
		CardDefs.SEAM_LABEL[seam],
		CardDefs.SEAM_LABEL[CardDefs.SISTER_SEAM[seam]],
	])
	phase = PHASE_BURY
	active_seat = foreman_seat
	return {"ok": true, "reason": "", "events": ["seam_picked"]}


func _handle_bury(seat: int, action_type: String, payload: Dictionary) -> Dictionary:
	if seat != foreman_seat or action_type != "bury_vault":
		return {"ok": false, "reason": "Foreman must bury 3 tiles into the Sealed Vault"}
	var uids: Array = payload.get("uids", [])
	if uids.size() != 3:
		return {"ok": false, "reason": "Pick exactly 3 cards to seal in the Vault"}

	var hand: Array = clans[foreman_seat]["hand"]
	var removed: Array[Dictionary] = []
	for uid in uids:
		var idx: int = _find_card_index(hand, int(uid))
		if idx == -1:
			# Roll back
			for r in removed:
				hand.append(r)
			return {"ok": false, "reason": "Selected card is not in hand"}
		var card: Dictionary = hand[idx]
		hand.remove_at(idx)
		card["face"] = "face_down"
		removed.append(card)

	sealed_vault = removed
	_sort_hand(hand)
	_log_chronicle("%s sealed 3 tiles inside the Layer-5 Vault." % clans[foreman_seat]["clan"])

	phase = PHASE_DIG
	turn_index = 0
	leader_seat = foreman_seat
	active_seat = leader_seat
	current_trick.clear()
	trick_lead_seam = ""
	return {"ok": true, "reason": "", "events": ["vault_sealed"]}


func _handle_dig(seat: int, action_type: String, payload: Dictionary) -> Dictionary:
	if seat != active_seat:
		return {"ok": false, "reason": "Wait for your turn"}
	if bool(clans[seat]["escaped"]):
		return {"ok": false, "reason": "Your clan already escaped up the lift"}

	var clan: Dictionary = clans[seat]

	# 1. Rummy Meld (free action before committing dig play)
	if action_type == "meld":
		var uids: Array = payload.get("uids", [])
		var melds: Array[Dictionary] = find_meld_sets(clan["hand"])
		var matched: Dictionary = {}
		for m in melds:
			if _same_uid_set(m["uids"], uids):
				matched = m
				break
		if matched.is_empty():
			return {"ok": false, "reason": "Cards do not form a Vein Trio or Tunnel Run"}
		var rail_cards: Array[Dictionary] = []
		for u in matched["uids"]:
			var idx: int = _find_card_index(clan["hand"], int(u))
			if idx >= 0:
				rail_cards.append(clan["hand"][idx])
				clan["hand"].remove_at(idx)
		clan["rails"].append({"kind": matched["kind"], "cards": rail_cards})
		_log_chronicle("%s laid down %s on their minecart rail." % [clan["clan"], matched["label"]])
		if clan["hand"].is_empty():
			return _resolve_horn_knock(seat)
		return {"ok": true, "reason": "", "events": ["meld"]}

	# 2. 500 Rummy Piggyback Lay-Off onto an exposed rail
	if action_type == "layoff":
		var card_uid: int = int(payload.get("card_uid", -1))
		var target_seat: int = int(payload.get("target_seat", -1))
		var rail_idx: int = int(payload.get("rail_index", -1))
		var idx: int = _find_card_index(clan["hand"], card_uid)
		if idx == -1 or target_seat < 0 or target_seat >= MAX_SEATS:
			return {"ok": false, "reason": "Invalid piggyback rail target"}
		var rails: Array = clans[target_seat]["rails"]
		if rail_idx < 0 or rail_idx >= rails.size():
			return {"ok": false, "reason": "Target rail not found"}
		var card: Dictionary = clan["hand"][idx]
		if not _card_fits_rail(card, rails[rail_idx]):
			return {"ok": false, "reason": "Card does not extend that rail"}
		clan["hand"].remove_at(idx)
		rails[rail_idx]["cards"].append(card)
		_log_chronicle("%s piggybacked %s onto %s's rail." % [clan["clan"], card["name"], clans[target_seat]["clan"]])
		if clan["hand"].is_empty():
			return _resolve_horn_knock(seat)
		return {"ok": true, "reason": "", "events": ["layoff"]}

	# 3. 500 Rummy Deep Tailings Belt Fishing
	if action_type == "fish_belt":
		var belt_idx: int = int(payload.get("belt_index", tailings_belt.size() - 1))
		if belt_idx < 0 or belt_idx >= tailings_belt.size():
			return {"ok": false, "reason": "Tailings Belt is empty"}
		var taken: int = 0
		while tailings_belt.size() > belt_idx:
			var tile: Dictionary = tailings_belt.pop_back()
			tile["face"] = "face_up"
			clan["hand"].append(tile)
			taken += 1
		_sort_hand(clan["hand"])
		_log_chronicle("%s fished %d tile(s) off the Tailings Belt." % [clan["clan"], taken])
		return {"ok": true, "reason": "", "events": ["fish_belt"]}

	# 4. Gin Rummy Sound the Horn (Knock vs Claim-Jump Undercut) -> triggers Sichuan Bloody Collapse!
	if action_type == "sound_horn":
		if not can_sound_horn(seat):
			return {"ok": false, "reason": "Need Slag <= %d at the start of a turn" % KNOCK_SLAG_LIMIT}
		return _resolve_horn_knock(seat)

	# 5. Dou Dizhu Dynamite Bomb or Twin Magma Drill Rocket!
	if action_type == "blast_bomb":
		var bomb: Dictionary = find_bomb_in_hand(clan["hand"])
		if bomb.is_empty():
			return {"ok": false, "reason": "No 4-of-a-kind Dynamite or Twin Magma Drill in hand"}
		var bomb_cards: Array[Dictionary] = []
		for u in bomb["uids"]:
			var idx: int = _find_card_index(clan["hand"], int(u))
			if idx >= 0:
				bomb_cards.append(clan["hand"][idx])
				clan["hand"].remove_at(idx)
		var doubled: bool = _double_pot(bomb["label"])
		var dig_ev: Dictionary = MountainGen.dig_step(mountain, seat, bomb_cards[0], true)
		clan["ore_bonus"] = int(clan["ore_bonus"]) + int(dig_ev["bonus_gold"])
		var pwr: int = 40 if bomb["kind"] == "rocket" else 32
		current_trick.append({
			"seat": seat,
			"dwarf": String(dig_ev["dwarf"]),
			"cards": bomb_cards,
			"power": pwr,
			"is_blast": true,
			"tipsy_bonus": 0,
		})
		_queue_dig_callouts(dig_ev, 0)
		_log_chronicle("%s detonated %s! Pot doubled to %dg (x%d). %d pillars left." % [
			clan["clan"], bomb["label"], pot_gold, pot_multiplier, int(mountain["pillars"])
		])
		# Refill 1 deep card so player stays active
		_draw_one(seat)
		var adv: Dictionary = _advance_after_play(seat, bomb_cards[0])
		if doubled and adv.has("events"):
			adv["events"].append("pot_double")
		return adv

	# 6. Normal Dig Card Play
	if action_type == "play_card":
		var uid: int = int(payload.get("uid", -1))
		var idx: int = _find_card_index(clan["hand"], uid)
		if idx == -1:
			return {"ok": false, "reason": "Pick a card from your hand to dig"}
		var card: Dictionary = clan["hand"][idx]
		clan["hand"].remove_at(idx)

		var boost_rank: int = int(mountain["trait"]["boost_rank"])
		var eff_seam: String = CardDefs.effective_seam(card, active_seam)
		if current_trick.is_empty():
			trick_lead_seam = eff_seam

		var pwr: int = CardDefs.card_power(card, active_seam, boost_rank)
		# Off-seam non-trump penalty unless following lead seam or active seam
		var off_seam_penalty: int = 0
		if current_trick.size() > 0 and eff_seam != trick_lead_seam and eff_seam != active_seam and not card.get("is_rocket", false):
			var clamped_pwr: int = maxi(1, pwr - 4)
			off_seam_penalty = pwr - clamped_pwr
			pwr = clamped_pwr

		# Dwarf Fortress-lite mood mechanic: tipsy grants +2 dig power on next dig card (consumed on play!)
		var tipsy_bonus: int = 2 if get_dwarf_mood(seat) == "tipsy" else 0
		if tipsy_bonus > 0:
			pwr += tipsy_bonus

		var dig_ev: Dictionary = MountainGen.dig_step(mountain, seat, card, false)
		clan["ore_bonus"] = int(clan["ore_bonus"]) + int(dig_ev["bonus_gold"])

		# Pillar wear on regular deep digs (every 2nd play cracks 1 pillar unless shored or magma quenched)
		var quenched: bool = bool(dig_ev.get("quenched_magma", false))
		if int(card["rank"]) != 3 and not quenched and (current_trick.size() % 2 == 1):
			mountain["pillars"] = maxi(0, int(mountain["pillars"]) - 1)

		current_trick.append({
			"seat": seat,
			"dwarf": String(dig_ev["dwarf"]),
			"cards": [card],
			"power": pwr,
			"is_blast": false,
			"tipsy_bonus": tipsy_bonus,
		})
		_queue_dig_callouts(dig_ev, tipsy_bonus)

		var tipsy_tag: String = " [tipsy +2]" if tipsy_bonus > 0 else ""
		var beat: String = "%s sent %s with %s (pwr %d%s)." % [clan["clan"], dig_ev["dwarf"], card["name"], pwr, tipsy_tag]
		if quenched:
			beat = "%s quenched magma into Obsidian Glass (+15g, 0 pillar loss)!" % dig_ev["dwarf"]
			last_math_note = "Soaked quench: Magma -> Obsidian Glass (+15g, 0 pillar loss)%s" % tipsy_tag
		elif int(dig_ev["flooded_row"]) >= 0:
			beat = "%s breached water on Layer %d; tunnels flooded." % [dig_ev["dwarf"], int(dig_ev["flooded_row"]) + 1]
			last_math_note = "Water breach: Layer %d flooded, -1 pillar%s" % [int(dig_ev["flooded_row"]) + 1, tipsy_tag]
		elif int(dig_ev["pillar_delta"]) > 0:
			beat += " Shored +1 pillar."
			last_math_note = "Brace: +1 pillar (now %d/%d)%s" % [int(mountain["pillars"]), int(mountain["max_pillars"]), tipsy_tag]
		elif int(dig_ev["bonus_gold"]) > 0:
			beat += " Found +%dg ore." % int(dig_ev["bonus_gold"])
			if tipsy_bonus > 0:
				last_math_note = "Dig: %s pwr %d (tipsy +2 consumed, +%dg ore)" % [card["name"], pwr, int(dig_ev["bonus_gold"])]
		elif tipsy_bonus > 0:
			var pen_note: String = " (-%d off-seam)" % off_seam_penalty if off_seam_penalty > 0 else ""
			last_math_note = "Dig: %s pwr %d (tipsy +2 consumed%s)" % [card["name"], pwr, pen_note]
		_log_chronicle(beat)

		# Put card onto Tailings Belt and check for Mahjong SNATCH interrupts!
		last_dumped_tile = card
		last_dumper_seat = seat
		tailings_belt.append(card)
		if tailings_belt.size() > 6:
			tailings_belt.remove_at(0)

		# Draw replacement tile from deep strata so hand stays rich
		_draw_one(seat)
		return _advance_after_play(seat, card)

	return {"ok": false, "reason": "Unknown dig action"}


func _advance_after_play(seat: int, dumped_card: Dictionary) -> Dictionary:
	# Check Pillar 0 instant collapse first
	if int(mountain["pillars"]) <= 0:
		_resolve_pillar_collapse()
		return {"ok": true, "reason": "", "events": ["collapse"]}

	# Check if any active rival can SNATCH (Pong/Kong) the dumped tile!
	snatch_queue.clear()
	for offset in range(1, MAX_SEATS):
		var s: int = (seat + offset) % MAX_SEATS
		if can_snatch_tile(s, dumped_card) != "":
			snatch_queue.append(s)

	if snatch_queue.size() > 0:
		phase = PHASE_SNATCH
		active_seat = snatch_queue[0]
		return {"ok": true, "reason": "", "events": ["play", "snatch_window"]}

	return _continue_trick_or_next_turn()


func _handle_snatch(seat: int, action_type: String) -> Dictionary:
	if snatch_queue.is_empty() or snatch_queue[0] != seat:
		return {"ok": false, "reason": "Not your Snatch window"}

	if action_type == "snatch_skip":
		snatch_queue.remove_at(0)
		if snatch_queue.size() > 0:
			active_seat = snatch_queue[0]
			return {"ok": true, "reason": "", "events": ["snatch_skip"]}
		phase = PHASE_DIG
		return _continue_trick_or_next_turn()

	var kind: String = can_snatch_tile(seat, last_dumped_tile)
	if kind == "":
		return {"ok": false, "reason": "No legal Pong or Kong claim"}

	if (action_type == "snatch_pong" and (kind == "pong" or kind == "kong")) or (action_type == "snatch_kong" and kind == "kong"):
		var need: int = 3 if action_type == "snatch_kong" else 2
		var target_rank: int = int(last_dumped_tile["rank"])
		var clan: Dictionary = clans[seat]
		var taken: Array[Dictionary] = [last_dumped_tile]

		# Pop from tailings belt
		if tailings_belt.size() > 0 and int(tailings_belt[tailings_belt.size() - 1]["uid"]) == int(last_dumped_tile["uid"]):
			tailings_belt.pop_back()

		var pulled: int = 0
		for i in range(clan["hand"].size() - 1, -1, -1):
			var c: Dictionary = clan["hand"][i]
			if c.get("kind", "") == "seam" and int(c["rank"]) == target_rank:
				taken.append(c)
				clan["hand"].remove_at(i)
				pulled += 1
				if pulled >= need:
					break

		var rail_kind: String = "kong" if need == 3 else "pong"
		clan["rails"].append({"kind": rail_kind, "cards": taken})
		var kong_doubled: bool = false

		if rail_kind == "kong":
			# Instant Motherlode Kong Royalty: 10g from each active rival + bonus draw + 2x Pot!
			var royalty_total: int = 0
			for other in range(MAX_SEATS):
				if other != seat and not bool(clans[other]["escaped"]):
					var pay: int = mini(10, int(clans[other]["gold"]))
					clans[other]["gold"] = int(clans[other]["gold"]) - pay
					royalty_total += pay
			clan["gold"] = int(clan["gold"]) + royalty_total
			kong_doubled = _double_pot("Motherlode Kong")
			_draw_one(seat)
			_log_chronicle("%s shouted SNATCH KONG on %s! Collected %dg royalty and doubled Pot to x%d." % [
				clan["clan"], last_dumped_tile["name"], royalty_total, pot_multiplier
			])
		else:
			_log_chronicle("%s shouted SNATCH PONG on %s from the Tailings Belt." % [
				clan["clan"], last_dumped_tile["name"]
			])

		snatch_queue.clear()
		phase = PHASE_DIG
		var cont: Dictionary = _continue_trick_or_next_turn()
		if kong_doubled and cont.has("events"):
			cont["events"].append("pot_double")
		return cont

	return {"ok": false, "reason": "Unknown snatch action"}


func _continue_trick_or_next_turn() -> Dictionary:
	var active_clans: Array[int] = _active_underground_seats()
	if active_clans.size() <= 1:
		# Bloody Collapse finished — go straight to Side-Bet / Assay
		_enter_side_bet_or_assay()
		return {"ok": true, "reason": "", "events": ["bloody_end"]}

	# Check if everyone underground has played in this turn
	var played_seats: Array[int] = []
	for entry in current_trick:
		played_seats.append(int(entry["seat"]))

	var next_seat: int = -1
	for offset in range(1, MAX_SEATS + 1):
		var candidate: int = (active_seat + offset) % MAX_SEATS
		if not bool(clans[candidate]["escaped"]) and not played_seats.has(candidate):
			next_seat = candidate
			break

	if next_seat != -1:
		active_seat = next_seat
		return {"ok": true, "reason": "", "events": ["next_player"]}

	# Resolve this turn's trick winner!
	var win_seat: int = int(current_trick[0]["seat"])
	var win_pwr: int = int(current_trick[0]["power"])
	var win_was_big: bool = bool(current_trick[0]["is_blast"])
	for entry in current_trick:
		if int(entry["power"]) > win_pwr:
			win_pwr = int(entry["power"])
			win_seat = int(entry["seat"])
			win_was_big = bool(entry["is_blast"])

	clans[win_seat]["tricks_won"] = int(clans[win_seat]["tricks_won"]) + 1
	last_turn_winner = win_seat
	_log_chronicle("Turn %d won by %s (power %d)." % [turn_index + 1, clans[win_seat]["clan"], win_pwr])

	current_trick.clear()
	trick_lead_seam = ""
	turn_index += 1

	if turn_index >= MAX_TURNS or int(mountain["pillars"]) <= 0:
		# Before cracking the Layer-5 Sealed Vault, open Tavern Side-Claims!
		mountain["vault_big_break"] = win_was_big
		_enter_side_bet_or_assay()
		return {"ok": true, "reason": "", "events": ["turn_won", "side_bet_open"]}

	leader_seat = win_seat
	active_seat = win_seat
	return {"ok": true, "reason": "", "events": ["turn_won"]}


func _resolve_horn_knock(knocker: int) -> Dictionary:
	## Gin Rummy Knock vs Claim-Jump Undercut + Sichuan Bloody Collapse!
	var knocker_slag: int = compute_slag(knocker)
	var undercut_seat: int = -1
	var best_rival_slag: int = knocker_slag

	for s in range(MAX_SEATS):
		if s == knocker or bool(clans[s]["escaped"]):
			continue
		var r_slag: int = compute_slag(s)
		if r_slag <= best_rival_slag:
			best_rival_slag = r_slag
			undercut_seat = s

	var escaped_count: int = _escaped_count()
	var share_pct: int = 45 if escaped_count == 0 else (30 if escaped_count == 1 else 20)
	var raw_share: int = maxi(15, (pot_gold * share_pct) / 100)
	var trait_bonus: int = 10 if mountain["trait"]["id"] == "heavy_boulders" else 0

	if undercut_seat != -1:
		# CLAIM-JUMPED (Undercut)!
		var steal: int = mini(pot_gold, raw_share + 20)
		pot_gold -= steal
		clans[undercut_seat]["gold"] = int(clans[undercut_seat]["gold"]) + steal
		clans[undercut_seat]["pot_claimed"] = int(clans[undercut_seat]["pot_claimed"]) + steal
		clans[undercut_seat]["escaped"] = true
		clans[undercut_seat]["escape_rank"] = escaped_count + 1
		_log_chronicle("CLAIM-JUMP! %s sounded the Horn at Slag %d, but %s undercut at Slag %d and stole %dg!" % [
			clans[knocker]["clan"], knocker_slag, clans[undercut_seat]["clan"], best_rival_slag, steal
		])
		last_math_note = "Undercut: Slag %d <= %d -> %s claimed %dg" % [best_rival_slag, knocker_slag, clans[undercut_seat]["clan"], steal]
		_queue_callout("CLAIM-JUMP! +%dg" % steal, Vector2(3.5, 1.5), "danger")
	else:
		var payout: int = mini(pot_gold, raw_share) + trait_bonus
		pot_gold = maxi(0, pot_gold - mini(pot_gold, raw_share))
		clans[knocker]["gold"] = int(clans[knocker]["gold"]) + payout
		clans[knocker]["pot_claimed"] = int(clans[knocker]["pot_claimed"]) + payout
		clans[knocker]["escaped"] = true
		clans[knocker]["escape_rank"] = escaped_count + 1
		_log_chronicle("%s sounded the Horn at Slag %d and escaped up the lift with %dg! Bloody Collapse continues." % [
			clans[knocker]["clan"], knocker_slag, payout
		])
		last_math_note = "Horn Escape #%d: Slag %d <= %d -> +%dg" % [escaped_count + 1, knocker_slag, KNOCK_SLAG_LIMIT, payout]
		_queue_callout("HORN! +%dg" % payout, Vector2(3.5, 1.5), "gold")

	# Guard against empty-handed knocker remaining stuck underground after an undercut
	if not bool(clans[knocker]["escaped"]) and clans[knocker]["hand"].is_empty():
		_draw_one(knocker)
		if clans[knocker]["hand"].is_empty():
			clans[knocker]["escaped"] = true
			clans[knocker]["escape_rank"] = _escaped_count()

	# Advance to next active underground clan (Sichuan Bloody End)
	var remaining: Array[int] = _active_underground_seats()
	if remaining.size() <= 1:
		_enter_side_bet_or_assay()
		return {"ok": true, "reason": "", "events": ["horn", "bloody_end"]}

	if current_trick.size() > 0:
		var cont: Dictionary = _continue_trick_or_next_turn()
		var evs: Array = ["horn"]
		for e in cont.get("events", []):
			evs.append(e)
		return {"ok": true, "reason": "", "events": evs}

	for offset in range(1, MAX_SEATS + 1):
		var cand: int = (knocker + offset) % MAX_SEATS
		if not bool(clans[cand]["escaped"]):
			active_seat = cand
			break
	return {"ok": true, "reason": "", "events": ["horn"]}


func _resolve_pillar_collapse() -> void:
	## Pillar 0 hits: Sichuan Ready vs Unready rescue damages + Big Two Boulder 2x penalty!
	var ready_seats: Array[int] = []
	var unready_seats: Array[int] = []
	for s in _active_underground_seats():
		if compute_slag(s) <= READY_SLAG_LIMIT:
			ready_seats.append(s)
		else:
			unready_seats.append(s)

	for u in unready_seats:
		# Count heavy Rank-6 Boulders still held (Big Two caught-holding penalty)
		var boulders: int = 0
		for card in clans[u]["hand"]:
			if int(card.get("rank", 0)) == 6:
				boulders += 1
		var fine: int = 15 + boulders * 15
		var paid: int = mini(fine, int(clans[u]["gold"]))
		clans[u]["gold"] = int(clans[u]["gold"]) - paid
		if ready_seats.size() > 0:
			var each: int = paid / ready_seats.size()
			for r in ready_seats:
				clans[r]["gold"] = int(clans[r]["gold"]) + each
		else:
			pot_gold += paid

	_log_chronicle("PILLAR 0 SNAPPED! %d clan(s) waited at the lift; %d caught deep in rubble." % [
		ready_seats.size(), unready_seats.size()
	])
	_enter_side_bet_or_assay()


func _enter_side_bet_or_assay() -> void:
	phase = PHASE_SIDE_BET
	side_bets_cast = 0
	active_seat = 0


func _handle_side_bet(seat: int, action_type: String) -> Dictionary:
	if seat != active_seat:
		return {"ok": false, "reason": "Wait for your side-claim turn"}
	if not ["bet_gold", "bet_euchre", "bet_collapse", "bet_none"].has(action_type):
		return {"ok": false, "reason": "Invalid Tavern Side-Claim"}

	var clan: Dictionary = clans[seat]
	if action_type != "bet_none" and int(clan["gold"]) >= 10:
		clan["gold"] = int(clan["gold"]) - 10
		clan["side_bet"] = action_type
		clan["side_stake"] = 10
	else:
		clan["side_bet"] = "bet_none"
		clan["side_stake"] = 0

	side_bets_cast += 1
	if side_bets_cast >= MAX_SEATS:
		phase = PHASE_ASSAY
		assay_reveal_index = 0
		assay_results.clear()
		mountain["vault_open"] = true
		return {"ok": true, "reason": "", "events": ["assay_start"]}

	active_seat = (active_seat + 1) % MAX_SEATS
	return {"ok": true, "reason": "", "events": ["side_bet"]}


func _handle_assay_step(action_type: String) -> Dictionary:
	## Rhythmic 1-by-1 Fan-Tan Assay Reveal of the 3 buried Sealed Vault tiles!
	if action_type != "assay_next":
		return {"ok": false, "reason": "Tap Assay to reveal the next Vault tile"}

	if assay_reveal_index < sealed_vault.size():
		var tile: Dictionary = sealed_vault[assay_reveal_index]
		tile["face"] = "face_up"
		var mult: int = 4 if bool(mountain.get("vault_big_break", false)) else 2
		var delta: int = int(tile["relic_value"]) * (1 if bool(tile["is_trap"]) else mult)
		assay_results.append({
			"tile": tile,
			"delta": delta,
			"mult": mult,
		})
		assay_reveal_index += 1
		if bool(tile["is_trap"]):
			_queue_callout("GAS TRAP %dg!" % delta, Vector2(3.5, 4.0), "danger")
			return {"ok": true, "reason": "", "events": ["assay_trap"]}
		_queue_callout("VAULT +%dg" % delta, Vector2(3.5, 4.0), "gold")
		return {"ok": true, "reason": "", "events": ["assay_flip"]}

	var swept_double: bool = _finalize_expedition_payouts()
	var settle_events: Array[String] = ["expedition_settled"]
	if swept_double:
		settle_events.append("pot_double")
	return {"ok": true, "reason": "", "events": settle_events}


func _finalize_expedition_payouts() -> bool:
	var doubled_pot: bool = false
	# 1. Vault Break payout to Turn-5 winner (Tractor / Sheng Ji)
	var vault_sum: int = 0
	var vault_has_relic: bool = false
	for r in assay_results:
		vault_sum += int(r["delta"])
		if int(r["delta"]) > 0:
			vault_has_relic = true

	var breaker: Dictionary = clans[last_turn_winner]
	breaker["gold"] = maxi(0, int(breaker["gold"]) + vault_sum)

	# 2. Ore mined on the procedural cutaway
	for c in clans:
		c["gold"] = int(c["gold"]) + int(c["ore_bonus"])

	# 3. Foreman Contract vs Cave-In Euchred + Clean Sweep (Dou Dizhu Spring)
	var foreman: Dictionary = clans[foreman_seat]
	var foreman_made_it: bool = int(foreman["tricks_won"]) >= foreman_bid
	var rivals_melded: bool = false
	for s in range(MAX_SEATS):
		if s != foreman_seat and clans[s]["rails"].size() > 0:
			rivals_melded = true

	var scaled_pot: int = pot_gold * pot_multiplier
	if foreman_made_it:
		if not rivals_melded:
			doubled_pot = _double_pot("Clean Sweep")
			scaled_pot = pot_gold * pot_multiplier
		var payout: int = maxi(20, scaled_pot)
		foreman["gold"] = int(foreman["gold"]) + payout
		foreman["pot_claimed"] = int(foreman["pot_claimed"]) + payout
		_log_chronicle("%s met their %d-turn claim! Won %dg (%dg x%d)." % [
			foreman["clan"], foreman_bid, payout, pot_gold, pot_multiplier
		])
		last_math_note = "Claim Met: %dg x %d = +%dg to %s (Vault %+dg)" % [
			pot_gold, pot_multiplier, payout, foreman["clan"], vault_sum
		]
	else:
		# CAVE-IN EUCHRED! Rivals split 2x the remaining Pot!
		var euchre_pot: int = maxi(30, pot_gold * mini(MAX_MULTIPLIER, pot_multiplier * 2))
		var split: int = euchre_pot / 3
		for s in range(MAX_SEATS):
			if s != foreman_seat:
				clans[s]["gold"] = int(clans[s]["gold"]) + split
				clans[s]["pot_claimed"] = int(clans[s]["pot_claimed"]) + split
		_queue_callout("EUCHRED!", Vector2(3.5, 2.2), "danger")
		_log_chronicle("EUCHRED! %s only won %d/%d turns. Rivals split %dg (%dg each)!" % [
			foreman["clan"], int(foreman["tricks_won"]), foreman_bid, euchre_pot, split
		])
		last_math_note = "EUCHRED (%d/%d): Rivals split %dg = +%dg each (Vault %+dg)" % [
			int(foreman["tricks_won"]), foreman_bid, euchre_pot, split, vault_sum
		]

	# 4. Settle Tavern Side-Claims (Sic Bo / Fan-Tan)
	var roof_dropped: bool = int(mountain["pillars"]) <= 3
	for c in clans:
		var bet: String = String(c["side_bet"])
		var won_bet: bool = false
		if bet == "bet_gold" and vault_has_relic:
			won_bet = true
		elif bet == "bet_euchre" and not foreman_made_it:
			won_bet = true
		elif bet == "bet_collapse" and roof_dropped:
			won_bet = true
		if won_bet:
			c["gold"] = int(c["gold"]) + 25

	pot_gold = 0
	if expedition >= EXPEDITIONS_PER_MATCH:
		phase = PHASE_MATCH_OVER
		var top_seat: int = 0
		for s in range(1, MAX_SEATS):
			if int(clans[s]["gold"]) > int(clans[top_seat]["gold"]):
				top_seat = s
		match_winner_seat = top_seat
		_log_chronicle("Match complete! %s won the Mountain Crown with %dg." % [
			clans[top_seat]["clan"], int(clans[top_seat]["gold"])
		])
	else:
		phase = PHASE_SUMMARY
	return doubled_pot


func _handle_next_expedition(action_type: String) -> Dictionary:
	if action_type != "next_expedition":
		return {"ok": false, "reason": "Tap Next Expedition to continue"}
	start_expedition()
	return {"ok": true, "reason": "", "events": ["expedition_started"]}


func state_hash() -> int:
	## Deterministic state fingerprint for replay verification and Blazium peer parity checks.
	var parts: PackedStringArray = [
		str(expedition), phase, str(turn_index), str(active_seat),
		str(pot_gold), str(pot_multiplier), str(foreman_seat), active_seam,
		str(mountain.get("pillars", 0)),
	]
	for c in clans:
		parts.append("%d:%d:%d:%d" % [
			int(c["gold"]), c["hand"].size(), c["rails"].size(), int(c["tricks_won"])
		])
	for d in mountain.get("dwarves", []):
		parts.append("%d,%d:%s" % [int(d["x"]), int(d["y"]), String(d.get("mood", "keen"))])
	return DeepRng.hash_string("|".join(parts))


func _double_pot(_reason: String) -> bool:
	var prev: int = pot_multiplier
	pot_multiplier = mini(MAX_MULTIPLIER, pot_multiplier * 2)
	if pot_multiplier > prev:
		_queue_callout("POT x%d!" % pot_multiplier, Vector2(3.5, 0.8), "gold")
		return true
	return false


func _queue_callout(text: String, grid_pos: Vector2, color_key: String) -> void:
	pending_callouts.append({
		"text": text,
		"pos": grid_pos,
		"color_key": color_key,
	})
	if pending_callouts.size() > 10:
		pending_callouts.pop_front()


func _queue_dig_callouts(dig_ev: Dictionary, tipsy_bonus: int) -> void:
	var gx: float = float(dig_ev.get("x", 3))
	var gy: float = float(dig_ev.get("y", 1))
	var pos := Vector2(gx, gy)
	if bool(dig_ev.get("quenched_magma", false)):
		_queue_callout("+15g OBSIDIAN!", pos, "teal")
	elif int(dig_ev.get("flooded_row", -1)) >= 0:
		_queue_callout("FLOOD!", pos, "teal")
	elif int(dig_ev.get("pillar_delta", 0)) > 0:
		_queue_callout("PILLAR +1", pos, "teal")
	elif int(dig_ev.get("bonus_gold", 0)) > 0:
		var lbl: String = "+%dg ORE" % int(dig_ev["bonus_gold"])
		if String(dig_ev.get("mood", "")) == "tipsy":
			lbl = "+%dg TIPSY!" % int(dig_ev["bonus_gold"])
		_queue_callout(lbl, pos, "gold")
	if tipsy_bonus > 0:
		_queue_callout("TIPSY +2", pos + Vector2(0.0, -0.35), "violet")


func _draw_one(seat: int) -> void:
	if deck.size() > 0:
		var card: Dictionary = deck.pop_back()
		card["face"] = "face_up"
		clans[seat]["hand"].append(card)
		_sort_hand(clans[seat]["hand"])


func _active_underground_seats() -> Array[int]:
	var out: Array[int] = []
	for s in range(MAX_SEATS):
		if not bool(clans[s]["escaped"]):
			out.append(s)
	return out


func _escaped_count() -> int:
	var n: int = 0
	for c in clans:
		if bool(c["escaped"]):
			n += 1
	return n


func _card_fits_rail(card: Dictionary, rail: Dictionary) -> bool:
	if card.get("kind", "") != "seam":
		return false
	var cards: Array = rail["cards"]
	if cards.is_empty():
		return false
	var rkind: String = String(rail["kind"])
	if rkind == "trio" or rkind == "pong" or rkind == "kong":
		return int(card["rank"]) == int(cards[0]["rank"]) and cards.size() < 4
	if rkind == "run":
		var seam: String = String(cards[0]["seam"])
		if String(card["seam"]) != seam:
			return false
		var min_r: int = 99
		var max_r: int = -1
		for rc in cards:
			min_r = mini(min_r, int(rc["rank"]))
			max_r = maxi(max_r, int(rc["rank"]))
		var cr: int = int(card["rank"])
		return cr == min_r - 1 or cr == max_r + 1
	return false


func _find_card_index(hand: Array, uid: int) -> int:
	for i in range(hand.size()):
		if int(hand[i]["uid"]) == uid:
			return i
	return -1


func _same_uid_set(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	var sa: Array[int] = []
	var sb: Array[int] = []
	for x in a:
		sa.append(int(x))
	for y in b:
		sb.append(int(y))
	sa.sort()
	sb.sort()
	return sa == sb


func _sort_hand(hand: Array) -> void:
	hand.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: int = CardDefs.card_power(a, active_seam)
		var pb: int = CardDefs.card_power(b, active_seam)
		if pa != pb:
			return pa > pb
		return int(a["uid"]) < int(b["uid"])
	)


func _log_chronicle(line: String) -> void:
	chronicle.append(line)
	if chronicle.size() > 24:
		chronicle.remove_at(0)
