extends Control

@export var color_picker: ColorPickerButton

func _ready() -> void:
	if not color_picker: color_picker = find_child("ColorPickerButton", true, false)
	
	if color_picker:
		color_picker.color = GlobalSettings.bg_color
		# Use direct connection for reliability
		if color_picker.color_changed.is_connected(_on_color_changed):
			color_picker.color_changed.disconnect(_on_color_changed)
		color_picker.color_changed.connect(_on_color_changed)
	
	if GlobalSettings.settings_updated.is_connected(_on_global_settings_updated):
		GlobalSettings.settings_updated.disconnect(_on_global_settings_updated)
	GlobalSettings.settings_updated.connect(_on_global_settings_updated)

func _on_color_changed(color: Color) -> void:
	GlobalSettings.set_bg_color(color)

func _on_global_settings_updated() -> void:
	if color_picker:
		color_picker.color = GlobalSettings.bg_color
