class_name MountainGen
extends RefCounted

## Procedural 5-layer Dwarf Fortress-lite cutaway mountain generator.
## Grid is 8 columns x 5 strata layers + Layer 4 center Sealed Vault.
## Clarity = certainty: prospected tiles render crisp; unprospected rock stays dim with '?'.

const COLS: int = 8
const LAYERS: int = 5

const TILE_ROCK := "rock"
const TILE_ORE := "ore"
const TILE_WATER := "water"
const TILE_MAGMA := "magma"
const TILE_FUNGUS := "fungus"
const TILE_VAULT := "vault"
const TILE_DUG := "dug"
const TILE_SHORED := "shored"


static func generate(rng: DeepRng, expedition_index: int) -> Dictionary:
	var trait_def: Dictionary = CardDefs.CAVERN_TRAITS[rng.next_int(CardDefs.CAVERN_TRAITS.size())]
	var max_pillars: int = 10 if trait_def["id"] == "heavy_boulders" else 12
	var grid: Array = []

	for y in range(LAYERS):
		var row: Array = []
		for x in range(COLS):
			var tile: Dictionary = _make_tile(rng, x, y, trait_def["id"])
			# Layer 0 (surface crust) starts surveyed so the mountain is readable right away
			tile["surveyed"] = (y == 0)
			row.append(tile)
		grid.append(row)

	# Place the Sealed Vault at bottom center (Layer 4, cols 3 and 4)
	for vx in [3, 4]:
		grid[LAYERS - 1][vx] = {
			"x": vx,
			"y": LAYERS - 1,
			"kind": TILE_VAULT,
			"seam": "gold",
			"hardness": 3,
			"owner_seat": -1,
			"surveyed": true,
			"flooded": false,
			"cracked": false,
			"value": 25,
		}

	# Give each clan a starting entry shaft on Layer 0
	var entry_cols: Array[int] = [1, 3, 4, 6]
	var dwarf_positions: Array[Dictionary] = []
	for seat in range(4):
		var ex: int = entry_cols[seat]
		grid[0][ex]["kind"] = TILE_DUG
		grid[0][ex]["owner_seat"] = seat
		grid[0][ex]["surveyed"] = true
		_survey_neighbors(grid, ex, 0)
		dwarf_positions.append({
			"seat": seat,
			"name": CardDefs.CLAN_ROSTER[seat]["dwarves"][expedition_index % 4],
			"x": ex,
			"y": 0,
			"mood": "keen",
		})

	return {
		"expedition": expedition_index,
		"trait": trait_def,
		"pillars": max_pillars,
		"max_pillars": max_pillars,
		"grid": grid,
		"dwarves": dwarf_positions,
		"vault_open": false,
		"flood_level": 0,
		"mountain_name": _generate_mountain_name(rng),
	}


static func _make_tile(rng: DeepRng, x: int, y: int, trait_id: String) -> Dictionary:
	var roll: int = rng.next_int(100)
	var kind: String = TILE_ROCK
	var seam: String = CardDefs.SEAMS[rng.next_int(CardDefs.SEAMS.size())]
	var value: int = 5 + y * 3

	var water_chance: int = 24 if trait_id == "flooded_shale" else 12
	var magma_chance: int = 24 if (trait_id == "magma_rift" and y >= 2) else (14 if y >= 3 else 0)
	var fungus_chance: int = 22 if trait_id == "whispering_fungus" else 10

	if y >= 1 and roll < water_chance:
		kind = TILE_WATER
		value = 0
	elif y >= 2 and roll < water_chance + magma_chance:
		kind = TILE_MAGMA
		value = 12
	elif roll < water_chance + magma_chance + fungus_chance:
		kind = TILE_FUNGUS
		value = 8
	elif roll < water_chance + magma_chance + fungus_chance + 32:
		kind = TILE_ORE
		value = 10 + y * 5
	else:
		kind = TILE_ROCK
		value = 4 + y * 2

	return {
		"x": x,
		"y": y,
		"kind": kind,
		"seam": seam,
		"hardness": 1 + (y / 2),
		"owner_seat": -1,
		"surveyed": false,
		"flooded": false,
		"cracked": false,
		"value": value,
	}


static func survey_tile(mountain: Dictionary, x: int, y: int) -> void:
	var grid: Array = mountain["grid"]
	if y >= 0 and y < LAYERS and x >= 0 and x < COLS:
		grid[y][x]["surveyed"] = true
		_survey_neighbors(grid, x, y)


static func _survey_neighbors(grid: Array, x: int, y: int) -> void:
	for delta in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx: int = x + delta.x
		var ny: int = y + delta.y
		if ny >= 0 and ny < LAYERS and nx >= 0 and nx < COLS:
			grid[ny][nx]["surveyed"] = true


