class_name QuestionData
extends RefCounted

## One quiz question. Pure data: no scene tree, no file access.

enum Type {
	TEXT,
	CHOICE,
}

var text: String = ""
var type: Type = Type.TEXT
var answer: String = ""
var options: Array[String] = []
var correct_index: int = 0
var has_invalid_type: bool = false


static func make_text(p_text: String, p_answer: String) -> QuestionData:
	var question := QuestionData.new()
	question.text = p_text
	question.type = Type.TEXT
	question.answer = p_answer
	return question


static func make_choice(p_text: String, p_options: Array[String], p_correct: int) -> QuestionData:
	var question := QuestionData.new()
	question.text = p_text
	question.type = Type.CHOICE
	question.options = p_options.duplicate()
	question.correct_index = p_correct
	return question


func is_choice() -> bool:
	return type == Type.CHOICE


func is_valid() -> bool:
	return validation_errors("").is_empty()


func validation_errors(prefix: String) -> PackedStringArray:
	var errors := PackedStringArray()
	var label := prefix
	if label.is_empty():
		label = "Вопрос"
	if has_invalid_type:
		errors.append("%s: неизвестный тип вопроса" % label)
		return errors
	if not RichText.has_meaningful_content(text):
		errors.append("%s: не заполнен текст" % label)
	if type == Type.TEXT:
		if not RichText.has_meaningful_content(answer):
			errors.append("%s: не заполнен ответ" % label)
	else:
		if options.size() != 4:
			errors.append("%s: должно быть ровно 4 варианта ответа" % label)
		var seen_options: Dictionary = {}
		for index in options.size():
			var trimmed := options[index].strip_edges()
			if not RichText.has_meaningful_content(options[index]):
				errors.append("%s: не заполнен вариант %d" % [label, index + 1])
			else:
				var normalized := trimmed.to_lower()
				if seen_options.has(normalized):
					errors.append("%s: повторяется вариант ответа «%s»" % [label, trimmed])
				else:
					seen_options[normalized] = index
		if correct_index < 0 or correct_index >= options.size():
			errors.append("%s: не выбран правильный вариант" % label)
	return errors


func clone() -> QuestionData:
	var copy := QuestionData.new()
	copy.text = text
	copy.type = type
	copy.answer = answer
	copy.options = options.duplicate()
	copy.correct_index = correct_index
	copy.has_invalid_type = has_invalid_type
	return copy


func to_dict() -> Dictionary:
	if type == Type.TEXT:
		return {
			"type": "text",
			"text": text,
			"answer": answer,
		}
	return {
		"type": "choice",
		"text": text,
		"options": Array(options),
		"correct": correct_index,
	}


## Accepts both the current schema and the legacy save format:
## legacy TEXT   -> { "type": 0, "text": ..., "answer": "..." }
## legacy CHOICE -> { "type": 1, "text": ..., "answer": [...], "correct": 0 }
static func from_variant(raw: Variant) -> QuestionData:
	var question := QuestionData.new()
	if typeof(raw) != TYPE_DICTIONARY:
		question.has_invalid_type = true
		return question

	var data: Dictionary = raw
	question.text = _as_string(data.get("text", ""), "")

	var raw_answer: Variant = data.get("answer", null)
	var is_legacy_array_choice := typeof(raw_answer) == TYPE_ARRAY
	if data.has("type"):
		var raw_type: Variant = data["type"]
		var type_kind := typeof(raw_type)
		if type_kind == TYPE_STRING or type_kind == TYPE_STRING_NAME:
			var lower := String(raw_type).strip_edges().to_lower()
			if lower == "text":
				question.type = Type.TEXT
			elif lower == "choice":
				question.type = Type.CHOICE
			else:
				question.has_invalid_type = true
		elif type_kind == TYPE_INT or type_kind == TYPE_FLOAT:
			var exact_type := _as_exact_int(raw_type, -1)
			if exact_type == 0:
				question.type = Type.TEXT
			elif exact_type == 1:
				question.type = Type.CHOICE
			else:
				question.has_invalid_type = true
		else:
			question.has_invalid_type = true
	elif is_legacy_array_choice:
		question.type = Type.CHOICE
	else:
		question.has_invalid_type = true

	if question.has_invalid_type:
		question.correct_index = -1
		return question

	if is_legacy_array_choice:
		# Legacy multiple-choice questions stored their options in "answer".
		question.type = Type.CHOICE
		question.options.clear()
		var legacy_opts: Array = raw_answer
		for item in legacy_opts:
			question.options.append(_as_string(item, ""))
		question.correct_index = _as_exact_int(data.get("correct", null), -1)
	elif question.type == Type.TEXT:
		question.answer = _as_string(raw_answer, "")
	else:
		var raw_options: Variant = data.get("options", null)
		if typeof(raw_options) == TYPE_ARRAY:
			var opts_arr: Array = raw_options
			for item in opts_arr:
				question.options.append(_as_string(item, ""))
		question.correct_index = _as_exact_int(data.get("correct", null), -1)

	return question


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


static func _as_exact_int(value: Variant, fallback: int = -1) -> int:
	var t := typeof(value)
	if t == TYPE_INT:
		return value
	if t == TYPE_FLOAT:
		var f: float = value
		if is_nan(f) or is_inf(f):
			return fallback
		if f == floor(f) and f >= -2147483648.0 and f <= 2147483647.0:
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
