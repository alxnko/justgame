extends SceneTree

## Headless performance benchmark suite for justgame.
## Measures baseline timings across Theme, QuizSet, SaveStore, RichText,
## GameSession, Scene/Node instantiation, and headless startup.
##
## Run with:
##   godot --headless --path . --script res://tools/bench_perf.gd

const QuizSetScript := preload("res://src/core/quiz_set.gd")
const QuizThemeScript := preload("res://src/core/quiz_theme.gd")
const QuestionDataScript := preload("res://src/core/question_data.gd")
const GameSessionScript := preload("res://src/core/game_session.gd")
const AppSettingsScript := preload("res://src/core/app_settings.gd")
const RichTextScript := preload("res://src/core/rich_text.gd")
const SaveStoreScript := preload("res://src/services/save_store.gd")
const BuildThemeScript := preload("res://tools/build_theme.gd")

const THEME_PATH := "res://src/ui/theme/ui_theme.tres"
const BOARD_SCENE_PATH := "res://src/ui/screens/board/board.tscn"
const QUESTION_SCENE_PATH := "res://src/ui/screens/question/question_screen.tscn"
const TEAM_SCORE_ROW_PATH := "res://src/ui/components/team_score_row.tscn"
var BENCH_ROOT: String = "user://__bench_%d" % OS.get_process_id()

var _rows: Array[Dictionary] = []
var _failures: int = 0


func _initialize() -> void:
	_run_all()


func _run_all() -> void:
	_print_machine_info()

	_bench_theme()
	_bench_quiz_set()
	await _bench_save_store()
	_bench_rich_text()
	_bench_session()
	_bench_node_tree()
	_bench_startup()

	_print_summary_table()
	quit(0 if _failures == 0 else 1)


func _print_machine_info() -> void:
	var ver: Dictionary = Engine.get_version_info()
	var ver_str: String = str(ver.get("string", "%s.%s.%s" % [
		str(ver.get("major", "?")),
		str(ver.get("minor", "?")),
		str(ver.get("patch", "?")),
	]))
	print("=== justgame Performance Benchmark ===")
	print("OS:      %s (%s)" % [OS.get_name(), OS.get_version()])
	print("Godot:   %s" % ver_str)
	print("CPU:     %s (%d logical cores)" % [OS.get_processor_name(), OS.get_processor_count()])
	print("Display: %s" % DisplayServer.get_name())
	print("")


func _record_ok(section: String, bench_name: String, samples_usec: PackedFloat64Array, notes: String = "") -> void:
	if samples_usec.is_empty():
		_record_fail(section, bench_name, "no timing samples recorded")
		return
	var sorted: Array[float] = []
	var total_us: float = 0.0
	for v in samples_usec:
		sorted.append(v)
		total_us += v
	sorted.sort()
	var count: int = sorted.size()
	var mid: int = count / 2
	var median_us: float = sorted[mid] if count % 2 == 1 else (sorted[mid - 1] + sorted[mid]) * 0.5
	var mean_us: float = total_us / float(count)
	var min_us: float = sorted[0]
	var max_us: float = sorted[count - 1]
	_rows.append({
		"section": section,
		"name": bench_name,
		"status": "OK",
		"iters": count,
		"median_ms": median_us / 1000.0,
		"mean_ms": mean_us / 1000.0,
		"min_ms": min_us / 1000.0,
		"max_ms": max_us / 1000.0,
		"notes": notes,
	})


func _record_skip(section: String, bench_name: String, reason: String) -> void:
	_rows.append({
		"section": section,
		"name": bench_name,
		"status": "SKIP",
		"iters": 0,
		"median_ms": 0.0,
		"mean_ms": 0.0,
		"min_ms": 0.0,
		"max_ms": 0.0,
		"notes": reason,
	})


