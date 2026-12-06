class_name PresenterView
extends Control

## Read-only audience projection. It observes GameState and never calls methods
## that open, reveal, resolve, restart or otherwise mutate a game session.
## PresentationService owns the native Window; this scene only renders content.

const TEAM_SCORE_ROW_SCENE: PackedScene = preload("res://src/ui/components/team_score_row.tscn")
const RESULT_ROW_SCENE: PackedScene = preload("res://src/ui/components/result_row.tscn")

const SCREEN_BOARD := 2
const SCREEN_QUESTION := 3
const SCREEN_RESULTS := 4

const MAX_BOARD_HEADER_LINES := 2
const MAX_TEAM_NAME_LINES := 2
const MAX_RESULTS_WIDTH := 960.0

enum StageMode {
	IDLE,
	BOARD,
	QUESTION,
	RESULTS,
}

var _palette: DesignPalette = DesignPalette.dark_palette()
var _host_screen: int = -1
var _stage_mode: StageMode = StageMode.IDLE
var _bg_image: TextureRect = null
var _bg_dim: ColorRect = null
var _session: GameSession = null
var _sync_scheduled: bool = false

var _active_question: QuestionData = null
var _active_theme_index: int = -1
var _active_question_index: int = -1
var _active_theme_name: String = ""
var _active_value: int = 0
var _active_team_index: int = 0
var _answer_revealed: bool = false
var _question_resolved: bool = false
var _picked_option_index: int = -1
var _last_awarded: int = 0
var _last_answer_correct: bool = false

@onready var _backdrop: ColorRect = %Backdrop
@onready var _margin: MarginContainer = %Margin
@onready var _board_page: VBoxContainer = %BoardPage
@onready var _question_page: VBoxContainer = %QuestionPage
@onready var _results_page: VBoxContainer = %ResultsPage
@onready var _idle_page: VBoxContainer = %IdlePage

@onready var _quiz_title: Label = %QuizTitle
@onready var _turn_chip: PanelContainer = %TurnChip
@onready var _turn_dot: Label = %TurnDot
@onready var _turn_label: Label = %TurnLabel
@onready var _progress_label: Label = %ProgressLabel
@onready var _board_scroll: ScrollContainer = %BoardScroll
@onready var _board_grid: GridContainer = %BoardGrid
@onready var _scoreboard: HBoxContainer = %Scoreboard

@onready var _theme_label: Label = %ThemeLabel
@onready var _value_label: Label = %ValueLabel
@onready var _question_team_chip: PanelContainer = %QuestionTeamChip
@onready var _question_team_dot: Label = %QuestionTeamDot
@onready var _question_team_label: Label = %QuestionTeamLabel
@onready var _question_scroll: ScrollContainer = %QuestionScroll
@onready var _question_content: RichContentView = %QuestionContent
@onready var _hidden_answer_panel: PanelContainer = %HiddenAnswerPanel
@onready var _answer_panel: PanelContainer = %AnswerPanel
@onready var _answer_content: RichContentView = %AnswerContent
@onready var _choice_grid: GridContainer = %ChoiceGrid
@onready var _feedback_label: Label = %FeedbackLabel

@onready var _results_scroll: ScrollContainer = %ResultsScroll
@onready var _results_content: VBoxContainer = %ResultsContent
@onready var _results_quiz_title: Label = %ResultsQuizTitle
@onready var _winner_caption: Label = %WinnerCaption
@onready var _winner_title: Label = %WinnerTitle
@onready var _winner_score: Label = %WinnerScore
@onready var _winner_subtitle: Label = %WinnerSubtitle
@onready var _result_rows: VBoxContainer = %ResultRows


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_connect_state_signals()
	sync_from_state()
	if not resized.is_connected(_on_root_resized):
		resized.connect(_on_root_resized)
	_apply_outer_layout()
	_build_background_layers()
	sync_from_state()


## Called by PresentationService when App changes screens. A resolved choice
## remains visible until the host actually leaves its question screen.
func set_host_screen(screen: int) -> void:
	_host_screen = screen
	if screen == SCREEN_BOARD or screen == SCREEN_RESULTS:
		_clear_active_question()
	if is_node_ready():
		sync_from_state()


func apply_palette(palette: DesignPalette) -> void:
	_palette = palette if palette != null else DesignPalette.dark_palette()
	if is_node_ready():
		_backdrop.color = _palette.bg
		sync_from_state()


