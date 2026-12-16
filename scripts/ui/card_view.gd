class_name CardView
extends Control

## Tactile illustrated playing card for Deep Claim.
## Pure physical cards: bare name, hand-drawn vector emblem (zero missing emoji glyphs),
## 3 exact states (face_down, locked, face_up), Bower crowns, Rank-6 Boulder warning,
## Disney spring lift/settle, fanned tilt, and reduced_motion support.

signal card_tapped(uid: int)

const SPRING_STIFFNESS: float = 280.0
const SPRING_DAMPING: float = 22.0

var card_data: Dictionary = {}
var active_seam: String = "gold"
var selected: bool = false
var reduced_motion: bool = false
var tilt_deg: float = 0.0
var lift_px: float = 0.0
var target_lift_px: float = 0.0
var lift_vel: float = 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(62, 94)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)


func setup(card: Dictionary, seam: String, is_selected: bool, reduce_motion: bool) -> void:
	card_data = card
	active_seam = seam
	selected = is_selected
	reduced_motion = reduce_motion
	target_lift_px = -18.0 if selected else 0.0
	if reduced_motion:
		lift_px = target_lift_px
		lift_vel = 0.0
	_apply_fan_rotation()
	queue_redraw()


func set_fan_tilt(deg: float) -> void:
	tilt_deg = deg
	_apply_fan_rotation()


func _apply_fan_rotation() -> void:
	pivot_offset = Vector2(size.x * 0.5, size.y)
	rotation_degrees = 0.0 if (reduced_motion or selected) else tilt_deg


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_apply_fan_rotation()


func _process(delta: float) -> void:
	if reduced_motion:
		if lift_px != target_lift_px:
			lift_px = target_lift_px
			lift_vel = 0.0
			queue_redraw()
		return
	var dt: float = minf(delta, 0.05)
	var diff: float = target_lift_px - lift_px
	if absf(diff) > 0.15 or absf(lift_vel) > 0.5:
		var accel: float = diff * SPRING_STIFFNESS - lift_vel * SPRING_DAMPING
		lift_vel += accel * dt
		lift_px += lift_vel * dt
		queue_redraw()
	elif lift_px != target_lift_px:
		lift_px = target_lift_px
		lift_vel = 0.0
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_emit_if_unlocked()
		accept_event()
	elif event is InputEventScreenTouch and event.pressed:
		_emit_if_unlocked()
		accept_event()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ENTER or event.keycode == KEY_SPACE:
			_emit_if_unlocked()
			accept_event()


func _emit_if_unlocked() -> void:
	if String(card_data.get("face", "face_up")) != "locked":
		card_tapped.emit(int(card_data.get("uid", -1)))


