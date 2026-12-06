extends Node

## Integration verification for the app shell: audience stage derivation,
## host/board tools, settings application, background image and window memory.
## Autoloads are required, so it runs as a scene:
##   godot --headless --path . res://tools/verify_app.tscn
## It detaches itself from the current scene so App.goto_* can change scenes.

const PRESENTER_SCENE := "res://src/ui/presenter/presenter.tscn"
const TIMEOUT_SEC := 90.0

var _passed: int = 0
var _failed: int = 0
var _stage: Control = null
var _watchdog: Timer = null


func _ready() -> void:
	## Survive scene changes triggered through App.
	var root: Window = get_tree().root
	if get_parent() != null:
		get_parent().remove_child(self)
	root.add_child(self)

	_watchdog = Timer.new()
	_watchdog.one_shot = true
	_watchdog.wait_time = TIMEOUT_SEC
	_watchdog.timeout.connect(func() -> void:
		print("[FAIL] watchdog: suite did not finish in %.0fs" % TIMEOUT_SEC)
		get_tree().quit(2))
	add_child(_watchdog)
	_watchdog.start()

	print("=== App Integration Suite ===")
	_run()


func _check(condition: bool, label: String, detail: String = "") -> void:
	if condition:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		var suffix := "" if detail.is_empty() else " -- %s" % detail
		print("[FAIL] %s%s" % [label, suffix])


func _run() -> void:
	var saves: Node = get_node("/root/Saves")
	var no_legacy_dirs: Array[String] = []
	saves.call("set_storage_root", "user://__app_verify_%d/" % OS.get_process_id(), no_legacy_dirs, true)
	_stage = Control.new()
	_stage.size = Vector2(1280, 720)
	add_child(_stage)

	await _test_stage_derivation()
	await _test_question_controls()
	await _test_presenter_retention()
	await _test_presenter_background()
	await _test_settings_apply()
	await _test_background_image()
	await _test_window_memory()
	await _test_board_tools()
	await _test_presenter_persistence()

	_watchdog.stop()
	print("=== App Summary: %d passed, %d failed ===" % [_passed, _failed])
	get_tree().quit(0 if _failed == 0 else 1)


func _fresh_presenter() -> Node:
	var packed: PackedScene = load(PRESENTER_SCENE) as PackedScene
	var presenter: Node = packed.instantiate()
	_stage.add_child(presenter)
	return presenter


func _stage_of(presenter: Node) -> int:
	return int(presenter.get("_stage_mode"))


## The audience view must show the truth for every possible moment it is opened,
## independent of which operator screen is active.
func _test_stage_derivation() -> void:
	var state: Node = get_node("/root/GameState")
	var app: Node = get_node("/root/App")
	## StageMode order in presenter.gd: IDLE, BOARD, QUESTION, RESULTS.
	const STAGE_IDLE := 0
	const STAGE_BOARD := 1
	const STAGE_QUESTION := 2
	const STAGE_RESULTS := 3

	state.call("clear")
	var presenter: Node = _fresh_presenter()
	await get_tree().process_frame
	presenter.call("sync_from_state")
	_check(_stage_of(presenter) == STAGE_IDLE, "no session shows the idle stage")
	presenter.queue_free()
	await get_tree().process_frame

	state.call("prepare_game", QuizSet.create_default(), 2)
	var names: Array[String] = ["Альфа", "Бета"]
	state.call("begin_game", names)
	presenter = _fresh_presenter()
	await get_tree().process_frame
	presenter.call("sync_from_state")
	_check(_stage_of(presenter) == STAGE_BOARD, "fresh session shows the board")

	state.call("open_question", 0, 0)
	await get_tree().process_frame
	presenter.call("sync_from_state")
	_check(_stage_of(presenter) == STAGE_QUESTION, "open question shows the question")
	_check(not bool(presenter.get("_answer_revealed")), "answer hidden before the host reveals")

	state.call("reveal_answer")
	await get_tree().process_frame
	presenter.call("sync_from_state")
	_check(bool(presenter.get("_answer_revealed")), "revealed answer is visible after the host reveal")

	state.call("pick_choice", 0)
	await get_tree().process_frame
	## The host returning to the board is what ends the question on the TV.
	presenter.call("set_host_screen", 2)
	presenter.call("sync_from_state")
	_check(_stage_of(presenter) == STAGE_BOARD, "answered question returns to the board", str(_stage_of(presenter)))

	var session: GameSession = state.get("session")
	for theme_index in session.quiz.themes.size():
		for question_index in session.quiz.themes[theme_index].questions.size():
			if session.is_answered(theme_index, question_index):
				continue
			if session.open_question(theme_index, question_index):
				session.resolve_current(true)
	await get_tree().process_frame
	presenter.call("sync_from_state")
	_check(_stage_of(presenter) == STAGE_RESULTS, "finished game shows the results")

	presenter.queue_free()
	await get_tree().process_frame
	state.call("clear")


