class_name AppSettings
extends RefCounted

## Persisted application preferences. File I/O lives in SaveStore.

const DEFAULT_BACKGROUND := Color("#0B0C0F")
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
const DEFAULT_PRESENTER_SCALE := 1.2
const MIN_PRESENTER_SCALE := 0.8
const MAX_PRESENTER_SCALE := 2.0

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
	"presenter_scale",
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
var presenter_scale: float = DEFAULT_PRESENTER_SCALE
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
	presenter_scale = DEFAULT_PRESENTER_SCALE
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
	copy.presenter_scale = presenter_scale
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
		"presenter_scale": clampf(presenter_scale, MIN_PRESENTER_SCALE, MAX_PRESENTER_SCALE),
		"window_size": [window_size.x, window_size.y],
		"window_position": [window_position.x, window_position.y],
		"reduced_motion": reduced_motion,
	}


static func from_variant(raw: Variant) -> AppSettings:
	var settings := AppSettings.new()
	if typeof(raw) != TYPE_DICTIONARY:
		return settings

	var data: Dictionary = raw
	var raw_background := _as_string(data.get("background", ""), "")
	if not raw_background.is_empty():
		settings.background_color = Color.from_string(raw_background, DEFAULT_BACKGROUND)
	elif data.has("color") and typeof(data["color"]) == TYPE_DICTIONARY:
		# Legacy settings: {"color": {"r": 0.1, "g": 0.1, "b": 0.1}}
		var color_data: Dictionary = data["color"]
		settings.background_color = Color(
			_as_float(color_data.get("r", 0.0), 0.0),
			_as_float(color_data.get("g", 0.0), 0.0),
			_as_float(color_data.get("b", 0.0), 0.0),
			1.0
		)

	settings.fullscreen = _as_bool(data.get("fullscreen", false), false)
	settings.ui_scale = clampf(_as_float(data.get("ui_scale", DEFAULT_UI_SCALE), DEFAULT_UI_SCALE), MIN_UI_SCALE, MAX_UI_SCALE)
	settings.team_count = clampi(_as_int(data.get("team_count", 2), 2), 2, 5)
	settings.last_quiz_id = _as_string(data.get("last_quiz_id", ""), "")

	var raw_theme_mode := _as_string(data.get("theme_mode", DEFAULT_THEME_MODE), DEFAULT_THEME_MODE)
	settings.theme_mode = _normalize_theme_mode(raw_theme_mode)

	var raw_accent := _as_string(data.get("accent", ""), "")
	if not raw_accent.is_empty():
		settings.accent_color = Color.from_string(raw_accent, DEFAULT_ACCENT)

	settings.panel_opacity = clampf(
		_as_float(data.get("panel_opacity", DEFAULT_PANEL_OPACITY), DEFAULT_PANEL_OPACITY),
		MIN_PANEL_OPACITY,
		MAX_PANEL_OPACITY
	)

	settings.background_image = _sanitize_bare_filename(_as_string(data.get("background_image", ""), ""))

	settings.background_dim = clampf(
		_as_float(data.get("background_dim", DEFAULT_BACKGROUND_DIM), DEFAULT_BACKGROUND_DIM),
		MIN_BACKGROUND_DIM,
		MAX_BACKGROUND_DIM
	)

	settings.presenter_enabled = _as_bool(data.get("presenter_enabled", false), false)
	settings.presenter_screen = clampi(
		_as_int(data.get("presenter_screen", DEFAULT_PRESENTER_SCREEN), DEFAULT_PRESENTER_SCREEN),
		DEFAULT_PRESENTER_SCREEN,
		MAX_PRESENTER_SCREEN
	)
	settings.presenter_fullscreen = _as_bool(data.get("presenter_fullscreen", true), true)
	settings.presenter_scale = clampf(
		_as_float(data.get("presenter_scale", DEFAULT_PRESENTER_SCALE), DEFAULT_PRESENTER_SCALE),
		MIN_PRESENTER_SCALE,
		MAX_PRESENTER_SCALE
	)

	var raw_window_size: Variant = data.get("window_size", null)
	if typeof(raw_window_size) == TYPE_ARRAY:
		var size_arr: Array = raw_window_size
		if size_arr.size() >= 2 and _is_numeric(size_arr[0]) and _is_numeric(size_arr[1]):
			var w := _as_int(size_arr[0], 0)
			var h := _as_int(size_arr[1], 0)
			if w > 0 and h > 0:
				settings.window_size = Vector2i(
					clampi(w, MIN_WINDOW_SIZE.x, MAX_WINDOW_SIZE.x),
					clampi(h, MIN_WINDOW_SIZE.y, MAX_WINDOW_SIZE.y)
				)

	var raw_window_pos: Variant = data.get("window_position", null)
	if typeof(raw_window_pos) == TYPE_ARRAY:
		var pos_arr: Array = raw_window_pos
		if pos_arr.size() >= 2 and _is_numeric(pos_arr[0]) and _is_numeric(pos_arr[1]):
			var x := _as_int(pos_arr[0], DEFAULT_WINDOW_POSITION.x)
			var y := _as_int(pos_arr[1], DEFAULT_WINDOW_POSITION.y)
			settings.window_position = Vector2i(
				clampi(x, -MAX_WINDOW_COORD, MAX_WINDOW_COORD),
				clampi(y, -MAX_WINDOW_COORD, MAX_WINDOW_COORD)
			)

	settings.reduced_motion = _as_bool(data.get("reduced_motion", false), false)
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


static func _is_numeric(value: Variant) -> bool:
	var t := typeof(value)
	if t == TYPE_INT:
		return true
	if t == TYPE_FLOAT:
		var f: float = value
		return not is_nan(f) and not is_inf(f)
	return false


static func _as_string(value: Variant, fallback: String = "") -> String:
	var t := typeof(value)
	if t == TYPE_STRING:
		return value
	if t == TYPE_STRING_NAME:
		return String(value)
	return fallback


static func _as_int(value: Variant, fallback: int = 0) -> int:
	var t := typeof(value)
	if t == TYPE_INT:
		return value
	if t == TYPE_FLOAT:
		var f: float = value
		if is_nan(f) or is_inf(f):
			return fallback
		return int(f)
	return fallback


static func _as_float(value: Variant, fallback: float = 0.0) -> float:
	var t := typeof(value)
	if t == TYPE_FLOAT or t == TYPE_INT:
		var f: float = float(value)
		if is_nan(f) or is_inf(f):
			return fallback
		return f
	return fallback


static func _as_bool(value: Variant, fallback: bool = false) -> bool:
	if typeof(value) == TYPE_BOOL:
		return value
	return fallback
