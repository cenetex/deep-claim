class_name MountainDiorama
extends Control

## Painted 5-layer Dwarf Fortress-lite subterranean cutaway diorama.
## Clarity = certainty: prospected tiles render crisp; unsurveyed rock stays dim with '?'.
## Pre-computes deterministic rock ridges and ore facet positions per mountain (zero per-frame RNG).
## Uses unified lantern shader (shaders/lantern_diorama.gdshader) instead of particle slop.

const RIDGE_STEPS: int = 16
const CALLOUT_DURATION: float = 1.45
const CALLOUT_REDUCED_DURATION: float = 1.1
const MAX_CALLOUTS: int = 6

const BEARD_COLORS: Array[Color] = [
	Color("#c97e42"), # Seat 0: Copper Chestnut
	Color("#d9c8a9"), # Seat 1: Silver Linen
	Color("#6d4d3d"), # Seat 2: Deep Umber
	Color("#b85838"), # Seat 3: Forge Auburn
]

var mountain: Dictionary = {}
var active_seam: String = "gold"
var foreman_seat: int = -1
var reduced_motion: bool = false
var assay_reveal_index: int = 0
var assay_results: Array = []
var current_phase: String = ""
var anim_time: float = 0.0
var shader_mat: ShaderMaterial

# Pre-computed deterministic geometry cache (rebuilt only when mountain changes)
var cached_mountain_key: String = ""
var cached_ridges: Array = []    # [layer 0..LAYERS] -> Array[float] normalized dy offsets
var cached_tile_art: Array = []  # [y][x] -> {ore, cracks, fungus, magma}

# Non-blocking floating callouts over the mountain
var callouts: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(300, 200)
	var sh := load("res://shaders/lantern_diorama.gdshader") as Shader
	if sh:
		shader_mat = ShaderMaterial.new()
		shader_mat.shader = sh
		material = shader_mat


func set_state(
	new_mountain: Dictionary,
	seam: String,
	foreman: int,
	reduce_motion: bool,
	reveal_index: int = 0,
	assay_list: Array = [],
	phase_name: String = ""
) -> void:
	mountain = new_mountain
	active_seam = seam
	foreman_seat = foreman
	reduced_motion = reduce_motion
	assay_reveal_index = reveal_index
	assay_results = assay_list
	current_phase = phase_name

	var grid_sig: String = ""
	var grid_ref: Array = mountain.get("grid", [])
	if grid_ref.size() >= 3 and grid_ref[1].size() >= 5:
		grid_sig = "%s:%s" % [String(grid_ref[1][0].get("kind", "")), String(grid_ref[2][4].get("kind", ""))]
	var m_key: String = "%s|%d|%s|%s" % [
		String(mountain.get("mountain_name", "")),
		int(mountain.get("expedition", 0)),
		String(mountain.get("trait", {}).get("id", "")),
		grid_sig,
	]
	if m_key != cached_mountain_key and not mountain.is_empty():
		cached_mountain_key = m_key
		_rebuild_geometry_cache(m_key)

	_sync_shader()
	queue_redraw()


func spawn_callout(text: String, grid_pos: Vector2, color: Color) -> void:
	if callouts.size() >= MAX_CALLOUTS:
		callouts.pop_front()
	callouts.append({
		"text": text,
		"grid_pos": grid_pos,
		"color": color,
		"age": 0.0,
		"duration": CALLOUT_REDUCED_DURATION if reduced_motion else CALLOUT_DURATION,
	})
	queue_redraw()


func _process(delta: float) -> void:
	var needs_redraw: bool = not reduced_motion
	if not reduced_motion:
		anim_time += delta

	if callouts.size() > 0:
		needs_redraw = true
		for i in range(callouts.size() - 1, -1, -1):
			var c: Dictionary = callouts[i]
			c["age"] = float(c["age"]) + delta
			if float(c["age"]) >= float(c["duration"]):
				callouts.remove_at(i)

	if needs_redraw:
		queue_redraw()


