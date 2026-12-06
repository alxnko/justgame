extends Control

## Automated headless UI smoke harness for justgame.
## Launch as a scene so project autoloads (Saves, GameState, App) are active:
##   godot --headless --path <worktree> res://tools/ui_smoke.tscn
##
## Uses runtime introspection (/root autoloads, App.SCENES, SceneState, live tree)
## instead of hardcoded node paths, and avoids bare autoload identifiers so
## `--check-only --script res://tools/ui_smoke.gd` also exits cleanly.

## Unique per process: every git worktree shares the same Godot user:// directory, so
## a fixed root lets parallel agents delete each other's fixtures mid-run.
var STORAGE_ROOT: String = "user://__ui_smoke_%d/" % OS.get_process_id()
const VIEWPORT_SIZES: Array[Vector2i] = [
	Vector2i(960, 540),
	Vector2i(1280, 720),
	Vector2i(1920, 1080),
]
const SETTLE_FRAMES := 3
const SIZE_EPSILON := 1.0
const LONG_LABEL_THRESHOLD := 24

# 79-char Russian title (within Editor TitleEdit max_length=80 and SaveStore make_id=80)
const LONG_TITLE := "Большая интеллектуальная викторина по истории науки, культуры и географии мира!"
const LONG_THEME_PREFIX := "Очень длинное название тематической категории викторины номер"
const LONG_QUESTION_TEXT := (
	"Какое выдающееся научное открытие девятнадцатого столетия, сделанное в результате "
	+ "многолетних систематических наблюдений и экспериментов, позволило объединить "
	+ "разрозненные химические элементы в единую периодическую систему и заранее "
	+ "предсказать свойства ещё не открытых на тот момент простых веществ и соединений?"
)
const LONG_ANSWER_TEXT := (
	"Периодический закон химических элементов Дмитрия Ивановича Менделеева, "
	+ "сформулированный в 1869 году и подтверждённый последующим открытием галлия, "
	+ "скандия и германия с точно предсказанными атомными массами и свойствами. "
	+ "Эта система стала фундаментом современной химии и физики атома."
)
const LONG_TEAM_NAMES: Array[String] = [
	"Исследователи Галактики",
	"Хранители Знаний Веков",
	"Академия Умных Совят 24",
	"Звёздный Экипаж Восток",
	"Мастера Быстрых Ответов",
]

var _saves: SaveStore = null
var _game_state: Node = null
var _app: Node = null
var _case_root: String = STORAGE_ROOT
var _case_counter: int = 0
var _scenes: Dictionary = {}
var _stage: Control = null

var _passed: int = 0
var _failed: int = 0
var _skipped: int = 0
var _unique_findings: Dictionary = {}
var _start_msec: int = 0


func _ready() -> void:
	_start_msec = Time.get_ticks_msec()
	_run_all.call_deferred()


func _run_all() -> void:
	print("=== justgame Headless UI Smoke Harness ===")
	print("DisplayServer: %s | Engine: %s" % [
		DisplayServer.get_name(),
		str(Engine.get_version_info().get("string", "")),
	])

	_saves = get_node_or_null("/root/Saves") as SaveStore
	_game_state = get_node_or_null("/root/GameState")
	_app = get_node_or_null("/root/App")

	if _saves == null or _game_state == null or _app == null:
		_record_fail("bootstrap/autoloads", "Autoloads missing (launch via res://tools/ui_smoke.tscn, not --script)")
		_finish()
		return

	var raw_scenes: Variant = _app.get("SCENES")
	if typeof(raw_scenes) != TYPE_DICTIONARY or (raw_scenes as Dictionary).is_empty():
		_record_fail("bootstrap/scenes", "App.SCENES dictionary unavailable")
		_finish()
		return
	_scenes = raw_scenes as Dictionary

	var app_settings: AppSettings = _app.get("settings") as AppSettings
	if app_settings != null:
		app_settings.fullscreen = false
		app_settings.ui_scale = 1.0
		get_window().content_scale_factor = 1.0

	_stage = Control.new()
	_stage.name = "SmokeStage"
	_stage.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_stage.position = Vector2.ZERO
	_stage.clip_contents = false
	add_child(_stage)

	await _probe_headless_capabilities()
	_reset_storage()

	await _run_menu_cases()
	await _run_team_setup_cases()
	await _run_board_cases()
	await _run_question_cases()
	await _run_results_cases()
	await _run_editor_cases()
	await _run_overlay_cases()

	_cleanup_storage()
	_finish()


func _probe_headless_capabilities() -> void:
	var probe_size := Vector2i(960, 540)
	DisplayServer.window_set_size(probe_size)
	await _wait_frames(2)
	var ds_size := DisplayServer.window_get_size()
	var win_size := get_window().size
	if ds_size != probe_size:
		_record_skip(
			"headless/os_window_resize",
			"DisplayServer.window_set_size(%dx%d) is a no-op under headless driver (window_get_size=%s, window.size=%s); layout cases force window.content_scale_size + explicit SmokeStage sizing instead" % [
				probe_size.x,
				probe_size.y,
				str(ds_size),
				str(win_size),
			]
		)
	if DisplayServer.get_name() == "headless":
		_record_skip(
			"headless/gpu_pixel_rendering",
			"Dummy/headless display server has no framebuffer; visual overlap/contrast/raster checks cannot run headless (geometry & container layout are verified instead)"
		)


