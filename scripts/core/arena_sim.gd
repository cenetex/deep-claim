class_name ArenaSim
extends RefCounted

## Deterministic 60Hz real-time arcade digging battler kernel for Deep Claim.
## Zero UI dependencies. Combines:
## - moth arcade feel (momentum, combos, bumping + recovery boost window, ticking fuses)
## - League of Legends battler rhythm (Q/W/E/R abilities, Recall interrupt, Shutdown bounty, Vault Baron)
## - Pot & Claim tabletop DNA (Guild Pot x1..x8, Foreman Euchre Shutdown, Snatchable loot, Bloody Collapse)

const COLS: int = 16
const ROWS: int = 10
const MAX_SEATS: int = 4
const TICK_DT: float = 1.0 / 60.0
const MATCH_SECONDS: float = 90.0
const VAULT_UNLOCK_TIME: float = 42.0
const MAX_MULTIPLIER: int = 8
const MAX_PILLARS: int = 12
const ANTE_GOLD: int = 20

# Tile kinds
const T_EMPTY := 0
const T_ROCK := 1
const T_HARD := 2
const T_ORE_GOLD := 3
const T_ORE_MITHRIL := 4
const T_ORE_CRYSTAL := 5
const T_WATER := 6
const T_MAGMA := 7
const T_FUNGUS := 8
const T_SHORED := 9
const T_VAULT_LOCKED := 10
const T_VAULT_OPEN := 11
const T_LIFT := 12

# Cooldowns (seconds)
const CD_DASH: float = 2.6
const CD_BRACE: float = 5.0
const CD_BLAST: float = 7.0
const CD_RECALL: float = 3.5

const CLAN_DEFS: Array[Dictionary] = [
	{"seat": 0, "name": "Bori", "clan": "Lantern Hold", "style": "human"},
	{"seat": 1, "name": "Tova", "clan": "Copper Deep", "style": "snatcher"},
	{"seat": 2, "name": "Orin", "clan": "Basalt Ring", "style": "bomber"},
	{"seat": 3, "name": "Maren", "clan": "Cinder Hall", "style": "sniper"},
]

var seed_value: int = 1
var rng: DeepRng
var tick_count: int = 0
var time_left: float = MATCH_SECONDS
var match_over: bool = false
var winner_seat: int = -1

var mountain_name: String = ""
var grid: Array = []          # [y][x] -> {kind, hp, max_hp, flooded, owner}
var dwarves: Array[Dictionary] = []
var bombs: Array[Dictionary] = []      # ticking dynamite kegs
var wards: Array[Dictionary] = []      # oak lantern ward zones
var gems: Array[Dictionary] = []       # snatchable dropped ore gems on floor
var hazards: Array[Dictionary] = []    # telegraphing ceiling boulders (Bloody Collapse)
var callouts: Array[Dictionary] = []   # floating arcade callouts consumed by renderer
var sfx_events: Array[String] = []     # audio cues consumed by DwarfSfx

var pot_gold: int = 80
var pot_multiplier: int = 1
var pillars: int = MAX_PILLARS
var foreman_seat: int = -1
var vault_unlocked: bool = false
var vault_cores_left: int = 3
var collapse_active: bool = false
var collapse_spawn_cd: float = 0.0
var shake_trauma: float = 0.0
var feed_line: String = ""
var feed_timer: float = 0.0
var next_entity_id: int = 1


func start_match(match_seed: int, human_seats: Array = [0]) -> void:
	seed_value = match_seed
	rng = DeepRng.new(match_seed)
	tick_count = 0
	time_left = MATCH_SECONDS
	match_over = false
	winner_seat = -1
	pot_gold = ANTE_GOLD * MAX_SEATS
	pot_multiplier = 1
	pillars = MAX_PILLARS
	foreman_seat = -1
	vault_unlocked = false
	vault_cores_left = 3
	collapse_active = false
	collapse_spawn_cd = 0.0
	shake_trauma = 0.0
	feed_line = ""
	feed_timer = 0.0
	next_entity_id = 1

	bombs.clear()
	wards.clear()
	gems.clear()
	hazards.clear()
	callouts.clear()
	sfx_events.clear()

	_generate_mountain()
	_spawn_dwarves(human_seats)
	_set_feed("%s opened! Guild Pot %dg. Dig deep, bump rivals, claim the Vault!" % [mountain_name, pot_gold])


