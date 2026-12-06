extends Control

## Full quiz editor: manage saved quizzes and drafts, edit 1-10 themes x 1-10 questions.
## All persistence goes through Saves; no direct file I/O here.

const THEME_EDITOR_SCENE: PackedScene = preload("res://src/ui/screens/editor/theme_editor.tscn")

@onready var _back_button: Button = %BackButton
@onready var _status_label: Label = %StatusLabel
@onready var _save_button: Button = %SaveButton
@onready var _quiz_list: ItemList = %QuizList
@onready var _empty_list_label: Label = %EmptyListLabel
@onready var _new_button: Button = %NewButton
@onready var _delete_button: Button = %DeleteButton
@onready var _title_edit: LineEdit = %TitleEdit
@onready var _validation_label: Label = %ValidationLabel
@onready var _theme_count_label: Label = %ThemeCountLabel
@onready var _move_theme_left_button: Button = %MoveThemeLeftButton
@onready var _move_theme_right_button: Button = %MoveThemeRightButton
@onready var _add_theme_button: Button = %AddThemeButton
@onready var _remove_theme_button: Button = %RemoveThemeButton
@onready var _theme_tabs: TabContainer = %ThemeTabs
@onready var _delete_dialog: ConfirmationDialog = %DeleteDialog
@onready var _delete_theme_dialog: ConfirmationDialog = %DeleteThemeDialog
@onready var _unsaved_dialog: ConfirmationDialog = %UnsavedDialog

var _quizzes: Array[QuizSet] = []
var _theme_editors: Array[ThemeEditor] = []
var _working_quiz: QuizSet = null
var _previous_id: String = ""
var _dirty: bool = false
var _syncing: bool = false
var _pending_action: Callable = Callable()
var _pending_remove_theme_index: int = -1


func _ready() -> void:
	_back_button.pressed.connect(_on_back_pressed)
	_save_button.pressed.connect(_on_save_pressed)
	_new_button.pressed.connect(_on_new_pressed)
	_delete_button.pressed.connect(_on_delete_pressed)
	_quiz_list.item_selected.connect(_on_quiz_list_selected)
	_title_edit.text_changed.connect(_on_title_changed)

	_move_theme_left_button.pressed.connect(_on_move_theme_left_pressed)
	_move_theme_right_button.pressed.connect(_on_move_theme_right_pressed)
	_add_theme_button.pressed.connect(_on_add_theme_pressed)
	_remove_theme_button.pressed.connect(_on_remove_theme_pressed)
	_theme_tabs.tab_changed.connect(_on_tab_changed)

	_delete_dialog.confirmed.connect(_on_delete_confirmed)
	_delete_theme_dialog.confirmed.connect(_on_delete_theme_confirmed)
	_unsaved_dialog.confirmed.connect(_on_unsaved_confirmed)
	_unsaved_dialog.canceled.connect(_on_unsaved_canceled)

	_refresh_quiz_list()

	if _quizzes.is_empty():
		load_quiz(QuizSet.new_blank(), "")
	else:
		var initial_index := 0
		for index in _quizzes.size():
			if _quizzes[index].id == App.settings.last_quiz_id:
				initial_index = index
				break
		_quiz_list.select(initial_index)
		load_quiz(_quizzes[initial_index].clone(), _quizzes[initial_index].id)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	if key_event.ctrl_pressed and key_event.keycode == KEY_S:
		_on_save_pressed()
		get_viewport().set_input_as_handled()


func load_quiz(quiz: QuizSet, saved_id: String = "") -> void:
	_load_quiz_into_editor(quiz, saved_id)


func get_theme_count() -> int:
	return _theme_editors.size()


func get_current_theme_editor() -> ThemeEditor:
	var index := _theme_tabs.current_tab
	if index < 0 or index >= _theme_editors.size():
		return null
	return _theme_editors[index]


func get_working_quiz() -> QuizSet:
	_write_ui_to_working()
	return _working_quiz