func _finish() -> void:
	var elapsed_sec := float(Time.get_ticks_msec() - _start_msec) / 1000.0
	print("")
	print("=== Unique Layout Findings (%d) ===" % _unique_findings.size())
	for key in _unique_findings.keys():
		var entry: Dictionary = _unique_findings[key]
		var cases: PackedStringArray = entry["cases"]
		var sample: String = str(entry["sample"])
		print("  - %s (in %d cases, e.g. %s)" % [sample, cases.size(), cases[0]])
	print("=== UI Smoke Summary: %d passed, %d failed, %d skipped (%.2fs) ===" % [
		_passed,
		_failed,
		_skipped,
		elapsed_sec,
	])
	get_tree().quit(0 if _failed == 0 else 1)


# ---------------------------------------------------------------------------
# Storage & fixture helpers
# ---------------------------------------------------------------------------

func _reset_storage() -> void:
	_saves.flush_settings()
	## Deleting one shared root between cases is not reliable on Windows (open
	## handles leave files behind, and the next case then sees the previous
	## case's quiz). Give every case a unique, fresh root instead.
	_case_counter += 1
	_case_root = "%scase_%d/" % [STORAGE_ROOT, _case_counter]
	_remove_dir_recursive(_case_root)
	_saves.set_storage_root(_case_root, [], true)
	var fresh_settings: AppSettings = _saves.load_settings()
	fresh_settings.fullscreen = false
	fresh_settings.ui_scale = 1.0
	_app.set("settings", fresh_settings)
	_game_state.call("clear")


func _cleanup_storage() -> void:
	_clear_stage()
	var settings_dialog: Control = _app.get("_settings_dialog") as Control
	if settings_dialog != null and is_instance_valid(settings_dialog) and settings_dialog.visible:
		settings_dialog.call("close")
	_game_state.call("clear")
	if _saves != null and is_instance_valid(_saves):
		_saves.flush_settings()
	for index in range(_case_counter, 0, -1):
		_remove_dir_recursive("%scase_%d/" % [STORAGE_ROOT, index])
	_remove_dir_recursive(STORAGE_ROOT)


