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
const SESSION_SCHEMA_VERSION := 1

var quiz: QuizSet = null
var teams: Array[TeamData] = []
var answered: Dictionary[String, bool] = {}
var current_team_index: int = 0
var current_theme_index: int = -1
var current_question_index: int = -1
var _last_undo: Dictionary = {}


func configure(p_quiz: QuizSet, team_names: Array[String]) -> void:
	quiz = p_quiz
	teams.clear()
	answered.clear()
	_last_undo.clear()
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
	_last_undo.clear()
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
	if quiz == null:
		return 0
	var total := 0
	for theme in quiz.themes:
		if theme == null:
			continue
		for question in theme.questions:
			if question != null and question.is_valid():
				total += 1
	return total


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
	var question := current_question()
	if question == null:
		return 0
	var team := current_team()
	if team == null:
		return 0
	if is_answered(current_theme_index, current_question_index):
		return 0

	var resolved_theme := current_theme_index
	var resolved_question := current_question_index
	var resolved_team_index := clampi(current_team_index, 0, teams.size() - 1)

	answered[question_key(resolved_theme, resolved_question)] = true
	var awarded := current_value() if correct else 0
	if awarded > 0:
		team.score += awarded

	_last_undo = {
		"theme_index": resolved_theme,
		"question_index": resolved_question,
		"team_index": resolved_team_index,
		"awarded": awarded,
	}

	current_team_index = (resolved_team_index + 1) % teams.size()
	current_theme_index = -1
	current_question_index = -1
	return awarded


func cancel_question() -> void:
	current_theme_index = -1
	current_question_index = -1


func can_undo() -> bool:
	if _last_undo.is_empty():
		return false
	var team_index := _as_int(_last_undo.get("team_index", -1), -1)
	if team_index < 0 or team_index >= teams.size():
		return false
	var theme_index := _as_int(_last_undo.get("theme_index", -1), -1)
	var question_index := _as_int(_last_undo.get("question_index", -1), -1)
	return is_answered(theme_index, question_index)


func undo_last_resolution() -> bool:
	if not can_undo():
		return false
	var theme_index := _as_int(_last_undo.get("theme_index", -1), -1)
	var question_index := _as_int(_last_undo.get("question_index", -1), -1)
	var team_index := _as_int(_last_undo.get("team_index", -1), -1)
	var awarded := _as_int(_last_undo.get("awarded", 0), 0)

	teams[team_index].score -= awarded
	answered.erase(question_key(theme_index, question_index))
	current_team_index = team_index
	current_theme_index = -1
	current_question_index = -1
	_last_undo.clear()
	return true


func adjust_team_score(team_index: int, delta: int) -> bool:
	if team_index < 0 or team_index >= teams.size():
		return false
	teams[team_index].score += delta
	return true


func to_dict() -> Dictionary:
	var team_dicts: Array = []
	for team in teams:
		if team == null:
			continue
		team_dicts.append({
			"name": team.name,
			"color": team.color.to_html(true),
			"score": team.score,
			"order": team.order,
		})
	var answered_keys: Array[String] = []
	for key in answered.keys():
		if answered[key]:
			answered_keys.append(key)
	answered_keys.sort()
	return {
		"schema": SESSION_SCHEMA_VERSION,
		"quiz_id": quiz.id if quiz != null else "",
		"quiz": quiz.to_dict() if quiz != null else {},
		"teams": team_dicts,
		"answered": Array(answered_keys),
		"current_team_index": current_team_index,
	}


static func from_variant(raw: Variant) -> GameSession:
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	var data: Dictionary = raw
	if not _is_exact_int(data.get("schema", null), SESSION_SCHEMA_VERSION):
		return null

	var raw_quiz: Variant = data.get("quiz", null)
	if typeof(raw_quiz) != TYPE_DICTIONARY:
		return null
	var quiz_id := _as_string(data.get("quiz_id", ""), "")
	var loaded_quiz := QuizSet.from_variant(raw_quiz, quiz_id)
	if not quiz_id.is_empty():
		loaded_quiz.id = quiz_id
	if not loaded_quiz.validate_structure().is_empty():
		return null

	var raw_teams: Variant = data.get("teams", null)
	if typeof(raw_teams) != TYPE_ARRAY:
		return null
	var teams_arr: Array = raw_teams
	if teams_arr.size() < MIN_TEAMS or teams_arr.size() > MAX_TEAMS:
		return null

	var loaded_teams: Array[TeamData] = []
	for idx in teams_arr.size():
		var item: Variant = teams_arr[idx]
		if typeof(item) != TYPE_DICTIONARY:
			return null
		var td: Dictionary = item
		var tname := _as_string(td.get("name", ""), "").strip_edges()
		if tname.is_empty():
			return null
		var team := TeamData.new()
		team.name = tname
		var color_str := _as_string(td.get("color", ""), "")
		var default_color: Color = TEAM_COLORS[idx % TEAM_COLORS.size()]
		team.color = Color.from_string(color_str, default_color) if not color_str.is_empty() else default_color
		team.score = _as_int(td.get("score", 0), 0)
		team.order = _as_int(td.get("order", idx), idx)
		loaded_teams.append(team)

	var loaded_answered: Dictionary[String, bool] = {}
	var raw_answered: Variant = data.get("answered", [])
	if typeof(raw_answered) != TYPE_ARRAY:
		return null
	var answered_arr: Array = raw_answered
	for entry in answered_arr:
		if typeof(entry) != TYPE_STRING:
			continue
		var key_str: String = entry
		var parts := key_str.split(":")
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
			continue
		var t_idx := parts[0].to_int()
		var q_idx := parts[1].to_int()
		if loaded_quiz.question_at(t_idx, q_idx) != null:
			loaded_answered["%d:%d" % [t_idx, q_idx]] = true

	var session := GameSession.new()
	session.quiz = loaded_quiz
	session.teams = loaded_teams
	session.answered = loaded_answered
	session.current_team_index = clampi(_as_int(data.get("current_team_index", 0), 0), 0, loaded_teams.size() - 1)
	session.current_theme_index = -1
	session.current_question_index = -1
	session._last_undo.clear()
	if session.total_questions() <= 0:
		return null
	return session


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


static func _as_string(value: Variant, fallback: String = "") -> String:
	var t := typeof(value)
	if t == TYPE_STRING:
		return value
	if t == TYPE_STRING_NAME:
		return String(value)
	return fallback


static func _as_int(value: Variant, fallback: int = 0) -> int:
	var t := typeof(value)
	if t == TYPE_INT:
		return value
	if t == TYPE_FLOAT:
		var f: float = value
		if is_nan(f) or is_inf(f):
			return fallback
		return int(f)
	return fallback


static func _is_exact_int(value: Variant, expected: int) -> bool:
	var t := typeof(value)
	if t != TYPE_INT and t != TYPE_FLOAT:
		return false
	var f: float = float(value)
	if is_nan(f) or is_inf(f):
		return false
	return int(f) == expected and f == float(expected)
