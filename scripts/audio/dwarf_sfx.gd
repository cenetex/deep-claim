class_name DwarfSfx
extends Node

## Zero-sample procedural audio synthesis (AudioStreamGenerator).
## Obeys COMMANDMENTS #39: starts silent until first player gesture, gentle envelopes,
## physical-material sounds (pickaxe stone, wooden card snap, brass horn, anvil chime).

const SAMPLE_RATE: float = 22050.0

var player: AudioStreamPlayer
var playback: AudioStreamGeneratorPlayback
var unlocked: bool = false
var muted: bool = false
var active_voices: Array[Dictionary] = []
var rng := DeepRng.new(90210)


func _ready() -> void:
	player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = SAMPLE_RATE
	gen.buffer_length = 0.12
	player.stream = gen
	player.volume_db = -8.0
	add_child(player)


func unlock_on_gesture() -> void:
	if unlocked:
		return
	unlocked = true
	if not player.playing:
		player.play()
	playback = player.get_stream_playback() as AudioStreamGeneratorPlayback


func set_muted(value: bool) -> void:
	muted = value
	if player:
		player.volume_db = -80.0 if muted else -8.0


func play_cue(cue: String) -> void:
	if not unlocked or muted:
		return
	var jitter: float = 0.95 + (float(rng.next_int(100)) / 1000.0)
	match cue:
		"card_lift":
			_spawn_voice(260.0 * jitter, 340.0 * jitter, 0.06, 0.22, "wood")
		"card_play":
			_spawn_voice(190.0 * jitter, 120.0 * jitter, 0.09, 0.30, "wood")
		"dig_pick":
			_spawn_voice(640.0 * jitter, 420.0 * jitter, 0.09, 0.24, "stone")
		"pick_combo":
			_spawn_voice(780.0 * jitter, 1140.0 * jitter, 0.11, 0.28, "bell")
		"dash":
			_spawn_voice(260.0, 560.0, 0.14, 0.28, "wood")
		"bump":
			_spawn_voice(180.0, 82.0, 0.18, 0.38, "thump")
			_spawn_voice(520.0, 340.0, 0.12, 0.24, "stone")
		"brace":
			_spawn_voice(240.0, 320.0, 0.12, 0.28, "wood")
		"fuse":
			_spawn_voice(920.0, 1280.0, 0.10, 0.20, "stone")
		"splash":
			_spawn_voice(380.0, 210.0, 0.16, 0.26, "wood")
		"vault_open":
			_spawn_voice(220.0, 330.0, 0.24, 0.32, "brass")
			_spawn_voice(440.0, 660.0, 0.30, 0.28, "bell")
		"meld":
			_spawn_voice(440.0, 554.0, 0.14, 0.26, "bell")
			_spawn_voice(659.0, 659.0, 0.18, 0.20, "bell")
		"snatch":
			_spawn_voice(520.0, 780.0, 0.16, 0.34, "bell")
		"blast":
			_spawn_voice(110.0, 42.0, 0.28, 0.45, "thump")
		"horn":
			_spawn_voice(220.0, 293.0, 0.32, 0.34, "brass")
		"assay_hit":
			_spawn_voice(587.0 * jitter, 880.0 * jitter, 0.20, 0.30, "bell")
		"assay_trap":
			_spawn_voice(170.0, 95.0, 0.24, 0.32, "thump")
		"pot_double":
			_spawn_voice(293.66, 440.0, 0.22, 0.28, "brass")
			_spawn_voice(440.0, 587.33, 0.28, 0.26, "brass")
		"coin":
			_spawn_voice(980.0 * jitter, 1320.0 * jitter, 0.12, 0.22, "bell")


func _spawn_voice(f0: float, f1: float, dur: float, amp: float, timbre: String) -> void:
	if active_voices.size() > 8:
		active_voices.pop_front()
	active_voices.append({
		"f0": f0,
		"f1": f1,
		"dur": dur,
		"t": 0.0,
		"phase": 0.0,
		"amp": amp,
		"timbre": timbre,
	})


func _process(_delta: float) -> void:
	if not unlocked or playback == null:
		return
	var frames: int = playback.get_frames_available()
	if frames <= 0:
		return
	var dt: float = 1.0 / SAMPLE_RATE
	for _i in range(frames):
		var mix: float = 0.0
		for v_idx in range(active_voices.size() - 1, -1, -1):
			var v: Dictionary = active_voices[v_idx]
			var t: float = float(v["t"])
			var dur: float = float(v["dur"])
			if t >= dur:
				active_voices.remove_at(v_idx)
				continue
			var p: float = t / dur
			var freq: float = lerpf(float(v["f0"]), float(v["f1"]), p)
			var ph: float = float(v["phase"]) + TAU * freq * dt
			v["phase"] = ph
			v["t"] = t + dt

			var env: float = sin(minf(1.0, p * 8.0) * PI * 0.5) * pow(1.0 - p, 1.8)
			var sample: float = 0.0
			match String(v["timbre"]):
				"bell":
					sample = sin(ph) * 0.65 + sin(ph * 2.76) * 0.25 + sin(ph * 4.1) * 0.10
				"brass":
					sample = sin(ph) * 0.55 + sin(ph * 2.0) * 0.30 + sin(ph * 3.0) * 0.15
				"stone":
					sample = sin(ph) * 0.5 + sin(ph * 1.62) * 0.35 + sin(ph * 3.4) * 0.15
				"thump":
					sample = sin(ph) * 0.8 + sin(ph * 0.5) * 0.2
				_:
					sample = sin(ph) * 0.75 + sin(ph * 2.1) * 0.25
			mix += sample * env * float(v["amp"])
		mix = clampf(mix, -0.85, 0.85)
		playback.push_frame(Vector2(mix, mix))