func _rebuild_geometry_cache(key: String) -> void:
	cached_ridges.clear()
	cached_tile_art.clear()
	var rng := DeepRng.new(DeepRng.hash_string(key))

	# Pre-compute jagged geological strata boundary offsets
	for row in range(MountainGen.LAYERS + 1):
		var offsets: Array[float] = []
		for s in range(RIDGE_STEPS + 1):
			if row == 0 or row == MountainGen.LAYERS or s == 0 or s == RIDGE_STEPS:
				offsets.append(0.0)
			else:
				var raw: float = (float(rng.next_int(100)) / 100.0) - 0.5
				offsets.append(raw * 0.24)
		cached_ridges.append(offsets)

	# Pre-compute per-tile ore facets, rock striations, fungus caps, and magma bends
	for y in range(MountainGen.LAYERS):
		var art_row: Array = []
		for x in range(MountainGen.COLS):
			var ore_facets: Array[Dictionary] = []
			for _k in range(3):
				ore_facets.append({
					"nx": 0.22 + (float(rng.next_int(56)) / 100.0),
					"ny": 0.24 + (float(rng.next_int(52)) / 100.0),
					"r": 0.11 + (float(rng.next_int(10)) / 100.0),
					"phase": float(rng.next_int(628)) / 100.0,
				})
			var cracks: Array[Dictionary] = []
			for _c in range(2):
				var x0: float = 0.12 + (float(rng.next_int(40)) / 100.0)
				var y0: float = 0.20 + (float(rng.next_int(60)) / 100.0)
				cracks.append({
					"x0": x0,
					"y0": y0,
					"x1": minf(0.90, x0 + 0.25 + (float(rng.next_int(30)) / 100.0)),
					"y1": clampf(y0 + ((float(rng.next_int(30)) / 100.0) - 0.15), 0.12, 0.88),
				})
			var fungus_caps: Array[Dictionary] = []
			for f in range(3):
				fungus_caps.append({
					"nx": 0.24 + float(f) * 0.26 + ((float(rng.next_int(14)) / 100.0) - 0.07),
					"ny": 0.34 + (float(rng.next_int(22)) / 100.0),
					"r": 0.11 + (float(rng.next_int(7)) / 100.0),
				})
			var magma_bend: float = (float(rng.next_int(100)) / 100.0 - 0.5) * 0.32
			art_row.append({
				"ore": ore_facets,
				"cracks": cracks,
				"fungus": fungus_caps,
				"magma_bend": magma_bend,
			})
		cached_tile_art.append(art_row)


func _sync_shader() -> void:
	if shader_mat == null or mountain.is_empty():
		return
	var pillars: float = float(mountain.get("pillars", 12))
	var max_p: float = maxf(1.0, float(mountain.get("max_pillars", 12)))
	var stress: float = clampf(1.0 - (pillars / max_p), 0.0, 1.0)
	shader_mat.set_shader_parameter("stress", stress)
	shader_mat.set_shader_parameter("reduced_motion", 1.0 if reduced_motion else 0.0)
	var scol: Color = DeepPalette.seam_color(active_seam)
	shader_mat.set_shader_parameter("seam_tint", Vector3(scol.r, scol.g, scol.b))
	var dwarves: Array = mountain.get("dwarves", [])
	if dwarves.size() > 0:
		var lead: Dictionary = dwarves[maxi(0, foreman_seat) % dwarves.size()]
		var lx: float = (float(lead["x"]) + 0.5) / float(MountainGen.COLS)
		var ly: float = (float(lead["y"]) + 0.5) / float(MountainGen.LAYERS)
		shader_mat.set_shader_parameter("lantern_pos", Vector2(lx, ly))


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, DeepPalette.BG_DEEP, true)
	if mountain.is_empty():
		return

	var pad: float = 6.0
	var sky_h: float = clampf(size.y * 0.14, 42.0, 66.0)
	var inner := Rect2(
		pad,
		pad + sky_h,
		maxf(10.0, size.x - pad * 2.0),
		maxf(10.0, size.y - pad * 2.0 - sky_h)
	)
	var sky_rect := Rect2(pad, pad, inner.size.x, sky_h)
	var cell_w: float = inner.size.x / float(MountainGen.COLS)
	var cell_h: float = inner.size.y / float(MountainGen.LAYERS)
	var grid: Array = mountain.get("grid", [])
	var font: Font = ThemeDB.fallback_font

	# 0. Painted starry night sky, jagged mountain peaks, and wooden mine lift headframe
	_draw_surface_sky(sky_rect, cell_w)

	# 1. Painted geological strata bands with jagged polygon rock boundaries
	_draw_strata_washes(inner, cell_h)

	# 2. Individual cavern tiles
	for y in range(MountainGen.LAYERS):
		for x in range(MountainGen.COLS):
			var tile: Dictionary = grid[y][x]
			var kind: String = String(tile.get("kind", "rock"))
			# Layer-5 Vault spans cols 3 and 4 as one ornate brass gate
			if kind == MountainGen.TILE_VAULT:
				continue

			var cell := Rect2(
				inner.position.x + float(x) * cell_w + 1.5,
				inner.position.y + float(y) * cell_h + 1.5,
				cell_w - 3.0,
				cell_h - 3.0
			)
			var art: Dictionary = cached_tile_art[y][x] if y < cached_tile_art.size() else {}
			var surveyed: bool = bool(tile.get("surveyed", false))

			if not surveyed:
				_draw_unsurveyed_rock(cell, art, font)
				continue

			match kind:
				MountainGen.TILE_DUG:
					_draw_dug_tunnel(cell, tile, x, y)
				MountainGen.TILE_SHORED:
					_draw_shored_arch(cell, tile)
				MountainGen.TILE_ORE:
					_draw_ore_tile(cell, tile, art, y)
				MountainGen.TILE_WATER:
					_draw_water_tile(cell, x)
				MountainGen.TILE_MAGMA:
					_draw_magma_tile(cell, art, x, y)
				MountainGen.TILE_FUNGUS:
					_draw_fungus_tile(cell, art, x)
				_:
					_draw_surveyed_rock(cell, art, y)

			if bool(tile.get("cracked", false)):
				var mid := cell.get_center()
				draw_line(cell.position + Vector2(3, 3), mid + Vector2(-2, 2), DeepPalette.DANGER_CORAL, 1.5)
				draw_line(mid + Vector2(-2, 2), cell.end - Vector2(3, 3), DeepPalette.DANGER_CORAL, 1.5)

	# 3. Ornate Layer-5 Sealed Vault Gate (cols 3..4, Layer 4) with 3 unsealing locks
	var vault_rect := Rect2(
		inner.position.x + 3.0 * cell_w + 1.5,
		inner.position.y + float(MountainGen.LAYERS - 1) * cell_h + 1.5,
		cell_w * 2.0 - 3.0,
		cell_h - 3.0
	)
	_draw_vault_gate(vault_rect, font)

	# 4. Physical dwarves standing in their tunnels with helmets, beards, pickaxes, lantern, moods
	var dwarves: Array = mountain.get("dwarves", [])
	for d in dwarves:
		_draw_dwarf(d, inner, cell_w, cell_h, font)

	# 5. Non-blocking floating callouts over the mountain
	_draw_callouts(inner, cell_w, cell_h, font)

	# 6. Ornate brass frame + sky mountain title (kept clear of top-left engine label)
	var frame_rect := Rect2(pad, pad, maxf(10.0, size.x - pad * 2.0), maxf(10.0, size.y - pad * 2.0))
	draw_line(Vector2(pad, pad + sky_h), Vector2(frame_rect.end.x, pad + sky_h), DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.55), 1.5)
	draw_rect(frame_rect, DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.72), false, 2.0)
	_draw_corner_rivets(frame_rect)

	var header: String = "%s  |  %s  |  Seam: %s" % [
		String(mountain.get("mountain_name", "")),
		String(mountain.get("trait", {}).get("name", "")),
		CardDefs.SEAM_LABEL.get(active_seam, ""),
	]
	draw_string(font, Vector2(pad + 8.0, pad + sky_h - 6.0), header, HORIZONTAL_ALIGNMENT_RIGHT, int(frame_rect.size.x - 16.0), 11, DeepPalette.INK_WARM)


