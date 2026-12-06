extends Control

## Question round screen (Quiet Stage): rich TEXT/CHOICE prompt with inline
## media, ChoiceCard options, host/presenter split, and keyboard-first judging.
##
## Host mode (default) exposes the reveal control, verdict buttons, and
## interactive options. Presenter mode hides host-only chrome (back button,
## reveal, verdict) and only shows the answer once the host triggers it via
## reveal_answer() or the shared GameState signals, so nothing leaks early.

const LIGHTBOX_SCENE: PackedScene = preload("res://src/ui/components/image_lightbox.tscn")

const LONG_OPTION_CHARS := 60
const QUESTION_FONT_SIZE := 28
const QUESTION_FONT_SIZE_LARGE := 36
const ANSWER_FONT_SIZE := 22
const ANSWER_FONT_SIZE_LARGE := 24
const OPTION_FONT_SIZE := 18
const OPTION_FONT_SIZE_LARGE := 20
const LARGE_TYPE_MIN_WIDTH := 1600.0
const STAGE_MAX_WIDTH := 920.0

@onready var _back_button: Button = %BackButton
@onready var _theme_label: Label = %ThemeLabel
@onready var _value_label: Label = %ValueLabel
@onready var _team_chip: PanelContainer = %TeamChip
@onready var _team_dot: Label = %TeamDot
@onready var _team_label: Label = %TeamLabel
@onready var _stage_margin: MarginContainer = %StageMargin
@onready var _question_view: RichContentView = %QuestionLabel

@onready var _text_section: VBoxContainer = %TextSection
@onready var _reveal_button: Button = %RevealButton
@onready var _answer_panel: PanelContainer = %AnswerPanel
@onready var _answer_view: RichContentView = %AnswerLabel
@onready var _judge_row: HBoxContainer = %JudgeRow
@onready var _correct_button: Button = %CorrectButton
@onready var _wrong_button: Button = %WrongButton

@onready var _choice_section: VBoxContainer = %ChoiceSection
@onready var _answers_grid: GridContainer = %AnswersGrid
@onready var _feedback_label: Label = %FeedbackLabel
@onready var _continue_button: Button = %ContinueButton

var _question: QuestionData = null
var _quiz_id: String = ""
var _value: int = 0
var _revealed: bool = false
var _resolved: bool = false
var _navigated: bool = false
var _host_mode: bool = true
var _picked_index: int = -1
var _question_font_size: int = QUESTION_FONT_SIZE
var _answer_font_size: int = ANSWER_FONT_SIZE
var _option_font_size: int = OPTION_FONT_SIZE
var _choice_cards: Array[ChoiceCard] = []
var _lightbox: ImageLightbox = null


