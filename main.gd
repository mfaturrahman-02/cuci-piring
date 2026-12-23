extends Control

# Referensi node utama meja wastafel, rak, dan HUD
@onready var soap_bottle: TextureButton = $SoapBottle
@onready var dirty_piles: Control = $DirtyPiles
@onready var dish_rack: TextureRect = $DishRack
@onready var rack_plates_container: Control = $DishRack/RackPlates
@onready var score_label: Label = $ScoreLabel
@onready var plate_button: TextureButton = $PlateButton
@onready var status_label: Label = $BottomHUD/StatusLabel
@onready var dirt_bar: ProgressBar = $BottomHUD/DirtBar
@onready var audio_controls: HBoxContainer = $AudioControls

# Referensi layer efek partikel dan kursor spons
@onready var fx_layer: Node2D = $FxLayer
@onready var ambient_bubbles: CPUParticles2D = $FxLayer/AmbientBubbles
@onready var bubble_particles: CPUParticles2D = $FxLayer/BubbleParticles
@onready var water_splash_particles: CPUParticles2D = $FxLayer/WaterSplashParticles
@onready var sparkle_particles: CPUParticles2D = $FxLayer/SparkleParticles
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

# Preload seluruh aset sprite clip art piring
const TEX_DIRTY: Texture2D = preload("res://assets/plate_dirty.png")
const TEX_SOAPY: Texture2D = preload("res://assets/plate_soapy.png")
const TEX_RINSING: Texture2D = preload("res://assets/plate_rinsing.png")
const TEX_CLEAN: Texture2D = preload("res://assets/plate_clean.png")

const SOAP_COOLDOWN: float = 1.5

var max_dirt: int = 5
var current_dirt: int = max_dirt
var clean_count: int = 0
var is_resetting: bool = false # Mencegah klik saat jeda piring bersih & transisi
var sfx_muted: bool = false # Status mute terpisah untuk seluruh SFX
var soap_on_cooldown: bool = false

# Waktu dan posisi dasar untuk animasi mengapung piring
var bob_time: float = 0.0
var plate_base_pos: Vector2 = Vector2.ZERO
var rack_base_rot: float = 0.0
var mouse_inside_window: bool = false

# Referensi tween aktif agar tidak bertumpuk saat diklik cepat
var bounce_tween: Tween
var wiggle_tween: Tween
var sponge_tween: Tween
var dirt_bar_tween: Tween
var score_punch_tween: Tween
var soap_tween: Tween
var stack_jiggle_tween: Tween
var rack_shake_tween: Tween
var plate_move_tween: Tween
var restock_tween: Tween

# State 3 tumpukan piring kotor berantakan & 6 slot rak bersih kanan
var pile_shadows: Dictionary = {} # pile_name -> TextureRect
var pile_plates: Dictionary = {} # pile_name -> Array[TextureRect]
var pile_base_rots: Dictionary = {} # pile_name -> float
var dirty_queue: Array[Dictionary] = [] # urutan ambil bergiliran antar-tumpukan
var next_dirty_idx: int = 0
var rack_slots: Array[TextureRect] = []
var rack_slot_base_pos: Array[Vector2] = []
var rack_filled_count: int = 0

func _ready() -> void:
	dirt_bar.max_value = max_dirt
	dirt_bar.show_percentage = false
	plate_base_pos = plate_button.position
	plate_button.pivot_offset = plate_button.size / 2.0
	rack_base_rot = dish_rack.rotation_degrees
	score_label.pivot_offset = score_label.size / 2.0
	soap_bottle.pivot_offset = Vector2(soap_bottle.size.x * 0.5, soap_bottle.size.y - 4.0)
	sponge_cursor.pivot_offset = sponge_cursor.size / 2.0

	# Lepas kursor gambar statis agar spons digerakkan mulus oleh SpongeCursor
	Input.set_custom_mouse_cursor(null)

	_setup_procedural_particles()
	_init_dirty_stack()
	_init_rack_slots()

	# Hubungkan signal klik piring, botol sabun, menu, dan tombol audio
	plate_button.pressed.connect(_on_plate_button_pressed)
	soap_bottle.pressed.connect(_on_soap_bottle_pressed)
	menu_button.pressed.connect(_on_menu_button_pressed)
	bgm_button.toggled.connect(_on_bgm_button_toggled)
	sfx_button.toggled.connect(_on_sfx_button_toggled)

	# Aktifkan looping pada BGM lalu putar otomatis
	if bgm_player != null:
		if bgm_player.stream is AudioStreamMP3:
			(bgm_player.stream as AudioStreamMP3).loop = true
		if bgm_player.stream != null and not bgm_player.playing:
			bgm_player.play()

	_update_ui(true)

