extends Control

## Full quiz editor: manage saved quizzes and drafts, edit 1-10 themes x 1-10
## questions. Theme tabs are lazy (only the active tab instantiates its
## question editors), validation is debounced (~200 ms) and every keystroke
## mutates only the active question object instead of rewriting the whole
## working quiz. Inline image editing goes through Saves.import_media; quiz
## exchange uses .justquiz bundles, duplication and search stay in the
## sidebar. No direct file I/O happens in this script.

const THEME_EDITOR_SCENE: PackedScene = preload("res://src/ui/screens/editor/theme_editor.tscn")
const VALIDATION_DEBOUNCE_SEC := 0.2
const IMAGE_FILTER := "*.png, *.jpg, *.jpeg, *.webp, *.bmp ; Изображения"
const BUNDLE_FILTER := "*.justquiz ; Набор вопросов justgame"

@onready var _back_button: Button = %BackButton
@onready var _status_label: Label = %StatusLabel
@onready var _save_button: Button = %SaveButton
@onready var _search_icon: TextureRect = %SearchIcon
@onready var _search_edit: LineEdit = %SearchEdit
@onready var _quiz_list: ItemList = %QuizList
@onready var _empty_list_label: Label = %EmptyListLabel
@onready var _new_button: Button = %NewButton
@onready var _duplicate_button: Button = %DuplicateButton
@onready var _import_button: Button = %ImportButton
@onready var _export_button: Button = %ExportButton
@onready var _delete_button: Button = %DeleteButton
@onready var _title_edit: LineEdit = %TitleEdit
@onready var _validation_label: Label = %ValidationLabel
@onready var _theme_count_label: Label = %ThemeCountLabel
@onready var _move_theme_left_button: Button = %MoveThemeLeftButton
@onready var _move_theme_right_button: Button = %MoveThemeRightButton
@onready var _add_theme_button: Button = %AddThemeButton
@onready var _remove_theme_button: Button = %RemoveThemeButton
@onready var _theme_tabs: TabContainer = %ThemeTabs
@onready var _confirm_dialog: AppConfirmDialog = %ConfirmDialog
@onready var _lightbox: ImageLightbox = %Lightbox

var _quizzes: Array[QuizSet] = []
var _filtered_quizzes: Array[QuizSet] = []
var _theme_editors: Array[ThemeEditor] = []
var _working_quiz: QuizSet = null
var _previous_id: String = ""
var _dirty: bool = false
var _syncing: bool = false
var _pending_action: Callable = Callable()
var _pending_remove_theme_index: int = -1
var _active_theme_index: int = -1
var _validation_timer: Timer = null
var _attach_editor: QuestionEditor = null
var _attach_field: int = 0
var _attach_size: String = RichText.SIZE_MEDIUM
var _image_dialog: FileDialog = null
var _export_dialog: FileDialog = null
var _import_dialog: FileDialog = null


func _ready() -> void:
	_back_button.pressed.connect(_on_back_pressed)
	_save_button.pressed.connect(_on_save_pressed)
	_new_button.pressed.connect(_on_new_pressed)
	_duplicate_button.pressed.connect(_on_duplicate_pressed)
	_import_button.pressed.connect(_on_import_pressed)
	_export_button.pressed.connect(_on_export_pressed)
	_delete_button.pressed.connect(_on_delete_pressed)
	_quiz_list.item_selected.connect(_on_quiz_list_selected)
	_search_edit.text_changed.connect(_on_search_changed)
	_title_edit.text_changed.connect(_on_title_changed)

	_move_theme_left_button.pressed.connect(_on_move_theme_left_pressed)
	_move_theme_right_button.pressed.connect(_on_move_theme_right_pressed)
	_add_theme_button.pressed.connect(_on_add_theme_pressed)
	_remove_theme_button.pressed.connect(_on_remove_theme_pressed)
	_theme_tabs.tab_changed.connect(_on_tab_changed)

	_confirm_dialog.confirmed.connect(_on_confirm_dialog_confirmed)
	_confirm_dialog.cancelled.connect(_on_confirm_dialog_cancelled)

	_validation_timer = Timer.new()
	_validation_timer.name = "ValidationDebounceTimer"
	_validation_timer.one_shot = true
	_validation_timer.wait_time = VALIDATION_DEBOUNCE_SEC
	_validation_timer.timeout.connect(_on_validation_timeout)
	add_child(_validation_timer)

	App.register_lightbox(_lightbox)
	App.theme_changed.connect(_on_theme_changed)
	_apply_chrome_colors()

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