func _generate_mountain() -> void:
	var first: Array[String] = ["Amber", "Soot", "Copper", "Cinder", "Lantern", "Basalt", "Iron", "Ashen"]
	var second: Array[String] = ["Delve", "Crag", "Shaft", "Hollow", "Pit", "Vault", "Chasm", "Ridge"]
	mountain_name = "%s %s" % [first[rng.next_int(first.size())], second[rng.next_int(second.size())]]

	grid.clear()
	for y in range(ROWS):
		var row: Array = []
		for x in range(COLS):
			var kind: int = T_ROCK
			var hp: float = 1.0
			if y == 0:
				kind = T_LIFT if (x == 7 or x == 8) else T_EMPTY
				hp = 0.0
			elif y == ROWS - 1 and (x == 7 or x == 8):
				kind = T_VAULT_LOCKED
				hp = 6.0
			else:
				var roll: int = rng.next_int(100)
				if y >= 6 and roll < 13:
					kind = T_MAGMA
					hp = 1.6
				elif y >= 2 and y <= 7 and roll < 23:
					kind = T_WATER
					hp = 1.0
				elif roll < 31:
					kind = T_FUNGUS
					hp = 0.8
				elif roll < 44:
					kind = T_ORE_GOLD
					hp = 1.2 + float(y) * 0.1
				elif roll < 54:
					kind = T_ORE_MITHRIL
					hp = 1.5 + float(y) * 0.1
				elif roll < 62 and y >= 3:
					kind = T_ORE_CRYSTAL
					hp = 1.7 + float(y) * 0.1
				elif roll < 76 and y >= 4:
					kind = T_HARD
					hp = 2.4
				else:
					kind = T_ROCK
					hp = 1.0 + float(y) * 0.08
			row.append({
				"kind": kind,
				"hp": hp,
				"max_hp": maxf(0.1, hp),
				"flooded": false,
				"owner": -1,
			})
		grid.append(row)

	# Carve starter drop-in entries at row 1 for all 4 clans
	for sx in [2, 6, 9, 13]:
		grid[1][sx]["kind"] = T_EMPTY
		grid[1][sx]["hp"] = 0.0


func _spawn_dwarves(human_seats: Array) -> void:
	dwarves.clear()
	var start_xs: Array[float] = [2.5, 6.5, 9.5, 13.5]
	for s in range(MAX_SEATS):
		var d_def: Dictionary = CLAN_DEFS[s]
		dwarves.append({
			"seat": s,
			"name": d_def["name"],
			"clan": d_def["clan"],
			"style": d_def["style"],
			"is_human": human_seats.has(s),
			"x": start_xs[s],
			"y": 0.65,
			"vx": 0.0,
			"vy": 0.0,
			"fx": 0.0, # facing dir
			"fy": 1.0,
			"move_x": 0.0,
			"move_y": 0.0,
			"banked": 0,
			"carry": 0,
			"combo": 0,
			"combo_timer": 0.0,
			"cd_dash": 0.0,
			"cd_brace": 0.0,
			"cd_blast": 0.0,
			"cd_recall": 0.0,
			"dash_timer": 0.0,
			"bump_window": 0.0, # moth-style counter-boost window after being bumped!
			"stun_timer": 0.0,
			"recall_timer": 0.0,
			"tipsy_timer": 0.0,
			"soaked_timer": 0.0,
			"dig_swing": 0.0,
			"ai_goal_x": start_xs[s],
			"ai_goal_y": 3.5,
			"ai_rethink": 0.0,
		})


func set_move_input(seat: int, dx: float, dy: float) -> void:
	if seat < 0 or seat >= dwarves.size() or match_over:
		return
	var v := Vector2(dx, dy)
	if v.length() > 1.0:
		v = v.normalized()
	dwarves[seat]["move_x"] = v.x
	dwarves[seat]["move_y"] = v.y
	if v.length() > 0.15:
		dwarves[seat]["fx"] = v.normalized().x
		dwarves[seat]["fy"] = v.normalized().y
		# Moving manually cancels an active Recall channel
		if float(dwarves[seat]["recall_timer"]) > 0.0:
			dwarves[seat]["recall_timer"] = 0.0


func trigger_ability(seat: int, ability: String) -> bool:
	if seat < 0 or seat >= dwarves.size() or match_over:
		return false
	var d: Dictionary = dwarves[seat]
	if float(d["stun_timer"]) > 0.0 and ability != "dash":
		return false

	match ability:
		"dash":
			# Allow immediate counter-dash inside moth-style bump recovery window!
			var counter: bool = float(d["bump_window"]) > 0.0
			if float(d["cd_dash"]) > 0.0 and not counter:
				return false
			d["cd_dash"] = CD_DASH
			d["dash_timer"] = 0.24
			d["stun_timer"] = 0.0
			d["recall_timer"] = 0.0
			var spd: float = 15.5 if counter else 12.8
			d["vx"] = float(d["fx"]) * spd
			d["vy"] = float(d["fy"]) * spd
			if counter:
				d["bump_window"] = 0.0
				_spawn_callout("COUNTER DASH!", Vector2(float(d["x"]), float(d["y"])), "teal")
			sfx_events.append("dash")
			return true

		"brace":
			if float(d["cd_brace"]) > 0.0:
				return false
			d["cd_brace"] = CD_BRACE
			d["recall_timer"] = 0.0
			var gx: int = clampi(int(floor(float(d["x"]))), 0, COLS - 1)
			var gy: int = clampi(int(floor(float(d["y"]))), 1, ROWS - 2)
			grid[gy][gx]["kind"] = T_SHORED
			grid[gy][gx]["hp"] = 0.0
			grid[gy][gx]["flooded"] = false
			grid[gy][gx]["owner"] = seat
			pillars = mini(MAX_PILLARS, pillars + 1)
			wards.append({
				"id": _next_id(),
				"seat": seat,
				"x": float(gx) + 0.5,
				"y": float(gy) + 0.5,
				"radius": 2.4,
				"ttl": 6.5,
			})
			_spawn_callout("PILLAR +1", Vector2(float(gx) + 0.5, float(gy) + 0.3), "teal")
			sfx_events.append("brace")
			return true

		"blast":
			if float(d["cd_blast"]) > 0.0:
				return false
			d["cd_blast"] = CD_BLAST
			d["recall_timer"] = 0.0
			bombs.append({
				"id": _next_id(),
				"seat": seat,
				"x": float(d["x"]),
				"y": float(d["y"]),
				"fuse": 1.15,
				"max_fuse": 1.15,
				"radius": 2.1,
			})
			_spawn_callout("FUSE LIT!", Vector2(float(d["x"]), float(d["y"]) - 0.3), "danger")
			sfx_events.append("fuse")
			return true

		"recall":
			if float(d["cd_recall"]) > 0.0 or float(d["recall_timer"]) > 0.0:
				return false
			if int(d["carry"]) <= 0 and float(d["y"]) < 1.3:
				return false
			d["recall_timer"] = 1.4
			d["move_x"] = 0.0
			d["move_y"] = 0.0
			_spawn_callout("LIFT HORN!", Vector2(float(d["x"]), float(d["y"]) - 0.4), "gold")
			sfx_events.append("horn")
			return true

	return false


