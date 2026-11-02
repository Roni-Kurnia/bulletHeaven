extends Node2D
## Gem XP: dijatuhkan musuh yang mati. Tertarik ke pemain saat dekat,
## lalu terambil dan menambah XP.
## Node (AnimatedSprite2D) diatur di xp_gem.tscn.

const RADIUS := 3.0                      # untuk titik placeholder

@export var collect_range := 8.0         # jarak otomatis terambil
@export var magnet_speed := 200.0

@onready var sprite: AnimatedSprite2D = find_child("*Sprite2D", true, false)

var value := 1
var target: Node2D = null

var _has_art := false
var _magnet := false


func _ready() -> void:
	var frames := sprite.sprite_frames
	if frames != null:
		for anim in frames.get_animation_names():
			if frames.get_frame_count(anim) > 0:
				_has_art = true
		if _has_art:
			if frames.has_animation("default") and frames.get_frame_count("default") > 0:
				sprite.play("default")
			else:
				for anim in frames.get_animation_names():
					if frames.get_frame_count(anim) > 0:
						sprite.play(anim)
						break
	queue_redraw()


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target) or not target.alive:
		return
	var dist := position.distance_to(target.position)
	if dist <= collect_range:
		target.add_xp(value)
		queue_free()
		return
	if dist <= target.pickup_range:
		_magnet = true
	if _magnet:
		position = position.move_toward(target.position, magnet_speed * delta)


func _draw() -> void:
	if not _has_art:
		draw_circle(Vector2.ZERO, RADIUS, Color(0.3, 0.9, 1.0))