# ---------------------------------------------------------------------------
# Public API (kept stable for callers outside this screen)
# ---------------------------------------------------------------------------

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
	return _working_quiz


func add_theme() -> bool:
	if _working_quiz == null or _working_quiz.themes.size() >= QuizSet.MAX_THEMES:
		return false

	var theme := QuizTheme.new()
	theme.name = _next_unique_theme_name()
	theme.questions.append(QuestionData.new())
	_working_quiz.themes.append(theme)

	_syncing = true
	var new_index := _working_quiz.themes.size() - 1
	var editor := _create_theme_editor(new_index, theme)
	_theme_tabs.set_tab_title(new_index, editor.get_tab_label())
	_syncing = false

	_theme_tabs.current_tab = new_index
	_activate_theme_tab(new_index)

	_mark_dirty()
	_update_editor_state()
	return true


func remove_theme(index: int) -> bool:
	if _working_quiz == null or _working_quiz.themes.size() <= QuizSet.MIN_THEMES:
		return false
	if index < 0 or index >= _theme_editors.size():
		return false

	var previous_tab := _theme_tabs.current_tab
	_working_quiz.themes.remove_at(index)

	_syncing = true
	var editor := _theme_editors[index]
	_theme_editors.remove_at(index)
	_theme_tabs.remove_child(editor)
	editor.queue_free()
	if _active_theme_index == index:
		_active_theme_index = -1
	elif _active_theme_index > index:
		_active_theme_index -= 1
	_reindex_theme_tabs()

	var next_tab := previous_tab
	if previous_tab == index:
		next_tab = mini(index, _theme_editors.size() - 1)
	elif previous_tab > index:
		next_tab = previous_tab - 1
	next_tab = clampi(next_tab, 0, _theme_editors.size() - 1)
	_theme_tabs.current_tab = next_tab
	_syncing = false

	_activate_theme_tab(next_tab)

	_mark_dirty()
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

	var moved_theme: QuizTheme = _working_quiz.themes[index]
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

	_activate_theme_tab(target)

	_mark_dirty()
	_update_editor_state()
	return true


# ---------------------------------------------------------------------------
# Lazy theme tabs
# ---------------------------------------------------------------------------

func _clear_theme_tabs() -> void:
	for editor in _theme_editors:
		if editor.get_parent() == _theme_tabs:
			_theme_tabs.remove_child(editor)
		editor.queue_free()
	_theme_editors.clear()
	_active_theme_index = -1


func _create_theme_editor(index: int, theme: QuizTheme) -> ThemeEditor:
	var editor: ThemeEditor = THEME_EDITOR_SCENE.instantiate() as ThemeEditor
	editor.name = "Theme%d" % (index + 1)
	_theme_tabs.add_child(editor)
	editor.setup(index)
	editor.set_quiz_id(_previous_id)
	editor.changed.connect(_on_editor_changed)
	editor.theme_name_changed.connect(_on_theme_tab_name_changed.bind(editor))
	editor.attach_image_requested.connect(_on_attach_image_requested)
	editor.image_preview_clicked.connect(_on_image_preview_clicked)
	editor.read_into(theme)
	_theme_editors.append(editor)
	return editor


func _reindex_theme_tabs() -> void:
	for index in _theme_editors.size():
		var editor := _theme_editors[index]
		editor.setup(index)
		_theme_tabs.set_tab_title(index, editor.get_tab_label())


func _activate_theme_tab(tab: int) -> void:
	if tab < 0 or tab >= _theme_editors.size():
		return
	if (
		_active_theme_index >= 0
		and _active_theme_index != tab
		and _active_theme_index < _theme_editors.size()
	):
		_theme_editors[_active_theme_index].park()
	_theme_editors[tab].activate()
	_active_theme_index = tab


func _next_unique_theme_name() -> String:
	var used: Dictionary = {}
	if _working_quiz != null:
		for theme in _working_quiz.themes:
			if theme != null:
				used[theme.name.strip_edges().to_lower()] = true
	var number := _working_quiz.themes.size() + 1
	for _i in 200:
		var candidate := "Тема %d" % number
		if not used.has(candidate.to_lower()):
			return candidate
		number += 1
	return "Тема %d" % (_working_quiz.themes.size() + 1)


# ---------------------------------------------------------------------------
# Quiz loading & state
# ---------------------------------------------------------------------------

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
	_theme_tabs.current_tab = 0
	_syncing = false

	_activate_theme_tab(0)
	_sync_list_selection()
	_update_editor_state()


