class_name MainTable
extends Control

## Zero-scroll, mobile-first and desktop-responsive table controller for Deep Claim.
## Obeys UX_GUIDE & COMMANDMENTS:
## - Instant offline solo play (zero login wall).
## - Unified tap grammar: tap card to select/deselect, tap contextual action underneath.
## - Max 4 action buttons at once; disabled buttons always state why.
## - Persisted reduced_motion setting in user://settings.cfg.
## - Zero free-text chat inputs (4 dwarf stamp emotes only), zero scrollboxes, zero popups.
## - Exact chance, mood, trick power, and payout math shown openly.

const SETTINGS_PATH := "user://settings.cfg"
const BOT_STEP_DELAY := 0.55
const SNATCH_WINDOW_SEC := 2.5
const LANDSCAPE_ASPECT := 1.15

var kernel := RulesKernel.new()
var sfx := DwarfSfx.new()
var lobby := BlaziumLobbyClient.new()

var local_seat: int = 0
var selected_uids: Array[int] = []
var reduced_motion: bool = false
var bot_timer: float = 0.0
var snatch_timer: float = 0.0
var status_banner: String = ""
var current_layout_mode: String = "" # "portrait" | "landscape"

# Responsive layout roots
var portrait_box: VBoxContainer
var landscape_split: HBoxContainer
var left_col: VBoxContainer
var right_col: VBoxContainer

# Movable logical section containers (reparented cleanly on portrait <-> landscape switch)
var top_bar: HBoxContainer
var clan_strip: HBoxContainer
var diorama: MountainDiorama
var chronicle_box: VBoxContainer
var trick_wrap: PanelContainer
var snatch_strip: PanelContainer
var belt_wrap: PanelContainer
var turn_banner: PanelContainer
var turn_label: Label
var hand_panel: PanelContainer
var hand_tray: Control
var action_row: HBoxContainer
var emote_row: HBoxContainer
var blazium_top_spacer: Control

# Dynamic widgets
var pot_label: Label
var pillar_label: Label
var slag_badge: PanelContainer
var slag_label: Label
var lobby_label: Label
var chronicle_label: Label
var math_label: Label
var trick_box: HBoxContainer
var snatch_label: Label
var snatch_bar_bg: ColorRect
var snatch_bar_fill: ColorRect
var belt_box: HBoxContainer
var action_buttons: Array[Button] = []
var current_action_specs: Array[Dictionary] = []


