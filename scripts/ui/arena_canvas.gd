class_name ArenaCanvas
extends Control

## Full-bleed 60fps chunky 12x8 painted subterranean arcade arena.
## Teaches through visuals alone (zero tutorial paragraphs):
## - Pulsing golden arrow to the first gold vein until you move ('DRAG').
## - Rising golden guide trail to the top LIFT whenever your gold sack is full (>= 30g).
## - Live golden unlock ring directly on the bottom VAULT door.

signal pointer_steer_changed(active: bool, target_grid: Vector2)

const BEARD_COLORS: Array[Color] = [
	Color("#d98b48"),
	Color("#e6d8be"),
	Color("#755240"),
	Color("#c7623e"),
]

var sim: ArenaSim
var local_seat: int = 0
var reduced_motion: bool = false
var anim_time: float = 0.0
var shader_mat: ShaderMaterial

var pointer_down: bool = false
var pointer_grid: Vector2 = Vector2.ZERO
var floating_callouts: Array[Dictionary] = []
var cached_ore_dots: Array = []
var cached_seed: int = -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(320, 260)
	var sh := load("res://shaders/lantern_diorama.gdshader") as Shader
	if sh:
		shader_mat = ShaderMaterial.new()
		shader_mat.shader = sh
		material = shader_mat


func bind_sim(new_sim: ArenaSim, seat: int, reduce_motion: bool) -> void:
	sim = new_sim
	local_seat = seat
	reduced_motion = reduce_motion
	if sim != null and sim.seed_value != cached_seed:
		cached_seed = sim.seed_value
		_rebuild_ore_cache(sim.seed_value)
	queue_redraw()


func set_reduced_motion(value: bool) -> void:
	reduced_motion = value
	if shader_mat:
		shader_mat.set_shader_parameter("reduced_motion", 1.0 if reduced_motion else 0.0)


func ingest_callouts(new_items: Array[Dictionary]) -> void:
	for item in new_items:
		if floating_callouts.size() >= 10:
			floating_callouts.pop_front()
		var col: Color = DeepPalette.GOLD_BRASS
		match String(item.get("tone", "gold")):
			"teal":
				col = DeepPalette.TEAL_VEIN
			"danger":
				col = DeepPalette.DANGER_CORAL
		floating_callouts.append({
			"text": String(item["text"]),
			"pos": item["pos"],
			"color": col,
			"age": 0.0,
			"dur": 1.05,
		})


func _process(delta: float) -> void:
	anim_time += delta
	for i in range(floating_callouts.size() - 1, -1, -1):
		floating_callouts[i]["age"] = float(floating_callouts[i]["age"]) + delta
		if float(floating_callouts[i]["age"]) >= float(floating_callouts[i]["dur"]):
			floating_callouts.remove_at(i)
	_sync_shader()
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if sim == null:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		pointer_down = event.pressed
		if pointer_down:
			pointer_grid = _screen_to_grid(event.position)
		pointer_steer_changed.emit(pointer_down, pointer_grid)
		accept_event()
	elif event is InputEventMouseMotion and pointer_down:
		pointer_grid = _screen_to_grid(event.position)
		pointer_steer_changed.emit(true, pointer_grid)
	elif event is InputEventScreenTouch:
		pointer_down = event.pressed
		if pointer_down:
			pointer_grid = _screen_to_grid(event.position)
		pointer_steer_changed.emit(pointer_down, pointer_grid)
		accept_event()
	elif event is InputEventScreenDrag:
		pointer_down = true
		pointer_grid = _screen_to_grid(event.position)
		pointer_steer_changed.emit(true, pointer_grid)
		accept_event()


func _arena_rect() -> Rect2:
	var pad: float = 4.0
	var inner := Rect2(pad, pad, maxf(10.0, size.x - pad * 2.0), maxf(10.0, size.y - pad * 2.0))
	if sim != null and not reduced_motion and sim.shake_trauma > 0.01:
		var mag: float = sim.shake_trauma * sim.shake_trauma * 8.0
		inner.position += Vector2(sin(anim_time * 57.0) * mag, cos(anim_time * 63.0) * mag)
	return inner


func _screen_to_grid(pos: Vector2) -> Vector2:
	var r: Rect2 = _arena_rect()
	var gx: float = ((pos.x - r.position.x) / maxf(1.0, r.size.x)) * float(ArenaSim.COLS)
	var gy: float = ((pos.y - r.position.y) / maxf(1.0, r.size.y)) * float(ArenaSim.ROWS)
	return Vector2(clampf(gx, 0.3, float(ArenaSim.COLS) - 0.3), clampf(gy, 0.3, float(ArenaSim.ROWS) - 0.3))


