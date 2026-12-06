extends Control

## Dynamic quiz board (1-10 themes x 1-10 questions, ragged allowed) for the
## host/operator stage: adaptive cell metrics, live scoreboard, turn chip,
## progress, keyboard navigation, one-step undo and a confirmed early finish.
##
## The grid keeps a readable hit target and scrolls instead of shrinking cells.
## Missing cells on ragged themes are inert layout placeholders (never buttons).

const TEAM_SCORE_ROW_SCENE: PackedScene = preload("res://src/ui/components/team_score_row.tscn")
const CONFIRM_DIALOG_SCENE: PackedScene = preload("res://src/ui/components/confirm_dialog.tscn")
const CHECK_ICON: Texture2D = preload("res://assets/icons/check.svg")

const CELL_MIN_WIDTH := 112.0
## 9-10 column boards must still fit a 1280x720 window without a scrollbar.
const CELL_MIN_WIDTH_DENSE := 96.0
const CELL_MIN_HEIGHT := 48.0
const HEADER_MIN_HEIGHT := 54.0
const SINGLE_COLUMN_MAX_WIDTH := 420.0
const DOUBLE_COLUMN_MAX_WIDTH := 420.0
const TRIPLE_COLUMN_MAX_WIDTH := 400.0
const QUAD_COLUMN_MAX_WIDTH := 360.0
const ROW_MIN_WIDTH_WITH_ADJUST := 196.0
const TURN_NAME_MAX_CHARS := 18
const HEADER_COMPACT_WIDTH := 1180.0
const INVALID_CELL_TEXT := "—"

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
@onready var _undo_button: Button = %UndoButton
@onready var _end_button: Button = %EndButton
@onready var _confirm_dialog: AppConfirmDialog = %ConfirmDialog

var _operator_mode: bool = true
var _theme_count: int = 0
var _question_count: int = 0
var _score_rows: Array[TeamScoreRow] = []
var _header_panels: Array[PanelContainer] = []
var _tile_controls: Array[Control] = []
var _cells: Dictionary[String, Button] = {}
var _first_enabled: Button = null
var _focus_key: String = ""
var _cell_metrics := Vector2(CELL_MIN_WIDTH, CELL_MIN_HEIGHT)
var _header_metrics := Vector2(CELL_MIN_WIDTH, HEADER_MIN_HEIGHT)
var _grid_gap_value: int = 10


func _ready() -> void:
	_menu_button.pressed.connect(_on_menu_pressed)
	_undo_button.pressed.connect(_on_undo_pressed)
	_end_button.pressed.connect(_on_end_pressed)
	_confirm_dialog.confirmed.connect(_on_end_confirmed)
	_board_scroll.resized.connect(_on_board_view_resized)
	_scoreboard.resized.connect(_update_operator_controls)
	resized.connect(_on_screen_resized)

	if not GameState.has_active_session():
		App.goto_menu.call_deferred()
		return

	var session := GameState.session
	if session.is_finished():
		App.goto_results.call_deferred()
		return

	render_session(session)
	_update_header_compactness.call_deferred()


## Public entry point used by the scene itself and by the UI smoke harness.
func render_session(session: GameSession) -> void:
	if session == null:
		return
	_populate_header(session)
	_populate_scoreboard(session)
	_populate_grid(session)
	_update_action_state_for(session)


## Operator mode shows the host-only +/- score adjustment controls when the
## scoreboard has room for them; the read-only presenter variant hides them.
func set_operator_mode(enabled: bool) -> void:
	_operator_mode = enabled
	_update_operator_controls()


func is_operator_mode() -> bool:
	return _operator_mode


func _populate_header(session: GameSession) -> void:
	_quiz_title.text = session.quiz.title if session.quiz != null else ""
	_quiz_title.tooltip_text = _quiz_title.text

	var team := session.current_team()
	if team != null:
		_turn_dot.add_theme_color_override("font_color", team.color)
		_turn_label.text = "Ходит: %s" % _trim_team_name(team.name)
		_turn_label.tooltip_text = "Сейчас ходит: %s" % team.name
		_turn_chip.visible = true
	else:
		_turn_chip.visible = false

	var answered := session.answered_count()
	var total := session.total_questions()
	_progress_label.text = "%d / %d" % [answered, total]
	_progress_label.tooltip_text = "Отвечено %d из %d вопросов" % [answered, total]
	_progress_bar.max_value = maxf(1.0, float(total))
	_progress_bar.value = float(answered)
	_progress_bar.tooltip_text = _progress_label.tooltip_text


