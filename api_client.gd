extends Node

# URL backend Go di Railway (HTTPS, tanpa trailing slash)
const API_BASE_URL: String = "https://cuci-piring-production.up.railway.app"
const MAX_PLAYER_NAME_LEN: int = 32

# Sinyal hasil request asinkron untuk dikonsumsi scene menu & gameplay
signal score_submitted(success: bool, data: Dictionary)
signal leaderboard_loaded(success: bool, entries: Array)

# Menyimpan nama pemain terakhir dalam satu sesi agar tidak perlu mengetik ulang
var last_player_name: String = "Player"

var _warmup_http: HTTPRequest
var _submit_http: HTTPRequest
var _leaderboard_http: HTTPRequest

func _ready() -> void:
	# Buat 3 node HTTPRequest terpisah agar request bersamaan tidak saling bentrok (ERR_BUSY)
	# Wajib use_threads = false supaya kompatibel dengan export Web/HTML5 tanpa Thread Support
	_warmup_http = _create_http_node("WarmupHTTP", 15.0)
	_submit_http = _create_http_node("SubmitHTTP", 12.0)
	_leaderboard_http = _create_http_node("LeaderboardHTTP", 12.0)

	_submit_http.request_completed.connect(_on_submit_completed)
	_leaderboard_http.request_completed.connect(_on_leaderboard_completed)

func _create_http_node(node_name: String, timeout_sec: float) -> HTTPRequest:
	var http := HTTPRequest.new()
	http.name = node_name
	http.use_threads = false
	http.timeout = timeout_sec
	add_child(http)
	return http

# Pemanasan diam-diam ke /healthz saat menu dibuka agar server tidak lambat di request pertama
func warmup() -> void:
	if _warmup_http == null:
		return
	if _warmup_http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var err := _warmup_http.request(API_BASE_URL + "/healthz", PackedStringArray(), HTTPClient.METHOD_GET)
	if err != OK:
		# Abaikan kegagalan warmup agar game tetap lancar secara offline
		return

# Mengirim skor ronde ke POST /api/score
func submit_score(player_name: String, clean_count: int, duration_sec: int) -> void:
	var clean_name := player_name.strip_edges()
	if clean_name.is_empty():
		clean_name = "Player"
	if clean_name.length() > MAX_PLAYER_NAME_LEN:
		clean_name = clean_name.left(MAX_PLAYER_NAME_LEN)

	var safe_clean := maxi(0, clean_count)
	var safe_duration := maxi(1, duration_sec)
	last_player_name = clean_name

	if _submit_http == null:
		call_deferred("emit_signal", "score_submitted", false, {"error": "Client HTTP belum siap."})
		return

	if _submit_http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		_submit_http.cancel_request()

	var payload := {
		"player_name": clean_name,
		"clean_count": safe_clean,
		"duration_sec": safe_duration,
	}
	var body := JSON.stringify(payload)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _submit_http.request(API_BASE_URL + "/api/score", headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		call_deferred("emit_signal", "score_submitted", false, {"error": "Tidak dapat mengirim permintaan ke server."})

# Mengambil daftar Top N leaderboard dari GET /api/leaderboard?limit=N
func fetch_leaderboard(limit: int = 10) -> void:
	var safe_limit := clampi(limit, 1, 50)
	if _leaderboard_http == null:
		call_deferred("emit_signal", "leaderboard_loaded", false, [])
		return

	if _leaderboard_http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		_leaderboard_http.cancel_request()

	var url := "%s/api/leaderboard?limit=%d" % [API_BASE_URL, safe_limit]
	var err := _leaderboard_http.request(url, PackedStringArray(), HTTPClient.METHOD_GET)
	if err != OK:
		call_deferred("emit_signal", "leaderboard_loaded", false, [])

func _on_submit_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		score_submitted.emit(false, {"error": "Koneksi ke server gagal atau timeout.", "status": response_code})
		return

	var text := body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if response_code >= 200 and response_code < 300 and parsed is Dictionary:
		score_submitted.emit(true, parsed as Dictionary)
		return

	var err_msg := "Server mengembalikan error (%d)." % response_code
	if parsed is Dictionary and (parsed as Dictionary).has("error"):
		err_msg = str((parsed as Dictionary)["error"])
	score_submitted.emit(false, {"error": err_msg, "status": response_code})

func _on_leaderboard_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		leaderboard_loaded.emit(false, [])
		return

	var text := body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		leaderboard_loaded.emit(false, [])
		return

	var entries_val: Variant = (parsed as Dictionary).get("entries", [])
	if not (entries_val is Array):
		leaderboard_loaded.emit(false, [])
		return

	leaderboard_loaded.emit(true, entries_val as Array)