func _exit_tree() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_ENTER:
		mouse_inside_window = true
	elif what == NOTIFICATION_WM_MOUSE_EXIT:
		mouse_inside_window = false
		sponge_cursor.visible = false
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _process(delta: float) -> void:
	bob_time += delta

	# Efek mengapung lembut pada piring selama tidak sedang transisi
	if not is_resetting:
		plate_button.position.y = plate_base_pos.y + sin(bob_time * 2.2) * 3.5
		if wiggle_tween == null or not wiggle_tween.is_valid():
			plate_button.rotation_degrees = sin(bob_time * 1.4) * 1.2

	# Gerakkan spons mengikuti pointer secara halus; pakai panah biasa di atas kontrol audio
	if mouse_inside_window:
		var mouse_pos := get_global_mouse_position()
		var over_hud := audio_controls.get_global_rect().grow(6.0).has_point(mouse_pos)
		if over_hud:
			sponge_cursor.visible = false
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		else:
			var target := mouse_pos - sponge_cursor.size * 0.5
			if not sponge_cursor.visible:
				sponge_cursor.position = target
			else:
				sponge_cursor.position = sponge_cursor.position.lerp(target, clampf(delta * 22.0, 0.0, 1.0))
			sponge_cursor.visible = true
			Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
	else:
		if sponge_cursor.visible:
			sponge_cursor.visible = false

# --- Inisialisasi 3 Tumpukan Kotor & Slot Rak Kanan ---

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
		top_down.reverse() # Ambil piring paling atas dulu
		per_pile_top_down[pile_name] = top_down
		if top_down.size() > max_height:
			max_height = top_down.size()

	# Susun bergiliran antar-tumpukan agar seluruh tumpukan berkurang natural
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

# --- Pembuatan Tekstur Partikel Prosedural ---

func _setup_procedural_particles() -> void:
	var tex_bubble := _create_bubble_texture()
	var tex_droplet := _create_droplet_texture()
	var tex_sparkle := _create_sparkle_texture()

	ambient_bubbles.texture = tex_bubble
	bubble_particles.texture = tex_bubble
	water_splash_particles.texture = tex_droplet
	sparkle_particles.texture = tex_sparkle

	var fade_grad := _create_fade_gradient()
	ambient_bubbles.color_ramp = fade_grad
	bubble_particles.color_ramp = fade_grad
	water_splash_particles.color_ramp = fade_grad
	sparkle_particles.color_ramp = fade_grad

func _create_fade_gradient() -> Gradient:
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	return grad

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
				var spec := Vector2(x + 0.5, y + 0.5).distance_to(Vector2(8.5, 8.2))
				if spec <= 2.3:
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
			# Bentuk tetes air lancip di atas dan membulat di bawah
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
			# Bintang 4 sudut berbentuk berlian cekung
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

# --- Interaksi Gosok Piring & Botol Sabun ---

func _on_plate_button_pressed() -> void:
	if is_resetting:
		return

	var click_pos := get_global_mouse_position()
	# Jika klik berasal dari sinyal otomatis tanpa pointer di atas piring, pakai pusat piring
	if not plate_button.get_global_rect().grow(8.0).has_point(click_pos):
		click_pos = _get_plate_center()

	current_dirt -= 1
	_play_click_bounce()
	_play_sponge_scrub()
	_emit_particles_at(bubble_particles, click_pos)

	if current_dirt <= 0:
		_on_plate_fully_cleaned()
	else:
		var progress := float(max_dirt - current_dirt) / float(max_dirt)
		if progress < 0.45:
			_play_sfx(sfx_scrub, 0.90, 1.02)
		elif progress < 0.75:
			_play_sfx(sfx_scrub, 1.06, 1.18)
		else:
			_emit_particles_at(water_splash_particles, _get_plate_center())
			_play_sfx(sfx_rinse, 0.96, 1.06)
		_update_ui()