func _draw_surface_sky(sky: Rect2, cell_w: float) -> void:
	# Dusk indigo sky gradient band
	draw_rect(sky, Color("#172038"), true)
	draw_rect(Rect2(sky.position.x, sky.position.y + sky.size.y * 0.45, sky.size.x, sky.size.y * 0.55), Color("#222b44"), true)

	# Distant stars
	for sx in [0.18, 0.34, 0.52, 0.71, 0.86, 0.93]:
		var sy: float = 0.22 + fmod(sx * 7.3, 0.28)
		draw_circle(Vector2(sky.position.x + sky.size.x * sx, sky.position.y + sky.size.y * sy), 1.3, Color("#f1e8d5", 0.75))

	# Painted distant mountain silhouette + snow caps
	var peaks := PackedVector2Array([
		Vector2(sky.position.x, sky.end.y),
		Vector2(sky.position.x + sky.size.x * 0.14, sky.position.y + sky.size.y * 0.25),
		Vector2(sky.position.x + sky.size.x * 0.30, sky.position.y + sky.size.y * 0.58),
		Vector2(sky.position.x + sky.size.x * 0.48, sky.position.y + sky.size.y * 0.14),
		Vector2(sky.position.x + sky.size.x * 0.66, sky.position.y + sky.size.y * 0.52),
		Vector2(sky.position.x + sky.size.x * 0.82, sky.position.y + sky.size.y * 0.22),
		Vector2(sky.end.x, sky.end.y),
	])
	draw_colored_polygon(peaks, Color("#2c293c"))

	# Snow rim on central peak
	var snow := PackedVector2Array([
		Vector2(sky.position.x + sky.size.x * 0.48, sky.position.y + sky.size.y * 0.14),
		Vector2(sky.position.x + sky.size.x * 0.43, sky.position.y + sky.size.y * 0.30),
		Vector2(sky.position.x + sky.size.x * 0.48, sky.position.y + sky.size.y * 0.26),
		Vector2(sky.position.x + sky.size.x * 0.53, sky.position.y + sky.size.y * 0.32),
	])
	draw_colored_polygon(snow, Color("#d8dce6", 0.55))

	# Wooden Mine Lift Headframe & brass pulley wheel over center shaft (cols 3..4)
	var hx: float = sky.position.x + cell_w * 4.0
	var base_y: float = sky.end.y
	var top_y: float = sky.position.y + sky.size.y * 0.22
	var timber: Color = DeepPalette.OAK_BROWN.lightened(0.28)
	draw_line(Vector2(hx - 14.0, base_y), Vector2(hx - 4.0, top_y), timber, 3.0)
	draw_line(Vector2(hx + 14.0, base_y), Vector2(hx + 4.0, top_y), timber, 3.0)
	draw_line(Vector2(hx - 10.0, top_y + 2.0), Vector2(hx + 10.0, top_y + 2.0), timber, 2.5)
	# Spinning pulley wheel
	var wheel_c := Vector2(hx, top_y + 4.0)
	draw_arc(wheel_c, 6.0, 0.0, TAU, 14, DeepPalette.GOLD_BRASS, 1.8)
	var spin: float = 0.0 if reduced_motion else anim_time * 1.4
	draw_line(wheel_c + Vector2(cos(spin), sin(spin)) * 5.0, wheel_c - Vector2(cos(spin), sin(spin)) * 5.0, DeepPalette.GOLD_BRASS, 1.2)
	# Lift cable dropping into the mine
	draw_line(wheel_c, Vector2(hx, base_y), DeepPalette.INK_WARM * Color(1, 1, 1, 0.65), 1.2)