func sync_from_state() -> void:
	_sync_scheduled = false
	if not is_node_ready():
		return

	var state: Node = get_node_or_null("/root/GameState")
	var session: GameSession = null
	if state != null:
		var raw_session: Variant = state.get("session")
		if raw_session is GameSession:
			session = raw_session as GameSession

	if session == null:
		_session = null
		_clear_active_question()
		_set_stage_mode(StageMode.IDLE)
		return

	_session = session
	var current: QuestionData = session.current_question()
	if current != null:
		var coordinates_changed: bool = (
			_active_question == null
			or _active_theme_index != session.current_theme_index
			or _active_question_index != session.current_question_index
		)
		if coordinates_changed:
			_capture_current_question(session, state)

	if state != null and _active_question != null:
		var state_picked: int = _read_state_int(state, &"picked_option_index", -1)
		if state_picked >= 0:
			_picked_option_index = state_picked
		if _read_state_bool(state, &"answer_is_revealed", false):
			_answer_revealed = true

	## Derive the stage from the game state alone, never from the operator's
	## current screen: the audience window can be opened at any moment (menu,
	## board, an already revealed question, results) and must show the truth.
	## A resolved choice must stay visible (with its green/red highlight) until
	## the host actually leaves the question screen, so answered cells are not
	## the trigger here - the operator screen is.
	var host_on_question: bool = _host_screen == SCREEN_QUESTION
	var unanswered_question: bool = (
		current != null
		and not session.is_answered(session.current_theme_index, session.current_question_index)
	)
	## Early finish leaves the session unfinished by design, so the operator
	## screen decides: results are shown whenever the host is on results.
	if session.is_finished() or _host_screen == SCREEN_RESULTS:
		_clear_active_question()
		_render_results(session)
	elif _active_question != null and (host_on_question or unanswered_question):
		_render_question(session)
	else:
		_clear_active_question()
		_render_board(session)


func _connect_state_signals() -> void:
	var state: Node = get_node_or_null("/root/GameState")
	if state == null:
		return
	_connect_state_signal(state, &"session_started", _on_session_started)
	_connect_state_signal(state, &"question_opened", _on_question_opened)
	_connect_state_signal(state, &"answer_revealed", _on_answer_revealed)
	_connect_state_signal(state, &"choice_picked", _on_choice_picked)
	_connect_state_signal(state, &"question_resolved", _on_question_resolved)
	_connect_state_signal(state, &"question_cancelled", _on_question_cancelled)
	_connect_state_signal(state, &"scores_changed", _on_scores_changed)
	_connect_state_signal(state, &"session_restarted", _on_session_restarted)
	_connect_state_signal(state, &"session_cleared", _on_session_cleared)
	_connect_state_signal(state, &"game_ended", _on_game_ended)


func _connect_state_signal(state: Node, signal_name: StringName, callback: Callable) -> void:
	if not state.is_connected(signal_name, callback):
		state.connect(signal_name, callback)


func _on_session_started(_session: GameSession) -> void:
	_host_screen = SCREEN_BOARD
	_clear_active_question()
	sync_from_state()


func _on_question_opened(_theme_index: int, _question_index: int) -> void:
	_host_screen = SCREEN_QUESTION
	_clear_active_question()
	sync_from_state()


func _on_answer_revealed() -> void:
	if _active_question == null:
		return
	_answer_revealed = true
	sync_from_state()


func _on_choice_picked(option_index: int, is_correct: bool) -> void:
	if _active_question == null:
		return
	_picked_option_index = option_index
	_last_answer_correct = is_correct
	_answer_revealed = true
	_question_resolved = true
	sync_from_state()


func _on_question_resolved(correct: bool, awarded: int) -> void:
	if _active_question == null:
		return
	_question_resolved = true
	_last_answer_correct = correct
	_last_awarded = awarded
	# Resolving a choice is itself the host's reveal. TEXT answers still require
	# answer_revealed, which prevents an unresolved text spoiler from appearing.
	if _active_question.is_choice():
		_answer_revealed = true
	sync_from_state()


func _on_question_cancelled() -> void:
	_host_screen = SCREEN_BOARD
	_clear_active_question()
	sync_from_state()


func _on_scores_changed() -> void:
	sync_from_state()


func _on_session_restarted() -> void:
	_host_screen = SCREEN_BOARD
	_clear_active_question()
	sync_from_state()


func _on_session_cleared() -> void:
	_host_screen = -1
	_session = null
	_clear_active_question()
	sync_from_state()


func _on_game_ended() -> void:
	_host_screen = SCREEN_RESULTS
	_clear_active_question()
	sync_from_state()


