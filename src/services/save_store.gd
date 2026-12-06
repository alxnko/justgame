class_name SaveStore
extends Node

## Persistence boundary. UI never touches FileAccess directly.
##
## Portable storage layout (default `<project>/data` in editor, `<exe_dir>/data` in export;
## falls back to `user://justgame_data` if the portable directory is not writable):
##   <root>/quizzes/<id>.json          - user quizzes (compact schema 2, legacy auto-converted)
##   <root>/media/<id>/<hash>.webp     - inline quiz images
##   <root>/backgrounds/<hash>.webp    - user background images
##   <root>/settings.json              - app preferences (compact JSON, legacy auto-converted)
##
## Older versions wrote to `user://` or flat `./data/<id>.json`. Those files are
## migrated non-destructively on startup without overwriting newer data.

signal quizzes_changed

const QUIZZES_DIR := "user://quizzes"
const SETTINGS_PATH := "user://settings.json"
const FALLBACK_STORAGE_ROOT := "user://justgame_data"
const USER_LEGACY_ROOT := "user://"
const LEGACY_BACKUP_DIR_NAME := "_legacy_backup"
const QUIZ_EXTENSION := ".json"
const SETTINGS_SAVE_DEBOUNCE_SEC := 0.4
const MAX_ID_LENGTH := 80
const WINDOWS_RESERVED_NAMES: Array[String] = [
	"con", "prn", "aux", "nul",
	"com1", "com2", "com3", "com4", "com5", "com6", "com7", "com8", "com9",
	"lpt1", "lpt2", "lpt3", "lpt4", "lpt5", "lpt6", "lpt7", "lpt8", "lpt9",
]

var settings: AppSettings
var last_error: String = ""
var save_stats: Dictionary = {
	"writes": 0,
	"skipped": 0,
	"bytes_written": 0,
	"upgraded": 0,
	"cache_hits": 0,
	"cache_misses": 0,
	"media_cache_hits": 0,
	"media_cache_misses": 0,
}

var storage_root: String:
	get:
		return _storage_root

var storage_path: String:
	get:
		return ProjectSettings.globalize_path(_storage_root)

var is_portable: bool:
	get:
		return _is_portable

var storage_fallback: bool:
	get:
		return _storage_fallback

var _storage_root: String = ""
var _is_portable: bool = false
var _storage_fallback: bool = false
var _legacy_dirs_override: Array[String] = []
var _use_legacy_dirs_override: bool = false
var _quiz_cache: Dictionary = {}
var _summary_cache: Dictionary = {}
var _media: MediaStore = MediaStore.new()
var _settings_save_timer: Timer
var _settings_dirty: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_settings_timer()
	_resolve_default_storage_root()
	_media.set_root(_storage_root)
	_ensure_directories()
	_migrate_legacy_data()
	settings = load_settings()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		flush_settings()


func _exit_tree() -> void:
	flush_settings()


## Configures an isolated storage root (primarily for headless tests).
## Passing an empty root restores the default portable/fallback resolution.
func set_storage_root(root: String, legacy_dirs: Array[String] = [], override_legacy_dirs: bool = false) -> void:
	flush_settings()
	if root.is_empty():
		_resolve_default_storage_root()
	else:
		_storage_root = root
		_is_portable = not root.begins_with("user://") and not root.begins_with("res://")
		_storage_fallback = false
	_legacy_dirs_override = legacy_dirs.duplicate()
	_use_legacy_dirs_override = override_legacy_dirs
	_quiz_cache.clear()
	_summary_cache.clear()
	_media.set_root(_storage_root)
	_ensure_directories()


## Resolves `portable_candidate` with the writability probe, falling back to
## `fallback_root` if the candidate cannot be written. Returns true when portable.
func probe_portable_root(portable_candidate: String, fallback_root: String = FALLBACK_STORAGE_ROOT) -> bool:
	flush_settings()
	_apply_portable_or_fallback(portable_candidate, fallback_root)
	_quiz_cache.clear()
	_summary_cache.clear()
	_media.set_root(_storage_root)
	_ensure_directories()
	return _is_portable


func reset_stats() -> void:
	save_stats["writes"] = 0
	save_stats["skipped"] = 0
	save_stats["bytes_written"] = 0
	save_stats["upgraded"] = 0
	save_stats["cache_hits"] = 0
	save_stats["cache_misses"] = 0
	save_stats["media_cache_hits"] = 0
	save_stats["media_cache_misses"] = 0
	_media.reset_cache_stats()


func clear_cache() -> void:
	_quiz_cache.clear()
	_summary_cache.clear()
	_media.clear_cache()