func _draw_strata_washes(inner: Rect2, cell_h: float) -> void:
	if cached_ridges.size() < MountainGen.LAYERS + 1:
		for y in range(MountainGen.LAYERS):
			var band := Rect2(inner.position.x, inner.position.y + float(y) * cell_h, inner.size.x, cell_h)
			draw_rect(band, DeepPalette.STRATA_COLORS[y], true)
		return

	for y in range(MountainGen.LAYERS):
		var top_off: Array = cached_ridges[y]
		var bot_off: Array = cached_ridges[y + 1]
		var poly := PackedVector2Array()
		var top_line := PackedVector2Array()
		for s in range(RIDGE_STEPS + 1):
			var tx: float = inner.position.x + (float(s) / float(RIDGE_STEPS)) * inner.size.x
			var ty: float = inner.position.y + float(y) * cell_h + float(top_off[s]) * cell_h
			poly.append(Vector2(tx, ty))
			top_line.append(Vector2(tx, ty))
		for s in range(RIDGE_STEPS, -1, -1):
			var bx: float = inner.position.x + (float(s) / float(RIDGE_STEPS)) * inner.size.x
			var by: float = inner.position.y + float(y + 1) * cell_h + float(bot_off[s]) * cell_h
			poly.append(Vector2(bx, by))
		draw_colored_polygon(poly, DeepPalette.STRATA_COLORS[y])
		if y > 0:
			draw_polyline(top_line, Color(0.08, 0.07, 0.11, 0.65), 1.5)


func _draw_unsurveyed_rock(cell: Rect2, art: Dictionary, font: Font) -> void:
	draw_rect(cell, Color(0.08, 0.08, 0.12, 0.90), true)
	draw_rect(cell, Color(0.22, 0.21, 0.27, 0.45), false, 1.0)
	var cracks: Array = art.get("cracks", [])
	for c in cracks:
		var p0 := cell.position + Vector2(cell.size.x * float(c["x0"]), cell.size.y * float(c["y0"]))
		var p1 := cell.position + Vector2(cell.size.x * float(c["x1"]), cell.size.y * float(c["y1"]))
		draw_line(p0, p1, Color(0.16, 0.15, 0.20, 0.65), 1.0)
	draw_string(font, cell.get_center() + Vector2(-4, 4), "?", HORIZONTAL_ALIGNMENT_CENTER, -1, 11, Color(0.45, 0.44, 0.50, 0.50))


func _draw_surveyed_rock(cell: Rect2, art: Dictionary, y: int) -> void:
	draw_rect(cell, DeepPalette.STRATA_COLORS[y].lightened(0.04), true)
	var cracks: Array = art.get("cracks", [])
	for c in cracks:
		var p0 := cell.position + Vector2(cell.size.x * float(c["x0"]), cell.size.y * float(c["y0"]))
		var p1 := cell.position + Vector2(cell.size.x * float(c["x1"]), cell.size.y * float(c["y1"]))
		draw_line(p0, p1, Color(0.10, 0.09, 0.13, 0.55), 1.0)
	draw_rect(cell, Color(0.32, 0.29, 0.36, 0.30), false, 1.0)


