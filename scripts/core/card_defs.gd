class_name CardDefs
extends RefCounted

## Card, Seam, Dwarf Crew, and Vault definitions for Deep Claim.
## Pure physical cards: bare names, canonical symbols, 3 exact states (face_down, locked, face_up).

const SEAMS: Array[String] = ["gold", "mithril", "obsidian", "crystal"]

# Euchre sister seams for Left Bower promotion:
# Gold <-> Mithril (Metal pair), Obsidian <-> Crystal (Stone pair)
const SISTER_SEAM: Dictionary = {
	"gold": "mithril",
	"mithril": "gold",
	"obsidian": "crystal",
	"crystal": "obsidian",
}

const SEAM_LABEL: Dictionary = {
	"gold": "Gold",
	"mithril": "Mithril",
	"obsidian": "Obsidian",
	"crystal": "Crystal",
}

# ASCII-safe seam badges (vector icons are drawn in CardView/MountainDiorama;
# Godot Web fallback font has no emoji/geometric Unicode glyphs).
const SEAM_SYMBOL: Dictionary = {
	"gold": "G",
	"mithril": "M",
	"obsidian": "O",
	"crystal": "C",
}

# Ranks 1..6 per seam + Master Dwarf (rank 7 -> becomes Right/Left Bower when seam is Active!)
# Plus 2 Twin Magma Drills (Dou Dizhu Rocket pair) and 4 Vault Relics / Gas Traps.
const RANK_NAMES: Dictionary = {
	1: "Pick",
	2: "Cart",
	3: "Brace",
	4: "Vein",
	5: "Smelter",
	6: "Boulder", # Heavy Big-Two style deadwood (2x collapse penalty if caught unmelded!)
	7: "Master",  # Seam Master Dwarf -> Right Bower (#1) or Left Bower (#2)
}

const CLAN_ROSTER: Array[Dictionary] = [
	{
		"seat": 0,
		"clan": "Lantern Hold",
		"dwarves": ["Bori", "Hilda", "Krag", "Nori"],
		"style": "balanced",
	},
	{
		"seat": 1,
		"clan": "Copper Deep",
		"dwarves": ["Tova", "Dain", "Gimli-K", "Sora"],
		"style": "snatcher",
	},
	{
		"seat": 2,
		"clan": "Basalt Ring",
		"dwarves": ["Orin", "Vexa", "Bram", "Keld"],
		"style": "bold",
	},
	{
		"seat": 3,
		"clan": "Cinder Hall",
		"dwarves": ["Maren", "Thok", "Pebble", "Orik"],
		"style": "cautious",
	},
]

const CAVERN_TRAITS: Array[Dictionary] = [
	{
		"id": "flooded_shale",
		"name": "Flooded Shale",
		"summary": "Water pockets breach fast; Brace cards gain +2 power.",
		"boost_rank": 3,
	},
	{
		"id": "magma_rift",
		"name": "Magma Rift",
		"summary": "Deep heat doubles Smelter value; Blasts crack 3 pillars.",
		"boost_rank": 5,
	},
	{
		"id": "whispering_fungus",
		"name": "Whispering Fungus",
		"summary": "Soft stone lets Pick cards dig twice; Vault Relics glow.",
		"boost_rank": 1,
	},
	{
		"id": "heavy_boulders",
		"name": "Loose Ceiling",
		"summary": "Only 10 Support Pillars hold the roof; Horn knocks pay +10g.",
		"boost_rank": 6,
	},
]

const EMOTE_STAMPS: Array[Dictionary] = [
	{"id": "mug", "glyph": "ALE", "label": "Clink Mugs"},
	{"id": "crack", "glyph": "ROOF!", "label": "Watch Roof"},
	{"id": "sweat", "glyph": "DEEP", "label": "Too Deep"},
	{"id": "gem", "glyph": "VEIN!", "label": "Rich Vein"},
]


