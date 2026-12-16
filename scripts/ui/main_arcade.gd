class_name MainArcade
extends Control

## Deep Claim: Real-time 1-4 player Arcade Digging Battler.
## Full-bleed painted subterranean arena + 4 LoL-style Q/W/E/R skill buttons + Pot & Claim HUD.
## Zero cards, zero scrollboxes, zero free-text chat, top-right cleared for Blazium player bar.

const SETTINGS_PATH := "user://settings.cfg"

var sim := ArenaSim.new()
var sfx := DwarfSfx.new()
var lobby := BlaziumLobbyClient.new()

var local_seat: int = 0
var reduced_motion: bool = false
var accum: float = 0.0
var pointer_active: bool = false
var pointer_target: Vector2 = Vector2.ZERO

# HUD widgets
var pot_label: Label
var timer_label: Label
var pillar_label: Label
var clan_strip: HBoxContainer
var arena: ArenaCanvas
var feed_label: Label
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
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	margin.add_child(vbox)

	# 1. Sleek Top Arcade Bar (leaves right 185px clear for Blazium's [Audio][Close] overlay!)
	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 8)
	vbox.add_child(top_bar)

	var pot_pill := _make_panel(Color("#2a2216"), DeepPalette.GOLD_BRASS)
	pot_label = _make_label("POT: 80g [x1]", DeepPalette.GOLD_BRASS, 13)
	pot_pill.add_child(pot_label)
	top_bar.add_child(pot_pill)

	var time_pill := _make_panel(Color("#1e202c"), DeepPalette.INK_WARM * Color(1, 1, 1, 0.6))
	timer_label = _make_label("1:30", DeepPalette.INK_WARM, 13)
	time_pill.add_child(timer_label)
	top_bar.add_child(time_pill)

	var pillar_pill := _make_panel(Color("#19262b"), DeepPalette.TEAL_VEIN)
	pillar_label = _make_label("ROOF 12/12", DeepPalette.TEAL_VEIN, 12)
	pillar_pill.add_child(pillar_label)
	top_bar.add_child(pillar_pill)

	clan_strip = HBoxContainer.new()
	clan_strip.add_theme_constant_override("separation", 5)
	clan_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(clan_strip)

	# Safe spacer so top-right Blazium Web Player [Audio][Close] never covers HUD
	var right_safe := Control.new()
	right_safe.custom_minimum_size = Vector2(180, 1)
	top_bar.add_child(right_safe)

	# 2. Full-bleed Painted Arcade Mountain Arena (~80% of screen!)
	arena = ArenaCanvas.new()
	arena.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arena.size_flags_vertical = Control.SIZE_EXPAND_FILL
	arena.pointer_steer_changed.connect(_on_pointer_steer)
	vbox.add_child(arena)

	# Inline Post-Match Crown Banner (hidden until match ends)
	gameover_panel = _make_panel(Color("#221c29"), DeepPalette.GOLD_BRASS)
	gameover_panel.visible = false
	var go_row := HBoxContainer.new()
	go_row.add_theme_constant_override("separation", 10)
	gameover_panel.add_child(go_row)
	gameover_label = _make_label("", DeepPalette.GOLD_BRASS, 13)
	gameover_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go_row.add_child(gameover_label)
	var again_btn := Button.new()
	again_btn.text = "DIG AGAIN (SPACE)"
	again_btn.custom_minimum_size = Vector2(150, 44)
	_style_button(again_btn, Color("#265257"), DeepPalette.GOLD_BRASS, DeepPalette.INK_WARM)
	again_btn.pressed.connect(_start_fresh_match)
	go_row.add_child(again_btn)
	vbox.add_child(gameover_panel)

	# 3. Single-line live battle ticker
	feed_label = _make_label("Drag or WASD to dig  |  Space/1: Dash-Bump  Q/2: Brace  E/3: Blast x2  R/4: Lift Recall", DeepPalette.INK_WARM, 11)
	vbox.add_child(feed_label)

	# 4. Compact 4-Ability Arcade Dock (strictly 4 skill buttons, >= 48px tall, zero WASD conflict)
	var dock := HBoxContainer.new()
	dock.add_theme_constant_override("separation", 6)
	vbox.add_child(dock)

	var skill_specs: Array[Dictionary] = [
		{"id": "dash", "label": "SPACE: DASH", "bg": Color("#214752"), "border": DeepPalette.TEAL_VEIN},
		{"id": "brace", "label": "Q: BRACE", "bg": Color("#274031"), "border": Color("#7ee09f")},
		{"id": "blast", "label": "E: BLAST x2", "bg": Color("#5c242a"), "border": DeepPalette.GOLD_BRASS},
		{"id": "recall", "label": "R: RECALL", "bg": Color("#45351d"), "border": DeepPalette.GOLD_BRASS},
	]
	for i in range(4):
		var spec: Dictionary = skill_specs[i]
		var btn := Button.new()
		btn.text = String(spec["label"])
		btn.custom_minimum_size = Vector2(0, 48)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_button(btn, spec["bg"], spec["border"], DeepPalette.INK_WARM)
		var ab_id: String = String(spec["id"])
		btn.pressed.connect(func() -> void:
			sfx.unlock_on_gesture()
			sim.trigger_ability(local_seat, ab_id)
		)
		dock.add_child(btn)
		skill_buttons.append(btn)

	# Tiny unobtrusive utility buttons on right of dock
	var motion_btn := Button.new()
	motion_btn.text = "Motion: Off" if reduced_motion else "Motion: On"
	motion_btn.custom_minimum_size = Vector2(88, 48)
	_style_button(motion_btn, DeepPalette.PANEL_SLATE, DeepPalette.INK_MUTED * Color(1, 1, 1, 0.5), DeepPalette.INK_WARM)
	motion_btn.pressed.connect(func() -> void:
		sfx.unlock_on_gesture()
		reduced_motion = not reduced_motion
		_save_settings()
		arena.set_reduced_motion(reduced_motion)
		motion_btn.text = "Motion: Off" if reduced_motion else "Motion: On"
	)
	dock.add_child(motion_btn)

	var new_btn := Button.new()
	new_btn.text = "New Dig"
	new_btn.custom_minimum_size = Vector2(78, 48)
	_style_button(new_btn, Color("#272334"), DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.65), DeepPalette.INK_WARM)
	new_btn.pressed.connect(_start_fresh_match)
	dock.add_child(new_btn)