func _capture_current_question(session: GameSession, state: Node) -> void:
	_active_question = session.current_question()
	_active_theme_index = session.current_theme_index
	_active_question_index = session.current_question_index
	_active_value = session.current_value()
	_active_team_index = session.current_team_index
	var theme: QuizTheme = session.current_theme()
	_active_theme_name = theme.name if theme != null else "Тема %d" % (_active_theme_index + 1)
	_answer_revealed = _read_state_bool(state, &"answer_is_revealed", false) if state != null else false
	_picked_option_index = _read_state_int(state, &"picked_option_index", -1) if state != null else -1
	_last_awarded = _read_state_int(state, &"last_awarded", 0) if state != null else 0
	_last_answer_correct = _read_state_bool(state, &"last_answer_correct", false) if state != null else false
	_question_resolved = false


func _clear_active_question() -> void:
	_active_question = null
	_active_theme_index = -1
	_active_question_index = -1
	_active_theme_name = ""
	_active_value = 0
	_answer_revealed = false
	_question_resolved = false
	_picked_option_index = -1
	_last_awarded = 0
	_last_answer_correct = false


func _set_stage_mode(mode: StageMode) -> void:
	_stage_mode = mode
	_board_page.visible = mode == StageMode.BOARD
	_question_page.visible = mode == StageMode.QUESTION
	_results_page.visible = mode == StageMode.RESULTS
	_idle_page.visible = mode == StageMode.IDLE


func _render_board(session: GameSession) -> void:
	_set_stage_mode(StageMode.BOARD)
	_apply_outer_layout()
	_quiz_title.text = session.quiz.title if session.quiz != null else "Викторина"
	var title_font_size: int = DesignTokens.TYPE_TITLE if _is_compact() else DesignTokens.TYPE_DISPLAY
	if _is_compact() and _quiz_title.text.length() > 60:
		title_font_size = DesignTokens.TYPE_SUBTITLE
	_quiz_title.add_theme_font_size_override("font_size", title_font_size)
	_progress_label.text = "%d / %d" % [session.answered_count(), session.total_questions()]

	var team: TeamData = session.current_team()
	_turn_chip.visible = team != null
	_turn_label.add_theme_font_size_override("font_size", DesignTokens.TYPE_LEAD if _is_compact() else DesignTokens.TYPE_SUBTITLE)
	if team != null:
		_turn_dot.add_theme_color_override("font_color", team.color)
		_turn_label.text = "Ходит: %s" % team.name

	_render_scoreboard(session)
	_render_board_grid(session)


func _render_board_grid(session: GameSession) -> void:
	_clear_children(_board_grid)
	if session.quiz == null or session.quiz.themes.is_empty():
		return

	var theme_count: int = session.quiz.themes.size()
	var row_count: int = session.quiz.max_questions_per_theme()
	var dense: bool = theme_count >= 8 or row_count >= 8
	var gutter: int = DesignTokens.SPACE_4 if dense else (DesignTokens.SPACE_8 if theme_count >= 6 or row_count >= 6 else DesignTokens.SPACE_12)
	var value_font_size: int = _board_value_font_size(theme_count, row_count)
	var header_font_size: int = DesignTokens.TYPE_SMALL if dense else DesignTokens.TYPE_LEAD
	var cell_padding: int = 2 if dense else DesignTokens.SPACE_4
	var header_height: int = 44 if dense else 56

	_board_grid.columns = theme_count
	_board_grid.add_theme_constant_override("h_separation", gutter)
	_board_grid.add_theme_constant_override("v_separation", gutter)
	_board_scroll.scroll_horizontal = 0
	_board_scroll.scroll_vertical = 0

	for theme_index in theme_count:
		var theme: QuizTheme = session.quiz.themes[theme_index]
		var header := PanelContainer.new()
		header.theme_type_variation = &"SoftPanel"
		header.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.size_flags_vertical = Control.SIZE_EXPAND_FILL
		header.custom_minimum_size = Vector2(0.0, float(header_height))
		_compact_panel_style(header, DesignTokens.SPACE_8 if dense else DesignTokens.SPACE_12, DesignTokens.SPACE_4)

		var label := Label.new()
		label.theme_type_variation = &"BoardHeaderLabel"
		label.text = theme.name if not theme.name.strip_edges().is_empty() else "Тема %d" % (theme_index + 1)
		label.tooltip_text = label.text
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.max_lines_visible = MAX_BOARD_HEADER_LINES
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.add_theme_font_size_override("font_size", header_font_size)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.size_flags_vertical = Control.SIZE_EXPAND_FILL
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_child(label)
		_board_grid.add_child(header)

	for question_index in row_count:
		var value: int = (question_index + 1) * GameSession.POINTS_PER_QUESTION_STEP
		for theme_index in theme_count:
			var question: QuestionData = session.question_at(theme_index, question_index)
			var answered: bool = session.is_answered(theme_index, question_index)
			var tile := Button.new()
			tile.theme_type_variation = &"BoardButtonAnswered" if answered else &"BoardButton"
			tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tile.size_flags_vertical = Control.SIZE_EXPAND_FILL
			tile.focus_mode = Control.FOCUS_NONE
			tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tile.add_theme_font_size_override("font_size", value_font_size)
			_compact_button_style(tile, cell_padding)

			if answered:
				tile.text = "✓"
			elif question == null:
				tile.text = ""
				tile.disabled = true
			elif not question.is_valid():
				tile.text = "—"
				tile.disabled = true
			else:
				tile.text = str(value)
			_board_grid.add_child(tile)


