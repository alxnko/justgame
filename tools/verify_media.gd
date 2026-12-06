extends SceneTree

## Headless verification & benchmark suite for MediaStore, QuizBundle,
## AppSettings v2 fields, and SaveStore portable storage.
## Run with:
##   godot --headless --path . --script res://tools/verify_media.gd

var TEST_ROOT: String = "user://__media_test_%d/" % OS.get_process_id()

var _passed: int = 0
var _failed: int = 0
var _store: SaveStore
var _quizzes_changed_count: int = 0


func _initialize() -> void:
	_run_suite()


func _run_suite() -> void:
	MediaStore.remove_dir_recursive(TEST_ROOT)
	_store = SaveStore.new()
	root.add_child(_store)
	await process_frame
	_store.quizzes_changed.connect(_on_quizzes_changed)
	_store.set_storage_root(TEST_ROOT, [], true)

	print("=== Media, Bundle & Portable Storage Verification Suite ===")
	_test_operation_result_and_app_settings()
	_test_portable_storage_getters_and_fallback()
	_test_user_and_flat_data_migration()
	_test_media_import_formats_downscale_and_dedupe()
	_test_unsafe_names_and_missing_texture()
	_test_lru_cache_hit_miss_and_eviction()
	_test_prune_delete_rename_merge_rollback_and_duplicate()
	_test_backgrounds_import_load_delete()
	_test_bundle_roundtrip_collisions_draft_and_security()
	_test_benchmarks()

	if _store != null and is_instance_valid(_store):
		_store.flush_settings()
		_store.queue_free()
		await process_frame
	MediaStore.remove_dir_recursive(TEST_ROOT)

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
	MediaStore.remove_dir_recursive(sub_root)
	_store.set_storage_root(sub_root, legacy_dirs, true)
	_store.reset_stats()
	_quizzes_changed_count = 0
	return sub_root


func _make_test_image(width: int, height: int, seed_val: int) -> Image:
	var img := Image.create(width, height, false, Image.FORMAT_RGBA8)
	var r := float((seed_val * 53 + 29) % 256) / 255.0
	var g := float((seed_val * 97 + 61) % 256) / 255.0
	var b := float((seed_val * 149 + 13) % 256) / 255.0
	img.fill(Color(r, g, b, 1.0))
	var stripe := Color(1.0 - r, g * 0.5, 1.0 - b, 1.0)
	var limit_x := mini(width, 24)
	var limit_y := mini(height, 24)
	for y in range(limit_y):
		for x in range(limit_x):
			if ((x + y + seed_val) % 3) == 0:
				img.set_pixel(x, y, stripe)
	return img


func _save_source_image(path: String, img: Image, format: String) -> bool:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var err: Error = ERR_INVALID_PARAMETER
	match format:
		"png":
			err = img.save_png(path)
		"jpg":
			err = img.save_jpg(path, 0.9)
		"webp":
			err = img.save_webp(path, true, 0.85)
	return err == OK


func _write_raw_text(path: String, text: String) -> void:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.flush()
		f.close()


func _write_raw_bytes(path: String, bytes: PackedByteArray) -> void:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_buffer(bytes)
		f.flush()
		f.close()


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
		packer.start_file(entry_name)
		packer.write_file(bytes)
		packer.close_file()
	return packer.close() == OK


