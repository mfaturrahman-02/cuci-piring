extends Node

# URL WebSocket backend Go di Railway (wajib wss:// untuk GitHub Pages HTTPS)
const WS_BASE_URL: String = "wss://cuci-piring-production.up.railway.app/ws"
const CONNECT_TIMEOUT_SEC: float = 10.0

signal lobby_updated(room_code: String, players: Array, countdown: int)
signal round_started(duration_sec: int, players: Array)
signal state_updated(remaining_sec: int, players: Array)
signal round_ended(winner: String, is_draw: bool, players: Array)
signal disconnected(reason: String)
signal connection_error(message: String)

var _peer: WebSocketPeer = WebSocketPeer.new()
var _is_active: bool = false
var _was_open: bool = false
var _connect_elapsed: float = 0.0

var is_multiplayer: bool = false
var room_code: String = ""
var local_player_name: String = "Player"
var round_duration_sec: int = 60
var latest_players: Array = []

func _process(delta: float) -> void:
	if not _is_active:
		return

	_peer.poll()
	var state := _peer.get_ready_state()

	match state:
		WebSocketPeer.STATE_CONNECTING:
			_connect_elapsed += delta
			if _connect_elapsed >= CONNECT_TIMEOUT_SEC:
				_fail_connection("Koneksi timeout. Server mungkin sedang bangun, coba lagi.")
		WebSocketPeer.STATE_OPEN:
			if not _was_open:
				_was_open = true
			while _peer.get_available_packet_count() > 0:
				var raw := _peer.get_packet().get_string_from_utf8()
				_handle_server_message(raw)
		WebSocketPeer.STATE_CLOSING:
			pass
		WebSocketPeer.STATE_CLOSED:
			var close_code := _peer.get_close_code()
			var close_reason := _peer.get_close_reason()
			var opened_before := _was_open
			_reset_socket_state()
			if opened_before:
				var msg := close_reason if not close_reason.is_empty() else "Koneksi terputus (%d)." % close_code
				disconnected.emit(msg)
			else:
				var err_msg := close_reason if not close_reason.is_empty() else "Gagal masuk room (penuh / sedang main / kode tidak valid)."
				connection_error.emit(err_msg)

func connect_to_room(target_room: String, player_name: String) -> void:
	leave_room()

	var clean_name := player_name.strip_edges()
	if clean_name.is_empty():
		clean_name = "Player"
	if clean_name.length() > 32:
		clean_name = clean_name.left(32)

	var clean_room := target_room.strip_edges().to_upper()
	local_player_name = clean_name
	room_code = clean_room
	is_multiplayer = true
	latest_players = []
	_was_open = false
	_connect_elapsed = 0.0

	var api := get_node_or_null("/root/ApiClient")
	if api != null:
		api.last_player_name = clean_name

	var url := "%s?room=%s&name=%s" % [WS_BASE_URL, clean_room.uri_encode(), clean_name.uri_encode()]
	_peer = WebSocketPeer.new()
	var err := _peer.connect_to_url(url)
	if err != OK:
		_reset_socket_state()
		is_multiplayer = false
		call_deferred("emit_signal", "connection_error", "Tidak dapat memulai koneksi WebSocket.")
		return

	_is_active = true

func send_plate_done() -> void:
	if not _is_active or _peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_peer.send_text(JSON.stringify({"type": "plate_done"}))

func leave_room() -> void:
	if _is_active:
		var state := _peer.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN or state == WebSocketPeer.STATE_CONNECTING:
			_peer.close(1000, "player left")
	_reset_socket_state()
	is_multiplayer = false
	room_code = ""
	latest_players = []

func _reset_socket_state() -> void:
	_is_active = false
	_was_open = false
	_connect_elapsed = 0.0

func _fail_connection(msg: String) -> void:
	if _peer.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_peer.close()
	_reset_socket_state()
	is_multiplayer = false
	connection_error.emit(msg)

func _handle_server_message(raw: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	var msg := parsed as Dictionary
	var msg_type := str(msg.get("type", ""))

	match msg_type:
		"lobby_state":
			room_code = str(msg.get("room", room_code))
			var players_val: Variant = msg.get("players", [])
			var players: Array = players_val as Array if players_val is Array else []
			latest_players = players
			var countdown := int(msg.get("countdown", 0))
			lobby_updated.emit(room_code, players, countdown)
		"round_start":
			round_duration_sec = int(msg.get("duration_sec", 60))
			var players_val: Variant = msg.get("players", [])
			var players: Array = players_val as Array if players_val is Array else []
			latest_players = players
			round_started.emit(round_duration_sec, players)
		"state_update":
			var remaining := int(msg.get("remaining_sec", 0))
			var players_val: Variant = msg.get("players", [])
			var players: Array = players_val as Array if players_val is Array else []
			latest_players = players
			state_updated.emit(remaining, players)
		"round_end":
			var winner := str(msg.get("winner", ""))
			var is_draw := bool(msg.get("is_draw", false))
			var players_val: Variant = msg.get("players", [])
			var players: Array = players_val as Array if players_val is Array else []
			latest_players = players
			round_ended.emit(winner, is_draw, players)

# Membuat kode room acak 4 huruf besar yang mudah dibaca (tanpa I/O)
static func generate_room_code() -> String:
	const ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ"
	var code := ""
	for _i in range(4):
		code += ALPHABET[randi() % ALPHABET.length()]
	return code
