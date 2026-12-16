class_name CardView
extends Control

## Pure tactile card node (COMMANDMENTS #29, #31, #32):
## - Bare name + clear canonical symbol, zero metadata clutter.
## - Three exact states: face_down, locked, face_up.
## - Unified tap grammar: tap to select/deselect; zero sticky touch hover.
## - Warm stitched parchment/slate framing, Bower crests, Boulder danger icon,
##   fanned tilt angle, and smooth Disney spring lift/settle (respects reduced_motion).

signal card_tapped(uid: int)

const SPRING_STIFFNESS: float = 290.0
const SPRING_DAMPING: float = 21.0

var card_data: Dictionary = {}
var active_seam: String = "gold"
var selected: bool = false
var reduced_motion: bool = false
var tilt_deg: float = 0.0
var lift_px: float = 0.0
var lift_vel: float = 0.0
var target_lift_px: float = 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(62, 92)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)


func setup(card: Dictionary, seam: String, is_selected: bool, reduce_motion: bool, fan_tilt_deg: float = 0.0) -> void:
	card_data = card
	active_seam = seam
	selected = is_selected
	reduced_motion = reduce_motion
	tilt_deg = fan_tilt_deg
	target_lift_px = -15.0 if selected else 0.0
	if reduced_motion:
		lift_px = target_lift_px
		lift_vel = 0.0
	else:
		# Subtle tactile kick on lift/settle transition
		lift_vel = -55.0 if selected else 25.0
	_apply_tilt()
	queue_redraw()


func set_fan_tilt(fan_tilt_deg: float) -> void:
	tilt_deg = fan_tilt_deg
	_apply_tilt()


func _apply_tilt() -> void:
	pivot_offset = Vector2(size.x * 0.5, size.y)
	rotation_degrees = 0.0 if (selected or reduced_motion) else tilt_deg


func _process(delta: float) -> void:
	if reduced_motion:
		return
	var diff: float = target_lift_px - lift_px
	if absf(diff) > 0.15 or absf(lift_vel) > 0.5:
		var dt: float = minf(delta, 0.05)
		var accel: float = diff * SPRING_STIFFNESS - lift_vel * SPRING_DAMPING
		lift_vel += accel * dt
		lift_px += lift_vel * dt
		queue_redraw()
	elif lift_px != target_lift_px:
		lift_px = target_lift_px
		lift_vel = 0.0
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if String(card_data.get("face", "face_up")) == "locked":
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		card_tapped.emit(int(card_data.get("uid", -1)))
		accept_event()
	elif event is InputEventScreenTouch and event.pressed:
		card_tapped.emit(int(card_data.get("uid", -1)))
		accept_event()
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ENTER or event.keycode == KEY_SPACE:
			card_tapped.emit(int(card_data.get("uid", -1)))
			accept_event()