func _test_operation_result_and_app_settings() -> void:
	var r_default := OperationResult.success("Готово")
	_check(r_default.ok and r_default.message == "Готово" and r_default.data == null, "OperationResult.success keeps data=null by default")
	var r_data := OperationResult.success("Ок", {"id": "abc", "count": 2})
	var payload: Dictionary = r_data.data
	_check(r_data.ok and str(payload["id"]) == "abc" and int(payload["count"]) == 2, "OperationResult.success stores Variant data")

	var s := AppSettings.new()
	_check(
		s.theme_mode == "auto"
		and s.accent_color.is_equal_approx(Color("#F5B544"))
		and is_equal_approx(s.panel_opacity, 0.96)
		and s.background_image == ""
		and is_equal_approx(s.background_dim, 0.35)
		and s.presenter_enabled == false
		and s.presenter_screen == -1
		and s.presenter_fullscreen == true
		and s.window_size == Vector2i(1280, 720)
		and s.window_position == Vector2i(-1, -1)
		and s.reduced_motion == false,
		"AppSettings default values match contract"
	)

	s.theme_mode = "dark"
	s.accent_color = Color("#33AAFF")
	s.panel_opacity = 0.75
	s.background_image = "0123456789abcdef01234567.webp"
	s.background_dim = 0.5
	s.presenter_enabled = true
	s.presenter_screen = 1
	s.presenter_fullscreen = false
	s.window_size = Vector2i(1600, 900)
	s.window_position = Vector2i(120, 80)
	s.reduced_motion = true

	var cloned := s.clone()
	_check(
		cloned.theme_mode == "dark"
		and cloned.accent_color.is_equal_approx(Color("#33AAFF"))
		and is_equal_approx(cloned.panel_opacity, 0.75)
		and cloned.background_image == "0123456789abcdef01234567.webp"
		and is_equal_approx(cloned.background_dim, 0.5)
		and cloned.presenter_enabled == true
		and cloned.presenter_screen == 1
		and cloned.presenter_fullscreen == false
		and cloned.window_size == Vector2i(1600, 900)
		and cloned.window_position == Vector2i(120, 80)
		and cloned.reduced_motion == true,
		"AppSettings.clone copies all new fields"
	)

	var d := s.to_dict()
	var wsize: Variant = d.get("window_size", null)
	var wpos: Variant = d.get("window_position", null)
	_check(
		str(d.get("theme_mode", "")) == "dark"
		and str(d.get("accent", "")) == Color("#33AAFF").to_html(true)
		and typeof(wsize) == TYPE_ARRAY and (wsize as Array) == [1600, 900]
		and typeof(wpos) == TYPE_ARRAY and (wpos as Array) == [120, 80],
		"AppSettings.to_dict serializes expected keys and array coordinates"
	)

	var roundtrip := AppSettings.from_variant(d)
	_check(
		roundtrip.theme_mode == "dark"
		and roundtrip.window_size == Vector2i(1600, 900)
		and roundtrip.window_position == Vector2i(120, 80)
		and roundtrip.reduced_motion == true,
		"AppSettings.from_variant round-trips cleanly"
	)

	# Clamping & sanitization
	var clamped := AppSettings.from_variant({
		"theme_mode": "invalid_theme",
		"panel_opacity": 0.1,
		"background_dim": 5.0,
		"background_image": "../evil.webp",
		"presenter_screen": -99,
		"window_size": [100, 50],
	})
	_check(
		clamped.theme_mode == "auto"
		and is_equal_approx(clamped.panel_opacity, 0.55)
		and is_equal_approx(clamped.background_dim, 0.85)
		and clamped.background_image == ""
		and clamped.presenter_screen == -1
		and clamped.window_size == Vector2i(960, 540),
		"AppSettings.from_variant clamps out-of-range values and rejects unsafe background_image"
	)

	s.reset()
	_check(s.theme_mode == "auto" and s.window_size == Vector2i(1280, 720) and s.reduced_motion == false, "AppSettings.reset restores all defaults")

	# Legacy 5-key settings.json auto-upgrades to full 16-key compact JSON
	var sub_root := _reset_env("settings_upgrade")
	_write_raw_text(sub_root.path_join("settings.json"), '{"background":"141722ff","fullscreen":false,"last_quiz_id":"abc","team_count":3,"ui_scale":1.1}')
	var loaded := _store.load_settings()
	_check(loaded.team_count == 3 and loaded.theme_mode == "auto" and int(_store.save_stats["upgraded"]) == 1, "partial 5-key settings auto-upgrades in place")
	var writes_before := int(_store.save_stats["writes"])
	_store.load_settings()
	_check(int(_store.save_stats["writes"]) == writes_before, "reloading upgraded 16-key settings performs 0 writes")


func _test_portable_storage_getters_and_fallback() -> void:
	var sub_root := _reset_env("storage_getters")
	_check(_store.storage_root == sub_root, "storage_root getter reflects active root")
	_check(not _store.storage_path.is_empty() and not _store.storage_path.begins_with("user://"), "storage_path getter returns human-readable global path")
	_check(not _store.is_portable and not _store.storage_fallback, "user:// test root reports is_portable=false, storage_fallback=false")

	# Portable directory probe succeeds on writable absolute path
	var portable_dir := ProjectSettings.globalize_path(TEST_ROOT.path_join("portable_ok"))
	var ok_portable := _store.probe_portable_root(portable_dir, TEST_ROOT.path_join("fallback_unused"))
	_check(ok_portable and _store.is_portable and not _store.storage_fallback, "writable portable dir resolves with is_portable=true, storage_fallback=false")
	_check(not FileAccess.file_exists(portable_dir.path_join(".write_test")), ".write_test probe file cleaned up")

	# Fallback when portable path is blocked by an existing regular file
	var blocker := ProjectSettings.globalize_path(TEST_ROOT.path_join("portable_blocker_file"))
	_write_raw_text(blocker, "not a directory")
	var fallback_dir := TEST_ROOT.path_join("fallback_used")
	var ok_blocked := _store.probe_portable_root(blocker.path_join("data"), fallback_dir)
	_check(not ok_blocked and not _store.is_portable and _store.storage_fallback and _store.storage_root == fallback_dir, "unwritable portable dir falls back with storage_fallback=true")

	# Empty string restores default portable root
	_store.set_storage_root("", [], true)
	_check(_store.is_portable and not _store.storage_fallback and _store.storage_root.ends_with("data"), "set_storage_root('') restores default portable data root")
	_store.set_storage_root(TEST_ROOT, [], true)