func add_theme() -> bool:
	if _working_quiz == null or _theme_editors.size() >= QuizSet.MAX_THEMES:
		return false
	_write_ui_to_working()

	var theme := QuizTheme.new()
	theme.name = _next_unique_theme_name()
	theme.questions.append(QuestionData.new())
	_working_quiz.themes.append(theme)

	_syncing = true
	var new_index := _theme_editors.size()
	var editor := _create_theme_editor(new_index, theme)
	_theme_tabs.set_tab_title(new_index, editor.get_tab_label())
	_theme_tabs.current_tab = new_index
	_syncing = false

	_dirty = true
	_update_editor_state()
	return true


func remove_theme(index: int) -> bool:
	if _working_quiz == null or _theme_editors.size() <= QuizSet.MIN_THEMES:
		return false
	if index < 0 or index >= _theme_editors.size():
		return false
	_write_ui_to_working()

	var previous_tab := _theme_tabs.current_tab
	_working_quiz.themes.remove_at(index)

	_syncing = true
	var editor := _theme_editors[index]
	_theme_editors.remove_at(index)
	_theme_tabs.remove_child(editor)
	editor.queue_free()

	_reindex_theme_tabs()

	var next_tab := previous_tab
	if previous_tab == index:
		next_tab = mini(index, _theme_editors.size() - 1)
	elif previous_tab > index:
		next_tab = previous_tab - 1
	_theme_tabs.current_tab = clampi(next_tab, 0, _theme_editors.size() - 1)
	_syncing = false

	_dirty = true
	_update_editor_state()
	return true


func move_theme(index: int, delta: int) -> bool:
	if _working_quiz == null or delta == 0:
		return false
	var target := index + delta
	if index < 0 or index >= _theme_editors.size():
		return false
	if target < 0 or target >= _theme_editors.size():
		return false
	_write_ui_to_working()

	var moved_theme := _working_quiz.themes[index]
	_working_quiz.themes.remove_at(index)
	_working_quiz.themes.insert(target, moved_theme)

	_syncing = true
	var moved_editor := _theme_editors[index]
	_theme_editors.remove_at(index)
	_theme_editors.insert(target, moved_editor)
	_theme_tabs.move_child(moved_editor, target)
	_reindex_theme_tabs()
	_theme_tabs.current_tab = target
	_syncing = false

	_dirty = true
	_update_editor_state()
	return true


func _clear_theme_tabs() -> void:
	for editor in _theme_editors:
		if editor.get_parent() == _theme_tabs:
			_theme_tabs.remove_child(editor)
		editor.queue_free()
	_theme_editors.clear()


func _create_theme_editor(index: int, theme: QuizTheme) -> ThemeEditor:
	var editor: ThemeEditor = THEME_EDITOR_SCENE.instantiate() as ThemeEditor
	editor.name = "Theme%d" % (index + 1)
	_theme_tabs.add_child(editor)
	editor.setup(index)
	editor.changed.connect(_on_editor_changed)
	editor.theme_name_changed.connect(_on_theme_tab_name_changed.bind(editor))
	editor.read_into(theme)
	_theme_editors.append(editor)
	return editor


func _reindex_theme_tabs() -> void:
	for index in _theme_editors.size():
		var editor := _theme_editors[index]
		editor.setup(index)
		_theme_tabs.set_tab_title(index, editor.get_tab_label())


func _next_unique_theme_name() -> String:
	var used: Dictionary = {}
	for theme in _working_quiz.themes:
		used[theme.name.strip_edges().to_lower()] = true
	var number := _working_quiz.themes.size() + 1
	while true:
		var candidate := "Тема %d" % number
		if not used.has(candidate.to_lower()):
			return candidate
		number += 1
	return "Тема %d" % (_working_quiz.themes.size() + 1)