func _sync_shader() -> void:
	if shader_mat == null or sim == null or sim.dwarves.is_empty():
		return
	var stress: float = 1.0 if sim.collapse_active else 0.0
	shader_mat.set_shader_parameter("stress", stress)
	shader_mat.set_shader_parameter("reduced_motion", 1.0 if reduced_motion else 0.0)
	var me: Dictionary = sim.dwarves[local_seat % sim.dwarves.size()]
	shader_mat.set_shader_parameter("lantern_pos", Vector2(float(me["x"]) / float(ArenaSim.COLS), float(me["y"]) / float(ArenaSim.ROWS)))


func _rebuild_ore_cache(seed_val: int) -> void:
	cached_ore_dots.clear()
	var r := DeepRng.new(seed_val ^ 0x51A7)
	for _y in range(ArenaSim.ROWS):
		var row: Array = []
		for _x in range(ArenaSim.COLS):
			var dots: Array = []
			for _k in range(3):
				dots.append(Vector3(
					0.24 + float(r.next_int(52)) / 100.0,
					0.24 + float(r.next_int(52)) / 100.0,
					0.16 + float(r.next_int(10)) / 100.0
				))
			row.append(dots)
		cached_ore_dots.append(row)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), DeepPalette.BG_DEEP, true)
	if sim == null or sim.grid.is_empty():
		return

	var r: Rect2 = _arena_rect()
	var cw: float = r.size.x / float(ArenaSim.COLS)
	var ch: float = r.size.y / float(ArenaSim.ROWS)
	var font: Font = ThemeDB.fallback_font

	# 1. Surface Dusk Sky & Giant Glowing LIFT (Row 0)
	_draw_surface_row(Rect2(r.position.x, r.position.y, r.size.x, ch), cw, ch)

	# 2. Subterranean painted earth layers (Rows 1..7)
	for y in range(1, ArenaSim.ROWS):
		var band_idx: int = clampi((y - 1) * 5 / 7, 0, DeepPalette.STRATA_COLORS.size() - 1)
		draw_rect(Rect2(r.position.x, r.position.y + float(y) * ch, r.size.x, ch), DeepPalette.STRATA_COLORS[band_idx].darkened(0.32), true)

	# 3. Draw every chunky tile
	for y in range(1, ArenaSim.ROWS):
		for x in range(ArenaSim.COLS):
			var tile: Dictionary = sim.grid[y][x]
			var kind: int = int(tile["kind"])
			var cell := Rect2(r.position.x + float(x) * cw, r.position.y + float(y) * ch, cw, ch)

			if kind == ArenaSim.T_EMPTY:
				draw_rect(cell, Color("#15121e"), true)
				continue

			if kind == ArenaSim.T_VAULT_LOCKED or kind == ArenaSim.T_VAULT_OPEN:
				if x == 5:
					_draw_vault(Rect2(cell.position, Vector2(cw * 2.0, ch)), kind == ArenaSim.T_VAULT_OPEN, font)
				continue

			var band_idx: int = clampi((y - 1) * 5 / 7, 0, DeepPalette.STRATA_COLORS.size() - 1)
			var base_col: Color = DeepPalette.STRATA_COLORS[band_idx]
			if kind == ArenaSim.T_HARD:
				base_col = base_col.darkened(0.24)
			var pad_cell := cell.grow(-1.5)
			draw_rect(pad_cell, base_col, true)
			draw_rect(pad_cell, base_col.lightened(0.16), false, 1.2)

			if kind == ArenaSim.T_ORE_GOLD:
				_draw_ore_facets(pad_cell, y, x, DeepPalette.GOLD_BRASS)
			elif kind == ArenaSim.T_ORE_GEM:
				_draw_ore_facets(pad_cell, y, x, DeepPalette.TEAL_VEIN)

			var hp_ratio: float = clampf(float(tile["hp"]) / float(tile["max_hp"]), 0.0, 1.0)
			if hp_ratio < 0.90:
				draw_line(pad_cell.position + Vector2(5, 5), pad_cell.get_center(), DeepPalette.INK_WARM, 2.0)
				if hp_ratio < 0.50:
					draw_line(pad_cell.get_center(), pad_cell.end - Vector2(5, 5), DeepPalette.GOLD_BRASS, 2.0)

	# 4. Dropped snatchable Gold Gems
	for g in sim.gems:
		var gc := Vector2(r.position.x + float(g["x"]) * cw, r.position.y + float(g["y"]) * ch)
		var bob: float = 0.0 if reduced_motion else sin(anim_time * 7.5 + float(int(g["id"]))) * 3.0
		gc.y += bob
		var rad: float = minf(cw, ch) * 0.28
		draw_circle(gc, rad * 1.6, Color(0.95, 0.80, 0.35, 0.28))
		var pts := PackedVector2Array([
			gc + Vector2(0, -rad), gc + Vector2(rad * 0.85, 0),
			gc + Vector2(0, rad), gc + Vector2(-rad * 0.85, 0),
		])
		draw_colored_polygon(pts, DeepPalette.GOLD_BRASS)

	# 5. Ticking Bombs
	for b in sim.bombs:
		var bc := Vector2(r.position.x + float(b["x"]) * cw, r.position.y + float(b["y"]) * ch)
		var br: float = float(b["radius"]) * minf(cw, ch)
		var prog: float = 1.0 - clampf(float(b["fuse"]) / float(b["max_fuse"]), 0.0, 1.0)
		draw_circle(bc, br, Color(0.92, 0.32, 0.28, 0.16 + prog * 0.26))
		draw_arc(bc, br, -PI * 0.5, -PI * 0.5 + TAU * prog, 28, DeepPalette.DANGER_CORAL, 3.0)
		draw_circle(bc, 11.0, Color("#a32d32"))
		draw_arc(bc, 11.0, 0.0, TAU, 16, DeepPalette.GOLD_BRASS, 2.0)
		draw_circle(bc + Vector2(0, -13), 4.0, Color("#fff09c"))

	# 6. Final 10s Collapse Boulders
	for h in sim.hazards:
		var hc := Vector2(r.position.x + float(h["x"]) * cw, r.position.y + float(h["y"]) * ch)
		var hr: float = float(h["radius"]) * minf(cw, ch)
		var prog: float = 1.0 - clampf(float(h["fuse"]) / float(h["max_fuse"]), 0.0, 1.0)
		draw_circle(hc, hr, Color(0.88, 0.22, 0.25, 0.20))
		draw_arc(hc, hr, 0.0, TAU, 24, DeepPalette.DANGER_CORAL, 2.2)
		draw_circle(hc, hr * prog, Color(0.95, 0.35, 0.32, 0.48))

	# 7. Visual-only Lift Return Guide when player carries >= 30g!
	var me: Dictionary = sim.dwarves[local_seat]
	if int(me["carry"]) >= 30 and not sim.match_over:
		var my_p := Vector2(r.position.x + float(me["x"]) * cw, r.position.y + float(me["y"]) * ch)
		var lift_p := Vector2(r.position.x + 6.0 * cw, r.position.y + 0.55 * ch)
		var pulse: float = 0.55 if reduced_motion else (0.45 + 0.35 * sin(anim_time * 6.0))
		draw_line(my_p, lift_p, Color(DeepPalette.GOLD_BRASS.r, DeepPalette.GOLD_BRASS.g, DeepPalette.GOLD_BRASS.b, pulse), 2.5)
		draw_circle(lift_p, 16.0, Color(DeepPalette.GOLD_BRASS.r, DeepPalette.GOLD_BRASS.g, DeepPalette.GOLD_BRASS.b, pulse * 0.4))

	# 8. Frame-1 instant visual nudge ('DRAG') — disappears the instant player moves!
	if not sim.player_has_moved and not sim.match_over:
		var target := Vector2(r.position.x + 2.5 * cw, r.position.y + 1.5 * ch)
		var pulse_r: float = 18.0 + (0.0 if reduced_motion else sin(anim_time * 6.0) * 5.0)
		draw_arc(target, pulse_r, 0.0, TAU, 24, DeepPalette.GOLD_BRASS, 2.8)
		draw_string(font, target + Vector2(-30, 5), "DRAG", HORIZONTAL_ALIGNMENT_CENTER, 60, 13, DeepPalette.GOLD_BRASS)

	# 9. Touch/Pointer waypoint ring
	if pointer_down and not sim.match_over:
		var pc := Vector2(r.position.x + pointer_grid.x * cw, r.position.y + pointer_grid.y * ch)
		draw_arc(pc, 14.0, 0.0, TAU, 20, DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.8), 2.0)

	# 10. All 4 Chunky Dwarves
	for d in sim.dwarves:
		_draw_dwarf(d, r, cw, ch, font)

	# 11. Floating punchy numbers (+20, x3!, POT x2!)
	for fc in floating_callouts:
		var frac: float = clampf(float(fc["age"]) / float(fc["dur"]), 0.0, 1.0)
		var gp: Vector2 = fc["pos"]
		var pt := Vector2(r.position.x + gp.x * cw, r.position.y + gp.y * ch - (0.0 if reduced_motion else frac * 30.0))
		var col: Color = fc["color"]
		col.a = 1.0 - frac * frac
		var txt: String = String(fc["text"])
		draw_string(font, pt + Vector2(-58, 1), txt, HORIZONTAL_ALIGNMENT_CENTER, 120, 14, Color(0, 0, 0, col.a * 0.85))
		draw_string(font, pt + Vector2(-60, 0), txt, HORIZONTAL_ALIGNMENT_CENTER, 120, 14, col)

	draw_rect(r, DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.72), false, 2.0)


