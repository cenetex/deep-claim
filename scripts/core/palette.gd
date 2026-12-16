class_name DeepPalette
extends RefCounted

## Centralized Deep Claim palette.
## Aligned with Crownless2 / CosyWorld dark storybook craft and the ordered tier spectrum:
## gray -> purple -> blue -> green -> orange -> red.

const BG_DEEP := Color("#111019")
const PANEL_DARK := Color("#191a25")
const PANEL_SLATE := Color("#23212e")
const INK_WARM := Color("#e8dfc9")
const INK_MUTED := Color("#b9b6bc")
const GOLD_BRASS := Color("#edbf60")
const HEARTH_AMBER := Color("#e6ad60")
const OAK_BROWN := Color("#71513c")
const TEAL_VEIN := Color("#62b4a8")
const TEAL_DEEP := Color("#3f847d")
const MOSS_GREEN := Color("#617755")
const NIGHT_INDIGO := Color("#243653")
const DREAM_VIOLET := Color("#9566d6")
const DANGER_CRIMSON := Color("#8b373e")
const DANGER_CORAL := Color("#ff8f84")

# Ordered tier spectrum (gray -> purple -> blue -> green -> orange -> red)
const TIER_COLORS: Array[Color] = [
	Color("#8f8d96"), # 0: Gray (Shale / Common)
	Color("#9566d6"), # 1: Purple (Crystal / Uncommon)
	Color("#4e8ec4"), # 2: Blue (Mithril / Rare)
	Color("#62b4a8"), # 3: Green-Teal (Runed / Epic)
	Color("#e6ad60"), # 4: Orange-Amber (Gold / Master)
	Color("#d95b54"), # 5: Red (Magma / Mythic)
]

# Four active seams (paired for Euchre Right/Left Bowers):
# Gold <-> Silver-Mithril (Warm pair), Obsidian <-> Crystal (Deep pair)
const SEAM_COLORS: Dictionary = {
	"gold": Color("#edbf60"),
	"mithril": Color("#73c5d9"),
	"obsidian": Color("#8b7ba8"),
	"crystal": Color("#62b4a8"),
}

# Mountain strata rock washes (warm lantern-lit painted earth tones)
const STRATA_COLORS: Array[Color] = [
	Color("#3c3347"), # Layer 0: Upper Shale
	Color("#313c4e"), # Layer 1: Wet Limestone
	Color("#2c4048"), # Layer 2: Fungal Basalt
	Color("#472e3a"), # Layer 3: Ironstone Rift
	Color("#55282c"), # Layer 4: Magma Vault
]

const CLAN_COLORS: Array[Color] = [
	Color("#edbf60"), # Seat 0: Lantern Brass
	Color("#62b4a8"), # Seat 1: Copper Teal
	Color("#c98ae6"), # Seat 2: Deep Amethyst
	Color("#e67e66"), # Seat 3: Hearth Rust
]


static func tier_color(tier: int) -> Color:
	var idx: int = clampi(tier, 0, TIER_COLORS.size() - 1)
	return TIER_COLORS[idx]


static func seam_color(seam: String) -> Color:
	return SEAM_COLORS.get(seam, INK_MUTED)
