class_name SaveStore
extends Node

## Persistence boundary. UI never touches FileAccess directly.
##
## Storage layout:
##   user://quizzes/<id>.json  - user quizzes (compact schema 2, legacy auto-converted)
##   user://settings.json      - app preferences (compact JSON, legacy auto-converted)
##
## Older versions wrote to `./data` next to the executable. Those files are
## migrated once on startup, without overwriting newer data.

signal quizzes_changed

const QUIZZES_DIR := "user://quizzes"
const SETTINGS_PATH := "user://settings.json"
const QUIZ_EXTENSION := ".json"
const SETTINGS_SAVE_DEBOUNCE_SEC := 0.4

var settings: AppSettings
var last_error: String = ""
var save_stats: Dictionary = {
	"writes": 0,
	"skipped": 0,
	"bytes_written": 0,
	"upgraded": 0,
	"cache_hits": 0,
	"cache_misses": 0,
}

var _storage_root: String = "user://"
var _legacy_dirs_override: Array[String] = []
var _use_legacy_dirs_override: bool = false
var _quiz_cache: Dictionary = {}
var _settings_save_timer: Timer
var _settings_dirty: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_settings_timer()
	_ensure_directories()
	_migrate_legacy_data()
	settings = load_settings()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		flush_settings()


func _exit_tree() -> void:
	flush_settings()


## Configures an isolated storage root (primarily for headless tests).
## Public paths and behavior stay identical for the default `"user://"` root.
func set_storage_root(root: String, legacy_dirs: Array[String] = [], override_legacy_dirs: bool = false) -> void:
	flush_settings()
	_storage_root = "user://" if root.is_empty() else root
	_legacy_dirs_override = legacy_dirs.duplicate()
	_use_legacy_dirs_override = override_legacy_dirs
	_quiz_cache.clear()
	_ensure_directories()


func reset_stats() -> void:
	save_stats["writes"] = 0
	save_stats["skipped"] = 0
	save_stats["bytes_written"] = 0
	save_stats["upgraded"] = 0
	save_stats["cache_hits"] = 0
	save_stats["cache_misses"] = 0


func clear_cache() -> void:
	_quiz_cache.clear()


func has_pending_settings_save() -> bool:
	return _settings_dirty


func run_legacy_migration() -> void:
	_migrate_legacy_data()


func _quizzes_dir() -> String:
	if _storage_root == "user://":
		return QUIZZES_DIR
	return _storage_root.path_join("quizzes")


func _settings_path() -> String:
	if _storage_root == "user://":
		return SETTINGS_PATH
	return _storage_root.path_join("settings.json")


func _ensure_settings_timer() -> void:
	if _settings_save_timer != null and is_instance_valid(_settings_save_timer):
		return
	_settings_save_timer = Timer.new()
	_settings_save_timer.name = "SettingsSaveTimer"
	_settings_save_timer.one_shot = true
	_settings_save_timer.wait_time = SETTINGS_SAVE_DEBOUNCE_SEC
	_settings_save_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_settings_save_timer.timeout.connect(_on_settings_save_timeout)
	add_child(_settings_save_timer)


func _ensure_directories() -> void:
	var quizzes_dir := _quizzes_dir()
	if not DirAccess.dir_exists_absolute(quizzes_dir):
		var error := DirAccess.make_dir_recursive_absolute(quizzes_dir)
		if error != OK:
			push_error("Не удалось создать каталог сохранений: %s" % error_string(error))


func list_quizzes() -> Array[QuizSet]:
	var quizzes: Array[QuizSet] = []
	var quizzes_dir := _quizzes_dir()
	if not DirAccess.dir_exists_absolute(quizzes_dir):
		_quiz_cache.clear()
		return quizzes

	var seen_keys: Dictionary = {}
	for file_name in DirAccess.get_files_at(quizzes_dir):
		if not file_name.ends_with(QUIZ_EXTENSION):
			continue
		var id := file_name.get_basename()
		seen_keys[_safe_id(id)] = true
		var quiz := _load_quiz_internal(id, true)
		if quiz != null:
			quizzes.append(quiz)

	var stale_keys: Array[String] = []
	for cached_key in _quiz_cache.keys():
		var key_str := str(cached_key)
		if not seen_keys.has(key_str):
			stale_keys.append(key_str)
	for stale_key in stale_keys:
		_quiz_cache.erase(stale_key)

	quizzes.sort_custom(func(a: QuizSet, b: QuizSet) -> bool:
		return a.title.to_lower() < b.title.to_lower()
	)
	return quizzes