func clear_media_cache() -> void:
	_media.clear_cache()


func media_cache_hits() -> int:
	return _media.cache_hits


func media_cache_misses() -> int:
	return _media.cache_misses


func media_cache_size() -> int:
	return _media.cache_size()


func invalidate_media_for_quiz(quiz_id: String) -> void:
	_media.invalidate_quiz_cache(quiz_id)


func has_pending_settings_save() -> bool:
	return _settings_dirty


func run_legacy_migration() -> void:
	_migrate_legacy_data()


func migrate_from_user_root(user_root: String) -> bool:
	var migrated := _migrate_from_user_root_internal(user_root)
	if migrated:
		quizzes_changed.emit()
	return migrated


# ---------------------------------------------------------------------------
# Media & backgrounds API (delegates to MediaStore)
# ---------------------------------------------------------------------------

func media_root() -> String:
	return _media.media_root()


func media_dir(quiz_id: String) -> String:
	return _media.media_dir(quiz_id)


func media_path(quiz_id: String, filename: String) -> String:
	return _media.media_path(quiz_id, filename)


func media_exists(quiz_id: String, filename: String) -> bool:
	return _media.media_exists(quiz_id, filename)


func import_media(quiz_id: String, source_path: String) -> OperationResult:
	return _media.import_media(quiz_id, source_path)


func import_media_async(quiz_id: String, source_path: String, on_done: Callable) -> void:
	_media.import_media_async(quiz_id, source_path, on_done)


func load_media_texture(quiz_id: String, filename: String) -> Texture2D:
	var tex := _media.load_media_texture(quiz_id, filename)
	_sync_media_stats()
	return tex


func prune_media(quiz_id: String, keep: PackedStringArray) -> OperationResult:
	return _media.prune_media(quiz_id, keep)


func backgrounds_dir() -> String:
	return _media.backgrounds_dir()


func background_path(filename: String) -> String:
	return _media.background_path(filename)


func import_background(source_path: String) -> OperationResult:
	return _media.import_background(source_path)


func import_background_async(source_path: String, on_done: Callable) -> void:
	_media.import_background_async(source_path, on_done)


func load_background_texture(filename: String) -> Texture2D:
	var tex := _media.load_background_texture(filename)
	_sync_media_stats()
	return tex


func delete_background(filename: String) -> OperationResult:
	return _media.delete_background(filename)


# ---------------------------------------------------------------------------
# Single-quiz bundle export / import (delegates to QuizBundle)
# ---------------------------------------------------------------------------

func export_quiz_bundle(quiz_id: String, dest_path: String) -> OperationResult:
	return QuizBundle.export_quiz_bundle(self, quiz_id, dest_path)


func import_quiz_bundle(src_path: String) -> OperationResult:
	return QuizBundle.import_quiz_bundle(self, src_path)


## Internal helper used by QuizBundle after staging media for an imported quiz.
func write_imported_quiz(target_id: String, quiz: QuizSet) -> OperationResult:
	var write_result := _write_json(quiz_path(target_id), quiz.to_dict())
	if not write_result.ok:
		return write_result
	_invalidate_quiz_cache(target_id)
	_media.invalidate_quiz_cache(target_id)
	quiz.id = target_id
	quizzes_changed.emit()
	return OperationResult.success("Набор импортирован", target_id)


# ---------------------------------------------------------------------------
# Quiz persistence
# ---------------------------------------------------------------------------

func _resolve_default_storage_root() -> void:
	var portable_candidate := _default_portable_dir()
	_apply_portable_or_fallback(portable_candidate, FALLBACK_STORAGE_ROOT)


func _default_portable_dir() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://").path_join("data")
	return OS.get_executable_path().get_base_dir().path_join("data")


func _apply_portable_or_fallback(portable_candidate: String, fallback_root: String) -> void:
	if _probe_dir_writable(portable_candidate):
		_storage_root = portable_candidate
		_is_portable = true
		_storage_fallback = false
	else:
		_storage_root = fallback_root
		_is_portable = false
		_storage_fallback = true


