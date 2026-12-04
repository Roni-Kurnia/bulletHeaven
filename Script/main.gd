extends Node2D
## Scene utama: joystick sentuh, spawner musuh, XP/level, menu upgrade tiap 5 level,
## tombol pause (popup-nya scene terpisah: pause_menu.tscn), HUD, game over.
## Player, joystick (Control polos), label, dan PauseMenu sudah ada sebagai node di main.tscn.
## Menu upgrade dan tombol pause masih dibuat lewat kode di fungsi _build_*().

const MAX_ENEMIES := 300
const SPAWN_MARGIN := 24.0               # jarak spawn di luar tepi layar
const GRID_STEP := 32
const JOY_MAX := 40.0                    # radius joystick (px)
const JOY_DEAD := 4.0                    # zona mati joystick (px)
const XP_BAR_HEIGHT := 4.0
const GEM_COLLECT_RANGE := 8.0           # jarak gem otomatis terambil
const GEM_MAGNET_SPEED := 200.0          # kecepatan gem tertarik ke pemain
const UPGRADE_EVERY_LEVELS := 5          # menu upgrade muncul tiap kelipatan level ini

# Warna menu / tombol
const LILAC := Color("c8a2c8")           # warna hover / ditekan
const LILAC_DEEP := Color("b496c8")      # sedikit lebih gelap saat ditekan
const BTN_BG := Color(0.16, 0.16, 0.24)
const BTN_BORDER := Color(0.55, 0.5, 0.7)
const BTN_TEXT_DARK := Color(0.1, 0.08, 0.15)

@export var enemy_scene: PackedScene
@export var gem_scene: PackedScene       # kalau kosong, dimuat dari res://Scene/xp_gem.tscn
@export var show_grid := true            # matikan kalau sudah punya background / TileMap

@onready var player: Area2D = $Player
@onready var joystick: Control = $UI/Joystick
@onready var info_label: Label = $UI/InfoLabel
@onready var message_label: Label = $UI/MessageLabel
@onready var pause_menu: CanvasLayer = $PauseMenu   # scene pause_menu.tscn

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

# Menu upgrade
var _pending_upgrades := 0               # upgrade yang menunggu dipilih
var _upgrade_title: Label
var _upgrade_layer: CanvasLayer
var _upgrade_buttons: Dictionary = {}    # "hp"/"atk"/"def" -> Button

# Pause (popup-nya ada di pause_menu.tscn)
var _pause_button: Button


func _ready() -> void:
	randomize()
	if gem_scene == null:
		gem_scene = load("res://Scene/xp_gem.tscn")
	joystick.draw.connect(_draw_ui)
	player.died.connect(_on_player_died)
	player.health_changed.connect(_on_health_changed)
	player.xp_changed.connect(_on_xp_changed)
	player.leveled_up.connect(_on_leveled_up)
	_build_upgrade_ui()
	pause_menu.stats_provider = get_character_stats
	pause_menu.resume_pressed.connect(_close_pause)
	pause_menu.quit_pressed.connect(_on_quit_pressed)
	pause_menu.zoom_changed.connect(_on_zoom_changed)
	_build_pause_button()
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


# ---------- Gaya tombol & panel (dipakai menu upgrade dan pause) ----------