func _draw_surface_row(sky: Rect2, cw: float, ch: float) -> void:
	draw_rect(sky, Color("#172038"), true)
	draw_rect(Rect2(sky.position.x, sky.position.y + sky.size.y * 0.5, sky.size.x, sky.size.y * 0.5), Color("#242e48"), true)
	var peaks := PackedVector2Array([
		Vector2(sky.position.x, sky.end.y),
		Vector2(sky.position.x + sky.size.x * 0.16, sky.position.y + sky.size.y * 0.25),
		Vector2(sky.position.x + sky.size.x * 0.35, sky.position.y + sky.size.y * 0.65),
		Vector2(sky.position.x + sky.size.x * 0.50, sky.position.y + sky.size.y * 0.12),
		Vector2(sky.position.x + sky.size.x * 0.72, sky.position.y + sky.size.y * 0.55),
		Vector2(sky.position.x + sky.size.x * 0.88, sky.position.y + sky.size.y * 0.20),
		Vector2(sky.end.x, sky.end.y),
	])
	draw_colored_polygon(peaks, Color("#2f2b42"))

	# Giant Glowing Mine Lift Bank Zone (cols 5..6)
	var lift_rect := Rect2(sky.position.x + cw * 5.0, sky.position.y + 2.0, cw * 2.0, ch - 3.0)
	draw_rect(lift_rect, Color("#3a2e1a", 0.92), true)
	draw_rect(lift_rect, DeepPalette.GOLD_BRASS, false, 2.5)
	draw_string(ThemeDB.fallback_font, lift_rect.position + Vector2(0, ch * 0.68), "LIFT", HORIZONTAL_ALIGNMENT_CENTER, int(lift_rect.size.x), 14, DeepPalette.GOLD_BRASS)


