class_name BlaziumLobbyClient
extends Node

## Blazium Engine 4-player Scripted Lobby client.
## Offline-first: boots cleanly in Solo + AI Bots mode with zero login gate.
## When connected to Blazium Games Scripted Lobbies, orders bids/digs/snatches
## across up to 4 signed-in seats and handles mobile suspend/resume cleanly.

signal lobby_status_changed(status_text: String)
signal remote_action_received(seat: int, action_type: String, payload: Dictionary)
signal match_synced(seed_val: int, my_seat: int, human_seats: Array[int])

const DEFAULT_LOBBY_URL := "wss://lobby.blazium.online/"
const PING_INTERVAL_SEC := 5.0

var mode: String = "offline" # "offline" | "connecting" | "live"
var socket := WebSocketPeer.new()
var local_seat: int = 0
var match_seed: int = 20261215
var seq_seen: int = 0
var ping_timer: float = 0.0
var room_code: String = "deep-claim-table"


func start_offline(seed_val: int) -> void:
	_close_socket()
	mode = "offline"
	local_seat = 0
	match_seed = seed_val
	seq_seen = 0
	var offline_humans: Array[int] = [0]
	lobby_status_changed.emit("Solo vs 3 AI Clans")
	match_synced.emit(match_seed, 0, offline_humans)


func connect_blazium_lobby(ticket_url: String = DEFAULT_LOBBY_URL, code: String = "deep-claim-table") -> void:
	_close_socket()
	room_code = code
	var game_uid: String = str(ProjectSettings.get_setting("blazium/game/game_uid", ""))
	if game_uid == "" and ticket_url == DEFAULT_LOBBY_URL:
		# Honest status: never claim live connection without a configured game UID
		mode = "offline"
		lobby_status_changed.emit("Offline (set blazium/game/game_uid for live 4P)")
		return

	var err: Error = socket.connect_to_url(ticket_url)
	if err != OK:
		mode = "offline"
		lobby_status_changed.emit("Offline (lobby socket error %d)" % int(err))
		return
	mode = "connecting"
	lobby_status_changed.emit("Connecting to Blazium Lobby...")


func send_action(action_type: String, payload: Dictionary = {}) -> bool:
	if mode != "live":
		return false
	var envelope: Dictionary = {
		"action_id": "act",
		"params": {
			"type": action_type,
			"payload": payload,
			"q": seq_seen + 1,
		},
	}
	return socket.send_text(JSON.stringify(envelope)) == OK


func _process(delta: float) -> void:
	if mode == "offline":
		return
	socket.poll()
	var st: WebSocketPeer.State = socket.get_ready_state()

	if st == WebSocketPeer.STATE_OPEN:
		if mode == "connecting":
			mode = "live"
			lobby_status_changed.emit("Live Blazium 4P (%s)" % room_code)
			_send_raw({"action_id": "sync", "params": {}})
		ping_timer += delta
		if ping_timer >= PING_INTERVAL_SEC:
			ping_timer = 0.0
			_send_raw({"action_id": "ping", "params": {}})
		while socket.get_available_packet_count() > 0:
			var raw: String = socket.get_packet().get_string_from_utf8()
			_handle_packet(raw)
	elif st == WebSocketPeer.STATE_CLOSED:
		mode = "offline"
		lobby_status_changed.emit("Disconnected -> Offline Solo")


func _notification(what: int) -> void:
	## Mobile lifecycle handling (iOS/Android suspend sockets in background).
	if what == NOTIFICATION_APPLICATION_PAUSED and mode == "live":
		lobby_status_changed.emit("Paused (re-sync on return)")
	elif what == NOTIFICATION_APPLICATION_RESUMED and mode == "live":
		_send_raw({"action_id": "sync", "params": {}})


func _handle_packet(raw: String) -> void:
	var parsed = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var msg: Dictionary = parsed
	if msg.has("seed") and msg.has("seat"):
		match_seed = int(msg["seed"])
		local_seat = int(msg["seat"])
		seq_seen = int(msg.get("count", 0))
		var humans: Array[int] = []
		for s in msg.get("humans", [local_seat]):
			humans.append(int(s))
		match_synced.emit(match_seed, local_seat, humans)
		return
	if msg.get("t", "") == "act":
		var s_val: int = int(msg.get("seq", 0))
		if s_val > seq_seen:
			seq_seen = s_val
			remote_action_received.emit(
				int(msg.get("i", 0)),
				String(msg.get("action_type", "")),
				msg.get("payload", {})
			)


func _send_raw(data: Dictionary) -> void:
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		socket.send_text(JSON.stringify(data))


func _close_socket() -> void:
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		socket.close()