func step_tick(dt: float = TICK_DT) -> void:
	if match_over:
		return

	tick_count += 1
	time_left = maxf(0.0, time_left - dt)
	shake_trauma = maxf(0.0, shake_trauma - dt * 1.9)
	if feed_timer > 0.0:
		feed_timer = maxf(0.0, feed_timer - dt)

	# Unlock Layer-5 Sealed Vault at 42s elapsed (48s left) or when pillars <= 4
	if not vault_unlocked and (time_left <= MATCH_SECONDS - VAULT_UNLOCK_TIME or pillars <= 4):
		_unlock_vault()

	# Activate Bloody Collapse in final 14s or at Pillar 0
	if not collapse_active and (pillars <= 0 or time_left <= 14.0):
		collapse_active = true
		_set_feed("BLOODY COLLAPSE! Roof boulders falling - reach the Lift or Recall!")
		_spawn_callout("ROOF COLLAPSE!", Vector2(8.0, 2.0), "danger")
		shake_trauma = minf(1.0, shake_trauma + 0.65)
		sfx_events.append("blast")

	_update_wards(dt)
	_update_bombs(dt)
	_update_hazards(dt)
	_update_dwarves(dt)
	_update_gems(dt)
	_update_foreman()

	if time_left <= 0.0:
		_finish_match()


func _unlock_vault() -> void:
	vault_unlocked = true
	for vx in [7, 8]:
		grid[ROWS - 1][vx]["kind"] = T_VAULT_OPEN
		grid[ROWS - 1][vx]["hp"] = 3.0
		grid[ROWS - 1][vx]["max_hp"] = 3.0
	_set_feed("SEALED VAULT OPENED at the bottom! Crack 3 Relic Cores for massive gold!")
	_spawn_callout("VAULT OPEN!", Vector2(8.0, float(ROWS - 1) - 0.3), "gold")
	shake_trauma = minf(1.0, shake_trauma + 0.5)
	sfx_events.append("vault_open")


func _update_wards(dt: float) -> void:
	for i in range(wards.size() - 1, -1, -1):
		wards[i]["ttl"] = float(wards[i]["ttl"]) - dt
		if float(wards[i]["ttl"]) <= 0.0:
			wards.remove_at(i)


func _update_bombs(dt: float) -> void:
	for i in range(bombs.size() - 1, -1, -1):
		var b: Dictionary = bombs[i]
		b["fuse"] = float(b["fuse"]) - dt
		if float(b["fuse"]) <= 0.0:
			_detonate_bomb(b)
			bombs.remove_at(i)


func _detonate_bomb(b: Dictionary) -> void:
	var bx: float = float(b["x"])
	var by: float = float(b["y"])
	var owner_seat: int = int(b["seat"])
	var rad: float = float(b["radius"])

	shake_trauma = minf(1.0, shake_trauma + 0.72)
	sfx_events.append("blast")
	pillars = maxi(0, pillars - 2)
	if pot_multiplier < MAX_MULTIPLIER:
		pot_multiplier = mini(MAX_MULTIPLIER, pot_multiplier * 2)
		_spawn_callout("POT x%d!" % pot_multiplier, Vector2(bx, by - 0.5), "gold")
		_set_feed("%s blasted the rock! Guild Pot doubled to x%d (%d pillars left)." % [
			dwarves[owner_seat]["name"], pot_multiplier, pillars
		])
		sfx_events.append("pot_double")

	# Carve 3x3 crater & scatter ore as snatchable gems
	var cx: int = int(floor(bx))
	var cy: int = int(floor(by))
	for ty in range(maxi(1, cy - 1), mini(ROWS, cy + 2)):
		for tx in range(maxi(0, cx - 1), mini(COLS, cx + 2)):
			var tile: Dictionary = grid[ty][tx]
			var k: int = int(tile["kind"])
			if k == T_EMPTY or k == T_LIFT or k == T_VAULT_LOCKED:
				continue
			if k == T_VAULT_OPEN:
				_damage_vault(owner_seat, tx, ty, 2.2)
				continue
			var loot: int = _tile_gold_value(k)
			if k == T_WATER:
				_trigger_flood(tx, ty)
			tile["kind"] = T_EMPTY
			tile["hp"] = 0.0
			if loot > 0:
				_spawn_gem(float(tx) + 0.5, float(ty) + 0.5, loot, k)

	# Knock back & pop loot off nearby dwarves
	for d in dwarves:
		var dist_v := Vector2(float(d["x"]) - bx, float(d["y"]) - by)
		var dist: float = dist_v.length()
		if dist < rad and dist > 0.01:
			var push: Vector2 = dist_v.normalized() * 11.0
			d["vx"] = push.x
			d["vy"] = push.y
			if int(d["seat"]) != owner_seat:
				_apply_rival_hit(owner_seat, int(d["seat"]), "BLASTED!")


