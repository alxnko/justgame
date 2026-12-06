class_name TeamScoreRow
extends PanelContainer

var team: TeamData = null

@onready var _dot: Label = %Dot
@onready var _name_label: Label = %Name
@onready var _score_label: Label = %Score


func setup(p_team: TeamData) -> void:
	team = p_team
	_dot.add_theme_color_override("font_color", team.color)
	_name_label.text = team.name
	_score_label.text = str(team.score)
	tooltip_text = "%s: %d" % [team.name, team.score]
	set_current(false)


func set_current(current: bool) -> void:
	if team == null:
		return
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(10)
	box.content_margin_left = 12.0
	box.content_margin_top = 8.0
	box.content_margin_right = 12.0
	box.content_margin_bottom = 8.0
	box.anti_aliasing = true
	if current:
		box.bg_color = Color("#1d2740")
		box.border_color = Color(team.color, 0.7)
		box.set_border_width_all(1)
		_name_label.add_theme_color_override("font_color", Color("#ffffff"))
		_score_label.add_theme_color_override("font_color", team.color)
	else:
		box.bg_color = Color("#171b26")
		box.border_color = Color("#252c3f")
		box.set_border_width_all(1)
		_name_label.remove_theme_color_override("font_color")
		_score_label.remove_theme_color_override("font_color")
	add_theme_stylebox_override("panel", box)
