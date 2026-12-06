class_name MediaStore
extends RefCounted

## Manages quiz inline images (`<root>/media/<quiz_id>/`) and background images
## (`<root>/backgrounds/`). Owned by SaveStore; UI never accesses FileAccess.

const MAX_FILE_BYTES := 16 * 1024 * 1024
const MIN_FILE_BYTES := 1
const MAX_IMAGE_DIMENSION := 8192
const MAX_LONG_EDGE := 2560
const WEBP_QUALITY := 0.85
const HASH_PREFIX_LEN := 24
const MAX_CACHE_ENTRIES := 32
const MAX_QUIZ_ID_LENGTH := 128

const ALLOWED_IMPORT_EXTENSIONS: Array[String] = ["png", "jpg", "jpeg", "webp", "bmp"]
const SAFE_FILENAME_PATTERN := "^[A-Za-z0-9][A-Za-z0-9_.-]*\\.(?i:webp|png|jpg|jpeg)$"

static var _safe_filename_regex: RegEx

var cache_hits: int = 0
var cache_misses: int = 0

var _root_dir: String = ""
var _cache: Dictionary = {}
var _cache_order: Array[String] = []


func set_root(root_dir: String) -> void:
	_root_dir = root_dir
	clear_cache()


func media_root() -> String:
	return _root_dir.path_join("media")


func backgrounds_dir() -> String:
	return _root_dir.path_join("backgrounds")


func media_dir(quiz_id: String) -> String:
	var safe_id := _safe_quiz_dir_name(quiz_id)
	return media_root().path_join(safe_id)


func media_path(quiz_id: String, filename: String) -> String:
	if not is_safe_quiz_id(quiz_id) or not is_safe_filename(filename):
		return ""
	return media_dir(quiz_id).path_join(filename)


func media_exists(quiz_id: String, filename: String) -> bool:
	var path := media_path(quiz_id, filename)
	return not path.is_empty() and FileAccess.file_exists(path)


func background_path(filename: String) -> String:
	if not is_safe_filename(filename):
		return ""
	return backgrounds_dir().path_join(filename)


func clear_cache() -> void:
	_cache.clear()
	_cache_order.clear()


func reset_cache_stats() -> void:
	cache_hits = 0
	cache_misses = 0


func cache_size() -> int:
	return _cache.size()


func invalidate_path(path: String) -> void:
	if path.is_empty():
		return
	var target_key := _cache_key(path)
	if _cache.has(target_key):
		_cache.erase(target_key)
		_cache_order.erase(target_key)


func invalidate_quiz_cache(quiz_id: String) -> void:
	if quiz_id.is_empty():
		return
	var prefix := _cache_key(media_dir(quiz_id)) + "/"
	var to_remove: Array[String] = []
	for key in _cache.keys():
		var key_str := str(key)
		if key_str.begins_with(prefix):
			to_remove.append(key_str)
	for key_str in to_remove:
		_cache.erase(key_str)
		_cache_order.erase(key_str)


func import_media(quiz_id: String, source_path: String) -> OperationResult:
	if not is_safe_quiz_id(quiz_id):
		return OperationResult.failure("Некорректный идентификатор набора")
	return _import_image_to_dir(media_dir(quiz_id), source_path)


func import_media_async(quiz_id: String, source_path: String, on_done: Callable) -> void:
	if not is_safe_quiz_id(quiz_id):
		var err_res := OperationResult.failure("Некорректный идентификатор набора")
		if on_done.is_valid():
			on_done.call_deferred(err_res)
		return
	_ensure_regex()
	var target_dir := media_dir(quiz_id)
	WorkerThreadPool.add_task(func() -> void:
		var result := _import_image_to_dir(target_dir, source_path, false)
		_finish_async_import.call_deferred(target_dir, result, on_done)
	)


func import_background(source_path: String) -> OperationResult:
	return _import_image_to_dir(backgrounds_dir(), source_path)