func _refresh_quiz_list() -> void:
	_quizzes = Saves.list_quizzes()
	_quiz_list.clear()

	for index in _quizzes.size():
		var quiz := _quizzes[index]
		var label := quiz.title if quiz.is_playable() else "%s (черновик)" % quiz.title
		_quiz_list.add_item(label)
		_quiz_list.set_item_metadata(index, quiz.id)
		_quiz_list.set_item_tooltip(index, label)

	_empty_list_label.visible = _quizzes.is_empty()
	_sync_list_selection()


func _sync_list_selection() -> void:
	if _previous_id.is_empty():
		_quiz_list.deselect_all()
		return
	for index in _quizzes.size():
		if _quizzes[index].id == _previous_id:
			_quiz_list.select(index)
			return
	_quiz_list.deselect_all()


func _load_quiz_into_editor(quiz: QuizSet, saved_id: String) -> void:
	_syncing = true
	_working_quiz = quiz.clone() if quiz != null else QuizSet.new_blank()
	_previous_id = saved_id
	_dirty = false

	if _working_quiz.themes.is_empty():
		var fallback_theme := QuizTheme.new()
		fallback_theme.name = "Тема 1"
		fallback_theme.questions.append(QuestionData.new())
		_working_quiz.themes.append(fallback_theme)

	_title_edit.text = _working_quiz.title
	_clear_theme_tabs()
	for index in _working_quiz.themes.size():
		var editor := _create_theme_editor(index, _working_quiz.themes[index])
		_theme_tabs.set_tab_title(index, editor.get_tab_label())
	if not _theme_editors.is_empty():
		_theme_tabs.current_tab = 0

	_syncing = false
	_sync_list_selection()
	_update_editor_state()


func _write_ui_to_working() -> void:
	if _working_quiz == null:
		return
	_working_quiz.title = _title_edit.text
	while _working_quiz.themes.size() < _theme_editors.size():
		_working_quiz.themes.append(QuizTheme.new())
	if _working_quiz.themes.size() > _theme_editors.size():
		_working_quiz.themes.resize(_theme_editors.size())
	for index in _theme_editors.size():
		_theme_editors[index].write_to(_working_quiz.themes[index])


func _update_editor_state() -> void:
	_write_ui_to_working()
	_delete_button.disabled = _previous_id.is_empty()
	_save_button.text = "Сохранить *" if _dirty else "Сохранить"
	_update_theme_toolbar()

	if _working_quiz == null:
		return

	var summary := _working_quiz.summary_text()
	var errors := _working_quiz.validate()
	if errors.is_empty():
		_status_label.theme_type_variation = &"SuccessLabel"
		_status_label.text = "Готов к игре"
		_validation_label.text = "%s · Все темы и вопросы заполнены — набор появится в меню игры." % summary
	else:
		_status_label.theme_type_variation = &"ValueLabel"
		_status_label.text = "Черновик"
		if errors.size() == 1:
			_validation_label.text = "%s · Черновик: %s" % [summary, errors[0]]
		else:
			_validation_label.text = "%s · Черновик: %s (ещё %d)" % [summary, errors[0], errors.size() - 1]


func _update_theme_toolbar() -> void:
	var count := _theme_editors.size()
	var current_tab := _theme_tabs.current_tab
	_theme_count_label.text = "ТЕМЫ: %d / %d" % [count, QuizSet.MAX_THEMES]
	_add_theme_button.disabled = count >= QuizSet.MAX_THEMES
	_remove_theme_button.disabled = count <= QuizSet.MIN_THEMES
	_move_theme_left_button.disabled = current_tab <= 0
	_move_theme_right_button.disabled = current_tab < 0 or current_tab >= count - 1


func _on_title_changed(_new_text: String) -> void:
	if _syncing:
		return
	_dirty = true
	_update_editor_state()


func _on_theme_tab_name_changed(new_label: String, editor: ThemeEditor) -> void:
	var index := _theme_editors.find(editor)
	if index >= 0 and index < _theme_tabs.get_tab_count():
		_theme_tabs.set_tab_title(index, new_label)


func _on_tab_changed(_tab: int) -> void:
	if _syncing:
		return
	_update_theme_toolbar()


func _on_add_theme_pressed() -> void:
	add_theme()