static func build_deck() -> Array[Dictionary]:
	## Builds a 52-card deterministic mining deck:
	## - 4 seams x 7 ranks x 1.5 structure: ranks 1..5 have 2 copies (40),
	##   rank 6 Boulder has 1 copy (4), rank 7 Master has 1 copy (4) = 48 seam cards
	## - 2 Magma Drills (Twin Rocket pair — beats anything & doubles Pot!)
	## - 2 Gas Traps (dangerous to hold, nasty to bury in the Sealed Vault!)
	var deck: Array[Dictionary] = []
	var uid: int = 1

	for seam in SEAMS:
		for rank in range(1, 8):
			var copies: int = 2 if rank <= 5 else 1
			for c in range(copies):
				var tier: int = 0
				if rank == 7:
					tier = 4
				elif rank == 6:
					tier = 3
				elif rank >= 4:
					tier = 2
				elif rank >= 2:
					tier = 1
				var slag_cost: int = rank
				if rank == 6:
					slag_cost = 8 # Heavy Boulder: tempting power, dangerous deadwood!
				elif rank == 7:
					slag_cost = 6
				deck.append({
					"uid": uid,
					"kind": "seam",
					"seam": seam,
					"rank": rank,
					"copy": c,
					"name": "%s %s" % [SEAM_LABEL[seam], RANK_NAMES[rank]],
					"short": RANK_NAMES[rank],
					"symbol": SEAM_SYMBOL[seam],
					"tier": tier,
					"slag": slag_cost,
					"relic_value": 15 if rank >= 5 else 5,
					"is_trap": false,
					"is_rocket": false,
					"face": "face_up",
				})
				uid += 1

	# 2 Twin Magma Drills (Dou Dizhu Rocket)
	for r in range(2):
		deck.append({
			"uid": uid,
			"kind": "rocket",
			"seam": "magma",
			"rank": 9,
			"copy": r,
			"name": "Magma Drill",
			"short": "Drill",
			"symbol": "DRL",
			"tier": 5,
			"slag": 7,
			"relic_value": 25,
			"is_trap": false,
			"is_rocket": true,
			"face": "face_up",
		})
		uid += 1

	# 2 Methane Gas Traps (Tractor / Sheng Ji Vault bait!)
	for g in range(2):
		deck.append({
			"uid": uid,
			"kind": "trap",
			"seam": "gas",
			"rank": 0,
			"copy": g,
			"name": "Gas Pocket",
			"short": "Gas",
			"symbol": "GAS",
			"tier": 5,
			"slag": 9,
			"relic_value": -20,
			"is_trap": true,
			"is_rocket": false,
			"face": "face_up",
		})
		uid += 1

	return deck


static func effective_seam(card: Dictionary, active_seam: String) -> String:
	## Euchre Left Bower shifts affiliation into the Active Seam!
	if card.get("kind", "") != "seam":
		return card.get("seam", "")
	if int(card.get("rank", 0)) == 7 and card.get("seam", "") == SISTER_SEAM.get(active_seam, ""):
		return active_seam
	return card.get("seam", "")


static func is_right_bower(card: Dictionary, active_seam: String) -> bool:
	return card.get("kind", "") == "seam" and int(card.get("rank", 0)) == 7 and card.get("seam", "") == active_seam


static func is_left_bower(card: Dictionary, active_seam: String) -> bool:
	return card.get("kind", "") == "seam" and int(card.get("rank", 0)) == 7 and card.get("seam", "") == SISTER_SEAM.get(active_seam, "")


static func card_power(card: Dictionary, active_seam: String, trait_boost_rank: int = -1) -> int:
	## Transparent integer strength formula shown openly in UI tooltips & logs.
	if card.get("is_rocket", false):
		return 24
	if card.get("is_trap", false):
		return 1
	var base: int = int(card.get("rank", 1))
	if is_right_bower(card, active_seam):
		return 20
	if is_left_bower(card, active_seam):
		return 18
	var eff: String = effective_seam(card, active_seam)
	var power: int = base
	if eff == active_seam:
		power += 9 # Active Seam trump bonus
	if base == trait_boost_rank:
		power += 2 # Procedural cavern trait bonus
	return power