func _draw_ore_facets(cell: Rect2, y: int, x: int, col: Color) -> void:
	if y >= cached_ore_dots.size() or x >= cached_ore_dots[y].size():
		return
	var dots: Array = cached_ore_dots[y][x]
	var min_d: float = minf(cell.size.x, cell.size.y)
	for d in dots:
		var v: Vector3 = d
		var p := Vector2(cell.position.x + cell.size.x * v.x, cell.position.y + cell.size.y * v.y)
		var rad: float = min_d * v.z
		var pts := PackedVector2Array([
			p + Vector2(0, -rad), p + Vector2(rad * 0.82, 0),
			p + Vector2(0, rad), p + Vector2(-rad * 0.82, 0),
		])
		draw_colored_polygon(pts, col)


func _draw_vault(vr: Rect2, is_open: bool, font: Font) -> void:
	var fill: Color = Color("#57431f") if is_open else Color("#332920")
	draw_rect(vr, fill, true)
	draw_rect(vr, DeepPalette.GOLD_BRASS, false, 2.8)
	var vc: Vector2 = vr.get_center()
	if not is_open:
		var prog: float = sim.vault_progress()
		draw_arc(vc, minf(vr.size.x, vr.size.y) * 0.36, -PI * 0.5, -PI * 0.5 + TAU * prog, 24, DeepPalette.GOLD_BRASS, 3.0)
		draw_string(font, vr.position + Vector2(0, vr.size.y * 0.58), "VAULT", HORIZONTAL_ALIGNMENT_CENTER, int(vr.size.x), 12, DeepPalette.GOLD_BRASS)
	else:
		draw_string(font, vr.position + Vector2(0, vr.size.y * 0.36), "VAULT!", HORIZONTAL_ALIGNMENT_CENTER, int(vr.size.x), 12, DeepPalette.GOLD_BRASS)
		for i in range(3):
			var lx: float = vr.position.x + vr.size.x * (0.25 + float(i) * 0.25)
			var ly: float = vr.position.y + vr.size.y * 0.68
			var alive: bool = i < sim.vault_cores_left
			draw_circle(Vector2(lx, ly), 7.0, DeepPalette.GOLD_BRASS if alive else Color("#1c1a24"))


