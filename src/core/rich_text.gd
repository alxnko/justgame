class_name RichText
extends RefCounted

## Inline rich text for question/answer/option fields.
##
## Grammar:
##   [[img:<file>]]          inline image, medium size
##   [[img:<file>|s]]        small inline image (about one line tall)
##   [[img:<file>|m]]        medium (same as no suffix)
##   [[img:<file>|l]]        large image (about four lines tall)
##
## Everything outside a valid token is literal text, so all legacy plain-text
## quizzes keep working unchanged. A malformed or unsafe token is left as text.
## The <file> is a bare filename inside `data/media/<quiz-id>/`; no paths.

enum Size {
	SMALL,
	MEDIUM,
	LARGE,
}

const SIZE_SMALL := "s"
const SIZE_MEDIUM := "m"
const SIZE_LARGE := "l"
const MAX_FILE_NAME_LENGTH := 128

const TOKEN_PATTERN := "\\[\\[img:([A-Za-z0-9][A-Za-z0-9_.-]*\\.(?i:webp|png|jpg|jpeg))(?:\\|([sml]))?\\]\\]"
const FILE_PATTERN := "^[A-Za-z0-9][A-Za-z0-9_.-]*\\.(?i:webp|png|jpg|jpeg)$"

static var _token_regex: RegEx
static var _file_regex: RegEx
static var _space_regex: RegEx


## Parses a rich-text string into ordered text/image runs.
static func parse(text: String) -> Array[RichTextRun]:
	var runs: Array[RichTextRun] = []
	if text.is_empty():
		return runs
	if not text.contains("[[img:"):
		_append_text(runs, text)
		return runs
	_ensure_regexes()

	var cursor := 0
	for match_result in _token_regex.search_all(text):
		var start := match_result.get_start(0)
		var end := match_result.get_end(0)
		var file := match_result.get_string(1)
		if not _is_safe_file(file):
			continue
		if start > cursor:
			_append_text(runs, text.substr(cursor, start - cursor))
		var image := RichTextRun.new()
		image.kind = RichTextRun.Kind.IMAGE
		image.file = file
		image.size = normalize_size(match_result.get_string(2))
		runs.append(image)
		cursor = end

	if cursor < text.length():
		_append_text(runs, text.substr(cursor))
	if runs.is_empty():
		_append_text(runs, text)
	return runs


## Unique media filenames referenced by a rich-text string, in first-use order.
static func image_refs(text: String) -> PackedStringArray:
	var refs := PackedStringArray()
	if not text.contains("[[img:"):
		return refs
	var seen: Dictionary = {}
	for run in parse(text):
		if not run.is_image():
			continue
		if seen.has(run.file):
			continue
		seen[run.file] = true
		refs.append(run.file)
	return refs


## Unique media filenames referenced anywhere in a quiz (text, answer, options).
static func refs_from_quiz(quiz: QuizSet) -> PackedStringArray:
	var refs := PackedStringArray()
	var seen: Dictionary = {}
	if quiz == null:
		return refs
	for theme in quiz.themes:
		if theme == null:
			continue
		for question in theme.questions:
			if question == null:
				continue
			_append_refs(question.text, refs, seen)
			_append_refs(question.answer, refs, seen)
			for option in question.options:
				_append_refs(option, refs, seen)
	return refs


static func has_images(text: String) -> bool:
	if not text.contains("[[img:"):
		return false
	for run in parse(text):
		if run.is_image():
			return true
	return false


## True when the field contains at least one image and no visible text.
static func is_image_only(text: String) -> bool:
	if not text.contains("[[img:"):
		return false
	var found_image := false
	for run in parse(text):
		if run.is_image():
			found_image = true
		elif not run.text.strip_edges().is_empty():
			return false
	return found_image


## True ONLY when the field has strictly one image run and all text runs are whitespace-only.
static func is_single_image_only(text: String) -> bool:
	if not text.contains("[[img:"):
		return false
	var image_count := 0
	for run in parse(text):
		if run.is_image():
			image_count += 1
			if image_count > 1:
				return false
		elif not run.text.strip_edges().is_empty():
			return false
	return image_count == 1


## True when the field has at least one valid image token or non-whitespace literal text.
static func has_meaningful_content(text: String) -> bool:
	if not text.contains("[[img:"):
		return not text.strip_edges().is_empty()
	if has_images(text):
		return true
	return not plain_text(text).is_empty()


static func first_image(text: String) -> String:
	if not text.contains("[[img:"):
		return ""
	for run in parse(text):
		if run.is_image():
			return run.file
	return ""


## Text with image tokens removed, suitable for lists, tooltips and validation.
static func plain_text(text: String) -> String:
	if not text.contains("[[img:"):
		if text.is_empty():
			return ""
		_ensure_regexes()
		return _space_regex.sub(text, " ", true).strip_edges()
	var joined := ""
	for run in parse(text):
		if run.is_text():
			joined += run.text
	_ensure_regexes()
	return _space_regex.sub(joined, " ", true).strip_edges()


static func make_image_token(file: String, size: String = SIZE_MEDIUM) -> String:
	if not _is_safe_file(file):
		return ""
	var normalized := normalize_size(size)
	if normalized == SIZE_MEDIUM:
		return "[[img:%s]]" % file
	return "[[img:%s|%s]]" % [file, normalized]


static func normalize_size(raw: String) -> String:
	match raw:
		SIZE_SMALL:
			return SIZE_SMALL
		SIZE_LARGE:
			return SIZE_LARGE
		_:
			return SIZE_MEDIUM


static func _is_safe_file(file: String) -> bool:
	if file.is_empty() or file.length() > MAX_FILE_NAME_LENGTH:
		return false
	if file.begins_with(".") or file.contains(".."):
		return false
	if file.contains("/") or file.contains("\\") or file.contains(":"):
		return false
	_ensure_regexes()
	return _file_regex.search(file) != null


static func _append_text(runs: Array[RichTextRun], text: String) -> void:
	if text.is_empty():
		return
	if not runs.is_empty() and runs[runs.size() - 1].is_text():
		runs[runs.size() - 1].text += text
		return
	var run := RichTextRun.new()
	run.kind = RichTextRun.Kind.TEXT
	run.text = text
	runs.append(run)


static func _append_refs(text: String, refs: PackedStringArray, seen: Dictionary) -> void:
	for file in image_refs(text):
		if seen.has(file):
			continue
		seen[file] = true
		refs.append(file)


static func _ensure_regexes() -> void:
	if _token_regex == null:
		_token_regex = RegEx.new()
		_token_regex.compile(TOKEN_PATTERN)
	if _file_regex == null:
		_file_regex = RegEx.new()
		_file_regex.compile(FILE_PATTERN)
	if _space_regex == null:
		_space_regex = RegEx.new()
		_space_regex.compile("\\s+")
