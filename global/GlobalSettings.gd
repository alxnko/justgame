extends Node

# Global signals
signal settings_updated

var settings_path: String = "user://settings.cfg"
var bg_color: Color = Color(0.06, 0.08, 0.12) # Default Dark Slate
var scale_factor: float = 1.0

func _ready() -> void:
	load_settings()
	apply_settings()

func set_bg_color(color: Color) -> void:
	bg_color = color
	apply_settings()
	save_settings()
	settings_updated.emit()

func set_scale(factor: float) -> void:
	scale_factor = clamp(factor, 0.5, 2.5)
	apply_settings()
	save_settings()
	settings_updated.emit()

func apply_settings() -> void:
	RenderingServer.set_default_clear_color(bg_color)
	get_tree().root.set_content_scale_factor(scale_factor)

func save_settings() -> void:
	var config = ConfigFile.new()
	config.set_value("visual", "bg_color", bg_color)
	config.set_value("visual", "scale_factor", scale_factor)
	config.save(settings_path)

func load_settings() -> void:
	var config = ConfigFile.new()
	var err = config.load(settings_path)
	if err == OK:
		bg_color = config.get_value("visual", "bg_color", bg_color)
		scale_factor = config.get_value("visual", "scale_factor", scale_factor)
