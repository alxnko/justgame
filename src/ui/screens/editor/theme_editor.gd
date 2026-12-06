class_name ThemeEditor
extends VBoxContainer

## Edits a single QuizTheme (name + dynamic 1-10 QuestionEditor entries).

signal changed
signal theme_name_changed(new_name: String)

const QUESTION_EDITOR_SCENE: PackedScene = preload("res://src/ui/screens/editor/question_editor.tscn")

@onready var _theme_name_edit: LineEdit = %ThemeNameEdit
@onready var _questions_count_label: Label = %QuestionsCountLabel
@onready var _add_question_button: Button = %AddQuestionButton
@onready var _questions_scroll: ScrollContainer = %QuestionsScroll
@onready var _questions_box: VBoxContainer = %QuestionsBox

var _theme_index: int = 0
var _syncing: bool = false
var _question_editors: Array[QuestionEditor] = []


func _ready() -> void:
	_theme_name_edit.text_changed.connect(_on_theme_name_text_changed)
	_add_question_button.pressed.connect(_on_add_question_pressed)
	_update_placeholder()
	_update_question_controls()


func setup(index: int) -> void:
	_theme_index = index
	if is_node_ready():
		_update_placeholder()


func get_theme_index() -> int:
	return _theme_index


func get_question_count() -> int:
	return _question_editors.size()


func read_into(theme: QuizTheme) -> void:
	_syncing = true
	_clear_question_editors()
	if theme == null:
		_theme_name_edit.text = ""
		_append_question_editor(null)
	else:
		_theme_name_edit.text = theme.name
		if theme.questions.is_empty():
			_append_question_editor(null)
		else:
			for question in theme.questions:
				_append_question_editor(question)
	_update_question_controls()
	_syncing = false


func write_to(theme: QuizTheme) -> void:
	if theme == null:
		return
	theme.name = _theme_name_edit.text
	while theme.questions.size() < _question_editors.size():
		theme.questions.append(QuestionData.new())
	if theme.questions.size() > _question_editors.size():
		theme.questions.resize(_question_editors.size())
	for index in _question_editors.size():
		_question_editors[index].write_to(theme.questions[index])


func add_question(initial_data: QuestionData = null) -> bool:
	if _question_editors.size() >= QuizTheme.MAX_QUESTIONS:
		return false
	_append_question_editor(initial_data)
	_update_question_controls()
	if not _syncing:
		changed.emit()
	return true


func remove_question(index: int) -> bool:
	if _question_editors.size() <= QuizTheme.MIN_QUESTIONS:
		return false
	if index < 0 or index >= _question_editors.size():
		return false
	var editor := _question_editors[index]
	_question_editors.remove_at(index)
	_questions_box.remove_child(editor)
	editor.queue_free()
	for remaining_index in _question_editors.size():
		_question_editors[remaining_index].setup(remaining_index)
	_update_question_controls()
	if not _syncing:
		changed.emit()
	return true


func get_tab_label() -> String:
	var trimmed := _theme_name_edit.text.strip_edges() if is_node_ready() else ""
	if trimmed.is_empty():
		return "Тема %d" % (_theme_index + 1)
	if trimmed.length() > 16:
		return trimmed.left(15) + "…"
	return trimmed


func _clear_question_editors() -> void:
	for editor in _question_editors:
		if editor.get_parent() == _questions_box:
			_questions_box.remove_child(editor)
		editor.queue_free()
	_question_editors.clear()


func _append_question_editor(question: QuestionData) -> QuestionEditor:
	var index := _question_editors.size()
	var editor: QuestionEditor = QUESTION_EDITOR_SCENE.instantiate() as QuestionEditor
	_questions_box.add_child(editor)
	editor.setup(index)
	editor.changed.connect(_on_question_changed)
	editor.remove_requested.connect(_on_question_remove_requested)
	editor.read_into(question)
	_question_editors.append(editor)
	return editor


func _update_placeholder() -> void:
	_theme_name_edit.placeholder_text = "Название темы %d" % (_theme_index + 1)


func _update_question_controls() -> void:
	var count := _question_editors.size()
	var can_remove := count > QuizTheme.MIN_QUESTIONS
	for editor in _question_editors:
		editor.set_removable(can_remove)
	if is_node_ready():
		_add_question_button.disabled = count >= QuizTheme.MAX_QUESTIONS
		_questions_count_label.text = "ВОПРОСЫ: %d / %d" % [count, QuizTheme.MAX_QUESTIONS]


func _on_add_question_pressed() -> void:
	if add_question():
		_scroll_to_bottom.call_deferred()


func _scroll_to_bottom() -> void:
	if not is_node_ready():
		return
	var vbar := _questions_scroll.get_v_scroll_bar()
	if vbar != null:
		_questions_scroll.scroll_vertical = int(vbar.max_value)


func _on_question_remove_requested(editor: QuestionEditor) -> void:
	var index := _question_editors.find(editor)
	if index >= 0:
		remove_question(index)


func _on_theme_name_text_changed(_new_text: String) -> void:
	if _syncing:
		return
	theme_name_changed.emit(get_tab_label())
	changed.emit()


func _on_question_changed() -> void:
	if _syncing:
		return
	changed.emit()
