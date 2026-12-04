extends Area2D
## Karakter pemain: bergerak, auto-attack musuh terdekat, XP & level, stat, bisa mati.
## Node (AnimatedSprite2D, CollisionShape2D, Camera2D) diatur di player.tscn.
##
## Stat: ATK (damage peluru), HP, DEF (mengurangi damage yang diterima).
## Upgrade stat dipilih lewat menu di main.gd -> apply_upgrade().
##
## Animasi di SpriteFrames (huruf besar/kecil tidak masalah, semua opsional):
##   diam   : idle / idel / stand
##   gerak  : walk / run / move
##   mati   : die / death / dead

signal died
signal health_changed(current: float, maximum: float)
signal xp_changed(current: int, needed: int, level: int)
signal leveled_up(level: int)

const RADIUS := 8.0                      # dipakai untuk titik placeholder & bar HP
const DEF_SCALE := 50.0                  # makin besar, DEF makin lemah
const UPGRADE_MULT := 1.1                # +10% per upgrade

@export var bullet_scene: PackedScene
@export var speed := 90.0
@export var max_health := 100.0          # stat HP
@export var attack := 10.0               # stat ATK (damage per peluru)
@export var defense := 10.0              # stat DEF
@export var attack_per_level := 2.0      # tambahan ATK setiap naik level
@export var attack_interval := 0.35      # detik antar tembakan
@export var attack_range := 170.0        # jarak maksimum target
@export var bullet_speed := 260.0
@export var invuln_time := 0.5           # kebal sesaat setelah kena hit
@export var pickup_range := 60.0         # jarak gem XP mulai tertarik ke pemain
@export var camera_zoom := 2.0           # makin besar, karakter makin besar di layar

# Cocok untuk nama node "Sprite2D" maupun "AnimatedSprite2D"
@onready var sprite: AnimatedSprite2D = find_child("*Sprite2D", true, false)
@onready var cam: Camera2D = $Camera2D

var health := 0.0
var move_input := Vector2.ZERO           # diisi oleh main dari joystick
var alive := true

var level := 1
var xp := 0
var xp_needed := 5

var _has_art := false
var _anim_idle := ""
var _anim_walk := ""
var _anim_die := ""
var _attack_timer := 0.0
var _invuln := 0.0
var _flash := 0.0


func _ready() -> void:
	health = max_health
	xp_needed = _xp_for_level(level)
	cam.zoom = Vector2(camera_zoom, camera_zoom)
	_setup_animations()
	_update_animation(false)
	health_changed.emit(health, max_health)
	xp_changed.emit(xp, xp_needed, level)


# ---------- Stat & upgrade ----------

## Pengurangan damage dari DEF, 0.0 - 1.0 (DEF 10 -> sekitar 17%)
func get_damage_reduction() -> float:
	return defense / (defense + DEF_SCALE)


## kind: "hp", "atk", atau "def" -> masing-masing naik 10%
func apply_upgrade(kind: String) -> void:
	match kind:
		"hp":
			var old_max := max_health
			max_health = old_max * UPGRADE_MULT
			health += max_health - old_max   # tambahan HP ikut mengisi darah
			health_changed.emit(health, max_health)
		"atk":
			attack *= UPGRADE_MULT
		"def":
			defense *= UPGRADE_MULT


# ---------- Animasi ----------

func _setup_animations() -> void:
	var frames := sprite.sprite_frames
	if frames == null:
		return
	for anim in frames.get_animation_names():
		if frames.get_frame_count(anim) > 0:
			_has_art = true
	if not _has_art:
		return
	_anim_idle = _find_anim(["idle", "idel", "stand"])
	_anim_walk = _find_anim(["walk", "run", "move"])
	_anim_die = _find_anim(["die", "death", "dead"])


func _find_anim(candidates: Array) -> String:
	for anim in sprite.sprite_frames.get_animation_names():
		if String(anim).to_lower() in candidates:
			return String(anim)
	return ""


func _update_animation(moving: bool) -> void:
	if not _has_art:
		return
	var want := _anim_walk if moving else _anim_idle
	if want == "":
		if not moving:
			# tidak ada animasi idle: diam di frame pertama
			sprite.stop()
			sprite.frame = 0
		return
	if sprite.animation != want or not sprite.is_playing():
		sprite.play(want)


# ---------- XP & level ----------

func _xp_for_level(l: int) -> int:
	return 5 + (l - 1) * 4               # Lv1->2: 5, Lv2->3: 9, Lv3->4: 13, ...


func add_xp(amount: int) -> void:
	if not alive:
		return
	xp += amount
	while xp >= xp_needed:
		xp -= xp_needed
		level += 1
		xp_needed = _xp_for_level(level)
		attack += attack_per_level           # tiap naik level: ATK +2
		leveled_up.emit(level)
	xp_changed.emit(xp, xp_needed, level)


# ---------- Loop utama ----------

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
	_update_animation(dir.length() > 0.1)  # diam -> kembali ke idle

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
	b.damage = attack                    # damage peluru = stat ATK
	b.rotation = dir.angle()             # sprite peluru menghadap arah tembak
	get_parent().add_child(b)


func take_damage(amount: float) -> void:
	if not alive:
		return
	var dmg := amount * (1.0 - get_damage_reduction())   # DEF mengurangi damage
	health = maxf(0.0, health - dmg)
	_invuln = invuln_time
	_flash = 0.15
	health_changed.emit(health, max_health)
	if health <= 0.0:
		alive = false
		if _has_art and _anim_die != "":
			sprite.play(_anim_die)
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
		var ratio := clampf(health / max_health, 0.0, 1.0)
		draw_rect(Rect2(-w / 2.0, RADIUS + 3.0, w, 2.0), Color(0.2, 0.2, 0.2))
		draw_rect(Rect2(-w / 2.0, RADIUS + 3.0, w * ratio, 2.0), Color(0.3, 1.0, 0.4))