func _make_style(bg: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = BTN_BORDER
	s.set_border_width_all(2)
	s.set_corner_radius_all(8)
	s.set_content_margin_all(10)
	return s


# Normal gelap; hover & ditekan = background lilac.
# Nanti kalau sudah punya asset tombol, ganti StyleBoxFlat di sini dengan StyleBoxTexture.
func _style_button(btn: Button, font_size: int) -> void:
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_stylebox_override("normal", _make_style(BTN_BG))
	btn.add_theme_stylebox_override("hover", _make_style(LILAC))
	btn.add_theme_stylebox_override("pressed", _make_style(LILAC_DEEP))
	btn.add_theme_stylebox_override("hover_pressed", _make_style(LILAC_DEEP))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_hover_color", BTN_TEXT_DARK)
	btn.add_theme_color_override("font_pressed_color", BTN_TEXT_DARK)
	btn.add_theme_color_override("font_hover_pressed_color", BTN_TEXT_DARK)


func _make_dim_layer(layer_index: int) -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = layer_index
	layer.process_mode = Node.PROCESS_MODE_ALWAYS   # tetap aktif saat game pause
	layer.visible = false
	add_child(layer)
	return layer


# ---------- Menu upgrade ----------

func _build_upgrade_ui() -> void:
	_upgrade_layer = _make_dim_layer(10)

	# Latar gelap (juga menahan sentuhan ke game di belakangnya)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.65)
	_upgrade_layer.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	dim.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	center.add_child(box)

	_upgrade_title = Label.new()
	_upgrade_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_upgrade_title.add_theme_font_size_override("font_size", 20)
	box.add_child(_upgrade_title)

	for kind in ["hp", "atk", "def"]:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(260, 64)
		_style_button(btn, 16)
		btn.pressed.connect(_on_upgrade_chosen.bind(kind))
		box.add_child(btn)
		_upgrade_buttons[kind] = btn


func _show_upgrade_menu() -> void:
	if game_over:
		return
	# Lepas joystick supaya karakter tidak terus berjalan setelah menu ditutup
	joy_output = Vector2.ZERO
	_joy_touch = -1
	joystick.queue_redraw()

	_upgrade_title.text = "LEVEL %d\nPilih satu upgrade" % player.level
	var m: float = player.UPGRADE_MULT
	_upgrade_buttons["hp"].text = "+10%% HP\n%d  ->  %d" % [ceili(player.max_health), ceili(player.max_health * m)]
	_upgrade_buttons["atk"].text = "+10%% ATK\n%.1f  ->  %.1f" % [player.attack, player.attack * m]
	_upgrade_buttons["def"].text = "+10%% DEF\n%.1f  ->  %.1f" % [player.defense, player.defense * m]

	_upgrade_layer.visible = true
	get_tree().paused = true


func _on_upgrade_chosen(kind: String) -> void:
	player.apply_upgrade(kind)
	_pending_upgrades = maxi(0, _pending_upgrades - 1)
	if _pending_upgrades > 0:
		_show_upgrade_menu()             # masih ada upgrade yang tertunda
		return
	_upgrade_layer.visible = false
	get_tree().paused = false
	_update_info()


# ---------- Pause ----------

func _build_pause_button() -> void:
	_pause_button = Button.new()
	_pause_button.text = "II"
	_pause_button.focus_mode = Control.FOCUS_NONE
	_style_button(_pause_button, 16)
	$UI.add_child(_pause_button)
	# Kanan atas, di bawah bar XP
	_pause_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_pause_button.offset_left = -46.0
	_pause_button.offset_right = -8.0
	_pause_button.offset_top = 10.0
	_pause_button.offset_bottom = 48.0
	_pause_button.pressed.connect(_open_pause)


func _open_pause() -> void:
	if game_over or _upgrade_layer.visible or pause_menu.visible:
		return
	# Lepas joystick supaya karakter tidak terus berjalan setelah Resume
	joy_output = Vector2.ZERO
	_joy_touch = -1
	joystick.queue_redraw()
	pause_menu.open(player.cam.zoom.x)
	get_tree().paused = true


func _close_pause() -> void:
	pause_menu.close()
	get_tree().paused = false


func _on_quit_pressed() -> void:
	get_tree().quit()                    # menutup game (di Android: keluar ke home)


func _on_zoom_changed(value: float) -> void:
	player.cam.zoom = Vector2(value, value)


# Dipanggil pause_menu.gd saat tab Character dibuka
func get_character_stats() -> Dictionary:
	var reduction := int(round(player.get_damage_reduction() * 100.0))
	return {
		"level": str(_level),
		"xp": "%d / %d" % [_xp, _xp_needed],
		"hp": "%d / %d" % [ceili(player.health), ceili(player.max_health)],
		"atk": "%.1f" % player.attack,
		"def": "%.1f (-%d%%)" % [player.defense, reduction],
		"speed": "%d" % int(player.speed),
		"kill": str(kills),
		"time": _time_text(),
		"upgrade": "Lv %d" % _next_upgrade_level(),
	}


# Tombol Back di Android: buka / tutup pause
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if game_over:
			return
		if pause_menu.visible:
			_close_pause()
		else:
			_open_pause()


# ---------- Musuh ----------

func _spawn_enemy() -> void:
	if enemy_scene == null:
		return
	# Ukuran area yang terlihat kamera (sudah memperhitungkan zoom)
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
	e.health = 20.0 + float(int(elapsed / 45.0)) * 10.0   # makin lama makin tebal
	e.speed = 40.0 + min(elapsed * 0.3, 30.0)
	e.xp_value = 1 + int(elapsed / 90.0)                  # makin lama makin banyak XP
	e.killed.connect(_on_enemy_killed.bind(e))
	enemy_count += 1
	add_child(e)


func _on_enemy_killed(e: Node2D) -> void:
	kills += 1
	enemy_count -= 1
	_drop_gem(e.position, e.xp_value)


# ---------- Gem XP ----------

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


# ---------- Signal player & HUD ----------

func _on_health_changed(_current: float, _maximum: float) -> void:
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
	# Kelipatan 5: game berhenti dan pemain memilih upgrade
	if level % UPGRADE_EVERY_LEVELS == 0:
		_pending_upgrades += 1
		if not _upgrade_layer.visible:
			_show_upgrade_menu()
		return
	message_label.text = "LEVEL UP!\nLv %d\nATK +%d" % [level, int(player.attack_per_level)]
	message_label.visible = true
	_banner_time = 1.0


func _on_player_died() -> void:
	game_over = true
	_banner_time = 0.0
	joy_output = Vector2.ZERO
	_joy_touch = -1
	joystick.queue_redraw()
	_pause_button.visible = false
	message_label.text = "GAME OVER\n\nBertahan: %s\nLevel: %d\nMusuh dikalahkan: %d\n\nTap untuk main lagi" % [_time_text(), _level, kills]
	message_label.visible = true


# HUD saat bermain: hanya level dan HP. Stat lain ada di Pause > Character.
func _update_info() -> void:
	info_label.text = "Lv %d\nHP %d/%d" % [_level, ceili(player.health), ceili(player.max_health)]


func _next_upgrade_level() -> int:
	return (floori(_level / float(UPGRADE_EVERY_LEVELS)) + 1) * UPGRADE_EVERY_LEVELS


func _time_text() -> String:
	var s := int(elapsed)
	return "%d:%02d" % [floori(s / 60.0), s % 60]


# ---------- Input ----------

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
		var on_pause_button := _pause_button.get_global_rect().has_point(t.position)
		if t.pressed and _joy_touch == -1 and not on_pause_button:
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


# ---------- Gambar ----------

# Digambar pada node Joystick lewat signal draw: garis XP + joystick
func _draw_ui() -> void:
	# Garis XP di tepi atas layar; panjang dan warnanya berubah seiring XP terkumpul
	var w := joystick.size.x
	var ratio := clampf(float(_xp) / float(max(1, _xp_needed)), 0.0, 1.0)
	var bar_color := Color.from_hsv(lerpf(0.6, 0.13, ratio), 0.75, 1.0)   # biru -> hijau -> kuning
	joystick.draw_rect(Rect2(0, 0, w, XP_BAR_HEIGHT), Color(1, 1, 1, 0.12))
	joystick.draw_rect(Rect2(0, 0, w * ratio, XP_BAR_HEIGHT), bar_color)

	if _joy_touch == -1:
		return
	joystick.draw_arc(_joy_origin, JOY_MAX, 0.0, TAU, 32, Color(1, 1, 1, 0.25), 2.0)
	joystick.draw_circle(_joy_current, 14.0, Color(1, 1, 1, 0.35))


# Grid titik latar supaya gerakan karakter/kamera terlihat.
# Matikan lewat Inspector (Show Grid) kalau sudah punya background / TileMap sendiri.
func _draw() -> void:
	if not show_grid or player == null:
		return
	var view: Vector2 = get_viewport_rect().size / player.cam.zoom
	var top_left := player.position - view / 2.0
	var x := floorf(top_left.x / GRID_STEP) * GRID_STEP
	while x < top_left.x + view.x + GRID_STEP:
		var y := floorf(top_left.y / GRID_STEP) * GRID_STEP
		while y < top_left.y + view.y + GRID_STEP:
			draw_circle(Vector2(x, y), 1.0, Color(1, 1, 1, 0.12))
			y += GRID_STEP
		x += GRID_STEP