func _record_fail(section: String, bench_name: String, reason: String) -> void:
	_failures += 1
	push_error("[BENCH FAIL] %s / %s: %s" % [section, bench_name, reason])
	_rows.append({
		"section": section,
		"name": bench_name,
		"status": "FAIL",
		"iters": 0,
		"median_ms": 0.0,
		"mean_ms": 0.0,
		"min_ms": 0.0,
		"max_ms": 0.0,
		"notes": reason,
	})


func _measure_sync(section: String, bench_name: String, iters: int, warmup: int, fn: Callable, notes: String = "") -> void:
	for _w in warmup:
		fn.call()
	var samples := PackedFloat64Array()
	samples.resize(iters)
	for i in iters:
		var t0: int = Time.get_ticks_usec()
		fn.call()
		var t1: int = Time.get_ticks_usec()
		samples[i] = float(t1 - t0)
	_record_ok(section, bench_name, samples, notes)


func _make_10x10_quiz(title: String = "Большой набор 10x10", with_images_every_field: bool = false) -> QuizSet:
	var quiz: QuizSet = QuizSetScript.new()
	quiz.title = title
	quiz.version = QuizSetScript.CURRENT_CONTENT_VERSION
	for t in QuizSetScript.MAX_THEMES:
		var theme: QuizTheme = QuizThemeScript.new()
		theme.name = "Тема %d: Категория вопросов" % (t + 1)
		for q in QuizThemeScript.MAX_QUESTIONS:
			var img_q: String = " [[img:q_%02d_%02d.webp]]" % [t, q] if with_images_every_field else ""
			var img_a: String = " [[img:a_%02d_%02d.webp|s]]" % [t, q] if with_images_every_field else ""
			if q % 2 == 0 and not with_images_every_field:
				var text_q: QuestionData = QuestionDataScript.make_text(
					"Вопрос %d.%d: какой правильный ответ на задачу из категории %d?%s" % [t + 1, q + 1, t + 1, img_q],
					"Ответ %d.%d%s" % [t + 1, q + 1, img_a]
				)
				theme.questions.append(text_q)
			elif with_images_every_field:
				var full_q: QuestionData = QuestionDataScript.new()
				full_q.type = QuestionDataScript.Type.CHOICE
				full_q.text = "Вопрос %d.%d с иллюстрацией%s" % [t + 1, q + 1, img_q]
				full_q.answer = "Пояснение %d.%d%s" % [t + 1, q + 1, img_a]
				var opts: Array[String] = [
					"Вариант А [[img:o_%02d_%02d_0.png|s]]" % [t, q],
					"Вариант Б [[img:o_%02d_%02d_1.webp|m]]" % [t, q],
					"Вариант В [[img:o_%02d_%02d_2.jpg|l]]" % [t, q],
					"Вариант Г [[img:o_%02d_%02d_3.jpeg]]" % [t, q],
				]
				full_q.options = opts
				full_q.correct_index = q % 4
				theme.questions.append(full_q)
			else:
				var opts_plain: Array[String] = [
					"Вариант ответа А (%d.%d)" % [t + 1, q + 1],
					"Вариант ответа Б (%d.%d)" % [t + 1, q + 1],
					"Вариант ответа В (%d.%d)" % [t + 1, q + 1],
					"Вариант ответа Г (%d.%d)" % [t + 1, q + 1],
				]
				var choice_q: QuestionData = QuestionDataScript.make_choice(
					"Вопрос с выбором %d.%d: выберите верный вариант." % [t + 1, q + 1],
					opts_plain,
					q % 4
				)
				theme.questions.append(choice_q)
		quiz.themes.append(theme)
	return quiz


