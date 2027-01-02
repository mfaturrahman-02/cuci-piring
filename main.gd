extends Control

# Tipe piring bervariasi agar ritme permainan segar
enum PlateType {
	NORMAL, # ~40%: langsung gosok cepat -> bilas -> rak
	SCRAPS, # ~35%: buang 2 sisa makanan -> gosok cepat -> bilas -> rak
	GREASY  # ~25%: celup & klik cepat rendam minyak -> gosok cepat -> bilas -> rak
}

# Tahap-tahap simulasi cuci piring interaktif (Sweet Spot)
enum WashPhase {
	PREP_SOAP,    # 1x di awal sesi: klik SoapBottle untuk mengisi air sabun
	SCRAPE_TRASH, # Drag 2 sisa makanan besar dari piring ke TrashBin
	SOAK,         # Piring berminyak: klik untuk celup lalu klik cepat agar cepat luntur
	SCRUB,        # Klik cepat piring untuk menggosok (kotoran rontok + busa naik)
	RINSE,        # Drag piring ke bawah aliran keran kiri untuk membilas busa
	PLACE_RACK,   # Drag piring bersih ke DishRack kanan (rak penuh -> DRY_RACK)
	DRY_RACK      # Klimaks 6 piring di rak: seret & usap DishTowel untuk mengilapkan semua
}

# Referensi node utama meja wastafel, rak, dan HUD (seluruh tata letak lama dipertahankan)
@onready var soap_bottle: TextureButton = $SoapBottle
@onready var dirty_piles: Control = $DirtyPiles
@onready var dish_rack: TextureRect = $DishRack
@onready var rack_plates_container: Control = $DishRack/RackPlates
@onready var score_label: Label = $ScoreLabel
@onready var plate_button: TextureButton = $PlateButton
@onready var status_label: Label = $BottomHUD/StatusLabel
@onready var dirt_bar: ProgressBar = $BottomHUD/DirtBar
@onready var audio_controls: HBoxContainer = $AudioControls

# Referensi node baru untuk mekanik drag, rendam, bilas, dan lap
@onready var trash_bin: TextureRect = $TrashBin
@onready var dish_towel: TextureRect = $DishTowel
@onready var faucet_rinse_zone: Control = $FaucetRinseZone
@onready var rinse_hint: Panel = $FaucetRinseZone/RinseHint
@onready var rack_drop_zone: Control = $RackDropZone
@onready var rack_hint: Panel = $RackDropZone/RackHint
@onready var food_scraps: Control = $FoodScraps
@onready var soak_ring: ProgressBar = $SoakRing
@onready var soak_zone: Control = $SoakZone
@onready var soak_hint: Panel = $SoakZone/SoakHint

# Referensi layer efek partikel dan kursor spons
@onready var fx_layer: Node2D = $FxLayer
@onready var ambient_bubbles: CPUParticles2D = $FxLayer/AmbientBubbles
@onready var bubble_particles: CPUParticles2D = $FxLayer/BubbleParticles
@onready var water_splash_particles: CPUParticles2D = $FxLayer/WaterSplashParticles
@onready var sparkle_particles: CPUParticles2D = $FxLayer/SparkleParticles
@onready var dirt_particles: CPUParticles2D = $FxLayer/DirtParticles
@onready var sponge_cursor: TextureRect = $SpongeCursor

# Referensi pemutar audio dan tombol kontrol BGM/SFX
@onready var bgm_player: AudioStreamPlayer = get_node_or_null("Audio/BgmPlayer") as AudioStreamPlayer
@onready var sfx_scrub: AudioStreamPlayer = get_node_or_null("Audio/SfxScrub") as AudioStreamPlayer
@onready var sfx_rinse: AudioStreamPlayer = get_node_or_null("Audio/SfxRinse") as AudioStreamPlayer
@onready var sfx_clean: AudioStreamPlayer = get_node_or_null("Audio/SfxClean") as AudioStreamPlayer
@onready var sfx_new_plate: AudioStreamPlayer = get_node_or_null("Audio/SfxNewPlate") as AudioStreamPlayer
@onready var menu_button: Button = $AudioControls/MenuButton
@onready var bgm_button: Button = $AudioControls/BgmButton
@onready var sfx_button: Button = $AudioControls/SfxButton

# Referensi popup ronde selesai & leaderboard
@onready var round_overlay: Control = $RoundCompleteOverlay
@onready var round_summary_label: Label = $RoundCompleteOverlay/CenterContainer/Panel/VBox/SummaryLabel
@onready var name_input: LineEdit = $RoundCompleteOverlay/CenterContainer/Panel/VBox/NameRow/NameInput
@onready var submit_button: Button = $RoundCompleteOverlay/CenterContainer/Panel/VBox/ActionRow/SubmitButton
@onready var play_again_button: Button = $RoundCompleteOverlay/CenterContainer/Panel/VBox/ActionRow/PlayAgainButton
@onready var round_feedback_label: Label = $RoundCompleteOverlay/CenterContainer/Panel/VBox/FeedbackLabel
@onready var round_lb_rows: VBoxContainer = $RoundCompleteOverlay/CenterContainer/Panel/VBox/ScrollContainer/RowsContainer

# Referensi HUD & overlay hasil untuk mode Multiplayer 1v1 (60 detik)
@onready var mp_hud: PanelContainer = $MultiplayerHUD
@onready var mp_timer_label: Label = $MultiplayerHUD/HBox/TimerLabel
@onready var mp_my_score_label: Label = $MultiplayerHUD/HBox/MyScoreLabel
@onready var mp_opp_score_label: Label = $MultiplayerHUD/HBox/OppScoreLabel
@onready var mp_result_overlay: Control = $MultiplayerResultOverlay
@onready var mp_outcome_label: Label = $MultiplayerResultOverlay/CenterContainer/Panel/VBox/OutcomeLabel
@onready var mp_scores_label: Label = $MultiplayerResultOverlay/CenterContainer/Panel/VBox/ScoresLabel
@onready var mp_saved_note_label: Label = $MultiplayerResultOverlay/CenterContainer/Panel/VBox/SavedNoteLabel
@onready var mp_back_lobby_button: Button = $MultiplayerResultOverlay/CenterContainer/Panel/VBox/BackLobbyButton

# Preload seluruh aset sprite piring
const TEX_DIRTY: Texture2D = preload("res://assets/plate_dirty.png")
const TEX_SOAPY: Texture2D = preload("res://assets/plate_soapy.png")
const TEX_RINSING: Texture2D = preload("res://assets/plate_rinsing.png")
const TEX_CLEAN: Texture2D = preload("res://assets/plate_clean.png")

const SOAP_COOLDOWN: float = 1.5
const SOAK_DURATION: float = 1.5
const SOAK_CLICK_BOOST: float = 0.35
const SCRUB_CLICKS_NEEDED: int = 5
const RINSE_DURATION: float = 0.85
const DRY_DISTANCE_NEEDED: float = 480.0
const SCRAP_SLOTS: Array[Vector2] = [Vector2(38.0, 56.0), Vector2(150.0, 62.0), Vector2(92.0, 144.0)]

# State inti simulasi
var phase: WashPhase = WashPhase.PREP_SOAP
var current_plate_type: PlateType = PlateType.SCRAPS
var last_plate_type: PlateType = PlateType.NORMAL
var same_type_streak: int = 0
var soap_ready: bool = false
var plates_started: int = 0
var clean_count: int = 0
var is_resetting: bool = false # Mengunci input saat animasi transisi piring / rak
var sfx_muted: bool = false
var soap_on_cooldown: bool = false

# State waktu ronde & popup kirim skor / leaderboard
var round_start_time: int = 0
var round_duration_sec: int = 1
var is_round_popup_open: bool = false
var is_submitting_score: bool = false
var score_already_submitted: bool = false
var last_submitted_id: int = -1
var is_multiplayer_mode: bool = false
var mp_remaining_sec: int = 60
var mp_round_over: bool = false

# Progres tiap fase aktif
var scrap_nodes: Array[TextureRect] = []
var scrap_home_pos: Array[Vector2] = []
var scrap_total_in_plate: int = 0
var scraps_remaining: int = 0
var dragged_scrap: TextureRect = null
var dragged_scrap_idx: int = -1
var drag_offset: Vector2 = Vector2.ZERO

var soak_submerged: bool = false
var soak_hover_pos: Vector2 = Vector2.ZERO
var soak_elapsed: float = 0.0
var soak_bubble_timer: float = 0.0