func _populate_scoreboard(session: GameSession) -> void:
	for child in _scoreboard.get_children():
		_scoreboard.remove_child(child)
		child.queue_free()
	_score_rows.clear()

	for index in session.teams.size():
		var row: TeamScoreRow = TEAM_SCORE_ROW_SCENE.instantiate() as TeamScoreRow
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_scoreboard.add_child(row)
		row.setup(session.teams[index])
		row.set_current(index == session.current_team_index)
		row.set_host_adjustable(false)
		row.score_adjust_requested.connect(_on_score_adjust_requested.bind(index))
		_score_rows.append(row)

	_update_operator_controls.call_deferred()


func _refresh_scoreboard(session: GameSession) -> void:
	for index in _score_rows.size():
		if index >= session.teams.size():
			break
		_score_rows[index].configure(session.teams[index], index == session.current_team_index)


func _update_operator_controls() -> void:
	if _score_rows.is_empty():
		return
	var width := _scoreboard.size.x
	if width <= 1.0 and is_inside_tree():
		width = maxf(1.0, get_viewport_rect().size.x - 48.0)
	var separation: int = _scoreboard.get_theme_constant("separation")
	var gaps := float(separation * maxi(0, _score_rows.size() - 1))
	var per_row := (width - gaps) / float(_score_rows.size())
	var show_adjust := _operator_mode and per_row >= ROW_MIN_WIDTH_WITH_ADJUST
	for row in _score_rows:
		row.set_host_adjustable(show_adjust)


func _populate_grid(session: GameSession) -> void:
	_capture_focus_key()
	for child in _board_grid.get_children():
		_board_grid.remove_child(child)
		child.queue_free()

	_header_panels.clear()
	_tile_controls.clear()
	_cells.clear()
	_first_enabled = null

	if session.quiz == null or session.quiz.themes.is_empty():
		_theme_count = 0
		_question_count = 0
		return

	var quiz := session.quiz
	_theme_count = quiz.themes.size()
	_question_count = maxi(1, quiz.max_questions_per_theme())
	var gap := _grid_gap(maxi(_theme_count, _question_count))
	_grid_gap_value = gap
	_board_grid.columns = _theme_count
	_board_grid.add_theme_constant_override("h_separation", gap)
	_board_grid.add_theme_constant_override("v_separation", gap)
	_board_scroll.scroll_horizontal = 0
	_board_scroll.scroll_vertical = 0

	for theme_index in _theme_count:
		var theme_name := _theme_label(quiz.themes[theme_index], theme_index)
		var header_panel := PanelContainer.new()
		header_panel.theme_type_variation = &"SoftPanel"
		header_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		header_panel.custom_minimum_size = _header_metrics
		header_panel.tooltip_text = theme_name

		var header_label := Label.new()
		header_label.theme_type_variation = &"BoardHeaderLabel"
		header_label.text = theme_name
		header_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		header_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		header_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		header_label.max_lines_visible = 2
		header_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		header_label.clip_text = true
		header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
		header_label.tooltip_text = theme_name
		header_panel.add_child(header_label)
		_board_grid.add_child(header_panel)
		_header_panels.append(header_panel)

	for question_index in _question_count:
		var value := (question_index + 1) * GameSession.POINTS_PER_QUESTION_STEP
		for theme_index in _theme_count:
			var question := session.question_at(theme_index, question_index)
			if question == null:
				_board_grid.add_child(_make_missing_cell(theme_index, question_index))
				continue

			var theme_name := _theme_label(quiz.themes[theme_index], theme_index)
			var button := Button.new()
			button.name = "Cell_%d_%d" % [theme_index, question_index]
			button.theme_type_variation = &"BoardButton"
			button.text = str(value)
			button.custom_minimum_size = _cell_metrics
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.size_flags_vertical = Control.SIZE_EXPAND_FILL
			button.set_meta("theme_index", theme_index)
			button.set_meta("question_index", question_index)
			button.tooltip_text = "%s · %d" % [theme_name, value]

			if session.is_answered(theme_index, question_index):
				button.theme_type_variation = &"BoardButtonAnswered"
				button.text = ""
				button.icon = CHECK_ICON
				button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
				button.disabled = true
				button.focus_mode = Control.FOCUS_NONE
				button.mouse_filter = Control.MOUSE_FILTER_IGNORE
				button.tooltip_text = "%s · %d · уже отвечено" % [theme_name, value]
			elif not question.is_valid():
				button.text = INVALID_CELL_TEXT
				button.disabled = true
				button.focus_mode = Control.FOCUS_NONE
				button.mouse_filter = Control.MOUSE_FILTER_IGNORE
				button.tooltip_text = "Вопрос недоступен — проверьте его в редакторе"
			else:
				button.pressed.connect(_on_cell_pressed.bind(theme_index, question_index))
				var key := _cell_key(theme_index, question_index)
				_cells[key] = button
				if _first_enabled == null:
					_first_enabled = button

			_board_grid.add_child(button)
			_tile_controls.append(button)

	_wire_focus_neighbors()
	_restore_focus()
	_apply_grid_metrics.call_deferred()