func _test_settings_apply() -> void:
	var app: Node = get_node("/root/App")
	app.call("set_theme_mode", "light")
	await get_tree().process_frame
	var palette: DesignPalette = app.get("current_palette") as DesignPalette
	_check(palette != null and not palette.dark, "light theme mode produces a light palette")

	app.call("set_theme_mode", "dark")
	await get_tree().process_frame
	palette = app.get("current_palette") as DesignPalette
	_check(palette != null and palette.dark, "dark theme mode produces a dark palette")

	app.call("set_panel_opacity", 5.0)
	var settings: AppSettings = app.get("settings") as AppSettings
	_check(settings.panel_opacity <= AppSettings.MAX_PANEL_OPACITY, "panel opacity is clamped by App")

	app.call("set_accent_color", Color("#57C99B"))
	_check(settings.accent_color.is_equal_approx(Color("#57C99B")), "accent colour is applied")
	app.call("set_theme_mode", "auto")


func _test_background_image() -> void:
	var app: Node = get_node("/root/App")
	var saves: Node = get_node("/root/Saves")
	var image := Image.create(64, 48, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.9, 0.6, 0.3, 1.0))
	var source := "user://__app_verify_bg.png"
	image.save_png(source)

	var result: OperationResult = app.call("set_background_image_from_path", source) as OperationResult
	_check(result != null and result.ok, "background image is accepted from a file path")
	var settings: AppSettings = app.get("settings") as AppSettings
	_check(not settings.background_image.is_empty(), "background filename is stored in settings")
	var texture: Texture2D = saves.call("load_background_texture", settings.background_image) as Texture2D
	_check(texture != null, "stored background image loads back")

	app.call("clear_background_image")
	_check((app.get("settings") as AppSettings).background_image.is_empty(), "background image can be cleared")


func _test_window_memory() -> void:
	var app: Node = get_node("/root/App")
	var settings: AppSettings = app.get("settings") as AppSettings
	settings.window_size = Vector2i(1100, 700)
	settings.window_position = Vector2i(60, 40)
	app.call("_apply_settings", true)
	await get_tree().process_frame
	if DisplayServer.get_name() == "headless":
		_check(true, "window memory skipped (headless display)")
		return
	var window := get_window()
	_check(window.size == Vector2i(1100, 700), "window size is restored from settings", str(window.size))


func _test_board_tools() -> void:
	var state: Node = get_node("/root/GameState")
	state.call("clear")
	var quiz: QuizSet = QuizSet.new_blank("Инструменты")
	quiz.themes.resize(2)
	for theme_index in quiz.themes.size():
		var theme: QuizTheme = quiz.themes[theme_index]
		theme.name = "Тема %d" % (theme_index + 1)
		theme.questions.clear()
		for question_index in 2:
			theme.questions.append(
				QuestionData.make_choice("Вопрос %d" % (question_index + 1), ["А", "Б", "В", "Г"], 0)
			)
	state.call("prepare_game", quiz, 2)
	var names: Array[String] = ["Один", "Два"]
	state.call("begin_game", names)

	state.call("open_question", 0, 0)
	var awarded: int = int(state.call("resolve_answer", true))
	_check(awarded > 0, "a correct answer awards points", str(awarded))
	var session: GameSession = state.get("session")
	var answered_before: int = session.answered_count()
	_check(bool(state.call("undo_last_resolution")), "undo is available right after a resolution")
	_check(session.answered_count() == answered_before - 1, "undo reopens the cell")

	_check(bool(state.call("adjust_team_score", 0, 100)), "host can adjust a team score")
	var adjusted: int = session.teams[0].score
	_check(adjusted == 100, "score adjustment applied", str(adjusted))

	var ended: Array[bool] = [false]
	state.connect("game_ended", func() -> void: ended[0] = true)
	state.call("end_game_early")
	_check(ended[0], "early finish emits game_ended")
	state.call("clear")


