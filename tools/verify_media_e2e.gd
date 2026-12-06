extends SceneTree

## End-to-end verification for inline quiz images.
##
## One isolated storage root exercises the whole lifecycle:
##   1. real PNG/JPEG import into a quiz + content-hash dedupe
##   2. a quiz whose question text, answer text and all four options carry image
##      tokens in every position (start, middle, end, image-only, two in a field)
##   3. save -> reload with byte-for-byte token fidelity
##   4. .justquiz export -> delete (media folder gone) -> import with identical bytes
##   5. hostile bundle rejection (path traversal, non-bare media names)
##   6. headless RichContentView rendering (single / mixed / multi / missing files)
##   7. title rename, including a case-only rename, keeps media reachable
##
## Run with:
##   godot --headless --path . --script res://tools/verify_media_e2e.gd

var TEST_ROOT: String = "user://__media_e2e_%d/" % OS.get_process_id()
const QUIZ_TITLE := "MediaE2E"
const FONT_SIZE := 24
const VIEW_SIZE := Vector2(900.0, 320.0)

var _passed: int = 0
var _failed: int = 0
var _store: SaveStore
var _stage: Control
var _view: RichContentView
var _palette: DesignPalette
var _loader_calls: Array[String] = []
var _expected_refs: PackedStringArray = PackedStringArray()
var _media: Array[String] = []
var _fields: Dictionary = {}
var _original_bytes: Dictionary = {}
var _quiz_id: String = QUIZ_TITLE
var _bundle_path: String = ""


func _initialize() -> void:
	_run_suite()


