extends SceneTree

## End-to-end flow checks that the per-area suites do not cover:
##  - a whole 10x10 game played to the end (scoring, turn rotation, finish)
##  - settings round-trip for appearance and window memory
##  - the presenter auto-open decision
## Pure core + static service API: no autoloads, no display required.
## Run with:
##   godot --headless --path . --script res://tools/verify_flows.gd

var _passed: int = 0
var _failed: int = 0


func _initialize() -> void:
	print("=== Flow Verification Suite ===")
	_test_full_10x10_game()
	_test_wrong_answer_steals_nothing()
	_test_settings_roundtrip()
	_test_presenter_decision()
	_test_presenter_not_persisted()

	print("=== Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(condition: bool, label: String, detail: String = "") -> void:
	if condition:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		var suffix := "" if detail.is_empty() else " -- %s" % detail
		print("[FAIL] %s%s" % [label, suffix])


func _make_quiz(theme_count: int, question_count: int) -> QuizSet:
	var quiz := QuizSet.new()
	quiz.title = "Поток"
	for theme_index in theme_count:
		var theme := QuizTheme.new()
		theme.name = "Тема %d" % (theme_index + 1)
		for question_index in question_count:
			var question := QuestionData.make_choice(
				"Вопрос %d-%d" % [theme_index + 1, question_index + 1],
				["А", "Б", "В", "Г"],
				0
			)
			theme.questions.append(question)
		quiz.themes.append(theme)
	return quiz


func _test_full_10x10_game() -> void:
	var quiz := _make_quiz(10, 10)
	var session := GameSession.new()
	session.configure(quiz, ["Альфа", "Бета", "Гамма"])
	_check(session.total_questions() == 100, "10x10 session exposes 100 questions")

	var expected_total := 0
	var opened := 0
	for theme_index in 10:
		for question_index in 10:
			if not session.open_question(theme_index, question_index):
				_check(false, "could not open %d-%d" % [theme_index, question_index])
				return
			opened += 1
			var correct := question_index % 2 == 0
			if correct:
				expected_total += session.current_value()
			session.resolve_current(correct)

	_check(opened == 100, "opened every cell exactly once", str(opened))
	_check(session.answered_count() == 100, "all 100 cells answered", str(session.answered_count()))
	_check(session.is_finished(), "session reports finished")

	var awarded := 0
	for team in session.teams:
		awarded += team.score
	_check(awarded == expected_total, "awarded points equal the sum of played values",
		"%d vs %d" % [awarded, expected_total])

	var ranks := session.ranked_teams()
	_check(ranks.size() == 3, "ranking lists every team")
	var descending := true
	for index in range(1, ranks.size()):
		if ranks[index].score > ranks[index - 1].score:
			descending = false
	_check(descending, "ranking is ordered by score")


func _test_wrong_answer_steals_nothing() -> void:
	var quiz := _make_quiz(1, 2)
	var session := GameSession.new()
	session.configure(quiz, ["Один", "Два"])
	session.open_question(0, 0)
	var before := session.teams[0].score
	var awarded := session.resolve_current(false)
	_check(awarded == 0, "wrong answer awards nothing", str(awarded))
	_check(session.teams[0].score == before, "wrong answer leaves the score untouched")
	_check(session.teams[1].score == before, "wrong answer does not move points to another team")


func _test_settings_roundtrip() -> void:
	var settings := AppSettings.new()
	settings.theme_mode = "light"
	settings.accent_color = Color("#B7791F")
	settings.panel_opacity = 0.72
	settings.background_image = "abc123.webp"
	settings.background_dim = 0.6
	settings.ui_scale = 1.25
	settings.team_count = 4
	settings.presenter_screen = 1
	settings.presenter_fullscreen = true
	settings.presenter_scale = 1.4
	settings.window_size = Vector2i(1600, 900)
	settings.window_position = Vector2i(120, 80)
	settings.reduced_motion = true

	var restored := AppSettings.from_variant(settings.to_dict())
	_check(restored.theme_mode == "light", "theme mode survives a restart")
	_check(restored.accent_color.is_equal_approx(settings.accent_color), "accent survives a restart")
	_check(is_equal_approx(restored.panel_opacity, 0.72), "panel opacity survives a restart")
	_check(restored.background_image == "abc123.webp", "background image survives a restart")
	_check(is_equal_approx(restored.background_dim, 0.6), "background dim survives a restart")
	_check(is_equal_approx(restored.ui_scale, 1.25), "ui scale survives a restart")
	_check(restored.team_count == 4, "team count survives a restart")
	_check(restored.window_size == Vector2i(1600, 900), "window size survives a restart")
	_check(restored.window_position == Vector2i(120, 80), "window position survives a restart")
	_check(restored.presenter_screen == 1, "presenter screen preference survives a restart")
	_check(is_equal_approx(restored.presenter_scale, 1.4), "presenter scale survives a restart")
	_check(restored.reduced_motion, "reduced motion survives a restart")

	var clamped := AppSettings.from_variant({
		"panel_opacity": 5.0,
		"background_dim": -3.0,
		"ui_scale": 99.0,
		"presenter_scale": 42.0,
	})
	_check(clamped.panel_opacity <= 1.0, "panel opacity is clamped on load")
	_check(clamped.background_dim >= 0.0, "background dim is clamped on load")
	_check(clamped.ui_scale <= AppSettings.MAX_UI_SCALE, "ui scale is clamped on load")
	_check(clamped.presenter_scale <= AppSettings.MAX_PRESENTER_SCALE, "presenter scale is clamped on load")


func _test_presenter_decision() -> void:
	_check(PresentationService.should_auto_open(2, true), "presenter opens with two screens during a game")
	_check(not PresentationService.should_auto_open(1, true), "presenter stays closed on a single screen")
	_check(not PresentationService.should_auto_open(2, false), "presenter stays closed in the menu")
	_check(not PresentationService.should_auto_open(0, true), "presenter tolerates a zero-screen headless run")


func _test_presenter_not_persisted() -> void:
	var settings := AppSettings.new()
	settings.presenter_enabled = true
	var data := settings.to_dict()
	_check(not data.has("presenter_enabled"), "presenter on/off is not written to settings")
	_check(not data.has("presenter_auto"), "presenter auto flag is not written to settings")
	_check(AppSettings.from_variant(data).presenter_enabled == false, "presenter starts closed after a restart")