func import_background_async(source_path: String, on_done: Callable) -> void:
	_ensure_regex()
	var target_dir := backgrounds_dir()
	WorkerThreadPool.add_task(func() -> void:
		var result := _import_image_to_dir(target_dir, source_path, false)
		_finish_async_import.call_deferred(target_dir, result, on_done)
	)


func _finish_async_import(target_dir: String, result: OperationResult, on_done: Callable) -> void:
	if result != null and result.ok and typeof(result.data) == TYPE_STRING:
		var final_name: String = result.data
		if not final_name.is_empty():
			invalidate_path(target_dir.path_join(final_name))
	if on_done.is_valid():
		on_done.call(result)


func load_media_texture(quiz_id: String, filename: String) -> Texture2D:
	if not is_safe_quiz_id(quiz_id) or not is_safe_filename(filename):
		return null
	return _load_texture_cached(media_path(quiz_id, filename))


func load_background_texture(filename: String) -> Texture2D:
	if not is_safe_filename(filename):
		return null
	return _load_texture_cached(background_path(filename))


func delete_background(filename: String) -> OperationResult:
	if not is_safe_filename(filename):
		return OperationResult.failure("Некорректное имя файла фона")
	var path := background_path(filename)
	if not FileAccess.file_exists(path):
		return OperationResult.failure("Файл фона не найден")
	var err := DirAccess.remove_absolute(path)
	if err != OK:
		return OperationResult.failure("Не удалось удалить файл фона: %s" % error_string(err))
	invalidate_path(path)
	return OperationResult.success("Фон удалён")


func prune_media(quiz_id: String, keep: PackedStringArray) -> OperationResult:
	if not is_safe_quiz_id(quiz_id):
		return OperationResult.failure("Некорректный идентификатор набора")
	var dir_path := media_dir(quiz_id)
	if not DirAccess.dir_exists_absolute(dir_path):
		return OperationResult.success("Неиспользуемых медиафайлов нет", 0)

	var keep_set: Dictionary = {}
	for name in keep:
		if is_safe_filename(name):
			keep_set[name] = true

	var removed := 0
	for file_name in DirAccess.get_files_at(dir_path):
		if keep_set.has(file_name):
			continue
		var full_path := dir_path.path_join(file_name)
		var err := DirAccess.remove_absolute(full_path)
		if err != OK:
			return OperationResult.failure("Не удалось удалить медиафайл «%s»: %s" % [file_name, error_string(err)])
		invalidate_path(full_path)
		removed += 1

	# Clean up empty quiz media folder.
	if DirAccess.get_files_at(dir_path).is_empty() and DirAccess.get_directories_at(dir_path).is_empty():
		DirAccess.remove_absolute(dir_path)

	return OperationResult.success("Удалено неиспользуемых файлов: %d" % removed, removed)


func delete_quiz_media(quiz_id: String) -> bool:
	if not is_safe_quiz_id(quiz_id):
		return false
	invalidate_quiz_cache(quiz_id)
	var dir_path := media_dir(quiz_id)
	if not DirAccess.dir_exists_absolute(dir_path):
		return true
	return remove_dir_recursive(dir_path)


func copy_quiz_media(from_quiz_id: String, to_quiz_id: String) -> OperationResult:
	if not is_safe_quiz_id(from_quiz_id) or not is_safe_quiz_id(to_quiz_id):
		return OperationResult.failure("Некорректный идентификатор набора")
	var src_dir := media_dir(from_quiz_id)
	if not DirAccess.dir_exists_absolute(src_dir):
		return OperationResult.success("", 0)

	var files := DirAccess.get_files_at(src_dir)
	if files.is_empty():
		return OperationResult.success("", 0)

	var dst_dir := media_dir(to_quiz_id)
	var mk_err := DirAccess.make_dir_recursive_absolute(dst_dir)
	if mk_err != OK:
		return OperationResult.failure("Не удалось создать каталог медиафайлов: %s" % error_string(mk_err))

	var copied := 0
	for file_name in files:
		if not is_safe_filename(file_name):
			continue
		var src_path := src_dir.path_join(file_name)
		var dst_path := dst_dir.path_join(file_name)
		var copy_err := DirAccess.copy_absolute(src_path, dst_path)
		if copy_err != OK:
			remove_dir_recursive(dst_dir)
			return OperationResult.failure("Не удалось скопировать изображение «%s»: %s" % [file_name, error_string(copy_err)])
		copied += 1

	invalidate_quiz_cache(to_quiz_id)
	return OperationResult.success("", copied)