var scrub_clicks: int = 0

var is_dragging_plate: bool = false
var rinse_progress: float = 0.0
var rinse_splash_timer: float = 0.0
var rinse_sfx_timer: float = 0.0

var is_dragging_towel: bool = false
var dry_accum: float = 0.0
var dry_sparkle_accum: float = 0.0
var dry_sfx_cd: float = 0.0

# Posisi dasar & animasi mengapung
var bob_time: float = 0.0
var plate_base_pos: Vector2 = Vector2.ZERO
var towel_base_pos: Vector2 = Vector2.ZERO
var rack_base_rot: float = 0.0
var trash_base_scale: Vector2 = Vector2.ONE
var soap_base_scale: Vector2 = Vector2.ONE
var towel_base_scale: Vector2 = Vector2.ONE
var mouse_inside_window: bool = false

# Referensi tween aktif agar tidak bertumpuk
var bounce_tween: Tween
var wiggle_tween: Tween
var sponge_tween: Tween
var dirt_bar_tween: Tween
var score_punch_tween: Tween
var soap_tween: Tween
var trash_tween: Tween
var towel_return_tween: Tween
var plate_return_tween: Tween
var stack_jiggle_tween: Tween
var rack_shake_tween: Tween
var plate_move_tween: Tween
var restock_tween: Tween

# State 3 tumpukan piring kotor berantakan & 6 slot rak bersih kanan
var pile_shadows: Dictionary = {}
var pile_plates: Dictionary = {}
var pile_base_rots: Dictionary = {}
var dirty_queue: Array[Dictionary] = []
var next_dirty_idx: int = 0
var rack_slots: Array[TextureRect] = []
var rack_slot_base_pos: Array[Vector2] = []
var rack_filled_count: int = 0

func _ready() -> void:
	dirt_bar.max_value = 100.0
	dirt_bar.show_percentage = false
	soak_ring.max_value = SOAK_DURATION
	soak_ring.show_percentage = false

	plate_base_pos = plate_button.position
	plate_button.pivot_offset = plate_button.size / 2.0
	towel_base_pos = dish_towel.position
	towel_base_scale = dish_towel.scale
	trash_base_scale = trash_bin.scale
	soap_base_scale = soap_bottle.scale
	rack_base_rot = dish_rack.rotation_degrees
	score_label.pivot_offset = score_label.size / 2.0
	soap_bottle.pivot_offset = Vector2(soap_bottle.size.x * 0.5, soap_bottle.size.y - 4.0)
	sponge_cursor.pivot_offset = sponge_cursor.size / 2.0

	Input.set_custom_mouse_cursor(null)

	_setup_procedural_particles()
	_init_dirty_stack()
	_init_rack_slots()
	_init_scraps()

	# Hubungkan tombol UI (interaksi piring/sisa makanan/lap ditangani di _input)
	soap_bottle.pressed.connect(_on_soap_bottle_pressed)
	menu_button.pressed.connect(_on_menu_button_pressed)
	bgm_button.toggled.connect(_on_bgm_button_toggled)
	sfx_button.toggled.connect(_on_sfx_button_toggled)
	submit_button.pressed.connect(_on_submit_score_pressed)
	play_again_button.pressed.connect(_on_play_again_pressed)
	mp_back_lobby_button.pressed.connect(_on_menu_button_pressed)
	name_input.text_submitted.connect(func(_text: String) -> void: _on_submit_score_pressed())

	var api := _get_api_client()
	if api != null:
		if not api.score_submitted.is_connected(_on_score_submitted):
			api.score_submitted.connect(_on_score_submitted)
		if not api.leaderboard_loaded.is_connected(_on_leaderboard_loaded):
			api.leaderboard_loaded.connect(_on_leaderboard_loaded)

	round_start_time = Time.get_ticks_msec()

	if bgm_player != null:
		if bgm_player.stream is AudioStreamMP3:
			(bgm_player.stream as AudioStreamMP3).loop = true
		if bgm_player.stream != null and not bgm_player.playing:
			bgm_player.play()

	var ws := _get_ws_client()
	is_multiplayer_mode = ws != null and bool(ws.is_multiplayer)
	if is_multiplayer_mode:
		if not ws.state_updated.is_connected(_on_mp_state_updated):
			ws.state_updated.connect(_on_mp_state_updated)
		if not ws.round_ended.is_connected(_on_mp_round_ended):
			ws.round_ended.connect(_on_mp_round_ended)
		if not ws.disconnected.is_connected(_on_mp_disconnected):
			ws.disconnected.connect(_on_mp_disconnected)
		score_label.visible = false
		mp_hud.visible = true
		mp_remaining_sec = int(ws.round_duration_sec)
		_refresh_mp_hud(mp_remaining_sec, ws.latest_players)
		soap_ready = true
		_start_plate_cycle()
	else:
		mp_hud.visible = false
		_enter_prep_soap()

func _exit_tree() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var api := _get_api_client()
	if api != null:
		if api.score_submitted.is_connected(_on_score_submitted):
			api.score_submitted.disconnect(_on_score_submitted)
		if api.leaderboard_loaded.is_connected(_on_leaderboard_loaded):
			api.leaderboard_loaded.disconnect(_on_leaderboard_loaded)
	var ws := _get_ws_client()
	if ws != null:
		if ws.state_updated.is_connected(_on_mp_state_updated):
			ws.state_updated.disconnect(_on_mp_state_updated)
		if ws.round_ended.is_connected(_on_mp_round_ended):
			ws.round_ended.disconnect(_on_mp_round_ended)
		if ws.disconnected.is_connected(_on_mp_disconnected):
			ws.disconnected.disconnect(_on_mp_disconnected)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_ENTER:
		mouse_inside_window = true
	elif what == NOTIFICATION_WM_MOUSE_EXIT:
		mouse_inside_window = false
		sponge_cursor.visible = false
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

# --- Pemrosesan Input Drag, Usap, & Geser ---

func _input(event: InputEvent) -> void:
	if is_resetting or is_round_popup_open:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_handle_mouse_down(mb.position)
		else:
			_handle_mouse_up()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_handle_mouse_motion(mm.position, mm.relative)

func _handle_mouse_down(pos: Vector2) -> void:
	# Biarkan tombol HUD dan botol sabun diproses secara normal oleh GUI
	if audio_controls.get_global_rect().grow(4.0).has_point(pos):
		return
	if soap_bottle.get_global_rect().has_point(pos):
		return

	match phase:
		WashPhase.SCRAPE_TRASH:
			for i in range(scrap_nodes.size() - 1, -1, -1):
				var s := scrap_nodes[i]
				if s.visible and s.get_global_rect().grow(14.0).has_point(pos):
					dragged_scrap = s
					dragged_scrap_idx = i
					drag_offset = s.global_position - pos
					s.z_index = 10
					s.scale = Vector2(1.15, 1.15)
					return
		WashPhase.SOAK:
			if plate_button.get_global_rect().grow(10.0).has_point(pos):
				if not soak_submerged:
					_submerge_greasy_plate()
				else:
					_boost_soak_click(pos)
		WashPhase.SCRUB:
			if plate_button.get_global_rect().grow(12.0).has_point(pos):
				_do_scrub_click(pos)
		WashPhase.RINSE, WashPhase.PLACE_RACK:
			if plate_button.get_global_rect().grow(10.0).has_point(pos):
				if plate_return_tween and plate_return_tween.is_valid():
					plate_return_tween.kill()
				is_dragging_plate = true
				drag_offset = plate_button.position - pos
		WashPhase.DRY_RACK:
			if dish_towel.get_global_rect().grow(18.0).has_point(pos):
				if towel_return_tween and towel_return_tween.is_valid():
					towel_return_tween.kill()
				is_dragging_towel = true
				drag_offset = dish_towel.position - pos
				dish_towel.z_index = 12
				dish_towel.scale = towel_base_scale * 1.12

