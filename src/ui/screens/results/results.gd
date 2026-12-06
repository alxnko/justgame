extends Control

## End-of-game standings (Quiet Stage): ranked ResultRow list with tie-aware
## ranks, a winner/tie block and replay actions. All copy is Russian.

const RESULT_ROW_SCENE: PackedScene = preload("res://src/ui/components/result_row.tscn")
const ROW_STAGGER_SEC := 0.05
const MAX_STAGGERED_ROWS := 6
## Longest leader list that still fits the one-line tie note above the rows.
const TIE_NAMES_MAX_CHARS := 28

@onready var _trophy: TextureRect = %Trophy
@onready var _quiz_title: Label = %QuizTitle
@onready var _summary_label: Label = %SummaryLabel
@onready var _winner_card: PanelContainer = %WinnerCard
@onready var _winner_caption: Label = %WinnerCaption
@onready var _winner_title: Label = %WinnerTitle
@onready var _winner_score: Label = %WinnerScore
@onready var _winner_subtitle: Label = %WinnerSubtitle
@onready var _rows_container: VBoxContainer = %ResultRows
@onready var _replay_button: Button = %ReplayButton
@onready var _menu_button: Button = %MenuButton


func _ready() -> void:
	_replay_button.pressed.connect(_on_replay_pressed)
	_menu_button.pressed.connect(_on_menu_pressed)
	_trophy.modulate = App.current_palette.accent

	if not GameState.has_active_session():
		App.goto_menu.call_deferred()
		return

	var session := GameState.session
	_quiz_title.text = session.quiz.title if session.quiz != null else ""
	_quiz_title.tooltip_text = _quiz_title.text
	_summary_label.text = _summary_text(session)
	_populate_results(session)
	_replay_button.grab_focus()
	_animate_in()


func _summary_text(session: GameSession) -> String:
	var theme_count: int = session.quiz.themes.size() if session.quiz != null else 0
	var question_count: int = session.total_questions()
	var team_count: int = session.team_count()
	return "%d %s · %d %s · %d %s" % [
		theme_count, _plural(theme_count, "тема", "темы", "тем"),
		question_count, _plural(question_count, "вопрос", "вопроса", "вопросов"),
		team_count, _plural(team_count, "команда", "команды", "команд"),
	]


func _populate_results(session: GameSession) -> void:
	for child in _rows_container.get_children():
		_rows_container.remove_child(child)
		child.queue_free()

	_winner_subtitle.text = ""

	var ranked := session.ranked_teams()
	if ranked.is_empty():
		_winner_caption.text = "ИТОГИ ИГРЫ"
		_winner_title.text = "Нет команд"
		_winner_title.tooltip_text = _winner_title.text
		_winner_score.visible = false
		return

	var top_score: int = ranked[0].score
	var is_tie := session.is_tie()

	if is_tie:
		var leader_names: PackedStringArray = PackedStringArray()
		for team in ranked:
			if team.score == top_score:
				leader_names.append(team.name)
		_winner_caption.text = "НИЧЬЯ"
		_winner_title.text = "Ничья"
		_winner_subtitle.text = _tie_subtitle(leader_names)
	else:
		var winner := session.winner()
		_winner_caption.text = "ПОБЕДИТЕЛЬ"
		_winner_title.text = winner.name
	_winner_title.tooltip_text = _winner_title.text
	_winner_score.text = _score_text(top_score)
	_winner_score.visible = true

	var current_rank := 1
	for index in ranked.size():
		if index > 0 and ranked[index].score < ranked[index - 1].score:
			current_rank = index + 1
		var row: ResultRow = RESULT_ROW_SCENE.instantiate() as ResultRow
		_rows_container.add_child(row)
		# In a tie every leader shares #1; highlighting all of them would flatten
		# the hierarchy, so the winner block carries the emphasis instead.
		var highlight := not is_tie and ranked[index].score == top_score
		row.setup(current_rank, ranked[index], highlight)
		_animate_row(row, index)


func _score_text(score: int) -> String:
	return "%d\u00A0%s" % [score, _plural(score, "очко", "очка", "очков")]


## One-line tie note: leaders are already ranked below, so only the short list of
## names is spelled out here; a long list collapses to a count to keep the block
## to a single line.
func _tie_subtitle(leader_names: PackedStringArray) -> String:
	var joined := ", ".join(leader_names)
	if joined.length() <= TIE_NAMES_MAX_CHARS:
		return "Первое место делят: %s" % joined
	return "Первое место делят %d %s" % [
		leader_names.size(),
		_plural(leader_names.size(), "команда", "команды", "команд"),
	]


## Russian plural form for a count: 1 тема / 2 темы / 5 тем.
func _plural(count: int, one: String, few: String, many: String) -> String:
	var mod100 := absi(count) % 100
	var mod10 := absi(count) % 10
	if mod100 >= 11 and mod100 <= 14:
		return many
	if mod10 == 1:
		return one
	if mod10 >= 2 and mod10 <= 4:
		return few
	return many


func _animate_in() -> void:
	if _reduced_motion():
		return
	_winner_card.modulate.a = 0.0
	var tween := DesignTokens.create_tween(_winner_card)
	tween.tween_property(_winner_card, "modulate:a", 1.0, DesignTokens.MOTION_SCREEN)


func _animate_row(row: ResultRow, index: int) -> void:
	if _reduced_motion():
		return
	row.modulate.a = 0.0
	var tween := DesignTokens.create_tween(row)
	var delay := float(mini(index, MAX_STAGGERED_ROWS)) * ROW_STAGGER_SEC
	if delay > 0.0:
		tween.tween_interval(delay)
	tween.tween_property(row, "modulate:a", 1.0, DesignTokens.MOTION_SCREEN)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_menu_pressed()
		get_viewport().set_input_as_handled()


func _reduced_motion() -> bool:
	if not is_inside_tree():
		return false
	if App.settings != null:
		return App.settings.reduced_motion
	var saves_node: Node = get_node_or_null("/root/Saves")
	if saves_node != null:
		var saves_settings: Variant = saves_node.get("settings")
		if saves_settings is AppSettings:
			return (saves_settings as AppSettings).reduced_motion
	return false


func _on_replay_pressed() -> void:
	if GameState.restart_session():
		App.goto_board()
	else:
		App.goto_menu()


func _on_menu_pressed() -> void:
	GameState.clear()
	App.goto_menu()
