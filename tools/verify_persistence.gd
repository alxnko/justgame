extends SceneTree

## Headless verification & benchmark suite for SaveStore persistence.
## Run with:
##   godot --headless --path . --script res://tools/verify_persistence.gd

var TEST_ROOT: String = "user://__persistence_test_%d" % OS.get_process_id()

var _passed: int = 0
var _failed: int = 0
var _store: SaveStore
var _quizzes_changed_count: int = 0


func _initialize() -> void:
	_run_suite()


func _run_suite() -> void:
	_remove_dir_recursive(TEST_ROOT)
	_store = SaveStore.new()
	root.add_child(_store)
	await process_frame
	_store.quizzes_changed.connect(_on_quizzes_changed)
	_store.set_storage_root(TEST_ROOT, [], true)

	print("=== Persistence Verification Suite ===")
	_test_compact_sizes_and_format()
	_test_legacy_array_quiz_upgrade()
	_test_legacy_dict_and_question_shapes()
	_test_legacy_settings_color_upgrade()
	_test_corrupt_json_untouched_and_skipped()
	_test_duplicate_case_only_and_safe_id()
	_test_unicode_and_trimmed_titles()
	_test_identical_save_skip_and_no_spurious_signal()
	_test_atomic_overwrite_twice()
	_test_draft_save_load_and_playable_filter()
	_test_legacy_data_migration_idempotence()
	await _test_debounce_coalescing_and_flush()
	await _test_cache_and_benchmark_100_quizzes()

	# Clean up isolated store before removing temp directory.
	if _store != null and is_instance_valid(_store):
		_store.flush_settings()
		_store.queue_free()
		await process_frame
	_remove_dir_recursive(TEST_ROOT)

	print("=== Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _on_quizzes_changed() -> void:
	_quizzes_changed_count += 1


func _check(condition: bool, label: String, details: String = "") -> void:
	if condition:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		var suffix := "" if details.is_empty() else " -- %s" % details
		push_error("[FAIL] %s%s" % [label, suffix])
		print("[FAIL] %s%s" % [label, suffix])


func _reset_env(sub_name: String, legacy_dirs: Array[String] = []) -> String:
	var sub_root := TEST_ROOT.path_join(sub_name)
	_remove_dir_recursive(sub_root)
	_store.set_storage_root(sub_root, legacy_dirs, true)
	_store.reset_stats()
	_quizzes_changed_count = 0
	return sub_root


func _make_legacy_array_quiz() -> Array:
	var themes: Array = ["0.9.5"]
	for t in range(QuizSet.REQUIRED_THEMES):
		var row: Array = ["Старая тема %d" % (t + 1)]
		for q in range(QuizTheme.REQUIRED_QUESTIONS):
			if q % 2 == 0:
				row.append({
					"type": 1,
					"text": "Выбор %d.%d?" % [t + 1, q + 1],
					"answer": ["Вариант А", "Вариант Б", "Вариант В", "Вариант Г"],
					"correct": q % 4,
				})
			else:
				row.append({
					"type": 0,
					"text": "Текст %d.%d?" % [t + 1, q + 1],
					"answer": "Ответ %d.%d" % [t + 1, q + 1],
				})
		themes.append(row)
	return themes


func _make_playable_quiz(title: String) -> QuizSet:
	var quiz := QuizSet.create_default()
	quiz.title = title
	return quiz


func _write_raw_text(path: String, text: String) -> void:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.flush()
		f.close()


func _test_compact_sizes_and_format() -> void:
	_reset_env("compact_sizes")
	var quiz := QuizSet.create_default()
	var quiz_dict := quiz.to_dict()
	var pretty_quiz := JSON.stringify(quiz_dict, "\t")
	var compact_quiz := JSON.stringify(quiz_dict)
	var pretty_q_bytes := pretty_quiz.to_utf8_buffer().size()
	var compact_q_bytes := compact_quiz.to_utf8_buffer().size()
	var q_delta_pct := (1.0 - float(compact_q_bytes) / float(pretty_q_bytes)) * 100.0

	var settings_obj := AppSettings.new()
	settings_obj.last_quiz_id = "Демо-набор"
	var settings_dict := settings_obj.to_dict()
	var pretty_settings := JSON.stringify(settings_dict, "\t")
	var compact_settings := JSON.stringify(settings_dict)
	var pretty_s_bytes := pretty_settings.to_utf8_buffer().size()
	var compact_s_bytes := compact_settings.to_utf8_buffer().size()
	var s_delta_pct := (1.0 - float(compact_s_bytes) / float(pretty_s_bytes)) * 100.0

	print("[METRIC] Quiz bytes: pretty=%d, compact=%d (delta=-%.1f%%)" % [pretty_q_bytes, compact_q_bytes, q_delta_pct])
	print("[METRIC] Settings bytes: pretty=%d, compact=%d (delta=-%.1f%%)" % [pretty_s_bytes, compact_s_bytes, s_delta_pct])

	var res := _store.save_quiz(quiz)
	var saved_text := FileAccess.get_file_as_string(_store.quiz_path(quiz.id))
	_check(res.ok, "compact save_quiz succeeds")
	_check(saved_text == compact_quiz, "saved quiz matches compact deterministic JSON")
	_check(not saved_text.contains("\n") and not saved_text.contains("\t"), "saved quiz has no pretty whitespace")
	## The exact ratio depends on the quiz content (longer Russian strings compress
	## less), so this asserts a meaningful saving rather than a magic constant.
	## The structural guarantee - no pretty whitespace in the file - is asserted
	## separately just above.
	_check(compact_q_bytes < pretty_q_bytes and q_delta_pct >= 25.0, "compact quiz is >=25% smaller than pretty")


func _test_legacy_array_quiz_upgrade() -> void:
	_reset_env("legacy_array")
	var legacy_id := "LegacyArrayQuiz"
	var legacy_path := _store.quiz_path(legacy_id)
	var legacy_raw := _make_legacy_array_quiz()
	_write_raw_text(legacy_path, JSON.stringify(legacy_raw, "\t"))
	var bytes_before := FileAccess.get_size(legacy_path)

	var loaded := _store.load_quiz(legacy_id)
	_check(loaded != null, "legacy array quiz loads cleanly")
	_check(loaded != null and loaded.is_playable(), "legacy array quiz is playable")
	_check(loaded != null and loaded.version == "0.9.5", "legacy array quiz preserves version")
	_check(loaded != null and loaded.title == legacy_id, "legacy array quiz uses filename as title")
	_check(loaded != null and loaded.themes[0].name == "Старая тема 1", "legacy array theme name preserved")
	_check(
		loaded != null
		and loaded.question_at(0, 0).type == QuestionData.Type.CHOICE
		and loaded.question_at(0, 0).options.size() == 4
		and loaded.question_at(0, 0).options[2] == "Вариант В"
		and loaded.question_at(0, 0).correct_index == 0,
		"legacy choice question preserved"
	)
	_check(
		loaded != null
		and loaded.question_at(0, 1).type == QuestionData.Type.TEXT
		and loaded.question_at(0, 1).answer == "Ответ 1.2",
		"legacy text question preserved"
	)
	_check(_quizzes_changed_count == 0, "load_quiz upgrade does not emit quizzes_changed")
	_check(int(_store.save_stats["upgraded"]) == 1, "upgraded counter incremented once")

	var rewritten_text := FileAccess.get_file_as_string(legacy_path)
	var bytes_after := FileAccess.get_size(legacy_path)
	var json := JSON.new()
	var parse_err := json.parse(rewritten_text)
	var parsed: Variant = json.data
	_check(parse_err == OK and typeof(parsed) == TYPE_DICTIONARY, "upgraded file is valid JSON Dictionary")
	var parsed_dict: Dictionary = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	_check(int(parsed_dict.get("schema", 0)) == QuizSet.SCHEMA_VERSION, "upgraded file has schema=2")
	_check(not rewritten_text.contains("\n") and not rewritten_text.contains("\t"), "upgraded file is compact")
	_check(bytes_after < bytes_before, "upgraded file is smaller than legacy pretty file (%d -> %d)" % [bytes_before, bytes_after])

	# Re-opening upgraded file must NOT trigger another write.
	var writes_before := int(_store.save_stats["writes"])
	_store.clear_cache()
	var reloaded := _store.load_quiz(legacy_id)
	_check(reloaded != null and int(_store.save_stats["writes"]) == writes_before, "re-opening upgraded quiz performs 0 writes")

	# Converted legacy quiz must appear in list_playable_quizzes() (used by Menu).
	var playable := _store.list_playable_quizzes()
	_check(playable.size() == 1 and playable[0].id == legacy_id, "converted legacy quiz is listed in list_playable_quizzes()")


func _test_legacy_dict_and_question_shapes() -> void:
	_reset_env("legacy_dict_shapes")
	var themes: Array = []
	for t in range(QuizSet.REQUIRED_THEMES):
		var questions: Array = []
		for q in range(QuizTheme.REQUIRED_QUESTIONS):
			if q == 0:
				# Legacy choice: type=1, options in "answer"
				questions.append({
					"type": 1,
					"text": "Q choice %d" % t,
					"answer": ["a", "b", "c", "d"],
					"correct": 3,
				})
			elif q == 1:
				# Hybrid choice: type=1, modern "options"
				questions.append({
					"type": 1,
					"text": "Q hybrid %d" % t,
					"options": ["x", "y", "z", "w"],
					"correct": 1,
				})
			else:
				# Legacy text: type=0
				questions.append({
					"type": 0,
					"text": "Q text %d.%d" % [t, q],
					"answer": "ans %d.%d" % [t, q],
				})
		themes.append({"name": "Т%d" % (t + 1), "questions": questions})

	# Dict without "schema"
	var no_schema_id := "NoSchemaDict"
	_write_raw_text(_store.quiz_path(no_schema_id), JSON.stringify({
		"title": "Без схемы",
		"version": "1.0.0",
		"themes": themes,
	}))
	var loaded1 := _store.load_quiz(no_schema_id)
	_check(loaded1 != null and loaded1.is_playable(), "dict without schema loads cleanly")
	_check(
		loaded1 != null
		and loaded1.question_at(0, 0).type == QuestionData.Type.CHOICE
		and loaded1.question_at(0, 0).correct_index == 3
		and loaded1.question_at(0, 1).options[1] == "y"
		and loaded1.question_at(0, 2).type == QuestionData.Type.TEXT,
		"legacy choice/hybrid/text question shapes preserved"
	)
	var text1 := FileAccess.get_file_as_string(_store.quiz_path(no_schema_id))
	_check(text1.contains('"schema":2') and text1.contains('"type":"choice"') and text1.contains('"options":["a","b","c","d"]'), "dict without schema rewritten to compact schema 2")

	# Dict with schema=2 but legacy question inside
	var mixed_id := "Schema2WithLegacyQ"
	_write_raw_text(_store.quiz_path(mixed_id), JSON.stringify({
		"schema": 2,
		"title": "Смешанный",
		"version": "1.0.0",
		"themes": themes,
	}))
	var upgraded_before := int(_store.save_stats["upgraded"])
	var loaded2 := _store.load_quiz(mixed_id)
	_check(loaded2 != null and int(_store.save_stats["upgraded"]) == upgraded_before + 1, "schema=2 with legacy question shapes upgrades in place")

	# Old pretty-printed schema-2 quiz upgrades to compact
	var pretty_id := "PrettySchema2"
	var pretty_quiz := _make_playable_quiz("Красивый v2")
	_write_raw_text(_store.quiz_path(pretty_id), JSON.stringify(pretty_quiz.to_dict(), "\t"))
	var upgraded_before2 := int(_store.save_stats["upgraded"])
	var loaded3 := _store.load_quiz(pretty_id)
	var text3 := FileAccess.get_file_as_string(_store.quiz_path(pretty_id))
	_check(loaded3 != null and int(_store.save_stats["upgraded"]) == upgraded_before2 + 1 and not text3.contains("\t"), "pretty schema-2 quiz compacts in place on open")


func _test_legacy_settings_color_upgrade() -> void:
	var sub_root := _reset_env("legacy_settings")
	var settings_path := sub_root.path_join("settings.json")
	_write_raw_text(settings_path, '{\n\t"color": {\n\t\t"r": 0.2,\n\t\t"g": 0.4,\n\t\t"b": 0.6\n\t}\n}')

	var loaded := _store.load_settings()
	var expected := Color(0.2, 0.4, 0.6, 1.0)
	_check(loaded.background_color.is_equal_approx(expected), "legacy settings color loaded accurately")
	_check(int(_store.save_stats["upgraded"]) == 1, "legacy settings marked upgraded")

	var rewritten := FileAccess.get_file_as_string(settings_path)
	_check(not rewritten.contains('"color"') and rewritten.contains('"background":'), "legacy settings rewritten to current schema")
	_check(not rewritten.contains("\n") and not rewritten.contains("\t"), "upgraded settings is compact")

	# Reload must preserve color and do 0 writes
	var writes_before := int(_store.save_stats["writes"])
	var reloaded := _store.load_settings()
	_check(reloaded.background_color.to_html(true) == expected.to_html(true), "reloaded upgraded settings preserves hex color")
	_check(int(_store.save_stats["writes"]) == writes_before, "reloading compact settings performs 0 writes")


func _test_corrupt_json_untouched_and_skipped() -> void:
	_reset_env("corrupt_json")
	var good := _make_playable_quiz("Хороший набор")
	_store.save_quiz(good)

	var corrupt_syntax_path := _store.quiz_path("CorruptSyntax")
	var corrupt_syntax_raw := "{ broken json : ["
	_write_raw_text(corrupt_syntax_path, corrupt_syntax_raw)

	var corrupt_struct_path := _store.quiz_path("CorruptStruct")
	var corrupt_struct_raw := '{"schema":2,"title":"Неполный","themes":[]}'
	_write_raw_text(corrupt_struct_path, corrupt_struct_raw)

	var writes_before := int(_store.save_stats["writes"])
	var listed := _store.list_quizzes()
	_check(listed.size() == 1 and listed[0].title == "Хороший набор", "list_quizzes skips corrupt files without crash")
	_check(FileAccess.get_file_as_string(corrupt_syntax_path) == corrupt_syntax_raw, "corrupt JSON syntax file left untouched")
	_check(FileAccess.get_file_as_string(corrupt_struct_path) == corrupt_struct_raw, "structurally invalid quiz file left untouched")
	_check(int(_store.save_stats["writes"]) == writes_before, "corrupt files trigger 0 rewrites")


func _test_duplicate_case_only_and_safe_id() -> void:
	_reset_env("case_and_duplicates")

	# make_id() == _safe_id(make_id()) alignment
	for sample in ["  My:Quiz?  ", "test.json", "../evil/path..", "   ", "Набор №1..."]:
		var made := _store.make_id(sample)
		var path_base := _store.quiz_path(made).get_file().get_basename()
		_check(made == path_base, "make_id/safe_id aligned for '%s' -> '%s'" % [sample, made])

	var q1 := _make_playable_quiz("CaseTest")
	var r1 := _store.save_quiz(q1)
	_check(r1.ok and q1.id == "CaseTest", "initial quiz saved as CaseTest")

	# Duplicate with different casing for a NEW quiz must fail
	var q_dup := _make_playable_quiz("casetest")
	var r_dup := _store.save_quiz(q_dup, "")
	_check(not r_dup.ok, "new quiz with conflicting case-only ID is rejected")

	# Case-only rename of EXISTING quiz must succeed and keep file intact
	q1.title = "casetest"
	var r_ren := _store.save_quiz(q1, "CaseTest")
	_check(r_ren.ok and q1.id == "casetest", "case-only rename on Windows succeeds")
	_check(_store.quiz_exists("casetest"), "renamed file exists")
	var files := DirAccess.get_files_at(_store.quiz_path("casetest").get_base_dir())
	_check(files.size() == 1 and files[0] == "casetest.json", "exact filename casing updated on disk: %s" % str(files))


func _test_unicode_and_trimmed_titles() -> void:
	_reset_env("unicode_titles")
	var q := _make_playable_quiz("   Космическая викторина — Ёж и 2026!   ")
	var r := _store.save_quiz(q)
	_check(r.ok, "unicode quiz saves cleanly")
	_check(q.title == "Космическая викторина — Ёж и 2026!", "title whitespace trimmed on save")
	var loaded := _store.load_quiz(q.id)
	_check(loaded != null and loaded.title == "Космическая викторина — Ёж и 2026!", "unicode title round-trips cleanly")


func _test_identical_save_skip_and_no_spurious_signal() -> void:
	_reset_env("identical_skip")
	var q := _make_playable_quiz("Стабильный набор")
	var r1 := _store.save_quiz(q)
	var writes_after_first := int(_store.save_stats["writes"])
	var skipped_after_first := int(_store.save_stats["skipped"])
	var signals_after_first := _quizzes_changed_count

	var r2 := _store.save_quiz(q, q.id)
	_check(r1.ok and r2.ok, "identical quiz save returns ok")
	_check(int(_store.save_stats["writes"]) == writes_after_first, "identical quiz save performs 0 disk writes")
	_check(int(_store.save_stats["skipped"]) == skipped_after_first + 1, "identical quiz save increments skipped counter")
	_check(_quizzes_changed_count == signals_after_first, "identical quiz save does not emit quizzes_changed")

	# Same check for settings
	_store.settings = AppSettings.new()
	_store.settings.ui_scale = 1.2
	_store.save_settings()
	var s_writes := int(_store.save_stats["writes"])
	var s_skipped := int(_store.save_stats["skipped"])
	_store.save_settings()
	_check(int(_store.save_stats["writes"]) == s_writes and int(_store.save_stats["skipped"]) == s_skipped + 1, "identical settings save is skipped")


func _test_atomic_overwrite_twice() -> void:
	_reset_env("atomic_overwrite")
	var q := _make_playable_quiz("Атомарный")
	var r0 := _store.save_quiz(q)
	q.themes[0].name = "Обновление 1"
	var r1 := _store.save_quiz(q, q.id)
	q.themes[0].name = "Обновление 2"
	var r2 := _store.save_quiz(q, q.id)

	var path := _store.quiz_path(q.id)
	var loaded := _store.load_quiz(q.id)
	_check(r0.ok and r1.ok and r2.ok, "atomic write + 2 overwrites succeed on Windows")
	_check(loaded != null and loaded.themes[0].name == "Обновление 2", "latest overwritten content persisted")
	_check(not FileAccess.file_exists(path + ".tmp") and not FileAccess.file_exists(path + ".bak"), "no .tmp or .bak files left behind")


func _test_draft_save_load_and_playable_filter() -> void:
	_reset_env("draft_and_playable")
	var draft := QuizSet.new_blank("Черновик викторины")
	draft.themes[0].questions[0].text = "Незаконченный вопрос"
	var r_draft := _store.save_quiz(draft)
	_check(r_draft.ok and not draft.is_playable(), "draft saves cleanly despite incomplete questions")

	var playable := _make_playable_quiz("Готовый набор")
	var r_play := _store.save_quiz(playable)
	_check(r_play.ok and playable.is_playable(), "playable quiz saves cleanly")

	var all_quizzes := _store.list_quizzes()
	var playable_quizzes := _store.list_playable_quizzes()
	_check(all_quizzes.size() == 2, "list_quizzes includes both draft and playable quiz")
	_check(playable_quizzes.size() == 1 and playable_quizzes[0].title == "Готовый набор", "list_playable_quizzes filters out drafts")

	var reloaded_draft := _store.load_quiz(draft.id)
	_check(reloaded_draft != null and reloaded_draft.question_at(0, 0).text == "Незаконченный вопрос", "draft reloads cleanly")


func _test_legacy_data_migration_idempotence() -> void:
	var legacy_dir := TEST_ROOT.path_join("legacy_data_src")
	var sub_root := _reset_env("legacy_migration", [legacy_dir])
	_remove_dir_recursive(legacy_dir)
	DirAccess.make_dir_recursive_absolute(legacy_dir)

	# Write legacy settings (no extension) + legacy array quiz + existing conflict quiz
	_write_raw_text(legacy_dir.path_join("settings"), '{"color":{"r":0.15,"g":0.25,"b":0.35}}')
	_write_raw_text(legacy_dir.path_join("MigratedLegacy.json"), JSON.stringify(_make_legacy_array_quiz(), "\t"))
	_write_raw_text(legacy_dir.path_join("ExistingQuiz.json"), JSON.stringify(_make_legacy_array_quiz(), "\t"))

	# Pre-populate ExistingQuiz in user:// so migration must NOT overwrite it
	var existing := _make_playable_quiz("ExistingQuiz")
	existing.themes[0].name = "Новые данные пользователя"
	_store.save_quiz(existing)
	_store.reset_stats()
	_quizzes_changed_count = 0

	# First migration run
	_store.run_legacy_migration()
	var migrated := _store.load_quiz("MigratedLegacy")
	var preserved := _store.load_quiz("ExistingQuiz")
	var migrated_raw := FileAccess.get_file_as_string(_store.quiz_path("MigratedLegacy"))
	var loaded_settings := _store.load_settings()

	_check(migrated != null and migrated.is_playable(), "legacy ./data quiz migrated cleanly")
	_check(migrated_raw.contains('"schema":2') and not migrated_raw.contains("\t"), "migrated quiz written in compact schema-2")
	_check(preserved != null and preserved.themes[0].name == "Новые данные пользователя", "migration never overwrites existing user:// quiz")
	_check(loaded_settings.background_color.to_html(true) == Color(0.15, 0.25, 0.35, 1.0).to_html(true), "legacy ./data/settings migrated")
	_check(_quizzes_changed_count == 1, "first migration emits quizzes_changed once")

	# Second migration run must be completely idempotent (0 writes, 0 signals)
	_store.reset_stats()
	_quizzes_changed_count = 0
	_store.run_legacy_migration()
	_check(int(_store.save_stats["writes"]) == 0 and _quizzes_changed_count == 0, "second migration run is idempotent (0 writes, 0 signals)")

	# Also verify settings.json in ./data is migrated and NOT parsed as a quiz
	var legacy_dir2 := TEST_ROOT.path_join("legacy_data_src2")
	_reset_env("legacy_migration_settings_json", [legacy_dir2])
	_remove_dir_recursive(legacy_dir2)
	DirAccess.make_dir_recursive_absolute(legacy_dir2)
	_write_raw_text(legacy_dir2.path_join("settings.json"), '{"color":{"r":0.5,"g":0.5,"b":0.5}}')
	_store.run_legacy_migration()
	var s2 := _store.load_settings()
	_check(s2.background_color.to_html(true) == Color(0.5, 0.5, 0.5, 1.0).to_html(true), "legacy ./data/settings.json migrated")
	_check(_store.list_quizzes().is_empty(), "legacy ./data/settings.json is not imported as a quiz")
	_check(FileAccess.file_exists(sub_root.path_join("settings.json")), "migrated settings written to target root")


func _test_debounce_coalescing_and_flush() -> void:
	_reset_env("debounce_settings")
	_store.settings = AppSettings.new()
	_store.save_settings()
	_store.reset_stats()

	# Simulate 25 rapid slider updates
	for i in range(25):
		_store.settings.ui_scale = clampf(0.8 + float(i) * 0.02, AppSettings.MIN_UI_SCALE, AppSettings.MAX_UI_SCALE)
		_store.schedule_settings_save()

	_check(int(_store.save_stats["writes"]) == 0 and _store.has_pending_settings_save(), "25 rapid schedule_settings_save calls perform 0 immediate writes")

	# Wait for debounce timer (~0.4s) to fire
	await create_timer(0.55).timeout
	_check(int(_store.save_stats["writes"]) == 1 and not _store.has_pending_settings_save(), "25 rapid updates coalesced into 1 disk write")

	var reloaded := _store.load_settings()
	_check(is_equal_approx(reloaded.ui_scale, _store.settings.ui_scale), "final coalesced value persisted accurately")

	# Test explicit flush_settings()
	_store.settings.last_quiz_id = "flushed-id"
	_store.schedule_settings_save()
	_check(_store.has_pending_settings_save(), "pending flag set before flush")
	var writes_before := int(_store.save_stats["writes"])
	_store.flush_settings()
	_check(int(_store.save_stats["writes"]) == writes_before + 1 and not _store.has_pending_settings_save(), "flush_settings commits pending write immediately")

	# Test flush on _exit_tree() with a disposable SaveStore node
	var temp_store := SaveStore.new()
	root.add_child(temp_store)
	temp_store.set_storage_root(TEST_ROOT.path_join("debounce_exit_tree"), [], true)
	temp_store.settings = AppSettings.new()
	temp_store.settings.last_quiz_id = "exit-flushed"
	temp_store.schedule_settings_save()
	root.remove_child(temp_store)
	temp_store.free()

	var verify_store := SaveStore.new()
	root.add_child(verify_store)
	verify_store.set_storage_root(TEST_ROOT.path_join("debounce_exit_tree"), [], true)
	var after_exit := verify_store.load_settings()
	_check(after_exit.last_quiz_id == "exit-flushed", "_exit_tree flushes pending settings write")
	root.remove_child(verify_store)
	verify_store.free()


func _test_cache_and_benchmark_100_quizzes() -> void:
	_reset_env("benchmark_100")

	# Generate 100 compact quizzes and time saves
	var t_save0 := Time.get_ticks_usec()
	for i in range(100):
		var q := _make_playable_quiz("Набор %03d" % i)
		var r := _store.save_quiz(q)
		if not r.ok:
			_check(false, "failed to save benchmark quiz %d" % i, r.message)
			return
	var t_save1 := Time.get_ticks_usec()
	var save_ms := float(t_save1 - t_save0) / 1000.0

	# Wait >1s so mtime < now_sec (past the racy-second boundary)
	await create_timer(1.15).timeout

	# Warm OS filesystem cache once, then measure warm uncached vs warm cached.
	_store.clear_cache()
	_store.list_quizzes()

	# Measure warm uncached list_quizzes() (warm disk, cold SaveStore cache)
	_store.clear_cache()
	_store.reset_stats()
	var t_uncached0 := Time.get_ticks_usec()
	var uncached_list := _store.list_quizzes()
	var t_uncached1 := Time.get_ticks_usec()
	var uncached_ms := float(t_uncached1 - t_uncached0) / 1000.0
	var misses_first := int(_store.save_stats["cache_misses"])

	# Measure cached list_quizzes() (warm SaveStore cache)
	_store.reset_stats()
	var t_cached0 := Time.get_ticks_usec()
	var cached_list := _store.list_quizzes()
	var t_cached1 := Time.get_ticks_usec()
	var cached_ms := float(t_cached1 - t_cached0) / 1000.0
	var hits_second := int(_store.save_stats["cache_hits"])

	print("[METRIC] 100 quizzes save (atomic compact): %.2f ms" % save_ms)
	print("[METRIC] 100 quizzes list_quizzes() uncached (warm OS): %.2f ms (misses=%d)" % [uncached_ms, misses_first])
	print("[METRIC] 100 quizzes list_quizzes() cached:             %.2f ms (hits=%d, speedup=%.2fx)" % [
		cached_ms,
		hits_second,
		uncached_ms / maxf(cached_ms, 0.001),
	])

	_check(uncached_list.size() == 100 and cached_list.size() == 100, "100 quizzes listed accurately (uncached and cached)")
	_check(hits_second == 100, "all 100 quizzes served from mtime+size cache on second call")

	# Verify clone independence
	cached_list[0].title = "MUTATED_BY_CALLER"
	cached_list[0].themes[0].name = "MUTATED_THEME"
	var fresh_clone := _store.load_quiz("Набор 000")
	_check(fresh_clone != null and fresh_clone.title == "Набор 000" and fresh_clone.themes[0].name != "MUTATED_THEME", "cached quizzes return independent clones")

	# Verify invalidation on save_quiz
	fresh_clone.themes[0].name = "Изменено через save_quiz"
	_store.save_quiz(fresh_clone, fresh_clone.id)
	var after_save := _store.load_quiz("Набор 000")
	_check(after_save != null and after_save.themes[0].name == "Изменено через save_quiz", "cache invalidated on save_quiz")

	# Verify invalidation on external edit (different size)
	var ext_path := _store.quiz_path("Набор 001")
	var ext_quiz := _store.load_quiz("Набор 001")
	ext_quiz.themes[0].name = "Внешнее редактирование с другой длиной"
	_write_raw_text(ext_path, JSON.stringify(ext_quiz.to_dict()))
	var after_ext := _store.load_quiz("Набор 001")
	_check(after_ext != null and after_ext.themes[0].name == "Внешнее редактирование с другой длиной", "cache invalidated on external edit")

	# Verify racy same-second same-size external edit (must NOT serve stale data!)
	var race_quiz := _make_playable_quiz("Набор 002")
	race_quiz.themes[0].name = "AAAA"
	_write_raw_text(_store.quiz_path("Набор 002"), JSON.stringify(race_quiz.to_dict()))
	var race_read1 := _store.load_quiz("Набор 002")
	race_quiz.themes[0].name = "BBBB"
	_write_raw_text(_store.quiz_path("Набор 002"), JSON.stringify(race_quiz.to_dict()))
	var race_read2 := _store.load_quiz("Набор 002")
	_check(
		race_read1 != null and race_read1.themes[0].name == "AAAA"
		and race_read2 != null and race_read2.themes[0].name == "BBBB",
		"racy same-second same-size external edit is never stale"
	)

	# Verify invalidation on delete_quiz
	var del_res := _store.delete_quiz("Набор 003")
	_check(del_res.ok and _store.load_quiz("Набор 003") == null, "cache invalidated on delete_quiz")


func _remove_dir_recursive(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for file_name in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	for dir_name in DirAccess.get_directories_at(path):
		_remove_dir_recursive(path.path_join(dir_name))
	DirAccess.remove_absolute(path)