func _board_value_font_size(theme_count: int, row_count: int) -> int:
	var largest: int = maxi(theme_count, row_count)
	if largest <= 5:
		return DesignTokens.TYPE_BOARD_VALUE
	if largest <= 6:
		return DesignTokens.TYPE_TITLE
	if largest <= 8:
		return DesignTokens.TYPE_SUBTITLE
	return DesignTokens.TYPE_LEAD if _is_compact() else 20


func _render_scoreboard(session: GameSession) -> void:
	_clear_children(_scoreboard)
	_scoreboard.add_theme_constant_override("separation", DesignTokens.SPACE_8 if _is_compact() else DesignTokens.SPACE_12)
	for index in session.teams.size():
		var row: TeamScoreRow = TEAM_SCORE_ROW_SCENE.instantiate() as TeamScoreRow
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_scoreboard.add_child(row)
		row.set_palette(_palette)
		row.set_host_adjustable(false)
		row.configure(session.teams[index], index == session.current_team_index)

		var name_label: Label = row.get_node_or_null("%Name") as Label
		if name_label != null:
			name_label.theme_type_variation = &"LeadLabel"
			name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			name_label.max_lines_visible = MAX_TEAM_NAME_LINES
			name_label.clip_text = false
			name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			name_label.custom_minimum_size = Vector2.ZERO
		var score_label: Label = row.get_node_or_null("%Score") as Label
		if score_label != null:
			score_label.add_theme_font_size_override(
				"font_size",
				DesignTokens.TYPE_SUBTITLE if session.teams.size() >= 5 else DesignTokens.TYPE_TITLE
			)


func _render_question(session: GameSession) -> void:
	if _active_question == null:
		_render_board(session)
		return
	_set_stage_mode(StageMode.QUESTION)
	_apply_outer_layout()
	_question_scroll.scroll_horizontal = 0
	_question_scroll.scroll_vertical = 0
	_theme_label.text = _active_theme_name
	_value_label.text = "+%d" % _active_value

	var team: TeamData = _team_at(session, _active_team_index)
	_question_team_chip.visible = team != null
	_question_team_label.add_theme_font_size_override("font_size", DesignTokens.TYPE_LEAD if _is_compact() else DesignTokens.TYPE_SUBTITLE)
	if team != null:
		_question_team_dot.add_theme_color_override("font_color", team.color)
		_question_team_label.text = "Отвечает: %s" % team.name

	var quiz_id: String = session.quiz.id if session.quiz != null else ""
	var question_font_size: int = _question_font_size()
	_question_content.set_content(
		quiz_id,
		_active_question.text,
		RichContentView.SlotKind.QUESTION,
		question_font_size,
		HORIZONTAL_ALIGNMENT_CENTER,
		false,
		_palette
	)

	var choice_mode: bool = _active_question.is_choice()
	_hidden_answer_panel.visible = not choice_mode and not _answer_revealed
	_answer_panel.visible = not choice_mode and _answer_revealed
	_answer_content.set_content(
		quiz_id,
		_active_question.answer if _answer_revealed and not choice_mode else "",
		RichContentView.SlotKind.ANSWER,
		DesignTokens.TYPE_SUBTITLE if _is_compact() else DesignTokens.TYPE_TITLE,
		HORIZONTAL_ALIGNMENT_CENTER,
		false,
		_palette
	)

	_choice_grid.visible = choice_mode
	_feedback_label.visible = choice_mode and _question_resolved
	_feedback_label.text = ""
	if choice_mode:
		_render_choices(quiz_id)
		if _question_resolved:
			_feedback_label.theme_type_variation = &"SuccessLabel" if _last_answer_correct else &"DangerLabel"
			_feedback_label.text = "Верно! +%d" % _last_awarded if _last_answer_correct else "Неверно"
	else:
		_clear_children(_choice_grid)
		_feedback_label.text = ""


