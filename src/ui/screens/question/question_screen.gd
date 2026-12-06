extends Control

## Displays the active question in TEXT or CHOICE mode and resolves scoring once.

@onready var _back_button: Button = %BackButton
@onready var _theme_label: Label = %ThemeLabel
@onready var _value_label: Label = %ValueLabel
@onready var _team_chip: PanelContainer = %TeamChip
@onready var _team_dot: Label = %TeamDot
@onready var _team_label: Label = %TeamLabel
@onready var _question_label: Label = %QuestionLabel

@onready var _text_section: VBoxContainer = %TextSection
@onready var _reveal_button: Button = %RevealButton
@onready var _answer_panel: PanelContainer = %AnswerPanel
@onready var _answer_label: Label = %AnswerLabel
@onready var _judge_row: HBoxContainer = %JudgeRow
@onready var _correct_button: Button = %CorrectButton
@onready var _wrong_button: Button = %WrongButton

@onready var _choice_section: VBoxContainer = %ChoiceSection
@onready var _answers_grid: GridContainer = %AnswersGrid
@onready var _feedback_label: Label = %FeedbackLabel
@onready var _continue_button: Button = %ContinueButton

var _question: QuestionData = null
var _value: int = 0
var _resolved: bool = false
var _navigated: bool = false
var _answer_buttons: Array[Button] = []


func _ready() -> void:
	_back_button.pressed.connect(_on_back_pressed)
	_reveal_button.pressed.connect(_on_reveal_pressed)
	_correct_button.pressed.connect(_on_text_judged.bind(true))
	_wrong_button.pressed.connect(_on_text_judged.bind(false))
	_continue_button.pressed.connect(_proceed)

	if not GameState.has_active_session():
		App.goto_menu.call_deferred()
		return

	var session := GameState.session
	_question = session.current_question()
	if _question == null or session.is_answered(session.current_theme_index, session.current_question_index):
		App.goto_board.call_deferred()
		return

	_value = session.current_value()
	_populate_header(session)
	_question_label.text = _question.text

	if _question.is_choice():
		_setup_choice_mode()
	else:
		_setup_text_mode()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	if key_event.alt_pressed or key_event.ctrl_pressed or key_event.meta_pressed:
		return

	if _question != null and _question.is_choice():
		if not _resolved:
			var picked := _choice_index_from_key(key_event.keycode)
			if picked >= 0 and picked < _answer_buttons.size():
				_on_choice_picked(picked)
				get_viewport().set_input_as_handled()
				return
		elif key_event.keycode == KEY_ENTER or key_event.keycode == KEY_KP_ENTER:
			_proceed()
			get_viewport().set_input_as_handled()
			return


func _choice_index_from_key(keycode: Key) -> int:
	match keycode:
		KEY_1, KEY_KP_1:
			return 0
		KEY_2, KEY_KP_2:
			return 1
		KEY_3, KEY_KP_3:
			return 2
		KEY_4, KEY_KP_4:
			return 3
		_:
			return -1


func _populate_header(session: GameSession) -> void:
	var theme := session.current_theme()
	_theme_label.text = theme.name if theme != null else ""
	_value_label.text = "+%d" % _value

	var team := session.current_team()
	if team != null:
		_team_dot.add_theme_color_override("font_color", team.color)
		_team_label.text = "Отвечает: %s" % team.name
		_team_label.add_theme_color_override("font_color", team.color)

		var chip_box := StyleBoxFlat.new()
		chip_box.bg_color = Color("#1b2236")
		chip_box.border_color = Color(team.color, 0.75)
		chip_box.set_border_width_all(1)
		chip_box.set_corner_radius_all(10)
		chip_box.content_margin_left = 12.0
		chip_box.content_margin_top = 6.0
		chip_box.content_margin_right = 14.0
		chip_box.content_margin_bottom = 6.0
		chip_box.anti_aliasing = true
		_team_chip.add_theme_stylebox_override("panel", chip_box)
		_team_chip.visible = true
	else:
		_team_chip.visible = false


func _setup_text_mode() -> void:
	_text_section.visible = true
	_choice_section.visible = false
	_reveal_button.visible = true
	_answer_panel.visible = false
	_judge_row.visible = false
	_answer_label.text = _question.answer
	_correct_button.text = "Верно +%d" % _value
	_reveal_button.grab_focus()


func _setup_choice_mode() -> void:
	_text_section.visible = false
	_choice_section.visible = true
	_feedback_label.visible = false
	_continue_button.visible = false

	for child in _answers_grid.get_children():
		child.queue_free()
	_answer_buttons.clear()

	for index in _question.options.size():
		var button := Button.new()
		button.theme_type_variation = &"AnswerButton"
		button.text = "%d. %s" % [index + 1, _question.options[index]]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.custom_minimum_size = Vector2(0, 62)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_choice_picked.bind(index))
		_answers_grid.add_child(button)
		_answer_buttons.append(button)

	if not _answer_buttons.is_empty():
		_answer_buttons[0].grab_focus()


func _on_reveal_pressed() -> void:
	if _resolved:
		return
	_reveal_button.visible = false
	_answer_panel.visible = true
	_judge_row.visible = true
	_correct_button.grab_focus()


func _on_text_judged(correct: bool) -> void:
	if _resolved:
		return
	_resolved = true
	_correct_button.disabled = true
	_wrong_button.disabled = true
	_reveal_button.disabled = true
	_back_button.disabled = true

	var awarded := GameState.resolve_answer(correct)
	_show_award_toast(awarded)
	_proceed()


func _on_choice_picked(index: int) -> void:
	if _resolved or _question == null:
		return
	_resolved = true

	var correct := index == _question.correct_index
	var awarded := GameState.resolve_answer(correct)

	for button_index in _answer_buttons.size():
		var button := _answer_buttons[button_index]
		button.disabled = true
		button.focus_mode = Control.FOCUS_NONE
		if button_index == _question.correct_index:
			button.theme_type_variation = &"AnswerCorrectButton"
		elif button_index == index and not correct:
			button.theme_type_variation = &"AnswerWrongButton"

	if correct:
		_feedback_label.theme_type_variation = &"SuccessLabel"
		_feedback_label.text = "Верно! +%d" % awarded
	else:
		_feedback_label.theme_type_variation = &"DangerLabel"
		_feedback_label.text = "Неверно"
	_feedback_label.visible = true

	_show_award_toast(awarded)

	_continue_button.visible = true
	_continue_button.grab_focus()


func _show_award_toast(awarded: int) -> void:
	if awarded > 0:
		App.toast("+%d" % awarded, AppToast.Kind.SUCCESS)
	else:
		App.toast("0", AppToast.Kind.ERROR)


func _proceed() -> void:
	if _navigated:
		return
	_navigated = true
	if GameState.is_finished():
		App.goto_results()
	else:
		App.goto_board()


func _on_back_pressed() -> void:
	if _resolved:
		_proceed()
		return
	App.goto_board()