func _on_match_synced(seed_val: int, my_seat: int, human_seats: Array) -> void:
	local_seat = my_seat
	pointer_active = false
	sim.start_match(seed_val, human_seats)
	arena.bind_sim(sim, local_seat, reduced_motion)
	gameover_panel.visible = false
	_refresh_hud()


func _start_fresh_match() -> void:
	sfx.unlock_on_gesture()
	var next_seed: int = DeepRng.hash_string(str(Time.get_ticks_usec()))
	lobby.start_offline(next_seed)


func _on_pointer_steer(active: bool, target_grid: Vector2) -> void:
	sfx.unlock_on_gesture()
	pointer_active = active
	pointer_target = target_grid


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		sfx.unlock_on_gesture()
		match event.keycode:
			KEY_1:
				sim.trigger_ability(local_seat, "dash")
			KEY_Q, KEY_2:
				sim.trigger_ability(local_seat, "brace")
			KEY_E, KEY_3:
				sim.trigger_ability(local_seat, "blast")
			KEY_R, KEY_4:
				sim.trigger_ability(local_seat, "recall")
			KEY_SPACE:
				if sim.match_over:
					_start_fresh_match()
				else:
					sim.trigger_ability(local_seat, "dash")
			KEY_M:
				sfx.set_muted(not sfx.muted)


func _process(delta: float) -> void:
	if sim.dwarves.is_empty():
		return

	# Read real-time movement input (Keyboard WASD/Arrows OR direct touch/drag steering)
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

	# Fixed 60Hz deterministic simulation step
	accum = minf(accum + delta, 0.1)
	while accum >= ArenaSim.TICK_DT:
		accum -= ArenaSim.TICK_DT
		sim.step_tick(ArenaSim.TICK_DT)

	# Drain callouts & procedural audio cues
	var new_calls: Array[Dictionary] = sim.pop_callouts()
	if not new_calls.is_empty():
		arena.ingest_callouts(new_calls)
	for cue in sim.pop_sfx_events():
		sfx.play_cue(cue)

	_refresh_hud()