func _probe_dir_writable(dir_path: String) -> bool:
	if dir_path.strip_edges().is_empty():
		return false
	if FileAccess.file_exists(dir_path):
		return false
	var parent := dir_path.get_base_dir()
	if not parent.is_empty() and parent != dir_path and FileAccess.file_exists(parent):
		return false
	if not DirAccess.dir_exists_absolute(dir_path):
		var mk_err := DirAccess.make_dir_recursive_absolute(dir_path)
		if mk_err != OK:
			return false
	var probe_path := dir_path.path_join(".write_test")
	var file := FileAccess.open(probe_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string("ok")
	file.flush()
	var write_err := file.get_error()
	file.close()
	if FileAccess.file_exists(probe_path):
		DirAccess.remove_absolute(probe_path)
	return write_err == OK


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
		_summary_cache.clear()
		return quizzes

	var seen_keys: Dictionary = {}
	for file_name in DirAccess.get_files_at(quizzes_dir):
		if not file_name.to_lower().ends_with(QUIZ_EXTENSION):
			continue
		var id := file_name.left(file_name.length() - QUIZ_EXTENSION.length())
		if id.strip_edges().is_empty():
			continue
		var path := quizzes_dir.path_join(file_name)
		var cache_key := file_name.to_lower()
		seen_keys[cache_key] = true
		var quiz := _load_quiz_from_path(id, path, cache_key, true)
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


## Lightweight quiz metadata list cached by (path, mtime, size) without cloning full QuizSets.
func list_quiz_summaries() -> Array[Dictionary]:
	var summaries: Array[Dictionary] = []
	var quizzes_dir := _quizzes_dir()
	if not DirAccess.dir_exists_absolute(quizzes_dir):
		_summary_cache.clear()
		return summaries

	var seen_keys: Dictionary = {}
	var now_sec := int(Time.get_unix_time_from_system())
	for file_name in DirAccess.get_files_at(quizzes_dir):
		if not file_name.to_lower().ends_with(QUIZ_EXTENSION):
			continue
		var id := file_name.left(file_name.length() - QUIZ_EXTENSION.length())
		if id.strip_edges().is_empty():
			continue
		var path := quizzes_dir.path_join(file_name)
		var cache_key := file_name.to_lower()
		seen_keys[cache_key] = true

		var size := FileAccess.get_size(path)
		if size <= 0:
			_summary_cache.erase(cache_key)
			continue
		var mtime := FileAccess.get_modified_time(path)

		if _summary_cache.has(cache_key):
			var s_entry: Dictionary = _summary_cache[cache_key]
			if int(s_entry["mtime"]) == mtime and int(s_entry["size"]) == size and str(s_entry["path"]) == path and str(s_entry["id"]) == id:
				var cached_summary: Dictionary = s_entry["data"]
				summaries.append(cached_summary.duplicate())
				continue

		var summary_dict: Dictionary = {}
		if _quiz_cache.has(cache_key):
			var q_entry: Dictionary = _quiz_cache[cache_key]
			if int(q_entry["mtime"]) == mtime and int(q_entry["size"]) == size and str(q_entry["path"]) == path and str(q_entry["id"]) == id:
				var cached_quiz: QuizSet = q_entry["quiz"]
				summary_dict = _build_quiz_summary(cached_quiz)

		if summary_dict.is_empty():
			var loaded := _load_quiz_from_path(id, path, cache_key, true)
			if loaded == null:
				_summary_cache.erase(cache_key)
				continue
			summary_dict = _build_quiz_summary(loaded)
			# Re-read mtime/size in case _load_quiz_from_path upgraded the file.
			mtime = FileAccess.get_modified_time(path)
			size = FileAccess.get_size(path)

		if mtime > 0 and size > 0 and mtime < now_sec:
			_summary_cache[cache_key] = {
				"id": id,
				"path": path,
				"mtime": mtime,
				"size": size,
				"data": summary_dict.duplicate(),
			}
		else:
			_summary_cache.erase(cache_key)
		summaries.append(summary_dict)

	var stale_keys: Array[String] = []
	for cached_key in _summary_cache.keys():
		var key_str := str(cached_key)
		if not seen_keys.has(key_str):
			stale_keys.append(key_str)
	for stale_key in stale_keys:
		_summary_cache.erase(stale_key)

	summaries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("title", "")).to_lower() < str(b.get("title", "")).to_lower()
	)
	return summaries


func _build_quiz_summary(quiz: QuizSet) -> Dictionary:
	return {
		"id": quiz.id,
		"title": quiz.title,
		"summary": quiz.summary_text(),
		"theme_count": quiz.themes.size(),
		"question_count": quiz.total_questions(),
		"playable": quiz.is_playable(),
	}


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
	if id.strip_edges().is_empty():
		last_error = "Не указан идентификатор набора"
		return null
	var path := quiz_path(id)
	if not known_existing and not FileAccess.file_exists(path):
		var actual_file := _find_existing_quiz_filename(id)
		if actual_file.is_empty():
			_invalidate_quiz_cache(id)
			last_error = "Набор «%s» не найден" % id
			return null
		path = _quizzes_dir().path_join(actual_file)
	var cache_key := path.get_file().to_lower()
	return _load_quiz_from_path(id, path, cache_key, known_existing)