func _handle_mouse_up() -> void:
	if dragged_scrap != null:
		var scrap := dragged_scrap
		var idx := dragged_scrap_idx
		dragged_scrap = null
		dragged_scrap_idx = -1
		scrap.z_index = 0
		if trash_bin.get_global_rect().grow(36.0).has_point(scrap.global_position + scrap.size * 0.5):
			_consume_scrap(scrap)
		else:
			var tw := create_tween().set_parallel(true)
			tw.tween_property(scrap, "position", scrap_home_pos[idx], 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(scrap, "scale", Vector2.ONE, 0.16)
			tw.tween_property(scrap, "rotation_degrees", 0.0, 0.16)

	if is_dragging_plate:
		is_dragging_plate = false
		var p_center := plate_button.position + plate_button.size * 0.5
		if phase == WashPhase.RINSE:
			if not faucet_rinse_zone.get_global_rect().grow(24.0).has_point(p_center):
				_spring_plate_home()
		elif phase == WashPhase.PLACE_RACK:
			if rack_drop_zone.get_global_rect().grow(42.0).has_point(p_center):
				_complete_place_rack()
			else:
				_spring_plate_home()

	if is_dragging_towel:
		is_dragging_towel = false
		dish_towel.z_index = 0
		_return_towel_home()

func _handle_mouse_motion(pos: Vector2, rel: Vector2) -> void:
	var dist := minf(rel.length(), 65.0)

	if dragged_scrap != null:
		dragged_scrap.global_position = pos + drag_offset
		dragged_scrap.rotation_degrees = clampf(rel.x * 0.9, -22.0, 22.0)
		return

	if is_dragging_plate:
		if phase == WashPhase.RINSE:
			var target := pos + drag_offset
			target.x = clampf(target.x, 220.0, 860.0)
			target.y = clampf(target.y, 240.0, 410.0)
			plate_button.position = target
		elif phase == WashPhase.PLACE_RACK:
			var target := pos + drag_offset
			target.x = clampf(target.x, 220.0, 1180.0)
			target.y = clampf(target.y, 60.0, 500.0)
			plate_button.position = target
			var rack_center := rack_drop_zone.position + rack_drop_zone.size * 0.5
			var home_center := plate_base_pos + plate_button.size * 0.5
			var total_d := maxf(1.0, home_center.distance_to(rack_center))
			var cur_d := (plate_button.position + plate_button.size * 0.5).distance_to(rack_center)
			var ratio := clampf(1.0 - cur_d / total_d, 0.0, 1.0)
			var s := lerpf(1.0, 0.52, ratio)
			plate_button.scale = Vector2(s, s)
			plate_button.rotation_degrees = lerpf(0.0, 18.0, ratio)
		return

	if is_dragging_towel:
		dish_towel.position = pos + drag_offset
		dish_towel.rotation_degrees = clampf(rel.x * 0.8, -20.0, 20.0)
		if phase == WashPhase.DRY_RACK and rack_drop_zone.get_global_rect().grow(28.0).has_point(pos):
			_advance_dry_rack(dist, pos)

func _process(delta: float) -> void:
	bob_time += delta
	dry_sfx_cd = maxf(0.0, dry_sfx_cd - delta)

	# Denyut petunjuk halus pada objek yang sedang harus diklik/dipakai
	if phase == WashPhase.PREP_SOAP:
		var pulse := 1.0 + sin(bob_time * 4.5) * 0.06
		if soap_tween == null or not soap_tween.is_valid():
			soap_bottle.scale = soap_base_scale * pulse
	elif soap_tween == null or not soap_tween.is_valid():
		soap_bottle.scale = soap_base_scale

	if phase == WashPhase.SCRAPE_TRASH and scraps_remaining > 0:
		if trash_tween == null or not trash_tween.is_valid():
			trash_bin.scale = trash_base_scale * (1.0 + sin(bob_time * 4.0) * 0.05)
		var scrap_pulse := 1.0 + sin(bob_time * 5.0) * 0.06
		for s in scrap_nodes:
			if s.visible and s != dragged_scrap:
				s.scale = Vector2(scrap_pulse, scrap_pulse)
	elif trash_tween == null or not trash_tween.is_valid():
		trash_bin.scale = trash_base_scale

	if phase == WashPhase.DRY_RACK and not is_dragging_towel:
		if towel_return_tween == null or not towel_return_tween.is_valid():
			dish_towel.scale = towel_base_scale * (1.0 + sin(bob_time * 4.5) * 0.06)
	elif not is_dragging_towel and (towel_return_tween == null or not towel_return_tween.is_valid()):
		dish_towel.scale = towel_base_scale

	# Fase rendam piring berminyak: tunggu sampai pemain menarik turun ke air sabun
	if phase == WashPhase.SOAK and not is_resetting:
		if not soak_submerged:
			if not is_dragging_plate and (plate_return_tween == null or not plate_return_tween.is_valid()):
				plate_button.position.y = soak_hover_pos.y + sin(bob_time * 3.0) * 4.0
		else:
			soak_elapsed += delta
			soak_bubble_timer += delta
			var ratio := clampf(soak_elapsed / SOAK_DURATION, 0.0, 1.0)
			soak_ring.value = soak_elapsed
			_set_bar_instant(ratio * 100.0)
			plate_button.position.y = plate_base_pos.y + 14.0 + sin(bob_time * 2.6) * 2.0
			plate_button.modulate = Color(1.0, 0.90, 0.72).lerp(Color.WHITE, ratio)
			if soak_bubble_timer >= 0.45:
				soak_bubble_timer = 0.0
				_emit_particles_at(bubble_particles, _get_plate_center() + Vector2(randf_range(-60.0, 60.0), randf_range(-40.0, 40.0)))
			if soak_elapsed >= SOAK_DURATION:
				_finish_soak()

	# Progres bilas saat piring berada di bawah aliran keran kiri
	if phase == WashPhase.RINSE and not is_resetting:
		var p_center := plate_button.position + plate_button.size * 0.5
		if faucet_rinse_zone.get_global_rect().grow(24.0).has_point(p_center):
			rinse_progress = clampf(rinse_progress + delta / RINSE_DURATION, 0.0, 1.0)
			rinse_splash_timer += delta
			rinse_sfx_timer += delta
			_set_bar_instant(rinse_progress * 100.0)
			plate_button.rotation_degrees = sin(bob_time * 24.0) * 2.5
			if rinse_splash_timer >= 0.22:
				rinse_splash_timer = 0.0
				_emit_particles_at(water_splash_particles, p_center + Vector2(randf_range(-24.0, 24.0), -10.0))
			if rinse_sfx_timer >= 0.38:
				rinse_sfx_timer = 0.0
				_play_sfx(sfx_rinse, 0.96, 1.06)
			if rinse_progress >= 1.0:
				_finish_rinse()

	# Efek mengapung lembut pada piring saat diam di air
	if not is_resetting and not is_dragging_plate and phase != WashPhase.SOAK and phase != WashPhase.DRY_RACK:
		if phase != WashPhase.RINSE or (plate_return_tween == null or not plate_return_tween.is_valid()):
			if not (phase == WashPhase.RINSE and faucet_rinse_zone.get_global_rect().grow(24.0).has_point(plate_button.position + plate_button.size * 0.5)):
				plate_button.position.y = plate_base_pos.y + sin(bob_time * 2.2) * 3.5
				if wiggle_tween == null or not wiggle_tween.is_valid():
					plate_button.rotation_degrees = sin(bob_time * 1.4) * 1.2

	_update_sponge_cursor(delta)

func _update_sponge_cursor(delta: float) -> void:
	if is_round_popup_open:
		if sponge_cursor.visible:
			sponge_cursor.visible = false
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		return
	if not mouse_inside_window:
		if sponge_cursor.visible:
			sponge_cursor.visible = false
		return

	var mouse_pos := get_global_mouse_position()
	var over_hud := audio_controls.get_global_rect().grow(6.0).has_point(mouse_pos)
	var over_soap := soap_bottle.get_global_rect().has_point(mouse_pos)
	var dragging_other := (dragged_scrap != null) or is_dragging_plate or is_dragging_towel

	if dragging_other:
		sponge_cursor.visible = false
		Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
	elif over_hud or over_soap or phase != WashPhase.SCRUB:
		sponge_cursor.visible = false
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	else:
		var target := mouse_pos - sponge_cursor.size * 0.5
		if not sponge_cursor.visible:
			sponge_cursor.position = target
		else:
			sponge_cursor.position = sponge_cursor.position.lerp(target, clampf(delta * 24.0, 0.0, 1.0))
			if sponge_tween == null or not sponge_tween.is_valid():
				sponge_cursor.rotation_degrees = lerpf(sponge_cursor.rotation_degrees, 0.0, clampf(delta * 12.0, 0.0, 1.0))
				sponge_cursor.scale = Vector2.ONE
		sponge_cursor.visible = true
		Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)

# --- Transisi Tiap Fase WashPhase ---