## The menu only offers finished quizzes. The editor uses list_quizzes() so
## drafts remain visible and editable.
func list_playable_quizzes() -> Array[QuizSet]:
	var playable: Array[QuizSet] = []
	for quiz in list_quizzes():
		if quiz.is_playable():
			playable.append(quiz)
	return playable


func load_quiz(id: String) -> QuizSet:
	return _load_quiz_internal(id, false)


func _load_quiz_internal(id: String, known_existing: bool) -> QuizSet:
	last_error = ""
	var safe_id := _safe_id(id)
	var path := quiz_path(id)
	if not known_existing and not FileAccess.file_exists(path):
		_quiz_cache.erase(safe_id)
		last_error = "Набор «%s» не найден" % id
		return null

	var size := FileAccess.get_size(path)
	if size < 0:
		_quiz_cache.erase(safe_id)
		last_error = "Набор «%s» не найден" % id
		return null
	if size == 0:
		_quiz_cache.erase(safe_id)
		last_error = "Файл пуст: %s" % path
		return null

	var mtime := FileAccess.get_modified_time(path)
	if _quiz_cache.has(safe_id):
		var entry: Dictionary = _quiz_cache[safe_id]
		if int(entry["mtime"]) == mtime and int(entry["size"]) == size and str(entry["path"]) == path and str(entry["id"]) == id:
			save_stats["cache_hits"] = int(save_stats["cache_hits"]) + 1
			var cached_quiz: QuizSet = entry["quiz"]
			return cached_quiz.clone()

	save_stats["cache_misses"] = int(save_stats["cache_misses"]) + 1

	var raw_text := FileAccess.get_file_as_string(path)
	if raw_text.is_empty():
		_quiz_cache.erase(safe_id)
		last_error = "Файл пуст: %s" % path
		return null

	var raw: Variant = _parse_json(raw_text, path)
	if raw == null:
		_quiz_cache.erase(safe_id)
		if last_error.is_empty():
			last_error = "Не удалось прочитать набор «%s»" % id
		return null

	var quiz := QuizSet.from_variant(raw, id)
	quiz.id = id
	if quiz.title.strip_edges().is_empty():
		quiz.title = id
	if not quiz.validate_structure().is_empty():
		_quiz_cache.erase(safe_id)
		last_error = "Файл набора «%s» повреждён или неполный" % id
		return null

	if _needs_quiz_upgrade(raw, raw_text):
		var writes_before := int(save_stats["writes"])
		var upgrade_result := _write_json(path, quiz.to_dict())
		if upgrade_result.ok:
			if int(save_stats["writes"]) > writes_before:
				save_stats["upgraded"] = int(save_stats["upgraded"]) + 1
			mtime = FileAccess.get_modified_time(path)
			size = FileAccess.get_size(path)
		else:
			push_warning("Не удалось обновить формат набора «%s»: %s" % [id, upgrade_result.message])

	# Only cache files whose mtime is strictly in the past (1-second resolution).
	# This prevents stale hits when an external writer modifies a file within the
	# same second with the exact same byte length (Git's racy-clean rule).
	var now_sec := int(Time.get_unix_time_from_system())
	if mtime > 0 and size > 0 and mtime < now_sec:
		_quiz_cache[safe_id] = {
			"id": id,
			"path": path,
			"mtime": mtime,
			"size": size,
			"quiz": quiz.clone(),
		}
	else:
		_quiz_cache.erase(safe_id)

	return quiz


func save_quiz(quiz: QuizSet, previous_id: String = "") -> OperationResult:
	quiz.title = quiz.title.strip_edges()
	var structure_errors := quiz.validate_structure()
	if not structure_errors.is_empty():
		return OperationResult.failure("Проверьте набор: %s" % structure_errors[0])

	var target_id := make_id(quiz.title)
	var same_case_insensitive := not previous_id.is_empty() and previous_id.to_lower() == target_id.to_lower()
	if previous_id != target_id and not same_case_insensitive and quiz_exists(target_id):
		return OperationResult.failure("Набор «%s» уже существует" % quiz.title)

	var renamed := false
	if same_case_insensitive and previous_id != target_id and quiz_exists(previous_id):
		var rename_error := DirAccess.rename_absolute(quiz_path(previous_id), quiz_path(target_id))
		if rename_error == OK:
			renamed = true

	var writes_before := int(save_stats["writes"])
	var write_result := _write_json(quiz_path(target_id), quiz.to_dict())
	if not write_result.ok:
		if renamed:
			DirAccess.rename_absolute(quiz_path(target_id), quiz_path(previous_id))
		return write_result
	var wrote := int(save_stats["writes"]) > writes_before

	var deleted_previous := false
	if not previous_id.is_empty() and not same_case_insensitive:
		if quiz_exists(previous_id) and _delete_file(quiz_path(previous_id)):
			deleted_previous = true

	_invalidate_quiz_cache(previous_id)
	_invalidate_quiz_cache(target_id)
	quiz.id = target_id
	if wrote or renamed or deleted_previous:
		quizzes_changed.emit()
	if quiz.is_playable():
		return OperationResult.success("Набор «%s» сохранён" % quiz.title)
	return OperationResult.success("Набор «%s» сохранён как черновик" % quiz.title)