func _update_editor_state() -> void:
	_delete_button.disabled = _previous_id.is_empty()
	_duplicate_button.disabled = _previous_id.is_empty()
	_export_button.disabled = _previous_id.is_empty()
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
		_status_label.theme_type_variation = &"WarningLabel"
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


func _mark_dirty() -> void:
	_dirty = true
	_save_button.text = "Сохранить *"
	_schedule_validation()


func _schedule_validation() -> void:
	if _validation_timer != null and is_instance_valid(_validation_timer):
		_validation_timer.start(VALIDATION_DEBOUNCE_SEC)


func _on_validation_timeout() -> void:
	_update_editor_state()


# ---------------------------------------------------------------------------
# Quiz library: list, search, selection
# ---------------------------------------------------------------------------

func _refresh_quiz_list() -> void:
	_quizzes = Saves.list_quizzes()
	_apply_list_filter()


func _apply_list_filter() -> void:
	var query := _search_edit.text.strip_edges().to_lower() if is_node_ready() else ""
	_filtered_quizzes.clear()
	_quiz_list.clear()

	for quiz in _quizzes:
		if not query.is_empty() and not quiz.title.to_lower().contains(query):
			continue
		_filtered_quizzes.append(quiz)

	var palette := App.current_palette
	for index in _filtered_quizzes.size():
		var quiz := _filtered_quizzes[index]
		var playable := quiz.is_playable()
		var label := quiz.title if playable else "%s (черновик)" % quiz.title
		_quiz_list.add_item(label)
		_quiz_list.set_item_metadata(index, quiz.id)
		_quiz_list.set_item_tooltip(index, label)
		if not playable:
			_quiz_list.set_item_custom_fg_color(index, palette.warning)

	if is_node_ready():
		var searching := not query.is_empty()
		if searching:
			_empty_list_label.text = "Ничего не найдено. Измените запрос или создайте новый набор."
		else:
			_empty_list_label.text = "Пока нет сохранённых наборов. Создайте новый справа."
		_empty_list_label.visible = _filtered_quizzes.is_empty()

	_sync_list_selection()


func _sync_list_selection() -> void:
	if not is_node_ready():
		return
	if _previous_id.is_empty():
		_quiz_list.deselect_all()
		return
	for index in _filtered_quizzes.size():
		if _filtered_quizzes[index].id == _previous_id:
			_quiz_list.select(index)
			return
	_quiz_list.deselect_all()


func _select_and_load_quiz(quiz_id: String) -> void:
	if quiz_id.is_empty():
		return
	var fresh := Saves.load_quiz(quiz_id)
	if fresh != null:
		_load_quiz_into_editor(fresh, fresh.id)
		return
	for quiz in _quizzes:
		if quiz.id == quiz_id:
			_load_quiz_into_editor(quiz.clone(), quiz.id)
			return


# ---------------------------------------------------------------------------
# Change tracking
# ---------------------------------------------------------------------------

func _on_title_changed(new_text: String) -> void:
	if _syncing:
		return
	if _working_quiz != null:
		_working_quiz.title = new_text
	_mark_dirty()


func _on_editor_changed() -> void:
	if _syncing:
		return
	_mark_dirty()


func _on_theme_tab_name_changed(new_label: String, editor: ThemeEditor) -> void:
	var index := _theme_editors.find(editor)
	if index >= 0 and index < _theme_tabs.get_tab_count():
		_theme_tabs.set_tab_title(index, new_label)


func _on_tab_changed(tab: int) -> void:
	if _syncing:
		return
	_activate_theme_tab(tab)
	_update_theme_toolbar()


# ---------------------------------------------------------------------------
# Theme toolbar handlers
# ---------------------------------------------------------------------------

func _on_add_theme_pressed() -> void:
	add_theme()


func _on_remove_theme_pressed() -> void:
	if _theme_editors.size() <= QuizSet.MIN_THEMES:
		return
	var index := _theme_tabs.current_tab
	if index < 0 or index >= _theme_editors.size():
		return
	_pending_remove_theme_index = index
	var editor := _theme_editors[index]
	var theme_label := editor.get_tab_label()
	var question_count := editor.get_question_count()
	_ask_confirmation(
		"Удалить тему",
		"Удалить тему «%s» (вопросов: %d)? Это действие нельзя отменить." % [theme_label, question_count],
		"Удалить",
		true,
		_remove_theme_confirmed
	)


