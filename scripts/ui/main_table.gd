class_name MainTable
extends Control

## Zero-scroll, mobile-first table controller for Deep Claim.
## Obeys UX_GUIDE & COMMANDMENTS:
## - Instant offline solo play (zero login wall).
## - Unified tap grammar: tap card to select/deselect, tap contextual action underneath.
## - Max 4 action buttons at once; disabled buttons always state why.
## - Persisted reduced_motion setting in user://settings.cfg.
## - Zero free-text chat inputs (4 dwarf stamp emotes only).
## - Exact chance & payout math shown openly.

const SETTINGS_PATH := "user://settings.cfg"
const BOT_STEP_DELAY := 0.55
const SNATCH_WINDOW_SEC := 2.5

var kernel := RulesKernel.new()
var sfx := DwarfSfx.new()
var lobby := BlaziumLobbyClient.new()

var local_seat: int = 0
var selected_uids: Array[int] = []
var reduced_motion: bool = false
var bot_timer: float = 0.0
var snatch_timer: float = 0.0
var status_banner: String = ""

# Layout containers
var root_box: VBoxContainer
var pot_label: Label
var pillar_label: Label
var lobby_label: Label
var clan_strip: HBoxContainer
var diorama: MountainDiorama
var chronicle_label: Label
var math_label: Label
var belt_box: HBoxContainer
var hand_tray: Control
var action_row: HBoxContainer
var emote_row: HBoxContainer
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

	root_box = VBoxContainer.new()
	root_box.add_theme_constant_override("separation", 5)
	margin.add_child(root_box)

	# 1. Top instrument bar: Pot, Pillars, Lobby status
	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 8)
	root_box.add_child(top_bar)

	pot_label = _make_label("POT: 100g [x1]", DeepPalette.GOLD_BRASS, 14)
	pot_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(pot_label)

	pillar_label = _make_label("PILLARS: 12/12", DeepPalette.TEAL_VEIN, 13)
	top_bar.add_child(pillar_label)

	# 2. 4-Clan compact scoreboard strip
	clan_strip = HBoxContainer.new()
	clan_strip.add_theme_constant_override("separation", 4)
	root_box.add_child(clan_strip)

	# 3. Live 5-Layer Painted Mountain Cutaway Diorama
	diorama = MountainDiorama.new()
	diorama.size_flags_vertical = Control.SIZE_EXPAND_FILL
	diorama.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_box.add_child(diorama)

	# 4. Chronicle beat + transparent chance/payout math line
	chronicle_label = _make_label("", DeepPalette.INK_WARM, 12)
	chronicle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root_box.add_child(chronicle_label)

	math_label = _make_label("", DeepPalette.INK_MUTED, 11)
	math_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root_box.add_child(math_label)

	# 5. Tailings Belt (open discard conveyor for Snatch & 500 Rummy fishing)
	var belt_wrap := HBoxContainer.new()
	belt_wrap.add_theme_constant_override("separation", 6)
	root_box.add_child(belt_wrap)
	belt_wrap.add_child(_make_label("BELT:", DeepPalette.INK_MUTED, 11))
	belt_box = HBoxContainer.new()
	belt_box.add_theme_constant_override("separation", 4)
	belt_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	belt_wrap.add_child(belt_box)

	# 6. Compact overlapping fanned hand tray (fits 7-10 cards cleanly inside 390px with zero scroll)
	hand_tray = Control.new()
	hand_tray.custom_minimum_size = Vector2(0, 108)
	hand_tray.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hand_tray.resized.connect(_layout_hand_fan)
	root_box.add_child(hand_tray)

	# 7. Contextual action bar (strict cap: 4 buttons, min 44px tap height)
	action_row = HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 6)
	root_box.add_child(action_row)
	for i in range(4):
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 44)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var idx: int = i
		btn.pressed.connect(func() -> void: _on_action_button_pressed(idx))
		action_row.add_child(btn)
		action_buttons.append(btn)

	# 8. Compact footer: Dwarf Stamp Emotes (no free text chat!) + Settings + New Delve
	emote_row = HBoxContainer.new()
	emote_row.add_theme_constant_override("separation", 4)
	root_box.add_child(emote_row)

	for stamp in CardDefs.EMOTE_STAMPS:
		var eb := Button.new()
		eb.text = String(stamp["glyph"])
		eb.tooltip_text = String(stamp["label"])
		eb.custom_minimum_size = Vector2(36, 32)
		var sid: String = String(stamp["id"])
		eb.pressed.connect(func() -> void: _send_emote(sid))
		emote_row.add_child(eb)

	lobby_label = _make_label("Offline Solo", DeepPalette.INK_MUTED, 10)
	lobby_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	emote_row.add_child(lobby_label)

	var motion_btn := Button.new()
	motion_btn.text = "Motion: Off" if reduced_motion else "Motion: On"
	motion_btn.custom_minimum_size = Vector2(0, 32)
	motion_btn.pressed.connect(func() -> void:
		sfx.unlock_on_gesture()
		reduced_motion = not reduced_motion
		_save_settings()
		motion_btn.text = "Motion: Off" if reduced_motion else "Motion: On"
		_refresh_ui()
	)
	emote_row.add_child(motion_btn)

	var seed_btn := Button.new()
	seed_btn.text = "New Seed"
	seed_btn.custom_minimum_size = Vector2(0, 32)
	seed_btn.pressed.connect(func() -> void:
		sfx.unlock_on_gesture()
		var next_seed: int = DeepRng.hash_string(str(Time.get_ticks_usec()))
		lobby.start_offline(next_seed)
	)
	emote_row.add_child(seed_btn)


