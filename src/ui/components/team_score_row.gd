class_name TeamScoreRow
extends PanelContainer

## Horizontal scoreboard strip card for one team (Quiet Stage).
## Supports both legacy `setup()`/`set_current()` and `configure(team, active)`,
## plus optional host score-adjustment hooks (+/- step).

signal score_adjust_requested(delta: int)

const DEFAULT_ADJUST_STEP := 100

var team: TeamData = null
var adjust_step: int = DEFAULT_ADJUST_STEP

var _active: bool = false
var _host_adjustable: bool = false
var _palette: DesignPalette = null

@onready var _accent_bar: ColorRect = %AccentBar
@onready var _dot: Label = %Dot
@onready var _name_label: Label = %Name
@onready var _score_label: Label = %Score
@onready var _adjust_controls: HBoxContainer = %AdjustControls
@onready var _minus_button: Button = %MinusButton
@onready var _plus_button: Button = %PlusButton


func _ready() -> void:
	_name_label.clip_text = true
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_minus_button.pressed.connect(func() -> void: score_adjust_requested.emit(-adjust_step))
	_plus_button.pressed.connect(func() -> void: score_adjust_requested.emit(adjust_step))
	_style_adjust_buttons(_resolve_palette(_palette))
	_adjust_controls.visible = _host_adjustable

	if team != null:
		_refresh_view()


func configure(p_team: TeamData, active: bool = false) -> void:
	team = p_team
	_active = active
	if is_node_ready():
		_refresh_view()


func setup(p_team: TeamData) -> void:
	configure(p_team, false)


func set_current(current: bool) -> void:
	_active = current
	if is_node_ready():
		_apply_state_style()


func set_host_adjustable(enabled: bool) -> void:
	_host_adjustable = enabled
	if is_node_ready():
		_adjust_controls.visible = _host_adjustable


func set_palette(palette: DesignPalette) -> void:
	_palette = palette
	if is_node_ready():
		_style_adjust_buttons(_resolve_palette(_palette))
		if team != null:
			_apply_state_style()


func _refresh_view() -> void:
	if team == null:
		return
	_dot.add_theme_color_override("font_color", team.color)
	_name_label.text = team.name
	_score_label.text = str(team.score)
	tooltip_text = "%s: %d" % [team.name, team.score]
	_apply_state_style()


func _apply_state_style() -> void:
	if team == null:
		return
	var palette: DesignPalette = _resolve_palette(_palette)

	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(DesignTokens.RADIUS_MD)
	box.content_margin_left = float(DesignTokens.SPACE_12)
	box.content_margin_top = float(DesignTokens.SPACE_8)
	box.content_margin_right = float(DesignTokens.SPACE_12)
	box.content_margin_bottom = float(DesignTokens.SPACE_8)
	box.set_border_width_all(DesignTokens.BORDER_HAIRLINE)
	box.anti_aliasing = true

	if _active:
		box.bg_color = palette.raised
		box.border_color = Color(palette.accent.r, palette.accent.g, palette.accent.b, 0.55)
		_accent_bar.color = palette.accent
		_name_label.add_theme_color_override("font_color", palette.text)
		_score_label.add_theme_color_override("font_color", palette.accent)
	else:
		box.bg_color = palette.surface
		box.border_color = palette.line
		_accent_bar.color = Color(palette.accent.r, palette.accent.g, palette.accent.b, 0.0)
		_name_label.add_theme_color_override("font_color", palette.muted)
		_score_label.add_theme_color_override("font_color", palette.text)

	add_theme_stylebox_override("panel", box)


func _style_adjust_buttons(palette: DesignPalette) -> void:
	var pad := float(DesignTokens.SPACE_4)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color.TRANSPARENT
	normal.set_corner_radius_all(DesignTokens.RADIUS_SM)
	normal.content_margin_left = pad
	normal.content_margin_top = pad
	normal.content_margin_right = pad
	normal.content_margin_bottom = pad

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(palette.text.r, palette.text.g, palette.text.b, 0.08)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(palette.text.r, palette.text.g, palette.text.b, 0.14)

	for btn in [_minus_button, _plus_button]:
		btn.add_theme_stylebox_override("normal", normal)
		btn.add_theme_stylebox_override("hover", hover)
		btn.add_theme_stylebox_override("pressed", pressed)


func _resolve_palette(explicit: DesignPalette) -> DesignPalette:
	if explicit != null:
		return explicit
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
