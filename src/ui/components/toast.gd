class_name AppToast
extends Control

## Top-center floating toast notification styled for Quiet Stage.
## Wraps long messages cleanly within a bounded width and auto-dismisses.

enum Kind {
	INFO = 0,
	SUCCESS = 1,
	ERROR = 2,
	DANGER = 2,
}

const ICON_CHECK: Texture2D = preload("res://assets/icons/check.svg")
const ICON_X: Texture2D = preload("res://assets/icons/x.svg")

const MIN_PANEL_WIDTH := 240.0
const MAX_PANEL_WIDTH := 520.0
const DEFAULT_DURATION := 2.4

var _tween: Tween = null
var _last_message: String = ""

@onready var _panel: PanelContainer = %Panel
@onready var _accent_bar: ColorRect = %AccentBar
@onready var _icon: TextureRect = %Icon
@onready var _info_dot: Panel = %InfoDot
@onready var _message: Label = %Message


func _ready() -> void:
	visible = false
	modulate.a = 0.0
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)


func show_message(message: String, kind: int = Kind.INFO, duration: float = DEFAULT_DURATION) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()

	_last_message = message
	var palette: DesignPalette = _resolve_palette()
	var semantic: Color = _semantic_color(kind, palette)

	_message.text = message
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.add_theme_color_override("font_color", palette.text)
	_accent_bar.color = semantic

	if kind == Kind.SUCCESS:
		_icon.texture = ICON_CHECK
		_icon.modulate = semantic
		_icon.visible = true
		_info_dot.visible = false
	elif kind == Kind.ERROR:
		_icon.texture = ICON_X
		_icon.modulate = semantic
		_icon.visible = true
		_info_dot.visible = false
	else:
		_icon.visible = false
		_info_dot.visible = true
		var dot_box := StyleBoxFlat.new()
		dot_box.bg_color = semantic
		dot_box.set_corner_radius_all(4)
		dot_box.anti_aliasing = true
		_info_dot.add_theme_stylebox_override("panel", dot_box)

	var panel_box := StyleBoxFlat.new()
	panel_box.bg_color = palette.raised_opaque()
	panel_box.border_color = palette.line
	panel_box.set_border_width_all(DesignTokens.BORDER_HAIRLINE)
	panel_box.set_corner_radius_all(DesignTokens.RADIUS_LG)
	panel_box.content_margin_left = float(DesignTokens.SPACE_16)
	panel_box.content_margin_top = float(DesignTokens.SPACE_12)
	panel_box.content_margin_right = float(DesignTokens.SPACE_20)
	panel_box.content_margin_bottom = float(DesignTokens.SPACE_12)
	panel_box.shadow_color = Color(0.0, 0.0, 0.0, 0.42) if palette.dark else Color(0.08, 0.07, 0.05, 0.16)
	panel_box.shadow_size = 24
	panel_box.shadow_offset = Vector2(0.0, 10.0)
	panel_box.anti_aliasing = true
	_panel.add_theme_stylebox_override("panel", panel_box)

	_apply_bounded_width(message)

	visible = true
	var hold_duration: float = maxf(0.4, duration)
	if not is_inside_tree():
		modulate.a = 1.0
		return

	if _is_reduced_motion():
		modulate.a = 1.0
		_tween = create_tween()
		_tween.tween_interval(hold_duration)
		_tween.tween_callback(hide)
		return

	modulate.a = 0.0
	_tween = DesignTokens.create_tween(self)
	_tween.tween_property(self, "modulate:a", 1.0, DesignTokens.MOTION_SCREEN)
	_tween.tween_interval(hold_duration)
	_tween.tween_property(self, "modulate:a", 0.0, DesignTokens.MOTION_SCREEN)
	_tween.tween_callback(hide)


func _on_resized() -> void:
	if visible and not _last_message.is_empty():
		_apply_bounded_width(_last_message)


func _apply_bounded_width(message: String) -> void:
	var max_w: float = MAX_PANEL_WIDTH
	var available_w: float = size.x
	if available_w <= 0.0 and is_inside_tree() and get_viewport() != null:
		available_w = get_viewport().get_visible_rect().size.x
	if available_w > 120.0:
		max_w = minf(MAX_PANEL_WIDTH, available_w - 48.0)

	var text_w: float = 0.0
	var font: Font = _message.get_theme_font("font")
	var fsize: int = _message.get_theme_font_size("font_size")
	if font != null:
		text_w = font.get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	else:
		text_w = float(message.length()) * 9.0

	# Chrome width: padding (16+20) + accent bar (3) + icon (18) + 2*separation (24) + margin buffer (16)
	var ideal_w: float = ceilf(text_w) + 97.0
	var min_w: float = minf(MIN_PANEL_WIDTH, max_w)
	_panel.custom_minimum_size = Vector2(clampf(ideal_w, min_w, max_w), 0.0)


func _semantic_color(kind: int, palette: DesignPalette) -> Color:
	match kind:
		Kind.SUCCESS:
			return palette.success
		Kind.ERROR:
			return palette.danger
		_:
			return palette.info


func _resolve_palette() -> DesignPalette:
	if is_inside_tree():
		var app_node: Node = get_node_or_null("/root/App")
		if app_node != null:
			var app_palette: Variant = app_node.get("palette")
			if app_palette is DesignPalette:
				return app_palette as DesignPalette
			var app_settings: Variant = app_node.get("settings")
			if app_settings is AppSettings:
				var st: AppSettings = app_settings as AppSettings
				return DesignPalette.palette_for(st.theme_mode, st.background_color, st.accent_color, st.panel_opacity)
		var saves_node: Node = get_node_or_null("/root/Saves")
		if saves_node != null:
			var saves_settings: Variant = saves_node.get("settings")
			if saves_settings is AppSettings:
				var st: AppSettings = saves_settings as AppSettings
				return DesignPalette.palette_for(st.theme_mode, st.background_color, st.accent_color, st.panel_opacity)
	return DesignPalette.dark_palette()


func _is_reduced_motion() -> bool:
	if not is_inside_tree():
		return false
	var app_node: Node = get_node_or_null("/root/App")
	if app_node != null:
		var st: Variant = app_node.get("settings")
		if st is AppSettings:
			return (st as AppSettings).reduced_motion
	var saves_node: Node = get_node_or_null("/root/Saves")
	if saves_node != null:
		var st: Variant = saves_node.get("settings")
		if st is AppSettings:
			return (st as AppSettings).reduced_motion
	return false