func _refresh_hud() -> void:
	if sim.dwarves.is_empty():
		return

	pot_label.text = "POT %dg [x%d]" % [sim.pot_gold, sim.pot_multiplier]
	var secs: int = int(ceil(sim.time_left))
	timer_label.text = "%d:%02d" % [secs / 60, secs % 60]
	timer_label.add_theme_color_override("font_color", DeepPalette.DANGER_CORAL if secs <= 15 else DeepPalette.INK_WARM)

	pillar_label.text = "ROOF %d/%d" % [sim.pillars, ArenaSim.MAX_PILLARS]
	pillar_label.add_theme_color_override("font_color", DeepPalette.DANGER_CORAL if sim.pillars <= 3 else DeepPalette.TEAL_VEIN)

	# Update 4-clan scoreboard badges
	if clan_strip.get_child_count() != ArenaSim.MAX_SEATS:
		for c in clan_strip.get_children():
			c.queue_free()
		for s in range(ArenaSim.MAX_SEATS):
			var pill := _make_panel(Color("#191722"), DeepPalette.CLAN_COLORS[s] * Color(1, 1, 1, 0.65))
			pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var lbl := _make_label("", DeepPalette.CLAN_COLORS[s], 11)
			pill.add_child(lbl)
			clan_strip.add_child(pill)

	for s in range(ArenaSim.MAX_SEATS):
		var d: Dictionary = sim.dwarves[s]
		var pill := clan_strip.get_child(s) as PanelContainer
		var lbl := pill.get_child(0) as Label
		var crown: String = "* " if s == sim.foreman_seat else ""
		var sack: String = " +%d" % int(d["carry"]) if int(d["carry"]) > 0 else ""
		lbl.text = "%s%s: %dg%s" % [crown, String(d["name"]), int(d["banked"]), sack]

	if sim.feed_line != "":
		feed_label.text = sim.feed_line

	# Live 4-skill cooldown labels
	var me: Dictionary = sim.dwarves[local_seat]
	_set_skill_label(0, "SPACE: COUNTER!" if float(me["bump_window"]) > 0.0 else "SPACE: DASH", float(me["cd_dash"]) if float(me["bump_window"]) <= 0.0 else 0.0)
	_set_skill_label(1, "Q: BRACE", float(me["cd_brace"]))
	_set_skill_label(2, "E: BLAST x2", float(me["cd_blast"]))
	if float(me["recall_timer"]) > 0.0:
		skill_buttons[3].text = "RECALLING %.1fs" % float(me["recall_timer"])
		skill_buttons[3].disabled = true
	else:
		_set_skill_label(3, "R: RECALL (+%dg)" % int(me["carry"]), float(me["cd_recall"]))

	if sim.match_over and not gameover_panel.visible:
		gameover_panel.visible = true
		var w: Dictionary = sim.dwarves[maxi(0, sim.winner_seat)]
		gameover_label.text = "MATCH OVER - %s (%s) WON WITH %dg!" % [
			String(w["name"]).to_upper(), String(w["clan"]).to_upper(), int(w["banked"])
		]


func _set_skill_label(idx: int, base: String, cd: float) -> void:
	var btn: Button = skill_buttons[idx]
	if cd > 0.05:
		btn.text = "%s (%.1fs)" % [base, cd]
		btn.disabled = true
	else:
		btn.text = base
		btn.disabled = sim.match_over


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
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	panel.add_theme_stylebox_override("panel", sb)
	return panel


func _style_button(btn: Button, bg: Color, border: Color, text_col: Color) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.border_color = border
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(3)
	normal.content_margin_left = 8
	normal.content_margin_right = 8
	normal.content_margin_top = 4
	normal.content_margin_bottom = 4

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
	btn.add_theme_font_size_override("font_size", 12)