func _remove_theme_confirmed() -> void:
	var index := _pending_remove_theme_index
	_pending_remove_theme_index = -1
	if index >= 0:
		remove_theme(index)


func _on_move_theme_left_pressed() -> void:
	move_theme(_theme_tabs.current_tab, -1)


func _on_move_theme_right_pressed() -> void:
	move_theme(_theme_tabs.current_tab, 1)


# ---------------------------------------------------------------------------
# Confirmation plumbing (AppConfirmDialog)
# ---------------------------------------------------------------------------

func _ask_confirmation(title: String, body: String, confirm_text: String, danger: bool, action: Callable) -> void:
	_pending_action = action
	_confirm_dialog.ask(title, body, confirm_text, "Отмена", danger)


func _confirm_unsaved_action(action: Callable) -> void:
	if not _dirty:
		action.call()
		return
	_ask_confirmation(
		"Несохранённые изменения",
		"Есть несохранённые изменения. Продолжить без сохранения?",
		"Продолжить",
		false,
		action
	)


func _on_confirm_dialog_confirmed() -> void:
	var action := _pending_action
	_pending_action = Callable()
	if action.is_valid():
		action.call()


func _on_confirm_dialog_cancelled() -> void:
	_pending_action = Callable()
	_pending_remove_theme_index = -1
	_sync_list_selection()


# ---------------------------------------------------------------------------
# Library actions: new, select, save, delete, duplicate
# ---------------------------------------------------------------------------

func _on_new_pressed() -> void:
	_confirm_unsaved_action(func() -> void:
		_load_quiz_into_editor(QuizSet.new_blank(), "")
		_title_edit.grab_focus()
		_title_edit.select_all()
	)


func _on_quiz_list_selected(index: int) -> void:
	if index < 0 or index >= _filtered_quizzes.size():
		return
	var target_id: String = str(_quiz_list.get_item_metadata(index))
	if target_id == _previous_id:
		return
	_confirm_unsaved_action(func() -> void:
		_select_and_load_quiz(target_id)
	)


func _on_search_changed(_new_text: String) -> void:
	_apply_list_filter()


func _on_save_pressed() -> void:
	_save_working_quiz()


func _save_working_quiz() -> bool:
	if _working_quiz == null:
		return false
	var result := Saves.save_quiz(_working_quiz, _previous_id)
	if not result.ok:
		_validation_label.text = result.message
		App.toast(result.message, AppToast.Kind.ERROR)
		return false

	_previous_id = _working_quiz.id
	_dirty = false

	_syncing = true
	_title_edit.text = _working_quiz.title
	_syncing = false

	_sync_quiz_id_to_editors()
	_refresh_quiz_list()
	_update_editor_state()
	_prune_unused_media()
	App.toast(result.message, AppToast.Kind.SUCCESS)
	return true


func _sync_quiz_id_to_editors() -> void:
	for editor in _theme_editors:
		editor.set_quiz_id(_previous_id)


func _prune_unused_media() -> void:
	if _working_quiz == null or _previous_id.is_empty():
		return
	var refs := RichText.refs_from_quiz(_working_quiz)
	Saves.prune_media(_previous_id, refs)


func _on_delete_pressed() -> void:
	if _previous_id.is_empty():
		return
	var display_title := _working_quiz.title if _working_quiz != null and not _working_quiz.title.strip_edges().is_empty() else _previous_id
	_ask_confirmation(
		"Удалить набор",
		"Удалить набор «%s»? Это действие нельзя отменить." % display_title,
		"Удалить",
		true,
		_delete_confirmed
	)


func _delete_confirmed() -> void:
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
		_select_and_load_quiz(_quizzes[0].id)


func _on_duplicate_pressed() -> void:
	if _previous_id.is_empty():
		App.toast("Сначала сохраните набор", AppToast.Kind.ERROR)
		return
	_confirm_unsaved_action(func() -> void:
		var result := Saves.duplicate_quiz(_previous_id)
		if not result.ok:
			App.toast(result.message, AppToast.Kind.ERROR)
			return
		App.toast(result.message, AppToast.Kind.SUCCESS)
		_refresh_quiz_list()
		_select_and_load_quiz(str(result.data))
	)


# ---------------------------------------------------------------------------
# .justquiz import / export
# ---------------------------------------------------------------------------

func _on_import_pressed() -> void:
	_confirm_unsaved_action(_popup_import_dialog)


func _popup_import_dialog() -> void:
	if _import_dialog == null or not is_instance_valid(_import_dialog):
		_import_dialog = _make_bundle_dialog(true)
		add_child(_import_dialog)
	_import_dialog.popup_centered_ratio(0.6)