func _render_choices(quiz_id: String) -> void:
	_clear_children(_choice_grid)
	_choice_grid.columns = 2 if size.x >= 700.0 else 1
	var option_font_size: int = DesignTokens.TYPE_LEAD if _is_compact() else DesignTokens.TYPE_SUBTITLE
	for index in _active_question.options.size():
		var card := ChoiceCard.new()
		card.custom_minimum_size = Vector2(0.0, 68.0)
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_choice_grid.add_child(card)
		card.set_option(index, quiz_id, _active_question.options[index], option_font_size, true, _palette)
		card.set_interactive(false)
		if _answer_revealed or _question_resolved:
			if index == _active_question.correct_index:
				card.set_result_state(ChoiceCard.ResultState.CORRECT, _palette)
			elif index == _picked_option_index:
				card.set_result_state(ChoiceCard.ResultState.WRONG, _palette)
			else:
				card.set_result_state(ChoiceCard.ResultState.DISABLED, _palette)


func _render_results(session: GameSession) -> void:
	_set_stage_mode(StageMode.RESULTS)
	_apply_outer_layout()
	_results_scroll.scroll_horizontal = 0
	_results_scroll.scroll_vertical = 0
	_results_quiz_title.text = session.quiz.title if session.quiz != null else "Викторина"
	_clear_children(_result_rows)

	var ranked: Array[TeamData] = session.ranked_teams()
	if ranked.is_empty():
		_winner_caption.text = "ИТОГ ИГРЫ"
		_winner_title.text = "Нет команд"
		_winner_score.text = ""
		_winner_subtitle.text = ""
		return

	var top_score: int = ranked[0].score
	var tie: bool = session.is_tie()
	_winner_title.add_theme_font_size_override("font_size", DesignTokens.TYPE_DISPLAY if _is_compact() else DesignTokens.TYPE_HERO)
	_winner_score.add_theme_font_size_override("font_size", DesignTokens.TYPE_METRIC if _is_compact() else DesignTokens.TYPE_MEGA)
	_winner_score.text = "%d %s" % [top_score, _points_word(top_score)]

	if tie:
		var leaders := PackedStringArray()
		for team in ranked:
			if team.score == top_score:
				leaders.append(team.name)
		_winner_caption.text = "ИТОГ ИГРЫ"
		_winner_title.text = "Ничья"
		_winner_title.add_theme_color_override("font_color", _palette.accent)
		_winner_subtitle.text = ", ".join(leaders)
	else:
		var winner: TeamData = ranked[0]
		_winner_caption.text = "ПОБЕДИТЕЛЬ"
		_winner_title.text = winner.name
		_winner_title.add_theme_color_override("font_color", winner.color)
		_winner_subtitle.text = ""

	var current_rank: int = 1
	for index in ranked.size():
		if index > 0 and ranked[index].score < ranked[index - 1].score:
			current_rank = index + 1
		var row: ResultRow = RESULT_ROW_SCENE.instantiate() as ResultRow
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_result_rows.add_child(row)
		row.set_palette(_palette)
		row.configure(current_rank, ranked[index], ranked[index].score == top_score)
		var name_label: Label = row.get_node_or_null("%Name") as Label
		if name_label != null:
			name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			name_label.max_lines_visible = MAX_TEAM_NAME_LINES
			name_label.clip_text = false
			name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			name_label.custom_minimum_size = Vector2.ZERO


func _team_at(session: GameSession, index: int) -> TeamData:
	if index < 0 or index >= session.teams.size():
		return null
	return session.teams[index]


func _question_font_size() -> int:
	if _is_compact():
		return DesignTokens.TYPE_TITLE
	if size.y >= 900.0:
		return DesignTokens.TYPE_DISPLAY
	return 32