func delete_quiz(id: String) -> OperationResult:
	if not quiz_exists(id):
		return OperationResult.failure("Набор не найден")
	if not _delete_file(quiz_path(id)):
		return OperationResult.failure("Не удалось удалить набор")
	_invalidate_quiz_cache(id)
	quizzes_changed.emit()
	return OperationResult.success("Набор удалён")


func quiz_exists(id: String) -> bool:
	return not id.is_empty() and FileAccess.file_exists(quiz_path(id))


func quiz_path(id: String) -> String:
	var safe_id := _safe_id(id)
	return _quizzes_dir().path_join(safe_id + QUIZ_EXTENSION)


func make_id(title: String) -> String:
	var cleaned := title.strip_edges()
	if cleaned.to_lower().ends_with(QUIZ_EXTENSION):
		cleaned = cleaned.left(cleaned.length() - QUIZ_EXTENSION.length()).strip_edges()
	for forbidden in ["<", ">", ":", "\"", "/", "\\", "|", "?", "*", "\n", "\r", "\t"]:
		cleaned = cleaned.replace(forbidden, " ")
	cleaned = cleaned.replace("..", "")
	cleaned = cleaned.rstrip(" .")
	if cleaned.length() > 80:
		cleaned = cleaned.left(80).rstrip(" .")
	return _safe_id(cleaned)


func load_settings() -> AppSettings:
	var path := _settings_path()
	if not FileAccess.file_exists(path):
		settings = AppSettings.new()
		return settings

	var raw_text := FileAccess.get_file_as_string(path)
	if raw_text.is_empty():
		last_error = "Файл пуст: %s" % path
		settings = AppSettings.new()
		return settings

	var raw: Variant = _parse_json(raw_text, path)
	if typeof(raw) != TYPE_DICTIONARY:
		settings = AppSettings.new()
		return settings

	settings = AppSettings.from_variant(raw)
	if _needs_settings_upgrade(raw, raw_text):
		var writes_before := int(save_stats["writes"])
		var upgrade_result := _write_json(path, settings.to_dict())
		if upgrade_result.ok:
			if int(save_stats["writes"]) > writes_before:
				save_stats["upgraded"] = int(save_stats["upgraded"]) + 1
		else:
			push_warning("Не удалось обновить формат настроек: %s" % upgrade_result.message)
	return settings


func save_settings() -> OperationResult:
	if _settings_save_timer != null and is_instance_valid(_settings_save_timer):
		_settings_save_timer.stop()
	_settings_dirty = false
	if settings == null:
		settings = AppSettings.new()
	return _write_json(_settings_path(), settings.to_dict())


## Schedules a debounced settings write (~0.4s) for high-frequency UI controls
## (sliders, color pickers, quiz selector). Pending writes are flushed on exit.
func schedule_settings_save() -> void:
	_settings_dirty = true
	if is_inside_tree():
		_ensure_settings_timer()
		_settings_save_timer.start(SETTINGS_SAVE_DEBOUNCE_SEC)
	else:
		flush_settings()


## Immediately commits any pending debounced settings write.
func flush_settings() -> OperationResult:
	if _settings_save_timer != null and is_instance_valid(_settings_save_timer):
		_settings_save_timer.stop()
	if not _settings_dirty:
		return OperationResult.success()
	_settings_dirty = false
	return save_settings()


func _on_settings_save_timeout() -> void:
	flush_settings()


func _invalidate_quiz_cache(id: String) -> void:
	if id.is_empty():
		return
	var target_lower := _safe_id(id).to_lower()
	var keys_to_erase: Array[String] = []
	for key in _quiz_cache.keys():
		var key_str := str(key)
		if key_str.to_lower() == target_lower:
			keys_to_erase.append(key_str)
	for key_str in keys_to_erase:
		_quiz_cache.erase(key_str)