# ---------------------------------------------------------------------------
# 1. Theme
# ---------------------------------------------------------------------------
func _bench_theme() -> void:
	var section := "Theme"
	if not ResourceLoader.exists(THEME_PATH):
		_record_skip(section, "ui_theme.tres load", "resource not found: %s" % THEME_PATH)
	else:
		var theme_bytes: int = FileAccess.get_size(THEME_PATH)
		var loaded_types: int = 0
		var probe: Resource = ResourceLoader.load(THEME_PATH, "", ResourceLoader.CACHE_MODE_REUSE)
		if probe is Theme:
			loaded_types = (probe as Theme).get_type_list().size()

		var cold_fn := func() -> void:
			var res: Resource = ResourceLoader.load(THEME_PATH, "", ResourceLoader.CACHE_MODE_IGNORE)
			if res == null:
				_failures += 1
		_measure_sync(section, "ui_theme.tres cold load", 20, 2, cold_fn, "%d B, %d types (CACHE_MODE_IGNORE)" % [theme_bytes, loaded_types])

		var warm_fn := func() -> void:
			var res: Resource = ResourceLoader.load(THEME_PATH, "", ResourceLoader.CACHE_MODE_REUSE)
			if res == null:
				_failures += 1
		_measure_sync(section, "ui_theme.tres warm load", 200, 10, warm_fn, "CACHE_MODE_REUSE hit")

	if BuildThemeScript == null:
		_record_skip(section, "build_theme.gd logic", "failed to preload tools/build_theme.gd")
	else:
		# tools/build_theme.gd extends SceneTree and runs ResourceSaver.save() + quit()
		# directly inside _init(); instantiating it would overwrite ui_theme.tres and exit.
		var build_script: Script = BuildThemeScript
		var has_pure_builder: bool = false
		for m in build_script.get_script_method_list():
			if typeof(m) == TYPE_DICTIONARY and str((m as Dictionary).get("name", "")) == "build_theme":
				has_pure_builder = true
				break
		if not has_pure_builder:
			_record_skip(
				section,
				"build_theme.gd in-process",
				"preload OK; extends SceneTree with ResourceSaver.save()+quit() in _init()"
			)


# ---------------------------------------------------------------------------
# 2. QuizSet
# ---------------------------------------------------------------------------
func _bench_quiz_set() -> void:
	var section := "QuizSet"
	var quiz_5x5: QuizSet = QuizSetScript.create_default()
	var quiz_10x10: QuizSet = _make_10x10_quiz()

	_measure_sync(section, "create_default() (5x5)", 500, 20, func() -> void:
		var _q: QuizSet = QuizSetScript.create_default()
	)

	_measure_sync(section, "new_blank() (5x5)", 500, 20, func() -> void:
		var _q: QuizSet = QuizSetScript.new_blank()
	)

	_measure_sync(section, "clone() (5x5)", 500, 20, func() -> void:
		var _c: QuizSet = quiz_5x5.clone()
	)

	_measure_sync(section, "clone() (10x10)", 200, 10, func() -> void:
		var _c: QuizSet = quiz_10x10.clone()
	)

	_measure_sync(section, "validate_structure() (10x10)", 500, 20, func() -> void:
		var _e: PackedStringArray = quiz_10x10.validate_structure()
	)

	_measure_sync(section, "validate() / is_playable() (10x10)", 200, 10, func() -> void:
		var _ok: bool = quiz_10x10.is_playable()
	)

	_measure_sync(section, "to_dict/from_variant (5x5)", 200, 10, func() -> void:
		var d: Dictionary = quiz_5x5.to_dict()
		var _r: QuizSet = QuizSetScript.from_variant(d, "demo")
	)

	_measure_sync(section, "to_dict/from_variant (10x10)", 100, 5, func() -> void:
		var d: Dictionary = quiz_10x10.to_dict()
		var _r: QuizSet = QuizSetScript.from_variant(d, "q10x10")
	)

	var dict_10x10: Dictionary = quiz_10x10.to_dict()
	var json_10x10: String = JSON.stringify(dict_10x10)
	var json_bytes: int = json_10x10.to_utf8_buffer().size()

	var stringify_fn := func() -> void:
		var _s: String = JSON.stringify(dict_10x10)
	_measure_sync(section, "JSON.stringify (10x10)", 200, 10, stringify_fn, "%d bytes compact" % json_bytes)

	var parse_fn := func() -> void:
		var parser := JSON.new()
		var err: Error = parser.parse(json_10x10)
		if err != OK:
			_failures += 1
	_measure_sync(section, "JSON.parse (10x10)", 200, 10, parse_fn, "%d bytes compact" % json_bytes)

	var roundtrip_fn := func() -> void:
		var s: String = JSON.stringify(quiz_10x10.to_dict())
		var parser := JSON.new()
		var err: Error = parser.parse(s)
		if err == OK:
			var raw: Variant = parser.data
			var _rebuilt: QuizSet = QuizSetScript.from_variant(raw, "q10x10")
		else:
			_failures += 1
	_measure_sync(section, "JSON stringify+parse (10x10)", 100, 5, roundtrip_fn, "full serialize+parse+from_variant")


