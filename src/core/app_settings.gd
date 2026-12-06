class_name AppSettings
extends RefCounted

## Persisted application preferences. File I/O lives in SaveStore.

const DEFAULT_BACKGROUND := Color("#141722")
const DEFAULT_UI_SCALE := 1.0
const MIN_UI_SCALE := 0.8
const MAX_UI_SCALE := 1.4

var background_color: Color = DEFAULT_BACKGROUND
var fullscreen: bool = false
var ui_scale: float = DEFAULT_UI_SCALE
var team_count: int = 2
var last_quiz_id: String = ""


func reset() -> void:
	background_color = DEFAULT_BACKGROUND
	fullscreen = false
	ui_scale = DEFAULT_UI_SCALE
	team_count = 2
	last_quiz_id = ""


func clone() -> AppSettings:
	var copy := AppSettings.new()
	copy.background_color = background_color
	copy.fullscreen = fullscreen
	copy.ui_scale = ui_scale
	copy.team_count = team_count
	copy.last_quiz_id = last_quiz_id
	return copy


func to_dict() -> Dictionary:
	return {
		"background": background_color.to_html(true),
		"fullscreen": fullscreen,
		"ui_scale": ui_scale,
		"team_count": team_count,
		"last_quiz_id": last_quiz_id,
	}


static func from_variant(raw: Variant) -> AppSettings:
	var settings := AppSettings.new()
	if typeof(raw) != TYPE_DICTIONARY:
		return settings

	var data: Dictionary = raw
	var raw_background: Variant = data.get("background", "")
	if typeof(raw_background) == TYPE_STRING and not str(raw_background).is_empty():
		settings.background_color = Color.from_string(str(raw_background), DEFAULT_BACKGROUND)
	elif data.has("color") and typeof(data["color"]) == TYPE_DICTIONARY:
		# Legacy settings: {"color": {"r": 0.1, "g": 0.1, "b": 0.1}}
		var color_data: Dictionary = data["color"]
		settings.background_color = Color(
			float(color_data.get("r", 0.0)),
			float(color_data.get("g", 0.0)),
			float(color_data.get("b", 0.0)),
			1.0
		)

	settings.fullscreen = bool(data.get("fullscreen", false))
	settings.ui_scale = clampf(float(data.get("ui_scale", DEFAULT_UI_SCALE)), MIN_UI_SCALE, MAX_UI_SCALE)
	settings.team_count = clampi(int(data.get("team_count", 2)), 2, 5)
	settings.last_quiz_id = str(data.get("last_quiz_id", ""))
	return settings