func _make_label(txt: String, col: Color, font_size: int) -> Label:
	var lbl := Label.new()
	lbl.text = txt
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_font_size_override("font_size", font_size)
	return lbl


func _on_lobby_status(status_text: String) -> void:
	if lobby_label:
		lobby_label.text = status_text


func _on_match_synced(seed_val: int, my_seat: int, human_seats: Array[int]) -> void:
	local_seat = my_seat
	selected_uids.clear()
	kernel.start_match(seed_val, human_seats)
	_refresh_ui()


func _on_remote_action(seat: int, action_type: String, payload: Dictionary) -> void:
	var res: Dictionary = kernel.commit_action(seat, action_type, payload)
	if res.get("ok", false):
		_play_event_cues(res.get("events", []))
		_refresh_ui()


func _process(delta: float) -> void:
	if kernel.clans.is_empty():
		return

	# Auto-skip Snatch window after 2.5s so 4P mobile pace stays brisk!
	if kernel.phase == RulesKernel.PHASE_SNATCH and kernel.active_seat == local_seat:
		snatch_timer += delta
		if snatch_timer >= SNATCH_WINDOW_SEC:
			snatch_timer = 0.0
			_dispatch_local("snatch_skip", {})
			return
	else:
		snatch_timer = 0.0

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
					_refresh_ui()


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
			"horn":
				sfx.play_cue("horn")
			"collapse":
				sfx.play_cue("blast")
			"assay_flip":
				sfx.play_cue("assay_hit")
			"expedition_settled":
				sfx.play_cue("coin")
			_:
				sfx.play_cue("card_play")