func _load_quiz_from_path(id: String, path: String, cache_key: String, known_existing: bool) -> QuizSet:
	last_error = ""
	if not known_existing and not FileAccess.file_exists(path):
		_quiz_cache.erase(cache_key)
		_summary_cache.erase(cache_key)
		last_error = "Набор «%s» не найден" % id
		return null

	var size := FileAccess.get_size(path)
	if size < 0:
		_quiz_cache.erase(cache_key)
		_summary_cache.erase(cache_key)
		last_error = "Набор «%s» не найден" % id
		return null
	if size == 0:
		_quiz_cache.erase(cache_key)
		_summary_cache.erase(cache_key)
		last_error = "Файл пуст: %s" % path
		return null

	var mtime := FileAccess.get_modified_time(path)
	if _quiz_cache.has(cache_key):
		var entry: Dictionary = _quiz_cache[cache_key]
		if int(entry["mtime"]) == mtime and int(entry["size"]) == size and str(entry["path"]).to_lower() == path.to_lower() and str(entry["id"]) == id:
			save_stats["cache_hits"] = int(save_stats["cache_hits"]) + 1
			var cached_quiz: QuizSet = entry["quiz"]
			return cached_quiz.clone()

	save_stats["cache_misses"] = int(save_stats["cache_misses"]) + 1

	var raw_text := FileAccess.get_file_as_string(path)
	if raw_text.is_empty():
		_quiz_cache.erase(cache_key)
		_summary_cache.erase(cache_key)
		last_error = "Файл пуст: %s" % path
		return null

	var raw: Variant = _parse_json(raw_text, path)
	if raw == null:
		_quiz_cache.erase(cache_key)
		_summary_cache.erase(cache_key)
		if last_error.is_empty():
			last_error = "Не удалось прочитать набор «%s»" % id
		return null

	if _has_corrupt_quiz_entries(raw):
		_quiz_cache.erase(cache_key)
		_summary_cache.erase(cache_key)
		last_error = "Файл набора «%s» содержит повреждённые записи" % id
		return null

	var quiz := QuizSet.from_variant(raw, id)
	quiz.id = id
	if quiz.title.strip_edges().is_empty():
		quiz.title = id
	if not quiz.validate_structure().is_empty():
		_quiz_cache.erase(cache_key)
		_summary_cache.erase(cache_key)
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
		_quiz_cache[cache_key] = {
			"id": id,
			"path": path,
			"mtime": mtime,
			"size": size,
			"quiz": quiz.clone(),
		}
	else:
		_quiz_cache.erase(cache_key)

	return quiz


func save_quiz(quiz: QuizSet, previous_id: String = "") -> OperationResult:
	quiz.title = quiz.title.strip_edges()
	var structure_errors := quiz.validate_structure()
	if not structure_errors.is_empty():
		return OperationResult.failure("Проверьте набор: %s" % structure_errors[0])

	var target_id := make_id(quiz.title)
	var same_case_insensitive := not previous_id.is_empty() and _safe_id(previous_id).to_lower() == target_id.to_lower()
	if previous_id != target_id and not same_case_insensitive and quiz_exists(target_id):
		return OperationResult.failure("Набор «%s» уже существует" % quiz.title)

	var renamed := false
	var renamed_from_path := ""
	if same_case_insensitive and previous_id != target_id and quiz_exists(previous_id):
		var prev_file := _find_existing_quiz_filename(previous_id)
		renamed_from_path = _quizzes_dir().path_join(prev_file) if not prev_file.is_empty() else quiz_path(previous_id)
		var rename_error := DirAccess.rename_absolute(renamed_from_path, quiz_path(target_id))
		if rename_error != OK:
			return OperationResult.failure("Не удалось переименовать файл набора: %s" % error_string(rename_error))
		renamed = true

	var media_tx: Dictionary = {"ok": true, "mode": "none"}
	if not previous_id.is_empty() and previous_id != target_id:
		media_tx = _media.move_quiz_media(previous_id, target_id)
		if not bool(media_tx.get("ok", false)):
			if renamed:
				DirAccess.rename_absolute(quiz_path(target_id), renamed_from_path)
			return OperationResult.failure(str(media_tx.get("error", "Не удалось перенести медиафайлы набора")))

	var writes_before := int(save_stats["writes"])
	var write_result := _write_json(quiz_path(target_id), quiz.to_dict())
	if not write_result.ok:
		_media.rollback_media_move(media_tx)
		if renamed:
			DirAccess.rename_absolute(quiz_path(target_id), renamed_from_path)
		return write_result
	var wrote := int(save_stats["writes"]) > writes_before

	_media.commit_media_move(media_tx)

	var deleted_previous := false
	if not previous_id.is_empty() and not same_case_insensitive:
		var old_path := _resolve_existing_quiz_path(previous_id)
		if not old_path.is_empty() and _delete_file(old_path):
			deleted_previous = true

	_invalidate_quiz_cache(previous_id)
	_invalidate_quiz_cache(target_id)
	quiz.id = target_id
	if wrote or renamed or deleted_previous or str(media_tx.get("mode", "none")) != "none":
		quizzes_changed.emit()
	if quiz.is_playable():
		return OperationResult.success("Набор «%s» сохранён" % quiz.title, target_id)
	return OperationResult.success("Набор «%s» сохранён как черновик" % quiz.title, target_id)


