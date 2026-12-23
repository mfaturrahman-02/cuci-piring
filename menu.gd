extends Control

# Referensi node pada layar menu utama
@onready var logo: TextureRect = $Logo
@onready var start_button: TextureButton = $MenuButtons/StartButton
@onready var quit_button: TextureButton = $MenuButtons/QuitButton
@onready var ambient_bubbles: CPUParticles2D = $AmbientBubbles
@onready var fade_overlay: ColorRect = $FadeOverlay
@onready var bgm_player: AudioStreamPlayer = get_node_or_null("BgmPlayer") as AudioStreamPlayer
@onready var click_sfx: AudioStreamPlayer = get_node_or_null("ClickSfx") as AudioStreamPlayer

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

	# Aktifkan looping BGM di menu utama
	if bgm_player != null:
		if bgm_player.stream is AudioStreamMP3:
			(bgm_player.stream as AudioStreamMP3).loop = true
		if bgm_player.stream != null and not bgm_player.playing:
			bgm_player.play()

	_play_intro_pop()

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