func _draw() -> void:
	var r := Rect2(Vector2(0.0, lift_px), size)
	var face: String = String(card_data.get("face", "face_up"))
	var font: Font = ThemeDB.fallback_font

	# Grounded table drop shadow
	draw_rect(Rect2(r.position + Vector2(3.0, 4.0), r.size), Color(0.02, 0.02, 0.04, 0.58), true)

	if face == "face_down":
		draw_rect(r, Color("#242032"), true)
		draw_rect(r, DeepPalette.GOLD_BRASS, false, 2.0)
		draw_rect(r.grow(-5.0), DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.35), false, 1.0)
		_draw_diamond(r.get_center(), 12.0, DeepPalette.GOLD_BRASS)
		return

	var tier: int = int(card_data.get("tier", 0))
	var rank: int = int(card_data.get("rank", 1))
	var is_right: bool = CardDefs.is_right_bower(card_data, active_seam)
	var is_left: bool = CardDefs.is_left_bower(card_data, active_seam)
	var is_rocket: bool = bool(card_data.get("is_rocket", false))
	var is_trap: bool = bool(card_data.get("is_trap", false))

	var border_col: Color = DeepPalette.GOLD_BRASS if selected else DeepPalette.tier_color(tier)
	var seam_col: Color = DeepPalette.seam_color(String(card_data.get("seam", "gold")))
	if is_rocket:
		seam_col = DeepPalette.DANGER_CORAL
	elif is_trap:
		seam_col = Color("#7ec472")

	# Warm storybook card body (never muddy black)
	var body_col: Color = Color("#2b2638")
	if selected:
		body_col = Color("#3a3248")
	elif is_right:
		body_col = Color("#3d3221")
	elif is_left:
		body_col = Color("#1f3538")
	elif is_rocket:
		body_col = Color("#3e2024")
	elif face == "locked":
		body_col = body_col.darkened(0.35)

	draw_rect(r, body_col, true)
	# Subtle painted inner medallion behind artwork
	var inner_pad := Rect2(r.position + Vector2(4.0, 20.0), Vector2(r.size.x - 8.0, r.size.y - 46.0))
	draw_rect(inner_pad, body_col.darkened(0.22), true)
	draw_rect(inner_pad, Color(seam_col.r, seam_col.g, seam_col.b, 0.28), false, 1.0)

	# Outer brass/tier rim + selection halo
	if selected:
		draw_rect(r.grow(1.5), Color(DeepPalette.GOLD_BRASS.r, DeepPalette.GOLD_BRASS.g, DeepPalette.GOLD_BRASS.b, 0.32), false, 3.0)
	draw_rect(r, border_col, false, 2.5 if selected else 1.8)

	# Top header: Bower ribbon OR Seam badge + Power shield
	var pwr: int = CardDefs.card_power(card_data, active_seam)
	if is_right:
		draw_rect(Rect2(r.position + Vector2(2.0, 2.0), Vector2(r.size.x - 4.0, 15.0)), DeepPalette.GOLD_BRASS, true)
		draw_string(font, r.position + Vector2(3.0, 13.0), "RIGHT 20", HORIZONTAL_ALIGNMENT_CENTER, int(r.size.x - 6.0), 9, DeepPalette.BG_DEEP)
	elif is_left:
		draw_rect(Rect2(r.position + Vector2(2.0, 2.0), Vector2(r.size.x - 4.0, 15.0)), DeepPalette.TEAL_VEIN, true)
		draw_string(font, r.position + Vector2(3.0, 13.0), "LEFT 18", HORIZONTAL_ALIGNMENT_CENTER, int(r.size.x - 6.0), 9, DeepPalette.BG_DEEP)
	else:
		# Seam color tag top-left
		var tag_rect := Rect2(r.position + Vector2(4.0, 4.0), Vector2(18.0, 13.0))
		draw_rect(tag_rect, Color(seam_col.r, seam_col.g, seam_col.b, 0.28), true)
		draw_rect(tag_rect, seam_col, false, 1.0)
		var tag_txt: String = String(card_data.get("symbol", "G")).substr(0, 2)
		draw_string(font, tag_rect.position + Vector2(1.0, 10.5), tag_txt, HORIZONTAL_ALIGNMENT_CENTER, 16, 9, seam_col.lightened(0.25))

		# Power shield top-right
		var pwr_rect := Rect2(r.position + Vector2(r.size.x - 24.0, 4.0), Vector2(20.0, 13.0))
		draw_rect(pwr_rect, Color("#17141f"), true)
		draw_rect(pwr_rect, DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.6), false, 1.0)
		draw_string(font, pwr_rect.position + Vector2(0.0, 10.5), str(pwr), HORIZONTAL_ALIGNMENT_CENTER, 20, 10, DeepPalette.INK_WARM)

	# Center hand-drawn vector card artwork
	var art_center: Vector2 = inner_pad.get_center()
	_draw_card_art(art_center, minf(inner_pad.size.x, inner_pad.size.y) * 0.42, rank, seam_col, is_rocket, is_trap, is_right or is_left)

	# Rank-6 Heavy Boulder collapse hazard badge
	if rank == 6 and not is_rocket and not is_trap:
		var warn := Rect2(r.position + Vector2(r.size.x - 16.0, inner_pad.position.y + 2.0), Vector2(12.0, 12.0))
		draw_rect(warn, DeepPalette.DANGER_CRIMSON, true)
		draw_rect(warn, DeepPalette.DANGER_CORAL, false, 1.0)
		draw_string(font, warn.position + Vector2(1.0, 10.0), "!", HORIZONTAL_ALIGNMENT_CENTER, 10, 10, DeepPalette.INK_WARM)

	# Footer: bare card name + Slag weight bar
	var short_name: String = String(card_data.get("short", "Card"))
	draw_string(font, r.position + Vector2(4.0, r.size.y - 16.0), short_name, HORIZONTAL_ALIGNMENT_CENTER, int(r.size.x - 8.0), 10, DeepPalette.INK_WARM)
	var slag_val: int = int(card_data.get("slag", 0))
	var slag_col: Color = DeepPalette.DANGER_CORAL if slag_val >= 8 else DeepPalette.INK_MUTED
	draw_string(font, r.position + Vector2(4.0, r.size.y - 5.0), "Slag %d" % slag_val, HORIZONTAL_ALIGNMENT_CENTER, int(r.size.x - 8.0), 9, slag_col)

	if has_focus():
		draw_rect(r.grow(2.0), DeepPalette.TEAL_VEIN, false, 2.0)


