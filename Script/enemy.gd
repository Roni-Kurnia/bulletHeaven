extends Area2D
## Musuh: mengejar pemain, bisa kena damage dan mati.
## Node (AnimatedSprite2D, CollisionShape2D) diatur di enemy.tscn.
## Animasi yang dipakai (opsional, nama di SpriteFrames): "walk", "die".

signal killed

const RADIUS := 6.0                      # untuk titik placeholder

# Cocok untuk nama node "Sprite2D" maupun "AnimatedSprite2D"
@onready var sprite: AnimatedSprite2D = find_child("*Sprite2D", true, false)

var speed := 40.0
var health := 20.0
var contact_damage := 10.0
var xp_value := 1                        # XP yang dijatuhkan saat mati
var target: Node2D = null

var _has_art := false
var _has_die := false
var _flash := 0.0
var _dying := false
var _dying_time := 0.0
var _dying_duration := 0.15


func _ready() -> void:
	add_to_group("enemies")
	speed *= randf_range(0.8, 1.2)
	_check_art()
	if _has_art:
		var frames := sprite.sprite_frames
		if frames.has_animation("walk"):
			sprite.play("walk")
		else:
			var names := frames.get_animation_names()
			if names.size() > 0:
				sprite.play(names[0])


func _check_art() -> void:
	var frames := sprite.sprite_frames
	if frames == null:
		return
	for anim in frames.get_animation_names():
		if frames.get_frame_count(anim) > 0:
			_has_art = true
	_has_die = _has_art and frames.has_animation("die") and frames.get_frame_count("die") > 0


func _physics_process(delta: float) -> void:
	if _dying or target == null or not is_instance_valid(target):
		return
	if not target.alive:
		return
	var diff := target.position - position
	position += diff.normalized() * speed * delta
	if diff.x != 0.0:
		sprite.flip_h = diff.x < 0.0     # hadap ke pemain


func _process(delta: float) -> void:
	if _dying:
		_dying_time += delta
		if _dying_time >= _dying_duration:
			queue_free()
		queue_redraw()
	elif _flash > 0.0:
		_flash = max(0.0, _flash - delta)
		queue_redraw()


func take_damage(amount: float) -> void:
	if _dying:
		return
	health -= amount
	_flash = 0.08
	if health <= 0:
		_dying = true
		remove_from_group("enemies")     # tidak jadi target / tidak melukai lagi
		set_deferred("monitorable", false)
		if _has_die:
			# durasi hidup = panjang animasi "die"
			var frames := sprite.sprite_frames
			var fps := frames.get_animation_speed("die") * sprite.speed_scale
			if fps > 0.0:
				_dying_duration = frames.get_frame_count("die") / fps
			sprite.play("die")
		killed.emit()
	queue_redraw()


func _draw() -> void:
	if _dying:
		var t := _dying_time / _dying_duration
		if _has_die:
			sprite.modulate = Color(1, 1, 1)
			return
		sprite.modulate = Color(1, 1, 1, 1.0 - t)
		draw_circle(Vector2.ZERO, RADIUS * (1.0 + t), Color(1, 0.5, 0.3, 1.0 - t))
		return

	var flashing := _flash > 0.0
	sprite.modulate = Color(1, 0.4, 0.4) if flashing else Color(1, 1, 1)
	# Titik placeholder hanya muncul kalau SpriteFrames belum berisi gambar
	if not _has_art:
		draw_circle(Vector2.ZERO, RADIUS, Color(1, 1, 1) if flashing else Color(0.9, 0.2, 0.25))