func _enter_prep_soap() -> void:
	phase = WashPhase.PREP_SOAP
	rinse_hint.visible = false
	rack_hint.visible = false
	soak_hint.visible = false
	soak_ring.visible = false
	plate_button.visible = true
	plate_button.texture_normal = TEX_DIRTY
	plate_button.modulate = Color.WHITE
	score_label.text = "Piring bersih: %d" % clean_count
	status_label.text = "Klik botol SABUN untuk isi air sabun!"
	_set_bar_instant(0.0)

# Pilih tipe piring berbobot: 40% Normal, 35% Sisa Makanan, 25% Berminyak
# Maksimal 2 kali berturut-turut tipe yang sama supaya tetap bervariasi
func _pick_next_plate_type() -> PlateType:
	if plates_started == 1:
		last_plate_type = PlateType.SCRAPS
		same_type_streak = 1
		return PlateType.SCRAPS

	var picked: PlateType = PlateType.NORMAL
	for _attempt in range(6):
		var r := randf()
		if r < 0.40:
			picked = PlateType.NORMAL
		elif r < 0.75:
			picked = PlateType.SCRAPS
		else:
			picked = PlateType.GREASY
		if picked != last_plate_type or same_type_streak < 2:
			break

	if picked == last_plate_type:
		same_type_streak += 1
	else:
		last_plate_type = picked
		same_type_streak = 1
	return picked

func _start_plate_cycle(forced_type: int = -1) -> void:
	plates_started += 1
	rinse_hint.visible = false
	rack_hint.visible = false
	soak_hint.visible = false
	soak_ring.visible = false
	soak_submerged = false
	is_dragging_plate = false
	plate_button.visible = true
	plate_button.position = plate_base_pos
	plate_button.scale = Vector2.ONE
	plate_button.rotation_degrees = 0.0
	plate_button.modulate = Color.WHITE
	plate_button.texture_normal = TEX_DIRTY

	for s in scrap_nodes:
		s.visible = false

	if forced_type >= 0:
		current_plate_type = forced_type as PlateType
	else:
		current_plate_type = _pick_next_plate_type()

	match current_plate_type:
		PlateType.SCRAPS:
			phase = WashPhase.SCRAPE_TRASH
			scrap_total_in_plate = 2
			scraps_remaining = 2
			for i in range(2):
				var s := scrap_nodes[i]
				var jitter := Vector2(randf_range(-8.0, 8.0), randf_range(-6.0, 6.0))
				scrap_home_pos[i] = SCRAP_SLOTS[i] + jitter
				s.position = scrap_home_pos[i]
				s.rotation_degrees = randf_range(-20.0, 20.0)
				s.scale = Vector2.ONE
				s.z_index = 0
				s.visible = true
			_tween_dirt_bar(0.0, 0.10)
			_update_scrape_status()
		PlateType.GREASY:
			scrap_total_in_plate = 0
			scraps_remaining = 0
			_enter_soak()
		PlateType.NORMAL:
			scrap_total_in_plate = 0
			scraps_remaining = 0
			_enter_scrub()

func _update_scrape_status() -> void:
	var done_cnt := scrap_total_in_plate - scraps_remaining
	status_label.text = "Seret sisa makanan ke tempat sampah! (%d/%d)" % [done_cnt, scrap_total_in_plate]