func _draw_dug_tunnel(cell: Rect2, tile: Dictionary, x: int, y: int) -> void:
	var tunnel_col: Color = Color("#15131c")
	var is_flooded: bool = bool(tile.get("flooded", false))
	var is_quenched: bool = bool(tile.get("quenched", false))
	if is_flooded:
		tunnel_col = Color("#163140")
	elif is_quenched:
		tunnel_col = Color("#1d172b")
	draw_rect(cell, tunnel_col, true)

	# Subtle arched tunnel ceiling shadow
	draw_line(cell.position + Vector2(2, 2), cell.position + Vector2(cell.size.x - 2, 2), Color(0.06, 0.05, 0.09, 0.8), 2.0)

	if is_flooded:
		var wave: float = 0.0 if reduced_motion else sin(anim_time * 2.8 + float(x + y)) * 1.4
		draw_line(
			cell.position + Vector2(3, cell.size.y * 0.72 + wave),
			cell.position + Vector2(cell.size.x - 3, cell.size.y * 0.72 - wave),
			Color(0.38, 0.71, 0.66, 0.45),
			1.2
		)
	elif is_quenched:
		# Glossy Obsidian Glass facets from soaked magma quench!
		var ctr := cell.get_center()
		var shard := PackedVector2Array([
			ctr + Vector2(-5, 2),
			ctr + Vector2(-1, -5),
			ctr + Vector2(5, -1),
			ctr + Vector2(1, 5),
		])
		draw_colored_polygon(shard, Color("#3a2b59"))
		draw_polyline(shard, DeepPalette.TEAL_VEIN * Color(1, 1, 1, 0.75), 1.0)

	var owner_seat: int = int(tile.get("owner_seat", -1))
	if owner_seat >= 0 and owner_seat < DeepPalette.CLAN_COLORS.size():
		var ccol: Color = DeepPalette.CLAN_COLORS[owner_seat]
		ccol.a = 0.48
		draw_rect(cell, ccol, false, 1.5)


func _draw_shored_arch(cell: Rect2, tile: Dictionary) -> void:
	draw_rect(cell, Color("#191514"), true)
	var oak: Color = DeepPalette.OAK_BROWN
	var oak_hi: Color = DeepPalette.OAK_BROWN.lightened(0.18)
	var x0: float = cell.position.x + 3.0
	var x1: float = cell.end.x - 3.0
	var y0: float = cell.position.y + 3.5
	var y1: float = cell.end.y - 2.0
	# Top lintel beam + vertical support posts
	draw_line(Vector2(x0, y0), Vector2(x1, y0), oak, 3.5)
	draw_line(Vector2(x0, y0 - 1.0), Vector2(x1, y0 - 1.0), oak_hi, 1.0)
	draw_line(Vector2(x0 + 2.0, y0), Vector2(x0 + 2.0, y1), oak, 2.8)
	draw_line(Vector2(x1 - 2.0, y0), Vector2(x1 - 2.0, y1), oak, 2.8)
	# Diagonal arch knee braces
	var brace_len: float = minf(cell.size.x, cell.size.y) * 0.28
	draw_line(Vector2(x0 + 2.0, y0 + brace_len), Vector2(x0 + 2.0 + brace_len, y0), oak_hi, 2.0)
	draw_line(Vector2(x1 - 2.0, y0 + brace_len), Vector2(x1 - 2.0 - brace_len, y0), oak_hi, 2.0)
	# Brass rivets at timber joints
	draw_circle(Vector2(x0 + 2.5, y0 + 0.5), 1.5, DeepPalette.GOLD_BRASS)
	draw_circle(Vector2(x1 - 2.5, y0 + 0.5), 1.5, DeepPalette.GOLD_BRASS)
	draw_circle(Vector2(x0 + 2.5, y1 - 3.0), 1.2, DeepPalette.GOLD_BRASS)
	draw_circle(Vector2(x1 - 2.5, y1 - 3.0), 1.2, DeepPalette.GOLD_BRASS)
	var owner_seat: int = int(tile.get("owner_seat", -1))
	if owner_seat >= 0 and owner_seat < DeepPalette.CLAN_COLORS.size():
		var ccol: Color = DeepPalette.CLAN_COLORS[owner_seat]
		ccol.a = 0.35
		draw_rect(cell, ccol, false, 1.0)


func _draw_ore_tile(cell: Rect2, tile: Dictionary, art: Dictionary, y: int) -> void:
	var seam_col: Color = DeepPalette.seam_color(String(tile.get("seam", "gold")))
	draw_rect(cell, DeepPalette.STRATA_COLORS[y].lightened(0.08), true)
	var min_dim: float = minf(cell.size.x, cell.size.y)
	var facets: Array = art.get("ore", [])
	for f in facets:
		var cx: float = cell.position.x + cell.size.x * float(f["nx"])
		var cy: float = cell.position.y + cell.size.y * float(f["ny"])
		var rad: float = maxf(2.4, min_dim * float(f["r"]))
		var poly := PackedVector2Array([
			Vector2(cx, cy - rad),
			Vector2(cx + rad * 0.82, cy),
			Vector2(cx, cy + rad * 0.85),
			Vector2(cx - rad * 0.82, cy),
		])
		draw_colored_polygon(poly, seam_col)
		# Crisp bright specular highlight facet
		var glint: float = 0.55 if reduced_motion else (0.45 + 0.45 * sin(anim_time * 3.4 + float(f["phase"])))
		var hi_col := Color(1.0, 0.98, 0.90, glint)
		draw_line(Vector2(cx, cy - rad * 0.7), Vector2(cx + rad * 0.45, cy - rad * 0.1), hi_col, 1.2)
	draw_rect(cell, seam_col * Color(1, 1, 1, 0.45), false, 1.0)


