class_name QuizBundle
extends RefCounted

## Single-quiz portable archive (`.justquiz`) export and import.
## Format: standard ZIP containing:
##   manifest.json            - format metadata and media list
##   quiz.json                - compact schema-2 QuizSet payload
##   media/<bare filename>    - every image referenced in quiz.json

const BUNDLE_EXTENSION := ".justquiz"
const FORMAT_ID := "justgame.quiz"
const FORMAT_VERSION := 1
const APP_VERSION := "1.0.0"

const MANIFEST_ENTRY := "manifest.json"
const QUIZ_ENTRY := "quiz.json"
const MEDIA_PREFIX := "media/"
const MAX_JSON_BYTES := 4 * 1024 * 1024
const MAX_ID_LENGTH := 80


static func make_bundle_filename(title_or_id: String) -> String:
	var cleaned := title_or_id.strip_edges()
	if cleaned.to_lower().ends_with(BUNDLE_EXTENSION):
		cleaned = cleaned.left(cleaned.length() - BUNDLE_EXTENSION.length()).strip_edges()
	elif cleaned.to_lower().ends_with(".json"):
		cleaned = cleaned.left(cleaned.length() - 5).strip_edges()
	for forbidden in ["<", ">", ":", "\"", "/", "\\", "|", "?", "*", "\n", "\r", "\t"]:
		cleaned = cleaned.replace(forbidden, " ")
	cleaned = cleaned.replace("..", "")
	cleaned = cleaned.rstrip(" .")
	if cleaned.length() > MAX_ID_LENGTH:
		cleaned = cleaned.left(MAX_ID_LENGTH).rstrip(" .")
	if cleaned.is_empty():
		cleaned = "набор"
	return cleaned + BUNDLE_EXTENSION


static func export_quiz_bundle(store: SaveStore, quiz_id: String, dest_path: String) -> OperationResult:
	if store == null:
		return OperationResult.failure("Хранилище не инициализировано")
	if dest_path.strip_edges().is_empty():
		return OperationResult.failure("Не указан путь для экспорта набора")

	var quiz := store.load_quiz(quiz_id)
	if quiz == null:
		return OperationResult.failure("Набор «%s» не найден" % quiz_id)

	var refs := RichText.refs_from_quiz(quiz)
	var media_list: Array[String] = []
	var media_payloads: Dictionary = {}
	for ref in refs:
		if not MediaStore.is_safe_filename(ref) or not store.media_exists(quiz.id, ref):
			return OperationResult.failure("Не удалось экспортировать набор: отсутствует изображение «%s»" % ref)
		var mpath := store.media_path(quiz.id, ref)
		var bytes := FileAccess.get_file_as_bytes(mpath)
		if bytes.is_empty():
			return OperationResult.failure("Не удалось экспортировать набор: не удалось прочитать изображение «%s»" % ref)
		media_list.append(ref)
		media_payloads[ref] = bytes

	var quiz_json := JSON.stringify(quiz.to_dict())
	var quiz_bytes := quiz_json.to_utf8_buffer()

	var manifest := {
		"format": FORMAT_ID,
		"format_version": FORMAT_VERSION,
		"schema": QuizSet.SCHEMA_VERSION,
		"app_version": APP_VERSION,
		"id": quiz.id,
		"title": quiz.title,
		"exported_at": Time.get_datetime_string_from_system(true, false) + "Z",
		"media": Array(media_list),
	}
	var manifest_bytes := JSON.stringify(manifest).to_utf8_buffer()

	var dest_dir := dest_path.get_base_dir()
	if not dest_dir.is_empty() and not DirAccess.dir_exists_absolute(dest_dir):
		var dir_err := DirAccess.make_dir_recursive_absolute(dest_dir)
		if dir_err != OK:
			return OperationResult.failure("Не удалось создать каталог экспорта: %s" % error_string(dir_err))

	var tmp_path := "%s.tmp" % dest_path
	_cleanup_file(tmp_path)

	var packer := ZIPPacker.new()
	var open_err := packer.open(tmp_path, ZIPPacker.APPEND_CREATE)
	if open_err != OK:
		_cleanup_file(tmp_path)
		return OperationResult.failure("Не удалось создать архив набора: %s" % error_string(open_err))

	var write_err := _pack_entry(packer, MANIFEST_ENTRY, manifest_bytes)
	if write_err == OK:
		write_err = _pack_entry(packer, QUIZ_ENTRY, quiz_bytes)
	if write_err == OK:
		for ref in media_list:
			var payload: PackedByteArray = media_payloads[ref]
			write_err = _pack_entry(packer, MEDIA_PREFIX + ref, payload)
			if write_err != OK:
				break

	var close_err := packer.close()
	if write_err != OK or close_err != OK:
		_cleanup_file(tmp_path)
		var final_err := write_err if write_err != OK else close_err
		return OperationResult.failure("Не удалось записать архив набора: %s" % error_string(final_err))

	var replace_err := MediaStore.replace_file_atomically(tmp_path, dest_path)
	if replace_err != OK:
		_cleanup_file(tmp_path)
		return OperationResult.failure("Не удалось сохранить файл набора: %s" % error_string(replace_err))

	return OperationResult.success("Набор «%s» экспортирован" % quiz.title, dest_path)


