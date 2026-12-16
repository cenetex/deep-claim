class_name MainArcade
extends Control

## Deep Claim: Instant-play 2-button 60s Arcade Digging Battler.
## Minimal HUD (<10 words total). 90% full-bleed painted mountain arena.
## Drag/WASD to dig + SPACE (DASH) + E (BOOM x2). Walk up into LIFT to bank gold.

const SETTINGS_PATH := "user://settings.cfg"

var sim := ArenaSim.new()
var sfx := DwarfSfx.new()
var lobby := BlaziumLobbyClient.new()

var local_seat: int = 0
var reduced_motion: bool = false
var accum: float = 0.0
var pointer_active: bool = false
var pointer_target: Vector2 = Vector2.ZERO

var pot_label: Label
var timer_label: Label
var score_labels: Array[Label] = []
var arena: ArenaCanvas
var skill_buttons: Array[Button] = []
var gameover_panel: PanelContainer
var gameover_label: Label


func _ready() -> void:
	_load_settings()
	add_child(sfx)
	add_child(lobby)

	lobby.match_synced.connect(_on_match_synced)
	_build_ui()

	var daily_seed: int = DeepRng.hash_string(Time.get_date_string_from_system())
	lobby.start_offline(daily_seed)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		reduced_motion = bool(cfg.get_value("accessibility", "reduced_motion", false))


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("accessibility", "reduced_motion", reduced_motion)
	cfg.save(SETTINGS_PATH)


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.color = DeepPalette.BG_DEEP
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 5)
	margin.add_theme_constant_override("margin_bottom", 6)
	add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	margin.add_child(vbox)

	# 1. Ultra-clean Top HUD (numbers only, top-right 185px clear for Blazium overlay!)
	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 6)
	vbox.add_child(top_bar)

	var pot_pill := _make_panel(Color("#2d2416"), DeepPalette.GOLD_BRASS)
	pot_label = _make_label("POT 80", DeepPalette.GOLD_BRASS, 14)
	pot_pill.add_child(pot_label)
	top_bar.add_child(pot_pill)

	var time_pill := _make_panel(Color("#1d202d"), DeepPalette.INK_WARM * Color(1, 1, 1, 0.65))
	timer_label = _make_label("1:00", DeepPalette.INK_WARM, 14)
	time_pill.add_child(timer_label)
	top_bar.add_child(time_pill)

	for s in range(ArenaSim.MAX_SEATS):
		var col: Color = DeepPalette.CLAN_COLORS[s]
		var pill := _make_panel(Color("#181622"), col * Color(1, 1, 1, 0.7))
		pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var lbl := _make_label("%s 0" % String(ArenaSim.CLAN_DEFS[s]["name"]), col, 12)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pill.add_child(lbl)
		top_bar.add_child(pill)
		score_labels.append(lbl)

	var right_safe := Control.new()
	right_safe.custom_minimum_size = Vector2(185, 1)
	top_bar.add_child(right_safe)

	# 2. Full-bleed Chunky Painted Mountain Arena
	arena = ArenaCanvas.new()
	arena.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arena.size_flags_vertical = Control.SIZE_EXPAND_FILL
	arena.pointer_steer_changed.connect(_on_pointer_steer)
	vbox.add_child(arena)

	# Clean 3-word Game Over bar
	gameover_panel = _make_panel(Color("#261f2e"), DeepPalette.GOLD_BRASS)
	gameover_panel.visible = false
	var go_row := HBoxContainer.new()
	go_row.add_theme_constant_override("separation", 10)
	gameover_panel.add_child(go_row)
	gameover_label = _make_label("", DeepPalette.GOLD_BRASS, 15)
	gameover_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go_row.add_child(gameover_label)
	var again_btn := Button.new()
	again_btn.text = "PLAY AGAIN"
	again_btn.custom_minimum_size = Vector2(130, 48)
	_style_button(again_btn, Color("#245257"), DeepPalette.GOLD_BRASS, DeepPalette.INK_WARM)
	again_btn.pressed.connect(_start_fresh_match)
	go_row.add_child(again_btn)
	vbox.add_child(gameover_panel)

	# 3. Bottom Dock: ONLY 2 Big Arcade Buttons (DASH + BOOM x2) + tiny NEW button
	var dock := HBoxContainer.new()
	dock.add_theme_constant_override("separation", 8)
	vbox.add_child(dock)

	var new_btn := Button.new()
	new_btn.text = "NEW"
	new_btn.custom_minimum_size = Vector2(64, 50)
	_style_button(new_btn, DeepPalette.PANEL_SLATE, DeepPalette.INK_MUTED * Color(1, 1, 1, 0.45), DeepPalette.INK_WARM)
	new_btn.pressed.connect(_start_fresh_match)
	dock.add_child(new_btn)

	var dash_btn := Button.new()
	dash_btn.text = "DASH"
	dash_btn.custom_minimum_size = Vector2(0, 50)
	dash_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_button(dash_btn, Color("#1f4d57"), DeepPalette.TEAL_VEIN, DeepPalette.INK_WARM)
	dash_btn.pressed.connect(func() -> void:
		sfx.unlock_on_gesture()
		sim.trigger_ability(local_seat, "dash")
	)
	dock.add_child(dash_btn)
	skill_buttons.append(dash_btn)

	var boom_btn := Button.new()
	boom_btn.text = "BOOM x2"
	boom_btn.custom_minimum_size = Vector2(0, 50)
	boom_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_button(boom_btn, Color("#612329"), DeepPalette.GOLD_BRASS, DeepPalette.INK_WARM)
	boom_btn.pressed.connect(func() -> void:
		sfx.unlock_on_gesture()
		sim.trigger_ability(local_seat, "blast")
	)
	dock.add_child(boom_btn)
	skill_buttons.append(boom_btn)


