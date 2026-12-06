class_name TeamNameRow
extends HBoxContainer

signal submitted

var team_index: int = 0

@onready var _dot: Label = %Dot
@onready var _name_edit: LineEdit = %NameEdit


func setup(index: int, color: Color, default_name: String) -> void:
	team_index = index
	_dot.add_theme_color_override("font_color", color)
	_name_edit.placeholder_text = default_name
	_name_edit.text_submitted.connect(func(_text: String) -> void: submitted.emit())


func get_team_name() -> String:
	return _name_edit.text.strip_edges()


func focus_edit() -> void:
	_name_edit.grab_focus()
	_name_edit.select_all()
