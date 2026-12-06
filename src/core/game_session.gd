class_name GameSession
extends RefCounted

## Pure game rules: teams, turns, scoring and answered-question state.
## The UI layer reads this object and calls its methods; it never edits fields directly.

const TEAM_COLORS := [
	Color("#6c8cff"),
	Color("#ef5b6b"),
	Color("#ffc857"),
	Color("#3ddc97"),
	Color("#b98cff"),
]
const MIN_TEAMS := 2
const MAX_TEAMS := 5
const POINTS_PER_QUESTION_STEP := 100

var quiz: QuizSet = null
var teams: Array[TeamData] = []
var answered: Dictionary = {}
var current_team_index: int = 0
var current_theme_index: int = -1
var current_question_index: int = -1


func configure(p_quiz: QuizSet, team_names: Array[String]) -> void:
	quiz = p_quiz
	teams.clear()
	answered.clear()
	current_team_index = 0
	current_theme_index = -1
	current_question_index = -1

	var count := clampi(team_names.size(), MIN_TEAMS, MAX_TEAMS)
	var used_names: Dictionary = {}
	for index in count:
		var team := TeamData.new()
		team.order = index
		var candidate := team_names[index].strip_edges() if index < team_names.size() else ""
		var base_name := candidate if not candidate.is_empty() else "Команда %d" % (index + 1)
		team.name = _unique_name(base_name, used_names)
		team.color = TEAM_COLORS[index % TEAM_COLORS.size()]
		teams.append(team)


## Keeps team names unambiguous in the scoreboard; "Сова" + "сова" becomes
## "Сова" + "сова (2)" instead of two identical rows.
func _unique_name(base_name: String, used_names: Dictionary) -> String:
	var name := base_name
	var suffix := 2
	while used_names.has(name.to_lower()):
		name = "%s (%d)" % [base_name, suffix]
		suffix += 1
	used_names[name.to_lower()] = true
	return name


func restart() -> void:
	for team in teams:
		team.score = 0
	answered.clear()
	current_team_index = 0
	current_theme_index = -1
	current_question_index = -1


func team_count() -> int:
	return teams.size()


func current_team() -> TeamData:
	if teams.is_empty():
		return null
	return teams[clampi(current_team_index, 0, teams.size() - 1)]


func question_at(theme_index: int, question_index: int) -> QuestionData:
	if quiz == null:
		return null
	return quiz.question_at(theme_index, question_index)


func question_key(theme_index: int, question_index: int) -> String:
	return "%d:%d" % [theme_index, question_index]


func is_answered(theme_index: int, question_index: int) -> bool:
	return answered.has(question_key(theme_index, question_index))


func answered_count() -> int:
	return answered.size()


func total_questions() -> int:
	return quiz.total_questions() if quiz != null else 0


func progress_ratio() -> float:
	var total := total_questions()
	if total <= 0:
		return 0.0
	return float(answered_count()) / float(total)


func is_finished() -> bool:
	var total := total_questions()
	return total > 0 and answered_count() >= total


## Opens a question and remembers it as the current one. Returns false when the
## coordinates are invalid or the question has already been played.
func open_question(theme_index: int, question_index: int) -> bool:
	if quiz == null or is_answered(theme_index, question_index):
		return false
	var question := question_at(theme_index, question_index)
	if question == null or not question.is_valid():
		return false
	current_theme_index = theme_index
	current_question_index = question_index
	return true


func current_question() -> QuestionData:
	return question_at(current_theme_index, current_question_index)


func current_theme() -> QuizTheme:
	if quiz == null or current_theme_index < 0 or current_theme_index >= quiz.themes.size():
		return null
	return quiz.themes[current_theme_index]


func current_value() -> int:
	if current_question_index < 0:
		return 0
	return (current_question_index + 1) * POINTS_PER_QUESTION_STEP


## Scores the open question, marks it played and passes the turn.
## Returns the number of points awarded to the team that answered.
func resolve_current(correct: bool) -> int:
	if current_theme_index < 0 or current_question_index < 0:
		return 0
	if is_answered(current_theme_index, current_question_index):
		return 0

	answered[question_key(current_theme_index, current_question_index)] = true
	var awarded := current_value() if correct else 0
	var team := current_team()
	if team != null and awarded > 0:
		team.score += awarded

	if not teams.is_empty():
		current_team_index = (current_team_index + 1) % teams.size()
	return awarded


func ranked_teams() -> Array[TeamData]:
	var ranked: Array[TeamData] = []
	ranked.assign(teams)
	ranked.sort_custom(_sort_teams)
	return ranked


func winner() -> TeamData:
	var ranked := ranked_teams()
	return ranked[0] if not ranked.is_empty() else null


func is_tie() -> bool:
	var ranked := ranked_teams()
	if ranked.size() < 2:
		return false
	return ranked[0].score == ranked[1].score


func _sort_teams(a: TeamData, b: TeamData) -> bool:
	if a.score == b.score:
		return a.order < b.order
	return a.score > b.score