func _draw_water_tile(cell: Rect2, x: int) -> void:
	draw_rect(cell, Color("#1b3f54"), true)
	draw_rect(Rect2(cell.position, Vector2(cell.size.x, cell.size.y * 0.45)), Color("#235068"), true)
	var wave1: float = 0.0 if reduced_motion else sin(anim_time * 3.0 + float(x) * 1.1) * 2.0
	var wave2: float = 0.0 if reduced_motion else cos(anim_time * 2.4 + float(x) * 0.9) * 1.6
	var y_mid: float = cell.position.y + cell.size.y * 0.45
	var y_low: float = cell.position.y + cell.size.y * 0.72
	draw_line(Vector2(cell.position.x + 3, y_mid + wave1), Vector2(cell.end.x - 3, y_mid - wave1), DeepPalette.TEAL_VEIN, 1.5)
	draw_line(Vector2(cell.position.x + 6, y_low - wave2), Vector2(cell.end.x - 6, y_low + wave2), Color(0.65, 0.90, 0.92, 0.55), 1.1)


func _draw_magma_tile(cell: Rect2, art: Dictionary, x: int, y: int) -> void:
	draw_rect(cell, Color("#3a1717"), true)
	var pulse: float = 0.0 if reduced_motion else sin(anim_time * 3.6 + float(x * 2 + y)) * 0.14
	var bend: float = float(art.get("magma_bend", 0.0)) * cell.size.y
	var p0 := Vector2(cell.position.x + 3.0, cell.get_center().y - bend * 0.5)
	var p1 := cell.get_center() + Vector2(0.0, bend)
	var p2 := Vector2(cell.end.x - 3.0, cell.get_center().y + bend * 0.4)
	# Glowing magma vein channel
	draw_line(p0, p1, Color("#c93d24"), 3.6)
	draw_line(p1, p2, Color("#c93d24"), 3.6)
	draw_line(p0, p1, Color(1.0, 0.65 + pulse, 0.24, 0.95), 1.6)
	draw_line(p1, p2, Color(1.0, 0.65 + pulse, 0.24, 0.95), 1.6)
	var core_r: float = minf(cell.size.x, cell.size.y) * (0.16 + pulse * 0.2)
	draw_circle(p1, core_r, Color("#f2a03d"))


func _draw_fungus_tile(cell: Rect2, art: Dictionary, x: int) -> void:
	draw_rect(cell, Color("#1f2b27"), true)
	var glow_a: float = 0.22 if reduced_motion else (0.18 + 0.08 * sin(anim_time * 2.5 + float(x)))
	draw_circle(cell.get_center(), minf(cell.size.x, cell.size.y) * 0.36, Color(0.58, 0.40, 0.84, glow_a))
	var min_dim: float = minf(cell.size.x, cell.size.y)
	var caps: Array = art.get("fungus", [])
	for idx in range(caps.size()):
		var fc: Dictionary = caps[idx]
		var cx: float = cell.position.x + cell.size.x * float(fc["nx"])
		var cy: float = cell.position.y + cell.size.y * float(fc["ny"])
		var r: float = maxf(2.4, min_dim * float(fc["r"]))
		# Stem
		draw_line(Vector2(cx, cy), Vector2(cx, minf(cell.end.y - 2.0, cy + r * 1.8)), DeepPalette.INK_WARM * Color(1, 1, 1, 0.8), 1.4)
		# Bioluminescent cap (alternate violet and warm amber-glowing spore cap)
		var cap_col: Color = DeepPalette.DREAM_VIOLET if idx != 1 else DeepPalette.HEARTH_AMBER
		draw_circle(Vector2(cx, cy), r, cap_col)
		draw_circle(Vector2(cx - r * 0.25, cy - r * 0.25), maxf(0.8, r * 0.28), Color(1.0, 0.96, 0.88, 0.75))


