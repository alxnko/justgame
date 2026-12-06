class_name AppSettings
extends RefCounted

## Persisted application preferences. File I/O lives in SaveStore.

const DEFAULT_BACKGROUND := Color("#141722")
const DEFAULT_ACCENT := Color("#F5B544")
const DEFAULT_UI_SCALE := 1.0
const MIN_UI_SCALE := 0.8
const MAX_UI_SCALE := 1.4

const THEME_MODE_AUTO := "auto"
const THEME_MODE_DARK := "dark"
const THEME_MODE_LIGHT := "light"
const DEFAULT_THEME_MODE := THEME_MODE_AUTO

const DEFAULT_PANEL_OPACITY := 0.96
const MIN_PANEL_OPACITY := 0.55
const MAX_PANEL_OPACITY := 1.0

const DEFAULT_BACKGROUND_DIM := 0.35
const MIN_BACKGROUND_DIM := 0.0
const MAX_BACKGROUND_DIM := 0.85

const DEFAULT_PRESENTER_SCREEN := -1
const MAX_PRESENTER_SCREEN := 32

const DEFAULT_WINDOW_SIZE := Vector2i(1280, 720)
const MIN_WINDOW_SIZE := Vector2i(960, 540)
const MAX_WINDOW_SIZE := Vector2i(7680, 4320)
const DEFAULT_WINDOW_POSITION := Vector2i(-1, -1)
const MAX_WINDOW_COORD := 16384

const SERIALIZED_KEYS: Array[String] = [
	"background",
	"fullscreen",
	"ui_scale",
	"team_count",
	"last_quiz_id",
	"theme_mode",
	"accent",
	"panel_opacity",
	"background_image",
	"background_dim",
	"presenter_enabled",
	"presenter_screen",
	"presenter_fullscreen",
	"window_size",
	"window_position",
	"reduced_motion",
]

var background_color: Color = DEFAULT_BACKGROUND
var fullscreen: bool = false
var ui_scale: float = DEFAULT_UI_SCALE
var team_count: int = 2
var last_quiz_id: String = ""

var theme_mode: String = DEFAULT_THEME_MODE
var accent_color: Color = DEFAULT_ACCENT
var panel_opacity: float = DEFAULT_PANEL_OPACITY
var background_image: String = ""
var background_dim: float = DEFAULT_BACKGROUND_DIM
var presenter_enabled: bool = false
var presenter_screen: int = DEFAULT_PRESENTER_SCREEN
var presenter_fullscreen: bool = true
var window_size: Vector2i = DEFAULT_WINDOW_SIZE
var window_position: Vector2i = DEFAULT_WINDOW_POSITION
var reduced_motion: bool = false


func reset() -> void:
	background_color = DEFAULT_BACKGROUND
	fullscreen = false
	ui_scale = DEFAULT_UI_SCALE
	team_count = 2
	last_quiz_id = ""
	theme_mode = DEFAULT_THEME_MODE
	accent_color = DEFAULT_ACCENT
	panel_opacity = DEFAULT_PANEL_OPACITY
	background_image = ""
	background_dim = DEFAULT_BACKGROUND_DIM
	presenter_enabled = false
	presenter_screen = DEFAULT_PRESENTER_SCREEN
	presenter_fullscreen = true
	window_size = DEFAULT_WINDOW_SIZE
	window_position = DEFAULT_WINDOW_POSITION
	reduced_motion = false


func clone() -> AppSettings:
	var copy := AppSettings.new()
	copy.background_color = background_color
	copy.fullscreen = fullscreen
	copy.ui_scale = ui_scale
	copy.team_count = team_count
	copy.last_quiz_id = last_quiz_id
	copy.theme_mode = theme_mode
	copy.accent_color = accent_color
	copy.panel_opacity = panel_opacity
	copy.background_image = background_image
	copy.background_dim = background_dim
	copy.presenter_enabled = presenter_enabled
	copy.presenter_screen = presenter_screen
	copy.presenter_fullscreen = presenter_fullscreen
	copy.window_size = window_size
	copy.window_position = window_position
	copy.reduced_motion = reduced_motion
	return copy