func _test_user_and_flat_data_migration() -> void:
	# 1) user:// -> portable migration (non-destructive and idempotent)
	var fake_user := TEST_ROOT.path_join("fake_user_root")
	MediaStore.remove_dir_recursive(fake_user)
	var user_quiz := QuizSet.create_default()
	user_quiz.title = "ИзПрофиля"
	_write_raw_text(fake_user.path_join("quizzes/ИзПрофиля.json"), JSON.stringify(user_quiz.to_dict()))
	_write_raw_text(fake_user.path_join("settings.json"), '{"background":"223344ff","fullscreen":true,"last_quiz_id":"ИзПрофиля","team_count":4,"ui_scale":1.2}')

	var portable_target := ProjectSettings.globalize_path(TEST_ROOT.path_join("portable_migrated"))
	MediaStore.remove_dir_recursive(portable_target)
	_store.set_storage_root(portable_target, [], true)
	_store.reset_stats()
	_quizzes_changed_count = 0

	var did_migrate := _store.migrate_from_user_root(fake_user)
	_check(did_migrate and _store.quiz_exists("ИзПрофиля"), "user:// quiz imported into empty portable target")
	_check(_quizzes_changed_count == 1, "user:// migration emits quizzes_changed once")
	_check(FileAccess.file_exists(fake_user.path_join("quizzes/ИзПрофиля.json")), "user:// source quiz preserved (non-destructive)")
	var migrated_settings := _store.load_settings()
	_check(migrated_settings.team_count == 4 and migrated_settings.fullscreen, "user:// settings imported into portable target")

	# Second run must be idempotent (0 writes, 0 signals)
	_store.reset_stats()
	_quizzes_changed_count = 0
	var did_migrate2 := _store.migrate_from_user_root(fake_user)
	_check(not did_migrate2 and int(_store.save_stats["writes"]) == 0 and _quizzes_changed_count == 0, "user:// migration is idempotent")

	# 2) Flat data/*.json + data/settings at the portable root -> quizzes/<id>.json + moved to _legacy_backup
	var flat_root := ProjectSettings.globalize_path(TEST_ROOT.path_join("portable_flat"))
	MediaStore.remove_dir_recursive(flat_root)
	var flat_quiz := QuizSet.create_default()
	flat_quiz.title = "ПлоскийНабор"
	_write_raw_text(flat_root.path_join("ПлоскийНабор.json"), JSON.stringify(flat_quiz.to_dict(), "\t"))
	_write_raw_text(flat_root.path_join("settings"), '{"color":{"r":0.3,"g":0.5,"b":0.7}}')

	_store.set_storage_root(flat_root, [flat_root], true)
	_store.reset_stats()
	_quizzes_changed_count = 0
	_store.run_legacy_migration()
	_check(_store.quiz_exists("ПлоскийНабор"), "flat data/<id>.json converted to data/quizzes/<id>.json")
	_check(not FileAccess.file_exists(flat_root.path_join("ПлоскийНабор.json")), "flat source quiz moved out of portable root after write")
	_check(FileAccess.file_exists(flat_root.path_join("_legacy_backup/ПлоскийНабор.json")), "flat source quiz preserved in _legacy_backup")
	_check(FileAccess.file_exists(flat_root.path_join("settings.json")) and not FileAccess.file_exists(flat_root.path_join("settings")), "flat data/settings converted to settings.json and archived")
	_check(_quizzes_changed_count == 1, "flat migration emits quizzes_changed once")


func _test_media_import_formats_downscale_and_dedupe() -> void:
	var sub_root := _reset_env("media_import")
	var src_dir := sub_root.path_join("src_imgs")
	var quiz_id := "МедиаНабор"

	var png_path := src_dir.path_join("sample.png")
	var jpg_path := src_dir.path_join("sample.jpg")
	var webp_path := src_dir.path_join("sample.webp")
	_save_source_image(png_path, _make_test_image(128, 96, 1), "png")
	_save_source_image(jpg_path, _make_test_image(128, 96, 2), "jpg")
	_save_source_image(webp_path, _make_test_image(128, 96, 3), "webp")

	var r_png := _store.import_media(quiz_id, png_path)
	var r_jpg := _store.import_media(quiz_id, jpg_path)
	var r_webp := _store.import_media(quiz_id, webp_path)
	var png_name: String = str(r_png.data) if r_png.ok else ""
	var jpg_name: String = str(r_jpg.data) if r_jpg.ok else ""
	var webp_name: String = str(r_webp.data) if r_webp.ok else ""

	_check(r_png.ok and png_name.ends_with(".webp") and png_name.get_basename().length() == 24, "PNG imports to 24-hex WebP: %s" % png_name)
	_check(r_jpg.ok and jpg_name.ends_with(".webp") and jpg_name.get_basename().length() == 24, "JPEG imports to 24-hex WebP: %s" % jpg_name)
	_check(r_webp.ok and webp_name.ends_with(".webp") and webp_name.get_basename().length() == 24, "WebP imports to 24-hex WebP: %s" % webp_name)
	_check(_store.media_exists(quiz_id, png_name) and _store.media_exists(quiz_id, jpg_name) and _store.media_exists(quiz_id, webp_name), "imported media files exist on disk")

	# Deduplication: importing identical PNG returns exact same hash and skips rewrite
	var mtime_before := FileAccess.get_modified_time(_store.media_path(quiz_id, png_name))
	var r_dup := _store.import_media(quiz_id, png_path)
	var mtime_after := FileAccess.get_modified_time(_store.media_path(quiz_id, png_name))
	_check(r_dup.ok and str(r_dup.data) == png_name and mtime_before == mtime_after, "duplicate image import deduplicates cleanly")

	# Downscale: 3200x1600 -> 2560x1280
	var big_path := src_dir.path_join("big.png")
	_save_source_image(big_path, _make_test_image(3200, 1600, 7), "png")
	var r_big := _store.import_media(quiz_id, big_path)
	var big_name: String = str(r_big.data) if r_big.ok else ""
	var big_tex := _store.load_media_texture(quiz_id, big_name)
	_check(r_big.ok and big_tex != null and big_tex.get_width() == 2560 and big_tex.get_height() == 1280, "oversized 3200x1600 image downscaled to 2560x1280")

	# Invalid inputs rejected cleanly without leftover temp files
	var bad_ext := src_dir.path_join("notes.txt")
	_write_raw_text(bad_ext, "hello")
	var empty_png := src_dir.path_join("empty.png")
	_write_raw_bytes(empty_png, PackedByteArray())
	var corrupt_png := src_dir.path_join("corrupt.png")
	_write_raw_text(corrupt_png, "not valid png bytes at all")

	_check(not _store.import_media(quiz_id, src_dir.path_join("missing.png")).ok, "missing source file rejected")
	_check(not _store.import_media(quiz_id, bad_ext).ok, "unsupported extension rejected")
	_check(not _store.import_media(quiz_id, empty_png).ok, "empty 0-byte image rejected")
	_check(not _store.import_media(quiz_id, corrupt_png).ok, "corrupt image bytes rejected")

	var leftover_tmp := false
	for f in DirAccess.get_files_at(_store.media_dir(quiz_id)):
		if f.begins_with(".tmp_") or f.ends_with(".tmp"):
			leftover_tmp = true
	_check(not leftover_tmp, "no leftover .tmp files in media dir after failed imports")