## Begins moving/merging media from `from_quiz_id` to `to_quiz_id`.
## Returns a transaction Dictionary with `ok`, `error`, and rollback state.
## Caller MUST call either `commit_media_move(tx)` or `rollback_media_move(tx)`.
func move_quiz_media(from_quiz_id: String, to_quiz_id: String) -> Dictionary:
	var tx: Dictionary = {
		"ok": true,
		"error": "",
		"mode": "none",
		"from_id": from_quiz_id,
		"to_id": to_quiz_id,
		"src_dir": "",
		"dst_dir": "",
		"moved_files": [],
		"backups": [],
		"created_dst": false,
	}
	if from_quiz_id.is_empty() or to_quiz_id.is_empty() or from_quiz_id == to_quiz_id:
		return tx
	if not is_safe_quiz_id(from_quiz_id) or not is_safe_quiz_id(to_quiz_id):
		tx["ok"] = false
		tx["error"] = "Некорректный идентификатор набора"
		return tx

	var src_dir := media_dir(from_quiz_id)
	var dst_dir := media_dir(to_quiz_id)
	tx["src_dir"] = src_dir
	tx["dst_dir"] = dst_dir

	if not DirAccess.dir_exists_absolute(src_dir):
		return tx

	var same_case_insensitive := from_quiz_id.to_lower() == to_quiz_id.to_lower()
	if same_case_insensitive:
		var ren_err := DirAccess.rename_absolute(src_dir, dst_dir)
		if ren_err != OK:
			tx["ok"] = false
			tx["error"] = "Не удалось переименовать каталог медиафайлов: %s" % error_string(ren_err)
			return tx
		tx["mode"] = "case_rename"
		invalidate_quiz_cache(from_quiz_id)
		invalidate_quiz_cache(to_quiz_id)
		return tx

	if not DirAccess.dir_exists_absolute(dst_dir):
		var parent := media_root()
		if not DirAccess.dir_exists_absolute(parent):
			var parent_err := DirAccess.make_dir_recursive_absolute(parent)
			if parent_err != OK:
				tx["ok"] = false
				tx["error"] = "Не удалось создать каталог медиафайлов: %s" % error_string(parent_err)
				return tx
		var ren_err := DirAccess.rename_absolute(src_dir, dst_dir)
		if ren_err == OK:
			tx["mode"] = "rename"
			invalidate_quiz_cache(from_quiz_id)
			invalidate_quiz_cache(to_quiz_id)
			return tx
		# Fall through to file-by-file merge if directory rename failed.
		var mk_err := DirAccess.make_dir_recursive_absolute(dst_dir)
		if mk_err != OK:
			tx["ok"] = false
			tx["error"] = "Не удалось создать целевой каталог медиафайлов: %s" % error_string(mk_err)
			return tx
		tx["created_dst"] = true

	# Merge files from src_dir into existing dst_dir.
	tx["mode"] = "merge"
	var moved_files: Array = []
	var backups: Array = []
	for file_name in DirAccess.get_files_at(src_dir):
		var src_file := src_dir.path_join(file_name)
		var dst_file := dst_dir.path_join(file_name)
		if FileAccess.file_exists(dst_file):
			var src_bytes := FileAccess.get_file_as_bytes(src_file)
			var dst_bytes := FileAccess.get_file_as_bytes(dst_file)
			if src_bytes == dst_bytes:
				# Identical file already in target; keep backup path for rollback by moving src to backup.
				var dup_bak := "%s.__merge_src_bak__" % src_file
				var bak_err := DirAccess.rename_absolute(src_file, dup_bak)
				if bak_err == OK:
					backups.append({"type": "src_only", "bak": dup_bak, "orig": src_file})
				continue
			var dst_bak := "%s.__merge_dst_bak__" % dst_file
			_cleanup_file(dst_bak)
			var bak_err2 := DirAccess.rename_absolute(dst_file, dst_bak)
			if bak_err2 != OK:
				tx["moved_files"] = moved_files
				tx["backups"] = backups
				rollback_media_move(tx)
				tx["ok"] = false
				tx["error"] = "Не удалось объединить медиафайлы: %s" % error_string(bak_err2)
				return tx
			backups.append({"type": "dst_backup", "bak": dst_bak, "orig": dst_file})

		var mv_err := DirAccess.rename_absolute(src_file, dst_file)
		if mv_err != OK:
			tx["moved_files"] = moved_files
			tx["backups"] = backups
			rollback_media_move(tx)
			tx["ok"] = false
			tx["error"] = "Не удалось переместить медиафайл «%s»: %s" % [file_name, error_string(mv_err)]
			return tx
		moved_files.append(file_name)

	tx["moved_files"] = moved_files
	tx["backups"] = backups
	invalidate_quiz_cache(from_quiz_id)
	invalidate_quiz_cache(to_quiz_id)
	return tx


