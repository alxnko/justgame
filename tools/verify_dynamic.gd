extends SceneTree

## Pure core logic verification suite for dynamic quiz dimensions (1-10 themes,
## 1-10 questions per theme, ragged boards, duplicate theme validation, scoring,
## session progression, deep cloning, and legacy 5x5 JSON compatibility).
## No autoload dependencies.
## Run with:
##   godot --headless --path . --script res://tools/verify_dynamic.gd

var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	print("=== Dynamic Quiz Verification Suite ===")
	_test_constants_and_defaults()
	_test_valid_dimensions()
	_test_out_of_bounds_rejection()
	_test_duplicate_theme_names()
	_test_scoring_and_session_progression()
	_test_ragged_session_and_missing_cells()
	_test_clone_deep_copy()
	_test_legacy_5x5_json_roundtrip()
	_test_summary_pluralization()

	print("=== Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(condition: bool, label: String, details: String = "") -> void:
	if condition:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		var suffix := "" if details.is_empty() else " -- %s" % details
		push_error("[FAIL] %s%s" % [label, suffix])
		print("[FAIL] %s%s" % [label, suffix])


func _make_valid_quiz(title: String, counts: Array[int]) -> QuizSet:
	var quiz := QuizSet.new()
	quiz.title = title
	for t in counts.size():
		var theme := QuizTheme.new()
		theme.name = "Тема %d" % (t + 1)
		for q in counts[t]:
			if q % 2 == 0:
				theme.questions.append(QuestionData.make_text("Вопрос %d.%d?" % [t + 1, q + 1], "Ответ %d.%d" % [t + 1, q + 1]))
			else:
				var opts: Array[String] = ["А", "Б", "В", "Г"]
				theme.questions.append(QuestionData.make_choice("Выбор %d.%d?" % [t + 1, q + 1], opts, q % 4))
		quiz.themes.append(theme)
	return quiz


func _test_constants_and_defaults() -> void:
	_check(QuizSet.MIN_THEMES == 1 and QuizSet.MAX_THEMES == 10, "QuizSet theme bounds are 1..10")
	_check(QuizSet.DEFAULT_THEMES == 5 and QuizSet.DEFAULT_QUESTIONS_PER_THEME == 5, "QuizSet defaults are 5x5")
	_check(QuizTheme.MIN_QUESTIONS == 1 and QuizTheme.MAX_QUESTIONS == 10 and QuizTheme.DEFAULT_QUESTIONS == 5, "QuizTheme bounds are 1..10, default 5")

	var blank := QuizSet.new_blank("Пустой набор")
	_check(blank.themes.size() == 5 and blank.total_questions() == 25, "new_blank() creates 5x5 draft")
	_check(blank.validate_structure().is_empty(), "new_blank() passes validate_structure()")
	_check(not blank.is_playable(), "new_blank() is not playable until filled")

	var demo := QuizSet.create_default()
	_check(demo.themes.size() == 5 and demo.total_questions() == 25 and demo.is_playable(), "create_default() remains playable 5x5")


func _test_valid_dimensions() -> void:
	var q_1x1 := _make_valid_quiz("Мини 1x1", [1])
	_check(q_1x1.validate_structure().is_empty(), "1x1 passes validate_structure()")
	_check(q_1x1.validate().is_empty() and q_1x1.is_playable(), "1x1 passes full validate() and is_playable()")
	_check(q_1x1.total_questions() == 1 and q_1x1.max_questions_per_theme() == 1, "1x1 counts are accurate")

	var counts_10x10: Array[int] = [10, 10, 10, 10, 10, 10, 10, 10, 10, 10]
	var q_10x10 := _make_valid_quiz("Макси 10x10", counts_10x10)
	_check(q_10x10.validate_structure().is_empty(), "10x10 passes validate_structure()")
	_check(q_10x10.validate().is_empty() and q_10x10.is_playable(), "10x10 passes full validate() and is_playable()")
	_check(q_10x10.total_questions() == 100 and q_10x10.max_questions_per_theme() == 10, "10x10 counts are 100 total / 10 max")

	var ragged := _make_valid_quiz("Неровный", [2, 5, 1])
	_check(ragged.validate_structure().is_empty(), "ragged 3 themes (2/5/1) passes validate_structure()")
	_check(ragged.validate().is_empty() and ragged.is_playable(), "ragged 3 themes (2/5/1) passes full validate()")
	_check(ragged.total_questions() == 8 and ragged.max_questions_per_theme() == 5, "ragged counts are 8 total / 5 max")
	_check(ragged.question_at(2, 0) != null and ragged.question_at(2, 1) == null, "ragged question_at() returns null for missing slots")


func _test_out_of_bounds_rejection() -> void:
	var zero_themes := _make_valid_quiz("Пустой", [])
	var err_0t := zero_themes.validate_structure()
	_check(not err_0t.is_empty() and err_0t[0].contains("1") and err_0t[0].contains("10"), "0 themes rejected by validate_structure() with limit message: %s" % str(err_0t))

	var counts_11t: Array[int] = [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]
	var eleven_themes := _make_valid_quiz("Слишком много тем", counts_11t)
	var err_11t := eleven_themes.validate_structure()
	_check(not err_11t.is_empty() and err_11t[0].contains("1") and err_11t[0].contains("10"), "11 themes rejected by validate_structure() with limit message: %s" % str(err_11t))

	var zero_q := _make_valid_quiz("Пустая тема", [0])
	var err_0q := zero_q.validate_structure()
	_check(not err_0q.is_empty() and err_0q[0].contains("1") and err_0q[0].contains("10"), "0 questions rejected by validate_structure() with limit message: %s" % str(err_0q))

	var eleven_q := _make_valid_quiz("Слишком много вопросов", [11])
	var err_11q := eleven_q.validate_structure()
	_check(not err_11q.is_empty() and err_11q[0].contains("1") and err_11q[0].contains("10"), "11 questions rejected by validate_structure() with limit message: %s" % str(err_11q))

	var empty_title := _make_valid_quiz("   ", [1])
	_check(not empty_title.validate_structure().is_empty(), "empty title rejected by validate_structure()")


func _test_duplicate_theme_names() -> void:
	var dup := _make_valid_quiz("Дубликаты тем", [2, 2, 2])
	dup.themes[0].name = "История"
	dup.themes[1].name = "  иСтОрИя  "
	dup.themes[2].name = "Наука"

	_check(dup.validate_structure().is_empty(), "duplicate theme names remain structurally valid for draft saves")
	var errors := dup.validate()
	_check(not errors.is_empty() and not dup.is_playable(), "duplicate theme names rejected by validate() / is_playable()")
	_check(not errors.is_empty() and errors[0].to_lower().contains("дублир"), "duplicate theme name surfaced as first error: %s" % str(errors))


func _test_scoring_and_session_progression() -> void:
	var counts_10: Array[int] = [10]
	var quiz := _make_valid_quiz("Десять строк", counts_10)
	var session := GameSession.new()
	var names: Array[String] = ["Альфа", "Бета", "Гамма"]
	session.configure(quiz, names)

	_check(session.total_questions() == 10, "session.total_questions() == 10")
	_check(is_equal_approx(session.progress_ratio(), 0.0) and not session.is_finished(), "initial progress is 0.0 and not finished")

	var expected_values: Array[int] = [100, 200, 300, 400, 500, 600, 700, 800, 900, 1000]
	var expected_scores: Array[int] = [0, 0, 0]
	var all_values_match := true
	var all_turns_match := true

	for q_idx in 10:
		var expected_team := q_idx % 3
		if session.current_team_index != expected_team:
			all_turns_match = false
		var opened := session.open_question(0, q_idx)
		if not opened or session.current_value() != expected_values[q_idx]:
			all_values_match = false
		var awarded := session.resolve_current(true)
		if awarded != expected_values[q_idx]:
			all_values_match = false
		expected_scores[expected_team] += awarded

	_check(all_values_match, "scoring scales 100..1000 across rows 0..9")
	_check(all_turns_match, "turn rotation cycles cleanly across 3 teams over 10 questions")
	_check(
		session.teams[0].score == expected_scores[0]
		and session.teams[1].score == expected_scores[1]
		and session.teams[2].score == expected_scores[2],
		"team scores match cumulative 100..1000 totals (%d, %d, %d)" % [
			session.teams[0].score,
			session.teams[1].score,
			session.teams[2].score,
		]
	)
	_check(is_equal_approx(session.progress_ratio(), 1.0) and session.is_finished(), "progress reaches 1.0 and is_finished() == true at 10/10")


func _test_ragged_session_and_missing_cells() -> void:
	var ragged := _make_valid_quiz("Неровная партия", [2, 5, 1])
	var session := GameSession.new()
	var names: Array[String] = ["Синие", "Красные"]
	session.configure(ragged, names)

	_check(session.total_questions() == 8, "ragged session total_questions() == 8")
	_check(not session.open_question(0, 2), "missing cell (0, 2) cannot be opened")
	_check(not session.open_question(2, 1), "missing cell (2, 1) cannot be opened")

	var played := 0
	for t in ragged.themes.size():
		for q in ragged.themes[t].questions.size():
			_check(session.open_question(t, q), "valid ragged cell (%d, %d) opens" % [t, q])
			session.resolve_current(played % 2 == 0)
			played += 1

	_check(played == 8 and session.answered_count() == 8 and session.is_finished(), "ragged session finishes cleanly after all 8 existing questions")


func _test_clone_deep_copy() -> void:
	var original := _make_valid_quiz("Оригинал", [2, 4, 1])
	var copy := original.clone()
	copy.title = "Копия"
	copy.themes[0].name = "Изменена"
	copy.themes[1].questions[0].text = "Другой текст"
	copy.themes[1].questions[1].options[0] = "Измененный вариант"
	copy.themes.remove_at(2)

	_check(original.title == "Оригинал", "clone preserves original title")
	_check(original.themes.size() == 3, "clone preserves original theme count")
	_check(original.themes[0].name == "Тема 1", "clone preserves original theme name")
	_check(original.themes[1].questions[0].text == "Вопрос 2.1?", "clone preserves original question text")
	_check(original.themes[1].questions[1].options[0] == "А", "clone preserves original question options")


func _test_legacy_5x5_json_roundtrip() -> void:
	var legacy_arr: Array = ["0.9.5"]
	for t in 5:
		var theme_arr: Array = ["Легаси тема %d" % (t + 1)]
		for q in 5:
			if q % 2 == 0:
				theme_arr.append({
					"type": 0,
					"text": "Старый вопрос %d.%d?" % [t + 1, q + 1],
					"answer": "Старый ответ %d.%d" % [t + 1, q + 1],
				})
			else:
				theme_arr.append({
					"type": 1,
					"text": "Старый выбор %d.%d?" % [t + 1, q + 1],
					"answer": ["Один", "Два", "Три", "Четыре"],
					"correct": q % 4,
				})
		legacy_arr.append(theme_arr)

	var legacy_json := JSON.stringify(legacy_arr)
	var parser := JSON.new()
	var err := parser.parse(legacy_json)
	var parsed: Variant = parser.data
	_check(err == OK, "legacy 5x5 JSON parses cleanly")

	var loaded := QuizSet.from_variant(parsed, "LegacyFiveByFive")
	_check(loaded.themes.size() == 5 and loaded.total_questions() == 25, "legacy 5x5 from_variant() loads 5 themes / 25 questions")
	_check(loaded.validate().is_empty() and loaded.is_playable(), "legacy 5x5 passes validate() and is_playable()")
	_check(loaded.to_dict()["schema"] == 2, "legacy 5x5 re-serializes under schema 2")


func _test_summary_pluralization() -> void:
	_check(QuizSet.format_summary(1, 1) == "1 тема · 1 вопрос", "1x1 summary pluralization")
	_check(QuizSet.format_summary(3, 8) == "3 темы · 8 вопросов", "ragged 3/8 summary pluralization")
	_check(QuizSet.format_summary(5, 25) == "5 тем · 25 вопросов", "5x5 summary pluralization")
	_check(QuizSet.format_summary(10, 100) == "10 тем · 100 вопросов", "10x10 summary pluralization")