func _make_missing_cell(theme_index: int, question_index: int) -> Control:
	var spacer := Control.new()
	spacer.name = "Missing_%d_%d" % [theme_index, question_index]
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.custom_minimum_size = _cell_metrics
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tile_controls.append(spacer)
	return spacer


func _theme_label(theme: QuizTheme, theme_index: int) -> String:
	if theme == null or theme.name.strip_edges().is_empty():
		return "Тема %d" % (theme_index + 1)
	return theme.name.strip_edges()


func _on_board_view_resized() -> void:
	_apply_grid_metrics()


func _on_screen_resized() -> void:
	_update_header_compactness()
	_update_operator_controls()


func _update_header_compactness() -> void:
	var wide := size.x >= HEADER_COMPACT_WIDTH
	_end_button.text = "Завершить игру" if wide else "Завершить"
	_menu_button.text = "← В меню" if wide else "← Меню"


func _apply_grid_metrics() -> void:
	if _theme_count <= 0 or _question_count <= 0:
		return
	var view := _board_scroll.size
	if view.x <= 1.0 or view.y <= 1.0:
		return

	var gap := _grid_gap(maxi(_theme_count, _question_count))
	var usable_width := maxf(1.0, view.x - 2.0)
	var cell_width := floorf(
		(usable_width - float(gap * (_theme_count - 1))) / float(_theme_count)
	)
	var min_width := CELL_MIN_WIDTH_DENSE if _theme_count >= 9 else CELL_MIN_WIDTH
	cell_width = maxf(cell_width, min_width)
	var max_width := _max_cell_width(_theme_count)
	if max_width > 0.0:
		cell_width = minf(cell_width, max_width)

	var usable_height := maxf(1.0, view.y - 2.0)
	var cell_height := floorf(
		(usable_height - HEADER_MIN_HEIGHT - float(gap * _question_count)) / float(_question_count)
	)
	cell_height = clampf(cell_height, CELL_MIN_HEIGHT, _max_cell_height(_question_count))

	var new_cell := Vector2(cell_width, cell_height)
	var new_header := Vector2(cell_width, HEADER_MIN_HEIGHT)
	if (
		new_cell.is_equal_approx(_cell_metrics)
		and new_header.is_equal_approx(_header_metrics)
		and gap == _grid_gap_value
	):
		return

	_cell_metrics = new_cell
	_header_metrics = new_header
	_grid_gap_value = gap
	_board_grid.add_theme_constant_override("h_separation", gap)
	_board_grid.add_theme_constant_override("v_separation", gap)
	for panel in _header_panels:
		if is_instance_valid(panel):
			panel.custom_minimum_size = _header_metrics
	var dense_font := _dense_font_size()
	for control in _tile_controls:
		if is_instance_valid(control):
			control.custom_minimum_size = _cell_metrics
			## Board values are the one place where a runtime size step is
			## required: 32px does not fit 9-10 columns at 1280 wide.
			if control is Button:
				(control as Button).add_theme_font_size_override("font_size", dense_font)
	_board_grid.queue_sort()


## Value size steps down as the grid densifies (DESIGN.md 3.2).
func _dense_font_size() -> int:
	if _theme_count >= 9 and _question_count >= 9:
		return 20
	if _theme_count >= 9 or _question_count >= 9:
		return 24
	return 32

func _max_cell_width(theme_count: int) -> float:
	match theme_count:
		1:
			return SINGLE_COLUMN_MAX_WIDTH
		2:
			return DOUBLE_COLUMN_MAX_WIDTH
		3:
			return TRIPLE_COLUMN_MAX_WIDTH
		4:
			return QUAD_COLUMN_MAX_WIDTH
		_:
			return 0.0


func _max_cell_height(rows: int) -> float:
	match rows:
		1:
			return 240.0
		2, 3:
			return 200.0
		4:
			return 220.0
		_:
			return 320.0