func _refresh_ui() -> void:
	if kernel.clans.is_empty():
		return

	# 1. Top Pot & Pillars bar
	pot_label.text = "POT: %dg [x%d]  •  Delve %d/%d  •  Turn %d/%d" % [
		kernel.pot_gold, kernel.pot_multiplier,
		kernel.expedition, RulesKernel.EXPEDITIONS_PER_MATCH,
		mini(kernel.turn_index + 1, RulesKernel.MAX_TURNS), RulesKernel.MAX_TURNS,
	]
	var p_now: int = int(kernel.mountain.get("pillars", 12))
	var p_max: int = int(kernel.mountain.get("max_pillars", 12))
	pillar_label.text = "PILLARS: %d/%d" % [p_now, p_max]
	pillar_label.add_theme_color_override("font_color", DeepPalette.DANGER_CORAL if p_now <= 3 else DeepPalette.TEAL_VEIN)

	# 2. Clan badges (Gold, Slag, Tricks, Rails, Foreman crown)
	for child in clan_strip.get_children():
		child.queue_free()
	for s in range(RulesKernel.MAX_SEATS):
		var c: Dictionary = kernel.clans[s]
		var tag: String = "★" if s == kernel.foreman_seat else ""
		var esc: String = " [UP]" if bool(c["escaped"]) else ""
		var active_mark: String = ">" if s == kernel.active_seat else ""
		var txt: String = "%s%s%s %dg\nW:%d S:%d R:%d%s" % [
			active_mark, tag, String(c["clan"]).substr(0, 6), int(c["gold"]),
			int(c["tricks_won"]), kernel.compute_slag(s), c["rails"].size(), esc
		]
		var col: Color = DeepPalette.CLAN_COLORS[s] if s == kernel.active_seat else DeepPalette.INK_MUTED
		var lbl := _make_label(txt, col, 10)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		clan_strip.add_child(lbl)

	# 3. Cutaway Mountain Diorama
	diorama.set_state(kernel.mountain, kernel.active_seam, kernel.foreman_seat, reduced_motion)

	# 4. Chronicle & Math note
	var last_line: String = kernel.chronicle[kernel.chronicle.size() - 1] if kernel.chronicle.size() > 0 else ""
	chronicle_label.text = status_banner if status_banner != "" else last_line
	math_label.text = kernel.last_math_note

	# 5. Tailings Belt
	for child in belt_box.get_children():
		child.queue_free()
	if kernel.tailings_belt.is_empty():
		belt_box.add_child(_make_label("(empty)", DeepPalette.INK_MUTED, 11))
	else:
		for i in range(kernel.tailings_belt.size()):
			var tile: Dictionary = kernel.tailings_belt[i]
			var tb := Button.new()
			tb.text = "%s %s" % [String(tile["symbol"]), String(tile["short"])]
			tb.custom_minimum_size = Vector2(54, 30)
			var belt_idx: int = i
			tb.disabled = (kernel.phase != RulesKernel.PHASE_DIG or kernel.active_seat != local_seat)
			tb.pressed.connect(func() -> void:
				sfx.unlock_on_gesture()
				_dispatch_local("fish_belt", {"belt_index": belt_idx})
			)
			belt_box.add_child(tb)

	# 6. Player Hand (compact overlapping fan; selected cards lift on top)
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

	# 7. Contextual Action Buttons (strictly <= 4)
	_build_action_specs()
	for i in range(action_buttons.size()):
		var btn: Button = action_buttons[i]
		if i < current_action_specs.size():
			var spec: Dictionary = current_action_specs[i]
			var reason: String = String(spec.get("disabled_reason", ""))
			btn.visible = true
			btn.disabled = reason != ""
			btn.text = "%d: %s" % [i + 1, String(spec["label"])]
			btn.tooltip_text = reason if reason != "" else String(spec.get("detail", ""))
		else:
			btn.visible = false


func _layout_hand_fan() -> void:
	if hand_tray == null:
		return
	var cards: Array = hand_tray.get_children()
	var count: int = cards.size()
	if count == 0:
		return
	var card_w: float = 60.0
	var card_h: float = 90.0
	var avail_w: float = maxf(card_w, hand_tray.size.x)
	var step: float = minf(card_w + 4.0, (avail_w - card_w) / maxf(1.0, float(count - 1)))
	if count == 1:
		step = 0.0
	var total_w: float = card_w + step * float(count - 1)
	var start_x: float = (avail_w - total_w) * 0.5
	for i in range(count):
		var c: Control = cards[i] as Control
		if c == null:
			continue
		c.size = Vector2(card_w, card_h)
		c.position = Vector2(start_x + step * float(i), 14.0)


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