func _ready() -> void:
	_back_button.pressed.connect(_on_back_pressed)
	_reveal_button.pressed.connect(reveal_answer)
	_correct_button.pressed.connect(_on_text_judged.bind(true))
	_wrong_button.pressed.connect(_on_text_judged.bind(false))
	_continue_button.pressed.connect(_proceed)
	var app_node: Node = get_node_or_null("/root/App")
	if app_node != null and app_node.has_signal("presenter_toggle_requested"):
		app_node.connect("presenter_toggle_requested", _apply_host_mode)
	_question_view.image_clicked.connect(_on_inline_image_clicked)
	_answer_view.image_clicked.connect(_on_inline_image_clicked)

	_lightbox = LIGHTBOX_SCENE.instantiate() as ImageLightbox
	_lightbox.add_to_group("lightbox")
	add_child(_lightbox)
	_lightbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	App.register_lightbox(_lightbox)

	get_viewport().size_changed.connect(_on_viewport_size_changed)

	if not GameState.has_active_session():
		App.goto_menu.call_deferred()
		return

	var session := GameState.session
	_question = session.current_question()
	if _question == null or session.is_answered(session.current_theme_index, session.current_question_index):
		App.goto_board.call_deferred()
		return

	_value = session.current_value()
	_quiz_id = session.quiz.id if session.quiz != null else ""
	GameState.answer_revealed.connect(_on_external_reveal)
	GameState.choice_picked.connect(_on_external_choice)
	_revealed = GameState.answer_is_revealed
	_picked_index = GameState.picked_option_index

	_populate_header(session)
	_update_font_sizes()
	_update_margins()
	_populate_contents()
	_apply_host_mode()

	if _question.is_choice():
		if not _choice_cards.is_empty():
			_choice_cards[0].grab_card_focus()
	elif _host_mode and not _revealed:
		_reveal_button.grab_focus()
	elif _host_mode and _revealed and not _resolved:
		_correct_button.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if _question == null or _navigated:
		return
	if _lightbox != null and _lightbox.visible:
		return
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	if key_event.alt_pressed or key_event.ctrl_pressed or key_event.meta_pressed:
		return

	if key_event.keycode == KEY_ESCAPE:
		_on_back_pressed()
		get_viewport().set_input_as_handled()
		return
	if _resolved and not (_question.is_choice() and _host_mode):
		return
	if not _host_mode:
		return

	if _question.is_choice():
		if _resolved:
			if key_event.keycode == KEY_ENTER or key_event.keycode == KEY_KP_ENTER:
				_proceed()
				get_viewport().set_input_as_handled()
			return
		var picked := _choice_index_from_key(key_event.keycode)
		if picked >= 0 and picked < _choice_cards.size():
			_on_choice_picked(picked)
			get_viewport().set_input_as_handled()
			return
	else:
		if not _revealed:
			if key_event.keycode == KEY_SPACE:
				reveal_answer()
				get_viewport().set_input_as_handled()
			return
		if key_event.keycode == KEY_1 or key_event.keycode == KEY_KP_1:
			_on_text_judged(true)
			get_viewport().set_input_as_handled()
			return
		if key_event.keycode == KEY_2 or key_event.keycode == KEY_KP_2:
			_on_text_judged(false)
			get_viewport().set_input_as_handled()
			return


## Switches between host controls (enabled) and the read-only presenter view.
## Presenter mode hides the back button, reveal control, and verdict buttons,
## and only shows the answer after the host triggers reveal_answer().
func set_host_mode(enabled: bool) -> void:
	if _host_mode == enabled:
		return
	_host_mode = enabled
	if _question != null and _question.is_choice() and not _choice_cards.is_empty():
		_refresh_choice_cards()
	_apply_host_mode()


func is_host_mode() -> bool:
	return _host_mode


## Public reveal action: shows the answer to players. In TEXT mode it opens
## the answer panel; in CHOICE mode it highlights the correct card. Safe to
## call from the host screen, the presenter service, or tests.
func reveal_answer() -> void:
	if _revealed or _resolved or _question == null:
		return
	_revealed = true
	GameState.reveal_answer()
	if _question.is_choice():
		_apply_choice_states()
		_refresh_choice_footer()
	else:
		_apply_host_mode()
		if _host_mode:
			_correct_button.grab_focus()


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
	var theme_name := theme.name if theme != null else ""
	_theme_label.text = theme_name
	_theme_label.tooltip_text = theme_name
	_value_label.text = "+%d" % _value

	var team := session.current_team()
	if team != null:
		_team_dot.add_theme_color_override("font_color", team.color)
		_team_label.text = "Отвечает: %s" % team.name
		_team_label.tooltip_text = team.name
		_team_label.add_theme_color_override("font_color", team.color)
		_team_chip.visible = true
	else:
		_team_chip.visible = false


func _populate_contents() -> void:
	if _question == null:
		return
	var loader := Callable(Saves, "load_media_texture")
	_question_view.texture_loader = loader
	_question_view.set_content(
		_quiz_id,
		_question.text,
		RichContentView.SlotKind.QUESTION,
		_question_font_size,
		HORIZONTAL_ALIGNMENT_CENTER,
		true
	)
	if _question.is_choice():
		_text_section.visible = false
		_choice_section.visible = true
		_build_choice_cards(loader)
		_apply_choice_states()
		_refresh_choice_footer()
	else:
		for child in _answers_grid.get_children():
			_answers_grid.remove_child(child)
			child.queue_free()
		_choice_cards.clear()
		_choice_section.visible = false
		_text_section.visible = true
		_answer_view.texture_loader = loader
		_answer_view.set_content(
			_quiz_id,
			_question.answer,
			RichContentView.SlotKind.ANSWER,
			_answer_font_size,
			HORIZONTAL_ALIGNMENT_CENTER,
			true
		)