func _on_remove_theme_pressed() -> void:
	if _theme_editors.size() <= QuizSet.MIN_THEMES:
		return
	var index := _theme_tabs.current_tab
	if index < 0 or index >= _theme_editors.size():
		return
	_pending_remove_theme_index = index
	var theme_label := _theme_editors[index].get_tab_label()
	var q_count := _theme_editors[index].get_question_count()
	_delete_theme_dialog.dialog_text = "Удалить тему «%s» (вопросов: %d)? Это действие нельзя отменить." % [theme_label, q_count]
	_delete_theme_dialog.popup_centered()


func _on_delete_theme_confirmed() -> void:
	var index := _pending_remove_theme_index
	_pending_remove_theme_index = -1
	if index >= 0:
		remove_theme(index)


func _on_move_theme_left_pressed() -> void:
	move_theme(_theme_tabs.current_tab, -1)


func _on_move_theme_right_pressed() -> void:
	move_theme(_theme_tabs.current_tab, 1)


func _on_editor_changed() -> void:
	if _syncing:
		return
	_dirty = true
	_update_editor_state()


func _on_quiz_list_selected(index: int) -> void:
	if index < 0 or index >= _quizzes.size():
		return
	var target_id: String = str(_quiz_list.get_item_metadata(index))
	if target_id == _previous_id:
		return
	var selected_quiz := _quizzes[index]
	_confirm_unsaved_action(func() -> void:
		var fresh := Saves.load_quiz(selected_quiz.id)
		if fresh != null:
			_load_quiz_into_editor(fresh, fresh.id)
		else:
			_load_quiz_into_editor(selected_quiz.clone(), selected_quiz.id)
	)


func _on_new_pressed() -> void:
	_confirm_unsaved_action(func() -> void:
		_load_quiz_into_editor(QuizSet.new_blank(), "")
		_title_edit.grab_focus()
		_title_edit.select_all()
	)


func _on_save_pressed() -> void:
	if _working_quiz == null:
		return
	_write_ui_to_working()
	var result := Saves.save_quiz(_working_quiz, _previous_id)
	if not result.ok:
		_validation_label.text = result.message
		App.toast(result.message, AppToast.Kind.ERROR)
		return

	_previous_id = _working_quiz.id
	_dirty = false
	_title_edit.text = _working_quiz.title
	_refresh_quiz_list()
	_update_editor_state()
	App.toast(result.message, AppToast.Kind.SUCCESS)


func _on_delete_pressed() -> void:
	if _previous_id.is_empty():
		return
	var display_title := _working_quiz.title if _working_quiz != null and not _working_quiz.title.strip_edges().is_empty() else _previous_id
	_delete_dialog.dialog_text = "Удалить набор «%s»? Это действие нельзя отменить." % display_title
	_delete_dialog.popup_centered()


func _on_delete_confirmed() -> void:
	if _previous_id.is_empty():
		return
	var result := Saves.delete_quiz(_previous_id)
	if not result.ok:
		App.toast(result.message, AppToast.Kind.ERROR)
		return

	App.toast(result.message, AppToast.Kind.SUCCESS)
	_previous_id = ""
	_dirty = false
	_refresh_quiz_list()
	if _quizzes.is_empty():
		_load_quiz_into_editor(QuizSet.new_blank(), "")
	else:
		_load_quiz_into_editor(_quizzes[0].clone(), _quizzes[0].id)


func _on_back_pressed() -> void:
	_confirm_unsaved_action(func() -> void:
		App.goto_menu()
	)


func _confirm_unsaved_action(action: Callable) -> void:
	if not _dirty:
		action.call()
		return
	_pending_action = action
	_unsaved_dialog.popup_centered()


func _on_unsaved_confirmed() -> void:
	_dirty = false
	var action := _pending_action
	_pending_action = Callable()
	if action.is_valid():
		action.call()


func _on_unsaved_canceled() -> void:
	_pending_action = Callable()
	_sync_list_selection()