func commit_media_move(tx: Dictionary) -> void:
	var mode: String = str(tx.get("mode", "none"))
	if mode != "merge":
		return
	var backups_raw: Variant = tx.get("backups", [])
	if typeof(backups_raw) == TYPE_ARRAY:
		var backups: Array = backups_raw
		for item in backups:
			if typeof(item) == TYPE_DICTIONARY:
				var d: Dictionary = item
				_cleanup_file(str(d.get("bak", "")))
	var src_dir: String = str(tx.get("src_dir", ""))
	if not src_dir.is_empty() and DirAccess.dir_exists_absolute(src_dir):
		if DirAccess.get_files_at(src_dir).is_empty() and DirAccess.get_directories_at(src_dir).is_empty():
			DirAccess.remove_absolute(src_dir)


func rollback_media_move(tx: Dictionary) -> void:
	var mode: String = str(tx.get("mode", "none"))
	var src_dir: String = str(tx.get("src_dir", ""))
	var dst_dir: String = str(tx.get("dst_dir", ""))
	var from_id: String = str(tx.get("from_id", ""))
	var to_id: String = str(tx.get("to_id", ""))

	if mode == "case_rename" or mode == "rename":
		if DirAccess.dir_exists_absolute(dst_dir):
			DirAccess.rename_absolute(dst_dir, src_dir)
	elif mode == "merge":
		if not DirAccess.dir_exists_absolute(src_dir):
			DirAccess.make_dir_recursive_absolute(src_dir)
		var moved_raw: Variant = tx.get("moved_files", [])
		if typeof(moved_raw) == TYPE_ARRAY:
			var moved: Array = moved_raw
			for file_name_raw in moved:
				var file_name := str(file_name_raw)
				var dst_file := dst_dir.path_join(file_name)
				var src_file := src_dir.path_join(file_name)
				if FileAccess.file_exists(dst_file):
					DirAccess.rename_absolute(dst_file, src_file)
		var backups_raw: Variant = tx.get("backups", [])
		if typeof(backups_raw) == TYPE_ARRAY:
			var backups: Array = backups_raw
			for item in backups:
				if typeof(item) == TYPE_DICTIONARY:
					var d: Dictionary = item
					var bak: String = str(d.get("bak", ""))
					var orig: String = str(d.get("orig", ""))
					if FileAccess.file_exists(bak):
						DirAccess.rename_absolute(bak, orig)
		if bool(tx.get("created_dst", false)) and DirAccess.dir_exists_absolute(dst_dir):
			if DirAccess.get_files_at(dst_dir).is_empty() and DirAccess.get_directories_at(dst_dir).is_empty():
				DirAccess.remove_absolute(dst_dir)

	invalidate_quiz_cache(from_id)
	invalidate_quiz_cache(to_id)