func _test_unsafe_names_and_missing_texture() -> void:
	_reset_env("unsafe_and_missing")
	var quiz_id := "Безопасность"
	var unsafe_names := [
		"../evil.webp",
		"/etc/passwd.webp",
		"C:\\evil.webp",
		"sub/img.webp",
		".hidden.webp",
		"bad..name.webp",
		"script.exe",
		"",
	]
	var all_rejected := true
	for name in unsafe_names:
		if MediaStore.is_safe_filename(name):
			all_rejected = false
		if not _store.media_path(quiz_id, name).is_empty():
			all_rejected = false
		if _store.media_exists(quiz_id, name):
			all_rejected = false
		if _store.load_media_texture(quiz_id, name) != null:
			all_rejected = false
	_check(all_rejected, "unsafe media filenames rejected across all APIs")

	_check(not _store.import_media("../escape", "user://missing.png").ok, "unsafe quiz_id rejected by import_media")
	_check(_store.load_media_texture("../escape", "0123456789abcdef01234567.webp") == null, "unsafe quiz_id returns null texture")

	var missing_tex := _store.load_media_texture(quiz_id, "0123456789abcdef01234567.webp")
	_check(missing_tex == null, "missing texture returns null cleanly without engine error")


func _test_lru_cache_hit_miss_and_eviction() -> void:
	var sub_root := _reset_env("lru_cache")
	var src_dir := sub_root.path_join("src")
	var quiz_id := "Кэш"

	var imported: Array[String] = []
	for i in range(36):
		var p := src_dir.path_join("img_%02d.png" % i)
		_save_source_image(p, _make_test_image(32, 32, i + 100), "png")
		var r := _store.import_media(quiz_id, p)
		if r.ok:
			imported.append(str(r.data))

	_check(imported.size() == 36, "imported 36 distinct images for LRU test")
	_store.reset_stats()
	_store.clear_media_cache()

	# First load -> miss; second load -> hit
	var t1 := _store.load_media_texture(quiz_id, imported[0])
	var t2 := _store.load_media_texture(quiz_id, imported[0])
	_check(t1 != null and t1 == t2 and _store.media_cache_misses() == 1 and _store.media_cache_hits() == 1, "texture cache miss then hit returns cached Texture2D")

	# Fill past 32-entry limit
	_store.reset_stats()
	_store.clear_media_cache()
	for name in imported:
		_store.load_media_texture(quiz_id, name)
	_check(_store.media_cache_size() == MediaStore.MAX_CACHE_ENTRIES, "LRU cache capped at %d entries" % MediaStore.MAX_CACHE_ENTRIES)

	# Newest entry hits; oldest (0..3) were evicted and miss
	var hits_before := _store.media_cache_hits()
	var misses_before := _store.media_cache_misses()
	_store.load_media_texture(quiz_id, imported[35])
	_check(_store.media_cache_hits() == hits_before + 1, "most recent texture served from LRU cache")
	_store.load_media_texture(quiz_id, imported[0])
	_check(_store.media_cache_misses() == misses_before + 1, "evicted oldest texture triggers cache miss")


