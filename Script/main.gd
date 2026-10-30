extends Node2D
## Scene utama: joystick sentuh, spawner musuh, HUD, game over.
## Player, joystick (Control polos), dan label sudah ada sebagai node di main.tscn.

const MAX_ENEMIES := 300
const SPAWN_MARGIN := 24.0               # jarak spawn di luar tepi layar
const GRID_STEP := 32
const JOY_MAX := 40.0                    # radius joystick (px)
const JOY_DEAD := 4.0                    # zona mati joystick (px)

@export var enemy_scene: PackedScene

@onready var player: Area2D = $Player
@onready var joystick: Control = $UI/Joystick
@onready var info_label: Label = $UI/InfoLabel
@onready var message_label: Label = $UI/MessageLabel

var elapsed := 0.0
var kills := 0
var enemy_count := 0
var game_over := false
var game_over_time := 0.0

var joy_output := Vector2.ZERO           # arah joystick, -1..1
var _joy_touch := -1
var _joy_origin := Vector2.ZERO
var _joy_current := Vector2.ZERO

var _spawn_timer := 1.0


func _ready() -> void:
	randomize()
	joystick.draw.connect(_draw_joystick)
	player.died.connect(_on_player_died)
	player.health_changed.connect(_on_health_changed)
	_update_info(player.health, player.max_health)


func _process(delta: float) -> void:
	queue_redraw()                       # gambar ulang grid latar
	if game_over:
		game_over_time += delta
		return

	elapsed += delta
	player.move_input = joy_output

	# Spawn makin cepat dan makin banyak seiring waktu
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_timer = max(0.12, 1.0 - elapsed * 0.012)
		var count := 1 + int(elapsed / 30.0)
		for i in count:
			if enemy_count < MAX_ENEMIES:
				_spawn_enemy()

	_update_info(player.health, player.max_health)


func _spawn_enemy() -> void:
	if enemy_scene == null:
		return
	# Ukuran area yang terlihat kamera
	var view: Vector2 = get_viewport_rect().size / player.cam.zoom
	var half: Vector2 = view / 2.0 + Vector2(SPAWN_MARGIN, SPAWN_MARGIN)

	# Pilih satu sisi (atas/bawah/kiri/kanan), peluang sebanding panjang sisi
	var offset: Vector2
	if randf() < view.x / (view.x + view.y):
		offset = Vector2(randf_range(-half.x, half.x), half.y if randf() < 0.5 else -half.y)
	else:
		offset = Vector2(half.x if randf() < 0.5 else -half.x, randf_range(-half.y, half.y))

	var e = enemy_scene.instantiate()
	e.position = player.position + offset
	e.target = player
	e.health = 2 + int(elapsed / 45.0)   # makin lama makin tebal
	e.speed = 40.0 + min(elapsed * 0.3, 30.0)
	e.killed.connect(_on_enemy_killed)
	enemy_count += 1
	add_child(e)


func _on_enemy_killed() -> void:
	kills += 1
	enemy_count -= 1


func _on_health_changed(current: int, maximum: int) -> void:
	_update_info(current, maximum)


func _on_player_died() -> void:
	game_over = true
	joy_output = Vector2.ZERO
	_joy_touch = -1
	joystick.queue_redraw()
	message_label.text = "GAME OVER\n\nBertahan: %s\nMusuh dikalahkan: %d\n\nTap untuk main lagi" % [_time_text(), kills]
	message_label.visible = true


func _update_info(current: int, maximum: int) -> void:
	info_label.text = "HP %d/%d   Kill %d   %s" % [current, maximum, kills, _time_text()]


func _time_text() -> String:
	var s := int(elapsed)
	return "%d:%02d" % [floori(s / 60.0), s % 60]


func _input(event: InputEvent) -> void:
	# Game over: tap untuk restart
	if game_over:
		if game_over_time >= 1.0:
			var tapped := false
			if event is InputEventScreenTouch:
				tapped = (event as InputEventScreenTouch).pressed
			if tapped or event.is_action_pressed("ui_accept"):
				get_tree().reload_current_scene()
		return

	# Joystick melayang: muncul di titik sentuh, geser untuk bergerak
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and _joy_touch == -1:
			_joy_touch = t.index
			_joy_origin = t.position
			_joy_current = t.position
			joy_output = Vector2.ZERO
			joystick.queue_redraw()
		elif not t.pressed and t.index == _joy_touch:
			_joy_touch = -1
			joy_output = Vector2.ZERO
			joystick.queue_redraw()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _joy_touch:
			var off: Vector2 = (d.position - _joy_origin).limit_length(JOY_MAX)
			_joy_current = _joy_origin + off
			joy_output = off / JOY_MAX if off.length() > JOY_DEAD else Vector2.ZERO
			joystick.queue_redraw()


# Digambar pada node Joystick lewat signal draw
func _draw_joystick() -> void:
	if _joy_touch == -1:
		return
	joystick.draw_arc(_joy_origin, JOY_MAX, 0.0, TAU, 32, Color(1, 1, 1, 0.25), 2.0)
	joystick.draw_circle(_joy_current, 14.0, Color(1, 1, 1, 0.35))


# Grid titik latar supaya gerakan karakter/kamera terlihat.
# Hapus fungsi ini kalau nanti sudah punya background / TileMap sendiri.
func _draw() -> void:
	if player == null:
		return
	var view := get_viewport_rect().size
	var top_left := player.position - view / 2.0
	var x := floorf(top_left.x / GRID_STEP) * GRID_STEP
	while x < top_left.x + view.x + GRID_STEP:
		var y := floorf(top_left.y / GRID_STEP) * GRID_STEP
		while y < top_left.y + view.y + GRID_STEP:
			draw_circle(Vector2(x, y), 1.0, Color(1, 1, 1, 0.12))
			y += GRID_STEP
		x += GRID_STEP
