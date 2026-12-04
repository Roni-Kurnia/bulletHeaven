extends CanvasLayer
## Popup pause. Semua node (panel, tombol, label) ada di pause_menu.tscn dan
## bisa diatur di editor. Script ini hanya mengatur pindah halaman dan isi teks.
##
## Dipakai oleh main.gd:
##   open(zoom)        -> tampilkan popup
##   close()           -> sembunyikan popup
##   stats_provider    -> Callable yang mengembalikan Dictionary stat (lihat _refresh_stats)
## Signal: resume_pressed, quit_pressed, zoom_changed(value)

signal resume_pressed
signal quit_pressed
signal zoom_changed(value: float)

var stats_provider: Callable             # diisi oleh main.gd

@onready var _pages := {
	"menu": %MenuPage,
	"character": %CharacterPage,
	"settings": %SettingsPage,
}
# kunci Dictionary stat -> Label tempat nilainya ditampilkan
@onready var _value_labels := {
	"level": %ValLevel,
	"xp": %ValXp,
	"hp": %ValHp,
	"atk": %ValAtk,
	"def": %ValDef,
	"speed": %ValSpeed,
	"kill": %ValKill,
	"time": %ValTime,
	"upgrade": %ValUpgrade,
}
@onready var _zoom_label: Label = %ZoomLabel
@onready var _zoom_slider: HSlider = %ZoomSlider


func _ready() -> void:
	%ResumeButton.pressed.connect(func() -> void: resume_pressed.emit())
	%QuitButton.pressed.connect(func() -> void: quit_pressed.emit())
	%SettingButton.pressed.connect(show_page.bind("settings"))
	%CharacterButton.pressed.connect(show_page.bind("character"))
	%CharBackButton.pressed.connect(show_page.bind("menu"))
	%SettingBackButton.pressed.connect(show_page.bind("menu"))
	_zoom_slider.value_changed.connect(_on_zoom_slider_changed)


func open(zoom: float) -> void:
	_zoom_slider.set_value_no_signal(zoom)
	_update_zoom_label(zoom)
	show_page("menu")
	visible = true


func close() -> void:
	visible = false


func show_page(key: String) -> void:
	for k in _pages:
		_pages[k].visible = (k == key)
	if key == "character":
		_refresh_stats()


func _refresh_stats() -> void:
	if not stats_provider.is_valid():
		return
	var stats: Dictionary = stats_provider.call()
	for key in _value_labels:
		_value_labels[key].text = str(stats.get(key, "-"))


func _on_zoom_slider_changed(value: float) -> void:
	_update_zoom_label(value)
	zoom_changed.emit(value)


func _update_zoom_label(value: float) -> void:
	_zoom_label.text = "Zoom kamera: %.1fx" % value