# ---------------------------------------------------------------------------
# 3. SaveStore
# ---------------------------------------------------------------------------
func _bench_save_store() -> void:
	var section := "SaveStore"
	_remove_dir_recursive(BENCH_ROOT)

	var store: SaveStore = SaveStoreScript.new()
	if not store.has_method("set_storage_root"):
		_record_skip(section, "all SaveStore benches", "SaveStore.set_storage_root() missing")
		store.free()
		return

	# Configure isolated storage root BEFORE add_child() so _ready() never touches user:// or ./data.
	store.set_storage_root(BENCH_ROOT, [], true)
	root.add_child(store)
	await process_frame

	# 3a. Save 1 quiz (5x5) - actual write each iteration via changing title/version
	var single_5x5: QuizSet = QuizSetScript.create_default()
	single_5x5.title = "BenchSingle5x5"
	var single_samples := PackedFloat64Array()
	single_samples.resize(15)
	store.reset_stats()
	for i in 15:
		single_5x5.version = "1.0.%d" % i
		var t0: int = Time.get_ticks_usec()
		var res: OperationResult = store.save_quiz(single_5x5, single_5x5.id)
		var t1: int = Time.get_ticks_usec()
		if not res.ok:
			_record_fail(section, "save_quiz (1x 5x5)", res.message)
			break
		single_samples[i] = float(t1 - t0)
	_record_ok(section, "save_quiz (1x 5x5)", single_samples, "writes=%d" % int(store.save_stats["writes"]))

	# 3b. Save 1 quiz (10x10)
	var single_10x10: QuizSet = _make_10x10_quiz("BenchSingle10x10")
	var single10_samples := PackedFloat64Array()
	single10_samples.resize(15)
	store.reset_stats()
	for i in 15:
		single_10x10.version = "1.0.%d" % i
		var t0: int = Time.get_ticks_usec()
		var res: OperationResult = store.save_quiz(single_10x10, single_10x10.id)
		var t1: int = Time.get_ticks_usec()
		if not res.ok:
			_record_fail(section, "save_quiz (1x 10x10)", res.message)
			break
		single10_samples[i] = float(t1 - t0)
	_record_ok(section, "save_quiz (1x 10x10)", single10_samples, "writes=%d" % int(store.save_stats["writes"]))

	# Clean single-test files so the 50-quiz directory has exactly 50 quizzes.
	store.delete_quiz("BenchSingle5x5")
	store.delete_quiz("BenchSingle10x10")

	# 3c. Save 50 quizzes (3 batches so median is stable)
	var batch_samples := PackedFloat64Array()
	batch_samples.resize(3)
	var quizzes_50: Array[QuizSet] = []
	for i in 50:
		var q: QuizSet = QuizSetScript.create_default()
		q.title = "Набор %02d" % i
		quizzes_50.append(q)

	for run_idx in 3:
		for i in 50:
			store.delete_quiz(quizzes_50[i].id)
			quizzes_50[i].id = ""
		store.reset_stats()
		var tb0: int = Time.get_ticks_usec()
		for i in 50:
			var r: OperationResult = store.save_quiz(quizzes_50[i])
			if not r.ok:
				_record_fail(section, "save_quiz (50x 5x5)", r.message)
				break
		var tb1: int = Time.get_ticks_usec()
		batch_samples[run_idx] = float(tb1 - tb0)
	_record_ok(section, "save_quiz (50x 5x5 batch)", batch_samples, "total for 50 atomic writes")

	# Wait past 1-second mtime boundary so SaveStore's racy-clean guard enables caching.
	await create_timer(1.15).timeout

	# 3d. list_quizzes with 50 quizzes (cold SaveStore cache vs warm SaveStore cache)
	var list_cold_samples := PackedFloat64Array()
	list_cold_samples.resize(5)
	var listed_count: int = 0
	for i in 5:
		store.clear_cache()
		store.reset_stats()
		var t0: int = Time.get_ticks_usec()
		var listed: Array[QuizSet] = store.list_quizzes()
		var t1: int = Time.get_ticks_usec()
		listed_count = listed.size()
		list_cold_samples[i] = float(t1 - t0)
	_record_ok(section, "list_quizzes (50, cold cache)", list_cold_samples, "n=%d, misses=%d" % [listed_count, int(store.save_stats["cache_misses"])])

	# Cache is now populated from the last cold run.
	var list_warm_samples := PackedFloat64Array()
	list_warm_samples.resize(15)
	for i in 15:
		store.reset_stats()
		var t0: int = Time.get_ticks_usec()
		var listed: Array[QuizSet] = store.list_quizzes()
		var t1: int = Time.get_ticks_usec()
		listed_count = listed.size()
		list_warm_samples[i] = float(t1 - t0)
	_record_ok(section, "list_quizzes (50, warm cache)", list_warm_samples, "n=%d, hits=%d" % [listed_count, int(store.save_stats["cache_hits"])])

	# 3e. load_quiz cold vs warm (cache hit)
	var target_id: String = quizzes_50[0].id
	var load_cold_samples := PackedFloat64Array()
	load_cold_samples.resize(30)
	for i in 30:
		store.clear_cache()
		var t0: int = Time.get_ticks_usec()
		var q: QuizSet = store.load_quiz(target_id)
		var t1: int = Time.get_ticks_usec()
		if q == null:
			_record_fail(section, "load_quiz (cold)", "returned null")
			break
		load_cold_samples[i] = float(t1 - t0)
	_record_ok(section, "load_quiz (5x5, cold)", load_cold_samples, "disk read + JSON + clone")

	# Populate cache once, then measure warm hits.
	var _warm_seed: QuizSet = store.load_quiz(target_id)
	store.reset_stats()
	var load_warm_samples := PackedFloat64Array()
	load_warm_samples.resize(200)
	for i in 200:
		var t0: int = Time.get_ticks_usec()
		var q: QuizSet = store.load_quiz(target_id)
		var t1: int = Time.get_ticks_usec()
		if q == null:
			_record_fail(section, "load_quiz (warm)", "returned null")
			break
		load_warm_samples[i] = float(t1 - t0)
	var warm_hits: int = int(store.save_stats["cache_hits"])
	if warm_hits != 200:
		_record_fail(section, "load_quiz (5x5, warm)", "expected 200 cache hits, got %d" % warm_hits)
	else:
		_record_ok(section, "load_quiz (5x5, warm hit)", load_warm_samples, "hits=%d/200 (stat+clone)" % warm_hits)

	# 3f. Settings read/write
	store.settings = AppSettingsScript.new()
	store.reset_stats()
	var settings_write_samples := PackedFloat64Array()
	settings_write_samples.resize(20)
	for i in 20:
		store.settings.ui_scale = 0.9 if (i % 2 == 0) else 1.1
		var t0: int = Time.get_ticks_usec()
		var r: OperationResult = store.save_settings()
		var t1: int = Time.get_ticks_usec()
		if not r.ok:
			_record_fail(section, "save_settings (write)", r.message)
			break
		settings_write_samples[i] = float(t1 - t0)
	_record_ok(section, "save_settings (actual write)", settings_write_samples, "writes=%d" % int(store.save_stats["writes"]))

	store.reset_stats()
	var settings_skip_samples := PackedFloat64Array()
	settings_skip_samples.resize(50)
	for i in 50:
		var t0: int = Time.get_ticks_usec()
		store.save_settings()
		var t1: int = Time.get_ticks_usec()
		settings_skip_samples[i] = float(t1 - t0)
	_record_ok(section, "save_settings (unchanged skip)", settings_skip_samples, "skipped=%d" % int(store.save_stats["skipped"]))

	var settings_read_samples := PackedFloat64Array()
	settings_read_samples.resize(50)
	for i in 50:
		var t0: int = Time.get_ticks_usec()
		var _s: AppSettings = store.load_settings()
		var t1: int = Time.get_ticks_usec()
		settings_read_samples[i] = float(t1 - t0)
	_record_ok(section, "load_settings", settings_read_samples)

	# Clean up store and benchmark directory completely.
	store.flush_settings()
	root.remove_child(store)
	store.free()
	await process_frame
	_remove_dir_recursive(BENCH_ROOT)
	if DirAccess.dir_exists_absolute(BENCH_ROOT):
		_record_fail(section, "cleanup user://__bench__", "directory still exists after cleanup")


