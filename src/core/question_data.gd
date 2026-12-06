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
	if text.strip_edges().is_empty():
		errors.append("%s: не заполнен текст" % label)
	if type == Type.TEXT:
		if answer.strip_edges().is_empty():
			errors.append("%s: не заполнен ответ" % label)
	else:
		if options.size() != 4:
			errors.append("%s: должно быть ровно 4 варианта ответа" % label)
		for index in options.size():
			if options[index].strip_edges().is_empty():
				errors.append("%s: не заполнен вариант %d" % [label, index + 1])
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
		return question

	var data: Dictionary = raw
	question.text = str(data.get("text", ""))

	var raw_type: Variant = data.get("type", 0)
	if typeof(raw_type) == TYPE_STRING:
		question.type = Type.CHOICE if str(raw_type).to_lower() == "choice" else Type.TEXT
	else:
		question.type = Type.CHOICE if int(raw_type) == 1 else Type.TEXT

	var raw_answer: Variant = data.get("answer", "")
	if typeof(raw_answer) == TYPE_ARRAY:
		# Legacy multiple-choice questions stored their options in "answer".
		question.type = Type.CHOICE
		question.options.clear()
		for item in raw_answer:
			question.options.append(str(item))
		question.correct_index = int(data.get("correct", 0))
	elif question.type == Type.TEXT:
		question.answer = str(raw_answer)
	else:
		var raw_options: Variant = data.get("options", [])
		if typeof(raw_options) == TYPE_ARRAY:
			for item in raw_options:
				question.options.append(str(item))
		question.correct_index = int(data.get("correct", 0))

	return question