func _apply_outer_layout() -> void:
	if not is_node_ready():
		return
	var compact: bool = _is_compact()
	var horizontal: int = DesignTokens.SPACE_20 if compact else DesignTokens.SPACE_40
	var vertical: int = DesignTokens.SPACE_12 if compact else DesignTokens.SPACE_24
	_margin.add_theme_constant_override("margin_left", horizontal)
	_margin.add_theme_constant_override("margin_top", vertical)
	_margin.add_theme_constant_override("margin_right", horizontal)
	_margin.add_theme_constant_override("margin_bottom", vertical)
	_board_page.add_theme_constant_override("separation", DesignTokens.SPACE_8 if compact else DesignTokens.SPACE_12)
	_question_page.add_theme_constant_override("separation", DesignTokens.SPACE_12 if compact else DesignTokens.SPACE_16)
	_results_content.add_theme_constant_override("separation", DesignTokens.SPACE_12 if compact else DesignTokens.SPACE_16)

	var available_width: float = maxf(0.0, size.x - float(horizontal * 2))
	_results_content.custom_minimum_size = Vector2(minf(MAX_RESULTS_WIDTH, available_width), 0.0)


func _is_compact() -> bool:
	return size.x < 1100.0 or size.y < 650.0


func _on_root_resized() -> void:
	_apply_outer_layout()
	if not is_node_ready() or _sync_scheduled:
		return
	_sync_scheduled = true
	sync_from_state.call_deferred()


func _compact_button_style(button: Button, vertical_padding: int) -> void:
	for style_name in [&"normal", &"hover", &"pressed", &"disabled"]:
		_set_style_vertical_padding(button, style_name, vertical_padding)


func _compact_panel_style(panel: PanelContainer, horizontal_padding: int, vertical_padding: int) -> void:
	var style: StyleBoxFlat = panel.get_theme_stylebox(&"panel") as StyleBoxFlat
	if style == null:
		return
	var compact: StyleBoxFlat = style.duplicate() as StyleBoxFlat
	compact.content_margin_left = float(horizontal_padding)
	compact.content_margin_right = float(horizontal_padding)
	compact.content_margin_top = float(vertical_padding)
	compact.content_margin_bottom = float(vertical_padding)
	panel.add_theme_stylebox_override(&"panel", compact)


func _set_style_vertical_padding(button: Button, style_name: StringName, vertical_padding: int) -> void:
	var style: StyleBoxFlat = button.get_theme_stylebox(style_name) as StyleBoxFlat
	if style == null:
		return
	var compact: StyleBoxFlat = style.duplicate() as StyleBoxFlat
	compact.content_margin_top = float(vertical_padding)
	compact.content_margin_bottom = float(vertical_padding)
	button.add_theme_stylebox_override(style_name, compact)


func _clear_children(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _read_state_bool(state: Node, property: StringName, fallback: bool) -> bool:
	var raw: Variant = state.get(property)
	return bool(raw) if typeof(raw) == TYPE_BOOL else fallback


func _read_state_int(state: Node, property: StringName, fallback: int) -> int:
	var raw: Variant = state.get(property)
	return int(raw) if typeof(raw) == TYPE_INT or typeof(raw) == TYPE_FLOAT else fallback


func _points_word(score: int) -> String:
	var mod100: int = absi(score) % 100
	var mod10: int = absi(score) % 10
	if mod100 >= 11 and mod100 <= 14:
		return "очков"
	if mod10 == 1:
		return "очко"
	if mod10 >= 2 and mod10 <= 4:
		return "очка"
	return "очков"

## The audience screen mirrors the operator's custom background image so the
## projector does not look different from the host machine.
func _build_background_layers() -> void:
	if _bg_image != null and is_instance_valid(_bg_image):
		return
	_bg_image = TextureRect.new()
	_bg_image.name = "CustomBackground"
	_bg_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_bg_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_bg_image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_bg_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_image.visible = false
	add_child(_bg_image)
	_bg_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_bg_dim = ColorRect.new()
	_bg_dim.name = "CustomBackgroundDim"
	_bg_dim.color = Color(0.0, 0.0, 0.0, 0.0)
	_bg_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_dim.visible = false
	add_child(_bg_dim)
	_bg_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	## Above the flat backdrop, below every page.
	move_child(_bg_image, 1)
	move_child(_bg_dim, 2)


func set_background(texture: Texture2D, dim: float) -> void:
	_build_background_layers()
	if _bg_image == null or not is_instance_valid(_bg_image):
		return
	_bg_image.texture = texture
	_bg_image.visible = texture != null
	if _bg_dim != null and is_instance_valid(_bg_dim):
		_bg_dim.visible = texture != null
		_bg_dim.color = Color(0.0, 0.0, 0.0, clampf(dim, 0.0, 0.85))