# ---------------------------------------------------------------------------
# 4. RichText
# ---------------------------------------------------------------------------
func _bench_rich_text() -> void:
	var section := "RichText"
	if RichTextScript == null:
		_record_skip(section, "all RichText benches", "src/core/rich_text.gd not available")
		return

	# Warm up lazy static RegEx compilation once.
	var _warmup: Array[RichTextRun] = RichTextScript.parse("warm [[img:a.webp]]")

	for token_count in [0, 1, 5, 20]:
		var sample_text: String = _make_2000_char_rich_text(token_count)
		var expected_runs: int = RichTextScript.parse(sample_text).size()
		var parse_rt_fn := func() -> void:
			var _runs: Array[RichTextRun] = RichTextScript.parse(sample_text)
		_measure_sync(
			section,
			"parse 2000-ch (%d tokens)" % token_count,
			300,
			15,
			parse_rt_fn,
			"len=%d, runs=%d" % [sample_text.length(), expected_runs]
		)

	var quiz_rich: QuizSet = _make_10x10_quiz("Медиа 10x10", true)
	var ref_count: int = RichTextScript.refs_from_quiz(quiz_rich).size()
	var refs_fn := func() -> void:
		var _refs: PackedStringArray = RichTextScript.refs_from_quiz(quiz_rich)
	_measure_sync(section, "refs_from_quiz (10x10 all imgs)", 50, 5, refs_fn, "600 fields, %d unique refs" % ref_count)