func _test_prune_delete_rename_merge_rollback_and_duplicate() -> void:
	var sub_root := _reset_env("lifecycle")
	var src_dir := sub_root.path_join("src")

	var p1 := src_dir.path_join("a.png")
	var p2 := src_dir.path_join("b.png")
	var p3 := src_dir.path_join("c.png")
	_save_source_image(p1, _make_test_image(48, 48, 11), "png")
	_save_source_image(p2, _make_test_image(48, 48, 22), "png")
	_save_source_image(p3, _make_test_image(48, 48, 33), "png")

	# 1) Prune media
	var quiz := QuizSet.create_default()
	quiz.title = "ЖизненныйЦикл"
	_store.save_quiz(quiz)
	var f1 := str(_store.import_media(quiz.id, p1).data)
	var f2 := str(_store.import_media(quiz.id, p2).data)
	var f3 := str(_store.import_media(quiz.id, p3).data)
	_store.load_media_texture(quiz.id, f2)
	var prune_res := _store.prune_media(quiz.id, PackedStringArray([f1]))
	_check(prune_res.ok and int(prune_res.data) == 2, "prune_media removes 2 unreferenced files")
	_check(_store.media_exists(quiz.id, f1) and not _store.media_exists(quiz.id, f2) and not _store.media_exists(quiz.id, f3), "prune_media keeps only referenced file")
	_check(_store.load_media_texture(quiz.id, f2) == null, "pruned texture evicted from cache")

	# 2) Rename move (different ID)
	quiz.title = "НовоеИмя"
	var ren_res := _store.save_quiz(quiz, "ЖизненныйЦикл")
	_check(ren_res.ok and quiz.id == "НовоеИмя", "save_quiz rename succeeds")
	_check(_store.media_exists("НовоеИмя", f1) and not DirAccess.dir_exists_absolute(_store.media_dir("ЖизненныйЦикл")), "media dir moved on title rename")

	# 3) Case-only rename on Windows
	var case_quiz := QuizSet.create_default()
	case_quiz.title = "CaseMediaQuiz"
	_store.save_quiz(case_quiz)
	var cf := str(_store.import_media(case_quiz.id, p1).data)
	case_quiz.title = "casemediaquiz"
	var case_ren := _store.save_quiz(case_quiz, "CaseMediaQuiz")
	var media_dirs := DirAccess.get_directories_at(_store.media_root())
	_check(case_ren.ok and _store.media_exists("casemediaquiz", cf) and media_dirs.has("casemediaquiz"), "case-only rename moves media dir and preserves image")

	# 4) Rename merge when target media dir already exists
	var merge_quiz := QuizSet.create_default()
	merge_quiz.title = "MergeSource"
	_store.save_quiz(merge_quiz)
	var mf1 := str(_store.import_media("MergeSource", p1).data)
	var mf2 := str(_store.import_media("MergeTarget", p2).data)
	merge_quiz.title = "MergeTarget"
	var merge_res := _store.save_quiz(merge_quiz, "MergeSource")
	_check(merge_res.ok and _store.media_exists("MergeTarget", mf1) and _store.media_exists("MergeTarget", mf2), "rename merges media when target dir already exists")

	# 5) Rollback media move when JSON write fails
	var rb_quiz := QuizSet.create_default()
	rb_quiz.title = "RollbackSrc"
	_store.save_quiz(rb_quiz)
	var rf1 := str(_store.import_media("RollbackSrc", p1).data)
	var blocker_tmp := _store.quiz_path("RollbackDst") + ".tmp"
	DirAccess.make_dir_recursive_absolute(blocker_tmp)
	rb_quiz.title = "RollbackDst"
	var rb_res := _store.save_quiz(rb_quiz, "RollbackSrc")
	MediaStore.remove_dir_recursive(blocker_tmp)
	_check(not rb_res.ok, "save_quiz fails when JSON write is blocked")
	_check(_store.media_exists("RollbackSrc", rf1) and not _store.media_exists("RollbackDst", rf1), "media move rolled back cleanly on JSON write failure")

	# 6) Duplicate quiz copies JSON and media with unique Russian title suffixes
	_quizzes_changed_count = 0
	var dup1 := _store.duplicate_quiz("НовоеИмя")
	var dup1_id: String = str(dup1.data) if dup1.ok else ""
	var dup2 := _store.duplicate_quiz("НовоеИмя")
	var dup2_id: String = str(dup2.data) if dup2.ok else ""
	_check(dup1.ok and dup1_id == "НовоеИмя (копия)" and _store.media_exists(dup1_id, f1), "duplicate_quiz creates '(копия)' with media")
	_check(dup2.ok and dup2_id == "НовоеИмя (копия 2)" and _store.media_exists(dup2_id, f1), "second duplicate_quiz creates '(копия 2)' with media")
	_check(_quizzes_changed_count == 2, "duplicate_quiz emits quizzes_changed once per copy")

	# 7) Delete quiz cleans up media dir recursively
	var del_res := _store.delete_quiz(dup1_id)
	_check(del_res.ok and not _store.quiz_exists(dup1_id) and not DirAccess.dir_exists_absolute(_store.media_dir(dup1_id)), "delete_quiz removes media/<id> recursively")
	_check(_store.media_exists("НовоеИмя", f1), "deleting duplicate leaves original quiz media untouched")


