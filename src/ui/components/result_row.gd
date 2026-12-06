class_name ResultRow
extends PanelContainer

## Editorial standings row for the Results screen (Quiet Stage).
## Supports both `configure(rank, team, is_leader)` and legacy `setup()`.

var team: TeamData = null
var rank: int = 0
var highlighted: bool = false

var _palette: DesignPalette = null

@onready var _rank_label: Label = %Rank
@onready var _dot: Label = %Dot
@onready var _name_label: Label = %Name
@onready var _score_label: Label = %Score


func _ready() -> void:
	_name_label.clip_text = true
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if team != null:
		_refresh_view()


func configure(p_rank: int, p_team: TeamData, is_leader: bool) -> void:
	setup(p_rank, p_team, is_leader)


func setup(p_rank: int, p_team: TeamData, p_highlighted: bool) -> void:
	rank = p_rank
	team = p_team
	highlighted = p_highlighted
	if is_node_ready():
		_refresh_view()


func set_palette(palette: DesignPalette) -> void:
	_palette = palette
	if is_node_ready() and team != null:
		_refresh_view()


func _refresh_view() -> void:
	if team == null:
		return
	var palette: DesignPalette = _resolve_palette(_palette)

	_dot.add_theme_color_override("font_color", team.color)
	_rank_label.text = "#%d" % rank
	_name_label.text = team.name
	_score_label.text = "%d\u00A0%s" % [team.score, _points_word(team.score)]
	tooltip_text = "#%d · %s — %d %s" % [rank, team.name, team.score, _points_word(team.score)]

	theme_type_variation = &"AccentPanel" if highlighted else &"CardPanel"
	remove_theme_stylebox_override("panel")

	if highlighted:
		_rank_label.add_theme_color_override("font_color", palette.accent)
		_name_label.add_theme_color_override("font_color", palette.text)
		_score_label.add_theme_color_override("font_color", palette.accent)
	else:
		_rank_label.add_theme_color_override("font_color", palette.muted)
		_name_label.add_theme_color_override("font_color", palette.text)
		_score_label.add_theme_color_override("font_color", palette.text)


static func _points_word(score: int) -> String:
	var mod100: int = absi(score) % 100
	var mod10: int = absi(score) % 10
	if mod100 >= 11 and mod100 <= 14:
		return "очков"
	if mod10 == 1:
		return "очко"
	if mod10 >= 2 and mod10 <= 4:
		return "очка"
	return "очков"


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