func _update_hazards(dt: float) -> void:
	if collapse_active:
		collapse_spawn_cd -= dt
		if collapse_spawn_cd <= 0.0:
			collapse_spawn_cd = 0.72
			var hx: float = float(rng.next_range(1, COLS - 2)) + 0.5
			var hy: float = float(rng.next_range(2, ROWS - 1)) + 0.5
			hazards.append({"x": hx, "y": hy, "fuse": 0.95, "max_fuse": 0.95, "radius": 1.15})

	for i in range(hazards.size() - 1, -1, -1):
		var h: Dictionary = hazards[i]
		h["fuse"] = float(h["fuse"]) - dt
		if float(h["fuse"]) <= 0.0:
			var hx: float = float(h["x"])
			var hy: float = float(h["y"])
			shake_trauma = minf(1.0, shake_trauma + 0.25)
			for d in dwarves:
				var dist: float = Vector2(float(d["x"]) - hx, float(d["y"]) - hy).length()
				if dist <= float(h["radius"]):
					d["stun_timer"] = 0.55
					d["recall_timer"] = 0.0
					var drop: int = int(d["carry"]) / 2
					if drop > 0:
						d["carry"] = int(d["carry"]) - drop
						_spawn_gem(float(d["x"]), float(d["y"]), drop, T_ORE_GOLD)
					_spawn_callout("CRUSHED!", Vector2(float(d["x"]), float(d["y"]) - 0.3), "danger")
			hazards.remove_at(i)