func _build_choice_cards(loader: Callable) -> void:
	for child in _answers_grid.get_children():
		_answers_grid.remove_child(child)
		child.queue_free()
	_choice_cards.clear()
	_feedback_label.visible = false

	_answers_grid.columns = 1 if _uses_single_column() else 2

	for index in _question.options.size():
		var card := ChoiceCard.new()
		card.set_texture_loader(loader)
		card.set_option(index, _quiz_id, _question.options[index], _option_font_size, not _host_mode)
		var hit := card.get_hit_button()
		if index < 4:
			hit.tooltip_text = "Вариант %d (клавиша %d)" % [index + 1, index + 1]
		else:
			hit.tooltip_text = "Вариант %d" % (index + 1)
		card.chosen.connect(_on_choice_picked)
		_answers_grid.add_child(card)
		_choice_cards.append(card)


func _refresh_choice_cards() -> void:
	if _question == null:
		return
	var loader := Callable(Saves, "load_media_texture")
	for index in _choice_cards.size():
		var card := _choice_cards[index]
		card.set_texture_loader(loader)
		card.set_option(index, _quiz_id, _question.options[index], _option_font_size, not _host_mode)
	_apply_choice_states()


func _uses_single_column() -> bool:
	if _question == null:
		return false
	for option in _question.options:
		if RichText.has_images(option):
			return true
		if RichText.plain_text(option).length() > LONG_OPTION_CHARS:
			return true
	return false


func _apply_choice_states() -> void:
	if _question == null:
		return
	var decided := _resolved or _revealed
	for index in _choice_cards.size():
		var card := _choice_cards[index]
		if decided and index == _question.correct_index and _question.correct_index >= 0 and _question.correct_index < _choice_cards.size():
			card.set_result_state(ChoiceCard.ResultState.CORRECT)
		elif _resolved and index == _picked_index:
			card.set_result_state(ChoiceCard.ResultState.WRONG)
		elif decided:
			card.set_result_state(ChoiceCard.ResultState.DISABLED)
		else:
			card.set_result_state(ChoiceCard.ResultState.NORMAL)
	for card in _choice_cards:
		card.set_interactive(_host_mode and not _resolved)


func _refresh_choice_footer() -> void:
	_continue_button.visible = _host_mode and _resolved
	_continue_button.disabled = not _resolved


func _apply_host_mode() -> void:
	_back_button.visible = _host_mode
	if _question == null:
		return
	var dual := _is_dual_mode()
	if _question.is_choice():
		if dual:
			## Operator mode: the audience window shows the cards, the host only
			## registers the outcome, so the same question is not duplicated here.
			_choice_section.visible = false
			_revealed = true
			_answer_panel.visible = true
			_answer_view.set_content(
				_quiz_id,
				"Правильный ответ: %s" % _question.options[_question.correct_index],
				RichContentView.SlotKind.ANSWER,
				22
			)
			_reveal_button.visible = false
			_judge_row.visible = _host_mode and not _resolved
			_correct_button.disabled = _resolved
			_wrong_button.disabled = _resolved
			_feedback_label.visible = false
			return
		_choice_section.visible = true
		for card in _choice_cards:
			card.set_interactive(_host_mode and not _resolved)
		_refresh_choice_footer()
	else:
		_reveal_button.visible = _host_mode and not dual and not _revealed and not _resolved
		_answer_panel.visible = _revealed or dual
		if dual:
			_revealed = true
		_judge_row.visible = _host_mode and _revealed and not _resolved
		_correct_button.disabled = _resolved
		_wrong_button.disabled = _resolved