func _draw() -> void:
	var r := Rect2(Vector2(0.0, lift_px), size)
	var face: String = String(card_data.get("face", "face_up"))
	var font: Font = ThemeDB.fallback_font

	# Grounded drop shadow
	var shadow_off := Vector2(2.0, 4.0 - lift_px * 0.18)
	draw_rect(Rect2(r.position + shadow_off, r.size), Color(0.02, 0.02, 0.04, 0.48), true)

	if face == "face_down":
		draw_rect(r, DeepPalette.PANEL_SLATE, true)
		_draw_stitched_trim(r.grow(-4.0), DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.45))
		draw_rect(r, DeepPalette.GOLD_BRASS, false, 1.5)
		draw_circle(r.get_center(), 11.0, Color(0.93, 0.75, 0.38, 0.18))
		draw_string(font, r.get_center() + Vector2(-5, 5), "◈", HORIZONTAL_ALIGNMENT_CENTER, -1, 16, DeepPalette.GOLD_BRASS)
		return

	var tier: int = int(card_data.get("tier", 0))
	var is_right: bool = CardDefs.is_right_bower(card_data, active_seam)
	var is_left: bool = CardDefs.is_left_bower(card_data, active_seam)
	var is_boulder: bool = (card_data.get("kind", "") == "seam" and int(card_data.get("rank", 0)) == 6)
	var border_col: Color = DeepPalette.GOLD_BRASS if (selected or is_right) else (DeepPalette.TEAL_VEIN if is_left else DeepPalette.tier_color(tier))
	var seam_col: Color = DeepPalette.seam_color(String(card_data.get("seam", "gold")))
	if card_data.get("is_rocket", false):
		seam_col = DeepPalette.DANGER_CORAL
	elif card_data.get("is_trap", false):
		seam_col = DeepPalette.DANGER_CRIMSON

	# Warm stitched slate/parchment card body
	var bg: Color = Color("#201d28") if not selected else Color("#2b2636")
	var inner_wash: Color = Color("#28232d") if not selected else Color("#332c3a")
	if face == "locked":
		bg = bg.darkened(0.35)
		inner_wash = inner_wash.darkened(0.35)

	draw_rect(r, bg, true)
	var inner_r := r.grow(-3.0)
	draw_rect(inner_r, inner_wash, true)
	_draw_stitched_trim(r.grow(-4.5), DeepPalette.INK_WARM * Color(1, 1, 1, 0.18))

	# Outer border + accessible keyboard focus ring
	draw_rect(r, border_col, false, 2.5 if selected else 1.5)
	if has_focus():
		draw_rect(r.grow(1.5), DeepPalette.INK_WARM, false, 1.5)

	var pwr: int = CardDefs.card_power(card_data, active_seam)
	var sym: String = String(card_data.get("symbol", "◈"))

	# Top header: Bower crest OR crisp corner rank pip + power
	if is_right:
		var crest := Rect2(r.position + Vector2(2, 2), Vector2(r.size.x - 4, 15))
		draw_rect(crest, DeepPalette.GOLD_BRASS, true)
		draw_string(font, r.position + Vector2(4, 13), "★ RIGHT", HORIZONTAL_ALIGNMENT_CENTER, int(r.size.x - 8), 9, DeepPalette.BG_DEEP)
	elif is_left:
		var crest := Rect2(r.position + Vector2(2, 2), Vector2(r.size.x - 4, 15))
		draw_rect(crest, DeepPalette.TEAL_VEIN, true)
		draw_string(font, r.position + Vector2(4, 13), "★ LEFT", HORIZONTAL_ALIGNMENT_CENTER, int(r.size.x - 8), 9, DeepPalette.BG_DEEP)
	else:
		# Top-left corner pip (symbol + rank) for fanned overlap clarity
		var rank_val: int = int(card_data.get("rank", 0))
		var pip_txt: String = sym if rank_val <= 0 or rank_val >= 8 else "%s%d" % [sym, rank_val]
		draw_string(font, r.position + Vector2(5, 15), pip_txt, HORIZONTAL_ALIGNMENT_LEFT, 34, 11, seam_col)
		# Top-right computed power badge
		draw_string(font, r.position + Vector2(r.size.x - 24, 15), str(pwr), HORIZONTAL_ALIGNMENT_RIGHT, 19, 11, DeepPalette.INK_WARM)

	# Boulder Rank-6 danger indicator (Big-Two 2x collapse risk unmistakable!)
	if is_boulder:
		var warn_rect := Rect2(r.position + Vector2(r.size.x - 20, 19), Vector2(16, 14))
		draw_rect(warn_rect, DeepPalette.DANGER_CRIMSON, true)
		draw_rect(warn_rect, DeepPalette.DANGER_CORAL, false, 1.0)
		draw_string(font, warn_rect.position + Vector2(1, 11), "⚠", HORIZONTAL_ALIGNMENT_CENTER, 14, 10, DeepPalette.INK_WARM)

	# Center canonical emblem with soft painted medallion
	var ctr := r.get_center() + Vector2(0, -1)
	draw_circle(ctr, 13.0, Color(seam_col.r, seam_col.g, seam_col.b, 0.14))
	draw_string(font, ctr + Vector2(-9, 7), sym, HORIZONTAL_ALIGNMENT_CENTER, 20, 22, seam_col)

	# Bare item name at bottom + Slag cost + corner power pip
	var short_name: String = String(card_data.get("short", "Card"))
	draw_string(font, r.position + Vector2(5, r.size.y - 18), short_name, HORIZONTAL_ALIGNMENT_LEFT, int(r.size.x - 10), 10, DeepPalette.INK_WARM)
	var slag_val: int = int(card_data.get("slag", 0))
	var slag_col: Color = DeepPalette.DANGER_CORAL if slag_val >= 8 else DeepPalette.INK_MUTED
	draw_string(font, r.position + Vector2(5, r.size.y - 6), "S%d" % slag_val, HORIZONTAL_ALIGNMENT_LEFT, 26, 9, slag_col)
	draw_string(font, r.position + Vector2(r.size.x - 24, r.size.y - 6), "P%d" % pwr, HORIZONTAL_ALIGNMENT_RIGHT, 19, 9, seam_col)


func _draw_stitched_trim(r: Rect2, col: Color) -> void:
	# Subtle corner stitch ticks for tactile parchment/ledger craft
	var tick: float = 5.0
	draw_line(r.position, r.position + Vector2(tick, 0), col, 1.0)
	draw_line(r.position, r.position + Vector2(0, tick), col, 1.0)
	draw_line(Vector2(r.end.x - tick, r.position.y), Vector2(r.end.x, r.position.y), col, 1.0)
	draw_line(Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.position.y + tick), col, 1.0)
	draw_line(Vector2(r.position.x, r.end.y), Vector2(r.position.x + tick, r.end.y), col, 1.0)
	draw_line(Vector2(r.position.x, r.end.y - tick), Vector2(r.position.x, r.end.y), col, 1.0)
	draw_line(r.end - Vector2(tick, 0), r.end, col, 1.0)
	draw_line(r.end - Vector2(0, tick), r.end, col, 1.0)