func _update_dwarves(dt: float) -> void:
	for s in range(MAX_SEATS):
		var d: Dictionary = dwarves[s]
		d["cd_dash"] = maxf(0.0, float(d["cd_dash"]) - dt)
		d["cd_brace"] = maxf(0.0, float(d["cd_brace"]) - dt)
		d["cd_blast"] = maxf(0.0, float(d["cd_blast"]) - dt)
		d["cd_recall"] = maxf(0.0, float(d["cd_recall"]) - dt)
		d["bump_window"] = maxf(0.0, float(d["bump_window"]) - dt)
		d["stun_timer"] = maxf(0.0, float(d["stun_timer"]) - dt)
		d["tipsy_timer"] = maxf(0.0, float(d["tipsy_timer"]) - dt)
		d["soaked_timer"] = maxf(0.0, float(d["soaked_timer"]) - dt)
		d["dig_swing"] = maxf(0.0, float(d["dig_swing"]) - dt * 5.0)
		if float(d["combo_timer"]) > 0.0:
			d["combo_timer"] = maxf(0.0, float(d["combo_timer"]) - dt)
			if float(d["combo_timer"]) <= 0.0:
				d["combo"] = 0

		# Run AI decision for bot seats
		if not bool(d["is_human"]):
			_step_bot_ai(d, dt)

		# Recall channel completion
		if float(d["recall_timer"]) > 0.0:
			d["recall_timer"] = float(d["recall_timer"]) - dt
			if float(d["recall_timer"]) <= 0.0:
				_complete_recall(d)
			continue

		# Compute movement speed (heavy carry slows slightly; Tipsy & own Ward speed up; rival Ward slows)
		var carry_penalty: float = minf(0.28, float(int(d["carry"])) * 0.0022)
		var speed: float = 4.6 * (1.0 - carry_penalty)
		if float(d["tipsy_timer"]) > 0.0:
			speed *= 1.32
		for w in wards:
			var wdist: float = Vector2(float(d["x"]) - float(w["x"]), float(d["y"]) - float(w["y"])).length()
			if wdist <= float(w["radius"]):
				speed *= 1.24 if int(w["seat"]) == s else 0.65

		if float(d["dash_timer"]) > 0.0:
			d["dash_timer"] = maxf(0.0, float(d["dash_timer"]) - dt)
		elif float(d["stun_timer"]) > 0.0:
			d["vx"] = lerpf(float(d["vx"]), 0.0, minf(1.0, dt * 6.0))
			d["vy"] = lerpf(float(d["vy"]), 0.0, minf(1.0, dt * 6.0))
		else:
			d["vx"] = lerpf(float(d["vx"]), float(d["move_x"]) * speed, minf(1.0, dt * 14.0))
			d["vy"] = lerpf(float(d["vy"]), float(d["move_y"]) * speed, minf(1.0, dt * 14.0))

		var nx: float = clampf(float(d["x"]) + float(d["vx"]) * dt, 0.35, float(COLS) - 0.35)
		var ny: float = clampf(float(d["y"]) + float(d["vy"]) * dt, 0.35, float(ROWS) - 0.35)
		var gx: int = clampi(int(floor(nx)), 0, COLS - 1)
		var gy: int = clampi(int(floor(ny)), 0, ROWS - 1)
		var tile: Dictionary = grid[gy][gx]
		var kind: int = int(tile["kind"])

		if kind == T_EMPTY or kind == T_SHORED or kind == T_LIFT:
			d["x"] = nx
			d["y"] = ny
			if bool(tile["flooded"]):
				d["soaked_timer"] = 6.0
			# Walking into the surface Mine Lift banks carried gold instantly!
			if kind == T_LIFT and int(d["carry"]) > 0:
				_bank_at_lift(d, false)
		elif kind == T_VAULT_LOCKED:
			# Bounce gently off locked vault doors
			d["vx"] = -float(d["vx"]) * 0.2
			d["vy"] = -float(d["vy"]) * 0.2
		else:
			# Dig into solid tile! Dash shatters rock immediately; Tipsy & Combo speed up digging.
			var dig_dps: float = 4.6 + float(int(d["combo"])) * 0.65
			if float(d["tipsy_timer"]) > 0.0:
				dig_dps *= 1.45
			if float(d["dash_timer"]) > 0.0:
				dig_dps = 80.0
			d["dig_swing"] = 1.0
			if kind == T_VAULT_OPEN:
				_damage_vault(s, gx, gy, dig_dps * dt)
			else:
				tile["hp"] = float(tile["hp"]) - dig_dps * dt
				if float(tile["hp"]) <= 0.0:
					_break_tile(d, gx, gy, tile)
					d["x"] = nx
					d["y"] = ny

	# Dwarf-vs-Dwarf Dash Bump collisions!
	for i in range(MAX_SEATS):
		for j in range(i + 1, MAX_SEATS):
			var a: Dictionary = dwarves[i]
			var b: Dictionary = dwarves[j]
			var delta := Vector2(float(b["x"]) - float(a["x"]), float(b["y"]) - float(a["y"]))
			var dist: float = delta.length()
			if dist < 0.72 and dist > 0.001:
				var n: Vector2 = delta / dist
				var a_dash: bool = float(a["dash_timer"]) > 0.0
				var b_dash: bool = float(b["dash_timer"]) > 0.0
				if a_dash and not b_dash:
					b["vx"] = n.x * 11.5
					b["vy"] = n.y * 11.5
					a["dash_timer"] = 0.0
					_apply_rival_hit(i, j, "BUMP!")
				elif b_dash and not a_dash:
					a["vx"] = -n.x * 11.5
					a["vy"] = -n.y * 11.5
					b["dash_timer"] = 0.0
					_apply_rival_hit(j, i, "BUMP!")
				else:
					# Soft elastic separation
					a["x"] = clampf(float(a["x"]) - n.x * 0.04, 0.35, float(COLS) - 0.35)
					b["x"] = clampf(float(b["x"]) + n.x * 0.04, 0.35, float(COLS) - 0.35)


func _break_tile(d: Dictionary, gx: int, gy: int, tile: Dictionary) -> void:
	var seat: int = int(d["seat"])
	var kind: int = int(tile["kind"])
	tile["kind"] = T_EMPTY
	tile["hp"] = 0.0
	tile["owner"] = seat

	if kind == T_WATER:
		_trigger_flood(gx, gy)
		d["soaked_timer"] = 6.5
		_spawn_callout("FLOOD! SOAKED", Vector2(float(gx) + 0.5, float(gy) + 0.3), "teal")
		sfx_events.append("splash")
		return

	if kind == T_MAGMA:
		if float(d["soaked_timer"]) > 0.0:
			d["soaked_timer"] = 0.0
			d["carry"] = int(d["carry"]) + 35
			_spawn_callout("OBSIDIAN +35g!", Vector2(float(gx) + 0.5, float(gy) + 0.3), "gold")
			_set_feed("%s quenched magma into Obsidian Glass (+35g)!" % d["name"])
			sfx_events.append("coin")
		else:
			var drop: int = mini(15, int(d["carry"]))
			d["carry"] = int(d["carry"]) - drop
			d["stun_timer"] = 0.35
			pillars = maxi(0, pillars - 1)
			if drop > 0:
				_spawn_gem(float(gx) + 0.5, float(gy) + 0.5, drop, T_ORE_GOLD)
			_spawn_callout("SINGED!", Vector2(float(gx) + 0.5, float(gy) + 0.3), "danger")
			sfx_events.append("blast")
		return

	if kind == T_FUNGUS:
		d["tipsy_timer"] = 5.5
		d["carry"] = int(d["carry"]) + 10
		_spawn_callout("TIPSY RUSH!", Vector2(float(gx) + 0.5, float(gy) + 0.3), "violet")
		sfx_events.append("meld")
		return

	var base_gold: int = _tile_gold_value(kind)
	if base_gold > 0:
		# moth-style rhythm combo streak!
		d["combo"] = mini(5, int(d["combo"]) + 1)
		d["combo_timer"] = 2.8
		var combo_bonus: int = (int(d["combo"]) - 1) * 4
		var gained: int = base_gold + combo_bonus
		d["carry"] = int(d["carry"]) + gained
		var txt: String = "+%dg x%d!" % [gained, int(d["combo"])] if int(d["combo"]) >= 2 else "+%dg" % gained
		_spawn_callout(txt, Vector2(float(gx) + 0.5, float(gy) + 0.3), "gold")
		sfx_events.append("pick_combo" if int(d["combo"]) >= 2 else "dig_pick")
	else:
		sfx_events.append("dig_pick")