static func import_quiz_bundle(store: SaveStore, src_path: String) -> OperationResult:
	if store == null:
		return OperationResult.failure("Хранилище не инициализировано")
	if src_path.strip_edges().is_empty() or not FileAccess.file_exists(src_path):
		return OperationResult.failure("Файл набора не найден")

	var reader := ZIPReader.new()
	var open_err := reader.open(src_path)
	if open_err != OK:
		return OperationResult.failure("Файл повреждён или не является архивом .justquiz")

	var files := reader.get_files()
	if files.is_empty():
		reader.close()
		return OperationResult.failure("Архив набора пуст")

	# Strict entry path validation (Zip-Slip & bare media filename enforcement).
	var seen_entries: Dictionary = {}
	var media_entries: Array[String] = []
	for entry in files:
		if not _is_safe_archive_entry(entry):
			reader.close()
			return OperationResult.failure("Архив содержит недопустимый путь: «%s»" % entry)
		var norm_key := entry.to_lower()
		if seen_entries.has(norm_key):
			reader.close()
			return OperationResult.failure("Архив содержит дублирующийся файл: «%s»" % entry)
		seen_entries[norm_key] = true
		if entry.begins_with(MEDIA_PREFIX) and entry != MEDIA_PREFIX:
			var bare := entry.substr(MEDIA_PREFIX.length())
			if not MediaStore.is_safe_filename(bare):
				reader.close()
				return OperationResult.failure("Архив содержит недопустимое имя медиафайла: «%s»" % entry)
			media_entries.append(bare)

	if not reader.file_exists(MANIFEST_ENTRY, true):
		reader.close()
		return OperationResult.failure("Архив повреждён: отсутствует manifest.json")
	if not reader.file_exists(QUIZ_ENTRY, true):
		reader.close()
		return OperationResult.failure("Архив повреждён: отсутствует quiz.json")

	# Parse and validate manifest.json.
	var manifest_bytes := reader.read_file(MANIFEST_ENTRY, true)
	if manifest_bytes.is_empty() or manifest_bytes.size() > MAX_JSON_BYTES:
		reader.close()
		return OperationResult.failure("Некорректный файл manifest.json в архиве")
	var manifest_raw: Variant = _parse_json_bytes(manifest_bytes)
	if typeof(manifest_raw) != TYPE_DICTIONARY:
		reader.close()
		return OperationResult.failure("Повреждённый manifest.json в архиве")
	var manifest: Dictionary = manifest_raw

	if str(manifest.get("format", "")) != FORMAT_ID:
		reader.close()
		return OperationResult.failure("Неподдерживаемый формат файла набора")

	var raw_fmt_ver: Variant = manifest.get("format_version", null)
	if not _is_exact_int(raw_fmt_ver, FORMAT_VERSION):
		reader.close()
		return OperationResult.failure("Неподдерживаемая версия формата архива")

	var raw_manifest_schema: Variant = manifest.get("schema", null)
	if not _is_exact_int(raw_manifest_schema, QuizSet.SCHEMA_VERSION):
		reader.close()
		return OperationResult.failure("Неподдерживаемая версия схемы набора")

	var zip_media_set: Dictionary = {}
	for bare in media_entries:
		zip_media_set[bare] = true

	if manifest.has("media"):
		var raw_manifest_media: Variant = manifest["media"]
		if typeof(raw_manifest_media) != TYPE_ARRAY:
			reader.close()
			return OperationResult.failure("Некорректный список медиафайлов в manifest.json")
		var manifest_media: Array = raw_manifest_media
		for item in manifest_media:
			if typeof(item) != TYPE_STRING:
				reader.close()
				return OperationResult.failure("Некорректное имя медиафайла в manifest.json")
			var item_name := str(item)
			if not MediaStore.is_safe_filename(item_name):
				reader.close()
				return OperationResult.failure("Недопустимое имя медиафайла в manifest.json: «%s»" % item_name)
			if not zip_media_set.has(item_name):
				reader.close()
				return OperationResult.failure("В архиве отсутствует заявленное изображение «%s»" % item_name)

	# Parse and validate quiz.json.
	var quiz_bytes := reader.read_file(QUIZ_ENTRY, true)
	if quiz_bytes.is_empty() or quiz_bytes.size() > MAX_JSON_BYTES:
		reader.close()
		return OperationResult.failure("Некорректный файл quiz.json в архиве")
	var quiz_raw: Variant = _parse_json_bytes(quiz_bytes)
	if typeof(quiz_raw) != TYPE_DICTIONARY:
		reader.close()
		return OperationResult.failure("Повреждённый quiz.json в архиве")
	var quiz_dict: Dictionary = quiz_raw
	var raw_quiz_schema: Variant = quiz_dict.get("schema", null)
	if not _is_exact_int(raw_quiz_schema, QuizSet.SCHEMA_VERSION):
		reader.close()
		return OperationResult.failure("Неподдерживаемая версия схемы quiz.json в архиве")

	var id_hint := str(manifest.get("id", "")).strip_edges()
	var quiz := QuizSet.from_variant(quiz_dict, id_hint)
	quiz.title = quiz.title.strip_edges()
	var structure_errors := quiz.validate_structure()
	if not structure_errors.is_empty():
		reader.close()
		return OperationResult.failure("Некорректная структура набора: %s" % structure_errors[0])

	# Verify every image referenced in quiz.json exists in archive.
	for ref in RichText.refs_from_quiz(quiz):
		if not zip_media_set.has(ref):
			reader.close()
			return OperationResult.failure("В архиве отсутствует изображение «%s»" % ref)

	# Read and validate all media bytes before touching disk.
	var extracted_media: Dictionary = {}
	for bare in media_entries:
		var bytes := reader.read_file(MEDIA_PREFIX + bare, true)
		if bytes.size() < MediaStore.MIN_FILE_BYTES or bytes.size() > MediaStore.MAX_FILE_BYTES:
			reader.close()
			return OperationResult.failure("Недопустимый размер изображения в архиве: «%s»" % bare)
		var decoded := MediaStore.decode_image_bytes(bytes, bare.get_extension())
		if decoded == null:
			reader.close()
			return OperationResult.failure("Повреждённое изображение в архиве: «%s»" % bare)
		## Bundles must not smuggle in images larger than the normal import cap:
		## an 8192x8192 entry would decode to ~256 MB and stall the machine.
		if maxi(decoded.get_width(), decoded.get_height()) > MediaStore.MAX_LONG_EDGE:
			reader.close()
			return OperationResult.failure(
				"Изображение «%s» больше допустимых %d px по длинной стороне." % [bare, MediaStore.MAX_LONG_EDGE]
			)
		extracted_media[bare] = bytes

	reader.close()

	# Resolve collision-free target ID (-2, -3, ...).
	var base_id := store.make_id(quiz.title)
	var target_id := _resolve_unique_id(store, base_id)
	quiz.id = target_id

	# Stage media into a temp folder, then commit into media/<target_id>.
	var committed_media_dir := ""
	var media_count := media_entries.size()
	if media_count > 0:
		var media_root := store.media_root()
		if not DirAccess.dir_exists_absolute(media_root):
			var root_err := DirAccess.make_dir_recursive_absolute(media_root)
			if root_err != OK:
				return OperationResult.failure("Не удалось создать каталог медиафайлов: %s" % error_string(root_err))

		var tmp_media_dir := media_root.path_join(".tmp_import_%d" % Time.get_ticks_usec())
		MediaStore.remove_dir_recursive(tmp_media_dir)
		var mk_err := DirAccess.make_dir_recursive_absolute(tmp_media_dir)
		if mk_err != OK:
			return OperationResult.failure("Не удалось создать временный каталог медиафайлов: %s" % error_string(mk_err))

		for bare in media_entries:
			var payload: PackedByteArray = extracted_media[bare]
			var out_path := tmp_media_dir.path_join(bare)
			var f := FileAccess.open(out_path, FileAccess.WRITE)
			if f == null:
				MediaStore.remove_dir_recursive(tmp_media_dir)
				return OperationResult.failure("Не удалось распаковать изображение «%s»" % bare)
			f.store_buffer(payload)
			f.flush()
			var w_err := f.get_error()
			f.close()
			if w_err != OK:
				MediaStore.remove_dir_recursive(tmp_media_dir)
				return OperationResult.failure("Не удалось записать изображение «%s»: %s" % [bare, error_string(w_err)])

		var target_media_dir := store.media_dir(target_id)
		var mv_err := DirAccess.rename_absolute(tmp_media_dir, target_media_dir)
		if mv_err != OK:
			MediaStore.remove_dir_recursive(tmp_media_dir)
			return OperationResult.failure("Не удалось сохранить медиафайлы набора: %s" % error_string(mv_err))
		committed_media_dir = target_media_dir

	# Write quiz JSON atomically; roll back committed media on failure.
	var write_result := store.write_imported_quiz(target_id, quiz)
	if not write_result.ok:
		if not committed_media_dir.is_empty():
			MediaStore.remove_dir_recursive(committed_media_dir)
			store.invalidate_media_for_quiz(target_id)
		return write_result

	var result_data := {
		"id": target_id,
		"title": quiz.title,
		"media_count": media_count,
	}
	return OperationResult.success("Набор «%s» импортирован" % quiz.title, result_data)