func _draw_dwarf(d: Dictionary, r: Rect2, cw: float, ch: float, font: Font) -> void:
	var seat: int = int(d["seat"])
	var c := Vector2(r.position.x + float(d["x"]) * cw, r.position.y + float(d["y"]) * ch)
	var col: Color = DeepPalette.CLAN_COLORS[seat % 4]
	var scale: float = clampf(minf(cw, ch) / 42.0, 0.85, 1.65)

	draw_circle(c, 26.0 * scale, Color(col.r, col.g, col.b, 0.18))

	if float(d["dash_timer"]) > 0.0:
		var back := Vector2(-float(d["fx"]), -float(d["fy"])) * 16.0 * scale
		draw_circle(c + back, 10.0 * scale, Color(col.r, col.g, col.b, 0.45))

	if float(d["bump_window"]) > 0.0:
		draw_arc(c, 18.0 * scale, 0.0, TAU, 20, DeepPalette.TEAL_VEIN, 2.6)

	# Bulging Gold Sack behind dwarf (visual deadwood/haul!)
	var carry: int = int(d["carry"])
	if carry > 0:
		var sack_r: float = clampf(4.5 + float(carry) * 0.08, 5.0, 12.0) * scale
		var sack_p: Vector2 = c + Vector2(-float(d["fx"]), -float(d["fy"])) * (9.0 * scale)
		draw_circle(sack_p, sack_r, DeepPalette.GOLD_BRASS)
		draw_arc(sack_p, sack_r, 0.0, TAU, 14, DeepPalette.OAK_BROWN, 1.6)

	# Cloak, Helmet, Beard
	draw_rect(Rect2(c + Vector2(-8, 0) * scale, Vector2(16, 11) * scale), col.darkened(0.25), true)
	draw_circle(c + Vector2(0, -5) * scale, 8.5 * scale, col)
	draw_circle(c + Vector2(0, -2) * scale, 4.8 * scale, Color("#f2d2b6"))
	var beard := PackedVector2Array([
		c + Vector2(-6.5, 0) * scale, c + Vector2(6.5, 0) * scale, c + Vector2(0, 10.5) * scale
	])
	draw_colored_polygon(beard, BEARD_COLORS[seat % 4])

	# Swinging Pickaxe
	var swing: float = sin(anim_time * 24.0) * 0.48 if float(d["dig_swing"]) > 0.0 else 0.0
	var dir := Vector2(float(d["fx"]), float(d["fy"])).rotated(swing)
	var tip: Vector2 = c + dir * 16.5 * scale
	draw_line(c + dir * 7.0 * scale, tip, DeepPalette.OAK_BROWN.lightened(0.3), 2.6 * scale)
	var perp := Vector2(-dir.y, dir.x) * 5.0 * scale
	draw_line(tip - perp, tip + perp, DeepPalette.INK_WARM, 2.6 * scale)

	# Crown over leading dwarf
	if seat == sim.crown_seat:
		var cr := PackedVector2Array([
			c + Vector2(-7, -13) * scale, c + Vector2(-5, -20) * scale,
			c + Vector2(0, -15) * scale, c + Vector2(5, -20) * scale,
			c + Vector2(7, -13) * scale,
		])
		draw_colored_polygon(cr, DeepPalette.GOLD_BRASS)

	if seat == local_seat:
		draw_arc(c, 16.0 * scale, 0.0, TAU, 22, Color("#ffffff", 0.72), 1.8)

	if carry > 0:
		draw_string(font, c + Vector2(-24, 20.0 * scale), "+%d" % carry, HORIZONTAL_ALIGNMENT_CENTER, 48, 11, DeepPalette.GOLD_BRASS)
