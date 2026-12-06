class_name QuizTheme
extends RefCounted

## A single column of the quiz board: a name plus its questions.

const MIN_QUESTIONS := 1
const MAX_QUESTIONS := 10
const DEFAULT_QUESTIONS := 5
## Deprecated alias kept for backwards compatibility with existing tools.
const REQUIRED_QUESTIONS := DEFAULT_QUESTIONS

var name: String = ""
var questions: Array[QuestionData] = []


func is_valid() -> bool:
	return validation_errors("").is_empty()


## Structural checks only. Used so unfinished drafts can still be saved.
func validate_structure(prefix: String) -> PackedStringArray:
	var errors := PackedStringArray()
	var label := prefix
	if label.is_empty():
		label = "Тема"
	if questions.size() < MIN_QUESTIONS or questions.size() > MAX_QUESTIONS:
		errors.append("%s: должно быть от %d до %d вопросов" % [label, MIN_QUESTIONS, MAX_QUESTIONS])
	for index in questions.size():
		if questions[index] == null:
			errors.append("%s, вопрос %d: отсутствует объект вопроса" % [label, index + 1])
	return errors


func validation_errors(prefix: String) -> PackedStringArray:
	var errors := PackedStringArray()
	var label := prefix
	if label.is_empty():
		label = "Тема"
	if name.strip_edges().is_empty():
		errors.append("%s: не заполнено название темы" % label)
	errors.append_array(validate_structure(label))
	for index in questions.size():
		var question := questions[index]
		if question == null:
			continue
		errors.append_array(question.validation_errors("%s, вопрос %d" % [label, index + 1]))
	return errors


func clone() -> QuizTheme:
	var copy := QuizTheme.new()
	copy.name = name
	copy.questions.clear()
	for question in questions:
		copy.questions.append(question.clone() if question != null else null)
	return copy


func to_dict() -> Dictionary:
	var question_dicts: Array = []
	for question in questions:
		if question == null:
			continue
		question_dicts.append(question.to_dict())
	return {
		"name": name,
		"questions": question_dicts,
	}


## Accepts the current dictionary form and the legacy array form:
## [theme_name, question1, question2, ...]
static func from_variant(raw: Variant) -> QuizTheme:
	var theme := QuizTheme.new()

	if typeof(raw) == TYPE_ARRAY:
		var values: Array = raw
		if not values.is_empty():
			theme.name = _as_string(values[0], "")
			for index in range(1, values.size()):
				theme.questions.append(QuestionData.from_variant(values[index]))
		return theme

	if typeof(raw) == TYPE_DICTIONARY:
		var data: Dictionary = raw
		theme.name = _as_string(data.get("name", ""), "")
		var raw_questions: Variant = data.get("questions", [])
		if typeof(raw_questions) == TYPE_ARRAY:
			var questions_arr: Array = raw_questions
			for item in questions_arr:
				theme.questions.append(QuestionData.from_variant(item))
	return theme


static func _as_string(value: Variant, fallback: String = "") -> String:
	var t := typeof(value)
	if t == TYPE_STRING:
		return value
	if t == TYPE_STRING_NAME:
		return String(value)
	return fallback


static func _as_int(value: Variant, fallback: int = 0) -> int:
	var t := typeof(value)
	if t == TYPE_INT:
		return value
	if t == TYPE_FLOAT:
		var f: float = value
		if is_nan(f) or is_inf(f):
			return fallback
		return int(f)
	return fallback


static func _as_float(value: Variant, fallback: float = 0.0) -> float:
	var t := typeof(value)
	if t == TYPE_FLOAT or t == TYPE_INT:
		var f: float = float(value)
		if is_nan(f) or is_inf(f):
			return fallback
		return f
	return fallback


static func _as_bool(value: Variant, fallback: bool = false) -> bool:
	if typeof(value) == TYPE_BOOL:
		return value
	return fallback