func _damage_vault(seat: int, gx: int, gy: int, dmg: float) -> void:
	if vault_cores_left <= 0:
		return
	var tile: Dictionary = grid[gy][gx]
	tile["hp"] = float(tile["hp"]) - dmg
	if float(tile["hp"]) <= 0.0:
		vault_cores_left -= 1
		var payout: int = 45 * mini(4, pot_multiplier)
		dwarves[seat]["carry"] = int(dwarves[seat]["carry"]) + payout
		shake_trauma = minf(1.0, shake_trauma + 0.55)
		_spawn_callout("RELIC CORE +%dg!" % payout, Vector2(float(gx) + 0.5, float(gy) - 0.3), "gold")
		_set_feed("%s cracked a Vault Relic Core for +%dg! (%d left)" % [
			dwarves[seat]["name"], payout, vault_cores_left
		])
		sfx_events.append("pot_double")
		if vault_cores_left > 0:
			tile["hp"] = 3.2
			tile["max_hp"] = 3.2
		else:
			for vx in [7, 8]:
				grid[ROWS - 1][vx]["kind"] = T_EMPTY
				grid[ROWS - 1][vx]["hp"] = 0.0


func _apply_rival_hit(attacker: int, victim: int, label: String) -> void:
	var a: Dictionary = dwarves[attacker]
	var v: Dictionary = dwarves[victim]
	var was_recalling: bool = float(v["recall_timer"]) > 0.0
	v["recall_timer"] = 0.0
	v["stun_timer"] = 0.35
	v["bump_window"] = 0.65 # moth-style counter-dash window!
	shake_trauma = minf(1.0, shake_trauma + 0.38)
	sfx_events.append("bump")

	# Claim-Jump Undercut on interrupted Recall!
	if was_recalling:
		var steal: int = (int(v["carry"]) / 2) + 20
		v["carry"] = maxi(0, int(v["carry"]) - (int(v["carry"]) / 2))
		a["carry"] = int(a["carry"]) + steal
		_spawn_callout("CLAIM-JUMP +%dg!" % steal, Vector2(float(v["x"]), float(v["y"]) - 0.4), "danger")
		_set_feed("UNDERCUT! %s cancelled %s's Recall and stole %dg!" % [a["name"], v["name"], steal])
		sfx_events.append("snatch")
		return

	# Euchre Shutdown on the Foreman Crown holder!
	if victim == foreman_seat and int(v["carry"]) >= 20:
		var bounty: int = 30 * mini(4, pot_multiplier)
		a["banked"] = int(a["banked"]) + bounty
		var spill: int = int(v["carry"]) / 2
		v["carry"] = int(v["carry"]) - spill
		_spawn_gem(float(v["x"]), float(v["y"]), spill, T_ORE_GOLD)
		_spawn_callout("EUCHRED! +%dg!" % bounty, Vector2(float(v["x"]), float(v["y"]) - 0.4), "gold")
		_set_feed("EUCHRE SHUTDOWN! %s knocked out Foreman %s for +%dg bounty!" % [a["name"], v["name"], bounty])
		sfx_events.append("pot_double")
		return

	# Normal Dash Bump pops 35% of carried gold as snatchable Loot Gems!
	var popped: int = maxi(0, (int(v["carry"]) * 35) / 100)
	if popped > 0:
		v["carry"] = int(v["carry"]) - popped
		var chunks: int = mini(3, maxi(1, popped / 12))
		var per: int = maxi(1, popped / chunks)
		for c in range(chunks):
			var ox: float = (float(rng.next_int(100)) / 100.0 - 0.5) * 1.1
			var oy: float = (float(rng.next_int(100)) / 100.0 - 0.5) * 1.1
			_spawn_gem(clampf(float(v["x"]) + ox, 0.5, float(COLS) - 0.5), clampf(float(v["y"]) + oy, 1.2, float(ROWS) - 0.5), per, T_ORE_GOLD)
	_spawn_callout(label, Vector2(float(v["x"]), float(v["y"]) - 0.35), "danger")


func _complete_recall(d: Dictionary) -> void:
	d["cd_recall"] = CD_RECALL
	d["x"] = 7.5 + (float(int(d["seat"])) - 1.5) * 0.35
	d["y"] = 0.65
	d["vx"] = 0.0
	d["vy"] = 0.0
	_bank_at_lift(d, true)