func _test_navigation() -> void:
	var app: Node = get_node("/root/App")
	var state: Node = get_node("/root/GameState")
	state.call("clear")
	state.call("prepare_game", QuizSet.create_default(), 2)
	var names: Array[String] = ["Альфа", "Бета"]
	state.call("begin_game", names)

	app.call("goto_board")
	for _frame in 4:
		await get_tree().process_frame
	_check(int(app.call("get_active_screen")) == App.Screen.BOARD, "routing reaches the board")

	state.call("open_question", 0, 0)
	app.call("goto_question")
	for _frame in 4:
		await get_tree().process_frame
	_check(int(app.call("get_active_screen")) == App.Screen.QUESTION, "routing reaches the question")

	app.call("goto_results")
	for _frame in 4:
		await get_tree().process_frame
	_check(int(app.call("get_active_screen")) == App.Screen.RESULTS, "routing reaches the results")

	app.call("goto_menu")
	for _frame in 4:
		await get_tree().process_frame
	_check(int(app.call("get_active_screen")) == App.Screen.MENU, "routing returns to the menu")
	state.call("clear")


func _test_presenter_persistence() -> void:
	var app: Node = get_node("/root/App")
	var settings: AppSettings = app.get("settings") as AppSettings
	settings.presenter_enabled = true
	var data := settings.to_dict()
	_check(not data.has("presenter_enabled"), "presenter state is never written to settings")
	var restored := AppSettings.from_variant(data)
	_check(not restored.presenter_enabled, "presenter starts closed on the next launch")
	settings.presenter_enabled = false

## The verdict button must name the row value, and the host must keep controls.
func _test_question_controls() -> void:
	var state: Node = get_node("/root/GameState")
	state.call("clear")
	state.call("prepare_game", QuizSet.create_default(), 2)
	var names: Array[String] = ["Альфа", "Бета"]
	state.call("begin_game", names)
	state.call("open_question", 0, 0)
	var packed: PackedScene = load("res://src/ui/screens/question/question_screen.tscn") as PackedScene
	var screen: Node = packed.instantiate()
	_stage.add_child(screen)
	for _frame in 3:
		await get_tree().process_frame
	var correct_button: Button = screen.get("_correct_button") as Button
	var choice_section: Control = screen.get("_choice_section") as Control
	_check(choice_section != null and choice_section.is_visible_in_tree(), "choice cards stay usable for the host")
	if correct_button != null:
		_check(correct_button.text.contains("+100"), "verdict button shows the row value", correct_button.text)
	else:
		_check(false, "verdict button exists")
	screen.queue_free()
	await get_tree().process_frame
	state.call("clear")


## A resolved choice must stay on the audience screen until the host moves on.
func _test_presenter_retention() -> void:
	var state: Node = get_node("/root/GameState")
	var enum_script: Script = load("res://src/ui/presenter/presenter.gd")
	state.call("clear")
	state.call("prepare_game", QuizSet.create_default(), 2)
	var names: Array[String] = ["Альфа", "Бета"]
	state.call("begin_game", names)
	state.call("open_question", 0, 0)
	var presenter: Node = _fresh_presenter()
	await get_tree().process_frame
	presenter.call("set_host_screen", 3)
	presenter.call("sync_from_state")
	state.call("pick_choice", 0)
	await get_tree().process_frame
	presenter.call("sync_from_state")
	_check(_stage_of(presenter) == 2, "resolved question stays visible on the audience screen", str(_stage_of(presenter)))
	presenter.queue_free()
	await get_tree().process_frame
	state.call("clear")


## The audience screen must mirror the operator's custom background.
func _test_presenter_background() -> void:
	var presenter: Node = _fresh_presenter()
	await get_tree().process_frame
	var image := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.4, 0.6, 0.9, 1.0))
	var texture := ImageTexture.create_from_image(image)
	presenter.call("set_background", texture, 0.6)
	var bg: TextureRect = presenter.get("_bg_image") as TextureRect
	var dim: ColorRect = presenter.get("_bg_dim") as ColorRect
	_check(bg != null and bg.visible and bg.texture == texture, "audience background image is shown")
	_check(dim != null and dim.visible and dim.color.a >= 0.5, "audience background has a readable scrim")
	presenter.queue_free()
	await get_tree().process_frame