func _ready() -> void:
	_load_settings()
	add_child(sfx)
	add_child(lobby)

	lobby.lobby_status_changed.connect(_on_lobby_status)
	lobby.match_synced.connect(_on_match_synced)
	lobby.remote_action_received.connect(_on_remote_action)

	_build_ui()
	resized.connect(_on_viewport_resized)
	call_deferred("_on_viewport_resized")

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

	# Portrait vertical root + Landscape 56/44 split root
	portrait_box = VBoxContainer.new()
	portrait_box.add_theme_constant_override("separation", 4)
	portrait_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	portrait_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(portrait_box)

	landscape_split = HBoxContainer.new()
	landscape_split.add_theme_constant_override("separation", 10)
	landscape_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	landscape_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	landscape_split.visible = false
	margin.add_child(landscape_split)

	left_col = VBoxContainer.new()
	left_col.add_theme_constant_override("separation", 5)
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_col.size_flags_stretch_ratio = 56.0
	landscape_split.add_child(left_col)

	right_col = VBoxContainer.new()
	right_col.add_theme_constant_override("separation", 6)
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.size_flags_stretch_ratio = 44.0
	landscape_split.add_child(right_col)

	# Keep right-column HUD cleanly below Blazium browser player's top-right [Audio][Close] overlay
	blazium_top_spacer = Control.new()
	blazium_top_spacer.custom_minimum_size = Vector2(0, 50)
	right_col.add_child(blazium_top_spacer)

	# 1. Top instrument bar: Pot, Pillars, and Slag Risk Meter
	top_bar = HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 6)

	pot_label = _make_label("POT: 100g [x1]", DeepPalette.GOLD_BRASS, 14)
	pot_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(pot_label)

	pillar_label = _make_label("PILLARS: 12/12", DeepPalette.TEAL_VEIN, 12)
	top_bar.add_child(pillar_label)

	slag_badge = _make_pill_panel(DeepPalette.PANEL_SLATE, DeepPalette.TEAL_VEIN)
	slag_label = _make_label("SLAG 0 | HORN READY", Color("#63c785"), 10)
	slag_badge.add_child(slag_label)
	top_bar.add_child(slag_badge)

	# 2. 4-Clan compact scoreboard strip
	clan_strip = HBoxContainer.new()
	clan_strip.add_theme_constant_override("separation", 5)

	# 3. Live 5-Layer Painted Mountain Cutaway Diorama
	diorama = MountainDiorama.new()
	diorama.size_flags_vertical = Control.SIZE_EXPAND_FILL
	diorama.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# 4. Chronicle beat + transparent chance/payout math line
	chronicle_box = VBoxContainer.new()
	chronicle_box.add_theme_constant_override("separation", 2)
	chronicle_label = _make_label("", DeepPalette.INK_WARM, 12)
	chronicle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	chronicle_box.add_child(chronicle_label)

	math_label = _make_label("", DeepPalette.INK_MUTED, 11)
	math_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	chronicle_box.add_child(math_label)

	# 5. Live Trick Table Strip (styled brass-trimmed wooden rail)
	trick_wrap = _make_pill_panel(Color("#1d1a26"), DeepPalette.GOLD_BRASS * Color(1, 1, 1, 0.45))
	var trick_inner := HBoxContainer.new()
	trick_inner.add_theme_constant_override("separation", 6)
	trick_wrap.add_child(trick_inner)
	trick_inner.add_child(_make_label("TABLE:", DeepPalette.GOLD_BRASS, 11))
	trick_box = HBoxContainer.new()
	trick_box.add_theme_constant_override("separation", 4)
	trick_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trick_inner.add_child(trick_box)

	# 6. Inline 2.5s Snatch Countdown Strip (visible only during player Snatch window)
	snatch_strip = _make_pill_panel(Color("#301e18"), DeepPalette.GOLD_BRASS)
	snatch_strip.visible = false
	var snatch_vbox := VBoxContainer.new()
	snatch_vbox.add_theme_constant_override("separation", 3)
	snatch_strip.add_child(snatch_vbox)

	snatch_label = _make_label("SNATCH WINDOW", DeepPalette.GOLD_BRASS, 11)
	snatch_vbox.add_child(snatch_label)

	snatch_bar_bg = ColorRect.new()
	snatch_bar_bg.color = Color("#120e15")
	snatch_bar_bg.custom_minimum_size = Vector2(0, 6)
	snatch_bar_bg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	snatch_vbox.add_child(snatch_bar_bg)

	snatch_bar_fill = ColorRect.new()
	snatch_bar_fill.color = DeepPalette.GOLD_BRASS
	snatch_bar_fill.anchor_left = 0.0
	snatch_bar_fill.anchor_top = 0.0
	snatch_bar_fill.anchor_right = 1.0
	snatch_bar_fill.anchor_bottom = 1.0
	snatch_bar_fill.offset_left = 0.0
	snatch_bar_fill.offset_top = 0.0
	snatch_bar_fill.offset_right = 0.0
	snatch_bar_fill.offset_bottom = 0.0
	snatch_bar_bg.add_child(snatch_bar_fill)

	# 7. Tailings Belt (open discard conveyor for Snatch & 500 Rummy fishing)
	belt_wrap = _make_pill_panel(Color("#191b24"), DeepPalette.TEAL_DEEP * Color(1, 1, 1, 0.55))
	var belt_inner := HBoxContainer.new()
	belt_inner.add_theme_constant_override("separation", 6)
	belt_wrap.add_child(belt_inner)
	belt_inner.add_child(_make_label("BELT:", DeepPalette.TEAL_VEIN, 11))
	belt_box = HBoxContainer.new()
	belt_box.add_theme_constant_override("separation", 4)
	belt_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	belt_inner.add_child(belt_box)

	# 7b. Prominent brass Turn Prompt Banner (zero tutorial text, instant clarity)
	turn_banner = _make_pill_panel(Color("#2a2218"), DeepPalette.GOLD_BRASS)
	turn_label = _make_label("YOUR TURN - BID FOR FOREMAN", DeepPalette.GOLD_BRASS, 12)
	turn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	turn_banner.add_child(turn_label)

	# 8. Warm felt card-table mat holding the overlapping fanned hand
	hand_panel = _make_pill_panel(Color("#182128"), DeepPalette.OAK_BROWN.lightened(0.2))
	hand_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hand_tray = Control.new()
	hand_tray.custom_minimum_size = Vector2(0, 126)
	hand_tray.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hand_tray.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hand_tray.resized.connect(_layout_hand_fan)
	hand_panel.add_child(hand_tray)

	# 9. Contextual action bar (strict cap: 4 styled brass-and-oak game buttons, min 44px)
	action_row = HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 6)
	for i in range(4):
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 46)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_button(btn, Color("#24333a"), DeepPalette.GOLD_BRASS, DeepPalette.INK_WARM)
		var idx: int = i
		btn.pressed.connect(func() -> void: _on_action_button_pressed(idx))
		action_row.add_child(btn)
		action_buttons.append(btn)

	# 10. Compact footer: Carved wood tavern stamp emotes + Settings + New Delve
	emote_row = HBoxContainer.new()
	emote_row.add_theme_constant_override("separation", 4)

	for stamp in CardDefs.EMOTE_STAMPS:
		var eb := Button.new()
		eb.text = String(stamp["glyph"])
		eb.tooltip_text = String(stamp["label"])
		eb.custom_minimum_size = Vector2(44, 32)
		_style_button(eb, Color("#29211d"), DeepPalette.OAK_BROWN.lightened(0.25), DeepPalette.HEARTH_AMBER)
		var sid: String = String(stamp["id"])
		eb.pressed.connect(func() -> void: _send_emote(sid))
		emote_row.add_child(eb)

	lobby_label = _make_label("Solo vs 3 AI", DeepPalette.INK_MUTED, 10)
	lobby_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	emote_row.add_child(lobby_label)

	var motion_btn := Button.new()
	motion_btn.text = "Motion: Off" if reduced_motion else "Motion: On"
	motion_btn.custom_minimum_size = Vector2(0, 32)
	_style_button(motion_btn, DeepPalette.PANEL_SLATE, DeepPalette.INK_MUTED * Color(1, 1, 1, 0.5), DeepPalette.INK_WARM)
	motion_btn.pressed.connect(func() -> void:
		sfx.unlock_on_gesture()
		reduced_motion = not reduced_motion
		_save_settings()
		motion_btn.text = "Motion: Off" if reduced_motion else "Motion: On"
		_refresh_ui()
	)
	emote_row.add_child(motion_btn)

	var seed_btn := Button.new()
	seed_btn.text = "New Mountain"
	seed_btn.custom_minimum_size = Vector2(0, 32)
	_style_button(seed_btn, Color("#243330"), DeepPalette.TEAL_VEIN, DeepPalette.INK_WARM)
	seed_btn.pressed.connect(func() -> void:
		sfx.unlock_on_gesture()
		var next_seed: int = DeepRng.hash_string(str(Time.get_ticks_usec()))
		lobby.start_offline(next_seed)
	)
	emote_row.add_child(seed_btn)

	# Mount initial portrait hierarchy
	_apply_responsive_layout(false)