func duplicate_quiz(id: String) -> OperationResult:
	var source := load_quiz(id)
	if source == null:
		return OperationResult.failure("Набор не найден")

	var copy := source.clone()
	copy.title = _unique_duplicate_title(source.title)
	var target_id := make_id(copy.title)
	if quiz_exists(target_id):
		return OperationResult.failure("Набор «%s» уже существует" % copy.title)

	var copy_media_res := _media.copy_quiz_media(source.id, target_id)
	if not copy_media_res.ok:
		return copy_media_res

	var write_result := _write_json(quiz_path(target_id), copy.to_dict())
	if not write_result.ok:
		_media.delete_quiz_media(target_id)
		return write_result

	_invalidate_quiz_cache(target_id)
	copy.id = target_id
	quizzes_changed.emit()
	return OperationResult.success("Создана копия «%s»" % copy.title, target_id)


func delete_quiz(id: String) -> OperationResult:
	if not quiz_exists(id):
		return OperationResult.failure("Набор не найден")
	var target_path := _resolve_existing_quiz_path(id)
	if target_path.is_empty():
		target_path = quiz_path(id)
	if not _delete_file(target_path):
		return OperationResult.failure("Не удалось удалить набор")
	_media.delete_quiz_media(id)
	_invalidate_quiz_cache(id)
	quizzes_changed.emit()
	return OperationResult.success("Набор удалён")


func quiz_exists(id: String) -> bool:
	if id.strip_edges().is_empty():
		return false
	if FileAccess.file_exists(quiz_path(id)):
		return true
	return not _find_existing_quiz_filename(id).is_empty()


func _find_existing_quiz_filename(id: String) -> String:
	if id.strip_edges().is_empty():
		return ""
	var quizzes_dir := _quizzes_dir()
	if not DirAccess.dir_exists_absolute(quizzes_dir):
		return ""
	var target_lower := (_safe_id(id) + QUIZ_EXTENSION).to_lower()
	for file_name in DirAccess.get_files_at(quizzes_dir):
		if file_name.to_lower() == target_lower:
			return file_name
	return ""


func _resolve_existing_quiz_path(id: String) -> String:
	var actual_file := _find_existing_quiz_filename(id)
	if not actual_file.is_empty():
		return _quizzes_dir().path_join(actual_file)
	var fallback_path := quiz_path(id)
	if FileAccess.file_exists(fallback_path):
		return fallback_path
	return ""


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
	if cleaned.length() > MAX_ID_LENGTH:
		cleaned = cleaned.left(MAX_ID_LENGTH).rstrip(" .")
	return _safe_id(cleaned)


func _unique_duplicate_title(base_title: String) -> String:
	var clean := base_title.strip_edges()
	if clean.is_empty():
		clean = "Набор"
	var candidate := _fit_title_with_suffix(clean, " (копия)")
	if not quiz_exists(make_id(candidate)):
		return candidate
	var index := 2
	while index < 10000:
		candidate = _fit_title_with_suffix(clean, " (копия %d)" % index)
		if not quiz_exists(make_id(candidate)):
			return candidate
		index += 1
	return _fit_title_with_suffix(clean, " (копия %d)" % Time.get_ticks_usec())


func _fit_title_with_suffix(base: String, suffix: String) -> String:
	if base.length() + suffix.length() <= MAX_ID_LENGTH:
		return base + suffix
	var max_base := maxi(1, MAX_ID_LENGTH - suffix.length())
	return base.left(max_base).rstrip(" .") + suffix


# ---------------------------------------------------------------------------
# Settings persistence
# ---------------------------------------------------------------------------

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
	if settings == null:
		settings = AppSettings.new()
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


# ---------------------------------------------------------------------------
# Session snapshot persistence (<storage_root>/session.json)
# ---------------------------------------------------------------------------