func _test_backgrounds_import_load_delete() -> void:
	var sub_root := _reset_env("backgrounds")
	var src_dir := sub_root.path_join("src")
	var bg_src := src_dir.path_join("wall.png")
	_save_source_image(bg_src, _make_test_image(3000, 1500, 42), "png")

	var imp := _store.import_background(bg_src)
	var bg_name: String = str(imp.data) if imp.ok else ""
	_check(imp.ok and MediaStore.is_safe_filename(bg_name) and bg_name.ends_with(".webp"), "import_background stores WebP bare filename: %s" % bg_name)
	_check(FileAccess.file_exists(_store.background_path(bg_name)), "background file exists under backgrounds_dir()")

	var tex := _store.load_background_texture(bg_name)
	_check(tex != null and tex.get_width() == 2560 and tex.get_height() == 1280, "background image downscaled <=2560 and loaded as Texture2D")
	_check(_store.load_background_texture("missing_bg.webp") == null, "missing background returns null cleanly")
	_check(_store.load_background_texture("../evil.webp") == null, "unsafe background filename returns null")

	var del_bad := _store.delete_background("../evil.webp")
	_check(not del_bad.ok, "delete_background rejects unsafe filename")
	var del_ok := _store.delete_background(bg_name)
	_check(del_ok.ok and not FileAccess.file_exists(_store.background_path(bg_name)) and _store.load_background_texture(bg_name) == null, "delete_background removes file and invalidates cache")