func _make_2000_char_rich_text(token_count: int) -> String:
	var base_chunk := "Это демонстрационный текст вопроса для викторины с типичными русскими словами и знаками препинания. "
	var tokens: Array[String] = []
	for i in token_count:
		var size_suffix: String = "|s" if i % 3 == 0 else ("|l" if i % 3 == 1 else "")
		tokens.append("[[img:img_%03d.webp%s]]" % [i, size_suffix])

	var token_chars: int = 0
	for tok in tokens:
		token_chars += tok.length() + 2

	var text_budget: int = maxi(0, 2000 - token_chars)
	var filler := ""
	while filler.length() < text_budget:
		filler += base_chunk
	filler = filler.left(text_budget)

	if token_count == 0:
		return filler

	var segment_len: int = filler.length() / (token_count + 1)
	var result := ""
	var pos: int = 0
	for i in token_count:
		result += filler.substr(pos, segment_len)
		pos += segment_len
		result += " " + tokens[i] + " "
	result += filler.substr(pos)
	return result


# ---------------------------------------------------------------------------
# 5. Session logic
# ---------------------------------------------------------------------------
func _bench_session() -> void:
	var section := "Session"
	var quiz_10x10: QuizSet = _make_10x10_quiz()
	var team_names: Array[String] = ["Альфа", "Бета", "Гамма", "Дельта", "Омега"]

	_measure_sync(section, "configure (5 teams, 10x10)", 500, 20, func() -> void:
		var s: GameSession = GameSessionScript.new()
		s.configure(quiz_10x10, team_names)
	)

	var session: GameSession = GameSessionScript.new()
	session.configure(quiz_10x10, team_names)
	var session_ops_fn := func() -> void:
		session.restart()
		for t in QuizSetScript.MAX_THEMES:
			for q in QuizThemeScript.MAX_QUESTIONS:
				if not session.open_question(t, q):
					_failures += 1
				session.resolve_current((t + q) % 2 == 0)
		var _done: bool = session.is_finished()
		var _ranked: Array[TeamData] = session.ranked_teams()
	_measure_sync(section, "100 answers + scoring + rank", 100, 10, session_ops_fn, "100 open+resolve+ranked_teams")


