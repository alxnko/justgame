extends Control

## Main menu: choose a quiz, team count, then start or open the editor.

@onready var _quiz_select: OptionButton = %QuizSelect
@onready var _quiz_info: Label = %QuizInfo
@onready var _team_minus: Button = %TeamMinus
@onready var _team_plus: Button = %TeamPlus
@onready var _team_count: Label = %TeamCount
@onready var _play_button: Button = %PlayButton
@onready var _editor_button: Button = %EditorButton
@onready var _import_button: Button = %ImportButton
@onready var _settings_button: Button = %SettingsButton
@onready var _fullscreen_button: Button = %FullscreenButton
@onready var _quit_button: Button = %QuitButton
@onready var _version_label: Label = %Version
@onready var _library_label: Label = %LibraryState
@onready var _resume_panel: PanelContainer = %ResumePanel
@onready var _resume_title: Label = %ResumeTitle
@onready var _continue_button: Button = %ContinueButton
@onready var _discard_button: Button = %DiscardButton
@onready var _import_dialog: FileDialog = %ImportDialog

var _quizzes: Array[QuizSet] = []
var _team_count_value: int = 2


## Russian plural form for a count (1 набор, 2 набора, 5 наборов).
func _plural_ru(count: int, one: String, few: String, many: String) -> String:
	var mod100 := count % 100
	if mod100 >= 11 and mod100 <= 14:
		return many
	match count % 10:
		1:
			return one
		2, 3, 4:
			return few
		_:
			return many


func _library_summary(playable: int, drafts: int) -> String:
	var sets: String = _plural_ru(playable, "набор", "набора", "наборов")
	var drafts_word: String = _plural_ru(drafts, "черновик", "черновика", "черновиков")
	return "В библиотеке: %d %s, %d %s." % [playable, sets, drafts, drafts_word]


func _ready() -> void:
	_version_label.text = "justgame v%s" % App.VERSION
	_team_count_value = clampi(App.settings.team_count, 2, 5)
	_team_minus.pressed.connect(_on_team_minus)
	_team_plus.pressed.connect(_on_team_plus)
	_quiz_select.item_selected.connect(_on_quiz_selected)
	_play_button.pressed.connect(_on_play_pressed)
	_editor_button.pressed.connect(_on_editor_pressed)
	_import_button.pressed.connect(_on_import_pressed)
	_settings_button.pressed.connect(App.open_settings)
	_fullscreen_button.pressed.connect(_on_fullscreen_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	_continue_button.pressed.connect(_on_continue_pressed)
	_discard_button.pressed.connect(_on_discard_pressed)
	_import_dialog.file_selected.connect(_on_import_file_selected)

	_reload_quizzes()
	_update_team_count_label()
	_update_resume_panel()
	_play_button.grab_focus()
	_animate_in()


func _reload_quizzes() -> void:
	_quizzes.clear()
	_quiz_select.clear()

	var demo := QuizSet.create_default()
	_quizzes.append(demo)
	_quiz_select.add_item(demo.title)
	_quiz_select.set_item_metadata(0, "")

	for quiz in Saves.list_playable_quizzes():
		_quizzes.append(quiz)
		var index := _quiz_select.item_count
		_quiz_select.add_item(quiz.title)
		_quiz_select.set_item_metadata(index, quiz.id)

	var selected := 0
	for index in _quizzes.size():
		if _quizzes[index].id == App.settings.last_quiz_id:
			selected = index
			break
	_quiz_select.select(selected)
	_on_quiz_selected(selected)

	_update_library_state()


func _update_library_state() -> void:
	var playable := Saves.list_playable_quizzes().size()
	var drafts := Saves.list_quizzes().size() - playable
	_library_label.text = _library_summary(playable, drafts)


func _on_quiz_selected(index: int) -> void:
	if index < 0 or index >= _quizzes.size():
		return
	var quiz := _quizzes[index]
	var suffix := " · встроенный" if quiz.id.is_empty() else ""
	_quiz_info.text = "%s%s" % [quiz.summary_text(), suffix]
	App.settings.last_quiz_id = quiz.id
	Saves.schedule_settings_save()


func _on_team_minus() -> void:
	if _team_count_value > 2:
		_team_count_value -= 1
		_update_team_count_label()


func _on_team_plus() -> void:
	if _team_count_value < 5:
		_team_count_value += 1
		_update_team_count_label()


func _update_team_count_label() -> void:
	App.settings.team_count = _team_count_value
	_team_count.text = "%d %s" % [_team_count_value, _team_word(_team_count_value)]
	Saves.schedule_settings_save()


func _team_word(count: int) -> String:
	return "команды" if count >= 2 and count <= 4 else "команд"


func _on_play_pressed() -> void:
	var index := _quiz_select.selected
	if index < 0 or index >= _quizzes.size():
		App.toast("Выберите набор вопросов", AppToast.Kind.ERROR)
		return

	App.settings.team_count = _team_count_value
	App.settings.last_quiz_id = _quizzes[index].id
	Saves.save_settings()

	if not GameState.prepare_game(_quizzes[index], _team_count_value):
		App.toast("Набор не готов к игре. Проверьте его в редакторе.", AppToast.Kind.ERROR)
		return
	App.goto_setup()


func _on_editor_pressed() -> void:
	App.goto_editor()


func _on_import_pressed() -> void:
	_import_dialog.popup_centered()


func _on_import_file_selected(path: String) -> void:
	var result: OperationResult = QuizBundle.import_quiz_bundle(Saves, path)
	if not result.ok:
		App.toast("Не удалось импортировать набор: %s" % result.message, AppToast.Kind.ERROR)
		return
	App.toast("Набор импортирован", AppToast.Kind.SUCCESS)
	_reload_quizzes()


func _on_fullscreen_pressed() -> void:
	App.set_fullscreen(not App.settings.fullscreen)


func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_continue_pressed() -> void:
	if not GameState.try_restore_saved_session():
		App.toast("Нет незавершённой игры", AppToast.Kind.ERROR)
		_update_resume_panel()
		return
	App.goto_board()


func _on_discard_pressed() -> void:
	GameState.discard_saved_session()
	_update_resume_panel()
	App.toast("Незавершённая игра сброшена", AppToast.Kind.INFO)


func _update_resume_panel() -> void:
	var resumable := GameState.has_resumable_session()
	_resume_panel.visible = resumable
	if not resumable:
		return
	var saved_title := ""
	var session = GameState.session
	if session != null and session.quiz != null:
		saved_title = session.quiz.title
	else:
		var restored: Variant = Saves.load_session()
		if restored != null and restored.quiz != null:
			saved_title = restored.quiz.title
	_resume_title.text = saved_title if not saved_title.is_empty() else "Незавершённая игра"


func _animate_in() -> void:
	var page: Control = get_node_or_null("Margin/Page") as Control
	if page == null:
		return
	page.modulate.a = 0.0
	page.position.y += 8.0
	var tween := create_tween()
	tween.set_parallel(true)
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(page, "modulate:a", 1.0, 0.22)
	tween.tween_property(page, "position:y", page.position.y - 8.0, 0.28)