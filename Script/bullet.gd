extends Area2D
## Peluru: terbang lurus, kena musuh -> damage lalu hilang.
## Node (AnimatedSprite2D, CollisionShape2D) diatur di bullet.tscn.
## Animasi yang dipakai: "default" (atau animasi pertama yang ada).

# Cocok untuk nama node "Sprite2D" maupun "AnimatedSprite2D"
@onready var sprite: AnimatedSprite2D = find_child("*Sprite2D", true, false)

var velocity := Vector2.ZERO
var damage := 10.0
var life := 1.5

var _has_art := false


func _ready() -> void:
	area_entered.connect(_on_area_entered)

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


func _physics_process(delta: float) -> void:
	position += velocity * delta
	life -= delta
	if life <= 0.0:
		queue_free()


func _on_area_entered(area: Area2D) -> void:
	if is_queued_for_deletion():
		return
	if area.is_in_group("enemies"):
		area.take_damage(damage)
		queue_free()


func _draw() -> void:
	# Titik placeholder hanya muncul kalau SpriteFrames belum berisi gambar
	if not _has_art:
		draw_circle(Vector2.ZERO, 2.5, Color(1.0, 0.9, 0.3))