func session_path() -> String:
	if _storage_root == "user://":
		return "user://session.json"
	return _storage_root.path_join("session.json")


func save_session(session: GameSession) -> OperationResult:
	if session == null or session.quiz == null or session.teams.is_empty():
		return OperationResult.failure("Некорректная сессия для сохранения")
	return _write_json(session_path(), session.to_dict())


func load_session() -> GameSession:
	var path := session_path()
	if not FileAccess.file_exists(path):
		return null
	var raw: Variant = _read_json(path)
	if raw == null:
		return null
	return GameSession.from_variant(raw)


func clear_session() -> void:
	_delete_file(session_path())


func has_saved_session() -> bool:
	var path := session_path()
	if not FileAccess.file_exists(path):
		return false
	if FileAccess.get_size(path) <= 0:
		return false
	return load_session() != null


func _sync_media_stats() -> void:
	save_stats["media_cache_hits"] = _media.cache_hits
	save_stats["media_cache_misses"] = _media.cache_misses


func _invalidate_quiz_cache(id: String) -> void:
	if id.strip_edges().is_empty():
		return
	var target_lower := (_safe_id(id) + QUIZ_EXTENSION).to_lower()
	var raw_lower := (id + QUIZ_EXTENSION).to_lower()
	var keys_to_erase: Array[String] = []
	for key in _quiz_cache.keys():
		var key_str := str(key)
		if key_str == target_lower or key_str == raw_lower:
			keys_to_erase.append(key_str)
	for key_str in keys_to_erase:
		_quiz_cache.erase(key_str)
	_summary_cache.erase(target_lower)
	_summary_cache.erase(raw_lower)


func _safe_id(id: String) -> String:
	var safe := id.strip_edges().replace("\\", "/").get_file().replace("..", "")
	safe = safe.rstrip(" .")
	if safe.is_empty():
		safe = "набор"
	if _is_windows_reserved_name(safe):
		safe = "_" + safe
	return safe


static func _is_windows_reserved_name(name: String) -> bool:
	var base := name
	var dot_idx := base.find(".")
	if dot_idx >= 0:
		base = base.left(dot_idx)
	return WINDOWS_RESERVED_NAMES.has(base.strip_edges().to_lower())


func _read_json(path: String) -> Variant:
	## A crash between moving the old file aside and renaming the new one leaves
	## only the backup; restore it instead of pretending the quiz was deleted.
	if not FileAccess.file_exists(path):
		MediaStore.recover_backup(path)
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
	if _is_future_schema(raw):
		return false
	if _has_corrupt_quiz_entries(raw) or _has_unrecognized_question_type(raw):
		return false
	return _is_legacy_quiz(raw) or _is_pretty_json(raw_text)


func _is_future_schema(raw: Variant) -> bool:
	if typeof(raw) != TYPE_DICTIONARY:
		return false
	var data: Dictionary = raw
	if not data.has("schema"):
		return false
	var raw_schema: Variant = data["schema"]
	if typeof(raw_schema) != TYPE_INT and typeof(raw_schema) != TYPE_FLOAT:
		return false
	return int(raw_schema) > QuizSet.SCHEMA_VERSION


func _has_corrupt_quiz_entries(raw: Variant) -> bool:
	if typeof(raw) == TYPE_DICTIONARY:
		var data: Dictionary = raw
		var raw_themes: Variant = data.get("themes", null)
		if typeof(raw_themes) != TYPE_ARRAY:
			return true
		var themes_arr: Array = raw_themes
		for theme_item in themes_arr:
			if typeof(theme_item) != TYPE_DICTIONARY:
				return true
			var theme_dict: Dictionary = theme_item
			var raw_questions: Variant = theme_dict.get("questions", null)
			if typeof(raw_questions) != TYPE_ARRAY:
				return true
			var questions_arr: Array = raw_questions
			for q_item in questions_arr:
				if typeof(q_item) != TYPE_DICTIONARY:
					return true
		return false
	if typeof(raw) == TYPE_ARRAY:
		var values: Array = raw
		var start := 0
		if not values.is_empty() and typeof(values[0]) == TYPE_STRING:
			start = 1
		for index in range(start, values.size()):
			var theme_entry: Variant = values[index]
			if typeof(theme_entry) != TYPE_ARRAY:
				return true
			var theme_arr: Array = theme_entry
			for q_idx in range(1, theme_arr.size()):
				if typeof(theme_arr[q_idx]) != TYPE_DICTIONARY:
					return true
		return false
	return true