static func dig_step(mountain: Dictionary, seat: int, card: Dictionary, is_blast: bool) -> Dictionary:
	## Advances the clan's lead dwarf one real step deeper or sideways in the cutaway mountain.
	## Returns a factual event dictionary for the Chronicle and scoring hooks.
	var grid: Array = mountain["grid"]
	var dwarf: Dictionary = mountain["dwarves"][seat]
	var cur_x: int = int(dwarf["x"])
	var cur_y: int = int(dwarf["y"])
	var prev_mood: String = String(dwarf.get("mood", "keen"))
	var card_rank: int = int(card.get("rank", 1))
	var card_seam: String = String(card.get("seam", "gold"))

	# Pick target neighbor: prefer deeper toward the Sealed Vault (cols 3..4, Layer 4),
	# matching ore seam nearby, or magma when soaked so dwarves quench it into Obsidian Glass!
	var best_x: int = cur_x
	var best_y: int = mini(cur_y + 1, LAYERS - 1)
	var best_score: int = -999

	var candidates: Array[Vector2i] = []
	for delta in [Vector2i(0, 1), Vector2i(-1, 1), Vector2i(1, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var nx: int = cur_x + delta.x
		var ny: int = cur_y + delta.y
		if nx >= 0 and nx < COLS and ny >= 0 and ny < LAYERS:
			candidates.append(Vector2i(nx, ny))

	for pos in candidates:
		var t: Dictionary = grid[pos.y][pos.x]
		var score: int = pos.y * 8
		if t["kind"] == TILE_ORE and t["seam"] == card_seam:
			score += 14
		elif t["kind"] == TILE_ORE:
			score += 8
		elif t["kind"] == TILE_FUNGUS:
			score += 5
		elif t["kind"] == TILE_VAULT:
			score += 20 if cur_y >= 3 else -20
		elif t["kind"] == TILE_WATER:
			score -= 6
		elif t["kind"] == TILE_MAGMA:
			score += 18 if (prev_mood == "soaked" and card_rank != 3 and not is_blast) else -9
		elif t["kind"] == TILE_DUG:
			score -= 3
		# Gentle pull toward center vault columns 3..4
		score -= abs(pos.x - 3)
		if score > best_score:
			best_score = score
			best_x = pos.x
			best_y = pos.y

	var target: Dictionary = grid[best_y][best_x]
	var old_kind: String = String(target["kind"])
	var event: Dictionary = {
		"dwarf": dwarf["name"],
		"x": best_x,
		"y": best_y,
		"old_kind": old_kind,
		"bonus_gold": 0,
		"pillar_delta": 0,
		"flooded_row": -1,
		"mood": "keen",
		"prev_mood": prev_mood,
		"quenched_magma": false,
	}

	# Brace cards shore up a pillar instead of weakening the roof!
	if card_rank == 3 and not is_blast:
		target["kind"] = TILE_SHORED
		target["owner_seat"] = seat
		mountain["pillars"] = mini(int(mountain["pillars"]) + 1, int(mountain["max_pillars"]))
		event["pillar_delta"] = 1
		event["mood"] = "steady"
	else:
		if old_kind != TILE_VAULT:
			target["kind"] = TILE_DUG
			target["owner_seat"] = seat
		if old_kind == TILE_ORE:
			event["bonus_gold"] = int(target["value"])
			event["mood"] = "gleeful"
		elif old_kind == TILE_FUNGUS:
			event["bonus_gold"] = 6
			event["mood"] = "tipsy"
		elif old_kind == TILE_WATER:
			# Breaching water floods adjacent dug tiles on the same layer
			for fx in range(COLS):
				if grid[best_y][fx]["kind"] == TILE_DUG:
					grid[best_y][fx]["flooded"] = true
			mountain["flood_level"] = int(mountain["flood_level"]) + 1
			event["flooded_row"] = best_y
			event["pillar_delta"] = -1
			mountain["pillars"] = maxi(0, int(mountain["pillars"]) - 1)
			event["mood"] = "soaked"
		elif old_kind == TILE_MAGMA:
			if prev_mood == "soaked" and not is_blast:
				# Fail-forward ecology: a soaked dwarf quenches magma into Obsidian Glass!
				target["quenched"] = true
				event["bonus_gold"] = 15
				event["pillar_delta"] = 0
				event["quenched_magma"] = true
				event["mood"] = "gleeful"
			else:
				event["bonus_gold"] = 12
				event["pillar_delta"] = -1
				mountain["pillars"] = maxi(0, int(mountain["pillars"]) - 1)
				event["mood"] = "singed"

	if is_blast:
		var crack: int = 3 if mountain["trait"]["id"] == "magma_rift" else 2
		mountain["pillars"] = maxi(0, int(mountain["pillars"]) - crack)
		event["pillar_delta"] -= crack
		target["cracked"] = true
		event["mood"] = "wild"

	dwarf["x"] = best_x
	dwarf["y"] = best_y
	dwarf["mood"] = event["mood"]
	survey_tile(mountain, best_x, best_y)
	return event


static func has_adjacent_magma(mountain: Dictionary, seat: int) -> bool:
	var grid: Array = mountain.get("grid", [])
	var dwarves: Array = mountain.get("dwarves", [])
	if grid.is_empty() or seat < 0 or seat >= dwarves.size():
		return false
	var dwarf: Dictionary = dwarves[seat]
	var cur_x: int = int(dwarf["x"])
	var cur_y: int = int(dwarf["y"])
	for delta in [Vector2i(0, 1), Vector2i(-1, 1), Vector2i(1, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var nx: int = cur_x + delta.x
		var ny: int = cur_y + delta.y
		if nx >= 0 and nx < COLS and ny >= 0 and ny < LAYERS:
			var t: Dictionary = grid[ny][nx]
			if bool(t.get("surveyed", false)) and String(t.get("kind", "")) == TILE_MAGMA:
				return true
	return false


static func _generate_mountain_name(rng: DeepRng) -> String:
	var first: Array[String] = ["Copper", "Ashen", "Soot", "Amber", "Iron", "Cinder", "Moss", "Lantern"]
	var second: Array[String] = ["Crag", "Delve", "Hollow", "Spire", "Shaft", "Ridge", "Pit", "Vault"]
	return "%s %s" % [first[rng.next_int(first.size())], second[rng.next_int(second.size())]]