func _safe_id(id: String) -> String:
	var safe := id.strip_edges().replace("\\", "/").get_file().replace("..", "")
	safe = safe.rstrip(" .")
	if safe.is_empty():
		safe = "набор"
	return safe


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		last_error = "Файл пуст: %s" % path
		return null
	return _parse_json(text, path)


func _parse_json(text: String, path: String) -> Variant:
	var json := JSON.new()
	var error := json.parse(text)
	if error != OK:
		last_error = "Ошибка JSON в %s (строка %d): %s" % [path, json.get_error_line(), json.get_error_message()]
		return null
	return json.data


func _is_pretty_json(raw_text: String) -> bool:
	# RFC 8259 forbids unescaped control characters inside strings, so literal
	# newlines or tabs only occur in formatted (pretty-printed) JSON.
	return raw_text.contains("\n") or raw_text.contains("\r") or raw_text.contains("\t")


func _needs_quiz_upgrade(raw: Variant, raw_text: String) -> bool:
	return _is_legacy_quiz(raw) or _is_pretty_json(raw_text)


func _is_legacy_quiz(raw: Variant) -> bool:
	if typeof(raw) != TYPE_DICTIONARY:
		return true
	var data: Dictionary = raw
	if not data.has("schema"):
		return true
	var raw_schema: Variant = data["schema"]
	if typeof(raw_schema) != TYPE_INT and typeof(raw_schema) != TYPE_FLOAT:
		return true
	if int(raw_schema) != QuizSet.SCHEMA_VERSION or float(raw_schema) != float(QuizSet.SCHEMA_VERSION):
		return true
	if data.has("id"):
		return true
	if not data.has("title") or typeof(data["title"]) != TYPE_STRING or str(data["title"]).strip_edges().is_empty():
		return true
	if not data.has("version") or typeof(data["version"]) != TYPE_STRING:
		return true

	var raw_themes: Variant = data.get("themes", null)
	if typeof(raw_themes) != TYPE_ARRAY:
		return true
	var themes_arr: Array = raw_themes
	for theme_item in themes_arr:
		if typeof(theme_item) != TYPE_DICTIONARY:
			return true
		var theme_dict: Dictionary = theme_item
		if not theme_dict.has("name") or typeof(theme_dict["name"]) != TYPE_STRING:
			return true
		var raw_questions: Variant = theme_dict.get("questions", null)
		if typeof(raw_questions) != TYPE_ARRAY:
			return true
		var questions_arr: Array = raw_questions
		for q_item in questions_arr:
			if _is_legacy_question(q_item):
				return true
	return false


func _is_legacy_question(raw_q: Variant) -> bool:
	if typeof(raw_q) != TYPE_DICTIONARY:
		return true
	var q: Dictionary = raw_q
	if not q.has("type") or typeof(q["type"]) != TYPE_STRING:
		return true
	var q_type: String = str(q["type"])
	if q_type != "text" and q_type != "choice":
		return true
	if not q.has("text") or typeof(q["text"]) != TYPE_STRING:
		return true
	if q_type == "text":
		if not q.has("answer") or typeof(q["answer"]) != TYPE_STRING:
			return true
		if q.has("options") or q.has("correct"):
			return true
	else:
		if q.has("answer"):
			return true
		if not q.has("options") or typeof(q["options"]) != TYPE_ARRAY:
			return true
		if not q.has("correct"):
			return true
		var raw_correct: Variant = q["correct"]
		if typeof(raw_correct) != TYPE_INT and typeof(raw_correct) != TYPE_FLOAT:
			return true
	return false


func _needs_settings_upgrade(raw: Variant, raw_text: String) -> bool:
	if typeof(raw) != TYPE_DICTIONARY:
		return false
	var data: Dictionary = raw
	var recognized := (
		data.has("color")
		or data.has("background")
		or data.has("fullscreen")
		or data.has("ui_scale")
		or data.has("team_count")
		or data.has("last_quiz_id")
	)
	if not recognized:
		return false
	if data.has("color"):
		return true
	for key in ["background", "fullscreen", "ui_scale", "team_count", "last_quiz_id"]:
		if not data.has(key):
			return true
	return _is_pretty_json(raw_text)


