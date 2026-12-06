extends SceneTree

## Pure verification for the inline rich-text grammar used by question, answer,
## and answer-option fields. No autoload dependencies.
## Run with:
##   godot --headless --path . --script res://tools/verify_rich_text.gd

var _passed: int = 0
var _failed: int = 0

const IMG_A := "0123456789abcdef01234567.webp"
const IMG_B := "fedcba9876543210fedcba98.webp"


func _initialize() -> void:
	print("=== Rich Text Verification Suite ===")
	_test_empty_and_plain()
	_test_positions()
	_test_image_only()
	_test_multiple_images()
	_test_sizes()
	_test_malformed_and_unsafe_tokens()
	_test_plain_text()
	_test_refs_unique_and_ordered()
	_test_predicates()
	_test_make_token()
	_test_refs_from_quiz()
	_test_legacy_plain_russian()
	_test_adjacent_text_merging()
	_test_uppercase_extension()

	print("=== Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(condition: bool, label: String, details: String = "") -> void:
	if condition:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		var suffix := "" if details.is_empty() else " -- %s" % details
		push_error("[FAIL] %s%s" % [label, suffix])
		print("[FAIL] %s%s" % [label, suffix])


func _test_empty_and_plain() -> void:
	_check(RichText.parse("").is_empty(), "empty text yields no runs")
	_check(not RichText.has_images(""), "empty text has no images")

	var runs := RichText.parse("Простой текст без картинок")
	_check(runs.size() == 1, "plain text yields one run", str(runs.size()))
	_check(runs[0].is_text(), "plain run is text")
	_check(runs[0].text == "Простой текст без картинок", "plain text preserved")
	_check(RichText.image_refs("Простой текст").is_empty(), "plain text has no refs")


func _test_positions() -> void:
	var at_start := RichText.parse("[[img:%s]] после" % IMG_A)
	_check(at_start.size() == 2, "image at start + text = 2 runs")
	_check(at_start[0].is_image(), "first run is image")
	_check(at_start[0].file == IMG_A, "start image file parsed")
	_check(at_start[1].is_text() and at_start[1].text == " после", "start trailing text preserved")

	var at_end := RichText.parse("до [[img:%s]]" % IMG_A)
	_check(at_end.size() == 2, "text + image at end = 2 runs")
	_check(at_end[1].is_image(), "last run is image")

	var in_middle := RichText.parse("до [[img:%s]] после" % IMG_A)
	_check(in_middle.size() == 3, "text + image + text = 3 runs")
	_check(in_middle[0].text == "до ", "middle leading text")
	_check(in_middle[1].is_image(), "middle run is image")
	_check(in_middle[2].text == " после", "middle trailing text")


func _test_image_only() -> void:
	var runs := RichText.parse("[[img:%s]]" % IMG_A)
	_check(runs.size() == 1 and runs[0].is_image(), "image-only yields one image run")
	_check(RichText.is_image_only("[[img:%s]]" % IMG_A), "image-only detected")
	_check(not RichText.is_image_only("[[img:%s]] текст" % IMG_A), "image + text is not image-only")
	_check(not RichText.is_image_only("только текст"), "plain text is not image-only")


func _test_multiple_images() -> void:
	var text := "A [[img:%s]] B [[img:%s|s]] C" % [IMG_A, IMG_B]
	var runs := RichText.parse(text)
	_check(runs.size() == 5, "two images with text = 5 runs", str(runs.size()))
	_check(runs[1].is_image() and runs[1].file == IMG_A, "first image file")
	_check(runs[3].is_image() and runs[3].file == IMG_B, "second image file")
	_check(runs[3].size == RichText.SIZE_SMALL, "second image size parsed")


func _test_sizes() -> void:
	_check(RichText.parse("[[img:%s|s]]" % IMG_A)[0].size == RichText.SIZE_SMALL, "small size")
	_check(RichText.parse("[[img:%s|m]]" % IMG_A)[0].size == RichText.SIZE_MEDIUM, "medium size")
	_check(RichText.parse("[[img:%s|l]]" % IMG_A)[0].size == RichText.SIZE_LARGE, "large size")
	_check(RichText.parse("[[img:%s]]" % IMG_A)[0].size == RichText.SIZE_MEDIUM, "default size is medium")


func _test_malformed_and_unsafe_tokens() -> void:
	var cases := {
		"bad slash": "[[img:bad/thing.webp]]",
		"traversal": "[[img:../evil.webp]]",
		"double dot": "[[img:bad..name.webp]]",
		"leading dot": "[[img:.hidden.webp]]",
		"wrong extension": "[[img:thing.exe]]",
		"missing close": "[[img:%s]" % IMG_A,
		"bad size": "[[img:%s|x]]" % IMG_A,
		"empty file": "[[img:]]",
	}
	for label in cases:
		var text: String = cases[label]
		var refs := RichText.image_refs(text)
		_check(refs.is_empty(), "unsafe token stays literal: %s" % label, str(refs))
		var runs := RichText.parse(text)
		_check(not RichText.has_images(text), "unsafe token not an image: %s" % label)
		_check(runs.size() == 1 and runs[0].is_text(), "unsafe token remains text: %s" % label)


func _test_plain_text() -> void:
	_check(RichText.plain_text("до [[img:%s]] после" % IMG_A) == "до после", "plain_text strips image")
	_check(RichText.plain_text("  много   пробелов  ") == "много пробелов", "plain_text collapses whitespace")
	_check(RichText.plain_text("[[img:%s]]" % IMG_A) == "", "plain_text of image-only is empty")
	_check(RichText.plain_text("[[img:%s]]\nвторая строка" % IMG_A) == "вторая строка", "plain_text newline handling")


func _test_refs_unique_and_ordered() -> void:
	var text := "[[img:%s]] [[img:%s]] [[img:%s]]" % [IMG_A, IMG_B, IMG_A]
	var refs := RichText.image_refs(text)
	_check(refs.size() == 2, "refs deduplicated", str(refs.size()))
	_check(refs[0] == IMG_A and refs[1] == IMG_B, "refs keep first-use order")


func _test_predicates() -> void:
	_check(RichText.has_images("x [[img:%s]]" % IMG_A), "has_images true")
	_check(not RichText.has_images("x"), "has_images false")
	_check(RichText.first_image("x [[img:%s]] y [[img:%s]]" % [IMG_A, IMG_B]) == IMG_A, "first_image")
	_check(RichText.first_image("no image") == "", "first_image empty")


func _test_make_token() -> void:
	_check(RichText.make_image_token(IMG_A) == "[[img:%s]]" % IMG_A, "make medium token")
	_check(RichText.make_image_token(IMG_A, "l") == "[[img:%s|l]]" % IMG_A, "make large token")
	_check(RichText.make_image_token(IMG_A, "x") == "[[img:%s]]" % IMG_A, "invalid size falls back to medium")
	_check(RichText.make_image_token("../evil.webp") == "", "make token rejects unsafe file")


func _test_refs_from_quiz() -> void:
	var quiz := QuizSet.new_blank("Медиа")
	quiz.themes[0].name = "Тема"
	quiz.themes[1].name = "Вторая"
	var q0 := quiz.themes[0].questions[0]
	q0.text = "Вопрос [[img:%s]]" % IMG_A
	q0.answer = "Ответ [[img:%s]]" % IMG_B
	var q1 := quiz.themes[0].questions[1]
	q1.type = QuestionData.Type.CHOICE
	q1.text = "Выбор"
	q1.options = ["[[img:%s]]" % IMG_A, "B", "C", "D"]
	q1.correct_index = 0
	var refs := RichText.refs_from_quiz(quiz)
	_check(refs.size() == 2, "quiz refs deduplicated across fields", str(refs.size()))
	_check(refs[0] == IMG_A and refs[1] == IMG_B, "quiz refs ordered by first use")


func _test_legacy_plain_russian() -> void:
	var text := "Съешь же ещё этих мягких французских булок, да выпей чаю"
	var runs := RichText.parse(text)
	_check(runs.size() == 1 and runs[0].text == text, "legacy Russian plain text unchanged")
	_check(not RichText.has_images(text), "legacy Russian text has no images")


func _test_adjacent_text_merging() -> void:
	var runs := RichText.parse("a[[img:%s]]b" % IMG_A)
	_check(runs.size() == 3, "tight text/image/text = 3 runs")
	_check(runs[0].text == "a" and runs[2].text == "b", "tight text preserved")


func _test_uppercase_extension() -> void:
	var text := "[[img:Photo.WEBP]]"
	var runs := RichText.parse(text)
	_check(runs.size() == 1 and runs[0].is_image(), "uppercase extension accepted")
	_check(runs[0].file == "Photo.WEBP", "filename case preserved")
