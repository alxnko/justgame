extends Control

## Dynamic quiz board (1-10 themes x 1-10 questions, ragged allowed) with live
## scoreboard, turn indicator and progress.

const TEAM_SCORE_ROW_SCENE: PackedScene = preload("res://src/ui/components/team_score_row.tscn")
const CELL_MIN_WIDTH := 112.0
const CELL_MIN_HEIGHT := 50.0
const HEADER_MIN_HEIGHT := 54.0

@onready var _menu_button: Button = %MenuButton
@onready var _quiz_title: Label = %QuizTitle
@onready var _turn_chip: PanelContainer = %TurnChip
@onready var _turn_dot: Label = %TurnDot
@onready var _turn_label: Label = %TurnLabel
@onready var _progress_label: Label = %ProgressLabel
@onready var _progress_bar: ProgressBar = %ProgressBar
@onready var _scoreboard: HBoxContainer = %Scoreboard
@onready var _board_scroll: ScrollContainer = %BoardScroll
@onready var _board_grid: GridContainer = %BoardGrid


func _ready() -> void:
	_menu_button.pressed.connect(_on_menu_pressed)

	if not GameState.has_active_session():
		App.goto_menu.call_deferred()
		return

	var session := GameState.session
	if session.is_finished():
		App.goto_results.call_deferred()
		return

	render_session(session)


func render_session(session: GameSession) -> void:
	if session == null:
		return
	_populate_header(session)
	_populate_scoreboard(session)
	_populate_grid(session)


func _populate_header(session: GameSession) -> void:
	_quiz_title.text = session.quiz.title if session.quiz != null else ""

	var team := session.current_team()
	if team != null:
		_turn_dot.add_theme_color_override("font_color", team.color)
		_turn_label.text = "Ходит: %s" % team.name
		_turn_label.add_theme_color_override("font_color", Color("#ffffff"))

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
		_turn_chip.add_theme_stylebox_override("panel", chip_box)
		_turn_chip.visible = true
	else:
		_turn_chip.visible = false

	var answered := session.answered_count()
	var total := session.total_questions()
	_progress_label.text = "%d / %d" % [answered, total]
	_progress_bar.max_value = maxf(1.0, float(total))
	_progress_bar.value = float(answered)


func _populate_scoreboard(session: GameSession) -> void:
	for child in _scoreboard.get_children():
		_scoreboard.remove_child(child)
		child.queue_free()

	for index in session.teams.size():
		var row: TeamScoreRow = TEAM_SCORE_ROW_SCENE.instantiate() as TeamScoreRow
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_scoreboard.add_child(row)
		row.setup(session.teams[index])
		row.set_current(index == session.current_team_index)


func _populate_grid(session: GameSession) -> void:
	for child in _board_grid.get_children():
		_board_grid.remove_child(child)
		child.queue_free()

	if session.quiz == null or session.quiz.themes.is_empty():
		return

	var theme_count := session.quiz.themes.size()
	var max_questions := session.quiz.max_questions_per_theme()
	_board_grid.columns = theme_count
	_board_grid.add_theme_constant_override("h_separation", 8 if theme_count > 6 else 10)
	_board_grid.add_theme_constant_override("v_separation", 8 if max_questions > 6 else 10)
	_board_scroll.scroll_horizontal = 0
	_board_scroll.scroll_vertical = 0

	for theme_index in theme_count:
		var theme := session.quiz.themes[theme_index]
		var header_panel := PanelContainer.new()
		header_panel.theme_type_variation = &"SoftPanel"
		header_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header_panel.size_flags_vertical = Control.SIZE_FILL
		header_panel.custom_minimum_size = Vector2(CELL_MIN_WIDTH, HEADER_MIN_HEIGHT)

		var header_label := Label.new()
		header_label.text = theme.name if not theme.name.strip_edges().is_empty() else "Тема %d" % (theme_index + 1)
		if theme_count > 6:
			header_label.add_theme_font_size_override("font_size", 14)
		header_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		header_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		header_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		header_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		header_label.max_lines_visible = 2
		header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
		header_label.tooltip_text = header_label.text
		header_panel.add_child(header_label)
		_board_grid.add_child(header_panel)

	var first_enabled: Button = null
	for question_index in max_questions:
		var value := (question_index + 1) * GameSession.POINTS_PER_QUESTION_STEP
		for theme_index in theme_count:
			var button := Button.new()
			button.theme_type_variation = &"BoardButton"
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.size_flags_vertical = Control.SIZE_EXPAND_FILL
			button.custom_minimum_size = Vector2(CELL_MIN_WIDTH, CELL_MIN_HEIGHT)
			button.set_meta("theme_index", theme_index)
			button.set_meta("question_index", question_index)

			var question := session.question_at(theme_index, question_index)
			if session.is_answered(theme_index, question_index):
				button.text = "✓"
				button.disabled = true
				button.focus_mode = Control.FOCUS_NONE
				button.mouse_filter = Control.MOUSE_FILTER_IGNORE
				button.modulate = Color(1.0, 1.0, 1.0, 0.55)
			elif question == null:
				button.text = ""
				button.disabled = true
				button.focus_mode = Control.FOCUS_NONE
				button.mouse_filter = Control.MOUSE_FILTER_IGNORE
				button.modulate = Color(1.0, 1.0, 1.0, 0.25)
			elif not question.is_valid():
				button.text = "—"
				button.disabled = true
				button.focus_mode = Control.FOCUS_NONE
				button.mouse_filter = Control.MOUSE_FILTER_IGNORE
				button.modulate = Color(1.0, 1.0, 1.0, 0.35)
			else:
				button.text = str(value)
				button.disabled = false
				button.pressed.connect(_on_cell_pressed.bind(button))
				if first_enabled == null:
					first_enabled = button

			_board_grid.add_child(button)

	if first_enabled != null:
		first_enabled.grab_focus()


func _on_cell_pressed(button: Button) -> void:
	var theme_index: int = int(button.get_meta("theme_index", -1))
	var question_index: int = int(button.get_meta("question_index", -1))
	if GameState.open_question(theme_index, question_index):
		App.goto_question()


func _on_menu_pressed() -> void:
	App.goto_menu()