func _draw_card_art(c: Vector2, rad: float, rank: int, col: Color, is_rocket: bool, is_trap: bool, is_bower: bool) -> void:
	if is_rocket:
		# Blazing Magma Drill cone + ember halo
		draw_circle(c, rad * 1.05, Color(0.95, 0.42, 0.24, 0.25))
		var cone := PackedVector2Array([
			c + Vector2(0, -rad), c + Vector2(rad * 0.72, rad * 0.65), c + Vector2(-rad * 0.72, rad * 0.65)
		])
		draw_colored_polygon(cone, Color("#e86a38"))
		draw_line(c + Vector2(-rad * 0.4, -rad * 0.1), c + Vector2(rad * 0.4, -rad * 0.1), DeepPalette.GOLD_BRASS, 2.0)
		draw_line(c + Vector2(-rad * 0.55, rad * 0.28), c + Vector2(rad * 0.55, rad * 0.28), DeepPalette.GOLD_BRASS, 2.0)
		return
	if is_trap:
		# Swirling methane gas cloud
		draw_circle(c + Vector2(-rad * 0.35, 2.0), rad * 0.55, Color(0.45, 0.72, 0.42, 0.7))
		draw_circle(c + Vector2(rad * 0.35, 2.0), rad * 0.50, Color(0.45, 0.72, 0.42, 0.7))
		draw_circle(c + Vector2(0.0, -rad * 0.3), rad * 0.58, Color(0.56, 0.84, 0.50, 0.85))
		draw_circle(c + Vector2(-3.0, -2.0), 2.0, DeepPalette.BG_DEEP)
		draw_circle(c + Vector2(3.0, -2.0), 2.0, DeepPalette.BG_DEEP)
		return

	match rank:
		1:
			# Pickaxe
			draw_line(c + Vector2(-rad * 0.75, rad * 0.75), c + Vector2(rad * 0.6, -rad * 0.6), DeepPalette.OAK_BROWN.lightened(0.25), 3.0)
			var head := PackedVector2Array([
				c + Vector2(-rad * 0.25, -rad * 0.85),
				c + Vector2(rad * 0.85, -rad * 0.25),
				c + Vector2(rad * 0.55, rad * 0.05),
				c + Vector2(-rad * 0.05, -rad * 0.55),
			])
			draw_colored_polygon(head, col.lightened(0.15))
		2:
			# Minecart piled with seam ore
			draw_circle(c + Vector2(0, -rad * 0.22), rad * 0.42, col)
			draw_rect(Rect2(c + Vector2(-rad * 0.78, -rad * 0.1), Vector2(rad * 1.56, rad * 0.65)), DeepPalette.OAK_BROWN.lightened(0.15), true)
			draw_rect(Rect2(c + Vector2(-rad * 0.78, -rad * 0.1), Vector2(rad * 1.56, rad * 0.65)), DeepPalette.GOLD_BRASS, false, 1.3)
			draw_circle(c + Vector2(-rad * 0.45, rad * 0.68), rad * 0.24, DeepPalette.INK_MUTED)
			draw_circle(c + Vector2(rad * 0.45, rad * 0.68), rad * 0.24, DeepPalette.INK_MUTED)
		3:
			# Timber Brace Arch
			var wood: Color = DeepPalette.OAK_BROWN.lightened(0.25)
			draw_rect(Rect2(c + Vector2(-rad * 0.85, -rad * 0.75), Vector2(rad * 1.7, rad * 0.35)), wood, true)
			draw_rect(Rect2(c + Vector2(-rad * 0.72, -rad * 0.45), Vector2(rad * 0.32, rad * 1.25)), wood, true)
			draw_rect(Rect2(c + Vector2(rad * 0.40, -rad * 0.45), Vector2(rad * 0.32, rad * 1.25)), wood, true)
			draw_circle(c + Vector2(-rad * 0.56, -rad * 0.58), 2.2, col)
			draw_circle(c + Vector2(rad * 0.56, -rad * 0.58), 2.2, col)
		4:
			# Sparkling Faceted Ore Vein
			_draw_diamond(c + Vector2(-rad * 0.25, 0.0), rad * 0.68, col)
			_draw_diamond(c + Vector2(rad * 0.35, -rad * 0.2), rad * 0.48, col.lightened(0.25))
		5:
			# Glowing Smelter Furnace
			draw_rect(Rect2(c + Vector2(-rad * 0.72, -rad * 0.55), Vector2(rad * 1.44, rad * 1.3)), Color("#4a4252"), true)
			draw_rect(Rect2(c + Vector2(-rad * 0.72, -rad * 0.55), Vector2(rad * 1.44, rad * 1.3)), col, false, 1.5)
			draw_circle(c + Vector2(0, rad * 0.15), rad * 0.42, Color("#f29d38"))
			draw_circle(c + Vector2(0, rad * 0.18), rad * 0.22, Color("#fff0a8"))
		6:
			# Heavy Cracked Boulder
			var rock := PackedVector2Array([
				c + Vector2(-rad * 0.8, rad * 0.35), c + Vector2(-rad * 0.5, -rad * 0.72),
				c + Vector2(rad * 0.35, -rad * 0.78), c + Vector2(rad * 0.85, -rad * 0.1),
				c + Vector2(rad * 0.6, rad * 0.72), c + Vector2(-rad * 0.45, rad * 0.75),
			])
			draw_colored_polygon(rock, Color("#5b5466"))
			draw_line(c + Vector2(-rad * 0.2, -rad * 0.55), c + Vector2(rad * 0.15, rad * 0.1), DeepPalette.DANGER_CORAL, 1.8)
			draw_line(c + Vector2(rad * 0.15, rad * 0.1), c + Vector2(-rad * 0.1, rad * 0.55), DeepPalette.DANGER_CORAL, 1.5)
		_:
			# Rank 7: Master Dwarf with Crown!
			if is_bower:
				draw_circle(c, rad * 1.05, Color(col.r, col.g, col.b, 0.25))
			# Helmet
			draw_circle(c + Vector2(0, -rad * 0.28), rad * 0.55, col)
			# Face
			draw_circle(c + Vector2(0, rad * 0.04), rad * 0.35, Color("#f0cfb0"))
			# Bushy beard
			var beard := PackedVector2Array([
				c + Vector2(-rad * 0.45, rad * 0.1), c + Vector2(rad * 0.45, rad * 0.1),
				c + Vector2(0.0, rad * 0.92),
			])
			draw_colored_polygon(beard, DeepPalette.INK_WARM)
			# Brass Crown
			var crown := PackedVector2Array([
				c + Vector2(-rad * 0.45, -rad * 0.65), c + Vector2(-rad * 0.3, -rad * 1.0),
				c + Vector2(0.0, -rad * 0.75), c + Vector2(rad * 0.3, -rad * 1.0),
				c + Vector2(rad * 0.45, -rad * 0.65),
			])
			draw_colored_polygon(crown, DeepPalette.GOLD_BRASS)


func _draw_diamond(c: Vector2, rad: float, col: Color) -> void:
	var pts := PackedVector2Array([
		c + Vector2(0.0, -rad), c + Vector2(rad * 0.72, 0.0),
		c + Vector2(0.0, rad), c + Vector2(-rad * 0.72, 0.0),
	])
	draw_colored_polygon(pts, col)
	draw_line(c + Vector2(0.0, -rad * 0.7), c + Vector2(rad * 0.42, 0.0), col.lightened(0.4), 1.2)