func _test_bundle_roundtrip_collisions_draft_and_security() -> void:
	var sub_root := _reset_env("bundles")
	var src_dir := sub_root.path_join("src")
	var out_dir := sub_root.path_join("exports")

	_check(QuizBundle.make_bundle_filename("  Мой:Набор?  ") == "Мой Набор.justquiz", "make_bundle_filename produces safe .justquiz filename")

	# Prepare playable quiz with 2 inline images
	var quiz := QuizSet.create_default()
	quiz.title = "ПакетСМедиа"
	_store.save_quiz(quiz)
	var p1 := src_dir.path_join("q1.png")
	var p2 := src_dir.path_join("q2.jpg")
	_save_source_image(p1, _make_test_image(160, 120, 71), "png")
	_save_source_image(p2, _make_test_image(160, 120, 72), "jpg")
	var img1 := str(_store.import_media(quiz.id, p1).data)
	var img2 := str(_store.import_media(quiz.id, p2).data)

	quiz.themes[0].questions[0].text = "Вопрос с картинкой [[img:%s|l]]" % img1
	quiz.themes[0].questions[1].answer = "Ответ [[img:%s|s]]" % img2
	_store.save_quiz(quiz, quiz.id)

	var bundle_path := out_dir.path_join(QuizBundle.make_bundle_filename(quiz.title))
	var exp_res := _store.export_quiz_bundle(quiz.id, bundle_path)
	_check(exp_res.ok and str(exp_res.data) == bundle_path and FileAccess.file_exists(bundle_path), "export_quiz_bundle writes .justquiz archive")
	_check(not FileAccess.file_exists(bundle_path + ".tmp"), "no .tmp left after bundle export")

	# Inspect ZIP entries, manifest, and compact schema-2 quiz.json
	var zr := ZIPReader.new()
	var zr_open := zr.open(bundle_path)
	var zfiles := zr.get_files() if zr_open == OK else PackedStringArray()
	var manifest_text := zr.read_file("manifest.json", true).get_string_from_utf8() if zr_open == OK else ""
	var quiz_text := zr.read_file("quiz.json", true).get_string_from_utf8() if zr_open == OK else ""
	zr.close()

	var m_json := JSON.new()
	var m_ok := m_json.parse(manifest_text) == OK and typeof(m_json.data) == TYPE_DICTIONARY
	var m_dict: Dictionary = m_json.data if m_ok else {}
	_check(
		m_ok
		and str(m_dict.get("format", "")) == "justgame.quiz"
		and int(m_dict.get("format_version", 0)) == 1
		and int(m_dict.get("schema", 0)) == 2
		and not str(m_dict.get("exported_at", "")).is_empty()
		and zfiles.has("media/" + img1)
		and zfiles.has("media/" + img2),
		"bundle manifest.json and media entries match specification"
	)
	_check(quiz_text.contains('"schema":2') and not quiz_text.contains("\n") and not quiz_text.contains("\t"), "bundle quiz.json is compact schema 2")

	# Missing referenced image fails export and names the missing image
	var broken_quiz := QuizSet.create_default()
	broken_quiz.title = "БитыйЭкспорт"
	broken_quiz.themes[0].questions[0].text = "Где картинка [[img:deadbeef0123456789abcdef.webp]]?"
	_store.save_quiz(broken_quiz)
	var bad_exp := _store.export_quiz_bundle(broken_quiz.id, out_dir.path_join("broken.justquiz"))
	_check(not bad_exp.ok and bad_exp.message.contains("deadbeef0123456789abcdef.webp"), "export fails naming first missing referenced image")

	# Import roundtrip into clean store
	var import_root := _reset_env("bundles_import")
	var imp1 := _store.import_quiz_bundle(bundle_path)
	var imp1_data: Dictionary = imp1.data if imp1.ok and typeof(imp1.data) == TYPE_DICTIONARY else {}
	_check(
		imp1.ok
		and str(imp1_data.get("id", "")) == "ПакетСМедиа"
		and str(imp1_data.get("title", "")) == "ПакетСМедиа"
		and int(imp1_data.get("media_count", -1)) == 2,
		"bundle roundtrip import returns expected metadata"
	)
	_check(_quizzes_changed_count == 1, "bundle import emits quizzes_changed once")
	var loaded_imp := _store.load_quiz("ПакетСМедиа")
	_check(loaded_imp != null and _store.load_media_texture("ПакетСМедиа", img1) != null and _store.load_media_texture("ПакетСМедиа", img2) != null, "imported quiz and both media images load cleanly")

	# ID collision remapping (-2, -3)
	var imp2 := _store.import_quiz_bundle(bundle_path)
	var imp3 := _store.import_quiz_bundle(bundle_path)
	var id2: String = str((imp2.data as Dictionary).get("id", "")) if imp2.ok else ""
	var id3: String = str((imp3.data as Dictionary).get("id", "")) if imp3.ok else ""
	_check(imp2.ok and id2 == "ПакетСМедиа-2" and _store.media_exists(id2, img1), "collision import remapped to -2 with media")
	_check(imp3.ok and id3 == "ПакетСМедиа-3" and _store.media_exists(id3, img2), "second collision import remapped to -3 with media")

	# Draft export + import (drafts allowed)
	var draft := QuizSet.new_blank("ЧерновикПакет")
	draft.themes[0].questions[0].text = "Черновик [[img:%s]]" % img1
	_store.save_quiz(draft)
	DirAccess.make_dir_recursive_absolute(_store.media_dir(draft.id))
	DirAccess.copy_absolute(_store.media_path("ПакетСМедиа", img1), _store.media_path(draft.id, img1))
	var draft_bundle := out_dir.path_join("draft.justquiz")
	var exp_draft := _store.export_quiz_bundle(draft.id, draft_bundle)
	var imp_draft := _store.import_quiz_bundle(draft_bundle)
	var draft_new_id: String = str((imp_draft.data as Dictionary).get("id", "")) if imp_draft.ok else ""
	var reloaded_draft := _store.load_quiz(draft_new_id)
	_check(exp_draft.ok and imp_draft.ok and reloaded_draft != null and not reloaded_draft.is_playable() and _store.media_exists(draft_new_id, img1), "draft quiz bundle exports and imports cleanly")

	# Malicious & corrupt bundle rejection tests
	var bad_dir := import_root.path_join("malicious")
	var valid_quiz_str := JSON.stringify(QuizSet.create_default().to_dict())
	var valid_manifest_str := JSON.stringify({
		"format": "justgame.quiz",
		"format_version": 1,
		"schema": 2,
		"app_version": "1.0.0",
		"id": "Safe",
		"title": "Safe",
		"exported_at": "2026-01-01T00:00:00Z",
		"media": [],
	})

	var zip_slip := bad_dir.path_join("zipslip.justquiz")
	_make_zip_with_entries(zip_slip, {
		"manifest.json": valid_manifest_str,
		"quiz.json": valid_quiz_str,
		"../escape.txt": "evil",
	})
	_check(not _store.import_quiz_bundle(zip_slip).ok, "rejects zip-slip entry '../escape.txt'")

	var nested_media := bad_dir.path_join("nested.justquiz")
	_make_zip_with_entries(nested_media, {
		"manifest.json": valid_manifest_str,
		"quiz.json": valid_quiz_str,
		"media/sub/a.webp": "evil",
	})
	_check(not _store.import_quiz_bundle(nested_media).ok, "rejects nested media entry 'media/sub/a.webp'")

	var backslash_entry := bad_dir.path_join("backslash.justquiz")
	_make_zip_with_entries(backslash_entry, {
		"manifest.json": valid_manifest_str,
		"quiz.json": valid_quiz_str,
		"media\\a.webp": "evil",
	})
	_check(not _store.import_quiz_bundle(backslash_entry).ok, "rejects backslash media entry")

	var exe_media := bad_dir.path_join("exe.justquiz")
	_make_zip_with_entries(exe_media, {
		"manifest.json": valid_manifest_str,
		"quiz.json": valid_quiz_str,
		"media/payload.exe": "MZ",
	})
	_check(not _store.import_quiz_bundle(exe_media).ok, "rejects non-image media extension .exe")

	var bad_ver := bad_dir.path_join("bad_ver.justquiz")
	_make_zip_with_entries(bad_ver, {
		"manifest.json": JSON.stringify({"format": "justgame.quiz", "format_version": 99, "schema": 2, "media": []}),
		"quiz.json": valid_quiz_str,
	})
	_check(not _store.import_quiz_bundle(bad_ver).ok, "rejects unsupported format_version")

	var bad_schema := bad_dir.path_join("bad_schema.justquiz")
	_make_zip_with_entries(bad_schema, {
		"manifest.json": JSON.stringify({"format": "justgame.quiz", "format_version": 1, "schema": 99, "media": []}),
		"quiz.json": valid_quiz_str,
	})
	_check(not _store.import_quiz_bundle(bad_schema).ok, "rejects unsupported manifest schema")

	var corrupt_img_zip := bad_dir.path_join("corrupt_img.justquiz")
	_make_zip_with_entries(corrupt_img_zip, {
		"manifest.json": JSON.stringify({"format": "justgame.quiz", "format_version": 1, "schema": 2, "media": ["0123456789abcdef01234567.webp"]}),
		"quiz.json": valid_quiz_str,
		"media/0123456789abcdef01234567.webp": "not a real webp image",
	})
	_check(not _store.import_quiz_bundle(corrupt_img_zip).ok, "rejects corrupt image payload inside bundle")

	var not_zip := bad_dir.path_join("corrupt.justquiz")
	_write_raw_text(not_zip, "definitely not a zip file")
	_check(not _store.import_quiz_bundle(not_zip).ok, "rejects non-ZIP corrupt bundle")

	# Rollback media when JSON write fails during bundle import
	var rb_root := _reset_env("bundle_rollback")
	var rb_blocker := _store.quiz_path("ПакетСМедиа") + ".tmp"
	DirAccess.make_dir_recursive_absolute(rb_blocker)
	var rb_imp := _store.import_quiz_bundle(bundle_path)
	MediaStore.remove_dir_recursive(rb_blocker)
	_check(not rb_imp.ok and not DirAccess.dir_exists_absolute(_store.media_dir("ПакетСМедиа")), "bundle import rolls back staged media on JSON write failure")