func _grid_gap(extent: int) -> int:
	if extent <= 5:
		return 12
	if extent <= 7:
		return 8
	return 6


func _wire_focus_neighbors() -> void:
	for key in _cells.keys():
		var button: Button = _cells[key]
		var theme_index := int(button.get_meta("theme_index", -1))
		var question_index := int(button.get_meta("question_index", -1))
		if theme_index < 0 or question_index < 0:
			continue
		button.focus_neighbor_left = _focus_path(
			button, _find_cell(theme_index, question_index, -1, 0)
		)
		button.focus_neighbor_right = _focus_path(
			button, _find_cell(theme_index, question_index, 1, 0)
		)
		button.focus_neighbor_top = _focus_path(
			button, _find_cell(theme_index, question_index, 0, -1)
		)
		button.focus_neighbor_bottom = _focus_path(
			button, _find_cell(theme_index, question_index, 0, 1)
		)


func _find_cell(
	theme_index: int,
	question_index: int,
	step_theme: int,
	step_question: int
) -> Button:
	var theme := theme_index + step_theme
	var question := question_index + step_question
	while theme >= 0 and theme < _theme_count and question >= 0 and question < _question_count:
		var raw: Variant = _cells.get(_cell_key(theme, question), null)
		if raw is Button:
			return raw as Button
		theme += step_theme
		question += step_question
	return null


func _focus_path(from: Button, target: Button) -> NodePath:
	if target == null or not is_instance_valid(target):
		return NodePath()
	return from.get_path_to(target)


func _capture_focus_key() -> void:
	_focus_key = ""
	if not is_inside_tree():
		return
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	if focus_owner == null or not (focus_owner is Button):
		return
	if not _board_grid.is_ancestor_of(focus_owner):
		return
	var theme_index := int(focus_owner.get_meta("theme_index", -1))
	var question_index := int(focus_owner.get_meta("question_index", -1))
	if theme_index >= 0 and question_index >= 0:
		_focus_key = _cell_key(theme_index, question_index)


func _restore_focus() -> void:
	if not _focus_key.is_empty():
		var raw: Variant = _cells.get(_focus_key, null)
		if raw is Button:
			(raw as Button).grab_focus()
			return
	if _first_enabled == null or not is_inside_tree():
		return
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	if focus_owner == null:
		_first_enabled.grab_focus()


func _update_action_state_for(session: GameSession) -> void:
	if session == null:
		_undo_button.disabled = true
		return
	_undo_button.disabled = not session.can_undo()
	_undo_button.tooltip_text = (
		"Отменить последний результат"
		if not _undo_button.disabled
		else "Отменять пока нечего"
	)


func _on_cell_pressed(theme_index: int, question_index: int) -> void:
	if GameState.open_question(theme_index, question_index):
		App.goto_question()


func _on_undo_pressed() -> void:
	if not GameState.has_active_session():
		return
	if not GameState.undo_last_resolution():
		App.toast("Отменять пока нечего", AppToast.Kind.INFO)
		return
	App.toast("Последний результат отменён", AppToast.Kind.SUCCESS)
	render_session(GameState.session)


func _on_score_adjust_requested(delta: int, team_index: int) -> void:
	if not _operator_mode or not GameState.has_active_session():
		return
	var session := GameState.session
	if not GameState.adjust_team_score(team_index, delta):
		return
	_refresh_scoreboard(session)
	if team_index >= 0 and team_index < session.teams.size():
		var team := session.teams[team_index]
		App.toast("%s: %+d" % [team.name, delta], AppToast.Kind.INFO)


func _on_end_pressed() -> void:
	if not GameState.has_active_session():
		return
	_confirm_dialog.ask(
		"Завершить игру",
		"Викторина завершится досрочно, а текущие очки команд станут итоговыми.",
		"Завершить игру",
		"Продолжить",
		true
	)


func _on_end_confirmed() -> void:
	if not GameState.has_active_session():
		return
	GameState.end_game_early()
	App.goto_results()


func _on_menu_pressed() -> void:
	App.goto_menu()


func _trim_team_name(name: String) -> String:
	var cleaned := name.strip_edges()
	if cleaned.length() <= TURN_NAME_MAX_CHARS:
		return cleaned
	return "%s…" % cleaned.substr(0, TURN_NAME_MAX_CHARS - 1).strip_edges()


func _cell_key(theme_index: int, question_index: int) -> String:
	return "%d:%d" % [theme_index, question_index]