func _import_image_to_dir(target_dir: String, source_path: String, invalidate_cache: bool = true) -> OperationResult:
	if source_path.strip_edges().is_empty():
		return OperationResult.failure("Не указан путь к изображению")
	if not FileAccess.file_exists(source_path):
		return OperationResult.failure("Файл изображения не найден")

	var ext := source_path.get_extension().to_lower()
	if not is_supported_import_extension(ext):
		return OperationResult.failure("Неподдерживаемый формат изображения (допустимы PNG, JPEG, WebP, BMP)")

	var file_size := FileAccess.get_size(source_path)
	if file_size < MIN_FILE_BYTES:
		return OperationResult.failure("Файл изображения пуст")
	if file_size > MAX_FILE_BYTES:
		return OperationResult.failure("Файл изображения слишком большой (максимум 16 МБ)")

	var raw_bytes := FileAccess.get_file_as_bytes(source_path)
	if raw_bytes.size() < MIN_FILE_BYTES:
		return OperationResult.failure("Файл изображения пуст")
	if raw_bytes.size() > MAX_FILE_BYTES:
		return OperationResult.failure("Файл изображения слишком большой (максимум 16 МБ)")

	var image := Image.new()
	var decode_err := _decode_into_image(image, raw_bytes, ext)
	if decode_err != OK or image.is_empty():
		return OperationResult.failure("Не удалось декодировать изображение")

	var width := image.get_width()
	var height := image.get_height()
	if width < 1 or height < 1 or width > MAX_IMAGE_DIMENSION or height > MAX_IMAGE_DIMENSION:
		return OperationResult.failure("Недопустимый размер изображения (допустимо от 1×1 до %d×%d)" % [MAX_IMAGE_DIMENSION, MAX_IMAGE_DIMENSION])

	var long_edge := maxi(width, height)
	if long_edge > MAX_LONG_EDGE:
		var scale := float(MAX_LONG_EDGE) / float(long_edge)
		var new_w := clampi(roundi(float(width) * scale), 1, MAX_LONG_EDGE)
		var new_h := clampi(roundi(float(height) * scale), 1, MAX_LONG_EDGE)
		image.resize(new_w, new_h, Image.INTERPOLATE_LANCZOS)

	var encoded: PackedByteArray = image.save_webp_to_buffer(true, WEBP_QUALITY)
	var out_ext := ".webp"
	if encoded.is_empty():
		encoded = image.save_png_to_buffer()
		out_ext = ".png"
	if encoded.is_empty():
		return OperationResult.failure("Не удалось закодировать изображение")

	var digest := sha256_hex(encoded)
	var final_name := digest.left(HASH_PREFIX_LEN) + out_ext
	if not is_safe_filename(final_name):
		return OperationResult.failure("Не удалось сформировать имя файла изображения")

	if not DirAccess.dir_exists_absolute(target_dir):
		var dir_err := DirAccess.make_dir_recursive_absolute(target_dir)
		if dir_err != OK:
			return OperationResult.failure("Не удалось создать каталог медиафайлов: %s" % error_string(dir_err))

	var final_path := target_dir.path_join(final_name)
	if FileAccess.file_exists(final_path):
		var existing_bytes := FileAccess.get_file_as_bytes(final_path)
		if existing_bytes == encoded:
			return OperationResult.success("Изображение уже добавлено", final_name)

	var tmp_path := target_dir.path_join(".tmp_%s_%d_%d" % [final_name, Time.get_ticks_usec(), OS.get_thread_caller_id()])
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file == null:
		var open_err := FileAccess.get_open_error()
		return OperationResult.failure("Не удалось создать временный файл изображения: %s" % error_string(open_err))

	file.store_buffer(encoded)
	file.flush()
	var write_err := file.get_error()
	file.close()
	if write_err != OK:
		_cleanup_file(tmp_path)
		return OperationResult.failure("Не удалось записать файл изображения: %s" % error_string(write_err))

	var replace_err := replace_file_atomically(tmp_path, final_path)
	if replace_err != OK:
		_cleanup_file(tmp_path)
		return OperationResult.failure("Не удалось сохранить файл изображения: %s" % error_string(replace_err))

	if invalidate_cache:
		invalidate_path(final_path)
	return OperationResult.success("Изображение сохранено", final_name)


