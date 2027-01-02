extends Control

# Referensi node pada layar menu utama
@onready var logo: TextureRect = $Logo
@onready var start_button: TextureButton = $MenuButtons/StartButton
@onready var quit_button: TextureButton = $MenuButtons/QuitButton
@onready var ambient_bubbles: CPUParticles2D = $AmbientBubbles
@onready var fade_overlay: ColorRect = $FadeOverlay
@onready var bgm_player: AudioStreamPlayer = get_node_or_null("BgmPlayer") as AudioStreamPlayer
@onready var click_sfx: AudioStreamPlayer = get_node_or_null("ClickSfx") as AudioStreamPlayer
@onready var leaderboard_button: Button = $LeaderboardButton
@onready var leaderboard_overlay: Control = $LeaderboardOverlay
@onready var lb_status_label: Label = $LeaderboardOverlay/CenterContainer/Panel/VBox/StatusLabel
@onready var lb_rows_container: VBoxContainer = $LeaderboardOverlay/CenterContainer/Panel/VBox/ScrollContainer/RowsContainer
@onready var lb_refresh_button: Button = $LeaderboardOverlay/CenterContainer/Panel/VBox/ButtonRow/RefreshButton
@onready var lb_close_button: Button = $LeaderboardOverlay/CenterContainer/Panel/VBox/ButtonRow/CloseButton
@onready var multiplayer_button: Button = $MultiplayerButton
@onready var mp_overlay: Control = $MultiplayerOverlay
@onready var mp_name_input: LineEdit = $MultiplayerOverlay/CenterContainer/Panel/VBox/NameRow/NameInput
@onready var mp_create_button: Button = $MultiplayerOverlay/CenterContainer/Panel/VBox/CreateButton
@onready var mp_room_input: LineEdit = $MultiplayerOverlay/CenterContainer/Panel/VBox/JoinRow/RoomInput
@onready var mp_join_button: Button = $MultiplayerOverlay/CenterContainer/Panel/VBox/JoinRow/JoinButton
@onready var mp_room_code_label: Label = $MultiplayerOverlay/CenterContainer/Panel/VBox/RoomCodeLabel
@onready var mp_status_label: Label = $MultiplayerOverlay/CenterContainer/Panel/VBox/StatusLabel
@onready var mp_close_button: Button = $MultiplayerOverlay/CenterContainer/Panel/VBox/ButtonRow/CloseButton

var float_time: float = 0.0
var logo_base_y: float = 0.0
var is_transitioning: bool = false
var start_tween: Tween
var quit_tween: Tween

func _ready() -> void:
	# Pastikan kursor OS selalu tampil normal di layar menu
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	Input.set_custom_mouse_cursor(null)

	logo_base_y = logo.position.y
	logo.pivot_offset = logo.size / 2.0
	start_button.pivot_offset = start_button.size / 2.0
	quit_button.pivot_offset = quit_button.size / 2.0

	_setup_bubble_particles()

	# Hubungkan interaksi hover & klik tombol MULAI dan KELUAR
	start_button.mouse_entered.connect(_on_btn_hover.bind(start_button, true))
	start_button.mouse_exited.connect(_on_btn_hover.bind(start_button, false))
	start_button.pressed.connect(_on_start_pressed)

	quit_button.mouse_entered.connect(_on_btn_hover.bind(quit_button, true))
	quit_button.mouse_exited.connect(_on_btn_hover.bind(quit_button, false))
	quit_button.pressed.connect(_on_quit_pressed)

	leaderboard_button.pressed.connect(_on_leaderboard_button_pressed)
	lb_refresh_button.pressed.connect(_request_leaderboard)
	lb_close_button.pressed.connect(_on_leaderboard_close_pressed)

	multiplayer_button.pressed.connect(_on_multiplayer_button_pressed)
	mp_create_button.pressed.connect(_on_mp_create_pressed)
	mp_join_button.pressed.connect(_on_mp_join_pressed)
	mp_room_input.text_submitted.connect(func(_text: String) -> void: _on_mp_join_pressed())
	mp_close_button.pressed.connect(_on_mp_close_pressed)

	# Pemanasan backend Railway diam-diam & dengarkan sinyal leaderboard
	var api := _get_api_client()
	if api != null:
		if not api.leaderboard_loaded.is_connected(_on_leaderboard_loaded):
			api.leaderboard_loaded.connect(_on_leaderboard_loaded)
		api.warmup()

	# Hubungkan sinyal WebSocket multiplayer
	var ws := _get_ws_client()
	if ws != null:
		if not ws.lobby_updated.is_connected(_on_ws_lobby_updated):
			ws.lobby_updated.connect(_on_ws_lobby_updated)
		if not ws.round_started.is_connected(_on_ws_round_started):
			ws.round_started.connect(_on_ws_round_started)
		if not ws.connection_error.is_connected(_on_ws_error):
			ws.connection_error.connect(_on_ws_error)
		if not ws.disconnected.is_connected(_on_ws_disconnected):
			ws.disconnected.connect(_on_ws_disconnected)

	# Aktifkan looping BGM di menu utama
	if bgm_player != null:
		if bgm_player.stream is AudioStreamMP3:
			(bgm_player.stream as AudioStreamMP3).loop = true
		if bgm_player.stream != null and not bgm_player.playing:
			bgm_player.play()

	_play_intro_pop()