func _draw_vault_gate(vault_rect: Rect2, font: Font) -> void:
	var is_open: bool = bool(mountain.get("vault_open", false))
	var bg_col: Color = Color("#4d3a1e") if not is_open else Color("#6e5424")
	draw_rect(vault_rect, bg_col, true)

	# Recessed twin bronze vault doors
	var half_w: float = vault_rect.size.x * 0.5
	var left_door := Rect2(vault_rect.position + Vector2(2, 2), Vector2(half_w - 3, vault_rect.size.y - 4))
	var right_door := Rect2(vault_rect.position + Vector2(half_w + 1, 2), Vector2(half_w - 3, vault_rect.size.y - 4))
	draw_rect(left_door, Color("#2f2419"), true)
	draw_rect(right_door, Color("#2f2419"), true)
	draw_rect(vault_rect, DeepPalette.GOLD_BRASS, false, 2.0)
	draw_line(
		Vector2(vault_rect.position.x + half_w, vault_rect.position.y + 2),
		Vector2(vault_rect.position.x + half_w, vault_rect.end.y - 2),
		DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.75),
		1.5
	)

	# 3 distinct brass lock seals that visually unseal 1-by-1 during PHASE_ASSAY!
	var seal_y: float = vault_rect.position.y + vault_rect.size.y * 0.44
	var seal_r: float = clampf(vault_rect.size.y * 0.22, 4.5, 8.5)
	for i in range(3):
		var sx: float = vault_rect.position.x + vault_rect.size.x * (0.22 + float(i) * 0.28)
		var center := Vector2(sx, seal_y)
		var unsealed: bool = (i < assay_reveal_index)
		if unsealed:
			var is_trap: bool = false
			if i < assay_results.size():
				is_trap = bool(assay_results[i].get("tile", {}).get("is_trap", false))
			var glow_col: Color = DeepPalette.DANGER_CORAL if is_trap else DeepPalette.GOLD_BRASS
			draw_circle(center, seal_r + 2.2, Color(glow_col.r, glow_col.g, glow_col.b, 0.30))
			draw_circle(center, seal_r, glow_col)
			# Cracked open lock mark
			draw_line(center + Vector2(-seal_r * 0.5, -seal_r * 0.5), center + Vector2(seal_r * 0.5, seal_r * 0.5), DeepPalette.BG_DEEP, 1.5)
		else:
			draw_circle(center, seal_r, Color("#574325"))
			draw_arc(center, seal_r, 0.0, TAU, 16, DeepPalette.GOLD_BRASS, 1.4)
			# Keyhole dot
			draw_circle(center, maxf(1.5, seal_r * 0.28), DeepPalette.GOLD_BRASS)

	var label_txt: String = "ASSAY %d/3" % assay_reveal_index if current_phase == RulesKernel.PHASE_ASSAY else ("VAULT OPEN" if is_open else "SEALED VAULT")
	draw_string(
		font,
		Vector2(vault_rect.position.x + 4, vault_rect.end.y - 4),
		label_txt,
		HORIZONTAL_ALIGNMENT_CENTER,
		int(vault_rect.size.x - 8),
		9,
		DeepPalette.GOLD_BRASS
	)


func _draw_dwarf(d: Dictionary, inner: Rect2, cell_w: float, cell_h: float, font: Font) -> void:
	var seat: int = int(d["seat"])
	var dx: int = int(d["x"])
	var dy: int = int(d["y"])
	var mood: String = String(d.get("mood", "keen"))
	var center := Vector2(
		inner.position.x + (float(dx) + 0.5) * cell_w,
		inner.position.y + (float(dy) + 0.5) * cell_h
	)
	var bob: float = 0.0 if reduced_motion else sin(anim_time * 3.8 + float(seat) * 1.5) * 1.4
	center.y += bob

	var col: Color = DeepPalette.CLAN_COLORS[seat % DeepPalette.CLAN_COLORS.size()]
	var beard_col: Color = BEARD_COLORS[seat % BEARD_COLORS.size()]

	# Foreman glowing brass lantern halo
	if seat == foreman_seat:
		var pulse_r: float = 14.0 if reduced_motion else (13.5 + sin(anim_time * 4.5) * 1.8)
		draw_circle(center, pulse_r, Color(0.93, 0.75, 0.38, 0.16))
		draw_circle(center, pulse_r * 0.68, Color(0.93, 0.75, 0.38, 0.24))
	else:
		draw_circle(center, 10.0, Color(col.r, col.g, col.b, 0.18))

	# Pickaxe held on right side (oak shaft + crescent steel head)
	var shaft_bot := center + Vector2(4.0, 6.0)
	var shaft_top := center + Vector2(9.0, -5.0)
	draw_line(shaft_bot, shaft_top, DeepPalette.OAK_BROWN, 1.8)
	draw_line(shaft_top + Vector2(-4.0, -1.5), shaft_top + Vector2(3.5, 2.2), DeepPalette.INK_MUTED, 1.8)

	# Cloak body
	draw_rect(Rect2(center + Vector2(-4.5, 1.0), Vector2(9.0, 6.0)), col.darkened(0.32), true)

	# Expressive dwarf beard triangle
	var beard := PackedVector2Array([
		center + Vector2(-3.8, -0.5),
		center + Vector2(3.8, -0.5),
		center + Vector2(0.0, 6.2),
	])
	draw_colored_polygon(beard, beard_col)

	# Clan-colored helmet dome + brim + brass brow band
	draw_circle(center + Vector2(0.0, -3.5), 4.6, col)
	draw_line(center + Vector2(-5.5, -2.0), center + Vector2(5.5, -2.0), col.lightened(0.15), 2.0)
	draw_line(center + Vector2(-3.5, -3.2), center + Vector2(3.5, -3.2), DeepPalette.GOLD_BRASS, 1.2)

	# Foreman hanging brass lantern
	if seat == foreman_seat:
		var lpos := center + Vector2(-8.0, -2.0)
		draw_circle(lpos, 4.5, Color(0.95, 0.80, 0.42, 0.35))
		draw_circle(lpos, 2.3, DeepPalette.GOLD_BRASS)

	# Subtle vector mood icon badge (top-right of dwarf helmet)
	_draw_mood_badge(center + Vector2(8.0, -9.0), mood)

	# Crisp dwarf name tag
	draw_string(font, center + Vector2(-16.0, 15.0), String(d["name"]), HORIZONTAL_ALIGNMENT_CENTER, 32, 9, DeepPalette.INK_WARM)