func _on_match_synced(seed_val: int, my_seat: int, human_seats: Array) -> void:
	local_seat = my_seat
	pointer_active = false
	sim.start_match(seed_val, human_seats)
	arena.bind_sim(sim, local_seat, reduced_motion)
	gameover_panel.visible = false
	_refresh_hud()


func _start_fresh_match() -> void:
	sfx.unlock_on_gesture()
	lobby.start_offline(DeepRng.hash_string(str(Time.get_ticks_usec())))


func _on_pointer_steer(active: bool, target_grid: Vector2) -> void:
	sfx.unlock_on_gesture()
	pointer_active = active
	pointer_target = target_grid


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		sfx.unlock_on_gesture()
		match event.keycode:
			KEY_SPACE, KEY_1:
				if sim.match_over:
					_start_fresh_match()
				else:
					sim.trigger_ability(local_seat, "dash")
			KEY_E, KEY_2:
				sim.trigger_ability(local_seat, "blast")
			KEY_M:
				sfx.set_muted(not sfx.muted)
			KEY_R:
				reduced_motion = not reduced_motion
				_save_settings()
				arena.set_reduced_motion(reduced_motion)


func _process(delta: float) -> void:
	if sim.dwarves.is_empty():
		return

	var dx: float = 0.0
	var dy: float = 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dx -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dx += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dy -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dy += 1.0

	if dx == 0.0 and dy == 0.0 and pointer_active:
		var me: Dictionary = sim.dwarves[local_seat]
		var to_p := Vector2(pointer_target.x - float(me["x"]), pointer_target.y - float(me["y"]))
		if to_p.length() > 0.22:
			dx = to_p.x
			dy = to_p.y

	sim.set_move_input(local_seat, dx, dy)

	accum = minf(accum + delta, 0.1)
	while accum >= ArenaSim.TICK_DT:
		accum -= ArenaSim.TICK_DT
		sim.step_tick(ArenaSim.TICK_DT)

	var new_calls: Array[Dictionary] = sim.pop_callouts()
	if not new_calls.is_empty():
		arena.ingest_callouts(new_calls)
	for cue in sim.pop_sfx_events():
		sfx.play_cue(cue)

	_refresh_hud()


func _refresh_hud() -> void:
	if sim.dwarves.is_empty():
		return

	pot_label.text = "POT %d x%d" % [sim.pot_gold, sim.pot_multiplier] if sim.pot_multiplier > 1 else "POT %d" % sim.pot_gold
	var secs: int = int(ceil(sim.time_left))
	timer_label.text = "%d:%02d" % [secs / 60, secs % 60]
	timer_label.add_theme_color_override("font_color", DeepPalette.DANGER_CORAL if secs <= 10 else DeepPalette.INK_WARM)

	for s in range(ArenaSim.MAX_SEATS):
		var d: Dictionary = sim.dwarves[s]
		var star: String = "* " if s == sim.crown_seat else ""
		score_labels[s].text = "%s%s %d" % [star, String(d["name"]), int(d["banked"])]

	var me: Dictionary = sim.dwarves[local_seat]
	var can_counter: bool = float(me["bump_window"]) > 0.0
	var dash_cd: float = 0.0 if can_counter else float(me["cd_dash"])
	skill_buttons[0].text = "COUNTER!" if can_counter else ("DASH %.1f" % dash_cd if dash_cd > 0.05 else "DASH")
	skill_buttons[0].disabled = (dash_cd > 0.05) or sim.match_over

	var boom_cd: float = float(me["cd_blast"])
	skill_buttons[1].text = "BOOM %.1f" % boom_cd if boom_cd > 0.05 else "BOOM x2"
	skill_buttons[1].disabled = (boom_cd > 0.05) or sim.match_over

	if sim.match_over and not gameover_panel.visible:
		gameover_panel.visible = true
		var w: Dictionary = sim.dwarves[maxi(0, sim.winner_seat)]
		var who: String = "YOU WIN!" if sim.winner_seat == local_seat else "%s WINS!" % String(w["name"])
		gameover_label.text = "%s  %dg" % [who, int(w["banked"])]


func _make_label(txt: String, col: Color, font_size: int) -> Label:
	var lbl := Label.new()
	lbl.text = txt
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_font_size_override("font_size", font_size)
	return lbl


func _make_panel(bg_col: Color, border_col: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = border_col
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	panel.add_theme_stylebox_override("panel", sb)
	return panel


func _style_button(btn: Button, bg: Color, border: Color, text_col: Color) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.border_color = border
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(4)
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg.lightened(0.14)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg.darkened(0.15)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color("#181720")
	disabled.border_color = Color("#34313f")

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("disabled", disabled)
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_disabled_color", DeepPalette.INK_MUTED * Color(1, 1, 1, 0.48))
	btn.add_theme_font_size_override("font_size", 14)