func _exit_tree() -> void:
	var api := _get_api_client()
	if api != null and api.leaderboard_loaded.is_connected(_on_leaderboard_loaded):
		api.leaderboard_loaded.disconnect(_on_leaderboard_loaded)
	var ws := _get_ws_client()
	if ws != null:
		if ws.lobby_updated.is_connected(_on_ws_lobby_updated):
			ws.lobby_updated.disconnect(_on_ws_lobby_updated)
		if ws.round_started.is_connected(_on_ws_round_started):
			ws.round_started.disconnect(_on_ws_round_started)
		if ws.connection_error.is_connected(_on_ws_error):
			ws.connection_error.disconnect(_on_ws_error)
		if ws.disconnected.is_connected(_on_ws_disconnected):
			ws.disconnected.disconnect(_on_ws_disconnected)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if mp_overlay.visible:
			_on_mp_close_pressed()
			get_viewport().set_input_as_handled()
		elif leaderboard_overlay.visible:
			_on_leaderboard_close_pressed()
			get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	float_time += delta
	# Animasi mengapung lembut pada logo Cuci Piring
	logo.position.y = logo_base_y + sin(float_time * 2.0) * 6.0
	logo.rotation_degrees = sin(float_time * 1.3) * 1.2

func _setup_bubble_particles() -> void:
	var size := 24
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(12.0, 12.0)
	for y in range(size):
		for x in range(size):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(center)
			if d <= 10.5:
				var col := Color(0.88, 0.97, 1.0, 0.50)
				if d >= 8.8:
					col = Color(0.45, 0.72, 0.84, 0.85)
				if Vector2(x + 0.5, y + 0.5).distance_to(Vector2(8.5, 8.2)) <= 2.3:
					col = Color(1.0, 1.0, 1.0, 0.95)
				img.set_pixel(x, y, col)
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	ambient_bubbles.texture = ImageTexture.create_from_image(img)

	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.9))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	ambient_bubbles.color_ramp = grad