func _has_unrecognized_question_type(raw: Variant) -> bool:
	if typeof(raw) == TYPE_DICTIONARY:
		var data: Dictionary = raw
		var raw_themes: Variant = data.get("themes", null)
		if typeof(raw_themes) != TYPE_ARRAY:
			return false
		var themes_arr: Array = raw_themes
		for theme_item in themes_arr:
			if typeof(theme_item) != TYPE_DICTIONARY:
				continue
			var theme_dict: Dictionary = theme_item
			var raw_questions: Variant = theme_dict.get("questions", null)
			if typeof(raw_questions) != TYPE_ARRAY:
				continue
			var questions_arr: Array = raw_questions
			for q_item in questions_arr:
				if typeof(q_item) == TYPE_DICTIONARY and _is_unrecognized_question_type(q_item):
					return true
	elif typeof(raw) == TYPE_ARRAY:
		var values: Array = raw
		var start := 1 if (not values.is_empty() and typeof(values[0]) == TYPE_STRING) else 0
		for index in range(start, values.size()):
			var theme_entry: Variant = values[index]
			if typeof(theme_entry) != TYPE_ARRAY:
				continue
			var theme_arr: Array = theme_entry
			for q_idx in range(1, theme_arr.size()):
				if typeof(theme_arr[q_idx]) == TYPE_DICTIONARY and _is_unrecognized_question_type(theme_arr[q_idx]):
					return true
	return false


func _is_unrecognized_question_type(q: Dictionary) -> bool:
	if not q.has("type"):
		return typeof(q.get("answer", null)) != TYPE_ARRAY
	var raw_type: Variant = q["type"]
	var t := typeof(raw_type)
	if t == TYPE_STRING or t == TYPE_STRING_NAME:
		var lower := String(raw_type).strip_edges().to_lower()
		return lower != "text" and lower != "choice"
	if t == TYPE_INT or t == TYPE_FLOAT:
		var f: float = float(raw_type)
		return not (f == 0.0 or f == 1.0)
	return true


func _is_legacy_quiz(raw: Variant) -> bool:
	if _is_future_schema(raw):
		return false
	if _has_corrupt_quiz_entries(raw) or _has_unrecognized_question_type(raw):
		return false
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
		return false
	var q: Dictionary = raw_q
	if _is_unrecognized_question_type(q):
		return false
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
	return false


func _needs_settings_upgrade(raw: Variant, raw_text: String) -> bool:
	if typeof(raw) != TYPE_DICTIONARY:
		return false
	var data: Dictionary = raw
	var recognized := data.has("color")
	if not recognized:
		for key in AppSettings.SERIALIZED_KEYS:
			if data.has(key):
				recognized = true
				break
	if not recognized:
		return false
	if data.has("color"):
		return true
	for key in AppSettings.SERIALIZED_KEYS:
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

	var replace_error := MediaStore.replace_file_atomically(tmp_path, path)
	if replace_error != OK:
		_cleanup_temp_file(tmp_path)
		return OperationResult.failure("Не удалось заменить файл сохранения: %s" % error_string(replace_error))

	save_stats["writes"] = int(save_stats["writes"]) + 1
	save_stats["bytes_written"] = int(save_stats["bytes_written"]) + payload.to_utf8_buffer().size()
	return OperationResult.success()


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


# ---------------------------------------------------------------------------
# Non-destructive, idempotent migration (user:// -> portable, flat data/*.json)
# ---------------------------------------------------------------------------

func _migrate_legacy_data() -> void:
	var migrated := false
	if not _use_legacy_dirs_override:
		if _migrate_from_user_root_internal(USER_LEGACY_ROOT):
			migrated = true

	var settings_target := _settings_path()
	var norm_root := _normalize_dir(_storage_root)
	for legacy_dir in _legacy_data_dirs():
		if not DirAccess.dir_exists_absolute(legacy_dir):
			continue
		var is_same_as_root := _normalize_dir(legacy_dir) == norm_root

		if not FileAccess.file_exists(settings_target):
			for legacy_name in ["settings.json", "settings"]:
				var legacy_settings := legacy_dir.path_join(legacy_name)
				if _normalize_path(legacy_settings) == _normalize_path(settings_target):
					continue
				if not FileAccess.file_exists(legacy_settings):
					continue
				var raw_settings: Variant = _read_json(legacy_settings)
				if typeof(raw_settings) == TYPE_DICTIONARY:
					var s_res := _write_json(settings_target, AppSettings.from_variant(raw_settings).to_dict())
					if s_res.ok and is_same_as_root:
						_archive_migrated_root_file(legacy_settings, legacy_name)
					break

		for file_name in DirAccess.get_files_at(legacy_dir):
			if not file_name.to_lower().ends_with(QUIZ_EXTENSION):
				continue
			var lower_file := file_name.to_lower()
			if lower_file == "settings.json" or lower_file == "session.json":
				continue
			var id := file_name.left(file_name.length() - QUIZ_EXTENSION.length())
			if quiz_exists(id):
				continue
			var source_file := legacy_dir.path_join(file_name)
			var raw_quiz: Variant = _read_json(source_file)
			if raw_quiz == null or _has_corrupt_quiz_entries(raw_quiz):
				continue
			var quiz := QuizSet.from_variant(raw_quiz, id)
			if not quiz.validate_structure().is_empty():
				continue
			if quiz.title.strip_edges().is_empty():
				quiz.title = id
			if _write_json(quiz_path(id), quiz.to_dict()).ok:
				_invalidate_quiz_cache(id)
				migrated = true
				if is_same_as_root:
					_archive_migrated_root_file(source_file, file_name)

	if migrated:
		quizzes_changed.emit()