func _on_viewport_resized() -> void:
	var is_landscape: bool = size.x > size.y * LANDSCAPE_ASPECT
	_apply_responsive_layout(is_landscape)
	call_deferred("_layout_hand_fan")


func _apply_responsive_layout(is_landscape: bool) -> void:
	var target_mode: String = "landscape" if is_landscape else "portrait"
	if target_mode == current_layout_mode:
		return
	current_layout_mode = target_mode

	var sections: Array[Control] = [
		top_bar, clan_strip, diorama, chronicle_box, trick_wrap,
		snatch_strip, belt_wrap, turn_banner, hand_panel, action_row, emote_row,
	]
	for sec in sections:
		if sec.get_parent() != null:
			sec.get_parent().remove_child(sec)

	if is_landscape:
		portrait_box.visible = false
		landscape_split.visible = true
		hand_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		# Left 56%: Mountain Diorama + Chronicle + Math
		left_col.add_child(diorama)
		left_col.add_child(chronicle_box)
		# Right 44% (below Blazium top-right overlay spacer): Pot + Clans + Table + Snatch + Belt + Prompt + Hand + 4 Actions + Footer
		right_col.add_child(top_bar)
		right_col.add_child(clan_strip)
		right_col.add_child(trick_wrap)
		right_col.add_child(snatch_strip)
		right_col.add_child(belt_wrap)
		right_col.add_child(turn_banner)
		right_col.add_child(hand_panel)
		right_col.add_child(action_row)
		right_col.add_child(emote_row)
	else:
		landscape_split.visible = false
		portrait_box.visible = true
		hand_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		# Zero-scroll vertical portrait stack
		portrait_box.add_child(top_bar)
		portrait_box.add_child(clan_strip)
		portrait_box.add_child(diorama)
		portrait_box.add_child(chronicle_box)
		portrait_box.add_child(trick_wrap)
		portrait_box.add_child(snatch_strip)
		portrait_box.add_child(belt_wrap)
		portrait_box.add_child(turn_banner)
		portrait_box.add_child(hand_panel)
		portrait_box.add_child(action_row)
		portrait_box.add_child(emote_row)


func _make_label(txt: String, col: Color, font_size: int) -> Label:
	var lbl := Label.new()
	lbl.text = txt
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_font_size_override("font_size", font_size)
	return lbl


