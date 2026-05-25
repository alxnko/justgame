extends PanelContainer

@onready var title_label: Label = find_child("Title")
@onready var status_label: Label = find_child("Status")
@onready var color_picker: ColorPickerButton = find_child("ColorPickerButton")
@onready var scale_label: Label = find_child("Value")

const TITLES = {
	"Menu": "ГЛАВНОЕ МЕНЮ",
	"Editor": "РЕДАКТОР",
	"Teams": "КОМАНДЫ",
	"Game": "ИГРА",
	"Result": "РЕЗУЛЬТАТЫ"
}

func _ready() -> void:
	# 1. Initialize Labels with clean mapping
	if title_label:
		var raw_name = get_tree().current_scene.name
		
		# UX FIX: Remove "JUST GAME" branding from Gameplay to save space
		if raw_name == "Game":
			title_label.hide()
		else:
			title_label.show()
			if TITLES.has(raw_name):
				title_label.text = TITLES[raw_name]
			else:
				title_label.text = "JUST GAME"
				for key in TITLES.keys():
					if key in raw_name:
						title_label.text = TITLES[key]
						break
	
	# 2. Connect Buttons
	var minus = find_child("Minus")
	var plus = find_child("Plus")
	var full = find_child("FullScreen")
	
	if minus: minus.pressed.connect(func(): GlobalSettings.set_scale(GlobalSettings.scale_factor - 0.1))
	if plus: plus.pressed.connect(func(): GlobalSettings.set_scale(GlobalSettings.scale_factor + 0.1))
	if full: full.pressed.connect(_on_full_screen_pressed)
	
	if color_picker:
		color_picker.color = GlobalSettings.bg_color
		color_picker.color_changed.connect(_on_color_changed)
	
	# 3. Global Sync
	GlobalSettings.settings_updated.connect(_on_settings_updated)
	_on_settings_updated()

func _on_settings_updated() -> void:
	if scale_label:
		scale_label.text = str(int(GlobalSettings.scale_factor * 100)) + "%"
	if color_picker:
		color_picker.color = GlobalSettings.bg_color

func _on_color_changed(color: Color) -> void:
	GlobalSettings.set_bg_color(color)

func _on_full_screen_pressed() -> void:
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

func set_title(text: String) -> void:
	if title_label: title_label.text = text.to_upper()

func set_status(text: String) -> void:
	if status_label: status_label.text = text.to_upper()