func _on_import_file_selected(path: String) -> void:
	var result := Saves.import_quiz_bundle(path)
	if not result.ok:
		App.toast(result.message, AppToast.Kind.ERROR)
		return
	App.toast(result.message, AppToast.Kind.SUCCESS)
	_refresh_quiz_list()
	_select_and_load_quiz(str(result.data))


func _on_export_pressed() -> void:
	if _working_quiz == null:
		return
	if _previous_id.is_empty() or _dirty:
		_ask_confirmation(
			"Экспорт набора",
			"Набор будет сохранён, затем выберите файл для экспорта .justquiz.",
			"Сохранить и выбрать файл",
			false,
			func() -> void:
				if _save_working_quiz():
					_open_export_dialog()
		)
		return
	_open_export_dialog()


func _open_export_dialog() -> void:
	if _working_quiz == null or _previous_id.is_empty():
		return
	if _export_dialog == null or not is_instance_valid(_export_dialog):
		_export_dialog = _make_bundle_dialog(false)
		add_child(_export_dialog)
	_export_dialog.current_file = QuizBundle.make_bundle_filename(_working_quiz.title)
	_export_dialog.popup_centered_ratio(0.6)


func _on_export_file_selected(path: String) -> void:
	if _previous_id.is_empty():
		return
	var result := Saves.export_quiz_bundle(_previous_id, path)
	if not result.ok:
		App.toast(result.message, AppToast.Kind.ERROR)
		return
	App.toast(result.message, AppToast.Kind.SUCCESS)


func _make_bundle_dialog(for_import: bool) -> FileDialog:
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE if for_import else FileDialog.FILE_MODE_SAVE_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.transient = true
	dialog.exclusive = true
	dialog.filters = PackedStringArray([BUNDLE_FILTER])
	if for_import:
		dialog.title = "Импорт набора .justquiz"
		dialog.file_selected.connect(_on_import_file_selected)
	else:
		dialog.title = "Экспорт набора .justquiz"
		dialog.file_selected.connect(_on_export_file_selected)
	return dialog


# ---------------------------------------------------------------------------
# Inline image editing
# ---------------------------------------------------------------------------

func _on_attach_image_requested(editor: QuestionEditor, field: int, size_code: String) -> void:
	if _ensure_media_quiz_id().is_empty():
		return
	_attach_editor = editor
	_attach_field = field
	_attach_size = size_code
	if _image_dialog == null or not is_instance_valid(_image_dialog):
		_image_dialog = FileDialog.new()
		_image_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_image_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_image_dialog.use_native_dialog = true
		_image_dialog.transient = true
		_image_dialog.exclusive = true
		_image_dialog.title = "Выберите изображение"
		_image_dialog.filters = PackedStringArray([IMAGE_FILTER])
		_image_dialog.file_selected.connect(_on_image_file_selected)
		add_child(_image_dialog)
	_image_dialog.popup_centered_ratio(0.6)


func _ensure_media_quiz_id() -> String:
	if not _previous_id.is_empty():
		return _previous_id
	if _working_quiz == null:
		return ""
	# A never-saved quiz has no media folder yet. Persist it as a draft first
	# so imported images live under the id the quiz keeps after renames.
	if not _save_working_quiz():
		return ""
	return _previous_id


func _on_image_file_selected(path: String) -> void:
	var media_id := _ensure_media_quiz_id()
	if media_id.is_empty():
		return
	if _attach_editor == null or not is_instance_valid(_attach_editor):
		return
	var result := Saves.import_media(media_id, path)
	if not result.ok:
		App.toast(result.message, AppToast.Kind.ERROR)
		return
	var filename := str(result.data)
	_attach_editor.attach_image(filename, _attach_size, _attach_field)
	_attach_editor = null
	_mark_dirty()
	_update_editor_state()
	App.toast("Изображение добавлено", AppToast.Kind.SUCCESS)


func _on_image_preview_clicked(texture: Texture2D, filename: String) -> void:
	_lightbox.open(texture, filename)


# ---------------------------------------------------------------------------
# Navigation & chrome
# ---------------------------------------------------------------------------

func _on_back_pressed() -> void:
	_confirm_unsaved_action(App.goto_menu)


func _apply_chrome_colors() -> void:
	var palette := App.current_palette
	_search_icon.modulate = palette.muted


func _on_theme_changed(_palette: DesignPalette) -> void:
	_apply_chrome_colors()
