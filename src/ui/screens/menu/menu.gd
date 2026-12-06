extends Control

## Main menu: choose a quiz, team count, then start or open the editor.

@onready var _content: VBoxContainer = %Content
@onready var _quiz_select: OptionButton = %QuizSelect
@onready var _quiz_info: Label = %QuizInfo
@onready var _team_slider: HSlider = %TeamSlider
@onready var _team_label: Label = %TeamCount
@onready var _play_button: Button = %PlayButton
@onready var _editor_button: Button = %EditorButton
@onready var _settings_button: Button = %SettingsButton
@onready var _quit_button: Button = %QuitButton
@onready var _version_label: Label = %Version

var _quizzes: Array[QuizSet] = []


func _ready() -> void:
	_version_label.text = "justgame v%s" % App.VERSION
	_team_slider.set_value_no_signal(clampi(App.settings.team_count, 2, 5))
	_team_slider.value_changed.connect(_on_team_changed)
	_team_slider.drag_ended.connect(_on_team_drag_ended)
	_quiz_select.item_selected.connect(_on_quiz_selected)
	_play_button.pressed.connect(_on_play_pressed)
	_editor_button.pressed.connect(_on_editor_pressed)
	_settings_button.pressed.connect(App.open_settings)
	_quit_button.pressed.connect(_on_quit_pressed)

	_reload_quizzes()
	_update_team_label(int(_team_slider.value))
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


func _on_quiz_selected(index: int) -> void:
	if index < 0 or index >= _quizzes.size():
		return
	var quiz := _quizzes[index]
	var suffix := " · встроенный" if quiz.id.is_empty() else ""
	_quiz_info.text = "%s%s" % [quiz.summary_text(), suffix]
	App.settings.last_quiz_id = quiz.id
	Saves.schedule_settings_save()


func _on_team_changed(value: float) -> void:
	_update_team_label(int(value))


func _on_team_drag_ended(_value_changed: bool) -> void:
	App.settings.team_count = int(_team_slider.value)
	Saves.save_settings()


func _update_team_label(count: int) -> void:
	App.settings.team_count = count
	_team_label.text = "%d %s" % [count, _team_word(count)]


func _team_word(count: int) -> String:
	return "команды" if count >= 2 and count <= 4 else "команд"


func _on_play_pressed() -> void:
	var index := _quiz_select.selected
	if index < 0 or index >= _quizzes.size():
		App.toast("Выберите набор вопросов", AppToast.Kind.ERROR)
		return

	App.settings.team_count = int(_team_slider.value)
	App.settings.last_quiz_id = _quizzes[index].id
	Saves.save_settings()

	if not GameState.prepare_game(_quizzes[index], int(_team_slider.value)):
		App.toast("Набор не готов к игре. Проверьте его в редакторе.", AppToast.Kind.ERROR)
		return
	App.goto_setup()


func _on_editor_pressed() -> void:
	App.goto_editor()


func _on_quit_pressed() -> void:
	get_tree().quit()


func _animate_in() -> void:
	_content.modulate.a = 0.0
	_content.position.y += 8.0
	var tween := create_tween()
	tween.set_parallel(true)
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(_content, "modulate:a", 1.0, 0.22)
	tween.tween_property(_content, "position:y", _content.position.y - 8.0, 0.28)
