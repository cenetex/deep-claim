class_name ArenaSim
extends RefCounted

## Minimal, instant-play 60Hz 1-4P Arcade Digging Battler kernel.
## Controls: Move/Dig (drag or WASD) + DASH (Space) + BOOM x2 (E).
## Physical world rules (zero tutorial needed):
## - Dig glowing ore -> your gold sack grows.
## - Run up into the glowing LIFT at top -> bank gold + claim Pot slice.
## - DASH into rivals -> smash loose coins to snatch! Smash the Crowned leader for a Bounty!
## - BOOM x2 -> blow a 3x3 crater & double the shared Pot (up to 8x).
## - Bottom VAULT opens at 30s -> brawl for 3 giant Relic bursts before the 60s buzzer!

const COLS: int = 12
const ROWS: int = 8
const MAX_SEATS: int = 4
const TICK_DT: float = 1.0 / 60.0
const MATCH_SECONDS: float = 60.0
const VAULT_UNLOCK_AT: float = 30.0
const MAX_MULTIPLIER: int = 8
const ANTE_GOLD: int = 20

const T_EMPTY := 0
const T_ROCK := 1
const T_HARD := 2
const T_ORE_GOLD := 3
const T_ORE_GEM := 4
const T_VAULT_LOCKED := 5
const T_VAULT_OPEN := 6
const T_LIFT := 7

const CD_DASH: float = 1.8
const CD_BLAST: float = 5.5

const CLAN_DEFS: Array[Dictionary] = [
	{"seat": 0, "name": "YOU", "style": "human"},
	{"seat": 1, "name": "TOVA", "style": "snatcher"},
	{"seat": 2, "name": "ORIN", "style": "bomber"},
	{"seat": 3, "name": "MAREN", "style": "miner"},
]

var seed_value: int = 1
var rng: DeepRng
var tick_count: int = 0
var time_left: float = MATCH_SECONDS
var match_over: bool = false
var winner_seat: int = -1
var player_has_moved: bool = false

var grid: Array = []          # [y][x] -> {kind, hp, max_hp}
var dwarves: Array[Dictionary] = []
var bombs: Array[Dictionary] = []
var gems: Array[Dictionary] = []
var hazards: Array[Dictionary] = []
var callouts: Array[Dictionary] = []
var sfx_events: Array[String] = []

var pot_gold: int = 80
var pot_multiplier: int = 1
var crown_seat: int = -1
var vault_unlocked: bool = false
var vault_cores_left: int = 3
var collapse_active: bool = false
var collapse_cd: float = 0.0
var shake_trauma: float = 0.0
var next_entity_id: int = 1


func start_match(match_seed: int, human_seats: Array = [0]) -> void:
	seed_value = match_seed
	rng = DeepRng.new(match_seed)
	tick_count = 0
	time_left = MATCH_SECONDS
	match_over = false
	winner_seat = -1
	player_has_moved = false
	pot_gold = ANTE_GOLD * MAX_SEATS
	pot_multiplier = 1
	crown_seat = -1
	vault_unlocked = false
	vault_cores_left = 3
	collapse_active = false
	collapse_cd = 0.0
	shake_trauma = 0.0
	next_entity_id = 1

	bombs.clear()
	gems.clear()
	hazards.clear()
	callouts.clear()
	sfx_events.clear()

	_generate_mountain()
	_spawn_dwarves(human_seats)


func _generate_mountain() -> void:
	grid.clear()
	for y in range(ROWS):
		var row: Array = []
		for x in range(COLS):
			var kind: int = T_ROCK
			var hp: float = 0.9
			if y == 0:
				kind = T_LIFT if (x == 5 or x == 6) else T_EMPTY
				hp = 0.0
			elif y == ROWS - 1 and (x == 5 or x == 6):
				kind = T_VAULT_LOCKED
				hp = 5.0
			else:
				var roll: int = rng.next_int(100)
				if roll < 26:
					kind = T_ORE_GOLD
					hp = 0.95 + float(y) * 0.08
				elif roll < 42 and y >= 2:
					kind = T_ORE_GEM
					hp = 1.2 + float(y) * 0.08
				elif roll < 54 and y >= 4:
					kind = T_HARD
					hp = 1.9
				else:
					kind = T_ROCK
					hp = 0.75 + float(y) * 0.06
			row.append({"kind": kind, "hp": hp, "max_hp": maxf(0.1, hp)})
		grid.append(row)

	# Guarantee a shiny gold vein right below Player 0's start so Frame 1 feels awesome!
	grid[1][2] = {"kind": T_ORE_GOLD, "hp": 0.65, "max_hp": 0.65}
	grid[2][2] = {"kind": T_ORE_GOLD, "hp": 0.85, "max_hp": 0.85}