func _consume_scrap(scrap: TextureRect) -> void:
	scrap.visible = false
	scrap.scale = Vector2.ONE
	scrap.rotation_degrees = 0.0
	scraps_remaining = maxi(0, scraps_remaining - 1)

	if trash_tween and trash_tween.is_valid():
		trash_tween.kill()
	trash_bin.pivot_offset = trash_bin.size * 0.5
	trash_tween = create_tween()
	trash_tween.tween_property(trash_bin, "scale", trash_base_scale * Vector2(1.14, 0.90), 0.06)
	trash_tween.tween_property(trash_bin, "scale", trash_base_scale, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	_play_sfx(sfx_new_plate, 0.78, 0.88)
	_spawn_floating_text("+Buang!", trash_bin.global_position + Vector2(trash_bin.size.x * 0.5, -8.0), Color("#FFE680"))

	var done_cnt := scrap_total_in_plate - scraps_remaining
	_tween_dirt_bar(100.0 * float(done_cnt) / float(maxi(1, scrap_total_in_plate)), 0.12)
	_update_scrape_status()

	if scraps_remaining == 0:
		_enter_scrub()

func _enter_soak() -> void:
	phase = WashPhase.SOAK
	soak_submerged = false
	soak_elapsed = 0.0
	soak_bubble_timer = 0.0
	soak_hover_pos = plate_base_pos + Vector2(0.0, -48.0)
	soak_ring.value = 0.0
	soak_ring.visible = false
	soak_hint.visible = true
	plate_button.modulate = Color(1.0, 0.90, 0.72)
	_spring_plate_to(soak_hover_pos)
	status_label.text = "Piring berminyak! Klik untuk celup ke air sabun!"
	_set_bar_instant(0.0)

func _submerge_greasy_plate() -> void:
	if soak_submerged:
		return
	soak_submerged = true
	is_dragging_plate = false
	soak_hint.visible = false
	soak_ring.value = 0.0
	soak_ring.visible = true
	soak_elapsed = 0.0
	soak_bubble_timer = 0.0
	_spring_plate_to(plate_base_pos + Vector2(0.0, 14.0))
	_emit_particles_at(water_splash_particles, _get_plate_center())
	_emit_particles_at(bubble_particles, _get_plate_center())
	_play_sfx(sfx_new_plate, 0.88, 0.98)
	_spawn_floating_text("Merendam...", _get_plate_center() + Vector2(0.0, -85.0), Color("#FFE680"))
	status_label.text = "Merendam minyak... klik cepat agar lebih cepat!"

func _boost_soak_click(pos: Vector2) -> void:
	soak_elapsed = minf(SOAK_DURATION, soak_elapsed + SOAK_CLICK_BOOST)
	soak_ring.value = soak_elapsed
	_set_bar_instant(clampf(soak_elapsed / SOAK_DURATION, 0.0, 1.0) * 100.0)
	_play_plate_click_bounce()
	_emit_particles_at(bubble_particles, pos)
	_play_sfx(sfx_scrub, 1.10, 1.24)
	if soak_elapsed >= SOAK_DURATION:
		_finish_soak()

func _finish_soak() -> void:
	soak_submerged = false
	soak_ring.visible = false
	soak_hint.visible = false
	plate_button.modulate = Color.WHITE
	_spring_plate_home()
	_play_sfx(sfx_rinse, 0.96, 1.06)
	_spawn_floating_text("Minyak luntur! Gosok!", _get_plate_center() + Vector2(0.0, -90.0), Color("#7FD7E6"))
	_enter_scrub()

func _enter_scrub() -> void:
	phase = WashPhase.SCRUB
	soak_ring.visible = false
	soak_hint.visible = false
	scrub_clicks = 0
	plate_button.texture_normal = TEX_DIRTY
	plate_button.modulate = Color.WHITE
	status_label.text = "Klik cepat untuk menggosok piring!"
	_tween_dirt_bar(0.0, 0.10)

func _do_scrub_click(pos: Vector2) -> void:
	if phase != WashPhase.SCRUB or is_resetting:
		return
	scrub_clicks = mini(SCRUB_CLICKS_NEEDED, scrub_clicks + 1)
	var progress := float(scrub_clicks) / float(SCRUB_CLICKS_NEEDED)

	_play_plate_click_bounce()
	_play_sponge_scrub()
	_emit_particles_at(bubble_particles, pos)
	if progress < 1.0:
		_emit_particles_at(dirt_particles, pos)
	_tween_dirt_bar(progress * 100.0, 0.10)

	if progress < 0.45:
		plate_button.texture_normal = TEX_DIRTY
		status_label.text = "Klik cepat untuk menggosok piring!"
		_play_sfx(sfx_scrub, 0.90, 1.02)
	else:
		plate_button.texture_normal = TEX_SOAPY
		status_label.text = "Mulai berbusa! Terus klik!"
		_play_sfx(sfx_scrub, 1.06, 1.18)

	if scrub_clicks >= SCRUB_CLICKS_NEEDED:
		_enter_rinse()

func _enter_rinse() -> void:
	phase = WashPhase.RINSE
	soak_ring.visible = false
	soak_hint.visible = false
	rinse_progress = 0.0
	rinse_splash_timer = 0.0
	rinse_sfx_timer = 0.0
	plate_button.texture_normal = TEX_RINSING
	rinse_hint.visible = true
	status_label.text = "Geser piring ke bawah keran kiri untuk bilas!"
	_play_sfx(sfx_rinse, 0.96, 1.06)
	_spawn_floating_text("Berbusa! Bilas di keran!", _get_plate_center() + Vector2(0.0, -90.0), Color("#7FD7E6"))
	_tween_dirt_bar(0.0, 0.10)

func _finish_rinse() -> void:
	is_dragging_plate = false
	rinse_hint.visible = false
	plate_button.texture_normal = TEX_CLEAN
	plate_button.rotation_degrees = 0.0
	_play_sfx(sfx_clean, 0.98, 1.05)

	if bounce_tween and bounce_tween.is_valid():
		bounce_tween.kill()
	bounce_tween = create_tween()
	bounce_tween.tween_property(plate_button, "scale", Vector2(1.18, 1.18), 0.09)
	bounce_tween.tween_property(plate_button, "scale", Vector2.ONE, 0.12)

	_emit_particles_at(sparkle_particles, plate_button.position + plate_button.size * 0.5)
	_spawn_floating_text("Cling! Taruh ke rak!", plate_button.position + Vector2(plate_button.size.x * 0.5, -10.0), Color("#FFE680"))
	_enter_place_rack()

func _enter_place_rack() -> void:
	phase = WashPhase.PLACE_RACK
	soak_ring.visible = false
	soak_hint.visible = false
	rack_hint.visible = true
	status_label.text = "Geser piring bersih ke rak pengering kanan!"
	_tween_dirt_bar(100.0, 0.12)

func _complete_place_rack() -> void:
	is_resetting = true
	is_dragging_plate = false
	rack_hint.visible = false

	var slot_idx := rack_filled_count
	var target_slot: TextureRect = rack_slots[slot_idx]
	var target_center := target_slot.global_position + target_slot.size * 0.5
	var end_pos := target_center - plate_button.size * 0.5

	var snap_tw := create_tween().set_parallel(true)
	snap_tw.tween_property(plate_button, "position", end_pos, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	snap_tw.tween_property(plate_button, "scale", Vector2(0.40, 0.40), 0.18)
	snap_tw.tween_property(plate_button, "rotation_degrees", 22.0, 0.18)
	await snap_tw.finished

	plate_button.visible = false
	plate_button.scale = Vector2.ONE
	plate_button.rotation_degrees = 0.0

	# Pop-in piring bersih berdiri di slot rak
	target_slot.visible = true
	target_slot.position = rack_slot_base_pos[slot_idx]
	target_slot.modulate.a = 1.0
	target_slot.pivot_offset = target_slot.size / 2.0
	target_slot.scale = Vector2.ZERO
	var pop := create_tween()
	pop.tween_property(target_slot, "scale", Vector2(1.15, 1.15), 0.10).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.tween_property(target_slot, "scale", Vector2.ONE, 0.08)

	clean_count += 1
	rack_filled_count += 1
	score_label.text = "Piring bersih: %d" % clean_count
	_play_score_punch()
	_emit_particles_at(sparkle_particles, target_center)
	_spawn_floating_text("+1 Bersih!", target_center + Vector2(0.0, -45.0), Color("#FFE680"))

	if is_multiplayer_mode:
		_shake_dish_rack()
		_enter_dry_rack()
		is_resetting = false
	elif rack_filled_count >= rack_slots.size():
		_shake_dish_rack()
		_enter_dry_rack()
		is_resetting = false
	else:
		await _drop_next_dirty_plate()
		_start_plate_cycle()
		is_resetting = false

func _enter_dry_rack() -> void:
	phase = WashPhase.DRY_RACK
	soak_ring.visible = false
	soak_hint.visible = false
	dry_accum = 0.0
	dry_sparkle_accum = 0.0
	is_dragging_towel = false
	rack_hint.visible = true
	status_label.text = "Rak penuh! Seret & usap kain lap di atas rak!"
	_spawn_floating_text("Rak penuh! Lap pakai kain!", dish_rack.global_position + Vector2(dish_rack.size.x * 0.45, 8.0), Color("#FFFDF5"))
	_tween_dirt_bar(0.0, 0.10)

func _advance_dry_rack(dist: float, pos: Vector2) -> void:
	var dry_target := 220.0 if is_multiplayer_mode else DRY_DISTANCE_NEEDED
	dry_accum = minf(dry_target, dry_accum + dist)
	dry_sparkle_accum += dist
	_set_bar_instant(100.0 * (dry_accum / dry_target))

	if dry_sparkle_accum >= 110.0:
		dry_sparkle_accum = 0.0
		_emit_particles_at(sparkle_particles, pos)

	if dry_sfx_cd <= 0.0 and dist > 2.0:
		dry_sfx_cd = 0.20
		_play_sfx(sfx_scrub, 1.22, 1.34)

	if dry_accum >= dry_target:
		_complete_dry_rack()

func _complete_dry_rack() -> void:
	is_resetting = true
	is_dragging_towel = false
	dish_towel.z_index = 0
	rack_hint.visible = false
	_return_towel_home()

	_play_sfx(sfx_clean, 1.0, 1.08)
	_emit_particles_at(sparkle_particles, dish_rack.global_position + dish_rack.size * Vector2(0.45, 0.38))
	_spawn_floating_text("Kering & Kinclong!", dish_rack.global_position + Vector2(dish_rack.size.x * 0.45, 8.0), Color("#FFE680"))

	await _clear_rack_animated()
	if is_multiplayer_mode:
		var ws := _get_ws_client()
		if ws != null and not mp_round_over:
			ws.send_plate_done()
		if not mp_round_over:
			await _drop_next_dirty_plate()
			_start_plate_cycle()
			is_resetting = false
	else:
		round_duration_sec = maxi(1, int((Time.get_ticks_msec() - round_start_time) / 1000.0))
		_open_round_complete_overlay()

# --- Interaksi Botol Sabun ---

func _on_soap_bottle_pressed() -> void:
	if phase == WashPhase.PREP_SOAP:
		_play_soap_pump()
		var nozzle_pos := soap_bottle.global_position + Vector2(soap_bottle.size.x * 0.30, 22.0)
		_emit_particles_at(bubble_particles, nozzle_pos)
		_play_sfx(sfx_scrub, 1.16, 1.26)
		_spawn_floating_text("Air Sabun Siap!", soap_bottle.global_position + Vector2(soap_bottle.size.x * 0.5, -6.0), Color("#7FD7E6"))
		soap_ready = true
		_start_plate_cycle()
		return

	if soap_on_cooldown:
		return
	soap_on_cooldown = true
	_play_soap_pump()

	var nozzle := soap_bottle.global_position + Vector2(soap_bottle.size.x * 0.30, 22.0)
	_emit_particles_at(bubble_particles, nozzle)
	_play_sfx(sfx_scrub, 1.18, 1.30)

	# Bonus +1 klik gosok bila ditekan saat fase SCRUB
	if phase == WashPhase.SCRUB and not is_resetting:
		_spawn_floating_text("Busa +1!", soap_bottle.global_position + Vector2(soap_bottle.size.x * 0.5, -6.0), Color("#7FD7E6"))
		_do_scrub_click(_get_plate_center())

	get_tree().create_timer(SOAP_COOLDOWN).timeout.connect(func() -> void:
		soap_on_cooldown = false
	)

func _play_soap_pump() -> void:
	if soap_tween and soap_tween.is_valid():
		soap_tween.kill()
	soap_bottle.pivot_offset = Vector2(soap_bottle.size.x * 0.5, soap_bottle.size.y - 4.0)
	soap_tween = create_tween()
	soap_tween.tween_property(soap_bottle, "scale", Vector2(1.10, 0.86), 0.06)
	soap_tween.tween_property(soap_bottle, "scale", Vector2(0.95, 1.05), 0.08)
	soap_tween.tween_property(soap_bottle, "scale", Vector2.ONE, 0.09)

# --- Tumpukan Kotor & Rak Pengering ---

func _init_scraps() -> void:
	scrap_nodes.clear()
	scrap_home_pos.clear()
	for child in food_scraps.get_children():
		if child is TextureRect:
			var s := child as TextureRect
			s.visible = false
			scrap_nodes.append(s)
			scrap_home_pos.append(s.position)

func _init_dirty_stack() -> void:
	pile_shadows.clear()
	pile_plates.clear()
	pile_base_rots.clear()
	dirty_queue.clear()

	var pile_order: Array[String] = ["DirtyLeftBack", "DirtyLeftFront", "DirtyRightBottom"]
	var per_pile_top_down: Dictionary = {}
	var max_height: int = 0

	for pile_name in pile_order:
		var pile_node := dirty_piles.get_node_or_null(pile_name) as Control
		if pile_node == null:
			continue
		pile_base_rots[pile_name] = pile_node.rotation_degrees
		var plates_arr: Array[TextureRect] = []
		var top_down: Array[Dictionary] = []
		for child in pile_node.get_children():
			if child is TextureRect:
				var tr := child as TextureRect
				if tr.name == "Shadow":
					pile_shadows[pile_name] = tr
				else:
					plates_arr.append(tr)
					top_down.append({
						"pile_name": pile_name,
						"pile_node": pile_node,
						"plate": tr,
						"base_pos": tr.position,
						"base_rot": tr.rotation,
						"base_alpha": tr.modulate.a,
					})
		pile_plates[pile_name] = plates_arr
		top_down.reverse()
		per_pile_top_down[pile_name] = top_down
		if top_down.size() > max_height:
			max_height = top_down.size()

	for layer in range(max_height):
		for pile_name in pile_order:
			if per_pile_top_down.has(pile_name):
				var arr: Array = per_pile_top_down[pile_name]
				if layer < arr.size():
					dirty_queue.append(arr[layer])

	next_dirty_idx = 0
	_snap_dirty_stack()

func _init_rack_slots() -> void:
	rack_slots.clear()
	rack_slot_base_pos.clear()
	for child in rack_plates_container.get_children():
		if child is TextureRect:
			var slot := child as TextureRect
			slot.visible = false
			slot.scale = Vector2.ONE
			slot.modulate.a = 1.0
			slot.pivot_offset = slot.size / 2.0
			rack_slots.append(slot)
			rack_slot_base_pos.append(slot.position)
	rack_filled_count = 0

func _update_pile_shadow(pile_name: String) -> void:
	if not pile_shadows.has(pile_name) or not pile_plates.has(pile_name):
		return
	var any_vis := false
	for p in pile_plates[pile_name]:
		if (p as TextureRect).visible:
			any_vis = true
			break
	(pile_shadows[pile_name] as TextureRect).visible = any_vis

func _snap_dirty_stack() -> void:
	for i in range(dirty_queue.size()):
		var item: Dictionary = dirty_queue[i]
		var tr: TextureRect = item["plate"]
		tr.visible = i >= next_dirty_idx
		tr.position = item["base_pos"]
		tr.rotation = float(item["base_rot"])
		tr.modulate.a = float(item["base_alpha"])
	for pile_name in pile_shadows.keys():
		var sh := pile_shadows[pile_name] as TextureRect
		sh.modulate.a = 0.24
		_update_pile_shadow(pile_name)

func _clear_rack_animated() -> void:
	var tw := create_tween().set_parallel(true)
	for i in range(rack_slots.size()):
		var slot := rack_slots[i]
		tw.tween_property(slot, "position:y", rack_slot_base_pos[i].y - 36.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(slot, "modulate:a", 0.0, 0.22)
	await tw.finished
	for i in range(rack_slots.size()):
		var slot := rack_slots[i]
		slot.visible = false
		slot.position = rack_slot_base_pos[i]
		slot.modulate.a = 1.0
		slot.scale = Vector2.ONE
	rack_filled_count = 0

func _drop_next_dirty_plate() -> void:
	if restock_tween and restock_tween.is_valid():
		restock_tween.kill()
		_snap_dirty_stack()

	if next_dirty_idx >= dirty_queue.size():
		next_dirty_idx = 0
		_snap_dirty_stack()

	var item: Dictionary = dirty_queue[next_dirty_idx]
	next_dirty_idx += 1
	var pile_name: String = str(item["pile_name"])
	var pile_node: Control = item["pile_node"]
	var top_plate: TextureRect = item["plate"]
	var start_center: Vector2 = pile_node.position + (item["base_pos"] as Vector2) + top_plate.size * 0.5
	top_plate.visible = false
	_update_pile_shadow(pile_name)
	_jiggle_pile(pile_name, pile_node)

	plate_button.visible = true
	plate_button.texture_normal = TEX_DIRTY
	plate_button.modulate = Color.WHITE
	plate_button.pivot_offset = plate_button.size / 2.0
	var start_x := clampf(start_center.x - plate_button.size.x * 0.5, 180.0, 900.0)
	plate_button.position = Vector2(start_x, plate_base_pos.y - 78.0)
	plate_button.scale = Vector2(0.76, 0.76)
	plate_button.rotation_degrees = -10.0 if start_center.x < 640.0 else 10.0

	if plate_move_tween and plate_move_tween.is_valid():
		plate_move_tween.kill()
	plate_move_tween = create_tween().set_parallel(true)
	plate_move_tween.tween_property(plate_button, "position", plate_base_pos, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	plate_move_tween.tween_property(plate_button, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	plate_move_tween.tween_property(plate_button, "rotation_degrees", 0.0, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await plate_move_tween.finished

	_emit_particles_at(water_splash_particles, _get_plate_center())
	_play_sfx(sfx_new_plate, 0.94, 1.06)

	if next_dirty_idx >= dirty_queue.size():
		_restock_dirty_stack_animated()

func _restock_dirty_stack_animated() -> void:
	if restock_tween and restock_tween.is_valid():
		restock_tween.kill()
	next_dirty_idx = 0
	restock_tween = create_tween().set_parallel(true)
	for pile_name in pile_shadows.keys():
		var sh := pile_shadows[pile_name] as TextureRect
		sh.visible = true
		sh.modulate.a = 0.0
		restock_tween.tween_property(sh, "modulate:a", 0.24, 0.22)
	var step := 0
	for i in range(dirty_queue.size() - 1, -1, -1):
		var item: Dictionary = dirty_queue[i]
		var tr: TextureRect = item["plate"]
		var target_pos: Vector2 = item["base_pos"]
		var target_alpha: float = float(item["base_alpha"])
		tr.visible = true
		tr.position = target_pos - Vector2(0.0, 42.0)
		tr.rotation = float(item["base_rot"])
		tr.modulate.a = 0.0
		var delay := step * 0.030
		restock_tween.tween_property(tr, "position", target_pos, 0.22).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		restock_tween.tween_property(tr, "modulate:a", target_alpha, 0.14).set_delay(delay)
		step += 1

# --- Pembuatan Tekstur Partikel Prosedural ---

func _setup_procedural_particles() -> void:
	var tex_bubble := _create_bubble_texture()
	var tex_droplet := _create_droplet_texture()
	var tex_sparkle := _create_sparkle_texture()
	var tex_dirt := _create_dirt_texture()

	ambient_bubbles.texture = tex_bubble
	bubble_particles.texture = tex_bubble
	water_splash_particles.texture = tex_droplet
	sparkle_particles.texture = tex_sparkle
	dirt_particles.texture = tex_dirt

	var fade_grad := Gradient.new()
	fade_grad.set_color(0, Color(1, 1, 1, 1))
	fade_grad.set_color(1, Color(1, 1, 1, 0))
	ambient_bubbles.color_ramp = fade_grad
	bubble_particles.color_ramp = fade_grad
	water_splash_particles.color_ramp = fade_grad
	sparkle_particles.color_ramp = fade_grad
	dirt_particles.color_ramp = fade_grad

func _create_bubble_texture() -> ImageTexture:
	var size := 24
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(12.0, 12.0)
	for y in range(size):
		for x in range(size):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(center)
			if d <= 10.5:
				var col := Color(0.88, 0.97, 1.0, 0.52)
				if d >= 8.8:
					col = Color(0.45, 0.72, 0.84, 0.88)
				if Vector2(x + 0.5, y + 0.5).distance_to(Vector2(8.5, 8.2)) <= 2.3:
					col = Color(1.0, 1.0, 1.0, 0.95)
				img.set_pixel(x, y, col)
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)

func _create_droplet_texture() -> ImageTexture:
	var size := 24
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in range(size):
		for x in range(size):
			var nx := (float(x) + 0.5 - 12.0) / 7.5
			var ny := (float(y) + 0.5 - 13.5) / 8.5
			var taper := clampf(1.0 + ny * 0.65, 0.18, 1.25)
			var dist := sqrt((nx / taper) * (nx / taper) + ny * ny)
			if ny >= -1.05 and dist <= 1.0:
				var col := Color("#7FD7E6")
				if dist >= 0.82:
					col = Color("#1F1F1F")
				elif Vector2(x + 0.5, y + 0.5).distance_to(Vector2(9.5, 13.5)) <= 1.9:
					col = Color(0.95, 1.0, 1.0, 0.95)
				img.set_pixel(x, y, col)
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)

func _create_sparkle_texture() -> ImageTexture:
	var size := 24
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in range(size):
		for x in range(size):
			var dx := absf((float(x) + 0.5) - 12.0) / 10.5
			var dy := absf((float(y) + 0.5) - 12.0) / 10.5
			var star_val := pow(dx, 0.55) + pow(dy, 0.55)
			if star_val <= 1.0:
				var col := Color("#FFE680")
				if star_val <= 0.45:
					col = Color("#FFFDF5")
				elif star_val >= 0.86:
					col = Color(0.95, 0.72, 0.18, 0.85)
				img.set_pixel(x, y, col)
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)

func _create_dirt_texture() -> ImageTexture:
	var size := 24
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(12.0, 12.0)
	for y in range(size):
		for x in range(size):
			var dx := float(x) + 0.5 - center.x
			var dy := float(y) + 0.5 - center.y
			var angle := atan2(dy, dx)
			# Bentuk gumpalan kotoran tidak beraturan bergaya clip art
			var radius := 7.6 + sin(angle * 3.0) * 1.4 + cos(angle * 2.0) * 1.0
			var d := Vector2(dx, dy).length()
			if d <= radius:
				var col := Color("#7A4B24")
				if d >= radius - 1.6:
					col = Color("#1F1F1F")
				elif dy < -1.0 and dx < 1.0:
					col = Color("#C86A28")
				img.set_pixel(x, y, col)
			else:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)

# --- Animasi & Utilitas ---

func _spring_plate_to(target_pos: Vector2) -> void:
	if plate_return_tween and plate_return_tween.is_valid():
		plate_return_tween.kill()
	plate_return_tween = create_tween().set_parallel(true)
	plate_return_tween.tween_property(plate_button, "position", target_pos, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	plate_return_tween.tween_property(plate_button, "scale", Vector2.ONE, 0.18)
	plate_return_tween.tween_property(plate_button, "rotation_degrees", 0.0, 0.18)

func _spring_plate_home() -> void:
	_spring_plate_to(plate_base_pos)

func _return_towel_home() -> void:
	if towel_return_tween and towel_return_tween.is_valid():
		towel_return_tween.kill()
	towel_return_tween = create_tween().set_parallel(true)
	towel_return_tween.tween_property(dish_towel, "position", towel_base_pos, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	towel_return_tween.tween_property(dish_towel, "scale", towel_base_scale, 0.16)
	towel_return_tween.tween_property(dish_towel, "rotation_degrees", 0.0, 0.16)

func _play_plate_click_bounce() -> void:
	if bounce_tween and bounce_tween.is_valid():
		bounce_tween.kill()
	if wiggle_tween and wiggle_tween.is_valid():
		wiggle_tween.kill()
	plate_button.pivot_offset = plate_button.size / 2.0
	bounce_tween = create_tween()
	bounce_tween.tween_property(plate_button, "scale", Vector2(1.07, 0.90), 0.04)
	bounce_tween.tween_property(plate_button, "scale", Vector2(0.95, 1.04), 0.05)
	bounce_tween.tween_property(plate_button, "scale", Vector2.ONE, 0.07)

	wiggle_tween = create_tween()
	wiggle_tween.tween_property(plate_button, "rotation_degrees", randf_range(-6.0, 6.0), 0.05)
	wiggle_tween.tween_property(plate_button, "rotation_degrees", 0.0, 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _play_sponge_scrub() -> void:
	if sponge_tween and sponge_tween.is_valid():
		sponge_tween.kill()
	sponge_cursor.pivot_offset = sponge_cursor.size / 2.0
	sponge_tween = create_tween()
	sponge_tween.tween_property(sponge_cursor, "scale", Vector2(0.86, 0.86), 0.04)
	sponge_tween.parallel().tween_property(sponge_cursor, "rotation_degrees", -18.0, 0.05)
	sponge_tween.tween_property(sponge_cursor, "rotation_degrees", 18.0, 0.07)
	sponge_tween.tween_property(sponge_cursor, "rotation_degrees", 0.0, 0.07)
	sponge_tween.parallel().tween_property(sponge_cursor, "scale", Vector2.ONE, 0.07)

func _play_score_punch() -> void:
	if score_punch_tween and score_punch_tween.is_valid():
		score_punch_tween.kill()
	score_label.pivot_offset = score_label.size / 2.0
	score_punch_tween = create_tween()
	score_punch_tween.tween_property(score_label, "scale", Vector2(1.22, 1.22), 0.08)
	score_punch_tween.tween_property(score_label, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _jiggle_pile(pile_name: String, pile_node: Control) -> void:
	if stack_jiggle_tween and stack_jiggle_tween.is_valid():
		stack_jiggle_tween.kill()
	var base_rot: float = float(pile_base_rots.get(pile_name, 0.0))
	pile_node.rotation_degrees = base_rot
	stack_jiggle_tween = create_tween()
	stack_jiggle_tween.tween_property(pile_node, "rotation_degrees", base_rot - 2.8, 0.06)
	stack_jiggle_tween.tween_property(pile_node, "rotation_degrees", base_rot + 2.2, 0.07)
	stack_jiggle_tween.tween_property(pile_node, "rotation_degrees", base_rot, 0.09)

func _shake_dish_rack() -> void:
	if rack_shake_tween and rack_shake_tween.is_valid():
		rack_shake_tween.kill()
	dish_rack.rotation_degrees = rack_base_rot
	rack_shake_tween = create_tween()
	rack_shake_tween.tween_property(dish_rack, "rotation_degrees", rack_base_rot + 3.5, 0.06)
	rack_shake_tween.tween_property(dish_rack, "rotation_degrees", rack_base_rot - 3.0, 0.07)
	rack_shake_tween.tween_property(dish_rack, "rotation_degrees", rack_base_rot + 1.5, 0.06)
	rack_shake_tween.tween_property(dish_rack, "rotation_degrees", rack_base_rot, 0.07)

func _emit_particles_at(particles: CPUParticles2D, global_pos: Vector2) -> void:
	particles.global_position = global_pos
	particles.restart()
	particles.emitting = true

func _spawn_floating_text(msg: String, global_pos: Vector2, color: Color) -> void:
	var lbl := Label.new()
	lbl.text = msg
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 22)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", Color("#1F1F1F"))
	lbl.add_theme_constant_override("outline_size", 5)
	lbl.size = Vector2(260, 32)
	lbl.position = global_pos - Vector2(130.0, 16.0)
	fx_layer.add_child(lbl)

	var tw := create_tween().set_parallel(true)
	tw.tween_property(lbl, "position:y", lbl.position.y - 46.0, 0.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.65).set_delay(0.12)
	tw.chain().tween_callback(lbl.queue_free)

func _get_plate_center() -> Vector2:
	return plate_base_pos + plate_button.size * 0.5

func _set_bar_instant(val: float) -> void:
	if dirt_bar_tween and dirt_bar_tween.is_valid():
		dirt_bar_tween.kill()
	dirt_bar.value = val

func _tween_dirt_bar(target_value: float, duration: float) -> void:
	if dirt_bar_tween and dirt_bar_tween.is_valid():
		dirt_bar_tween.kill()
	dirt_bar_tween = create_tween()
	dirt_bar_tween.tween_property(dirt_bar, "value", target_value, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

# --- Audio & Navigasi Menu ---

func _play_sfx(player: AudioStreamPlayer, min_pitch: float = 0.94, max_pitch: float = 1.06) -> void:
	if sfx_muted or player == null or player.stream == null:
		return
	player.pitch_scale = randf_range(min_pitch, max_pitch)
	player.play(0.0)

func _on_menu_button_pressed() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var ws := _get_ws_client()
	if ws != null and ws.is_multiplayer:
		ws.leave_room()
	get_tree().change_scene_to_file("res://menu.tscn")

func _on_bgm_button_toggled(toggled_on: bool) -> void:
	if bgm_player != null:
		bgm_player.stream_paused = toggled_on
	bgm_button.text = "BGM: OFF" if toggled_on else "BGM: ON"

func _on_sfx_button_toggled(toggled_on: bool) -> void:
	sfx_muted = toggled_on
	sfx_button.text = "SFX: OFF" if toggled_on else "SFX: ON"

# --- Popup Ronde Selesai & Leaderboard Backend ---

func _open_round_complete_overlay() -> void:
	is_round_popup_open = true
	is_submitting_score = false
	score_already_submitted = false
	last_submitted_id = -1
	sponge_cursor.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var api := _get_api_client()
	round_summary_label.text = "Piring bersih: %d  |  Waktu: %d detik" % [clean_count, round_duration_sec]
	name_input.text = str(api.last_player_name) if api != null else "Player"
	name_input.editable = true
	submit_button.disabled = false
	submit_button.text = "Kirim Skor"
	round_feedback_label.text = "Memuat Top 10 Leaderboard..."
	_clear_round_lb_rows()
	round_overlay.visible = true

	if api != null:
		api.fetch_leaderboard(10)
	else:
		round_feedback_label.text = "Server sedang offline / gagal memuat leaderboard."

func _on_submit_score_pressed() -> void:
	if not is_round_popup_open or is_submitting_score or score_already_submitted:
		return
	var trimmed_name := name_input.text.strip_edges()
	if trimmed_name.is_empty():
		trimmed_name = "Player"
	if trimmed_name.length() > 32:
		trimmed_name = trimmed_name.left(32)
	name_input.text = trimmed_name

	var api := _get_api_client()
	if api == null:
		round_feedback_label.text = "Server sedang offline. Coba lagi atau Main Lagi."
		return

	is_submitting_score = true
	submit_button.disabled = true
	submit_button.text = "Mengirim..."
	name_input.editable = false
	round_feedback_label.text = "Mengirim skor ke server..."
	api.submit_score(trimmed_name, clean_count, round_duration_sec)

func _on_score_submitted(success: bool, data: Dictionary) -> void:
	if not is_round_popup_open:
		return
	is_submitting_score = false
	if success:
		score_already_submitted = true
		last_submitted_id = int(data.get("id", -1))
		submit_button.text = "Terkirim!"
		submit_button.disabled = true
		round_feedback_label.text = "Skor berhasil disimpan! Memperbarui leaderboard..."
		var api := _get_api_client()
		if api != null:
			api.fetch_leaderboard(10)
	else:
		submit_button.text = "Kirim Skor"
		submit_button.disabled = false
		name_input.editable = true
		round_feedback_label.text = "Gagal mengirim skor (server offline/timeout). Coba lagi atau Main Lagi."

func _on_leaderboard_loaded(success: bool, entries: Array) -> void:
	if not is_round_popup_open:
		return
	_clear_round_lb_rows()
	if not success:
		if score_already_submitted:
			round_feedback_label.text = "Skor tersimpan, namun gagal memuat leaderboard."
		else:
			round_feedback_label.text = "Server sedang offline / gagal memuat leaderboard."
		return

	if entries.is_empty():
		if not score_already_submitted:
			round_feedback_label.text = "Belum ada skor tersimpan. Jadilah yang pertama!"
		else:
			round_feedback_label.text = "Skor berhasil disimpan!"
		return

	if score_already_submitted:
		round_feedback_label.text = "Skor berhasil disimpan! Top %d ditampilkan." % entries.size()
	else:
		round_feedback_label.text = "Kirim skormu untuk masuk Top 10!"

	for i in range(entries.size()):
		var item: Variant = entries[i]
		if not (item is Dictionary):
			continue
		var entry := item as Dictionary
		var row_id := int(entry.get("id", -1))
		var is_mine := last_submitted_id >= 0 and row_id == last_submitted_id

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var rank_val := int(entry.get("rank", i + 1))
		var name_val := str(entry.get("player_name", "Player"))
		var plates_val := int(entry.get("clean_count", 0))
		var time_val := int(entry.get("duration_sec", 0))

		var col_color := Color("#1B6B7A") if is_mine else Color("#1F1F1F")
		row.add_child(_make_round_lb_cell(str(rank_val), 44.0, HORIZONTAL_ALIGNMENT_CENTER, false, col_color))
		row.add_child(_make_round_lb_cell(name_val, 0.0, HORIZONTAL_ALIGNMENT_LEFT, true, col_color))
		row.add_child(_make_round_lb_cell("%d piring" % plates_val, 108.0, HORIZONTAL_ALIGNMENT_RIGHT, false, col_color))
		row.add_child(_make_round_lb_cell("%d dtk" % time_val, 96.0, HORIZONTAL_ALIGNMENT_RIGHT, false, col_color))
		round_lb_rows.add_child(row)

func _make_round_lb_cell(text_val: String, min_w: float, align: HorizontalAlignment, expand: bool, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text_val
	lbl.horizontal_alignment = align
	lbl.clip_text = true
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_font_size_override("font_size", 14)
	if min_w > 0.0:
		lbl.custom_minimum_size = Vector2(min_w, 0.0)
	if expand:
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return lbl

func _clear_round_lb_rows() -> void:
	for child in round_lb_rows.get_children():
		child.queue_free()

func _on_play_again_pressed() -> void:
	round_overlay.visible = false
	is_round_popup_open = false
	is_submitting_score = false
	score_already_submitted = false
	clean_count = 0
	plates_started = 0
	rack_filled_count = 0
	round_start_time = Time.get_ticks_msec()
	score_label.text = "Piring bersih: 0"
	await _drop_next_dirty_plate()
	_start_plate_cycle()
	is_resetting = false

func _get_api_client() -> Node:
	return get_node_or_null("/root/ApiClient")

func _get_ws_client() -> Node:
	return get_node_or_null("/root/WsClient")

# --- Multiplayer 1v1 (Server Authoritative 60 Detik) ---

func _refresh_mp_hud(remaining_sec: int, players: Array) -> void:
	var mins := int(maxi(0, remaining_sec) / 60)
	var secs := maxi(0, remaining_sec) % 60
	mp_timer_label.text = "%02d:%02d" % [mins, secs]

	var ws := _get_ws_client()
	var my_name := str(ws.local_player_name) if ws != null else "Kamu"
	var my_score := 0
	var opp_name := "Lawan"
	var opp_score := 0
	var found_me := false

	for p in players:
		if not (p is Dictionary):
			continue
		var d := p as Dictionary
		var p_name := str(d.get("name", "Player"))
		var p_score := int(d.get("score", 0))
		if not found_me and p_name == my_name:
			my_score = p_score
			found_me = true
		else:
			opp_name = p_name
			opp_score = p_score

	mp_my_score_label.text = "%s: %d" % [my_name, my_score]
	mp_opp_score_label.text = "%s: %d" % [opp_name, opp_score]

func _on_mp_state_updated(remaining_sec: int, players: Array) -> void:
	if not is_multiplayer_mode or mp_round_over:
		return
	mp_remaining_sec = remaining_sec
	_refresh_mp_hud(remaining_sec, players)

func _on_mp_round_ended(winner: String, is_draw: bool, players: Array) -> void:
	if not is_multiplayer_mode:
		return
	mp_round_over = true
	is_resetting = true
	is_round_popup_open = true
	sponge_cursor.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_refresh_mp_hud(0, players)

	var ws := _get_ws_client()
	var my_name := str(ws.local_player_name) if ws != null else ""
	if is_draw:
		mp_outcome_label.text = "HASIL SERI!"
	elif winner == my_name:
		mp_outcome_label.text = "KAMU MENANG!"
	else:
		mp_outcome_label.text = "KAMU KALAH!"

	var lines: Array[String] = []
	for p in players:
		if p is Dictionary:
			var d := p as Dictionary
			lines.append("%s: %d piring" % [str(d.get("name", "Player")), int(d.get("score", 0))])
	mp_scores_label.text = "  |  ".join(lines)
	mp_saved_note_label.text = "Skor otomatis disimpan ke Leaderboard (60 detik)."
	mp_result_overlay.visible = true

func _on_mp_disconnected(reason: String) -> void:
	if not is_multiplayer_mode or mp_round_over:
		return
	mp_round_over = true
	is_resetting = true
	is_round_popup_open = true
	sponge_cursor.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	mp_outcome_label.text = "KONEKSI TERPUTUS"
	mp_scores_label.text = reason
	mp_saved_note_label.text = "Silakan kembali ke lobby untuk bermain lagi."
	mp_result_overlay.visible = true
