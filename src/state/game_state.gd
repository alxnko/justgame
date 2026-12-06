extends Node

## Session facade between UI screens. Holds the pending quiz and the active
## GameSession so screens stay stateless and reloading a scene never loses data.

var session: GameSession = null
var pending_quiz: QuizSet = null
var pending_team_count: int = 2


func prepare_game(quiz: QuizSet, team_count: int) -> bool:
	if quiz == null or not quiz.is_playable():
		return false
	pending_quiz = quiz.clone()
	pending_team_count = clampi(team_count, GameSession.MIN_TEAMS, GameSession.MAX_TEAMS)
	session = null
	return true


func begin_game(team_names: Array[String]) -> bool:
	if pending_quiz == null:
		return false
	session = GameSession.new()
	session.configure(pending_quiz.clone(), team_names)
	return true


func restart_session() -> bool:
	if session == null:
		return false
	session.restart()
	return true


func clear() -> void:
	session = null
	pending_quiz = null
	pending_team_count = 2


func has_active_session() -> bool:
	return session != null


func has_pending_game() -> bool:
	return pending_quiz != null


func open_question(theme_index: int, question_index: int) -> bool:
	if session == null:
		return false
	return session.open_question(theme_index, question_index)


func resolve_answer(correct: bool) -> int:
	if session == null:
		return 0
	return session.resolve_current(correct)


func is_finished() -> bool:
	return session != null and session.is_finished()