# ---------------------------------------------------------------------------
# 6. Node / tree cost
# ---------------------------------------------------------------------------
func _bench_node_tree() -> void:
	var section := "NodeTree"

	# 6a. Board scene off-tree instantiation
	_bench_scene_off_tree(section, "board.tscn instantiate (off-tree)", BOARD_SCENE_PATH, 50)

	# 6b. Question scene off-tree instantiation
	_bench_scene_off_tree(section, "question_screen.tscn (off-tree)", QUESTION_SCENE_PATH, 50)

	# 6c. Adding board/question to SceneTree requires App + GameState autoloads
	_record_skip(
		section,
		"board/question in-tree _ready()",
		"requires GameState + App autoloads (absent under --script SceneTree)"
	)

	# 6d. Off-tree 10x10 board population cost (10 headers + 100 buttons + 5 TeamScoreRows)
	# Mirrors board.gd._populate_scoreboard() + _populate_grid() without autoloads.
	var quiz_10x10: QuizSet = _make_10x10_quiz()
	var session: GameSession = GameSessionScript.new()
	var team_names: Array[String] = ["Альфа", "Бета", "Гамма", "Дельта", "Омега"]
	session.configure(quiz_10x10, team_names)
	var score_row_scene: PackedScene = ResourceLoader.load(TEAM_SCORE_ROW_PATH) as PackedScene
	var built_nodes: int = 0

	var build_samples := PackedFloat64Array()
	build_samples.resize(30)
	for i in 30:
		var t0: int = Time.get_ticks_usec()
		var container := VBoxContainer.new()
		var scoreboard := HBoxContainer.new()
		container.add_child(scoreboard)
		if score_row_scene != null:
			for _ti in session.teams.size():
				var row_node: Node = score_row_scene.instantiate()
				scoreboard.add_child(row_node)
		var grid := GridContainer.new()
		grid.columns = session.quiz.themes.size()
		container.add_child(grid)
		var theme_count: int = session.quiz.themes.size()
		var max_questions: int = session.quiz.max_questions_per_theme()
		for theme_index in theme_count:
			var theme: QuizTheme = session.quiz.themes[theme_index]
			var header_panel := PanelContainer.new()
			header_panel.theme_type_variation = &"SoftPanel"
			header_panel.custom_minimum_size = Vector2(112.0, 54.0)
			var header_label := Label.new()
			header_label.text = theme.name
			header_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			header_panel.add_child(header_label)
			grid.add_child(header_panel)
		for question_index in max_questions:
			var value: int = (question_index + 1) * GameSessionScript.POINTS_PER_QUESTION_STEP
			for theme_index in theme_count:
				var button := Button.new()
				button.theme_type_variation = &"BoardButton"
				button.custom_minimum_size = Vector2(112.0, 50.0)
				button.set_meta("theme_index", theme_index)
				button.set_meta("question_index", question_index)
				button.text = str(value)
				grid.add_child(button)
		var t1: int = Time.get_ticks_usec()
		built_nodes = _count_nodes(container)
		container.free()
		build_samples[i] = float(t1 - t0)

	_record_ok(
		section,
		"10x10 board dynamic nodes (off-tree)",
		build_samples,
		"%d nodes (5 score rows + 10 hdrs + 100 btns)" % built_nodes
	)


