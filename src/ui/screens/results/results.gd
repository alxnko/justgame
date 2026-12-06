extends Control

## End-of-game standings screen with winner/tie summary and replay actions.

const RESULT_ROW_SCENE: PackedScene = preload("res://src/ui/components/result_row.tscn")

@onready var _quiz_title: Label = %QuizTitle
@onready var _winner_caption: Label = %WinnerCaption
@onready var _winner_title: Label = %WinnerTitle
@onready var _winner_subtitle: Label = %WinnerSubtitle
@onready var _rows_container: VBoxContainer = %ResultRows
@onready var _replay_button: Button = %ReplayButton
@onready var _menu_button: Button = %MenuButton


func _ready() -> void:
	_replay_button.pressed.connect(_on_replay_pressed)
	_menu_button.pressed.connect(_on_menu_pressed)

	if not GameState.has_active_session():
		App.goto_menu.call_deferred()
		return

	var session := GameState.session
	_quiz_title.text = session.quiz.title if session.quiz != null else ""
	_populate_results(session)
	_replay_button.grab_focus()


func _populate_results(session: GameSession) -> void:
	for child in _rows_container.get_children():
		child.queue_free()

	var ranked := session.ranked_teams()
	if ranked.is_empty():
		_winner_caption.text = "ИТОГ ИГРЫ"
		_winner_title.text = "Нет команд"
		_winner_subtitle.text = ""
		return

	var top_score: int = ranked[0].score
	if session.is_tie():
		var leader_names: PackedStringArray = PackedStringArray()
		for team in ranked:
			if team.score == top_score:
				leader_names.append(team.name)
		_winner_caption.text = "ИТОГ ИГРЫ"
		_winner_title.text = "Ничья"
		_winner_title.add_theme_color_override("font_color", Color("#ffc857"))
		_winner_subtitle.text = "Лидеры: %s · %d %s" % [
			", ".join(leader_names),
			top_score,
			_points_word(top_score),
		]
	else:
		var winner := session.winner()
		_winner_caption.text = "ПОБЕДИТЕЛЬ"
		_winner_title.text = winner.name
		_winner_title.add_theme_color_override("font_color", winner.color)
		_winner_subtitle.text = "%d %s" % [winner.score, _points_word(winner.score)]

	var current_rank := 1
	for index in ranked.size():
		if index > 0 and ranked[index].score < ranked[index - 1].score:
			current_rank = index + 1
		var row: ResultRow = RESULT_ROW_SCENE.instantiate() as ResultRow
		_rows_container.add_child(row)
		row.setup(current_rank, ranked[index], ranked[index].score == top_score)
		_animate_row(row, index)


func _animate_row(row: ResultRow, index: int) -> void:
	row.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_interval(float(index) * 0.07)
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(row, "modulate:a", 1.0, 0.22)


func _points_word(score: int) -> String:
	var mod100 := absi(score) % 100
	var mod10 := absi(score) % 10
	if mod100 >= 11 and mod100 <= 14:
		return "очков"
	if mod10 == 1:
		return "очко"
	if mod10 >= 2 and mod10 <= 4:
		return "очка"
	return "очков"


func _on_replay_pressed() -> void:
	if GameState.restart_session():
		App.goto_board()
	else:
		App.goto_menu()


func _on_menu_pressed() -> void:
	GameState.clear()
	App.goto_menu()