func _draw_mood_badge(pos: Vector2, mood: String) -> void:
	match mood:
		"tipsy":
			# Amber-violet bubbly aura badge (+2 next dig power)
			draw_circle(pos, 3.6, Color(0.58, 0.40, 0.84, 0.85))
			draw_circle(pos + Vector2(-1.0, -1.0), 1.2, DeepPalette.GOLD_BRASS)
			draw_circle(pos + Vector2(1.4, 0.8), 1.0, DeepPalette.INK_WARM)
		"soaked":
			# Teal water droplet badge (quenches magma!)
			var drop := PackedVector2Array([
				pos + Vector2(0.0, -4.0),
				pos + Vector2(3.0, 1.2),
				pos + Vector2(0.0, 3.4),
				pos + Vector2(-3.0, 1.2),
			])
			draw_colored_polygon(drop, DeepPalette.TEAL_VEIN)
		"singed":
			# Coral-orange flame spark
			var flame := PackedVector2Array([
				pos + Vector2(0.0, -4.2),
				pos + Vector2(2.8, 1.6),
				pos + Vector2(0.0, 3.0),
				pos + Vector2(-2.8, 1.6),
			])
			draw_colored_polygon(flame, Color("#f0783c"))
		"gleeful":
			# Gold 4-point sparkle star
			draw_line(pos + Vector2(-3.5, 0.0), pos + Vector2(3.5, 0.0), DeepPalette.GOLD_BRASS, 1.4)
			draw_line(pos + Vector2(0.0, -3.5), pos + Vector2(0.0, 3.5), DeepPalette.GOLD_BRASS, 1.4)
		"wild":
			# Crimson blast lightning bolt
			draw_line(pos + Vector2(-2.0, -3.5), pos + Vector2(1.5, -0.5), DeepPalette.DANGER_CORAL, 1.6)
			draw_line(pos + Vector2(1.5, -0.5), pos + Vector2(-1.0, 3.5), DeepPalette.DANGER_CORAL, 1.6)
		"steady":
			# Compact brass shield mark
			draw_rect(Rect2(pos + Vector2(-2.4, -2.4), Vector2(4.8, 4.8)), DeepPalette.OAK_BROWN, true)
			draw_rect(Rect2(pos + Vector2(-2.4, -2.4), Vector2(4.8, 4.8)), DeepPalette.GOLD_BRASS, false, 1.0)


func _draw_callouts(inner: Rect2, cell_w: float, cell_h: float, font: Font) -> void:
	for c in callouts:
		var age: float = float(c["age"])
		var dur: float = maxf(0.1, float(c["duration"]))
		var p: float = clampf(age / dur, 0.0, 1.0)
		var alpha: float = 1.0 if reduced_motion else (1.0 - p * p)
		var drift_y: float = 0.0 if reduced_motion else (-24.0 * p)

		var gpos: Vector2 = c["grid_pos"]
		var px: float = inner.position.x + (gpos.x + 0.5) * cell_w
		var py: float = inner.position.y + (gpos.y + 0.25) * cell_h + drift_y
		var txt: String = String(c["text"])
		var est_w: float = maxf(54.0, float(txt.length()) * 6.8 + 12.0)
		var pill_x: float = clampf(px - est_w * 0.5, inner.position.x + 4.0, inner.end.x - est_w - 4.0)
		var pill_y: float = clampf(py - 10.0, inner.position.y + 4.0, inner.end.y - 22.0)
		var pill := Rect2(pill_x, pill_y, est_w, 18.0)

		var col: Color = c["color"]
		draw_rect(pill, Color(0.08, 0.07, 0.12, 0.88 * alpha), true)
		draw_rect(pill, Color(col.r, col.g, col.b, 0.90 * alpha), false, 1.3)
		draw_string(
			font,
			Vector2(pill.position.x + 4.0, pill.position.y + 13.0),
			txt,
			HORIZONTAL_ALIGNMENT_CENTER,
			int(pill.size.x - 8.0),
			10,
			Color(col.r, col.g, col.b, alpha)
		)


func _draw_corner_rivets(r: Rect2) -> void:
	var c := DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.85)
	for pt in [
		r.position + Vector2(3, 3),
		Vector2(r.end.x - 3, r.position.y + 3),
		Vector2(r.position.x + 3, r.end.y - 3),
		r.end - Vector2(3, 3),
	]:
		draw_circle(pt, 2.0, c)