func _on_soap_bottle_pressed() -> void:
	if soap_on_cooldown:
		return
	soap_on_cooldown = true

	# Animasi tekan pompa sabun bertumpu di dasar botol
	if soap_tween and soap_tween.is_valid():
		soap_tween.kill()
	soap_bottle.pivot_offset = Vector2(soap_bottle.size.x * 0.5, soap_bottle.size.y - 4.0)
	soap_tween = create_tween()
	soap_tween.tween_property(soap_bottle, "scale", Vector2(1.10, 0.86), 0.06)
	soap_tween.tween_property(soap_bottle, "scale", Vector2(0.95, 1.05), 0.08)
	soap_tween.tween_property(soap_bottle, "scale", Vector2.ONE, 0.09)

	var nozzle_pos := soap_bottle.global_position + Vector2(soap_bottle.size.x * 0.30, 18.0)
	_emit_particles_at(bubble_particles, nozzle_pos)
	_play_sponge_scrub()
	_play_sfx(sfx_scrub, 1.18, 1.30)

	# Beri bonus +1 progres gosok bila piring aktif sedang tidak transisi
	if not is_resetting:
		current_dirt -= 1
		_play_click_bounce()
		_spawn_floating_text("Busa +1!", soap_bottle.global_position + Vector2(soap_bottle.size.x * 0.5, -6.0), Color("#7FD7E6"))
		if current_dirt <= 0:
			_on_plate_fully_cleaned()
		else:
			_update_ui()

	get_tree().create_timer(SOAP_COOLDOWN).timeout.connect(func() -> void:
		soap_on_cooldown = false
	)

# --- Alur Piring Bersih -> Terbang ke Rak -> Piring Kotor Baru ---

func _on_plate_fully_cleaned() -> void:
	is_resetting = true
	clean_count += 1

	var plate_center := _get_plate_center()
	plate_button.texture_normal = TEX_CLEAN
	status_label.text = "Cling! Bersih!"
	score_label.text = "Piring bersih: %d" % clean_count
	_tween_dirt_bar(float(max_dirt), 0.12)
	_play_sfx(sfx_clean, 0.98, 1.05)

	# Pop besar pada piring bersih, punch pada skor, kilau, dan teks melayang
	if bounce_tween and bounce_tween.is_valid():
		bounce_tween.kill()
	if wiggle_tween and wiggle_tween.is_valid():
		wiggle_tween.kill()
	plate_button.pivot_offset = plate_button.size / 2.0
	plate_button.rotation_degrees = 0.0
	bounce_tween = create_tween()
	bounce_tween.tween_property(plate_button, "scale", Vector2(1.20, 1.20), 0.09)
	bounce_tween.tween_property(plate_button, "scale", Vector2.ONE, 0.13)

	_play_score_punch()
	_emit_particles_at(sparkle_particles, plate_center)
	_spawn_floating_text("+1 Bersih!", plate_center + Vector2(0.0, -90.0), Color("#FFE680"))

	# Jeda singkat agar pemain menikmati kilau piring bersih
	await get_tree().create_timer(0.22).timeout

	# Jika 6 slot rak penuh, kosongkan rak dengan animasi cepat sebelum menaruh piring ke-7
	if rack_filled_count >= rack_slots.size():
		await _clear_rack_animated()

	# Terbangkan salinan piring bersih secara melengkung menuju slot kosong berikutnya
	var slot_idx := rack_filled_count
	var target_slot: TextureRect = rack_slots[slot_idx]
	var target_center := target_slot.global_position + target_slot.size * 0.5
	await _fly_plate_to_rack(plate_center, target_center, target_slot)

	rack_filled_count += 1
	if rack_filled_count == rack_slots.size():
		_shake_dish_rack()
		_emit_particles_at(sparkle_particles, dish_rack.global_position + dish_rack.size * Vector2(0.45, 0.38))
		_spawn_floating_text("Rak penuh! Kosongkan!", dish_rack.global_position + Vector2(dish_rack.size.x * 0.45, 8.0), Color("#FFFDF5"))

	# Drop piring kotor baru dari arah tumpukan kiri masuk ke air wastafel
	await _drop_next_dirty_plate()
	is_resetting = false