func _test_benchmarks() -> void:
	var sub_root := _reset_env("benchmarks")
	var src_dir := sub_root.path_join("src")
	var quiz_id := "Бенчмарк"

	# Generate 50 distinct 512x384 PNGs first (exclude generation from import timing)
	var src_paths: Array[String] = []
	for i in range(50):
		var p := src_dir.path_join("bench_%02d.png" % i)
		_save_source_image(p, _make_test_image(512, 384, i + 500), "png")
		src_paths.append(p)

	# 1) Measure 50 imports
	var imported: Array[String] = []
	var t_imp0 := Time.get_ticks_usec()
	for p in src_paths:
		var r := _store.import_media(quiz_id, p)
		if r.ok:
			imported.append(str(r.data))
	var t_imp1 := Time.get_ticks_usec()
	var imp_ms := float(t_imp1 - t_imp0) / 1000.0
	_check(imported.size() == 50, "benchmark imported all 50 images")

	# 2) Warm 10 textures in cache, then measure 100 cache hits
	_store.reset_stats()
	_store.clear_media_cache()
	for i in range(10):
		_store.load_media_texture(quiz_id, imported[i])
	var hits_before := _store.media_cache_hits()
	var t_hit0 := Time.get_ticks_usec()
	for i in range(100):
		var tex := _store.load_media_texture(quiz_id, imported[i % 10])
		if tex == null:
			_check(false, "benchmark cache hit returned null")
			return
	var t_hit1 := Time.get_ticks_usec()
	var hits_ms := float(t_hit1 - t_hit0) / 1000.0
	_check(_store.media_cache_hits() - hits_before == 100, "benchmark recorded 100 media cache hits")

	# 3) Measure 1 bundle export + 1 bundle import (quiz referencing 10 images)
	var bquiz := QuizSet.create_default()
	bquiz.title = "Бенчмарк"
	for i in range(10):
		bquiz.themes[i % 5].questions[i / 5].text = "Вопрос %d [[img:%s]]" % [i + 1, imported[i]]
	_store.save_quiz(bquiz)

	var bundle_path := sub_root.path_join("bench.justquiz")
	var t_exp0 := Time.get_ticks_usec()
	var exp_r := _store.export_quiz_bundle(bquiz.id, bundle_path)
	var t_exp1 := Time.get_ticks_usec()
	var exp_ms := float(t_exp1 - t_exp0) / 1000.0
	var bundle_bytes := FileAccess.get_size(bundle_path)

	var t_bimp0 := Time.get_ticks_usec()
	var bimp_r := _store.import_quiz_bundle(bundle_path)
	var t_bimp1 := Time.get_ticks_usec()
	var bimp_ms := float(t_bimp1 - t_bimp0) / 1000.0
	_check(exp_r.ok and bimp_r.ok, "benchmark bundle export + import succeeded")

	print("[METRIC] 50 image imports (512x384 PNG -> WebP): %.2f ms (%.2f ms/img)" % [imp_ms, imp_ms / 50.0])
	print("[METRIC] 100 media texture cache hits:           %.3f ms (%.2f us/hit)" % [hits_ms, (hits_ms * 1000.0) / 100.0])
	print("[METRIC] Bundle export (10 images, %d B):        %.2f ms" % [bundle_bytes, exp_ms])
	print("[METRIC] Bundle import (10 images, %d B):        %.2f ms" % [bundle_bytes, bimp_ms])
