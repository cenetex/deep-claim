class_name ArenaCanvas
extends Control

## Full-bleed 60fps painted subterranean arcade arena renderer + direct touch/pointer steering.
## Zero Unicode tofu glyphs; every icon, dwarf, gem, keg, vault core, and ward is custom drawn.

signal pointer_steer_changed(active: bool, target_grid: Vector2)

const BEARD_COLORS: Array[Color] = [
	Color("#c97e42"), # Seat 0: Copper Chestnut
	Color("#e0cfb0"), # Seat 1: Silver Linen
	Color("#6d4d3d"), # Seat 2: Deep Umber
	Color("#b85838"), # Seat 3: Forge Auburn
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
			"violet":
				col = DeepPalette.DREAM_VIOLET
		floating_callouts.append({
			"text": String(item["text"]),
			"pos": item["pos"],
			"color": col,
			"age": 0.0,
			"dur": 1.15,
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
	var pad: float = 6.0
	var inner := Rect2(pad, pad, maxf(10.0, size.x - pad * 2.0), maxf(10.0, size.y - pad * 2.0))
	if sim != null and not reduced_motion and sim.shake_trauma > 0.01:
		var mag: float = sim.shake_trauma * sim.shake_trauma * 7.5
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
	var stress: float = clampf(1.0 - float(sim.pillars) / float(ArenaSim.MAX_PILLARS), 0.0, 1.0)
	shader_mat.set_shader_parameter("stress", stress)
	shader_mat.set_shader_parameter("reduced_motion", 1.0 if reduced_motion else 0.0)
	var me: Dictionary = sim.dwarves[local_seat % sim.dwarves.size()]
	var lx: float = float(me["x"]) / float(ArenaSim.COLS)
	var ly: float = float(me["y"]) / float(ArenaSim.ROWS)
	shader_mat.set_shader_parameter("lantern_pos", Vector2(lx, ly))


func _rebuild_ore_cache(seed_val: int) -> void:
	cached_ore_dots.clear()
	var r := DeepRng.new(seed_val ^ 0x51A7)
	for _y in range(ArenaSim.ROWS):
		var row: Array = []
		for _x in range(ArenaSim.COLS):
			var dots: Array = []
			for _k in range(3):
				dots.append(Vector3(
					0.22 + float(r.next_int(56)) / 100.0,
					0.22 + float(r.next_int(56)) / 100.0,
					0.12 + float(r.next_int(10)) / 100.0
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

	# 1. Surface dusk sky, starry mountain peaks & wooden Mine Lift Headframe (Row 0)
	_draw_surface_row(Rect2(r.position.x, r.position.y, r.size.x, ch), cw, ch)

	# 2. Subterranean strata bands (Rows 1..9)
	for y in range(1, ArenaSim.ROWS):
		var band_idx: int = clampi((y - 1) / 2, 0, DeepPalette.STRATA_COLORS.size() - 1)
		draw_rect(Rect2(r.position.x, r.position.y + float(y) * ch, r.size.x, ch), DeepPalette.STRATA_COLORS[band_idx].darkened(0.28), true)

	# 3. Draw every tile
	for y in range(1, ArenaSim.ROWS):
		for x in range(ArenaSim.COLS):
			var tile: Dictionary = sim.grid[y][x]
			var kind: int = int(tile["kind"])
			var cell := Rect2(r.position.x + float(x) * cw, r.position.y + float(y) * ch, cw, ch)

			if kind == ArenaSim.T_EMPTY:
				var tunnel_col: Color = Color("#163242") if bool(tile["flooded"]) else Color("#16131f")
				draw_rect(cell, tunnel_col, true)
				if bool(tile["flooded"]):
					var wy: float = cell.position.y + ch * 0.5 + (0.0 if reduced_motion else sin(anim_time * 4.0 + float(x)) * 2.0)
					draw_line(Vector2(cell.position.x + 3, wy), Vector2(cell.end.x - 3, wy), DeepPalette.TEAL_VEIN * Color(1, 1, 1, 0.55), 1.5)
				continue

			if kind == ArenaSim.T_SHORED:
				draw_rect(cell, Color("#1b1716"), true)
				var wood: Color = DeepPalette.OAK_BROWN.lightened(0.28)
				draw_rect(Rect2(cell.position + Vector2(2, 2), Vector2(cw - 4, 4)), wood, true)
				draw_rect(Rect2(cell.position + Vector2(3, 5), Vector2(4, ch - 6)), wood, true)
				draw_rect(Rect2(cell.position + Vector2(cw - 7, 5), Vector2(4, ch - 6)), wood, true)
				draw_circle(cell.position + Vector2(5, 4), 1.6, DeepPalette.GOLD_BRASS)
				draw_circle(cell.position + Vector2(cw - 5, 4), 1.6, DeepPalette.GOLD_BRASS)
				continue

			if kind == ArenaSim.T_VAULT_LOCKED or kind == ArenaSim.T_VAULT_OPEN:
				if x == 7:
					var vr := Rect2(cell.position, Vector2(cw * 2.0, ch))
					_draw_vault(vr, kind == ArenaSim.T_VAULT_OPEN, font)
				continue

			# Solid carved rock base
			var band_idx: int = clampi((y - 1) / 2, 0, DeepPalette.STRATA_COLORS.size() - 1)
			var base_col: Color = DeepPalette.STRATA_COLORS[band_idx]
			if kind == ArenaSim.T_HARD:
				base_col = base_col.darkened(0.22)
			var pad_cell := cell.grow(-1.0)
			draw_rect(pad_cell, base_col, true)
			draw_rect(pad_cell, base_col.lightened(0.14), false, 1.0)

			match kind:
				ArenaSim.T_ORE_GOLD:
					_draw_ore_facets(pad_cell, y, x, DeepPalette.GOLD_BRASS)
				ArenaSim.T_ORE_MITHRIL:
					_draw_ore_facets(pad_cell, y, x, Color("#73c5d9"))
				ArenaSim.T_ORE_CRYSTAL:
					_draw_ore_facets(pad_cell, y, x, DeepPalette.TEAL_VEIN)
				ArenaSim.T_WATER:
					draw_rect(pad_cell, Color("#1e4e68"), true)
					draw_line(pad_cell.position + Vector2(4, ch * 0.45), pad_cell.end - Vector2(4, ch * 0.55), Color("#80d8e8"), 2.0)
				ArenaSim.T_MAGMA:
					draw_rect(pad_cell, Color("#571f1d"), true)
					var pulse: float = 1.0 if reduced_motion else (0.85 + sin(anim_time * 5.0 + float(x + y)) * 0.15)
					draw_circle(pad_cell.get_center(), minf(cw, ch) * 0.30 * pulse, Color("#f27935"))
					draw_circle(pad_cell.get_center(), minf(cw, ch) * 0.14 * pulse, Color("#ffe388"))
				ArenaSim.T_FUNGUS:
					draw_rect(pad_cell, Color("#24332d"), true)
					var fc: Vector2 = pad_cell.get_center()
					draw_circle(fc + Vector2(0, -2), minf(cw, ch) * 0.24, DeepPalette.DREAM_VIOLET)
					draw_line(fc + Vector2(0, 1), fc + Vector2(0, ch * 0.25), DeepPalette.INK_WARM, 2.0)

			# Crack overlay when partially mined
			var hp_ratio: float = clampf(float(tile["hp"]) / float(tile["max_hp"]), 0.0, 1.0)
			if hp_ratio < 0.92:
				draw_line(pad_cell.position + Vector2(4, 4), pad_cell.get_center(), DeepPalette.INK_WARM, 1.5)
				if hp_ratio < 0.5:
					draw_line(pad_cell.get_center(), pad_cell.end - Vector2(4, 4), DeepPalette.GOLD_BRASS, 1.5)

	# 4. Lantern Ward zones
	for w in sim.wards:
		var wc := Vector2(r.position.x + float(w["x"]) * cw, r.position.y + float(w["y"]) * ch)
		var wr: float = float(w["radius"]) * minf(cw, ch)
		var wcol: Color = DeepPalette.CLAN_COLORS[int(w["seat"]) % 4]
		draw_circle(wc, wr, Color(wcol.r, wcol.g, wcol.b, 0.12))
		draw_arc(wc, wr, 0.0, TAU, 28, Color(wcol.r, wcol.g, wcol.b, 0.55), 1.8)

	# 5. Dropped snatchable Loot Gems
	for g in sim.gems:
		var gc := Vector2(r.position.x + float(g["x"]) * cw, r.position.y + float(g["y"]) * ch)
		var bob: float = 0.0 if reduced_motion else sin(anim_time * 7.0 + float(int(g["id"]))) * 2.5
		gc.y += bob
		var rad: float = minf(cw, ch) * 0.26
		draw_circle(gc, rad * 1.45, Color(0.95, 0.80, 0.35, 0.24))
		var pts := PackedVector2Array([
			gc + Vector2(0, -rad), gc + Vector2(rad * 0.8, 0),
			gc + Vector2(0, rad), gc + Vector2(-rad * 0.8, 0),
		])
		draw_colored_polygon(pts, DeepPalette.GOLD_BRASS)

	# 6. Ticking Dynamite Kegs (moth ember style fuse rings!)
	for b in sim.bombs:
		var bc := Vector2(r.position.x + float(b["x"]) * cw, r.position.y + float(b["y"]) * ch)
		var br: float = float(b["radius"]) * minf(cw, ch)
		var prog: float = 1.0 - clampf(float(b["fuse"]) / float(b["max_fuse"]), 0.0, 1.0)
		draw_circle(bc, br, Color(0.90, 0.32, 0.28, 0.14 + prog * 0.22))
		draw_arc(bc, br, -PI * 0.5, -PI * 0.5 + TAU * prog, 28, DeepPalette.DANGER_CORAL, 2.4)
		draw_rect(Rect2(bc - Vector2(7, 8), Vector2(14, 16)), Color("#9e2f34"), true)
		draw_rect(Rect2(bc - Vector2(7, 8), Vector2(14, 16)), DeepPalette.GOLD_BRASS, false, 1.4)
		draw_circle(bc + Vector2(0, -11), 3.2, Color("#fff09c"))

	# 7. Bloody Collapse falling ceiling boulder telegraphs
	for h in sim.hazards:
		var hc := Vector2(r.position.x + float(h["x"]) * cw, r.position.y + float(h["y"]) * ch)
		var hr: float = float(h["radius"]) * minf(cw, ch)
		var prog: float = 1.0 - clampf(float(h["fuse"]) / float(h["max_fuse"]), 0.0, 1.0)
		draw_circle(hc, hr, Color(0.85, 0.22, 0.25, 0.18))
		draw_arc(hc, hr, 0.0, TAU, 24, DeepPalette.DANGER_CORAL, 2.0)
		draw_circle(hc, hr * prog, Color(0.95, 0.35, 0.32, 0.45))

	# 8. Touch/Pointer waypoint ring
	if pointer_down and not sim.match_over:
		var pc := Vector2(r.position.x + pointer_grid.x * cw, r.position.y + pointer_grid.y * ch)
		draw_arc(pc, 12.0, 0.0, TAU, 20, DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.75), 1.8)
		draw_circle(pc, 3.0, DeepPalette.GOLD_BRASS)

	# 9. Draw all 4 Dwarves!
	for d in sim.dwarves:
		_draw_dwarf(d, r, cw, ch, font)

	# 10. Floating arcade callouts
	for fc in floating_callouts:
		var age: float = float(fc["age"])
		var dur: float = float(fc["dur"])
		var frac: float = clampf(age / dur, 0.0, 1.0)
		var gp: Vector2 = fc["pos"]
		var pt := Vector2(r.position.x + gp.x * cw, r.position.y + gp.y * ch - (0.0 if reduced_motion else frac * 26.0))
		var col: Color = fc["color"]
		col.a = 1.0 - frac * frac
		var txt: String = String(fc["text"])
		draw_string(font, pt + Vector2(-58, 1), txt, HORIZONTAL_ALIGNMENT_CENTER, 120, 12, Color(0, 0, 0, col.a * 0.85))
		draw_string(font, pt + Vector2(-60, 0), txt, HORIZONTAL_ALIGNMENT_CENTER, 120, 12, col)

	# Brass arena frame
	draw_rect(r, DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.7), false, 2.0)


func _draw_surface_row(sky: Rect2, cw: float, ch: float) -> void:
	draw_rect(sky, Color("#172038"), true)
	draw_rect(Rect2(sky.position.x, sky.position.y + sky.size.y * 0.5, sky.size.x, sky.size.y * 0.5), Color("#232c45"), true)
	# Distant peaks
	var peaks := PackedVector2Array([
		Vector2(sky.position.x, sky.end.y),
		Vector2(sky.position.x + sky.size.x * 0.16, sky.position.y + sky.size.y * 0.25),
		Vector2(sky.position.x + sky.size.x * 0.34, sky.position.y + sky.size.y * 0.65),
		Vector2(sky.position.x + sky.size.x * 0.50, sky.position.y + sky.size.y * 0.12),
		Vector2(sky.position.x + sky.size.x * 0.72, sky.position.y + sky.size.y * 0.58),
		Vector2(sky.position.x + sky.size.x * 0.88, sky.position.y + sky.size.y * 0.22),
		Vector2(sky.end.x, sky.end.y),
	])
	draw_colored_polygon(peaks, Color("#2f2b40"))
	# Central Wooden Mine Lift platform (cols 7..8)
	var lift_rect := Rect2(sky.position.x + cw * 7.0, sky.position.y + 2.0, cw * 2.0, ch - 3.0)
	var wood: Color = DeepPalette.OAK_BROWN.lightened(0.32)
	draw_rect(lift_rect, Color("#2b231b", 0.85), true)
	draw_rect(lift_rect, DeepPalette.GOLD_BRASS, false, 1.8)
	draw_line(lift_rect.position + Vector2(4, ch - 4), lift_rect.position + Vector2(cw, 4), wood, 2.5)
	draw_line(lift_rect.position + Vector2(cw * 2.0 - 4, ch - 4), lift_rect.position + Vector2(cw, 4), wood, 2.5)
	var wc := Vector2(lift_rect.get_center().x, lift_rect.position.y + 8.0)
	draw_arc(wc, 6.0, 0.0, TAU, 14, DeepPalette.GOLD_BRASS, 1.8)
	draw_string(ThemeDB.fallback_font, lift_rect.position + Vector2(0, ch - 6), "LIFT", HORIZONTAL_ALIGNMENT_CENTER, int(lift_rect.size.x), 10, DeepPalette.GOLD_BRASS)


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
			p + Vector2(0, -rad), p + Vector2(rad * 0.8, 0),
			p + Vector2(0, rad), p + Vector2(-rad * 0.8, 0),
		])
		draw_colored_polygon(pts, col)


func _draw_vault(vr: Rect2, is_open: bool, font: Font) -> void:
	var fill: Color = Color("#4d3c1e") if is_open else Color("#332920")
	draw_rect(vr, fill, true)
	draw_rect(vr, DeepPalette.GOLD_BRASS, false, 2.5)
	var label: String = "VAULT (%d CORES)" % sim.vault_cores_left if is_open else "SEALED VAULT"
	draw_string(font, vr.position + Vector2(0, vr.size.y * 0.36), label, HORIZONTAL_ALIGNMENT_CENTER, int(vr.size.x), 10, DeepPalette.GOLD_BRASS)
	for i in range(3):
		var lx: float = vr.position.x + vr.size.x * (0.25 + float(i) * 0.25)
		var ly: float = vr.position.y + vr.size.y * 0.68
		var alive: bool = i < sim.vault_cores_left
		var lcol: Color = DeepPalette.GOLD_BRASS if (is_open and alive) else (DeepPalette.OAK_BROWN if alive else Color("#1c1a24"))
		draw_circle(Vector2(lx, ly), 5.5, lcol)
		draw_arc(Vector2(lx, ly), 5.5, 0.0, TAU, 12, DeepPalette.INK_WARM * Color(1, 1, 1, 0.6), 1.2)


func _draw_dwarf(d: Dictionary, r: Rect2, cw: float, ch: float, font: Font) -> void:
	var seat: int = int(d["seat"])
	var c := Vector2(r.position.x + float(d["x"]) * cw, r.position.y + float(d["y"]) * ch)
	var col: Color = DeepPalette.CLAN_COLORS[seat % 4]
	var scale: float = clampf(minf(cw, ch) / 38.0, 0.72, 1.35)

	# Lantern pool
	draw_circle(c, 22.0 * scale, Color(col.r, col.g, col.b, 0.16))

	# Recall Lift Beam + circular channel progress!
	if float(d["recall_timer"]) > 0.0:
		var prog: float = 1.0 - clampf(float(d["recall_timer"]) / 1.4, 0.0, 1.0)
		draw_rect(Rect2(c.x - 10.0 * scale, r.position.y, 20.0 * scale, c.y - r.position.y), Color(0.95, 0.82, 0.42, 0.22), true)
		draw_arc(c, 16.0 * scale, -PI * 0.5, -PI * 0.5 + TAU * prog, 24, DeepPalette.GOLD_BRASS, 2.8)

	# Dash streak afterimage
	if float(d["dash_timer"]) > 0.0:
		var back := Vector2(-float(d["fx"]), -float(d["fy"])) * 14.0 * scale
		draw_circle(c + back, 9.0 * scale, Color(col.r, col.g, col.b, 0.45))

	# Counter-dash bump window halo (moth-style!)
	if float(d["bump_window"]) > 0.0:
		draw_arc(c, 15.0 * scale, 0.0, TAU, 20, DeepPalette.TEAL_VEIN, 2.2)

	# Cloak & Helmet & Beard
	draw_rect(Rect2(c + Vector2(-7, 0) * scale, Vector2(14, 10) * scale), col.darkened(0.28), true)
	draw_circle(c + Vector2(0, -4) * scale, 7.5 * scale, col)
	draw_circle(c + Vector2(0, -1.5) * scale, 4.2 * scale, Color("#f2d2b6"))
	var beard := PackedVector2Array([
		c + Vector2(-5.5, 0) * scale, c + Vector2(5.5, 0) * scale, c + Vector2(0, 9.5) * scale
	])
	draw_colored_polygon(beard, BEARD_COLORS[seat % 4])

	# Swinging Pickaxe
	var swing: float = sin(anim_time * 22.0) * 0.45 if float(d["dig_swing"]) > 0.0 else 0.0
	var dir := Vector2(float(d["fx"]), float(d["fy"])).rotated(swing)
	var hand: Vector2 = c + dir * 7.0 * scale
	var tip: Vector2 = c + dir * 15.0 * scale
	draw_line(hand, tip, DeepPalette.OAK_BROWN.lightened(0.3), 2.2 * scale)
	var perp := Vector2(-dir.y, dir.x) * 4.5 * scale
	draw_line(tip - perp, tip + perp, DeepPalette.INK_WARM, 2.2 * scale)

	# Foreman Bounty Crown!
	if seat == sim.foreman_seat:
		var cr := PackedVector2Array([
			c + Vector2(-6, -11) * scale, c + Vector2(-4, -17) * scale,
			c + Vector2(0, -13) * scale, c + Vector2(4, -17) * scale,
			c + Vector2(6, -11) * scale,
		])
		draw_colored_polygon(cr, DeepPalette.GOLD_BRASS)

	# Mood aura dots
	if float(d["tipsy_timer"]) > 0.0:
		draw_arc(c, 12.0 * scale, 0.0, TAU, 16, DeepPalette.DREAM_VIOLET, 1.8)
	elif float(d["soaked_timer"]) > 0.0:
		draw_arc(c, 12.0 * scale, 0.0, TAU, 16, Color("#73d2e8"), 1.8)

	# Local player ring + name & carried sack
	if seat == local_seat:
		draw_arc(c, 14.0 * scale, 0.0, TAU, 20, Color("#ffffff", 0.55), 1.4)
	var carry: int = int(d["carry"])
	var tag: String = "%s (+%dg)" % [String(d["name"]), carry] if carry > 0 else String(d["name"])
	draw_string(font, c + Vector2(-34, 18.0 * scale), tag, HORIZONTAL_ALIGNMENT_CENTER, 68, 10, DeepPalette.GOLD_BRASS if carry > 0 else DeepPalette.INK_WARM)