func _write_json(path: String, data: Variant) -> OperationResult:
	var directory := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		var dir_error := DirAccess.make_dir_recursive_absolute(directory)
		if dir_error != OK:
			return OperationResult.failure("Не удалось создать каталог: %s" % error_string(dir_error))

	var payload := JSON.stringify(data)
	if FileAccess.file_exists(path):
		var existing := FileAccess.get_file_as_string(path)
		if existing == payload:
			save_stats["skipped"] = int(save_stats["skipped"]) + 1
			return OperationResult.success()

	var tmp_path := "%s.tmp" % path
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		var open_error := FileAccess.get_open_error()
		return OperationResult.failure("Не удалось открыть временный файл для записи: %s" % error_string(open_error))

	file.store_string(payload)
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		_cleanup_temp_file(tmp_path)
		return OperationResult.failure("Не удалось записать файл: %s" % error_string(write_error))

	var replace_error := _replace_file_atomically(tmp_path, path)
	if replace_error != OK:
		_cleanup_temp_file(tmp_path)
		return OperationResult.failure("Не удалось заменить файл сохранения: %s" % error_string(replace_error))

	save_stats["writes"] = int(save_stats["writes"]) + 1
	save_stats["bytes_written"] = int(save_stats["bytes_written"]) + payload.to_utf8_buffer().size()
	return OperationResult.success()


func _replace_file_atomically(tmp_path: String, target_path: String) -> Error:
	var error := DirAccess.rename_absolute(tmp_path, target_path)
	if error == OK:
		return OK

	# Safe fallback if rename-over-existing fails on a given filesystem/platform:
	# move existing target to a backup, move tmp into place, then delete backup
	# (or restore backup if the second rename fails).
	if not FileAccess.file_exists(target_path):
		return error

	var backup_path := "%s.bak" % target_path
	_cleanup_temp_file(backup_path)
	var backup_error := DirAccess.rename_absolute(target_path, backup_path)
	if backup_error != OK:
		return error

	var retry_error := DirAccess.rename_absolute(tmp_path, target_path)
	if retry_error == OK:
		_cleanup_temp_file(backup_path)
		return OK

	DirAccess.rename_absolute(backup_path, target_path)
	return retry_error


func _cleanup_temp_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _delete_file(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return true
	var error := DirAccess.remove_absolute(path)
	if error != OK:
		last_error = "Не удалось удалить файл: %s" % error_string(error)
		return false
	return true


func _migrate_legacy_data() -> void:
	var migrated := false
	var settings_target := _settings_path()
	for legacy_dir in _legacy_data_dirs():
		if not DirAccess.dir_exists_absolute(legacy_dir):
			continue

		if not FileAccess.file_exists(settings_target):
			for legacy_name in ["settings.json", "settings"]:
				var legacy_settings := legacy_dir.path_join(legacy_name)
				if not FileAccess.file_exists(legacy_settings):
					continue
				var raw_settings: Variant = _read_json(legacy_settings)
				if typeof(raw_settings) == TYPE_DICTIONARY:
					_write_json(settings_target, AppSettings.from_variant(raw_settings).to_dict())
					break

		for file_name in DirAccess.get_files_at(legacy_dir):
			if not file_name.ends_with(QUIZ_EXTENSION):
				continue
			if file_name.to_lower() == "settings.json":
				continue
			var id := file_name.get_basename()
			if quiz_exists(id):
				continue
			var raw_quiz: Variant = _read_json(legacy_dir.path_join(file_name))
			if raw_quiz == null:
				continue
			var quiz := QuizSet.from_variant(raw_quiz, id)
			if not quiz.validate_structure().is_empty():
				continue
			if quiz.title.strip_edges().is_empty():
				quiz.title = id
			if _write_json(quiz_path(id), quiz.to_dict()).ok:
				_invalidate_quiz_cache(id)
				migrated = true

	if migrated:
		quizzes_changed.emit()


func _legacy_data_dirs() -> Array[String]:
	if _use_legacy_dirs_override:
		return _legacy_dirs_override.duplicate()
	var dirs: Array[String] = []
	_add_unique_dir(dirs, OS.get_executable_path().get_base_dir().path_join("data"))
	_add_unique_dir(dirs, ProjectSettings.globalize_path("res://").path_join("data"))
	if OS.has_feature("editor"):
		_add_unique_dir(dirs, ProjectSettings.globalize_path("res://data"))
	return dirs


func _add_unique_dir(dirs: Array[String], directory: String) -> void:
	var normalized := directory.replace("\\", "/").to_lower()
	for existing in dirs:
		if existing.replace("\\", "/").to_lower() == normalized:
			return
	dirs.append(directory)