func _bank_at_lift(d: Dictionary, via_horn: bool) -> void:
	var haul: int = int(d["carry"])
	if haul <= 0:
		return
	d["carry"] = 0
	var pot_bonus: int = 0
	if via_horn and haul >= 25 and pot_gold > 0:
		var slice: int = mini(pot_gold, maxi(15, (pot_gold * 25) / 100))
		pot_gold -= slice
		pot_bonus = slice * mini(4, pot_multiplier)
	var total: int = haul + pot_bonus
	d["banked"] = int(d["banked"]) + total
	var tag: String = "CLAIMED +%dg!" % total if pot_bonus > 0 else "BANKED +%dg" % total
	_spawn_callout(tag, Vector2(float(d["x"]), 0.9), "gold")
	if pot_bonus > 0:
		_set_feed("%s recalled with %dg + %dg Pot Claim!" % [d["name"], haul, pot_bonus])
	sfx_events.append("coin")


func _update_gems(dt: float) -> void:
	for i in range(gems.size() - 1, -1, -1):
		var g: Dictionary = gems[i]
		g["ttl"] = float(g["ttl"]) - dt
		g["age"] = float(g["age"]) + dt
		if float(g["ttl"]) <= 0.0:
			gems.remove_at(i)
			continue
		if float(g["age"]) < 0.18:
			continue
		for d in dwarves:
			var dist: float = Vector2(float(d["x"]) - float(g["x"]), float(d["y"]) - float(g["y"])).length()
			if dist < 0.78:
				var val: int = int(g["value"])
				d["carry"] = int(d["carry"]) + val
				_spawn_callout("SNATCH +%dg!" % val, Vector2(float(g["x"]), float(g["y"]) - 0.3), "teal")
				sfx_events.append("snatch")
				gems.remove_at(i)
				break


func _update_foreman() -> void:
	var best_seat: int = -1
	var best_score: int = 24 # Minimum threshold before someone wears the Foreman Bounty Crown
	for d in dwarves:
		var score: int = int(d["banked"]) + int(d["carry"])
		if score > best_score:
			best_score = score
			best_seat = int(d["seat"])
	foreman_seat = best_seat


func _trigger_flood(gx: int, gy: int) -> void:
	for fx in range(maxi(0, gx - 2), mini(COLS, gx + 3)):
		if int(grid[gy][fx]["kind"]) == T_EMPTY:
			grid[gy][fx]["flooded"] = true


func _step_bot_ai(d: Dictionary, dt: float) -> void:
	var seat: int = int(d["seat"])
	var style: String = String(d["style"])
	d["ai_rethink"] = float(d["ai_rethink"]) - dt

	# 1. Counter-dash immediately if bumped!
	if float(d["bump_window"]) > 0.0:
		trigger_ability(seat, "dash")
		return

	# 2. Interrupt a nearby recalling rival!
	for other in dwarves:
		if int(other["seat"]) == seat:
			continue
		if float(other["recall_timer"]) > 0.0:
			var to_r := Vector2(float(other["x"]) - float(d["x"]), float(other["y"]) - float(d["y"]))
			if to_r.length() < 4.2:
				set_move_input(seat, to_r.x, to_r.y)
				if to_r.length() < 3.0 and float(d["cd_dash"]) <= 0.0:
					trigger_ability(seat, "dash")
				return

	# 3. Recall when carrying a big sack (or during collapse!)
	var recall_thresh: int = 45 if style == "sniper" else (65 if style == "snatcher" else 75)
	if collapse_active:
		recall_thresh = 20
	if int(d["carry"]) >= recall_thresh and float(d["cd_recall"]) <= 0.0 and float(d["y"]) > 2.0:
		trigger_ability(seat, "recall")
		return

	# 4. Drop a Dynamite Blast when near rivals or the open Vault (Orin loves bombing!)
	if float(d["cd_blast"]) <= 0.0 and (style == "bomber" or vault_unlocked):
		var near_rival: bool = false
		for other in dwarves:
			if int(other["seat"]) != seat and Vector2(float(other["x"]) - float(d["x"]), float(other["y"]) - float(d["y"])).length() < 2.2:
				near_rival = true
		if near_rival or (vault_unlocked and float(d["y"]) > 7.2):
			trigger_ability(seat, "blast")

	# 5. Shore pillar if collapse approaches
	if pillars <= 4 and float(d["cd_brace"]) <= 0.0 and float(d["y"]) > 2.0:
		trigger_ability(seat, "brace")

	# 6. Pick a concrete map target every 0.45s
	if float(d["ai_rethink"]) <= 0.0:
		d["ai_rethink"] = 0.45 + float(seat) * 0.07
		var best_x: float = 8.0
		var best_y: float = 5.0
		var best_score: float = -999.0

		# Priority A: Snatch dropped Loot Gems!
		for g in gems:
			var dist: float = Vector2(float(g["x"]) - float(d["x"]), float(g["y"]) - float(d["y"])).length()
			var sc: float = float(int(g["value"])) * 2.5 - dist * 5.0
			if sc > best_score:
				best_score = sc
				best_x = float(g["x"])
				best_y = float(g["y"])

		# Priority B: Open Layer-5 Vault!
		if vault_unlocked and vault_cores_left > 0:
			var vdist: float = Vector2(8.0 - float(d["x"]), 9.2 - float(d["y"])).length()
			var vsc: float = 110.0 - vdist * 5.0
			if vsc > best_score:
				best_score = vsc
				best_x = 8.0
				best_y = 9.3

		# Priority C: Hunt Foreman or rich ore vein
		if foreman_seat >= 0 and foreman_seat != seat and style == "snatcher":
			var f: Dictionary = dwarves[foreman_seat]
			var fdist: float = Vector2(float(f["x"]) - float(d["x"]), float(f["y"]) - float(d["y"])).length()
			var fsc: float = 72.0 - fdist * 6.0
			if fsc > best_score:
				best_score = fsc
				best_x = float(f["x"])
				best_y = float(f["y"])

		# Sample nearby ore tiles
		for _k in range(10):
			var tx: int = rng.next_int(COLS)
			var ty: int = rng.next_range(1, ROWS - 2)
			var k: int = int(grid[ty][tx]["kind"])
			var val: int = _tile_gold_value(k)
			if k == T_FUNGUS:
				val = 16
			elif k == T_MAGMA and float(d["soaked_timer"]) > 0.0:
				val = 35
			if val > 0:
				var dist: float = Vector2(float(tx) + 0.5 - float(d["x"]), float(ty) + 0.5 - float(d["y"])).length()
				var sc: float = float(val) * 2.2 - dist * 4.5
				if sc > best_score:
					best_score = sc
					best_x = float(tx) + 0.5
					best_y = float(ty) + 0.5

		d["ai_goal_x"] = best_x
		d["ai_goal_y"] = best_y

	var to_goal := Vector2(float(d["ai_goal_x"]) - float(d["x"]), float(d["ai_goal_y"]) - float(d["y"]))
	set_move_input(seat, to_goal.x, to_goal.y)
	if to_goal.length() > 2.2 and float(d["cd_dash"]) <= 0.0 and rng.next_int(60) == 0:
		trigger_ability(seat, "dash")


