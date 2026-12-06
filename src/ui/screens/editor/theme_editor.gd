class_name ThemeEditor
extends VBoxContainer

## Edits a single QuizTheme (name + dynamic 1-10 QuestionEditor entries).
## Lazy by design: question editors are instantiated only while this theme
## is the active tab (`activate()`); `park()` frees them again. Every edit
## mutates the shared QuizTheme/QuestionData model directly, so parking never
## loses data and no whole-quiz rewrite is needed on keystrokes.

signal changed
signal theme_name_changed(new_name: String)
signal attach_image_requested(editor: QuestionEditor, field: int, size_code: String)
signal image_preview_clicked(texture: Texture2D, filename: String)

const QUESTION_EDITOR_SCENE: PackedScene = preload("res://src/ui/screens/editor/question_editor.tscn")

@onready var _theme_name_edit: LineEdit = %ThemeNameEdit
@onready var _questions_count_label: Label = %QuestionsCountLabel
@onready var _add_question_button: Button = %AddQuestionButton
@onready var _questions_scroll: ScrollContainer = %QuestionsScroll
@onready var _questions_box: VBoxContainer = %QuestionsBox

var _theme: QuizTheme = null
var _theme_index: int = 0
var _quiz_id: String = ""
var _active: bool = false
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
	return _theme.questions.size() if _theme != null else _question_editors.size()


func get_tab_label() -> String:
	var trimmed := _theme_name_edit.text.strip_edges() if is_node_ready() else ""
	if trimmed.is_empty():
		return "Тема %d" % (_theme_index + 1)
	if trimmed.length() > 16:
		return trimmed.left(15) + "…"
	return trimmed


func read_into(theme: QuizTheme) -> void:
	_syncing = true
	_theme = theme
	_clear_question_editors()
	_theme_name_edit.text = theme.name if theme != null else ""
	if _active:
		_build_question_editors()
	_update_question_controls()
	_syncing = false


## Instantiates the question editors from the model (active tab only).
func activate() -> void:
	if _active:
		return
	_active = true
	_build_question_editors()
	_update_question_controls()


## Frees the mounted question editors; every edit already lives in the model.
func park() -> void:
	if not _active:
		return
	_active = false
	_clear_question_editors()
	_update_question_controls()


func is_active() -> bool:
	return _active


func set_quiz_id(quiz_id: String) -> void:
	_quiz_id = quiz_id
	for editor in _question_editors:
		editor.set_quiz_id(quiz_id)


func add_question(initial_data: QuestionData = null) -> bool:
	if _theme == null or _theme.questions.size() >= QuizTheme.MAX_QUESTIONS:
		return false
	var question := initial_data if initial_data != null else QuestionData.new()
	_theme.questions.append(question)
	if _active:
		_append_question_editor(question, _theme.questions.size() - 1)
	_update_question_controls()
	if not _syncing:
		changed.emit()
	return true


func remove_question(index: int) -> bool:
	if _theme == null or _theme.questions.size() <= QuizTheme.MIN_QUESTIONS:
		return false
	if index < 0 or index >= _theme.questions.size():
		return false
	_theme.questions.remove_at(index)
	if _active:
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


func _clear_question_editors() -> void:
	for editor in _question_editors:
		if editor.get_parent() == _questions_box:
			_questions_box.remove_child(editor)
		editor.queue_free()
	_question_editors.clear()


func _build_question_editors() -> void:
	_clear_question_editors()
	if _theme == null:
		_append_question_editor(null, 0)
		return
	if _theme.questions.is_empty():
		_theme.questions.append(QuestionData.new())
	for index in _theme.questions.size():
		_append_question_editor(_theme.questions[index], index)


func _append_question_editor(question: QuestionData, index: int) -> QuestionEditor:
	var editor: QuestionEditor = QUESTION_EDITOR_SCENE.instantiate() as QuestionEditor
	_questions_box.add_child(editor)
	editor.setup(index)
	editor.set_quiz_id(_quiz_id)
	editor.changed.connect(_on_question_changed)
	editor.remove_requested.connect(_on_question_remove_requested)
	editor.attach_image_requested.connect(
		func(owner_editor: QuestionEditor, field: int, size_code: String) -> void:
			attach_image_requested.emit(owner_editor, field, size_code)
	)
	editor.image_preview_clicked.connect(
		func(texture: Texture2D, filename: String) -> void:
			image_preview_clicked.emit(texture, filename)
	)
	editor.read_into(question)
	_question_editors.append(editor)
	return editor


func _update_question_controls() -> void:
	var count := _theme.questions.size() if _theme != null else _question_editors.size()
	var can_remove := count > QuizTheme.MIN_QUESTIONS
	for editor in _question_editors:
		editor.set_removable(can_remove)
	if is_node_ready():
		_add_question_button.disabled = count >= QuizTheme.MAX_QUESTIONS
		_questions_count_label.text = "ВОПРОСЫ: %d / %d" % [count, QuizTheme.MAX_QUESTIONS]


func _update_placeholder() -> void:
	_theme_name_edit.placeholder_text = "Название темы %d" % (_theme_index + 1)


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


func _on_theme_name_text_changed(new_text: String) -> void:
	if _syncing:
		return
	if _theme != null:
		_theme.name = new_text
	theme_name_changed.emit(get_tab_label())
	changed.emit()


func _on_question_changed() -> void:
	if _syncing:
		return
	changed.emit()