func _fly_plate_to_rack(start_pos: Vector2, end_pos: Vector2, target_slot: TextureRect) -> void:
	var flying := Sprite2D.new()
	flying.texture = TEX_CLEAN
	flying.position = start_pos
	var tex_size := TEX_CLEAN.get_size()
	var start_scale := Vector2(plate_button.size.x / tex_size.x, plate_button.size.y / tex_size.y)
	var end_scale := Vector2(102.0 / tex_size.x, 102.0 / tex_size.y)
	flying.scale = start_scale
	fx_layer.add_child(flying)

	plate_button.visible = false

	# Lintasan parabola melengkung ke atas saat terbang menuju rak
	var arc_height := 115.0
	var tw := create_tween().set_parallel(true)
	tw.tween_method(func(t: float) -> void:
		var p := start_pos.lerp(end_pos, t)
		p.y -= sin(t * PI) * arc_height
		flying.position = p
	, 0.0, 1.0, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(flying, "rotation_degrees", 24.0, 0.32)
	tw.tween_property(flying, "scale", end_scale, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await tw.finished
	flying.queue_free()

	# Tampilkan piring bersih berdiri di slot rak dengan pop-in bounce
	target_slot.visible = true
	target_slot.position = rack_slot_base_pos[rack_filled_count]
	target_slot.modulate.a = 1.0
	target_slot.pivot_offset = target_slot.size / 2.0
	target_slot.scale = Vector2.ZERO
	var pop := create_tween()
	pop.tween_property(target_slot, "scale", Vector2(1.15, 1.15), 0.10).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.tween_property(target_slot, "scale", Vector2.ONE, 0.08)
	_emit_particles_at(sparkle_particles, end_pos)

func _clear_rack_animated() -> void:
	var tw := create_tween().set_parallel(true)
	for i in range(rack_slots.size()):
		var slot := rack_slots[i]
		tw.tween_property(slot, "position:y", rack_slot_base_pos[i].y - 36.0, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(slot, "modulate:a", 0.0, 0.20)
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

	current_dirt = max_dirt
	_update_ui(false, 0.10)

	# Luncurkan piring kotor dari arah tumpukan asal masuk ke air bak
	plate_button.visible = true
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

	# Isi ulang seluruh tumpukan secara otomatis di latar belakang bila habis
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

# --- Efek Animasi Pendukung (Bounce, Wiggle, Spons, Skor, Rak, Teks) ---

func _play_click_bounce() -> void:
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
	lbl.size = Vector2(220, 32)
	lbl.position = global_pos - Vector2(110.0, 16.0)
	fx_layer.add_child(lbl)

	var tw := create_tween().set_parallel(true)
	tw.tween_property(lbl, "position:y", lbl.position.y - 46.0, 0.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.65).set_delay(0.12)
	tw.chain().tween_callback(lbl.queue_free)

func _get_plate_center() -> Vector2:
	return plate_base_pos + plate_button.size * 0.5

# --- Pembaruan UI & Audio ---

func _update_ui(instant_bar: bool = false, bar_duration: float = 0.12) -> void:
	score_label.text = "Piring bersih: %d" % clean_count
	var target_val := float(max_dirt - current_dirt)
	if instant_bar:
		dirt_bar.value = target_val
	else:
		_tween_dirt_bar(target_val, bar_duration)

	var progress := float(max_dirt - current_dirt) / float(max_dirt)
	if current_dirt == max_dirt:
		plate_button.texture_normal = TEX_DIRTY
		status_label.text = "Piring Kotor — Klik untuk gosok!"
	elif progress < 0.45:
		plate_button.texture_normal = TEX_DIRTY
		status_label.text = "Ayo gosok lagi!"
	elif progress < 0.75:
		plate_button.texture_normal = TEX_SOAPY
		status_label.text = "Mulai Berbusa — Terus gosok!"
	else:
		plate_button.texture_normal = TEX_RINSING
		status_label.text = "Tinggal Bilas — Klik sekali lagi!"

func _tween_dirt_bar(target_value: float, duration: float) -> void:
	if dirt_bar_tween and dirt_bar_tween.is_valid():
		dirt_bar_tween.kill()
	dirt_bar_tween = create_tween()
	dirt_bar_tween.tween_property(dirt_bar, "value", target_value, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

# Putar SFX dengan variasi pitch acak agar klik berulang terasa natural
func _play_sfx(player: AudioStreamPlayer, min_pitch: float = 0.94, max_pitch: float = 1.06) -> void:
	if sfx_muted or player == null or player.stream == null:
		return
	player.pitch_scale = randf_range(min_pitch, max_pitch)
	player.play(0.0)

# Kembali ke layar menu utama dengan kursor OS normal
func _on_menu_button_pressed() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_tree().change_scene_to_file("res://menu.tscn")

# Jeda/lanjutkan BGM tanpa memengaruhi SFX
func _on_bgm_button_toggled(toggled_on: bool) -> void:
	if bgm_player != null:
		bgm_player.stream_paused = toggled_on
	bgm_button.text = "BGM: OFF" if toggled_on else "BGM: ON"

# Mute/aktifkan SFX tanpa menghentikan BGM
func _on_sfx_button_toggled(toggled_on: bool) -> void:
	sfx_muted = toggled_on
	sfx_button.text = "SFX: OFF" if toggled_on else "SFX: ON"