func _migrate_from_user_root_internal(user_root: String) -> bool:
	if _normalize_dir(_storage_root) == _normalize_dir(user_root):
		return false

	var migrated := false
	var settings_target := _settings_path()
	var user_settings := user_root.path_join("settings.json")
	if not FileAccess.file_exists(settings_target) and FileAccess.file_exists(user_settings):
		var raw_settings: Variant = _read_json(user_settings)
		if typeof(raw_settings) == TYPE_DICTIONARY:
			_write_json(settings_target, AppSettings.from_variant(raw_settings).to_dict())

	if not _has_any_quiz_files():
		var user_quizzes_dir := user_root.path_join("quizzes")
		if DirAccess.dir_exists_absolute(user_quizzes_dir):
			for file_name in DirAccess.get_files_at(user_quizzes_dir):
				if not file_name.to_lower().ends_with(QUIZ_EXTENSION):
					continue
				var id := file_name.left(file_name.length() - QUIZ_EXTENSION.length())
				if quiz_exists(id):
					continue
				var raw_quiz: Variant = _read_json(user_quizzes_dir.path_join(file_name))
				if raw_quiz == null or _has_corrupt_quiz_entries(raw_quiz):
					continue
				var quiz := QuizSet.from_variant(raw_quiz, id)
				if not quiz.validate_structure().is_empty():
					continue
				if quiz.title.strip_edges().is_empty():
					quiz.title = id
				if _write_json(quiz_path(id), quiz.to_dict()).ok:
					_invalidate_quiz_cache(id)
					migrated = true

	return migrated


func _has_any_quiz_files() -> bool:
	var dir := _quizzes_dir()
	if not DirAccess.dir_exists_absolute(dir):
		return false
	for file_name in DirAccess.get_files_at(dir):
		if file_name.to_lower().ends_with(QUIZ_EXTENSION):
			return true
	return false


func _archive_migrated_root_file(source_path: String, file_name: String) -> void:
	var backup_dir := _storage_root.path_join(LEGACY_BACKUP_DIR_NAME)
	if not DirAccess.dir_exists_absolute(backup_dir):
		if DirAccess.make_dir_recursive_absolute(backup_dir) != OK:
			return
	var target_backup := backup_dir.path_join(file_name)
	if FileAccess.file_exists(target_backup):
		target_backup = backup_dir.path_join("%s_%d" % [file_name, Time.get_ticks_usec()])
	DirAccess.rename_absolute(source_path, target_backup)


func _legacy_data_dirs() -> Array[String]:
	if _use_legacy_dirs_override:
		return _legacy_dirs_override.duplicate()
	var dirs: Array[String] = []
	_add_unique_dir(dirs, _storage_root)
	_add_unique_dir(dirs, OS.get_executable_path().get_base_dir().path_join("data"))
	_add_unique_dir(dirs, ProjectSettings.globalize_path("res://").path_join("data"))
	if OS.has_feature("editor"):
		_add_unique_dir(dirs, ProjectSettings.globalize_path("res://data"))
	return dirs


func _add_unique_dir(dirs: Array[String], directory: String) -> void:
	var normalized := _normalize_dir(directory)
	if normalized.is_empty():
		return
	for existing in dirs:
		if _normalize_dir(existing) == normalized:
			return
	dirs.append(directory)


func _normalize_dir(path: String) -> String:
	return ProjectSettings.globalize_path(path).replace("\\", "/").rstrip("/").to_lower()


func _normalize_path(path: String) -> String:
	return ProjectSettings.globalize_path(path).replace("\\", "/").to_lower()
