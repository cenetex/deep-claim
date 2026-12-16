class_name MountainDiorama
extends Control

## Painted 5-layer Dwarf Fortress-lite subterranean cutaway diorama.
## Clarity = certainty: prospected tiles render crisp; unsurveyed rock stays dim with '?'.
## Uses unified lantern shader (shaders/lantern_diorama.gdshader) instead of particle slop.

var mountain: Dictionary = {}
var active_seam: String = "gold"
var foreman_seat: int = -1
var reduced_motion: bool = false
var anim_time: float = 0.0
var shader_mat: ShaderMaterial


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(320, 210)
	var sh := load("res://shaders/lantern_diorama.gdshader") as Shader
	if sh:
		shader_mat = ShaderMaterial.new()
		shader_mat.shader = sh
		material = shader_mat


func set_state(new_mountain: Dictionary, seam: String, foreman: int, reduce_motion: bool) -> void:
	mountain = new_mountain
	active_seam = seam
	foreman_seat = foreman
	reduced_motion = reduce_motion
	_sync_shader()
	queue_redraw()


func _process(delta: float) -> void:
	if reduced_motion:
		return
	anim_time += delta
	queue_redraw()


func _sync_shader() -> void:
	if shader_mat == null or mountain.is_empty():
		return
	var pillars: float = float(mountain.get("pillars", 12))
	var max_p: float = maxf(1.0, float(mountain.get("max_pillars", 12)))
	var stress: float = clampf(1.0 - (pillars / max_p), 0.0, 1.0)
	shader_mat.set_shader_parameter("stress", stress)
	shader_mat.set_shader_parameter("reduced_motion", 1.0 if reduced_motion else 0.0)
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

	var pad: float = 8.0
	var inner := Rect2(pad, pad, maxf(10.0, size.x - pad * 2.0), maxf(10.0, size.y - pad * 2.0))
	var cell_w: float = inner.size.x / float(MountainGen.COLS)
	var cell_h: float = inner.size.y / float(MountainGen.LAYERS)
	var grid: Array = mountain.get("grid", [])
	var font: Font = ThemeDB.fallback_font

	# 1. Draw painted earth strata bands & each cavern tile
	for y in range(MountainGen.LAYERS):
		var band_rect := Rect2(inner.position.x, inner.position.y + y * cell_h, inner.size.x, cell_h)
		draw_rect(band_rect, DeepPalette.STRATA_COLORS[y], true)

		for x in range(MountainGen.COLS):
			var tile: Dictionary = grid[y][x]
			var cell := Rect2(inner.position.x + x * cell_w + 1.5, inner.position.y + y * cell_h + 1.5, cell_w - 3.0, cell_h - 3.0)
			var surveyed: bool = bool(tile.get("surveyed", false))
			var kind: String = String(tile.get("kind", "rock"))

			if not surveyed:
				# Clarity = certainty: unprospected rock is dim charcoal with subtle '?'
				draw_rect(cell, Color(0.09, 0.09, 0.13, 0.92), true)
				draw_rect(cell, Color(0.22, 0.21, 0.27, 0.5), false, 1.0)
				draw_string(font, cell.get_center() + Vector2(-4, 5), "?", HORIZONTAL_ALIGNMENT_CENTER, -1, 12, Color(0.45, 0.44, 0.50, 0.55))
				continue

			match kind:
				MountainGen.TILE_DUG:
					var tunnel_col: Color = Color("#16141e")
					if bool(tile.get("flooded", false)):
						tunnel_col = Color("#173342")
					draw_rect(cell, tunnel_col, true)
					var owner_seat: int = int(tile.get("owner_seat", -1))
					if owner_seat >= 0 and owner_seat < DeepPalette.CLAN_COLORS.size():
						var ccol: Color = DeepPalette.CLAN_COLORS[owner_seat]
						ccol.a = 0.45
						draw_rect(cell, ccol, false, 1.5)
				MountainGen.TILE_SHORED:
					draw_rect(cell, Color("#1b1716"), true)
					# Painted oak timber beams holding the roof
					draw_line(cell.position + Vector2(3, 3), cell.position + Vector2(cell.size.x - 3, 3), DeepPalette.OAK_BROWN, 3.0)
					draw_line(cell.position + Vector2(5, 3), cell.position + Vector2(5, cell.size.y - 2), DeepPalette.OAK_BROWN, 2.5)
					draw_line(cell.position + Vector2(cell.size.x - 5, 3), cell.position + Vector2(cell.size.x - 5, cell.size.y - 2), DeepPalette.OAK_BROWN, 2.5)
				MountainGen.TILE_ORE:
					var seam_col: Color = DeepPalette.seam_color(String(tile.get("seam", "gold")))
					draw_rect(cell, DeepPalette.STRATA_COLORS[y].lightened(0.08), true)
					draw_circle(cell.get_center() + Vector2(-4, -2), 3.2, seam_col)
					draw_circle(cell.get_center() + Vector2(5, 3), 2.5, seam_col.lightened(0.2))
					draw_rect(cell, seam_col * Color(1, 1, 1, 0.5), false, 1.0)
				MountainGen.TILE_WATER:
					draw_rect(cell, Color("#1f4559"), true)
					var wave: float = 0.0 if reduced_motion else sin(anim_time * 3.0 + float(x)) * 2.0
					draw_line(cell.position + Vector2(4, cell.size.y * 0.5 + wave), cell.position + Vector2(cell.size.x - 4, cell.size.y * 0.5 - wave), DeepPalette.TEAL_VEIN, 1.5)
				MountainGen.TILE_MAGMA:
					draw_rect(cell, Color("#4a1e1b"), true)
					draw_circle(cell.get_center(), minf(cell.size.x, cell.size.y) * 0.24, Color("#e86a38"))
				MountainGen.TILE_FUNGUS:
					draw_rect(cell, Color("#213029"), true)
					draw_circle(cell.get_center() + Vector2(0, -2), 4.0, DeepPalette.DREAM_VIOLET)
					draw_line(cell.get_center() + Vector2(0, 1), cell.get_center() + Vector2(0, 6), DeepPalette.INK_WARM, 1.5)
				MountainGen.TILE_VAULT:
					var open: bool = bool(mountain.get("vault_open", false))
					var vcol: Color = DeepPalette.GOLD_BRASS if open else Color("#4a3a22")
					draw_rect(cell, vcol, true)
					draw_rect(cell, DeepPalette.GOLD_BRASS, false, 2.0)
					var vtxt: String = "OPEN" if open else "VAULT"
					draw_string(font, cell.position + Vector2(4, cell.size.y * 0.62), vtxt, HORIZONTAL_ALIGNMENT_LEFT, int(cell.size.x - 6), 10, DeepPalette.BG_DEEP if open else DeepPalette.GOLD_BRASS)
				_:
					draw_rect(cell, DeepPalette.STRATA_COLORS[y].lightened(0.03), true)
					draw_rect(cell, Color(0.32, 0.29, 0.36, 0.35), false, 1.0)

			if bool(tile.get("cracked", false)):
				draw_line(cell.position + Vector2(2, 2), cell.end - Vector2(2, 2), DeepPalette.DANGER_CORAL, 1.5)

	# 2. Draw physical dwarves standing in their tunnels with lantern glow
	var dwarves: Array = mountain.get("dwarves", [])
	for d in dwarves:
		var seat: int = int(d["seat"])
		var dx: int = int(d["x"])
		var dy: int = int(d["y"])
		var center := Vector2(inner.position.x + (float(dx) + 0.5) * cell_w, inner.position.y + (float(dy) + 0.5) * cell_h)
		var bob: float = 0.0 if reduced_motion else sin(anim_time * 4.0 + float(seat) * 1.4) * 1.5
		center.y += bob

		var col: Color = DeepPalette.CLAN_COLORS[seat % DeepPalette.CLAN_COLORS.size()]
		# Lantern aura
		draw_circle(center, 11.0, Color(col.r, col.g, col.b, 0.22))
		# Dwarf helmet + cloak silhouette
		draw_circle(center + Vector2(0, -3), 5.0, col)
		draw_rect(Rect2(center + Vector2(-4.5, 1), Vector2(9, 6)), col.darkened(0.25), true)
		# Foreman gold lantern dot
		if seat == foreman_seat:
			draw_circle(center + Vector2(6, -5), 3.0, DeepPalette.GOLD_BRASS)
		draw_string(font, center + Vector2(-14, 15), String(d["name"]), HORIZONTAL_ALIGNMENT_LEFT, 48, 9, DeepPalette.INK_WARM)

	# 3. Brass frame with corner ticks (Crownless2 signature)
	draw_rect(inner, DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.55), false, 1.5)
	var header: String = "%s  •  %s  •  Seam: %s %s" % [
		String(mountain.get("mountain_name", "")),
		String(mountain.get("trait", {}).get("name", "")),
		CardDefs.SEAM_SYMBOL.get(active_seam, ""),
		CardDefs.SEAM_LABEL.get(active_seam, ""),
	]
	draw_string(font, inner.position + Vector2(6, 12), header, HORIZONTAL_ALIGNMENT_LEFT, int(inner.size.x - 12), 11, DeepPalette.INK_WARM)