static func _pack_entry(packer: ZIPPacker, entry_name: String, bytes: PackedByteArray) -> Error:
	var err := packer.start_file(entry_name)
	if err != OK:
		return err
	err = packer.write_file(bytes)
	if err != OK:
		packer.close_file()
		return err
	return packer.close_file()


static func _is_safe_archive_entry(entry: String) -> bool:
	if entry.is_empty():
		return false
	if entry.begins_with("/") or entry.begins_with("\\"):
		return false
	if entry.contains("\\") or entry.contains(":") or entry.contains("..") or entry.contains("//"):
		return false
	if entry.contains("\n") or entry.contains("\r") or entry.contains("\t"):
		return false
	if entry == MANIFEST_ENTRY or entry == QUIZ_ENTRY or entry == MEDIA_PREFIX:
		return true
	if entry.begins_with(MEDIA_PREFIX):
		var remainder := entry.substr(MEDIA_PREFIX.length())
		if remainder.contains("/"):
			return false
		return MediaStore.is_safe_filename(remainder)
	return false


static func _resolve_unique_id(store: SaveStore, base_id: String) -> String:
	if not store.quiz_exists(base_id) and not DirAccess.dir_exists_absolute(store.media_dir(base_id)):
		return base_id
	var index := 2
	while index < 10000:
		var suffix := "-%d" % index
		var stem := base_id
		if stem.length() + suffix.length() > MAX_ID_LENGTH:
			stem = stem.left(maxi(1, MAX_ID_LENGTH - suffix.length())).rstrip(" .")
		var candidate := stem + suffix
		if not store.quiz_exists(candidate) and not DirAccess.dir_exists_absolute(store.media_dir(candidate)):
			return candidate
		index += 1
	return "%s-%d" % [base_id.left(60), Time.get_ticks_usec()]


static func _parse_json_bytes(bytes: PackedByteArray) -> Variant:
	var text := bytes.get_string_from_utf8()
	if text.is_empty():
		return null
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


static func _is_exact_int(raw: Variant, expected: int) -> bool:
	if typeof(raw) != TYPE_INT and typeof(raw) != TYPE_FLOAT:
		return false
	return int(raw) == expected and float(raw) == float(expected)


static func _cleanup_file(path: String) -> void:
	if not path.is_empty() and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
