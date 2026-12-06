extends Node

## Session facade between UI screens. Holds the pending quiz and the active
## GameSession so screens stay stateless and reloading a scene never loses data.

signal session_started(session: GameSession)
signal question_opened(theme_index: int, question_index: int)
signal answer_revealed()
signal choice_picked(option_index: int, is_correct: bool)
signal question_resolved(correct: bool, awarded: int)
signal question_cancelled()
signal scores_changed()
signal session_restarted()
signal session_cleared()
signal game_ended()

var session: GameSession = null
var pending_quiz: QuizSet = null
var pending_team_count: int = 2

var answer_is_revealed: bool = false
var picked_option_index: int = -1
var last_awarded: int = 0
var last_answer_correct: bool = false


func prepare_game(quiz: QuizSet, team_count: int) -> bool:
	if quiz == null or not quiz.is_playable():
		return false
	pending_quiz = quiz.clone()
	pending_team_count = clampi(team_count, GameSession.MIN_TEAMS, GameSession.MAX_TEAMS)
	session = null
	_reset_live_question_state()
	return true


func begin_game(team_names: Array[String]) -> bool:
	if pending_quiz == null:
		return false
	session = GameSession.new()
	session.configure(pending_quiz.clone(), team_names)
	_reset_live_question_state()
	_persist_session()
	session_started.emit(session)
	return true


func restart_session() -> bool:
	if session == null:
		return false
	session.restart()
	_reset_live_question_state()
	_persist_session()
	session_restarted.emit()
	scores_changed.emit()
	return true


func clear() -> void:
	session = null
	pending_quiz = null
	pending_team_count = 2
	_reset_live_question_state()
	_clear_persisted_session()
	session_cleared.emit()


func has_active_session() -> bool:
	return session != null


func has_pending_game() -> bool:
	return pending_quiz != null


func open_question(theme_index: int, question_index: int) -> bool:
	if session == null:
		return false
	if not session.open_question(theme_index, question_index):
		return false
	_reset_live_question_state()
	question_opened.emit(theme_index, question_index)
	return true


func reveal_answer() -> void:
	if session == null or session.current_question() == null:
		return
	if answer_is_revealed:
		return
	answer_is_revealed = true
	answer_revealed.emit()


func pick_choice(option_index: int) -> int:
	if session == null:
		return 0
	var question := session.current_question()
	if question == null or not question.is_choice():
		return 0
	if option_index < 0 or option_index >= question.options.size():
		return 0
	var is_correct := option_index == question.correct_index
	answer_is_revealed = true
	picked_option_index = option_index
	var awarded := resolve_answer(is_correct)
	choice_picked.emit(option_index, is_correct)
	return awarded


func resolve_answer(correct: bool) -> int:
	if session == null:
		return 0
	if session.current_question() == null:
		return 0
	var awarded := session.resolve_current(correct)
	last_awarded = awarded
	last_answer_correct = correct
	if session.is_finished():
		_clear_persisted_session()
	else:
		_persist_session()
	question_resolved.emit(correct, awarded)
	scores_changed.emit()
	return awarded


func cancel_question() -> void:
	if session == null:
		return
	session.cancel_question()
	_reset_live_question_state()
	question_cancelled.emit()


func undo_last_resolution() -> bool:
	if session == null:
		return false
	if not session.undo_last_resolution():
		return false
	_reset_live_question_state()
	_persist_session()
	scores_changed.emit()
	return true


func adjust_team_score(team_index: int, delta: int) -> bool:
	if session == null:
		return false
	if not session.adjust_team_score(team_index, delta):
		return false
	if not session.is_finished():
		_persist_session()
	scores_changed.emit()
	return true


func end_game_early() -> void:
	_reset_live_question_state()
	if session != null:
		session.cancel_question()
	_clear_persisted_session()
	game_ended.emit()


func is_finished() -> bool:
	return session != null and session.is_finished()


func try_restore_saved_session() -> bool:
	if session != null:
		return not session.is_finished()
	var saves := _saves()
	if saves == null:
		return false
	var restored := saves.load_session()
	if restored == null or restored.is_finished():
		return false
	session = restored
	_reset_live_question_state()
	session_started.emit(session)
	return true


func has_resumable_session() -> bool:
	if session != null and not session.is_finished():
		return true
	var saves := _saves()
	if saves == null:
		return false
	var saved := saves.load_session()
	return saved != null and not saved.is_finished()


func discard_saved_session() -> void:
	_clear_persisted_session()


func _reset_live_question_state() -> void:
	answer_is_revealed = false
	picked_option_index = -1
	last_awarded = 0
	last_answer_correct = false


func _saves() -> SaveStore:
	return get_node_or_null("/root/Saves") as SaveStore


func _persist_session() -> void:
	var saves := _saves()
	if saves != null and session != null:
		saves.save_session(session)


func _clear_persisted_session() -> void:
	var saves := _saves()
	if saves != null:
		saves.clear_session()