func _spawn_dwarves(human_seats: Array) -> void:
	dwarves.clear()
	var start_xs: Array[float] = [2.5, 4.5, 7.5, 9.5]
	for s in range(MAX_SEATS):
		var d_def: Dictionary = CLAN_DEFS[s]
		dwarves.append({
			"seat": s,
			"name": d_def["name"],
			"style": d_def["style"],
			"is_human": human_seats.has(s),
			"x": start_xs[s],
			"y": 0.62,
			"vx": 0.0,
			"vy": 0.0,
			"fx": 0.0,
			"fy": 1.0,
			"move_x": 0.0,
			"move_y": 0.0,
			"banked": 0,
			"carry": 0,
			"combo": 0,
			"combo_timer": 0.0,
			"cd_dash": 0.0,
			"cd_blast": 0.0,
			"dash_timer": 0.0,
			"bump_window": 0.0,
			"stun_timer": 0.0,
			"dig_swing": 0.0,
			"ai_goal_x": start_xs[s],
			"ai_goal_y": 3.0,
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
		if seat == 0:
			player_has_moved = true
		dwarves[seat]["fx"] = v.normalized().x
		dwarves[seat]["fy"] = v.normalized().y


func trigger_ability(seat: int, ability: String) -> bool:
	if seat < 0 or seat >= dwarves.size() or match_over:
		return false
	var d: Dictionary = dwarves[seat]
	if seat == 0:
		player_has_moved = true

	if ability == "dash":
		var counter: bool = float(d["bump_window"]) > 0.0
		if float(d["cd_dash"]) > 0.0 and not counter:
			return false
		d["cd_dash"] = CD_DASH
		d["dash_timer"] = 0.24
		d["stun_timer"] = 0.0
		var spd: float = 14.5 if counter else 11.8
		d["vx"] = float(d["fx"]) * spd
		d["vy"] = float(d["fy"]) * spd
		if counter:
			d["bump_window"] = 0.0
			_spawn_callout("COUNTER!", Vector2(float(d["x"]), float(d["y"]) - 0.3), "teal")
		sfx_events.append("dash")
		return true

	if ability == "blast":
		if float(d["cd_blast"]) > 0.0 or float(d["stun_timer"]) > 0.0:
			return false
		d["cd_blast"] = CD_BLAST
		bombs.append({
			"id": _next_id(),
			"seat": seat,
			"x": float(d["x"]),
			"y": float(d["y"]),
			"fuse": 1.0,
			"max_fuse": 1.0,
			"radius": 2.0,
		})
		sfx_events.append("fuse")
		return true

	return false


func vault_progress() -> float:
	if vault_unlocked:
		return 1.0
	var elapsed: float = MATCH_SECONDS - time_left
	return clampf(elapsed / VAULT_UNLOCK_AT, 0.0, 1.0)


func step_tick(dt: float = TICK_DT) -> void:
	if match_over:
		return

	tick_count += 1
	time_left = maxf(0.0, time_left - dt)
	shake_trauma = maxf(0.0, shake_trauma - dt * 2.2)

	if not vault_unlocked and time_left <= MATCH_SECONDS - VAULT_UNLOCK_AT:
		vault_unlocked = true
		for vx in [5, 6]:
			grid[ROWS - 1][vx]["kind"] = T_VAULT_OPEN
			grid[ROWS - 1][vx]["hp"] = 2.6
			grid[ROWS - 1][vx]["max_hp"] = 2.6
		_spawn_callout("VAULT OPEN!", Vector2(6.0, float(ROWS - 1) - 0.3), "gold")
		shake_trauma = minf(1.0, shake_trauma + 0.5)
		sfx_events.append("vault_open")

	if not collapse_active and time_left <= 10.0:
		collapse_active = true
		_spawn_callout("ESCAPE!", Vector2(6.0, 2.2), "danger")
		shake_trauma = minf(1.0, shake_trauma + 0.55)
		sfx_events.append("blast")

	_update_bombs(dt)
	_update_hazards(dt)
	_update_dwarves(dt)
	_update_gems(dt)
	_update_crown()

	if time_left <= 0.0:
		_finish_match()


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
	if pot_multiplier < MAX_MULTIPLIER:
		pot_multiplier = mini(MAX_MULTIPLIER, pot_multiplier * 2)
		_spawn_callout("POT x%d!" % pot_multiplier, Vector2(bx, by - 0.4), "gold")
		sfx_events.append("pot_double")
	else:
		_spawn_callout("BOOM!", Vector2(bx, by - 0.4), "danger")

	var cx: int = int(floor(bx))
	var cy: int = int(floor(by))
	for ty in range(maxi(1, cy - 1), mini(ROWS, cy + 2)):
		for tx in range(maxi(0, cx - 1), mini(COLS, cx + 2)):
			var tile: Dictionary = grid[ty][tx]
			var k: int = int(tile["kind"])
			if k == T_EMPTY or k == T_LIFT or k == T_VAULT_LOCKED:
				continue
			if k == T_VAULT_OPEN:
				_damage_vault(owner_seat, tx, ty, 2.0)
				continue
			var loot: int = _tile_gold_value(k)
			tile["kind"] = T_EMPTY
			tile["hp"] = 0.0
			if loot > 0:
				_spawn_gem(float(tx) + 0.5, float(ty) + 0.5, loot)

	for d in dwarves:
		var dist_v := Vector2(float(d["x"]) - bx, float(d["y"]) - by)
		var dist: float = dist_v.length()
		if dist < rad and dist > 0.01:
			var push: Vector2 = dist_v.normalized() * 10.5
			d["vx"] = push.x
			d["vy"] = push.y
			if int(d["seat"]) != owner_seat:
				_apply_rival_hit(owner_seat, int(d["seat"]))


func _update_hazards(dt: float) -> void:
	if collapse_active:
		collapse_cd -= dt
		if collapse_cd <= 0.0:
			collapse_cd = 0.65
			var hx: float = float(rng.next_range(1, COLS - 2)) + 0.5
			var hy: float = float(rng.next_range(2, ROWS - 1)) + 0.5
			hazards.append({"x": hx, "y": hy, "fuse": 0.9, "max_fuse": 0.9, "radius": 1.05})

	for i in range(hazards.size() - 1, -1, -1):
		var h: Dictionary = hazards[i]
		h["fuse"] = float(h["fuse"]) - dt
		if float(h["fuse"]) <= 0.0:
			var hx: float = float(h["x"])
			var hy: float = float(h["y"])
			shake_trauma = minf(1.0, shake_trauma + 0.22)
			for d in dwarves:
				if Vector2(float(d["x"]) - hx, float(d["y"]) - hy).length() <= float(h["radius"]):
					d["stun_timer"] = 0.45
					var drop: int = int(d["carry"]) / 2
					if drop > 0:
						d["carry"] = int(d["carry"]) - drop
						_spawn_gem(float(d["x"]), float(d["y"]), drop)
					_spawn_callout("BONK!", Vector2(float(d["x"]), float(d["y"]) - 0.3), "danger")
			hazards.remove_at(i)


func _update_dwarves(dt: float) -> void:
	for s in range(MAX_SEATS):
		var d: Dictionary = dwarves[s]
		d["cd_dash"] = maxf(0.0, float(d["cd_dash"]) - dt)
		d["cd_blast"] = maxf(0.0, float(d["cd_blast"]) - dt)
		d["bump_window"] = maxf(0.0, float(d["bump_window"]) - dt)
		d["stun_timer"] = maxf(0.0, float(d["stun_timer"]) - dt)
		d["dig_swing"] = maxf(0.0, float(d["dig_swing"]) - dt * 5.0)
		if float(d["combo_timer"]) > 0.0:
			d["combo_timer"] = maxf(0.0, float(d["combo_timer"]) - dt)
			if float(d["combo_timer"]) <= 0.0:
				d["combo"] = 0

		if not bool(d["is_human"]):
			_step_bot_ai(d, dt)

		var carry_penalty: float = minf(0.24, float(int(d["carry"])) * 0.002)
		var speed: float = 4.4 * (1.0 - carry_penalty)

		if float(d["dash_timer"]) > 0.0:
			d["dash_timer"] = maxf(0.0, float(d["dash_timer"]) - dt)
		elif float(d["stun_timer"]) > 0.0:
			d["vx"] = lerpf(float(d["vx"]), 0.0, minf(1.0, dt * 6.0))
			d["vy"] = lerpf(float(d["vy"]), 0.0, minf(1.0, dt * 6.0))
		else:
			d["vx"] = lerpf(float(d["vx"]), float(d["move_x"]) * speed, minf(1.0, dt * 15.0))
			d["vy"] = lerpf(float(d["vy"]), float(d["move_y"]) * speed, minf(1.0, dt * 15.0))

		var nx: float = clampf(float(d["x"]) + float(d["vx"]) * dt, 0.35, float(COLS) - 0.35)
		var ny: float = clampf(float(d["y"]) + float(d["vy"]) * dt, 0.35, float(ROWS) - 0.35)
		var gx: int = clampi(int(floor(nx)), 0, COLS - 1)
		var gy: int = clampi(int(floor(ny)), 0, ROWS - 1)
		var tile: Dictionary = grid[gy][gx]
		var kind: int = int(tile["kind"])

		if kind == T_EMPTY or kind == T_LIFT:
			d["x"] = nx
			d["y"] = ny
			if kind == T_LIFT and int(d["carry"]) > 0:
				_bank_at_lift(d)
		elif kind == T_VAULT_LOCKED:
			d["vx"] = -float(d["vx"]) * 0.2
			d["vy"] = -float(d["vy"]) * 0.2
		else:
			var dig_dps: float = 5.2 + float(int(d["combo"])) * 0.75
			if float(d["dash_timer"]) > 0.0:
				dig_dps = 90.0
			d["dig_swing"] = 1.0
			if kind == T_VAULT_OPEN:
				_damage_vault(s, gx, gy, dig_dps * dt)
			else:
				tile["hp"] = float(tile["hp"]) - dig_dps * dt
				if float(tile["hp"]) <= 0.0:
					_break_tile(d, gx, gy, tile)
					d["x"] = nx
					d["y"] = ny

	# Dwarf-vs-Dwarf Dash Bump collisions
	for i in range(MAX_SEATS):
		for j in range(i + 1, MAX_SEATS):
			var a: Dictionary = dwarves[i]
			var b: Dictionary = dwarves[j]
			var delta := Vector2(float(b["x"]) - float(a["x"]), float(b["y"]) - float(a["y"]))
			var dist: float = delta.length()
			if dist < 0.74 and dist > 0.001:
				var n: Vector2 = delta / dist
				var a_dash: bool = float(a["dash_timer"]) > 0.0
				var b_dash: bool = float(b["dash_timer"]) > 0.0
				if a_dash and not b_dash:
					b["vx"] = n.x * 10.8
					b["vy"] = n.y * 10.8
					a["dash_timer"] = 0.0
					_apply_rival_hit(i, j)
				elif b_dash and not a_dash:
					a["vx"] = -n.x * 10.8
					a["vy"] = -n.y * 10.8
					b["dash_timer"] = 0.0
					_apply_rival_hit(j, i)
				else:
					a["x"] = clampf(float(a["x"]) - n.x * 0.04, 0.35, float(COLS) - 0.35)
					b["x"] = clampf(float(b["x"]) + n.x * 0.04, 0.35, float(COLS) - 0.35)


func _break_tile(d: Dictionary, gx: int, gy: int, tile: Dictionary) -> void:
	var kind: int = int(tile["kind"])
	tile["kind"] = T_EMPTY
	tile["hp"] = 0.0
	var base_gold: int = _tile_gold_value(kind)
	if base_gold > 0:
		d["combo"] = mini(5, int(d["combo"]) + 1)
		d["combo_timer"] = 2.6
		var gained: int = base_gold + (int(d["combo"]) - 1) * 5
		d["carry"] = int(d["carry"]) + gained
		var txt: String = "+%d x%d" % [gained, int(d["combo"])] if int(d["combo"]) >= 2 else "+%d" % gained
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
		_spawn_callout("+%d VAULT!" % payout, Vector2(float(gx) + 0.5, float(gy) - 0.3), "gold")
		sfx_events.append("pot_double")
		if vault_cores_left > 0:
			tile["hp"] = 2.6
			tile["max_hp"] = 2.6
		else:
			for vx in [5, 6]:
				grid[ROWS - 1][vx]["kind"] = T_EMPTY
				grid[ROWS - 1][vx]["hp"] = 0.0


func _apply_rival_hit(attacker: int, victim: int) -> void:
	var a: Dictionary = dwarves[attacker]
	var v: Dictionary = dwarves[victim]
	v["stun_timer"] = 0.32
	v["bump_window"] = 0.65
	shake_trauma = minf(1.0, shake_trauma + 0.4)
	sfx_events.append("bump")

	if victim == crown_seat and int(v["carry"]) >= 20:
		var bounty: int = 30 * mini(4, pot_multiplier)
		a["banked"] = int(a["banked"]) + bounty
		var spill: int = int(v["carry"]) / 2
		v["carry"] = int(v["carry"]) - spill
		_spawn_gem(float(v["x"]), float(v["y"]), spill)
		_spawn_callout("CROWN +%d!" % bounty, Vector2(float(v["x"]), float(v["y"]) - 0.35), "gold")
		sfx_events.append("pot_double")
		return

	var popped: int = maxi(0, (int(v["carry"]) * 40) / 100)
	if popped > 0:
		v["carry"] = int(v["carry"]) - popped
		var chunks: int = mini(3, maxi(1, popped / 14))
		var per: int = maxi(1, popped / chunks)
		for _c in range(chunks):
			var ox: float = (float(rng.next_int(100)) / 100.0 - 0.5) * 1.1
			var oy: float = (float(rng.next_int(100)) / 100.0 - 0.5) * 1.1
			_spawn_gem(clampf(float(v["x"]) + ox, 0.5, float(COLS) - 0.5), clampf(float(v["y"]) + oy, 1.1, float(ROWS) - 0.5), per)
	_spawn_callout("SMASH!", Vector2(float(v["x"]), float(v["y"]) - 0.35), "danger")


func _bank_at_lift(d: Dictionary) -> void:
	var haul: int = int(d["carry"])
	if haul <= 0:
		return
	d["carry"] = 0
	var pot_bonus: int = 0
	if haul >= 30 and pot_gold > 0:
		var slice: int = mini(pot_gold, maxi(15, (pot_gold * 25) / 100))
		pot_gold -= slice
		pot_bonus = slice * mini(4, pot_multiplier)
	var total: int = haul + pot_bonus
	d["banked"] = int(d["banked"]) + total
	_spawn_callout("+%d!" % total, Vector2(float(d["x"]), 0.9), "gold")
	sfx_events.append("coin")


func _update_gems(dt: float) -> void:
	for i in range(gems.size() - 1, -1, -1):
		var g: Dictionary = gems[i]
		g["ttl"] = float(g["ttl"]) - dt
		g["age"] = float(g["age"]) + dt
		if float(g["ttl"]) <= 0.0:
			gems.remove_at(i)
			continue
		if float(g["age"]) < 0.16:
			continue
		for d in dwarves:
			if Vector2(float(d["x"]) - float(g["x"]), float(d["y"]) - float(g["y"])).length() < 0.78:
				var val: int = int(g["value"])
				d["carry"] = int(d["carry"]) + val
				_spawn_callout("+%d" % val, Vector2(float(g["x"]), float(g["y"]) - 0.25), "teal")
				sfx_events.append("snatch")
				gems.remove_at(i)
				break


func _update_crown() -> void:
	var best_seat: int = -1
	var best_score: int = 24
	for d in dwarves:
		var score: int = int(d["banked"]) + int(d["carry"])
		if score > best_score:
			best_score = score
			best_seat = int(d["seat"])
	crown_seat = best_seat


func _step_bot_ai(d: Dictionary, dt: float) -> void:
	var seat: int = int(d["seat"])
	var style: String = String(d["style"])
	d["ai_rethink"] = float(d["ai_rethink"]) - dt

	if float(d["bump_window"]) > 0.0:
		trigger_ability(seat, "dash")
		return

	# Head up to the Lift when carrying a big gold sack (or during final 10s collapse!)
	var bank_thresh: int = 45 if style == "miner" else 65
	if collapse_active:
		bank_thresh = 18
	if int(d["carry"]) >= bank_thresh:
		var to_lift := Vector2(6.0 - float(d["x"]), 0.55 - float(d["y"]))
		set_move_input(seat, to_lift.x, to_lift.y)
		if to_lift.length() > 2.2 and float(d["cd_dash"]) <= 0.0:
			trigger_ability(seat, "dash")
		return

	# Drop Bomb near rivals or Vault
	if float(d["cd_blast"]) <= 0.0 and (style == "bomber" or vault_unlocked):
		var near_rival: bool = false
		for other in dwarves:
			if int(other["seat"]) != seat and Vector2(float(other["x"]) - float(d["x"]), float(other["y"]) - float(d["y"])).length() < 2.1:
				near_rival = true
		if near_rival or (vault_unlocked and float(d["y"]) > 5.8):
			trigger_ability(seat, "blast")

	if float(d["ai_rethink"]) <= 0.0:
		d["ai_rethink"] = 0.40 + float(seat) * 0.06
		var best_x: float = 6.0
		var best_y: float = 4.0
		var best_score: float = -999.0

		for g in gems:
			var dist: float = Vector2(float(g["x"]) - float(d["x"]), float(g["y"]) - float(d["y"])).length()
			var sc: float = float(int(g["value"])) * 2.5 - dist * 5.0
			if sc > best_score:
				best_score = sc
				best_x = float(g["x"])
				best_y = float(g["y"])

		if vault_unlocked and vault_cores_left > 0:
			var vdist: float = Vector2(6.0 - float(d["x"]), 7.3 - float(d["y"])).length()
			var vsc: float = 110.0 - vdist * 5.0
			if vsc > best_score:
				best_score = vsc
				best_x = 6.0
				best_y = 7.3

		if crown_seat >= 0 and crown_seat != seat and style == "snatcher":
			var c: Dictionary = dwarves[crown_seat]
			var cdist: float = Vector2(float(c["x"]) - float(d["x"]), float(c["y"]) - float(d["y"])).length()
			if 75.0 - cdist * 6.0 > best_score:
				best_score = 75.0 - cdist * 6.0
				best_x = float(c["x"])
				best_y = float(c["y"])

		for _k in range(10):
			var tx: int = rng.next_int(COLS)
			var ty: int = rng.next_range(1, ROWS - 2)
			var val: int = _tile_gold_value(int(grid[ty][tx]["kind"]))
			if val > 0:
				var dist: float = Vector2(float(tx) + 0.5 - float(d["x"]), float(ty) + 0.5 - float(d["y"])).length()
				var sc: float = float(val) * 2.4 - dist * 5.0
				if sc > best_score:
					best_score = sc
					best_x = float(tx) + 0.5
					best_y = float(ty) + 0.5

		d["ai_goal_x"] = best_x
		d["ai_goal_y"] = best_y

	var to_goal := Vector2(float(d["ai_goal_x"]) - float(d["x"]), float(d["ai_goal_y"]) - float(d["y"]))
	set_move_input(seat, to_goal.x, to_goal.y)
	if to_goal.length() > 2.2 and float(d["cd_dash"]) <= 0.0 and rng.next_int(55) == 0:
		trigger_ability(seat, "dash")


func _finish_match() -> void:
	match_over = true
	for d in dwarves:
		var carry: int = int(d["carry"])
		d["banked"] = int(d["banked"]) + (carry if float(d["y"]) <= 1.3 else carry / 2)
		d["carry"] = 0

	var best_s: int = 0
	for s in range(1, MAX_SEATS):
		if int(dwarves[s]["banked"]) > int(dwarves[best_s]["banked"]):
			best_s = s
	if pot_gold > 0:
		dwarves[best_s]["banked"] = int(dwarves[best_s]["banked"]) + pot_gold * pot_multiplier
		pot_gold = 0
	winner_seat = best_s
	sfx_events.append("pot_double")


func _tile_gold_value(kind: int) -> int:
	if kind == T_ORE_GOLD:
		return 18
	if kind == T_ORE_GEM:
		return 28
	return 0


func _spawn_gem(x: float, y: float, value: int) -> void:
	if gems.size() >= 24:
		gems.pop_front()
	gems.append({"id": _next_id(), "x": x, "y": y, "value": value, "ttl": 14.0, "age": 0.0})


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


func _next_id() -> int:
	var v: int = next_entity_id
	next_entity_id += 1
	return v


func state_hash() -> int:
	var parts: PackedStringArray = [
		str(tick_count), str(pot_gold), str(pot_multiplier),
		str(crown_seat), str(vault_cores_left), "1" if match_over else "0",
	]
	for d in dwarves:
		parts.append("%d:%d:%d:%d" % [
			int(round(float(d["x"]) * 10.0)),
			int(round(float(d["y"]) * 10.0)),
			int(d["banked"]),
			int(d["carry"]),
		])
	return DeepRng.hash_string("|".join(parts))