func to_dict() -> Dictionary:
	return {
		"background": background_color.to_html(true),
		"fullscreen": fullscreen,
		"ui_scale": ui_scale,
		"team_count": team_count,
		"last_quiz_id": last_quiz_id,
		"theme_mode": _normalize_theme_mode(theme_mode),
		"accent": accent_color.to_html(true),
		"panel_opacity": clampf(panel_opacity, MIN_PANEL_OPACITY, MAX_PANEL_OPACITY),
		"background_image": _sanitize_bare_filename(background_image),
		"background_dim": clampf(background_dim, MIN_BACKGROUND_DIM, MAX_BACKGROUND_DIM),
		"presenter_enabled": presenter_enabled,
		"presenter_screen": clampi(presenter_screen, DEFAULT_PRESENTER_SCREEN, MAX_PRESENTER_SCREEN),
		"presenter_fullscreen": presenter_fullscreen,
		"window_size": [window_size.x, window_size.y],
		"window_position": [window_position.x, window_position.y],
		"reduced_motion": reduced_motion,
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

	var raw_theme_mode: Variant = data.get("theme_mode", DEFAULT_THEME_MODE)
	if typeof(raw_theme_mode) == TYPE_STRING:
		settings.theme_mode = _normalize_theme_mode(str(raw_theme_mode))

	var raw_accent: Variant = data.get("accent", "")
	if typeof(raw_accent) == TYPE_STRING and not str(raw_accent).is_empty():
		settings.accent_color = Color.from_string(str(raw_accent), DEFAULT_ACCENT)

	var raw_opacity: Variant = data.get("panel_opacity", DEFAULT_PANEL_OPACITY)
	if typeof(raw_opacity) == TYPE_INT or typeof(raw_opacity) == TYPE_FLOAT:
		settings.panel_opacity = clampf(float(raw_opacity), MIN_PANEL_OPACITY, MAX_PANEL_OPACITY)

	var raw_bg_image: Variant = data.get("background_image", "")
	if typeof(raw_bg_image) == TYPE_STRING:
		settings.background_image = _sanitize_bare_filename(str(raw_bg_image))

	var raw_bg_dim: Variant = data.get("background_dim", DEFAULT_BACKGROUND_DIM)
	if typeof(raw_bg_dim) == TYPE_INT or typeof(raw_bg_dim) == TYPE_FLOAT:
		settings.background_dim = clampf(float(raw_bg_dim), MIN_BACKGROUND_DIM, MAX_BACKGROUND_DIM)

	settings.presenter_enabled = bool(data.get("presenter_enabled", false))

	var raw_presenter_screen: Variant = data.get("presenter_screen", DEFAULT_PRESENTER_SCREEN)
	if typeof(raw_presenter_screen) == TYPE_INT or typeof(raw_presenter_screen) == TYPE_FLOAT:
		settings.presenter_screen = clampi(int(raw_presenter_screen), DEFAULT_PRESENTER_SCREEN, MAX_PRESENTER_SCREEN)

	settings.presenter_fullscreen = bool(data.get("presenter_fullscreen", true))

	var raw_window_size: Variant = data.get("window_size", null)
	if typeof(raw_window_size) == TYPE_ARRAY:
		var size_arr: Array = raw_window_size
		if size_arr.size() >= 2:
			var w: int = int(size_arr[0])
			var h: int = int(size_arr[1])
			if w > 0 and h > 0:
				settings.window_size = Vector2i(
					clampi(w, MIN_WINDOW_SIZE.x, MAX_WINDOW_SIZE.x),
					clampi(h, MIN_WINDOW_SIZE.y, MAX_WINDOW_SIZE.y)
				)

	var raw_window_pos: Variant = data.get("window_position", null)
	if typeof(raw_window_pos) == TYPE_ARRAY:
		var pos_arr: Array = raw_window_pos
		if pos_arr.size() >= 2:
			var x: int = int(pos_arr[0])
			var y: int = int(pos_arr[1])
			settings.window_position = Vector2i(
				clampi(x, -MAX_WINDOW_COORD, MAX_WINDOW_COORD),
				clampi(y, -MAX_WINDOW_COORD, MAX_WINDOW_COORD)
			)

	settings.reduced_motion = bool(data.get("reduced_motion", false))
	return settings


static func _normalize_theme_mode(raw_mode: String) -> String:
	var mode := raw_mode.strip_edges().to_lower()
	match mode:
		THEME_MODE_AUTO, THEME_MODE_DARK, THEME_MODE_LIGHT:
			return mode
		_:
			return DEFAULT_THEME_MODE


static func _sanitize_bare_filename(name: String) -> String:
	var cleaned := name.strip_edges()
	if cleaned.is_empty() or cleaned.length() > 128:
		return ""
	if cleaned.begins_with(".") or cleaned.contains(".."):
		return ""
	if cleaned.contains("/") or cleaned.contains("\\") or cleaned.contains(":"):
		return ""
	if cleaned.contains("\n") or cleaned.contains("\r") or cleaned.contains("\t"):
		return ""
	return cleaned
