class_name ResultRow
extends PanelContainer

var team: TeamData = null
var rank: int = 0
var highlighted: bool = false

@onready var _rank_label: Label = %Rank
@onready var _dot: Label = %Dot
@onready var _name_label: Label = %Name
@onready var _score_label: Label = %Score


func setup(p_rank: int, p_team: TeamData, p_highlighted: bool) -> void:
	rank = p_rank
	team = p_team
	highlighted = p_highlighted

	_dot.add_theme_color_override("font_color", team.color)
	_rank_label.text = str(rank)
	_name_label.text = team.name
	_score_label.text = str(team.score)

	if highlighted:
		_rank_label.add_theme_color_override("font_color", Color("#ffc857"))
		_name_label.add_theme_color_override("font_color", Color("#ffffff"))
		_score_label.add_theme_color_override("font_color", Color("#ffc857"))

	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(12)
	box.content_margin_left = 18.0
	box.content_margin_top = 12.0
	box.content_margin_right = 18.0
	box.content_margin_bottom = 12.0
	box.anti_aliasing = true
	box.bg_color = Color("#1d2333") if highlighted else Color("#171b26")
	box.border_color = Color("#46527a") if highlighted else Color("#252c3f")
	box.set_border_width_all(1)
	if highlighted:
		box.shadow_color = Color(0, 0, 0, 0.2)
		box.shadow_size = 8
	add_theme_stylebox_override("panel", box)