func _bench_scene_off_tree(section: String, label: String, scene_path: String, iters: int) -> void:
	if not ResourceLoader.exists(scene_path):
		_record_skip(section, label, "scene missing: %s" % scene_path)
		return

	var packed: PackedScene = ResourceLoader.load(scene_path) as PackedScene
	if packed == null:
		_record_skip(section, label, "failed to load PackedScene")
		return

	var node_count: int = 0
	var samples := PackedFloat64Array()
	samples.resize(iters)
	for i in iters:
		var t0: int = Time.get_ticks_usec()
		var inst: Node = packed.instantiate()
		var t1: int = Time.get_ticks_usec()
		node_count = _count_nodes(inst)
		inst.free()
		samples[i] = float(t1 - t0)
	_record_ok(section, label, samples, "%d static nodes (off-tree)" % node_count)


func _count_nodes(node: Node) -> int:
	if node == null:
		return 0
	var total: int = 1
	for child in node.get_children():
		total += _count_nodes(child)
	return total


# ---------------------------------------------------------------------------
# 7. Startup (subprocess wall-clock, 3 runs)
# ---------------------------------------------------------------------------
func _bench_startup() -> void:
	var section := "Startup"
	var exe_path: String = OS.get_executable_path()
	var project_path: String = ProjectSettings.globalize_path("res://")
	if exe_path.is_empty() or not FileAccess.file_exists(exe_path):
		_record_skip(section, "headless --quit-after 2", "executable path unavailable")
		return

	var args := PackedStringArray(["--headless", "--path", project_path, "--quit-after", "2"])
	var samples := PackedFloat64Array()
	samples.resize(3)
	for i in 3:
		var output: Array = []
		var t0: int = Time.get_ticks_usec()
		var exit_code: int = OS.execute(exe_path, args, output, true)
		var t1: int = Time.get_ticks_usec()
		if exit_code != 0:
			_record_fail(section, "headless --quit-after 2", "exit code %d" % exit_code)
			return
		samples[i] = float(t1 - t0)
	_record_ok(section, "headless --quit-after 2 (OS.execute)", samples, "3 runs wall-clock")


# ---------------------------------------------------------------------------
# Output & cleanup helpers
# ---------------------------------------------------------------------------
func _print_summary_table() -> void:
	var header := "%-10s | %-36s | %-4s | %5s | %11s | %11s | %17s | %s" % [
		"Section",
		"Benchmark",
		"Stat",
		"Iters",
		"Median (ms)",
		"Mean (ms)",
		"Min..Max (ms)",
		"Notes",
	]
	var divider := "-".repeat(126)
	print(header)
	print(divider)
	for row in _rows:
		var status: String = str(row["status"])
		if status == "OK":
			var range_str := "%.3f..%.3f" % [float(row["min_ms"]), float(row["max_ms"])]
			print("%-10s | %-36s | %-4s | %5d | %11.3f | %11.3f | %17s | %s" % [
				str(row["section"]),
				str(row["name"]),
				status,
				int(row["iters"]),
				float(row["median_ms"]),
				float(row["mean_ms"]),
				range_str,
				str(row["notes"]),
			])
		else:
			print("%-10s | %-36s | %-4s | %5s | %11s | %11s | %17s | %s" % [
				str(row["section"]),
				str(row["name"]),
				status,
				"-",
				"-",
				"-",
				"-",
				str(row["notes"]),
			])
	print(divider)
	var ok_count: int = 0
	var skip_count: int = 0
	for row in _rows:
		var st: String = str(row["status"])
		if st == "OK":
			ok_count += 1
		elif st == "SKIP":
			skip_count += 1
	print("Summary: %d OK, %d SKIP, %d FAIL" % [ok_count, skip_count, _failures])


func _remove_dir_recursive(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for file_name in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	for dir_name in DirAccess.get_directories_at(path):
		_remove_dir_recursive(path.path_join(dir_name))
	DirAccess.remove_absolute(path)
