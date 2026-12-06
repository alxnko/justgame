class_name QuestionEditor
extends PanelContainer

## Edits a single QuestionData entry inside a ThemeEditor.

signal changed
signal remove_requested(editor: QuestionEditor)

@onready var _header_label: Label = %HeaderLabel
@onready var _type_select: OptionButton = %TypeSelect
@onready var _remove_button: Button = %RemoveButton
@onready var _question_edit: TextEdit = %QuestionEdit
@onready var _text_box: VBoxContainer = %TextBox
@onready var _answer_edit: LineEdit = %AnswerEdit
@onready var _choice_box: VBoxContainer = %ChoiceBox
@onready var _option_1: LineEdit = %Option1
@onready var _option_2: LineEdit = %Option2
@onready var _option_3: LineEdit = %Option3
@onready var _option_4: LineEdit = %Option4
@onready var _correct_select: OptionButton = %CorrectSelect

var _question_index: int = 0
var _syncing: bool = false
var _can_remove: bool = true
var _option_edits: Array[LineEdit] = []


func _ready() -> void:
	_option_edits = [_option_1, _option_2, _option_3, _option_4]

	_type_select.clear()
	_type_select.add_item("Текст", QuestionData.Type.TEXT)
	_type_select.add_item("Выбор", QuestionData.Type.CHOICE)

	_correct_select.clear()
	for index in 4:
		_correct_select.add_item("Вариант %d" % (index + 1), index)

	_type_select.item_selected.connect(_on_type_selected)
	_remove_button.pressed.connect(_on_remove_pressed)
	_question_edit.text_changed.connect(_emit_changed)
	_answer_edit.text_changed.connect(_on_line_text_changed)
	for edit in _option_edits:
		edit.text_changed.connect(_on_line_text_changed)
	_correct_select.item_selected.connect(_on_correct_selected)

	_update_header()
	_remove_button.disabled = not _can_remove
	_apply_type_visibility(QuestionData.Type.TEXT)


func setup(index: int) -> void:
	_question_index = index
	if is_node_ready():
		_update_header()


func get_question_index() -> int:
	return _question_index


func set_removable(can_remove: bool) -> void:
	_can_remove = can_remove
	if is_node_ready():
		_remove_button.disabled = not _can_remove


func read_into(question: QuestionData) -> void:
	_syncing = true
	if question == null:
		_type_select.select(0)
		_question_edit.text = ""
		_answer_edit.text = ""
		for edit in _option_edits:
			edit.text = ""
		_correct_select.select(0)
		_apply_type_visibility(QuestionData.Type.TEXT)
		_syncing = false
		return

	var type_index := 1 if question.is_choice() else 0
	_type_select.select(type_index)
	_question_edit.text = question.text
	_answer_edit.text = question.answer

	for index in _option_edits.size():
		if index < question.options.size():
			_option_edits[index].text = question.options[index]
		else:
			_option_edits[index].text = ""

	_correct_select.select(clampi(question.correct_index, 0, 3))
	_apply_type_visibility(question.type)
	_syncing = false


func write_to(question: QuestionData) -> void:
	if question == null:
		return
	question.text = _question_edit.text
	question.type = QuestionData.Type.CHOICE if _type_select.selected == 1 else QuestionData.Type.TEXT
	question.answer = _answer_edit.text

	var opts: Array[String] = []
	for edit in _option_edits:
		opts.append(edit.text)
	question.options = opts
	question.correct_index = clampi(_correct_select.selected, 0, 3)


func _update_header() -> void:
	var value := (_question_index + 1) * GameSession.POINTS_PER_QUESTION_STEP
	_header_label.text = "Вопрос %d · %d" % [_question_index + 1, value]


func _apply_type_visibility(question_type: QuestionData.Type) -> void:
	var is_choice := question_type == QuestionData.Type.CHOICE
	_text_box.visible = not is_choice
	_choice_box.visible = is_choice


func _on_type_selected(index: int) -> void:
	var question_type := QuestionData.Type.CHOICE if index == 1 else QuestionData.Type.TEXT
	_apply_type_visibility(question_type)
	_emit_changed()


func _on_line_text_changed(_new_text: String) -> void:
	_emit_changed()


func _on_correct_selected(_index: int) -> void:
	_emit_changed()


func _on_remove_pressed() -> void:
	remove_requested.emit(self)


func _emit_changed() -> void:
	if _syncing:
		return
	changed.emit()