func _load_texture_cached(path: String) -> Texture2D:
	if path.is_empty():
		return null
	var key := _cache_key(path)
	if _cache.has(key):
		_touch_cache_key(key)
		cache_hits += 1
		var cached: Texture2D = _cache[key]
		return cached

	cache_misses += 1
	if not FileAccess.file_exists(path):
		return null

	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return null

	var image := decode_image_bytes(bytes, path.get_extension())
	if image == null:
		return null

	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	if _cache.size() >= MAX_CACHE_ENTRIES and not _cache_order.is_empty():
		var oldest: String = _cache_order.pop_front()
		_cache.erase(oldest)
	_cache[key] = texture
	_cache_order.append(key)
	return texture


func _touch_cache_key(key: String) -> void:
	var idx := _cache_order.find(key)
	if idx >= 0 and idx != _cache_order.size() - 1:
		_cache_order.remove_at(idx)
		_cache_order.append(key)


func _cache_key(path: String) -> String:
	return path.replace("\\", "/").to_lower()


static func is_safe_filename(filename: String) -> bool:
	if filename.is_empty() or filename.length() > RichText.MAX_FILE_NAME_LENGTH:
		return false
	if filename.is_absolute_path():
		return false
	if filename.begins_with(".") or filename.contains(".."):
		return false
	if filename.contains("/") or filename.contains("\\") or filename.contains(":"):
		return false
	if filename.contains("\n") or filename.contains("\r") or filename.contains("\t"):
		return false
	if filename.get_file() != filename:
		return false
	_ensure_regex()
	return _safe_filename_regex.search(filename) != null


static func is_safe_quiz_id(quiz_id: String) -> bool:
	if quiz_id.is_empty() or quiz_id.length() > MAX_QUIZ_ID_LENGTH:
		return false
	if quiz_id != quiz_id.strip_edges():
		return false
	if quiz_id.is_absolute_path():
		return false
	if quiz_id == "." or quiz_id == ".." or quiz_id.begins_with(".") or quiz_id.ends_with(".") or quiz_id.contains(".."):
		return false
	for forbidden in ["<", ">", ":", "\"", "/", "\\", "|", "?", "*", "\n", "\r", "\t"]:
		if quiz_id.contains(forbidden):
			return false
	return quiz_id.get_file() == quiz_id


static func is_supported_import_extension(ext: String) -> bool:
	return ALLOWED_IMPORT_EXTENSIONS.has(ext.to_lower())


static func decode_image_bytes(bytes: PackedByteArray, ext: String) -> Image:
	if bytes.size() < MIN_FILE_BYTES or bytes.size() > MAX_FILE_BYTES:
		return null
	var image := Image.new()
	var err := _decode_into_image(image, bytes, ext.to_lower())
	if err != OK or image.is_empty():
		return null
	var w := image.get_width()
	var h := image.get_height()
	if w < 1 or h < 1 or w > MAX_IMAGE_DIMENSION or h > MAX_IMAGE_DIMENSION:
		return null
	return image


static func sha256_hex(bytes: PackedByteArray) -> String:
	var hasher := HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	hasher.update(bytes)
	return hasher.finish().hex_encode()