func _play_intro_pop() -> void:
	logo.scale = Vector2(0.84, 0.84)
	start_button.scale = Vector2(0.85, 0.85)
	quit_button.scale = Vector2(0.85, 0.85)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(logo, "scale", Vector2.ONE, 0.34).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(start_button, "scale", Vector2.ONE, 0.30).set_delay(0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(quit_button, "scale", Vector2.ONE, 0.30).set_delay(0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _on_btn_hover(btn: TextureButton, entered: bool) -> void:
	if is_transitioning:
		return
	btn.pivot_offset = btn.size / 2.0
	var target := Vector2(1.06, 1.06) if entered else Vector2.ONE
	var tw := create_tween()
	tw.tween_property(btn, "scale", target, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if btn == start_button:
		if start_tween and start_tween.is_valid():
			start_tween.kill()
		start_tween = tw
	else:
		if quit_tween and quit_tween.is_valid():
			quit_tween.kill()
		quit_tween = tw

func _on_start_pressed() -> void:
	if is_transitioning:
		return
	is_transitioning = true
	if click_sfx != null and click_sfx.stream != null:
		click_sfx.play(0.0)
	start_button.pivot_offset = start_button.size / 2.0
	var press_tw := create_tween()
	press_tw.tween_property(start_button, "scale", Vector2(0.94, 0.94), 0.06)
	press_tw.tween_property(start_button, "scale", Vector2.ONE, 0.08)

	var fade_tw := create_tween()
	fade_tw.tween_property(fade_overlay, "color:a", 1.0, 0.22)
	await fade_tw.finished
	get_tree().change_scene_to_file("res://main.tscn")

func _on_quit_pressed() -> void:
	if is_transitioning:
		return
	is_transitioning = true
	if click_sfx != null and click_sfx.stream != null:
		click_sfx.play(0.0)
	quit_button.pivot_offset = quit_button.size / 2.0
	var press_tw := create_tween()
	press_tw.tween_property(quit_button, "scale", Vector2(0.94, 0.94), 0.06)
	press_tw.tween_property(quit_button, "scale", Vector2.ONE, 0.06)

	var fade_tw := create_tween()
	fade_tw.tween_property(fade_overlay, "color:a", 1.0, 0.15)
	await fade_tw.finished
	get_tree().quit()

func _on_leaderboard_button_pressed() -> void:
	if is_transitioning:
		return
	if click_sfx != null and click_sfx.stream != null:
		click_sfx.play(0.0)
	leaderboard_overlay.visible = true
	_request_leaderboard()

func _on_leaderboard_close_pressed() -> void:
	if click_sfx != null and click_sfx.stream != null:
		click_sfx.play(0.0)
	leaderboard_overlay.visible = false

func _request_leaderboard() -> void:
	_clear_leaderboard_rows()
	lb_status_label.text = "Memuat leaderboard..."
	lb_refresh_button.disabled = true
	var api := _get_api_client()
	if api != null:
		api.fetch_leaderboard(10)
	else:
		lb_status_label.text = "Server sedang offline / gagal memuat."
		lb_refresh_button.disabled = false

func _on_leaderboard_loaded(success: bool, entries: Array) -> void:
	lb_refresh_button.disabled = false
	_clear_leaderboard_rows()
	if not success:
		lb_status_label.text = "Server sedang offline / gagal memuat."
		return
	if entries.is_empty():
		lb_status_label.text = "Belum ada skor tersimpan."
		return
	lb_status_label.text = "Menampilkan Top %d pemain" % entries.size()
	for i in range(entries.size()):
		var item: Variant = entries[i]
		if not (item is Dictionary):
			continue
		var entry := item as Dictionary
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var rank_val := int(entry.get("rank", i + 1))
		var name_val := str(entry.get("player_name", "Player"))
		var plates_val := int(entry.get("clean_count", 0))
		var time_val := int(entry.get("duration_sec", 0))

		var col_rank := _make_lb_cell(str(rank_val), 44.0, HORIZONTAL_ALIGNMENT_CENTER, false)
		var col_name := _make_lb_cell(name_val, 0.0, HORIZONTAL_ALIGNMENT_LEFT, true)
		var col_plates := _make_lb_cell("%d piring" % plates_val, 108.0, HORIZONTAL_ALIGNMENT_RIGHT, false)
		var col_time := _make_lb_cell("%d dtk" % time_val, 96.0, HORIZONTAL_ALIGNMENT_RIGHT, false)

		row.add_child(col_rank)
		row.add_child(col_name)
		row.add_child(col_plates)
		row.add_child(col_time)
		lb_rows_container.add_child(row)

func _make_lb_cell(text_val: String, min_w: float, align: HorizontalAlignment, expand: bool) -> Label:
	var lbl := Label.new()
	lbl.text = text_val
	lbl.horizontal_alignment = align
	lbl.clip_text = true
	lbl.add_theme_color_override("font_color", Color("#1F1F1F"))
	lbl.add_theme_font_size_override("font_size", 15)
	if min_w > 0.0:
		lbl.custom_minimum_size = Vector2(min_w, 0.0)
	if expand:
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return lbl

func _clear_leaderboard_rows() -> void:
	for child in lb_rows_container.get_children():
		child.queue_free()

func _get_api_client() -> Node:
	return get_node_or_null("/root/ApiClient")

func _get_ws_client() -> Node:
	return get_node_or_null("/root/WsClient")

# --- Multiplayer 1v1 Lobby ---

func _on_multiplayer_button_pressed() -> void:
	if is_transitioning:
		return
	if click_sfx != null and click_sfx.stream != null:
		click_sfx.play(0.0)
	var api := _get_api_client()
	mp_name_input.text = str(api.last_player_name) if api != null else "Player"
	mp_room_code_label.text = ""
	mp_status_label.text = "Buat room atau masukkan kode 4 huruf temanmu!"
	_set_mp_inputs_enabled(true)
	mp_overlay.visible = true

func _on_mp_create_pressed() -> void:
	var ws := _get_ws_client()
	if ws == null:
		mp_status_label.text = "Modul WebSocket belum siap."
		return
	var code := str(ws.generate_room_code())
	mp_room_input.text = code
	_connect_mp_room(code)

func _on_mp_join_pressed() -> void:
	var code := mp_room_input.text.strip_edges().to_upper()
	if code.length() != 4:
		mp_status_label.text = "Kode room harus tepat 4 huruf/angka!"
		return
	mp_room_input.text = code
	_connect_mp_room(code)

func _connect_mp_room(code: String) -> void:
	var ws := _get_ws_client()
	if ws == null:
		mp_status_label.text = "Modul WebSocket belum siap."
		return
	var player_name := mp_name_input.text.strip_edges()
	if player_name.is_empty():
		player_name = "Player"
		mp_name_input.text = player_name
	_set_mp_inputs_enabled(false)
	mp_room_code_label.text = "Kode Room: %s" % code
	mp_status_label.text = "Menghubungkan ke server..."
	ws.connect_to_room(code, player_name)

func _on_mp_close_pressed() -> void:
	if click_sfx != null and click_sfx.stream != null:
		click_sfx.play(0.0)
	var ws := _get_ws_client()
	if ws != null and ws.is_multiplayer:
		ws.leave_room()
	mp_overlay.visible = false
	_set_mp_inputs_enabled(true)

func _set_mp_inputs_enabled(enabled: bool) -> void:
	mp_name_input.editable = enabled
	mp_room_input.editable = enabled
	mp_create_button.disabled = not enabled
	mp_join_button.disabled = not enabled
	mp_close_button.text = "Tutup" if enabled else "Batal"

func _on_ws_lobby_updated(room_code: String, players: Array, countdown: int) -> void:
	if not mp_overlay.visible:
		return
	mp_room_code_label.text = "Kode Room: %s" % room_code
	var names: Array[String] = []
	for p in players:
		if p is Dictionary:
			names.append(str((p as Dictionary).get("name", "Player")))
	if countdown > 0:
		mp_status_label.text = "Lawan ditemukan (%s)! Mulai dalam %d..." % [", ".join(names), countdown]
	else:
		mp_status_label.text = "Menunggu lawan bergabung... (%d/2: %s)" % [names.size(), ", ".join(names)]

func _on_ws_round_started(_duration_sec: int, _players: Array) -> void:
	if is_transitioning:
		return
	is_transitioning = true
	mp_status_label.text = "MULAI!"
	var fade_tw := create_tween()
	fade_tw.tween_property(fade_overlay, "color:a", 1.0, 0.16)
	await fade_tw.finished
	get_tree().change_scene_to_file("res://main.tscn")

func _on_ws_error(message: String) -> void:
	if not mp_overlay.visible:
		return
	_set_mp_inputs_enabled(true)
	mp_status_label.text = message

func _on_ws_disconnected(reason: String) -> void:
	if not mp_overlay.visible:
		return
	_set_mp_inputs_enabled(true)
	mp_status_label.text = reason
