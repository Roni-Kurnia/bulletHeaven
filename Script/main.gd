extends Node2D
## Scene utama: joystick sentuh, spawner musuh, XP/level di HUD, game over.
## Player, joystick (Control polos), dan label sudah ada sebagai node di main.tscn.

const MAX_ENEMIES := 300
const SPAWN_MARGIN := 24.0               # jarak spawn di luar tepi layar
const GRID_STEP := 32
const JOY_MAX := 40.0                    # radius joystick (px)
const JOY_DEAD := 4.0                    # zona mati joystick (px)
const XP_BAR_HEIGHT := 5.0
const GEM_COLLECT_RANGE := 8.0           # jarak gem otomatis terambil
const GEM_MAGNET_SPEED := 200.0          # kecepatan gem tertarik ke pemain

@export var enemy_scene: PackedScene
@export var gem_scene: PackedScene       # kalau kosong, dimuat dari res://xp_gem.tscn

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

var _level := 1
var _xp := 0
var _xp_needed := 5
var _banner_time := 0.0                  # lama tulisan LEVEL UP tampil
var _spawn_timer := 1.0
var _gems: Array = []                    # gem XP yang sedang ada di lantai


func _ready() -> void:
	randomize()
	if gem_scene == null:
		gem_scene = load("res://Scene/xp_gem.tscn")
	joystick.draw.connect(_draw_ui)
	player.died.connect(_on_player_died)
	player.health_changed.connect(_on_health_changed)
	player.xp_changed.connect(_on_xp_changed)
	player.leveled_up.connect(_on_leveled_up)
	_update_info()


func _process(delta: float) -> void:
	queue_redraw()                       # gambar ulang grid latar

	if _banner_time > 0.0:
		_banner_time -= delta
		if _banner_time <= 0.0 and not game_over:
			message_label.visible = false

	if game_over:
		game_over_time += delta
		return

	elapsed += delta
	player.move_input = joy_output
	_update_gems(delta)

	# Spawn makin cepat dan makin banyak seiring waktu
	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_timer = max(0.12, 1.0 - elapsed * 0.012)
		var count := 1 + int(elapsed / 30.0)
		for i in count:
			if enemy_count < MAX_ENEMIES:
				_spawn_enemy()

	_update_info()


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
	e.xp_value = 1 + int(elapsed / 90.0) # makin lama makin banyak XP
	e.killed.connect(_on_enemy_killed.bind(e))
	enemy_count += 1
	add_child(e)


func _on_enemy_killed(e: Node2D) -> void:
	kills += 1
	enemy_count -= 1
	_drop_gem(e.position, e.xp_value)


func _drop_gem(pos: Vector2, value: int) -> void:
	if gem_scene == null:
		return
	var g = gem_scene.instantiate()
	g.position = pos
	g.set_meta("value", value)           # data disimpan di meta, tanpa script di node gem
	g.set_meta("magnet", false)

	# Mainkan animasi kalau SpriteFrames sudah berisi gambar
	var has_art := false
	var spr = g.find_child("*Sprite2D", true, false)
	if spr != null and spr.sprite_frames != null:
		for anim in spr.sprite_frames.get_animation_names():
			if spr.sprite_frames.get_frame_count(anim) > 0 and not has_art:
				has_art = true
				spr.play(anim)
	g.set_meta("art", has_art)

	g.draw.connect(_draw_gem.bind(g))
	add_child(g)
	_gems.append(g)


# Titik placeholder gem (hanya kalau belum ada gambar)
func _draw_gem(g: Node2D) -> void:
	if not g.get_meta("art", false):
		g.draw_circle(Vector2.ZERO, 3.0, Color(0.3, 0.9, 1.0))


func _update_gems(delta: float) -> void:
	if not player.alive:
		return
	for i in range(_gems.size() - 1, -1, -1):
		var g = _gems[i]
		if not is_instance_valid(g):
			_gems.remove_at(i)
			continue
		var dist: float = g.position.distance_to(player.position)
		if dist <= GEM_COLLECT_RANGE:
			player.add_xp(g.get_meta("value", 1))
			g.queue_free()
			_gems.remove_at(i)
			continue
		if dist <= player.pickup_range:
			g.set_meta("magnet", true)
		if g.get_meta("magnet", false):
			g.position = g.position.move_toward(player.position, GEM_MAGNET_SPEED * delta)


func _on_health_changed(_current: int, _maximum: int) -> void:
	_update_info()


func _on_xp_changed(current: int, needed: int, level: int) -> void:
	_xp = current
	_xp_needed = needed
	_level = level
	_update_info()
	joystick.queue_redraw()              # bar XP ikut digambar ulang


func _on_leveled_up(level: int) -> void:
	if game_over:
		return
	message_label.text = "LEVEL UP!\nLv %d" % level
	message_label.visible = true
	_banner_time = 1.0


func _on_player_died() -> void:
	game_over = true
	_banner_time = 0.0
	joy_output = Vector2.ZERO
	_joy_touch = -1
	joystick.queue_redraw()
	message_label.text = "GAME OVER\n\nBertahan: %s\nLevel: %d\nMusuh dikalahkan: %d\n\nTap untuk main lagi" % [_time_text(), _level, kills]
	message_label.visible = true


func _update_info() -> void:
	info_label.text = "HP %d/%d   Lv %d\nXP %d/%d   Kill %d   %s" % [
		player.health, player.max_health, _level, _xp, _xp_needed, kills, _time_text()
	]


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


# Digambar pada node Joystick lewat signal draw: bar XP + joystick
func _draw_ui() -> void:
	# Bar XP di tepi atas layar
	var w := joystick.size.x
	var ratio := clampf(float(_xp) / float(max(1, _xp_needed)), 0.0, 1.0)
	joystick.draw_rect(Rect2(0, 0, w, XP_BAR_HEIGHT), Color(0, 0, 0, 0.5))
	joystick.draw_rect(Rect2(0, 0, w * ratio, XP_BAR_HEIGHT), Color(0.3, 0.9, 1.0))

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
