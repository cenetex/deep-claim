class_name CardView
extends Control

## Pure tactile card node (COMMANDMENTS #29, #31, #32):
## - Bare name + clear canonical symbol, zero metadata clutter.
## - Three exact states: face_down, locked, face_up.
## - Unified tap grammar: tap to select/deselect; zero sticky touch hover.
## - Respects reduced_motion.

signal card_tapped(uid: int)

var card_data: Dictionary = {}
var active_seam: String = "gold"
var selected: bool = false
var reduced_motion: bool = false
var lift_px: float = 0.0
var target_lift_px: float = 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(64, 92)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL


func setup(card: Dictionary, seam: String, is_selected: bool, reduce_motion: bool) -> void:
	card_data = card
	active_seam = seam
	selected = is_selected
	reduced_motion = reduce_motion
	target_lift_px = -14.0 if selected else 0.0
	if reduced_motion:
		lift_px = target_lift_px
	queue_redraw()


func _process(delta: float) -> void:
	if absf(lift_px - target_lift_px) > 0.2:
		lift_px = lerpf(lift_px, target_lift_px, minf(1.0, delta * 18.0))
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if String(card_data.get("face", "face_up")) != "locked":
			card_tapped.emit(int(card_data.get("uid", -1)))
			accept_event()
	elif event is InputEventScreenTouch and event.pressed:
		if String(card_data.get("face", "face_up")) != "locked":
			card_tapped.emit(int(card_data.get("uid", -1)))
			accept_event()


func _draw() -> void:
	var r := Rect2(Vector2(0, lift_px), size)
	var face: String = String(card_data.get("face", "face_up"))
	var font: Font = ThemeDB.fallback_font

	if face == "face_down":
		draw_rect(r, DeepPalette.PANEL_SLATE, true)
		draw_rect(r, DeepPalette.GOLD_BRASS, false, 1.5)
		draw_circle(r.get_center(), 10.0, Color(0.93, 0.75, 0.38, 0.2))
		draw_string(font, r.get_center() + Vector2(-5, 5), "◈", HORIZONTAL_ALIGNMENT_CENTER, -1, 16, DeepPalette.GOLD_BRASS)
		return

	var tier: int = int(card_data.get("tier", 0))
	var border_col: Color = DeepPalette.GOLD_BRASS if selected else DeepPalette.tier_color(tier)
	var seam_col: Color = DeepPalette.seam_color(String(card_data.get("seam", "gold")))
	if card_data.get("is_rocket", false):
		seam_col = DeepPalette.DANGER_CORAL
	elif card_data.get("is_trap", false):
		seam_col = DeepPalette.DANGER_CRIMSON

	var bg: Color = DeepPalette.PANEL_DARK.lightened(0.08 if selected else 0.0)
	if face == "locked":
		bg = bg.darkened(0.35)

	draw_rect(r, bg, true)
	draw_rect(r, border_col, false, 2.5 if selected else 1.5)

	# Bower crown banner (Euchre Right/Left Bower clarity — zero mental math!)
	if CardDefs.is_right_bower(card_data, active_seam):
		draw_rect(Rect2(r.position + Vector2(2, 2), Vector2(r.size.x - 4, 14)), DeepPalette.GOLD_BRASS, true)
		draw_string(font, r.position + Vector2(6, 13), "★ RIGHT", HORIZONTAL_ALIGNMENT_LEFT, int(r.size.x - 8), 9, DeepPalette.BG_DEEP)
	elif CardDefs.is_left_bower(card_data, active_seam):
		draw_rect(Rect2(r.position + Vector2(2, 2), Vector2(r.size.x - 4, 14)), DeepPalette.TEAL_VEIN, true)
		draw_string(font, r.position + Vector2(6, 13), "★ LEFT", HORIZONTAL_ALIGNMENT_LEFT, int(r.size.x - 8), 9, DeepPalette.BG_DEEP)
	else:
		# Top-left canonical symbol & top-right power
		draw_string(font, r.position + Vector2(6, 16), String(card_data.get("symbol", "◈")), HORIZONTAL_ALIGNMENT_LEFT, 24, 14, seam_col)
		var pwr: int = CardDefs.card_power(card_data, active_seam)
		draw_string(font, r.position + Vector2(r.size.x - 24, 15), str(pwr), HORIZONTAL_ALIGNMENT_RIGHT, 18, 11, DeepPalette.INK_WARM)

	# Center glyph
	draw_string(font, r.get_center() + Vector2(-9, 6), String(card_data.get("symbol", "◈")), HORIZONTAL_ALIGNMENT_CENTER, 24, 24, seam_col)

	# Bare item name at bottom + subtle Slag indicator
	var short_name: String = String(card_data.get("short", "Card"))
	draw_string(font, r.position + Vector2(4, r.size.y - 18), short_name, HORIZONTAL_ALIGNMENT_LEFT, int(r.size.x - 8), 11, DeepPalette.INK_WARM)
	var slag_txt: String = "Slag %d" % int(card_data.get("slag", 0))
	draw_string(font, r.position + Vector2(4, r.size.y - 6), slag_txt, HORIZONTAL_ALIGNMENT_LEFT, int(r.size.x - 8), 9, DeepPalette.INK_MUTED)
