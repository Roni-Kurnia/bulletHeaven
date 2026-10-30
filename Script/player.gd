extends Area2D
## Karakter pemain: bergerak, auto-attack musuh terdekat, bisa mati.
## Node (AnimatedSprite2D, CollisionShape2D, Camera2D) diatur di player.tscn.
## Animasi yang dipakai (opsional, nama di SpriteFrames): "idle", "walk", "die".

signal died
signal health_changed(current: int, maximum: int)

const RADIUS := 8.0                      # dipakai untuk titik placeholder & bar HP

@export var bullet_scene: PackedScene
@export var speed := 90.0
@export var max_health := 100
@export var attack_interval := 0.35      # detik antar tembakan
@export var attack_range := 170.0        # jarak maksimum target
@export var bullet_speed := 260.0
@export var bullet_damage := 1
@export var invuln_time := 0.5           # kebal sesaat setelah kena hit

# Cocok untuk nama node "Sprite2D" maupun "AnimatedSprite2D"
@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var cam: Camera2D = $Camera2D

var health := 0
var move_input := Vector2.ZERO           # diisi oleh main dari joystick
var alive := true

var _has_art := false
var _attack_timer := 0.0
var _invuln := 0.0
var _flash := 0.0


func _ready() -> void:
	health = max_health
	_has_art = _check_art()
	_play("idle")
	health_changed.emit(health, max_health)


func _check_art() -> bool:
	var frames := sprite.sprite_frames
	if frames == null:
		return false
	for anim in frames.get_animation_names():
		if frames.get_frame_count(anim) > 0:
			return true
	return false


func _play(anim: String) -> void:
	if not _has_art:
		return
	var frames := sprite.sprite_frames
	if frames.has_animation(anim):
		if sprite.animation != anim or not sprite.is_playing():
			sprite.play(anim)
	elif anim == "idle":
		# tidak ada animasi idle: berhenti di frame pertama
		sprite.stop()
		sprite.frame = 0


func _physics_process(delta: float) -> void:
	if not alive:
		return

	# Gerak: joystick sentuh, atau keyboard (panah / WASD) untuk tes di PC
	var dir := move_input
	var kb := Vector2(
		float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT))
		- float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))
		- float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP))
	)
	if kb != Vector2.ZERO:
		dir = kb.normalized()
	position += dir * speed * delta
	if dir.x != 0.0:
		sprite.flip_h = dir.x < 0.0      # hadap kiri/kanan
	_play("walk" if dir.length() > 0.1 else "idle")

	# Serangan otomatis
	_attack_timer -= delta
	if _attack_timer <= 0.0:
		var target := _find_nearest_enemy()
		if target != null:
			_shoot(target)
			_attack_timer = attack_interval
		else:
			_attack_timer = 0.1          # cek lagi sebentar

	# Kena musuh (contact damage)
	_invuln -= delta
	if _invuln <= 0.0:
		for area in get_overlapping_areas():
			if area.is_in_group("enemies"):
				take_damage(area.contact_damage)
				break


func _process(delta: float) -> void:
	_flash = max(0.0, _flash - delta)
	modulate.a = 0.5 if (_invuln > 0.0 and int(_invuln * 20.0) % 2 == 0) else 1.0
	queue_redraw()


func _find_nearest_enemy() -> Node2D:
	var best: Node2D = null
	var best_d := attack_range * attack_range
	for e in get_tree().get_nodes_in_group("enemies"):
		var d := position.distance_squared_to(e.position)
		if d < best_d:
			best_d = d
			best = e
	return best


func _shoot(target: Node2D) -> void:
	if bullet_scene == null:
		return
	var b = bullet_scene.instantiate()
	var dir := (target.position - position).normalized()
	b.position = position
	b.velocity = dir * bullet_speed
	b.damage = bullet_damage
	b.rotation = dir.angle()             # sprite peluru menghadap arah tembak
	get_parent().add_child(b)


func take_damage(amount: int) -> void:
	if not alive:
		return
	health = max(0, health - amount)
	_invuln = invuln_time
	_flash = 0.15
	health_changed.emit(health, max_health)
	if health <= 0:
		alive = false
		_play("die")
		died.emit()


func _draw() -> void:
	var tint := Color(1, 1, 1)
	if not alive:
		tint = Color(0.4, 0.4, 0.4)
	elif _flash > 0.0:
		tint = Color(1, 0.3, 0.3)

	sprite.modulate = tint
	# Titik placeholder hanya muncul kalau SpriteFrames belum berisi gambar
	if not _has_art:
		draw_circle(Vector2.ZERO, RADIUS, tint)

	# Bar HP kecil di bawah karakter
	if alive:
		var w := 20.0
		var ratio := float(health) / float(max_health)
		draw_rect(Rect2(-w / 2.0, RADIUS + 3.0, w, 2.0), Color(0.2, 0.2, 0.2))
		draw_rect(Rect2(-w / 2.0, RADIUS + 3.0, w * ratio, 2.0), Color(0.3, 1.0, 0.4))