func _make_pill_panel(bg_col: Color, border_col: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = border_col
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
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
	hover.bg_color = bg.lightened(0.12)
	hover.border_color = border.lightened(0.15)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg.darkened(0.15)
	pressed.border_color = DeepPalette.GOLD_BRASS

	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color("#181720")
	disabled.border_color = Color("#34313f")

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("disabled", disabled)
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_hover_color", DeepPalette.INK_WARM)
	btn.add_theme_color_override("font_pressed_color", DeepPalette.GOLD_BRASS)
	btn.add_theme_color_override("font_disabled_color", DeepPalette.INK_MUTED * Color(1, 1, 1, 0.45))
	btn.add_theme_font_size_override("font_size", 11)


func _on_lobby_status(status_text: String) -> void:
	if lobby_label:
		lobby_label.text = status_text


func _on_match_synced(seed_val: int, my_seat: int, human_seats: Array) -> void:
	local_seat = my_seat
	selected_uids.clear()
	kernel.start_match(seed_val, human_seats)
	_flush_kernel_callouts()
	_refresh_ui()


func _on_remote_action(seat: int, action_type: String, payload: Dictionary) -> void:
	var res: Dictionary = kernel.commit_action(seat, action_type, payload)
	if res.get("ok", false):
		_play_event_cues(res.get("events", []))
		_flush_kernel_callouts()
		_refresh_ui()


func _process(delta: float) -> void:
	if kernel.clans.is_empty():
		return

	# Live 2.5s Snatch countdown bar + brisk auto-skip for 4P mobile pace
	if kernel.phase == RulesKernel.PHASE_SNATCH and kernel.active_seat == local_seat:
		snatch_timer += delta
		_update_snatch_bar()
		if snatch_timer >= SNATCH_WINDOW_SEC:
			snatch_timer = 0.0
			_dispatch_local("snatch_skip", {})
			return
	else:
		snatch_timer = 0.0
		if snatch_strip and snatch_strip.visible:
			snatch_strip.visible = false

	# Drive deterministic AI rival clans when it is their turn
	var actor: int = kernel.active_seat
	if kernel.phase == RulesKernel.PHASE_ASSAY or kernel.phase == RulesKernel.PHASE_SUMMARY or kernel.phase == RulesKernel.PHASE_MATCH_OVER:
		return
	if actor >= 0 and actor < kernel.clans.size() and not bool(kernel.clans[actor]["is_human"]):
		bot_timer += delta
		var delay: float = 0.12 if reduced_motion else BOT_STEP_DELAY
		if bot_timer >= delay:
			bot_timer = 0.0
			var choice: Dictionary = BotAI.choose_action(kernel, actor)
			if choice.get("type", "") != "":
				var res: Dictionary = kernel.commit_action(actor, String(choice["type"]), choice.get("payload", {}))
				if res.get("ok", false):
					_play_event_cues(res.get("events", []))
					_flush_kernel_callouts()
					_refresh_ui()


func _update_snatch_bar() -> void:
	if snatch_strip == null:
		return
	snatch_strip.visible = true
	var tile_name: String = String(kernel.last_dumped_tile.get("name", "Tile"))
	var rem: float = maxf(0.0, SNATCH_WINDOW_SEC - snatch_timer)
	var ratio: float = clampf(rem / SNATCH_WINDOW_SEC, 0.0, 1.0)
	if reduced_motion:
		snatch_label.text = "SNATCH WINDOW: %s (%.1fs)" % [tile_name, rem]
		snatch_bar_fill.color = DeepPalette.GOLD_BRASS
	else:
		snatch_label.text = "SNATCH! %s - %.1fs" % [tile_name, rem]
		snatch_bar_fill.color = DeepPalette.DANGER_CORAL if ratio < 0.30 else DeepPalette.GOLD_BRASS
	snatch_bar_fill.anchor_right = ratio
	snatch_bar_fill.offset_right = 0.0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		sfx.unlock_on_gesture()
		match event.keycode:
			KEY_1:
				_on_action_button_pressed(0)
			KEY_2:
				_on_action_button_pressed(1)
			KEY_3:
				_on_action_button_pressed(2)
			KEY_4:
				_on_action_button_pressed(3)
			KEY_M:
				sfx.set_muted(not sfx.muted)
			KEY_ESCAPE:
				selected_uids.clear()
				_refresh_ui()


func _on_card_tapped(uid: int) -> void:
	sfx.unlock_on_gesture()
	sfx.play_cue("card_lift")

	if kernel.phase == RulesKernel.PHASE_BURY:
		if selected_uids.has(uid):
			selected_uids.erase(uid)
		elif selected_uids.size() < 3:
			selected_uids.append(uid)
	elif kernel.phase == RulesKernel.PHASE_DIG:
		# Single-select for Dig, or multi-select up to 3 for Rummy Meld
		if selected_uids.has(uid):
			selected_uids.erase(uid)
		else:
			if selected_uids.size() >= 3:
				selected_uids.pop_front()
			selected_uids.append(uid)
	_refresh_ui()


func _on_action_button_pressed(idx: int) -> void:
	sfx.unlock_on_gesture()
	if idx < 0 or idx >= current_action_specs.size():
		return
	var spec: Dictionary = current_action_specs[idx]
	if String(spec.get("disabled_reason", "")) != "":
		return
	var act_type: String = String(spec["type"])
	var payload: Dictionary = spec.get("payload", {})
	if act_type == "restart_match":
		lobby.start_offline(DeepRng.hash_string(str(Time.get_ticks_usec())))
		return
	_dispatch_local(act_type, payload)


func _dispatch_local(act_type: String, payload: Dictionary) -> void:
	if lobby.mode == "live":
		lobby.send_action(act_type, payload)
		return
	var res: Dictionary = kernel.commit_action(local_seat, act_type, payload)
	if res.get("ok", false):
		selected_uids.clear()
		_play_event_cues(res.get("events", []))
		_flush_kernel_callouts()
		status_banner = ""
	else:
		status_banner = String(res.get("reason", "Action blocked"))
	_refresh_ui()


func _send_emote(stamp_id: String) -> void:
	sfx.unlock_on_gesture()
	sfx.play_cue("card_lift")
	_dispatch_local("emote", {"stamp": stamp_id})


func _play_event_cues(events: Array) -> void:
	for ev in events:
		match String(ev):
			"play", "turn_won":
				sfx.play_cue("dig_pick")
			"meld", "layoff":
				sfx.play_cue("meld")
			"snatch_window":
				sfx.play_cue("snatch")
			"pot_double":
				sfx.play_cue("pot_double")
			"horn":
				sfx.play_cue("horn")
			"collapse":
				sfx.play_cue("blast")
			"assay_flip":
				sfx.play_cue("assay_hit")
			"assay_trap":
				sfx.play_cue("assay_trap")
			"expedition_settled":
				sfx.play_cue("coin")
			_:
				sfx.play_cue("card_play")


func _flush_kernel_callouts() -> void:
	if diorama == null:
		return
	for c in kernel.pop_callouts():
		var col: Color = DeepPalette.GOLD_BRASS
		match String(c.get("color_key", "gold")):
			"teal":
				col = DeepPalette.TEAL_VEIN
			"danger":
				col = DeepPalette.DANGER_CORAL
			"violet":
				col = DeepPalette.DREAM_VIOLET
		diorama.spawn_callout(String(c["text"]), c["pos"], col)


func _refresh_ui() -> void:
	if kernel.clans.is_empty():
		return

	# 1. Top Pot, Pillars & Color-Coded Slag Risk Meter
	pot_label.text = "POT: %dg [x%d] | Delve %d/%d | Turn %d/%d" % [
		kernel.pot_gold, kernel.pot_multiplier,
		kernel.expedition, RulesKernel.EXPEDITIONS_PER_MATCH,
		mini(kernel.turn_index + 1, RulesKernel.MAX_TURNS), RulesKernel.MAX_TURNS,
	]
	var p_now: int = int(kernel.mountain.get("pillars", 12))
	var p_max: int = int(kernel.mountain.get("max_pillars", 12))
	pillar_label.text = "PILLARS: %d/%d" % [p_now, p_max]
	pillar_label.add_theme_color_override("font_color", DeepPalette.DANGER_CORAL if p_now <= 3 else DeepPalette.TEAL_VEIN)
	_refresh_slag_meter()

	# 2. Clan badges (brass-trimmed clan cards)
	for child in clan_strip.get_children():
		child.queue_free()
	for s in range(RulesKernel.MAX_SEATS):
		var c: Dictionary = kernel.clans[s]
		var tag: String = "[F] " if s == kernel.foreman_seat else ""
		var esc: String = " UP" if bool(c["escaped"]) else ""
		var active_mark: String = "> " if s == kernel.active_seat else ""
		var mood: String = kernel.get_dwarf_mood(s)
		var mood_tag: String = ""
		if mood == "tipsy":
			mood_tag = " +2"
		elif mood == "soaked":
			mood_tag = " WET"
		var txt: String = "%s%s%s %dg\nW:%d S:%d R:%d%s%s" % [
			active_mark, tag, String(c["clan"]).substr(0, 7), int(c["gold"]),
			int(c["tricks_won"]), kernel.compute_slag(s), c["rails"].size(), mood_tag, esc
		]
		var is_act: bool = (s == kernel.active_seat)
		var c_col: Color = DeepPalette.CLAN_COLORS[s]
		var card_panel := _make_pill_panel(Color("#262232") if is_act else Color("#181621"), c_col if is_act else c_col * Color(1, 1, 1, 0.35))
		card_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var lbl := _make_label(txt, c_col if is_act else DeepPalette.INK_WARM * Color(1, 1, 1, 0.8), 10)
		card_panel.add_child(lbl)
		clan_strip.add_child(card_panel)

	# 2b. Prominent Turn Prompt Banner
	_refresh_turn_banner()

	# 3. Cutaway Mountain Diorama (with Assay lock reveal state)
	diorama.set_state(
		kernel.mountain,
		kernel.active_seam,
		kernel.foreman_seat,
		reduced_motion,
		kernel.assay_reveal_index,
		kernel.assay_results,
		kernel.phase
	)

	# 4. Chronicle & Math note
	var last_line: String = kernel.chronicle[kernel.chronicle.size() - 1] if kernel.chronicle.size() > 0 else ""
	chronicle_label.text = status_banner if status_banner != "" else last_line
	math_label.text = kernel.last_math_note

	# 5. Live Trick Table Strip
	_refresh_trick_strip()

	# 6. Snatch Countdown Strip visibility
	if kernel.phase == RulesKernel.PHASE_SNATCH and kernel.active_seat == local_seat:
		_update_snatch_bar()
	else:
		snatch_strip.visible = false

	# 7. Tailings Belt
	for child in belt_box.get_children():
		child.queue_free()
	if kernel.tailings_belt.is_empty():
		belt_box.add_child(_make_label("(empty)", DeepPalette.INK_MUTED, 11))
	else:
		for i in range(kernel.tailings_belt.size()):
			var tile: Dictionary = kernel.tailings_belt[i]
			var tb := Button.new()
			tb.text = "%s %s" % [String(tile["symbol"]), String(tile["short"])]
			tb.custom_minimum_size = Vector2(56, 30)
			_style_button(tb, Color("#242934"), DeepPalette.seam_color(String(tile.get("seam", "gold"))), DeepPalette.INK_WARM)
			var belt_idx: int = i
			tb.disabled = (kernel.phase != RulesKernel.PHASE_DIG or kernel.active_seat != local_seat)
			tb.pressed.connect(func() -> void:
				sfx.unlock_on_gesture()
				_dispatch_local("fish_belt", {"belt_index": belt_idx})
			)
			belt_box.add_child(tb)

	# 8. Player Hand (compact overlapping fan; selected cards lift on top)
	for child in hand_tray.get_children():
		child.queue_free()
	var my_hand: Array = kernel.clans[local_seat]["hand"]
	for i in range(my_hand.size()):
		var card: Dictionary = my_hand[i]
		var cv := CardView.new()
		var uid: int = int(card["uid"])
		var is_sel: bool = selected_uids.has(uid)
		cv.setup(card, kernel.active_seam, is_sel, reduced_motion)
		cv.z_index = 10 + i if is_sel else i
		cv.card_tapped.connect(_on_card_tapped)
		hand_tray.add_child(cv)
	call_deferred("_layout_hand_fan")

	# 9. Contextual Action Buttons (strictly <= 4, color-coded by role)
	_build_action_specs()
	for i in range(action_buttons.size()):
		var btn: Button = action_buttons[i]
		if i < current_action_specs.size():
			var spec: Dictionary = current_action_specs[i]
			var reason: String = String(spec.get("disabled_reason", ""))
			var act_t: String = String(spec.get("type", ""))
			btn.visible = true
			btn.disabled = reason != ""
			btn.text = "%d: %s" % [i + 1, String(spec["label"])]
			btn.tooltip_text = reason if reason != "" else String(spec.get("detail", ""))
			if act_t == "blast_bomb" or act_t == "snatch_kong" or (act_t == "bid_claim" and bool(spec.get("payload", {}).get("alone", false))):
				_style_button(btn, Color("#5e242a"), DeepPalette.GOLD_BRASS, DeepPalette.INK_WARM)
			elif act_t == "sound_horn" or act_t == "meld" or act_t == "layoff" or act_t == "snatch_pong":
				_style_button(btn, Color("#24453a"), Color("#7ee09f"), DeepPalette.INK_WARM)
			elif act_t == "bid_pass" or act_t == "snatch_skip" or act_t == "bet_none":
				_style_button(btn, Color("#262230"), DeepPalette.INK_MUTED * Color(1, 1, 1, 0.5), DeepPalette.INK_WARM)
			else:
				_style_button(btn, Color("#254a4f"), DeepPalette.GOLD_BRASS, DeepPalette.INK_WARM)
		else:
			btn.visible = false


func _refresh_slag_meter() -> void:
	var my_slag: int = kernel.compute_slag(local_seat)
	var border_col: Color
	var text_col: Color
	var band_txt: String
	if my_slag <= RulesKernel.KNOCK_SLAG_LIMIT:
		border_col = Color("#63c785")
		text_col = Color("#7ee09f")
		band_txt = "HORN READY"
	elif my_slag <= 16:
		border_col = DeepPalette.HEARTH_AMBER
		text_col = DeepPalette.HEARTH_AMBER
		band_txt = "CAUTION"
	else:
		border_col = DeepPalette.DANGER_CORAL
		text_col = DeepPalette.DANGER_CORAL
		band_txt = "DANGER"

	slag_label.text = "SLAG %d | %s" % [my_slag, band_txt]
	slag_label.add_theme_color_override("font_color", text_col)
	var sb := slag_badge.get_theme_stylebox("panel") as StyleBoxFlat
	if sb:
		sb.border_color = border_col


func _refresh_trick_strip() -> void:
	for child in trick_box.get_children():
		child.queue_free()

	if kernel.phase == RulesKernel.PHASE_ASSAY:
		if kernel.assay_results.is_empty():
			trick_box.add_child(_make_label("Vault unsealing - crack 3 buried tiles", DeepPalette.GOLD_BRASS, 11))
		else:
			for r in kernel.assay_results:
				var t: Dictionary = r["tile"]
				var delta_v: int = int(r["delta"])
				var is_trap: bool = bool(t.get("is_trap", false))
				var col: Color = DeepPalette.DANGER_CORAL if is_trap else DeepPalette.GOLD_BRASS
				var pill := _make_pill_panel(Color("#1d1822"), col)
				pill.add_child(_make_label("%s %+dg" % [String(t["short"]), delta_v], col, 10))
				trick_box.add_child(pill)
		return

	var summary: Array[Dictionary] = kernel.get_trick_summary()
	if summary.is_empty():
		var lead_name: String = String(kernel.clans[kernel.active_seat]["clan"]) if kernel.active_seat >= 0 and kernel.active_seat < kernel.clans.size() else ""
		var idle_txt: String = "Lead: %s" % lead_name if kernel.phase == RulesKernel.PHASE_DIG else "Phase: %s" % kernel.phase.to_upper()
		trick_box.add_child(_make_label(idle_txt, DeepPalette.INK_MUTED, 11))
		return

	for item in summary:
		var s: int = int(item["seat"])
		var clan_col: Color = DeepPalette.CLAN_COLORS[s % DeepPalette.CLAN_COLORS.size()]
		var is_win: bool = bool(item["is_winning"])
		var bg_c: Color = Color("#2d261a") if is_win else DeepPalette.PANEL_SLATE
		var border_c: Color = DeepPalette.GOLD_BRASS if is_win else clan_col
		var pill := _make_pill_panel(bg_c, border_c)
		var win_prefix: String = "* " if is_win else ""
		var lbl := _make_label(win_prefix + String(item["summary"]), DeepPalette.GOLD_BRASS if is_win else clan_col, 10)
		pill.add_child(lbl)
		trick_box.add_child(pill)


func _refresh_turn_banner() -> void:
	if turn_label == null:
		return
	var my_turn: bool = (kernel.active_seat == local_seat)
	var actor_name: String = String(kernel.clans[kernel.active_seat]["clan"]) if kernel.active_seat >= 0 and kernel.active_seat < kernel.clans.size() else ""
	var txt: String = ""
	var col: Color = DeepPalette.GOLD_BRASS
	match kernel.phase:
		RulesKernel.PHASE_BID:
			txt = "YOUR TURN - BID FOR FOREMAN (OR PASS)" if my_turn else "%s IS BIDDING..." % actor_name.to_upper()
		RulesKernel.PHASE_SEAM:
			txt = "FOREMAN - PICK ACTIVE SEAM (SETS BOWERS)" if kernel.foreman_seat == local_seat else "%s PICKING SEAM..." % actor_name.to_upper()
		RulesKernel.PHASE_BURY:
			txt = "FOREMAN - TAP 3 CARDS TO SEAL IN VAULT (%d/3)" % selected_uids.size() if kernel.foreman_seat == local_seat else "%s SEALING THE VAULT..." % actor_name.to_upper()
		RulesKernel.PHASE_SNATCH:
			txt = "SNATCH WINDOW! CLAIM FROM BELT NOW!" if my_turn else "%s CHECKING BELT..." % actor_name.to_upper()
			col = DeepPalette.DANGER_CORAL
		RulesKernel.PHASE_DIG:
			txt = "YOUR TURN - TAP A CARD, THEN PRESS 1: DIG" if my_turn else "%s IS DIGGING..." % actor_name.to_upper()
			col = DeepPalette.TEAL_VEIN if my_turn else DeepPalette.INK_MUTED
		RulesKernel.PHASE_SIDE_BET:
			txt = "TAVERN SIDE-CLAIM - WAGER 10g ON THE VAULT" if my_turn else "%s PLACING SIDE-CLAIM..." % actor_name.to_upper()
		RulesKernel.PHASE_ASSAY:
			txt = "CRACK THE SEALED VAULT! TAP TO REVEAL"
		RulesKernel.PHASE_SUMMARY:
			txt = "EXPEDITION COMPLETE - TAP NEXT DELVE"
		RulesKernel.PHASE_MATCH_OVER:
			var w: String = String(kernel.clans[kernel.match_winner_seat]["clan"]) if kernel.match_winner_seat >= 0 else "Winner"
			txt = "CROWN WON BY %s! TAP PLAY AGAIN" % w.to_upper()
	turn_label.text = txt
	turn_label.add_theme_color_override("font_color", col)


func _layout_hand_fan() -> void:
	if hand_tray == null:
		return
	var cards: Array = hand_tray.get_children()
	var count: int = cards.size()
	if count == 0:
		return
	var avail_w: float = maxf(64.0, hand_tray.size.x)
	var avail_h: float = maxf(104.0, hand_tray.size.y)
	var card_w: float = 74.0 if avail_w >= 420.0 else 60.0
	var card_h: float = 108.0 if avail_w >= 420.0 else 88.0
	var step: float = minf(card_w + 6.0, (avail_w - card_w - 8.0) / maxf(1.0, float(count - 1)))
	if count == 1:
		step = 0.0
	var total_w: float = card_w + step * float(count - 1)
	var start_x: float = (avail_w - total_w) * 0.5
	var base_y: float = maxf(18.0, (avail_h - card_h) * 0.5 + 8.0)
	var mid_idx: float = float(count - 1) * 0.5

	for i in range(count):
		var c: Control = cards[i] as Control
		if c == null:
			continue
		var norm: float = 0.0 if count <= 1 else (float(i) - mid_idx) / maxf(1.0, mid_idx)
		var arc_y: float = 0.0 if reduced_motion else (norm * norm * 6.0)
		c.size = Vector2(card_w, card_h)
		c.position = Vector2(start_x + step * float(i), base_y + arc_y)
		if c is CardView:
			(c as CardView).set_fan_tilt(norm * 5.0)


func _build_action_specs() -> void:
	current_action_specs.clear()
	var my_turn: bool = (kernel.active_seat == local_seat)

	match kernel.phase:
		RulesKernel.PHASE_BID:
			if not my_turn:
				return
			for offer in kernel.get_legal_offers(local_seat):
				var oid: String = String(offer["id"])
				var act_type: String = "bid_pass" if oid == "bid_pass" else "bid_claim"
				var pl: Dictionary = {}
				if oid == "bid_2":
					pl = {"bid": 2, "alone": false}
				elif oid == "bid_3":
					pl = {"bid": 3, "alone": false}
				elif oid == "bid_alone":
					pl = {"bid": 4, "alone": true}
				current_action_specs.append({
					"label": offer["label"],
					"detail": offer["detail"],
					"disabled_reason": offer["disabled_reason"],
					"type": act_type,
					"payload": pl,
				})

		RulesKernel.PHASE_SEAM:
			if kernel.foreman_seat != local_seat:
				return
			for offer in kernel.get_legal_offers(local_seat):
				var seam_id: String = String(offer["id"]).replace("seam_", "")
				current_action_specs.append({
					"label": offer["label"],
					"detail": offer["detail"],
					"disabled_reason": "",
					"type": "pick_seam",
					"payload": {"seam": seam_id},
				})

		RulesKernel.PHASE_BURY:
			if kernel.foreman_seat != local_seat:
				return
			var ok_three: bool = selected_uids.size() == 3
			current_action_specs.append({
				"label": "Seal Vault (%d/3)" % selected_uids.size(),
				"detail": "Hide 3 tiles for Turn 5 Vault Break",
				"disabled_reason": "" if ok_three else "Tap 3 cards to seal in Vault",
				"type": "bury_vault",
				"payload": {"uids": selected_uids.duplicate()},
			})

		RulesKernel.PHASE_SNATCH:
			if not my_turn:
				return
			for offer in kernel.get_legal_offers(local_seat):
				current_action_specs.append({
					"label": offer["label"],
					"detail": offer["detail"],
					"disabled_reason": "",
					"type": offer["id"],
					"payload": {},
				})

		RulesKernel.PHASE_DIG:
			if not my_turn:
				return
			var my_hand: Array = kernel.clans[local_seat]["hand"]
			var pick_uid: int = selected_uids[0] if selected_uids.size() == 1 else (int(my_hand[0]["uid"]) if my_hand.size() > 0 else -1)
			current_action_specs.append({
				"label": "Dig Card",
				"detail": "Send dwarf with selected card",
				"disabled_reason": "" if pick_uid >= 0 else "No cards left",
				"type": "play_card",
				"payload": {"uid": pick_uid},
			})

			var melds: Array[Dictionary] = kernel.find_meld_sets(my_hand)
			var layoffs: Array[Dictionary] = kernel.find_layoff_options(local_seat)
			if melds.size() > 0:
				current_action_specs.append({
					"label": "Meld Rail",
					"detail": melds[0]["label"],
					"disabled_reason": "",
					"type": "meld",
					"payload": {"uids": melds[0]["uids"]},
				})
			elif layoffs.size() > 0:
				current_action_specs.append({
					"label": "Piggyback",
					"detail": layoffs[0]["label"],
					"disabled_reason": "",
					"type": "layoff",
					"payload": layoffs[0],
				})
			else:
				current_action_specs.append({
					"label": "Meld Rail",
					"detail": "Need 3 same rank or 3-card seam run",
					"disabled_reason": "No legal Trio or Run in hand",
					"type": "meld",
					"payload": {},
				})

			var bomb: Dictionary = kernel.find_bomb_in_hand(my_hand)
			current_action_specs.append({
				"label": "Blast x2",
				"detail": bomb.get("label", "Need 4-of-a-kind or 2 Magma Drills"),
				"disabled_reason": "" if not bomb.is_empty() else "No Bomb or Magma Drill pair",
				"type": "blast_bomb",
				"payload": {},
			})

			var my_slag: int = kernel.compute_slag(local_seat)
			var can_horn: bool = kernel.can_sound_horn(local_seat)
			current_action_specs.append({
				"label": "Horn (%d)" % my_slag,
				"detail": "Escape early (beware rival Undercut!)",
				"disabled_reason": "" if can_horn else "Need Slag <= %d at turn start" % RulesKernel.KNOCK_SLAG_LIMIT,
				"type": "sound_horn",
				"payload": {},
			})

		RulesKernel.PHASE_SIDE_BET:
			if not my_turn:
				return
			for offer in kernel.get_legal_offers(local_seat):
				current_action_specs.append({
					"label": offer["label"],
					"detail": offer["detail"],
					"disabled_reason": "",
					"type": offer["id"],
					"payload": {},
				})

		RulesKernel.PHASE_ASSAY:
			var left: int = kernel.sealed_vault.size() - kernel.assay_reveal_index
			var lbl: String = "Crack Tile (%d left)" % left if left > 0 else "Settle Gold"
			current_action_specs.append({
				"label": lbl,
				"detail": "Reveal buried Vault tile one by one",
				"disabled_reason": "",
				"type": "assay_next",
				"payload": {},
			})

		RulesKernel.PHASE_SUMMARY:
			current_action_specs.append({
				"label": "Next Delve",
				"detail": "Survey a deeper procedural mountain",
				"disabled_reason": "",
				"type": "next_expedition",
				"payload": {},
			})

		RulesKernel.PHASE_MATCH_OVER:
			current_action_specs.append({
				"label": "Play Again",
				"detail": "Start a fresh 3-delve match",
				"disabled_reason": "",
				"type": "restart_match",
				"payload": {},
			})