func _finish_match() -> void:
	match_over = true
	# Anyone on the surface banks their sack; underground sacks score half (Bloody Collapse penalty!)
	for d in dwarves:
		var carry: int = int(d["carry"])
		if float(d["y"]) <= 1.5:
			d["banked"] = int(d["banked"]) + carry
		else:
			d["banked"] = int(d["banked"]) + (carry / 2)
		d["carry"] = 0

	# Award remaining Guild Pot * multiplier to the leading dwarf clan
	var best_s: int = 0
	for s in range(1, MAX_SEATS):
		if int(dwarves[s]["banked"]) > int(dwarves[best_s]["banked"]):
			best_s = s
	if pot_gold > 0:
		var pot_award: int = pot_gold * pot_multiplier
		dwarves[best_s]["banked"] = int(dwarves[best_s]["banked"]) + pot_award
		pot_gold = 0
	winner_seat = best_s
	_set_feed("CROWN CLAIMED BY %s (%s) with %dg!" % [
		dwarves[best_s]["name"], dwarves[best_s]["clan"], int(dwarves[best_s]["banked"])
	])
	sfx_events.append("pot_double")


func _tile_gold_value(kind: int) -> int:
	match kind:
		T_ORE_GOLD:
			return 18
		T_ORE_MITHRIL:
			return 24
		T_ORE_CRYSTAL:
			return 30
		_:
			return 0


func _spawn_gem(x: float, y: float, value: int, kind: int) -> void:
	if gems.size() >= 28:
		gems.pop_front()
	gems.append({"id": _next_id(), "x": x, "y": y, "value": value, "kind": kind, "ttl": 14.0, "age": 0.0})


func _spawn_callout(text: String, pos: Vector2, tone: String) -> void:
	if callouts.size() >= 10:
		callouts.pop_front()
	callouts.append({"text": text, "pos": pos, "tone": tone})


func pop_callouts() -> Array[Dictionary]:
	var out: Array[Dictionary] = callouts.duplicate(true)
	callouts.clear()
	return out


func pop_sfx_events() -> Array[String]:
	var out: Array[String] = sfx_events.duplicate()
	sfx_events.clear()
	return out


func _set_feed(line: String) -> void:
	feed_line = line
	feed_timer = 5.0


func _next_id() -> int:
	var v: int = next_entity_id
	next_entity_id += 1
	return v


func state_hash() -> int:
	var parts: PackedStringArray = [
		str(tick_count), str(pot_gold), str(pot_multiplier), str(pillars),
		str(foreman_seat), str(vault_cores_left), "1" if match_over else "0",
	]
	for d in dwarves:
		parts.append("%d:%d:%d:%d" % [
			int(round(float(d["x"]) * 10.0)),
			int(round(float(d["y"]) * 10.0)),
			int(d["banked"]),
			int(d["carry"]),
		])
	return DeepRng.hash_string("|".join(parts))