func _run_suite() -> void:
	MediaStore.remove_dir_recursive(TEST_ROOT)
	_store = SaveStore.new()
	root.add_child(_store)
	await process_frame
	_store.set_storage_root(TEST_ROOT, [], true)
	_palette = DesignPalette.dark_palette()

	print("=== Inline Media End-to-End Verification Suite ===")

	_test_import_and_dedupe()
	var quiz := _build_media_quiz()
	_test_save_and_reload(quiz)
	_test_bundle_roundtrip()
	_test_hostile_bundles()
	_test_rendering()
	_test_rename()

	if _store != null and is_instance_valid(_store):
		_store.flush_settings()
		_store.queue_free()
		await process_frame
	MediaStore.remove_dir_recursive(TEST_ROOT)

	print("=== Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


# ---------------------------------------------------------------------------
# Assertions & fixtures
# ---------------------------------------------------------------------------

func _check(condition: bool, label: String, details: String = "") -> void:
	if condition:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		var suffix := "" if details.is_empty() else " -- %s" % details
		push_error("[FAIL] %s%s" % [label, suffix])
		print("[FAIL] %s%s" % [label, suffix])


func _make_test_image(width: int, height: int, seed_val: int) -> Image:
	var img := Image.create(width, height, false, Image.FORMAT_RGBA8)
	var r := float((seed_val * 53 + 29) % 256) / 255.0
	var g := float((seed_val * 97 + 61) % 256) / 255.0
	var b := float((seed_val * 149 + 13) % 256) / 255.0
	img.fill(Color(r, g, b, 1.0))
	var stripe := Color(1.0 - r, g * 0.5, 1.0 - b, 1.0)
	for y in range(mini(height, 24)):
		for x in range(mini(width, 24)):
			if ((x + y + seed_val) % 3) == 0:
				img.set_pixel(x, y, stripe)
	return img


func _save_source_image(path: String, img: Image, format: String) -> Error:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	match format:
		"png":
			return img.save_png(path)
		"jpg":
			return img.save_jpg(path, 0.9)
		"webp":
			return img.save_webp(path, true, 0.85)
	return ERR_INVALID_PARAMETER


func _write_raw_bytes(path: String, bytes: PackedByteArray) -> void:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_buffer(bytes)
		file.flush()
		file.close()


func _make_zip_with_entries(path: String, entries: Dictionary) -> bool:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var packer := ZIPPacker.new()
	if packer.open(path, ZIPPacker.APPEND_CREATE) != OK:
		return false
	for name_key in entries.keys():
		var entry_name := str(name_key)
		var val: Variant = entries[name_key]
		var bytes: PackedByteArray
		if typeof(val) == TYPE_PACKED_BYTE_ARRAY:
			bytes = val
		else:
			bytes = str(val).to_utf8_buffer()
		if packer.start_file(entry_name) != OK:
			packer.close()
			return false
		if packer.write_file(bytes) != OK:
			packer.close_file()
			packer.close()
			return false
		if packer.close_file() != OK:
			packer.close()
			return false
	return packer.close() == OK


func _parse_json_text(text: String) -> Variant:
	if text.is_empty():
		return null
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


func _media_file_names(quiz_id: String) -> Array[String]:
	var names: Array[String] = []
	var dir := _store.media_dir(quiz_id)
	if not DirAccess.dir_exists_absolute(dir):
		return names
	for file_name in DirAccess.get_files_at(dir):
		if file_name.begins_with("."):
			continue
		names.append(file_name)
	names.sort()
	return names


func _sorted_names(names: PackedStringArray) -> Array[String]:
	var out: Array[String] = []
	for name in names:
		out.append(name)
	out.sort()
	return out


func _unique_count(values: Array[String]) -> int:
	var seen: Dictionary = {}
	for value in values:
		seen[value] = true
	return seen.size()


## What RichTextLabel.get_parsed_text() returns for a fully resolved field:
## literal text runs verbatim, each embedded image as a single space.
func _expected_parsed_text(text: String) -> String:
	var out := ""
	for run in RichText.parse(text):
		if run.is_text():
			out += run.text
		else:
			out += " "
	return out


func _quiz_file_count() -> int:
	var dir := TEST_ROOT.path_join("quizzes")
	if not DirAccess.dir_exists_absolute(dir):
		return 0
	var count := 0
	for file_name in DirAccess.get_files_at(dir):
		if file_name.to_lower().ends_with(".json"):
			count += 1
	return count


# ---------------------------------------------------------------------------
# 1. Real image import + dedupe
# ---------------------------------------------------------------------------

func _test_import_and_dedupe() -> void:
	print("--- 1. Import & dedupe ---")
	var src_dir := TEST_ROOT.path_join("src")
	# Different sizes and formats: PNG 160x120, JPEG 96x64, PNG 320x180, JPEG 64x64.
	var sources := [
		["a.png", 160, 120, 1, "png"],
		["b.jpg", 96, 64, 2, "jpg"],
		["c.png", 320, 180, 3, "png"],
		["d.jpg", 64, 64, 4, "jpg"],
	]
	var paths: Array[String] = []
	for item in sources:
		var source_name := str(item[0])
		var path := src_dir.path_join(source_name)
		var save_err := _save_source_image(path, _make_test_image(int(item[1]), int(item[2]), int(item[3])), str(item[4]))
		_check(save_err == OK, "generated real %s source image" % source_name)
		paths.append(path)
		var imported := _store.import_media(_quiz_id, path)
		var file_name: String = str(imported.data) if imported.ok else ""
		_media.append(file_name)
		_check(
			imported.ok and MediaStore.is_safe_filename(file_name) and file_name.ends_with(".webp"),
			"import %s -> bare WebP media name" % source_name,
			file_name
		)
	_check(_unique_count(_media) == 4, "four distinct images import to four distinct files", str(_media))

	var files_before := _media_file_names(_quiz_id)
	var dup_same := _store.import_media(_quiz_id, paths[0])
	var dup_copy_path := src_dir.path_join("a-copy.png")
	_write_raw_bytes(dup_copy_path, FileAccess.get_file_as_bytes(paths[0]))
	var dup_copy := _store.import_media(_quiz_id, dup_copy_path)
	var files_after := _media_file_names(_quiz_id)
	_check(dup_same.ok and str(dup_same.data) == _media[0], "re-importing the same source dedupes to the same hash")
	_check(dup_copy.ok and str(dup_copy.data) == _media[0], "identical bytes under another filename dedupe to the same hash")
	_check(files_before == files_after and files_after.size() == 4, "dedupe leaves exactly four media files", str(files_after))


# ---------------------------------------------------------------------------
# 2. Quiz with image tokens in every field and position
# ---------------------------------------------------------------------------

func _build_media_quiz() -> QuizSet:
	print("--- 2. Quiz with images in every field ---")
	var quiz := QuizSet.new()
	quiz.title = QUIZ_TITLE
	var theme := QuizTheme.new()
	theme.name = "Медиа"

	# Question text: two images in one field (start-ish + middle), s and l sizes.
	# Answer: image in the middle, m size.
	var text_question := QuestionData.make_text(
		"Начало [[img:%s|s]] середина [[img:%s|l]] конец" % [_media[0], _media[1]],
		"Ответ [[img:%s|m]] готов" % _media[2]
	)
	# Choice question text: image in the middle, s size.
	# Options: start, middle (default m), end (l), image-only (m).
	var choice_question := QuestionData.make_choice(
		"Выберите [[img:%s|s]] вариант" % _media[0],
		[
			"[[img:%s|s]] Вариант один" % _media[0],
			"Вариант [[img:%s]] два" % _media[1],
			"Вариант три [[img:%s|l]]" % _media[2],
			"[[img:%s|m]]" % _media[3],
		],
		2
	)
	theme.questions.append(text_question)
	theme.questions.append(choice_question)
	quiz.themes.append(theme)

	_fields = {
		"question.text": text_question.text,
		"question.answer": text_question.answer,
		"choice.text": choice_question.text,
		"choice.option[0]": choice_question.options[0],
		"choice.option[1]": choice_question.options[1],
		"choice.option[2]": choice_question.options[2],
		"choice.option[3]": choice_question.options[3],
	}
	# Independent expectation: first-use order across text, answer, options.
	_expected_refs = PackedStringArray([_media[0], _media[1], _media[2], _media[3]])
	_check(quiz.is_playable(), "media quiz passes full validation", str(quiz.validate()))
	_check(RichText.refs_from_quiz(quiz) == _expected_refs, "in-memory quiz references the four expected images")
	return quiz


func _check_fields(quiz: QuizSet, context: String) -> void:
	var first := quiz.themes[0].questions[0]
	var second := quiz.themes[0].questions[1]
	var actual := {
		"question.text": first.text,
		"question.answer": first.answer,
		"choice.text": second.text,
		"choice.option[0]": second.options[0],
		"choice.option[1]": second.options[1],
		"choice.option[2]": second.options[2],
		"choice.option[3]": second.options[3],
	}
	for key in _fields:
		var expected := str(_fields[key])
		var got := str(actual[key])
		_check(
			got == expected,
			"%s preserves %s byte-for-byte" % [context, key],
			"" if got == expected else "got '%s' expected '%s'" % [got, expected]
		)


# ---------------------------------------------------------------------------
# 3. Save -> reload fidelity
# ---------------------------------------------------------------------------

func _test_save_and_reload(quiz: QuizSet) -> void:
	print("--- 3. Save -> reload token fidelity ---")
	var save_result := _store.save_quiz(quiz)
	_check(save_result.ok and quiz.id == QUIZ_TITLE, "save_quiz persists the media quiz", save_result.message)
	_quiz_id = quiz.id

	var loaded := _store.load_quiz(_quiz_id)
	_check(loaded != null, "load_quiz returns the saved media quiz")
	if loaded == null:
		return
	_check_fields(loaded, "reloaded quiz")
	var refs := RichText.refs_from_quiz(loaded)
	_check(refs == _expected_refs, "RichText.refs_from_quiz reports exactly the expected media files", str(refs))
	for name in _expected_refs:
		_check(
			_store.media_exists(_quiz_id, name) and _store.load_media_texture(_quiz_id, name) != null,
			"referenced media exists and loads after reload: %s" % name
		)


# ---------------------------------------------------------------------------
# 4. Bundle export -> delete -> import
# ---------------------------------------------------------------------------

func _test_bundle_roundtrip() -> void:
	print("--- 4. Bundle export -> delete -> import ---")
	var loaded := _store.load_quiz(_quiz_id)
	if loaded == null:
		_check(false, "bundle roundtrip requires a loaded quiz")
		return
	for name in RichText.refs_from_quiz(loaded):
		_original_bytes[name] = FileAccess.get_file_as_bytes(_store.media_path(_quiz_id, name))

	_bundle_path = TEST_ROOT.path_join("export").path_join(QuizBundle.make_bundle_filename(loaded.title))
	var exported := _store.export_quiz_bundle(_quiz_id, _bundle_path)
	_check(exported.ok and FileAccess.file_exists(_bundle_path), "export_quiz_bundle writes the .justquiz archive", exported.message)
	_check(not FileAccess.file_exists(_bundle_path + ".tmp"), "no .tmp file left after bundle export")
	_check_bundle_contents()

	var deleted := _store.delete_quiz(_quiz_id)
	_check(deleted.ok and not _store.quiz_exists(_quiz_id), "delete_quiz removes the saved quiz")
	_check(not DirAccess.dir_exists_absolute(_store.media_dir(_quiz_id)), "delete_quiz removes the quiz media folder")

	var imported := _store.import_quiz_bundle(_bundle_path)
	var import_data: Dictionary = imported.data if imported.ok and typeof(imported.data) == TYPE_DICTIONARY else {}
	var new_id := str(import_data.get("id", ""))
	_check(
		imported.ok and new_id == _quiz_id and int(import_data.get("media_count", -1)) == _expected_refs.size(),
		"import_quiz_bundle restores the same id and media count",
		imported.message
	)
	var restored := _store.load_quiz(new_id)
	_check(restored != null, "imported quiz loads from storage")
	if restored == null:
		return
	_check_fields(restored, "imported quiz")
	_check(RichText.refs_from_quiz(restored) == _expected_refs, "imported quiz references the same media files")
	var restored_files := _media_file_names(new_id)
	_check(restored_files == _sorted_names(_expected_refs), "imported media folder contains exactly the expected files", str(restored_files))
	for name in _expected_refs:
		var bytes := FileAccess.get_file_as_bytes(_store.media_path(new_id, name))
		var original: PackedByteArray = _original_bytes[name]
		_check(bytes == original, "image bytes identical after roundtrip: %s" % name, "%d vs %d bytes" % [bytes.size(), original.size()])
		_check(MediaStore.sha256_hex(bytes) == MediaStore.sha256_hex(original), "image sha256 identical after roundtrip: %s" % name)
		_check(_store.load_media_texture(new_id, name) != null, "imported image loads as a texture: %s" % name)


func _check_bundle_contents() -> void:
	var reader := ZIPReader.new()
	var open_error := reader.open(_bundle_path)
	_check(open_error == OK, "exported bundle opens as a ZIP archive")
	if open_error != OK:
		return
	var files := reader.get_files()
	var manifest_text := reader.read_file("manifest.json", true).get_string_from_utf8()
	var quiz_text := reader.read_file("quiz.json", true).get_string_from_utf8()
	var media_bytes_ok := true
	for name in _expected_refs:
		var entry := QuizBundle.MEDIA_PREFIX + name
		if not files.has(entry):
			media_bytes_ok = false
			continue
		var payload: PackedByteArray = reader.read_file(entry, true)
		var original: PackedByteArray = _original_bytes[name]
		if payload != original:
			media_bytes_ok = false
	reader.close()

	var manifest: Dictionary = {}
	var raw_manifest: Variant = _parse_json_text(manifest_text)
	if typeof(raw_manifest) == TYPE_DICTIONARY:
		manifest = raw_manifest
	var manifest_media: Array = []
	var raw_media: Variant = manifest.get("media", [])
	if typeof(raw_media) == TYPE_ARRAY:
		manifest_media = raw_media
	_check(
		str(manifest.get("format", "")) == QuizBundle.FORMAT_ID
		and int(manifest.get("format_version", 0)) == QuizBundle.FORMAT_VERSION
		and int(manifest.get("schema", 0)) == QuizSet.SCHEMA_VERSION,
		"bundle manifest declares the .justquiz format and schema"
	)
	_check(manifest_media == Array(_expected_refs), "bundle manifest lists every referenced image in order", str(manifest_media))
	_check(media_bytes_ok, "bundle media entries are byte-identical to the stored images")
	_check(not quiz_text.is_empty() and files.has("quiz.json"), "bundle contains a non-empty quiz.json")


# ---------------------------------------------------------------------------
# 5. Hostile bundles
# ---------------------------------------------------------------------------

func _test_hostile_bundles() -> void:
	print("--- 5. Hostile bundle rejection ---")
	var safe_quiz := QuizSet.create_default()
	safe_quiz.title = "HostileControl"
	var manifest := {
		"format": QuizBundle.FORMAT_ID,
		"format_version": QuizBundle.FORMAT_VERSION,
		"schema": QuizSet.SCHEMA_VERSION,
		"app_version": QuizBundle.APP_VERSION,
		"id": safe_quiz.title,
		"title": safe_quiz.title,
		"exported_at": "2026-01-01T00:00:00Z",
		"media": [],
	}
	var manifest_json := JSON.stringify(manifest)
	var quiz_json := JSON.stringify(safe_quiz.to_dict())
	var hostile_dir := TEST_ROOT.path_join("hostile")

	var control_path := hostile_dir.path_join("control.justquiz")
	_check(
		_make_zip_with_entries(control_path, {"manifest.json": manifest_json, "quiz.json": quiz_json}),
		"built control archive with safe entries"
	)
	var control := _store.import_quiz_bundle(control_path)
	_check(control.ok, "control archive with safe entries imports", control.message)
	if control.ok and typeof(control.data) == TYPE_DICTIONARY:
		var control_data: Dictionary = control.data
		_store.delete_quiz(str(control_data.get("id", "")))

	var quiz_files_before := _quiz_file_count()
	var payload: PackedByteArray = _original_bytes[_media[0]]

	var traversal_path := hostile_dir.path_join("traversal.justquiz")
	_check(
		_make_zip_with_entries(traversal_path, {
			"manifest.json": manifest_json,
			"quiz.json": quiz_json,
			"../escape.webp": "evil",
		}),
		"built archive with path-traversal entry"
	)
	var traversal := _store.import_quiz_bundle(traversal_path)
	_check(
		not traversal.ok and traversal.message.contains("недопустимый путь"),
		"rejects path-traversal entry '../escape.webp'",
		traversal.message
	)
	_check(not FileAccess.file_exists(TEST_ROOT.path_join("escape.webp")), "path-traversal entry wrote nothing outside the archive")

	var nested_path := hostile_dir.path_join("nested_media.justquiz")
	_check(
		_make_zip_with_entries(nested_path, {
			"manifest.json": manifest_json,
			"quiz.json": quiz_json,
			"media/sub/%s" % _media[0]: payload,
		}),
		"built archive with nested media entry"
	)
	var nested := _store.import_quiz_bundle(nested_path)
	_check(
		not nested.ok and nested.message.contains("media/sub"),
		"rejects non-bare media entry 'media/sub/<file>'",
		nested.message
	)

	var hidden_path := hostile_dir.path_join("hidden_media.justquiz")
	_check(
		_make_zip_with_entries(hidden_path, {
			"manifest.json": manifest_json,
			"quiz.json": quiz_json,
			"media/.hidden.webp": payload,
		}),
		"built archive with hidden media entry"
	)
	var hidden := _store.import_quiz_bundle(hidden_path)
	_check(
		not hidden.ok and hidden.message.contains(".hidden.webp"),
		"rejects unsafe media entry 'media/.hidden.webp'",
		hidden.message
	)

	var dotdot_path := hostile_dir.path_join("dotdot_media.justquiz")
	_check(
		_make_zip_with_entries(dotdot_path, {
			"manifest.json": manifest_json,
			"quiz.json": quiz_json,
			"media/../%s" % _media[0]: payload,
		}),
		"built archive with traversal inside the media prefix"
	)
	var dotdot := _store.import_quiz_bundle(dotdot_path)
	_check(
		not dotdot.ok and dotdot.message.contains("недопустимый путь"),
		"rejects traversal inside media prefix 'media/../<file>'",
		dotdot.message
	)

	_check(_quiz_file_count() == quiz_files_before, "rejected archives leave no quiz files behind")


# ---------------------------------------------------------------------------
# 6. Headless RichContentView rendering
# ---------------------------------------------------------------------------

func _test_rendering() -> void:
	print("--- 6. Headless RichContentView rendering ---")
	_stage = Control.new()
	_stage.name = "VerifyStage"
	_stage.size = Vector2(1280.0, 720.0)
	_stage.custom_minimum_size = Vector2(1280.0, 720.0)
	_stage.theme = ThemeFactory.build_default()
	root.add_child(_stage)

	_view = RichContentView.new()
	_view.size = VIEW_SIZE
	_view.texture_loader = func(qid: String, fname: String) -> Texture2D:
		_loader_calls.append(fname)
		return _store.load_media_texture(qid, fname)
	_stage.add_child(_view)

	# Question text: mixed text with two images -> RichTextLabel, one load per image.
	_render(str(_fields["question.text"]), RichContentView.SlotKind.QUESTION)
	var question_node := _view.get_content_node()
	_check(not _view.is_single_image_mode() and question_node is RichTextLabel, "question text with two images uses RichTextLabel")
	_check(_loader_calls == [_media[0], _media[1]], "question text loads one texture per image token", str(_loader_calls))
	_check(_view.get_child_count() == 1, "mixed field builds exactly one RichTextLabel child")
	var question_rtl: RichTextLabel = question_node as RichTextLabel
	_check(
		question_rtl != null and question_rtl.get_parsed_text() == _expected_parsed_text(str(_fields["question.text"])),
		"question text keeps its literal text around the images",
		"parsed='%s'" % [question_rtl.get_parsed_text() if question_rtl != null else "<null>"]
	)

	# Answer: image in the middle -> RichTextLabel with one image.
	_render(str(_fields["question.answer"]), RichContentView.SlotKind.ANSWER)
	_check(not _view.is_single_image_mode() and _view.get_content_node() is RichTextLabel, "answer with an inline image uses RichTextLabel")
	_check(_loader_calls == [_media[2]], "answer loads its image once", str(_loader_calls))

	# Choice question text: image in the middle.
	_render(str(_fields["choice.text"]), RichContentView.SlotKind.QUESTION)
	_check(_view.get_content_node() is RichTextLabel, "choice question text with an image uses RichTextLabel")
	_check(_loader_calls == [_media[0]], "choice question text loads its image once", str(_loader_calls))

	# Four options: start / middle / end / image-only.
	for index in range(4):
		var key := "choice.option[%d]" % index
		_render(str(_fields[key]), RichContentView.SlotKind.OPTION)
		if index == 3:
			_check(
				_view.is_single_image_mode() and _view.get_content_node() is TextureRect,
				"image-only option uses the single-image TextureRect fast path"
			)
			var rect: TextureRect = _view.get_content_node() as TextureRect
			_check(
				rect != null and rect.texture != null
				and rect.texture.get_width() == 64 and rect.texture.get_height() == 64,
				"image-only option renders the imported 64x64 texture"
			)
			var expected_h := float(RichContentView.target_height_for(
				RichContentView.SlotKind.OPTION, RichText.SIZE_MEDIUM, FONT_SIZE
			))
			_check(
				rect != null and is_equal_approx(rect.custom_minimum_size.y, expected_h),
				"image-only option height follows the OPTION/medium target",
				"got %.1f expected %.1f" % [rect.custom_minimum_size.y if rect != null else -1.0, expected_h]
			)
		else:
			_check(
				not _view.is_single_image_mode() and _view.get_content_node() is RichTextLabel,
				"option %d with surrounding text uses RichTextLabel" % index
			)
		_check(_loader_calls.size() == 1 and _loader_calls[0] == _media[index], "option %d loads exactly its image once" % index, str(_loader_calls))

	# Multi-image field without any text: NOT the single fast path; one load per image.
	_render("[[img:%s|s]] [[img:%s|l]]" % [_media[0], _media[1]], RichContentView.SlotKind.QUESTION)
	_check(
		not _view.is_single_image_mode() and _view.get_content_node() is RichTextLabel,
		"multi-image-only field uses RichTextLabel (never the single fast path)"
	)
	_check(_loader_calls == [_media[0], _media[1]], "multi-image-only field loads one texture per image token", str(_loader_calls))

	# Whitespace around a single image still qualifies for the fast path.
	_render("  [[img:%s|l]]  " % _media[3], RichContentView.SlotKind.QUESTION)
	_check(_view.is_single_image_mode() and _view.get_content_node() is TextureRect, "whitespace around one image still uses the single-image fast path")

	# Missing file in a single-image field: muted badge with stable height.
	_render("[[img:missing.webp]]", RichContentView.SlotKind.QUESTION)
	var badge: PanelContainer = _view.get_content_node() as PanelContainer
	var badge_label: Label = badge.get_node_or_null("MissingImageLabel") as Label if badge != null else null
	_check(
		badge != null and badge_label != null and badge_label.text == "[нет изображения: missing.webp]",
		"missing single image renders the framed badge",
		"text='%s'" % [badge_label.text if badge_label != null else "<null>"]
	)
	_check(
		badge_label != null and badge_label.get_theme_color("font_color").is_equal_approx(_palette.muted),
		"missing-image badge text uses the muted palette colour"
	)
	var single_h1 := _view.get_combined_minimum_size().y
	_render("[[img:missing.webp]]", RichContentView.SlotKind.QUESTION)
	var single_h2 := _view.get_combined_minimum_size().y
	_check(
		single_h1 > 0.0 and is_equal_approx(single_h1, single_h2),
		"missing-image badge keeps a stable non-zero height",
		"%.1f -> %.1f" % [single_h1, single_h2]
	)

	# Missing file in a mixed field: inline placeholder with stable height.
	_render("Фото [[img:gone.webp]] тут", RichContentView.SlotKind.QUESTION)
	var missing_rtl: RichTextLabel = _view.get_content_node() as RichTextLabel
	_check(
		missing_rtl != null and missing_rtl.get_parsed_text().contains("[нет изображения: gone.webp]"),
		"missing image in a mixed field renders an inline placeholder"
	)
	var mixed_h1 := _view.get_combined_minimum_size().y
	_render("Фото [[img:gone.webp]] тут", RichContentView.SlotKind.QUESTION)
	var mixed_h2 := _view.get_combined_minimum_size().y
	_check(
		mixed_h1 > 0.0 and is_equal_approx(mixed_h1, mixed_h2),
		"mixed missing-image field keeps a stable non-zero height",
		"%.1f -> %.1f" % [mixed_h1, mixed_h2]
	)

	_stage.queue_free()
	_stage = null
	_view = null


func _render(text: String, slot_kind: RichContentView.SlotKind) -> void:
	_loader_calls.clear()
	_view.set_content(_quiz_id, text, slot_kind, FONT_SIZE, HORIZONTAL_ALIGNMENT_CENTER, true, _palette)


# ---------------------------------------------------------------------------
# 7. Rename keeps media reachable
# ---------------------------------------------------------------------------

func _test_rename() -> void:
	print("--- 7. Rename keeps media reachable ---")
	var quiz := _store.load_quiz(_quiz_id)
	if quiz == null:
		_check(false, "rename requires a loaded quiz")
		return
	var old_id := _quiz_id

	quiz.title = "MediaE2E Renamed"
	var renamed := _store.save_quiz(quiz, old_id)
	var renamed_id := "MediaE2E Renamed"
	_check(renamed.ok and quiz.id == renamed_id, "save_quiz renames the quiz", renamed.message)
	_check(not DirAccess.dir_exists_absolute(_store.media_dir(old_id)), "old media folder is gone after rename")
	_check(not _store.quiz_exists(old_id), "old quiz file is gone after rename")
	var renamed_files := _media_file_names(renamed_id)
	_check(renamed_files == _sorted_names(_expected_refs), "media files followed the renamed id", str(renamed_files))
	var renamed_load_ok := true
	for name in _expected_refs:
		if _store.load_media_texture(renamed_id, name) == null:
			renamed_load_ok = false
	_check(renamed_load_ok, "every media file still loads after rename")

	# Case-only rename (Windows keeps the directory but changes its stored case).
	quiz.title = "mediae2e renamed"
	var case_renamed := _store.save_quiz(quiz, renamed_id)
	var case_id := "mediae2e renamed"
	_check(case_renamed.ok and quiz.id == case_id, "save_quiz allows a case-only rename", case_renamed.message)
	var dirs := DirAccess.get_directories_at(_store.media_root())
	_check(dirs.has(case_id), "media folder is listed under the lower-case id", str(dirs))
	var case_files := _media_file_names(case_id)
	_check(case_files == _sorted_names(_expected_refs), "media files survive the case-only rename", str(case_files))
	var reloaded := _store.load_quiz(case_id)
	_check(reloaded != null and reloaded.title == case_id, "renamed quiz reloads with the new title")
	var case_load_ok := true
	for name in _expected_refs:
		if _store.load_media_texture(case_id, name) == null:
			case_load_ok = false
	_check(case_load_ok, "every media file still loads after case-only rename")
	_quiz_id = case_id