static func replace_file_atomically(tmp_path: String, target_path: String) -> Error:
	## Godot's Windows rename() deletes an existing destination before moving, so
	## calling it with the target present is not atomic: a failed move would
	## leave neither file. Move the target aside first, then rename into a truly
	## absent path, and restore the backup if that fails.
	var backup_path := "%s.bak" % target_path
	if not FileAccess.file_exists(target_path):
		return DirAccess.rename_absolute(tmp_path, target_path)

	_cleanup_file(backup_path)
	var backup_error := DirAccess.rename_absolute(target_path, backup_path)
	if backup_error != OK:
		return backup_error

	var move_error := DirAccess.rename_absolute(tmp_path, target_path)
	if move_error == OK:
		_cleanup_file(backup_path)
		return OK

	## Put the previous file back so a failed write never loses a quiz.
	DirAccess.rename_absolute(backup_path, target_path)
	return move_error


## Restores `<file>.bak` when the live file disappeared (crash between move and
## rename). Returns true when a backup was recovered.
static func recover_backup(target_path: String) -> bool:
	var backup_path := "%s.bak" % target_path
	if FileAccess.file_exists(target_path) or not FileAccess.file_exists(backup_path):
		return false
	return DirAccess.rename_absolute(backup_path, target_path) == OK


static func remove_dir_recursive(path: String) -> bool:
	if path.is_empty() or not DirAccess.dir_exists_absolute(path):
		return true
	var ok := true
	for file_name in DirAccess.get_files_at(path):
		if DirAccess.remove_absolute(path.path_join(file_name)) != OK:
			ok = false
	for dir_name in DirAccess.get_directories_at(path):
		if not remove_dir_recursive(path.path_join(dir_name)):
			ok = false
	if DirAccess.remove_absolute(path) != OK:
		ok = false
	return ok


static func _decode_into_image(image: Image, bytes: PackedByteArray, ext: String) -> Error:
	if not _has_valid_magic_header(bytes, ext):
		return ERR_FILE_CORRUPT
	match ext:
		"png":
			return image.load_png_from_buffer(bytes)
		"jpg", "jpeg":
			return image.load_jpg_from_buffer(bytes)
		"webp":
			return image.load_webp_from_buffer(bytes)
		"bmp":
			return image.load_bmp_from_buffer(bytes)
		_:
			return ERR_FILE_UNRECOGNIZED


static func _has_valid_magic_header(bytes: PackedByteArray, ext: String) -> bool:
	match ext:
		"png":
			return (
				bytes.size() >= 8
				and bytes[0] == 0x89 and bytes[1] == 0x50 and bytes[2] == 0x4E and bytes[3] == 0x47
				and bytes[4] == 0x0D and bytes[5] == 0x0A and bytes[6] == 0x1A and bytes[7] == 0x0A
			)
		"jpg", "jpeg":
			return bytes.size() >= 3 and bytes[0] == 0xFF and bytes[1] == 0xD8 and bytes[2] == 0xFF
		"webp":
			return (
				bytes.size() >= 12
				and bytes[0] == 0x52 and bytes[1] == 0x49 and bytes[2] == 0x46 and bytes[3] == 0x46
				and bytes[8] == 0x57 and bytes[9] == 0x45 and bytes[10] == 0x42 and bytes[11] == 0x50
			)
		"bmp":
			return bytes.size() >= 2 and bytes[0] == 0x42 and bytes[1] == 0x4D
		_:
			return false


static func _safe_quiz_dir_name(quiz_id: String) -> String:
	var safe := quiz_id.strip_edges().replace("\\", "/").get_file().replace("..", "")
	safe = safe.rstrip(" .")
	if safe.is_empty():
		safe = "набор"
	return safe


static func _cleanup_file(path: String) -> void:
	if not path.is_empty() and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


static func _ensure_regex() -> void:
	if _safe_filename_regex == null:
		_safe_filename_regex = RegEx.new()
		_safe_filename_regex.compile(SAFE_FILENAME_PATTERN)