func _remove_dir_recursive(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for file_name in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	for dir_name in DirAccess.get_directories_at(path):
		_remove_dir_recursive(path.path_join(dir_name))
	DirAccess.remove_absolute(path)


func _make_quiz(
	title: String,
	counts: Array[int],
	long_content: bool = false,
	six_options: bool = false
) -> QuizSet:
	var quiz := QuizSet.new()
	quiz.title = title
	for t in counts.size():
		var theme := QuizTheme.new()
		if long_content:
			theme.name = "%s %d" % [LONG_THEME_PREFIX, t + 1]
		else:
			theme.name = "Тема %d" % (t + 1)
		for q in counts[t]:
			if six_options and t == 0 and q == 0:
				var six_opts: Array[String] = [
					"Первый вариант ответа с пояснением",
					"Второй вариант ответа с пояснением",
					"Третий правильный вариант ответа",
					"Четвёртый вариант ответа с пояснением",
					"Пятый вариант ответа с пояснением",
					"Шестой вариант ответа с пояснением",
				]
				theme.questions.append(QuestionData.make_choice(
					"Вопрос с шестью вариантами ответа для проверки сетки кнопок?",
					six_opts,
					2
				))
			elif long_content and q % 2 == 0:
				theme.questions.append(QuestionData.make_text(LONG_QUESTION_TEXT, LONG_ANSWER_TEXT))
			elif long_content:
				var long_opts: Array[String] = [
					"Первый очень длинный вариант ответа на русском языке для проверки переноса текста в кнопке",
					"Второй очень длинный вариант ответа на русском языке для проверки переноса текста в кнопке",
					"Третий очень длинный вариант ответа на русском языке для проверки переноса текста в кнопке",
					"Четвёртый очень длинный вариант ответа на русском языке для проверки переноса текста в кнопке",
				]
				theme.questions.append(QuestionData.make_choice(LONG_QUESTION_TEXT, long_opts, 1))
			elif q % 2 == 0:
				theme.questions.append(QuestionData.make_text(
					"Текстовый вопрос %d.%d?" % [t + 1, q + 1],
					"Ответ %d.%d" % [t + 1, q + 1]
				))
			else:
				var opts: Array[String] = ["Вариант А", "Вариант Б", "Вариант В", "Вариант Г"]
				theme.questions.append(QuestionData.make_choice(
					"Выбор %d.%d?" % [t + 1, q + 1],
					opts,
					q % 4
				))
		quiz.themes.append(theme)
	return quiz


func _save_and_prepare(quiz: QuizSet, team_names: Array[String]) -> bool:
	var save_res: OperationResult = _saves.save_quiz(quiz)
	if not save_res.ok:
		return false
	var loaded: QuizSet = _saves.load_quiz(quiz.id)
	if loaded == null:
		return false
	var prepared: bool = bool(_game_state.call("prepare_game", loaded, team_names.size()))
	if not prepared:
		return false
	return bool(_game_state.call("begin_game", team_names))


func _finish_current_session(tie: bool = false) -> void:
	var session: GameSession = _game_state.get("session") as GameSession
	if session == null or session.quiz == null:
		return
	var step := 0
	for t in session.quiz.themes.size():
		var theme := session.quiz.themes[t]
		for q in theme.questions.size():
			if session.is_answered(t, q):
				continue
			if not bool(_game_state.call("open_question", t, q)):
				continue
			var correct := false if tie else (step % 2 == 0)
			_game_state.call("resolve_answer", correct)
			step += 1


# ---------------------------------------------------------------------------
# Screen runners
# ---------------------------------------------------------------------------

func _screen_scene(screen_index: int) -> PackedScene:
	var raw: Variant = _scenes.get(screen_index, null)
	return raw as PackedScene


func _run_menu_cases() -> void:
	var menu_scene := _screen_scene(0) # App.Screen.MENU

	# 1. Menu with 0 quizzes
	await _run_case_across_sizes("menu/0_quizzes", menu_scene, func() -> String:
		_reset_storage()
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		var sel: OptionButton = inst.get_node_or_null("%QuizSelect") as OptionButton
		if sel == null or sel.item_count != 1:
			errs.append("expected QuizSelect.item_count == 1 (demo only), got %s" % [str(sel.item_count if sel != null else -1)])
		return errs
	)

	# 2. Menu with 1 draft (must remain hidden from menu)
	await _run_case_across_sizes("menu/1_draft", menu_scene, func() -> String:
		_reset_storage()
		var draft := QuizSet.new_blank("Незавершённый черновик")
		var res: OperationResult = _saves.save_quiz(draft)
		if not res.ok:
			return "failed saving draft: %s" % res.message
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		var sel: OptionButton = inst.get_node_or_null("%QuizSelect") as OptionButton
		if _saves.list_quizzes().size() != 1 or _saves.list_playable_quizzes().size() != 0:
			errs.append("draft filtering mismatch in Saves")
		if sel == null or sel.item_count != 1:
			errs.append("expected draft hidden in Menu (item_count == 1), got %s" % [str(sel.item_count if sel != null else -1)])
		return errs
	)

	# 3. Menu with 20 playable quizzes (including a 79-char Russian title selected)
	await _run_case_across_sizes("menu/20_quizzes", menu_scene, func() -> String:
		_reset_storage()
		var last_id := ""
		for i in 20:
			var title := LONG_TITLE if i == 19 else "Набор вопросов %02d" % (i + 1)
			var counts: Array[int] = [1]
			var q := _make_quiz(title, counts)
			var res: OperationResult = _saves.save_quiz(q)
			if not res.ok:
				return "failed saving quiz %d: %s" % [i, res.message]
			if i == 19:
				last_id = q.id
		var st: AppSettings = _app.get("settings") as AppSettings
		if st != null:
			st.last_quiz_id = last_id
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		var sel: OptionButton = inst.get_node_or_null("%QuizSelect") as OptionButton
		if sel == null or sel.item_count != 21:
			errs.append("expected QuizSelect.item_count == 21 (demo + 20), got %s" % [str(sel.item_count if sel != null else -1)])
		return errs
	)


func _run_team_setup_cases() -> void:
	var setup_scene := _screen_scene(1) # App.Screen.SETUP

	for team_count in [2, 5]:
		await _run_case_across_sizes("team_setup/%d_teams" % team_count, setup_scene, func() -> String:
			_reset_storage()
			var quiz := QuizSet.create_default()
			_saves.save_quiz(quiz)
			if not bool(_game_state.call("prepare_game", quiz, team_count)):
				return "GameState.prepare_game failed"
			return ""
		, func(inst: Control) -> Array[String]:
			var errs: Array[String] = []
			var rows: VBoxContainer = inst.get_node_or_null("%TeamRows") as VBoxContainer
			if rows == null or rows.get_child_count() != team_count:
				errs.append("expected %d team rows, got %d" % [team_count, rows.get_child_count() if rows != null else -1])
			return errs
		)

	await _run_case_across_sizes("team_setup/long_title_5_teams", setup_scene, func() -> String:
		_reset_storage()
		var counts: Array[int] = [2, 2]
		var quiz := _make_quiz(LONG_TITLE, counts, true)
		_saves.save_quiz(quiz)
		if not bool(_game_state.call("prepare_game", quiz, 5)):
			return "GameState.prepare_game failed"
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		var rows: VBoxContainer = inst.get_node_or_null("%TeamRows") as VBoxContainer
		if rows == null or rows.get_child_count() != 5:
			errs.append("expected 5 team rows")
		return errs
	)


func _run_board_cases() -> void:
	var board_scene := _screen_scene(2) # App.Screen.BOARD
	var two_teams: Array[String] = ["Альфа", "Бета"]
	var five_teams: Array[String] = LONG_TEAM_NAMES.duplicate()

	var shapes: Array[Dictionary] = [
		{"name": "1x1", "quiz": _make_quiz("Мини 1x1", [1]), "teams": two_teams, "expected_cols": 1, "expected_rows": 1, "answer_first": false},
		{"name": "5x5_default", "quiz": QuizSet.create_default(), "teams": two_teams, "expected_cols": 5, "expected_rows": 5, "answer_first": true},
		{"name": "10x10", "quiz": _make_quiz("Макси 10x10", [10, 10, 10, 10, 10, 10, 10, 10, 10, 10]), "teams": two_teams, "expected_cols": 10, "expected_rows": 10, "answer_first": false},
		{"name": "ragged_1_3_10", "quiz": _make_quiz("Неровный 1-3-10", [1, 3, 10]), "teams": two_teams, "expected_cols": 3, "expected_rows": 10, "answer_first": true},
		{"name": "long_ru_title", "quiz": _make_quiz(LONG_TITLE, [3, 3, 3], true), "teams": five_teams, "expected_cols": 3, "expected_rows": 3, "answer_first": false},
		{"name": "5_teams", "quiz": QuizSet.create_default(), "teams": five_teams, "expected_cols": 5, "expected_rows": 5, "answer_first": false},
	]

	for shape in shapes:
		var case_name: String = "board/%s" % str(shape["name"])
		var quiz_src: QuizSet = shape["quiz"] as QuizSet
		var teams: Array[String] = shape["teams"]
		var expected_cols: int = int(shape["expected_cols"])
		var expected_rows: int = int(shape["expected_rows"])
		var answer_first: bool = bool(shape["answer_first"])

		await _run_case_across_sizes(case_name, board_scene, func() -> String:
			_reset_storage()
			if not _save_and_prepare(quiz_src.clone(), teams):
				return "failed to save/prepare/begin game"
			if answer_first:
				if bool(_game_state.call("open_question", 0, 0)):
					_game_state.call("resolve_answer", true)
			return ""
		, func(inst: Control) -> Array[String]:
			var errs: Array[String] = []
			var grid: GridContainer = inst.get_node_or_null("%BoardGrid") as GridContainer
			var expected_children := expected_cols * (expected_rows + 1)
			if grid == null or grid.columns != expected_cols or grid.get_child_count() != expected_children:
				errs.append("BoardGrid expected %d cols / %d children, got %d / %d" % [
					expected_cols,
					expected_children,
					grid.columns if grid != null else -1,
					grid.get_child_count() if grid != null else -1,
				])
			var sb: HBoxContainer = inst.get_node_or_null("%Scoreboard") as HBoxContainer
			if sb == null or sb.get_child_count() != teams.size():
				errs.append("Scoreboard expected %d teams, got %d" % [teams.size(), sb.get_child_count() if sb != null else -1])
			return errs
		)

	# 6-options question on Board (invalid per QuestionData 4-option rule -> disabled "—" cell)
	await _run_case_across_sizes("board/6_options_draft_cell", board_scene, func() -> String:
		_reset_storage()
		var counts: Array[int] = [2]
		var quiz := _make_quiz("Набор с 6 вариантами", counts, false, true)
		var save_res: OperationResult = _saves.save_quiz(quiz)
		if not save_res.ok:
			return "save_quiz rejected 6-option draft: %s" % save_res.message
		if bool(_game_state.call("prepare_game", quiz, 2)):
			return "expected prepare_game to reject non-playable 6-option quiz"
		var session := GameSession.new()
		session.configure(quiz.clone(), two_teams)
		_game_state.set("session", session)
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		var grid: GridContainer = inst.get_node_or_null("%BoardGrid") as GridContainer
		if grid == null or grid.get_child_count() != 3:
			errs.append("expected 1 header + 2 question cells on 6-options board")
		else:
			var invalid_btn: Button = grid.get_child(1) as Button
			if invalid_btn == null or not invalid_btn.disabled or invalid_btn.text != "—":
				errs.append("expected 6-option invalid question cell to render disabled '—'")
		return errs
	)


func _run_question_cases() -> void:
	var question_scene := _screen_scene(3) # App.Screen.QUESTION
	var two_teams: Array[String] = ["Альфа", "Бета"]
	var five_teams: Array[String] = LONG_TEAM_NAMES.duplicate()

	# 1x1 TEXT (revealed answer state)
	await _run_case_across_sizes("question/1x1_text_revealed", question_scene, func() -> String:
		_reset_storage()
		var counts: Array[int] = [1]
		if not _save_and_prepare(_make_quiz("Мини 1x1", counts), two_teams):
			return "prepare failed"
		if not bool(_game_state.call("open_question", 0, 0)):
			return "open_question(0, 0) failed"
		return ""
	, func(inst: Control) -> Array[String]:
		var reveal: Button = inst.get_node_or_null("%RevealButton") as Button
		if reveal != null and reveal.visible:
			reveal.pressed.emit()
		return []
	, true)

	# 5x5 default CHOICE (picked feedback state)
	await _run_case_across_sizes("question/5x5_choice_picked", question_scene, func() -> String:
		_reset_storage()
		if not _save_and_prepare(QuizSet.create_default(), two_teams):
			return "prepare failed"
		if not bool(_game_state.call("open_question", 0, 0)):
			return "open_question(0, 0) failed"
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		var grid: GridContainer = inst.get_node_or_null("%AnswersGrid") as GridContainer
		if grid == null or grid.get_child_count() != 4:
			errs.append("expected 4 choice buttons, got %d" % [grid.get_child_count() if grid != null else -1])
		else:
			var press_err := _press_answer_option(grid, 0)
			if not press_err.is_empty():
				errs.append(press_err)
			var continue_btn: Button = inst.get_node_or_null("%ContinueButton") as Button
			if continue_btn == null or not continue_btn.visible:
				errs.append("picking an option did not surface the continue action")
		return errs
	, true)

	# 10x10 row 10 (+1000)
	await _run_case_across_sizes("question/10x10_row10", question_scene, func() -> String:
		_reset_storage()
		var counts: Array[int] = [10, 10, 10, 10, 10, 10, 10, 10, 10, 10]
		if not _save_and_prepare(_make_quiz("Макси 10x10", counts), two_teams):
			return "prepare failed"
		if not bool(_game_state.call("open_question", 9, 9)):
			return "open_question(9, 9) failed"
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		var val_lbl: Label = inst.get_node_or_null("%ValueLabel") as Label
		if val_lbl == null or val_lbl.text != "+1000":
			errs.append("expected ValueLabel '+1000', got '%s'" % [val_lbl.text if val_lbl != null else "<null>"])
		return errs
	)

	# Ragged 1, 3, 10 -> question (2, 9)
	await _run_case_across_sizes("question/ragged_1_3_10_row10", question_scene, func() -> String:
		_reset_storage()
		var counts: Array[int] = [1, 3, 10]
		if not _save_and_prepare(_make_quiz("Неровный 1-3-10", counts), two_teams):
			return "prepare failed"
		if not bool(_game_state.call("open_question", 2, 9)):
			return "open_question(2, 9) failed"
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		var val_lbl: Label = inst.get_node_or_null("%ValueLabel") as Label
		if val_lbl == null or val_lbl.text != "+1000":
			errs.append("expected ValueLabel '+1000'")
		return errs
	)

	# Long Russian TEXT question + revealed long Russian answer
	await _run_case_across_sizes("question/long_ru_text_revealed", question_scene, func() -> String:
		_reset_storage()
		var counts: Array[int] = [2]
		if not _save_and_prepare(_make_quiz(LONG_TITLE, counts, true), five_teams):
			return "prepare failed"
		if not bool(_game_state.call("open_question", 0, 0)):
			return "open_question(0, 0) failed"
		return ""
	, func(inst: Control) -> Array[String]:
		var reveal: Button = inst.get_node_or_null("%RevealButton") as Button
		if reveal != null and reveal.visible:
			reveal.pressed.emit()
		return []
	, true)

	# Long Russian CHOICE question with 4 long options + picked feedback
	await _run_case_across_sizes("question/long_ru_choice_picked", question_scene, func() -> String:
		_reset_storage()
		var counts: Array[int] = [2]
		if not _save_and_prepare(_make_quiz(LONG_TITLE, counts, true), five_teams):
			return "prepare failed"
		if not bool(_game_state.call("open_question", 0, 1)):
			return "open_question(0, 1) failed"
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		var grid: GridContainer = inst.get_node_or_null("%AnswersGrid") as GridContainer
		if grid == null or grid.get_child_count() != 4:
			errs.append("expected 4 long choice buttons")
		else:
			var press_err := _press_answer_option(grid, 1)
			if not press_err.is_empty():
				errs.append(press_err)
			var feedback: Label = inst.get_node_or_null("%FeedbackLabel") as Label
			if feedback == null or feedback.text.strip_edges().is_empty():
				errs.append("picking a long option produced no feedback")
		return errs
	, true)

	# 5 teams question
	await _run_case_across_sizes("question/5_teams", question_scene, func() -> String:
		_reset_storage()
		if not _save_and_prepare(QuizSet.create_default(), five_teams):
			return "prepare failed"
		if not bool(_game_state.call("open_question", 1, 2)):
			return "open_question(1, 2) failed"
		return ""
	, func(_inst: Control) -> Array[String]:
		return []
	)

	# 6 options question: verify QuestionData/GameSession rejects 6 options via open_question(),
	# then smoke QuestionScreen's dynamic 6-button grid layout directly.
	await _run_case_across_sizes("question/6_options", question_scene, func() -> String:
		_reset_storage()
		var counts: Array[int] = [1]
		var quiz := _make_quiz("Набор с 6 вариантами", counts, false, true)
		_saves.save_quiz(quiz)
		var session := GameSession.new()
		session.configure(quiz.clone(), two_teams)
		if session.open_question(0, 0):
			return "expected GameSession.open_question to reject 6-option question (QuestionData enforces 4)"
		session.current_theme_index = 0
		session.current_question_index = 0
		_game_state.set("session", session)
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		var grid: GridContainer = inst.get_node_or_null("%AnswersGrid") as GridContainer
		if grid == null or grid.get_child_count() != 6:
			errs.append("expected QuestionScreen AnswersGrid to render 6 option buttons, got %d" % [grid.get_child_count() if grid != null else -1])
		return errs
	)


func _run_results_cases() -> void:
	var results_scene := _screen_scene(4) # App.Screen.RESULTS
	var two_teams: Array[String] = ["Альфа", "Бета"]
	var five_teams: Array[String] = LONG_TEAM_NAMES.duplicate()

	var shapes: Array[Dictionary] = [
		{"name": "1x1", "quiz": _make_quiz("Мини 1x1", [1]), "teams": two_teams, "tie": false},
		{"name": "5x5_default", "quiz": QuizSet.create_default(), "teams": two_teams, "tie": false},
		{"name": "10x10", "quiz": _make_quiz("Макси 10x10", [10, 10, 10, 10, 10, 10, 10, 10, 10, 10]), "teams": two_teams, "tie": false},
		{"name": "ragged_1_3_10", "quiz": _make_quiz("Неровный 1-3-10", [1, 3, 10]), "teams": two_teams, "tie": false},
		{"name": "long_ru_title", "quiz": _make_quiz(LONG_TITLE, [2, 2], true), "teams": five_teams, "tie": false},
		{"name": "5_teams", "quiz": QuizSet.create_default(), "teams": five_teams, "tie": false},
		{"name": "tied_scores", "quiz": _make_quiz("Ничейная игра", [2, 2]), "teams": five_teams, "tie": true},
	]

	for shape in shapes:
		var case_name: String = "results/%s" % str(shape["name"])
		var quiz_src: QuizSet = shape["quiz"] as QuizSet
		var teams: Array[String] = shape["teams"]
		var is_tie: bool = bool(shape["tie"])

		await _run_case_across_sizes(case_name, results_scene, func() -> String:
			_reset_storage()
			if not _save_and_prepare(quiz_src.clone(), teams):
				return "failed to prepare session"
			_finish_current_session(is_tie)
			return ""
		, func(inst: Control) -> Array[String]:
			var errs: Array[String] = []
			var rows: VBoxContainer = inst.get_node_or_null("%ResultRows") as VBoxContainer
			if rows == null or rows.get_child_count() != teams.size():
				errs.append("expected %d ResultRow children, got %d" % [teams.size(), rows.get_child_count() if rows != null else -1])
			if is_tie:
				var wt: Label = inst.get_node_or_null("%WinnerTitle") as Label
				if wt == null or wt.text != "Ничья":
					errs.append("expected WinnerTitle == 'Ничья' on tie, got '%s'" % [wt.text if wt != null else "<null>"])
			return errs
		)

	# Results with 1 team (GameSession.configure clamps to MIN_TEAMS = 2, so slice teams to 1
	# to explicitly smoke Results' 1-team edge path).
	await _run_case_across_sizes("results/1_team", results_scene, func() -> String:
		_reset_storage()
		var counts: Array[int] = [1]
		var quiz := _make_quiz("Одиночная игра", counts)
		var solo_names: Array[String] = ["Единственная команда"]
		if not _save_and_prepare(quiz, solo_names):
			return "prepare failed"
		var session: GameSession = _game_state.get("session") as GameSession
		session.teams.resize(1)
		_finish_current_session(false)
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		var rows: VBoxContainer = inst.get_node_or_null("%ResultRows") as VBoxContainer
		if rows == null or rows.get_child_count() != 1:
			errs.append("expected 1 ResultRow for 1-team case, got %d" % [rows.get_child_count() if rows != null else -1])
		var wt: Label = inst.get_node_or_null("%WinnerTitle") as Label
		if wt == null or wt.text != "Единственная команда":
			errs.append("expected WinnerTitle == 'Единственная команда', got '%s'" % [wt.text if wt != null else "<null>"])
		return errs
	)


func _run_editor_cases() -> void:
	var editor_scene := _screen_scene(5) # App.Screen.EDITOR

	# Editor opening a draft
	await _run_case_across_sizes("editor/open_draft", editor_scene, func() -> String:
		_reset_storage()
		var draft := QuizSet.new_blank("Черновик редактора")
		var res: OperationResult = _saves.save_quiz(draft)
		if not res.ok:
			return "save draft failed: %s" % res.message
		var st: AppSettings = _app.get("settings") as AppSettings
		if st != null:
			st.last_quiz_id = draft.id
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		var status: Label = inst.get_node_or_null("%StatusLabel") as Label
		if status == null or status.text != "Черновик":
			errs.append("expected StatusLabel == 'Черновик', got '%s'" % [status.text if status != null else "<null>"])
		return errs
	)

	# Editor opening a playable 5x5 quiz
	await _run_case_across_sizes("editor/open_playable_5x5", editor_scene, func() -> String:
		_reset_storage()
		var playable := QuizSet.create_default()
		playable.title = "Готовый набор 5x5"
		var res: OperationResult = _saves.save_quiz(playable)
		if not res.ok:
			return "save playable failed: %s" % res.message
		var st: AppSettings = _app.get("settings") as AppSettings
		if st != null:
			st.last_quiz_id = playable.id
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		var status: Label = inst.get_node_or_null("%StatusLabel") as Label
		if status == null or status.text != "Готов к игре":
			errs.append("expected StatusLabel == 'Готов к игре', got '%s'" % [status.text if status != null else "<null>"])
		return errs
	)

	# Editor opening a 10x10 quiz with long Russian title & content
	var big_quiz: QuizSet = null
	await _run_case_across_sizes("editor/open_10x10_long_ru", editor_scene, func() -> String:
		_reset_storage()
		var counts: Array[int] = [10, 10, 10, 10, 10, 10, 10, 10, 10, 10]
		big_quiz = _make_quiz(LONG_TITLE, counts, true)
		var res: OperationResult = _saves.save_quiz(big_quiz)
		if not res.ok:
			return "save 10x10 failed: %s" % res.message
		var st: AppSettings = _app.get("settings") as AppSettings
		if st != null:
			st.last_quiz_id = big_quiz.id
		return ""
	, func(inst: Control) -> Array[String]:
		var errs: Array[String] = []
		## Do not trust list ordering for "which quiz opened": a tie in the
		## quiz list can surface the demo set instead of the prepared one.
		if big_quiz != null:
			inst.call("load_quiz", big_quiz, big_quiz.id)
		var tabs: TabContainer = inst.get_node_or_null("%ThemeTabs") as TabContainer
		if tabs == null or tabs.get_tab_count() != 10:
			errs.append("expected 10 theme tabs in Editor, got %d" % [tabs.get_tab_count() if tabs != null else -1])
		return errs
	)


func _run_overlay_cases() -> void:
	# Settings dialog: smoke both standalone layout across sizes AND App.open_settings() wiring.
	var settings_scene: PackedScene = _app.get("SETTINGS_DIALOG_SCENE") as PackedScene
	if settings_scene != null:
		await _run_case_across_sizes("dialog/settings_dialog", settings_scene, func() -> String:
			_reset_storage()
			return ""
		, func(inst: Control) -> Array[String]:
			inst.call("open")
			return []
		, true)

	_app.call("open_settings")
	await _wait_frames(2)
	var live_settings: Control = _app.get("_settings_dialog") as Control
	if live_settings != null and live_settings.visible:
		live_settings.call("close")
		_record_pass("dialog/app_open_settings_wiring")
	else:
		_record_fail("dialog/app_open_settings_wiring", "App.open_settings() did not open SettingsDialog")

	# Toast component with realistic long save message (e.g. saving an 80-char draft in Editor)
	var toast_scene: PackedScene = _app.get("TOAST_SCENE") as PackedScene
	if toast_scene != null:
		await _run_case_across_sizes("component/toast_long_message", toast_scene, func() -> String:
			_reset_storage()
			return ""
		, func(inst: Control) -> Array[String]:
			inst.call("show_message", "Набор «%s» сохранён как черновик" % LONG_TITLE, AppToast.Kind.INFO)
			return []
		, true)


# ---------------------------------------------------------------------------
# Core case runner & layout assertions
# ---------------------------------------------------------------------------

## Options are ChoiceCards in the restyled question screen, not plain Buttons.
## Pressing through the card keeps the pick path genuinely exercised; treating a
## card as a null Button would silently skip it and let a broken screen pass.
func _press_answer_option(grid: GridContainer, index: int) -> String:
	if index < 0 or index >= grid.get_child_count():
		return "no option at index %d" % index
	var node: Node = grid.get_child(index)
	if node is ChoiceCard:
		var card: ChoiceCard = node as ChoiceCard
		var hit: Button = card.get_hit_button()
		if hit == null:
			return "choice card %d has no hit button" % index
		hit.pressed.emit()
		return ""
	var button: Button = node as Button
	if button == null:
		return "option %d is neither a Button nor a ChoiceCard" % index
	button.pressed.emit()
	return ""


func _run_case_across_sizes(
	case_name: String,
	packed_scene: PackedScene,
	setup_fn: Callable,
	post_mount_fn: Callable = Callable(),
	wait_after_post_mount: bool = false
) -> void:
	if packed_scene == null:
		_record_fail(case_name, "PackedScene is null")
		return

	var unique_names := _extract_unique_names(packed_scene)

	for target_size in VIEWPORT_SIZES:
		var label := "%s @ %dx%d" % [case_name, target_size.x, target_size.y]
		_clear_stage()

		var setup_err: String = str(setup_fn.call())
		if not setup_err.is_empty():
			_record_fail(label, "setup failed: %s" % setup_err)
			continue

		await _apply_viewport_size(target_size)

		var raw_instance: Variant = packed_scene.instantiate()
		var inst: Control = raw_instance as Control
		if inst == null:
			_record_fail(label, "scene did not instantiate as Control")
			continue

		_stage.add_child(inst)
		inst.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_force_layout_pass(_stage)
		await _wait_frames(SETTLE_FRAMES)

		var errors: Array[String] = []

		# 1. Verify no unexpected redirect occurred during _ready()
		if bool(_app.get("_transitioning")):
			errors.append("screen triggered unexpected App.goto() redirect during _ready()")

		# 2. Optional post-mount assertions / interactions
		if post_mount_fn.is_valid():
			var post_errs: Variant = post_mount_fn.call(inst)
			if typeof(post_errs) == TYPE_ARRAY:
				for item in post_errs:
					errors.append(str(item))
			if wait_after_post_mount:
				_force_layout_pass(_stage)
				await _wait_frames(SETTLE_FRAMES)

		# 3. Verify all scene %UniqueName nodes (and live sub-component unique names) resolve
		for uname in unique_names:
			var resolved: Node = inst.get_node_or_null("%" + uname)
			if resolved == null:
				errors.append("missing %%UniqueName node: %%%s" % uname)
		errors.append_array(_verify_live_unique_names(inst))

		# 4. Layout assertions: zero-size, width overflow, vertical overflow, label wrapping
		var layout_errors := _inspect_layout(inst, target_size)
		errors.append_array(layout_errors)

		if errors.is_empty():
			_record_pass(label)
		else:
			var detail := "; ".join(errors)
			_record_fail(label, detail)
			for err in errors:
				_record_finding(label, err)

		_clear_stage()
		await get_tree().process_frame


func _clear_stage() -> void:
	if _stage == null:
		return
	for child in _stage.get_children():
		_stage.remove_child(child)
		child.queue_free()


func _apply_viewport_size(target_size: Vector2i) -> void:
	DisplayServer.window_set_size(target_size)
	var window := get_window()
	window.size = target_size
	window.content_scale_size = target_size

	_stage.position = Vector2.ZERO
	_stage.custom_minimum_size = Vector2(target_size)
	_stage.size = Vector2(target_size)
	await _wait_frames(2)


func _force_layout_pass(root_node: Node) -> void:
	var stack: Array[Node] = [root_node]
	var ordered: Array[Control] = []
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current is Window and current != get_window():
			continue
		if current is Control:
			ordered.append(current as Control)
		for child in current.get_children():
			stack.append(child)

	# Bottom-up minimum size refresh, then top-down container sort.
	for i in range(ordered.size() - 1, -1, -1):
		var ctrl := ordered[i]
		ctrl.update_minimum_size()
		if ctrl is Container:
			(ctrl as Container).queue_sort()
	for ctrl in ordered:
		ctrl.notification(Control.NOTIFICATION_RESIZED)


func _wait_frames(count: int) -> void:
	for _i in count:
		await get_tree().process_frame


func _extract_unique_names(packed_scene: PackedScene) -> Array[String]:
	var names: Array[String] = []
	var state: SceneState = packed_scene.get_state()
	if state == null:
		return names
	for node_idx in state.get_node_count():
		var prop_count := state.get_node_property_count(node_idx)
		for prop_idx in prop_count:
			if state.get_node_property_name(node_idx, prop_idx) == &"unique_name_in_owner":
				var val: Variant = state.get_node_property_value(node_idx, prop_idx)
				if typeof(val) == TYPE_BOOL and bool(val):
					names.append(String(state.get_node_name(node_idx)))
				break
	return names


func _verify_live_unique_names(root_node: Node) -> Array[String]:
	var errors: Array[String] = []
	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is Window and node != get_window():
			continue
		if node != root_node and node.unique_name_in_owner and node.owner != null:
			var resolved: Node = node.owner.get_node_or_null("%" + String(node.name))
			if resolved != node:
				errors.append("unresolved sub-component %%UniqueName %%%s under %s" % [
					String(node.name),
					_rel_path(root_node, node.owner),
				])
		for child in node.get_children():
			stack.append(child)
	return errors


func _inspect_layout(screen_root: Control, target_size: Vector2i) -> Array[String]:
	var errors: Array[String] = []
	var vp_w := float(target_size.x)
	var vp_h := float(target_size.y)
	var root_pos := screen_root.global_position

	var controls: Array[Control] = []
	_collect_visible_controls(screen_root, controls)

	for ctrl in controls:
		var rel_path := _rel_path(screen_root, ctrl)
		var sz := ctrl.size

		# 1. Zero-size check for required Controls
		if _is_required_control(ctrl):
			if sz.x <= 0.0 or sz.y <= 0.0:
				errors.append("zero-size Control %s (%s) size=%s" % [rel_path, ctrl.get_class(), str(sz)])

		# 2. Viewport width overflow check (skip descendants of horizontally-scrollable ScrollContainer)
		var in_h_scroll := _has_scroll_ancestor(ctrl, screen_root, true, false)
		if not in_h_scroll:
			var rel_left := ctrl.global_position.x - root_pos.x
			var rel_right := rel_left + sz.x
			if sz.x > vp_w + SIZE_EPSILON or rel_left < -SIZE_EPSILON or rel_right > vp_w + SIZE_EPSILON:
				errors.append("width-overflow %s (%s) size=(%.1f, %.1f) x=[%.1f..%.1f] > viewport_w=%.0f" % [
					rel_path,
					ctrl.get_class(),
					sz.x,
					sz.y,
					rel_left,
					rel_right,
					vp_w,
				])

		# 3. Viewport height overflow check (skip descendants of vertically-scrollable ScrollContainer)
		var in_v_scroll := _has_scroll_ancestor(ctrl, screen_root, false, true)
		if not in_v_scroll:
			var rel_top := ctrl.global_position.y - root_pos.y
			var rel_bottom := rel_top + sz.y
			if sz.y > vp_h + SIZE_EPSILON or rel_top < -SIZE_EPSILON or rel_bottom > vp_h + SIZE_EPSILON:
				errors.append("height-overflow %s (%s) size=(%.1f, %.1f) y=[%.1f..%.1f] > viewport_h=%.0f" % [
					rel_path,
					ctrl.get_class(),
					sz.x,
					sz.y,
					rel_top,
					rel_bottom,
					vp_h,
				])

		# 4. Text label autowrap / scroll protection check
		if ctrl is Label:
			var lbl := ctrl as Label
			var txt := lbl.text.strip_edges()
			var is_long_or_crowded := (
				txt.length() > LONG_LABEL_THRESHOLD
				or txt.contains("\n")
				or lbl.get_minimum_size().x > sz.x + SIZE_EPSILON
			)
			if not txt.is_empty() and is_long_or_crowded:
				var wraps := lbl.autowrap_mode != TextServer.AUTOWRAP_OFF
				var under_any_scroll := _has_scroll_ancestor(lbl, screen_root, false, false)
				var trims_or_clips := lbl.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING or lbl.clip_text
				if not wraps and not under_any_scroll and not trims_or_clips:
					errors.append("unwrapped-label %s text_len=%d size=(%.1f, %.1f) min_x=%.1f (no autowrap, no scroll ancestor, no trim)" % [
						rel_path,
						txt.length(),
						sz.x,
						sz.y,
						lbl.get_minimum_size().x,
					])

	return errors


func _collect_visible_controls(node: Node, out: Array[Control]) -> void:
	if node is Window and node != get_window():
		return
	if node is Control:
		var ctrl := node as Control
		if not ctrl.is_visible_in_tree():
			return
		out.append(ctrl)
	for child in node.get_children():
		_collect_visible_controls(child, out)


func _is_required_control(ctrl: Control) -> bool:
	# Plain Control spacers (no script, no children) may legitimately shrink to 0 width/height.
	if ctrl.get_class() == "Control" and ctrl.get_script() == null and ctrl.get_child_count() == 0:
		return false
	# Empty Labels (e.g. blank subtitle) may have 0 width.
	if ctrl is Label and (ctrl as Label).text.strip_edges().is_empty():
		return false
	# Containers with zero visible Control children naturally collapse to 0.
	if ctrl is Container:
		var has_visible_child := false
		for child in ctrl.get_children():
			if child is Control and (child as Control).is_visible_in_tree():
				has_visible_child = true
				break
		if not has_visible_child:
			return false
	return true


func _has_scroll_ancestor(
	node: Node,
	stop_at: Node,
	require_h_scroll: bool,
	require_v_scroll: bool
) -> bool:
	var current: Node = node.get_parent()
	while current != null:
		if current is ScrollContainer:
			var sc := current as ScrollContainer
			var h_ok := (not require_h_scroll) or (sc.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED)
			var v_ok := (not require_v_scroll) or (sc.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED)
			if h_ok and v_ok:
				return true
		if current == stop_at:
			break
		current = current.get_parent()
	return false


func _rel_path(root_node: Node, node: Node) -> String:
	if node == root_node:
		return root_node.name
	return "%s/%s" % [root_node.name, str(root_node.get_path_to(node))]


func _record_finding(case_label: String, err: String) -> void:
	# Normalize key by error kind + node path so duplicate reports across cases group cleanly.
	var parts := err.split(" ")
	var key := err
	if parts.size() >= 2:
		key = "%s %s" % [parts[0], parts[1]]
	if not _unique_findings.has(key):
		var cases := PackedStringArray()
		cases.append(case_label)
		_unique_findings[key] = {"sample": err, "cases": cases}
	else:
		var entry: Dictionary = _unique_findings[key]
		var cases: PackedStringArray = entry["cases"]
		cases.append(case_label)
		entry["cases"] = cases


func _record_pass(label: String) -> void:
	_passed += 1
	print("[PASS] %s" % label)


func _record_fail(label: String, detail: String) -> void:
	_failed += 1
	print("[FAIL] %s -- %s" % [label, detail])


func _record_skip(label: String, reason: String) -> void:
	_skipped += 1
	print("[SKIP] %s -- %s" % [label, reason])