## True while the audience window is open: the operator should show controls
## and the correct answer, not a second copy of the player presentation.
func _is_dual_mode() -> bool:
	var app: Node = get_node_or_null("/root/App")
	if app == null:
		return false
	var service: Node = app.get("presenter_service") as Node
	if service == null or not is_instance_valid(service):
		return false
	return service.has_method("is_open") and bool(service.call("is_open"))


func _on_text_judged(correct: bool) -> void:
	if _resolved or not _revealed or _question == null or not _host_mode:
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
	if _resolved or _question == null or not _host_mode:
		return
	if index < 0 or index >= _choice_cards.size():
		return
	_resolved = true
	_revealed = true
	_picked_index = index

	var awarded := GameState.pick_choice(index)
	var is_correct := index == _question.correct_index
	_apply_choice_states()
	_show_choice_feedback(awarded, is_correct)
	_show_award_toast(awarded)

	_refresh_choice_footer()
	if _host_mode:
		_continue_button.grab_focus()


func _show_choice_feedback(awarded: int, is_correct: bool) -> void:
	if is_correct:
		_feedback_label.theme_type_variation = &"SuccessLabel"
		_feedback_label.text = "Верно! +%d" % awarded
	else:
		_feedback_label.theme_type_variation = &"DangerLabel"
		_feedback_label.text = "Неверно"
	_feedback_label.visible = true


func _on_external_reveal() -> void:
	if _question == null or _revealed or _resolved:
		return
	_revealed = true
	if _question.is_choice():
		_apply_choice_states()
		_refresh_choice_footer()
	else:
		_apply_host_mode()


func _on_external_choice(option_index: int, is_correct: bool) -> void:
	if _question == null or not _question.is_choice() or _resolved:
		return
	_resolved = true
	_revealed = true
	_picked_index = option_index
	_apply_choice_states()
	_show_choice_feedback(GameState.last_awarded, is_correct)
	_refresh_choice_footer()


func _on_inline_image_clicked(texture: Texture2D, filename: String) -> void:
	if _lightbox != null and texture != null:
		_lightbox.open(texture, filename)


func _on_viewport_size_changed() -> void:
	if not is_node_ready() or _question == null:
		return
	_update_margins()
	if _update_font_sizes():
		_populate_contents()
		_apply_host_mode()


func _update_margins() -> void:
	var vp_size := Vector2(1280.0, 720.0)
	if is_inside_tree() and get_viewport() != null:
		vp_size = get_viewport().get_visible_rect().size
	var side := 36
	var top := 22
	var bottom := 24
	if vp_size.x < 1000.0:
		side = 24
		top = 16
		bottom = 16
	elif vp_size.x >= 1400.0:
		side = 48
	if vp_size.x > STAGE_MAX_WIDTH + float(side * 2):
		side = int(round((vp_size.x - STAGE_MAX_WIDTH) / 2.0))
	_stage_margin.add_theme_constant_override("margin_left", side)
	_stage_margin.add_theme_constant_override("margin_top", top)
	_stage_margin.add_theme_constant_override("margin_right", side)
	_stage_margin.add_theme_constant_override("margin_bottom", bottom)


## Recomputes Quiet Stage type sizes for the current viewport width.
## Returns true when a size changed and content must be rebuilt.
func _update_font_sizes() -> bool:
	var vp_size := Vector2(1280.0, 720.0)
	if is_inside_tree() and get_viewport() != null:
		vp_size = get_viewport().get_visible_rect().size
	var large := vp_size.x >= LARGE_TYPE_MIN_WIDTH
	var next_question := QUESTION_FONT_SIZE_LARGE if large else QUESTION_FONT_SIZE
	var next_answer := ANSWER_FONT_SIZE_LARGE if large else ANSWER_FONT_SIZE
	var next_option := OPTION_FONT_SIZE_LARGE if large else OPTION_FONT_SIZE
	if next_question == _question_font_size and next_answer == _answer_font_size and next_option == _option_font_size:
		return false
	_question_font_size = next_question
	_answer_font_size = next_answer
	_option_font_size = next_option
	return true


func _show_award_toast(awarded: int) -> void:
	if not _host_mode:
		return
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
