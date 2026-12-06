class_name QuizSet
extends RefCounted

## A complete quiz. Pure data with deep clone/validation/serialization.
## Supports 1-10 themes with 1-10 questions per theme (ragged allowed).

const SCHEMA_VERSION := 2
const CURRENT_CONTENT_VERSION := "1.0.0"
const MIN_THEMES := 1
const MAX_THEMES := 10
const DEFAULT_THEMES := 5
const DEFAULT_QUESTIONS_PER_THEME := QuizTheme.DEFAULT_QUESTIONS
## Deprecated aliases kept for backwards compatibility with existing tools.
const REQUIRED_THEMES := DEFAULT_THEMES
const REQUIRED_QUESTIONS_PER_THEME := DEFAULT_QUESTIONS_PER_THEME

var id: String = ""
var title: String = ""
var version: String = CURRENT_CONTENT_VERSION
var themes: Array[QuizTheme] = []


func total_questions() -> int:
	var total := 0
	for theme in themes:
		if theme == null:
			continue
		total += theme.questions.size()
	return total


func max_questions_per_theme() -> int:
	var maximum := 0
	for theme in themes:
		if theme == null:
			continue
		if theme.questions.size() > maximum:
			maximum = theme.questions.size()
	return maximum


func summary_text() -> String:
	return format_summary(themes.size(), total_questions())


static func format_summary(theme_count: int, question_count: int) -> String:
	return "%d %s · %d %s" % [
		theme_count,
		_plural_ru(theme_count, "тема", "темы", "тем"),
		question_count,
		_plural_ru(question_count, "вопрос", "вопроса", "вопросов"),
	]


static func _plural_ru(count: int, one: String, few: String, many: String) -> String:
	var mod100 := absi(count) % 100
	var mod10 := absi(count) % 10
	if mod100 >= 11 and mod100 <= 14:
		return many
	if mod10 == 1:
		return one
	if mod10 >= 2 and mod10 <= 4:
		return few
	return many


func question_at(theme_index: int, question_index: int) -> QuestionData:
	if theme_index < 0 or theme_index >= themes.size():
		return null
	var theme := themes[theme_index]
	if theme == null:
		return null
	if question_index < 0 or question_index >= theme.questions.size():
		return null
	return theme.questions[question_index]


func is_valid() -> bool:
	return validate().is_empty()


## A playable quiz has every theme and every question filled in.
func is_playable() -> bool:
	return validate().is_empty()


## Structural checks only. This is enough to persist an unfinished draft.
func validate_structure() -> PackedStringArray:
	var errors := PackedStringArray()
	if title.strip_edges().is_empty():
		errors.append("Не заполнено название набора")
	if themes.size() < MIN_THEMES or themes.size() > MAX_THEMES:
		errors.append("В наборе должно быть от %d до %d тем" % [MIN_THEMES, MAX_THEMES])
	for index in themes.size():
		var theme := themes[index]
		if theme == null:
			errors.append("Тема %d: отсутствует объект темы" % (index + 1))
		else:
			errors.append_array(theme.validate_structure("Тема %d" % (index + 1)))
	return errors


func validate() -> PackedStringArray:
	var errors := validate_structure()
	var seen_names: Dictionary = {}
	for index in themes.size():
		var theme := themes[index]
		if theme == null:
			continue
		var trimmed_name := theme.name.strip_edges()
		if trimmed_name.is_empty():
			errors.append("Тема %d: не заполнено название темы" % (index + 1))
		else:
			var normalized := trimmed_name.to_lower()
			if seen_names.has(normalized):
				var first_index: int = int(seen_names[normalized])
				errors.append("Тема %d: дублируется название «%s» (как у темы %d)" % [
					index + 1,
					trimmed_name,
					first_index + 1,
				])
			else:
				seen_names[normalized] = index
	for index in themes.size():
		var theme := themes[index]
		if theme == null:
			continue
		for question_index in theme.questions.size():
			var question := theme.questions[question_index]
			if question == null:
				continue
			errors.append_array(question.validation_errors(
				"Тема %d, вопрос %d" % [index + 1, question_index + 1]
			))
	return errors


func clone() -> QuizSet:
	var copy := QuizSet.new()
	copy.id = id
	copy.title = title
	copy.version = version
	copy.themes.clear()
	for theme in themes:
		copy.themes.append(theme.clone() if theme != null else null)
	return copy


func to_dict() -> Dictionary:
	var theme_dicts: Array = []
	for theme in themes:
		if theme == null:
			continue
		theme_dicts.append(theme.to_dict())
	return {
		"schema": SCHEMA_VERSION,
		"title": title,
		"version": version,
		"themes": theme_dicts,
	}


## Loads both the current schema and the legacy editor save format.
## Legacy format: [version, [theme_name, q1..q5], ... x5]
static func from_variant(raw: Variant, id_hint: String = "") -> QuizSet:
	var quiz := QuizSet.new()
	quiz.id = id_hint
	quiz.title = id_hint

	if typeof(raw) == TYPE_DICTIONARY:
		var data: Dictionary = raw
		quiz.id = _as_string(data.get("id", id_hint), id_hint)
		quiz.title = _as_string(data.get("title", ""), "")
		quiz.version = _as_string(data.get("version", CURRENT_CONTENT_VERSION), CURRENT_CONTENT_VERSION)
		if quiz.version.strip_edges().is_empty():
			quiz.version = CURRENT_CONTENT_VERSION
		var raw_themes: Variant = data.get("themes", [])
		if typeof(raw_themes) == TYPE_ARRAY:
			var themes_arr: Array = raw_themes
			for item in themes_arr:
				quiz.themes.append(QuizTheme.from_variant(item))
	elif typeof(raw) == TYPE_ARRAY:
		var values: Array = raw
		var start := 0
		if not values.is_empty() and typeof(values[0]) == TYPE_STRING:
			quiz.version = _as_string(values[0], CURRENT_CONTENT_VERSION)
			start = 1
		for index in range(start, values.size()):
			quiz.themes.append(QuizTheme.from_variant(values[index]))

	if quiz.title.strip_edges().is_empty():
		quiz.title = id_hint
	return quiz


static func new_blank(p_title: String = "Новый набор") -> QuizSet:
	var quiz := QuizSet.new()
	quiz.title = p_title
	for theme_index in DEFAULT_THEMES:
		var theme := QuizTheme.new()
		theme.name = "Тема %d" % (theme_index + 1)
		for question_index in DEFAULT_QUESTIONS_PER_THEME:
			theme.questions.append(QuestionData.new())
		quiz.themes.append(theme)
	return quiz


## Built-in fallback quiz. Kept intentionally close to the original demo set.
static func create_default() -> QuizSet:
	var quiz := QuizSet.new()
	quiz.title = "Демо-набор"
	quiz.version = CURRENT_CONTENT_VERSION

	quiz.themes.append(_theme("мяу2", [
		QuestionData.make_choice("какая это тема?", ["1", "2", "3", "4"], 0),
		QuestionData.make_text("играешь?", "да"),
		QuestionData.make_text("как создать свои вопросы?", "зайти в редактор"),
		QuestionData.make_choice("сколько всего вопросов в теме?", ["1", "3", "4", "7"], 0),
		QuestionData.make_text("сколько всего вопросов", "25"),
	]))
	quiz.themes.append(_theme("мяу1", [
		QuestionData.make_text("почему мяу1 второй?", "потому что"),
		QuestionData.make_text("какой цвет фона всегда?", "не знаю"),
		QuestionData.make_choice("почему?", ["потому что", "да", "нет", "не знаю"], 0),
		QuestionData.make_text("как?", "так"),
		QuestionData.make_text("5?", "4"),
	]))
	quiz.themes.append(_theme("мяу3", [
		QuestionData.make_text("почему мяу3 третий", "по порядку"),
		QuestionData.make_choice("сколько всего мяу3?", ["1", "2", "3", "4"], 0),
		QuestionData.make_text("мяу3 или мяу4", "мяу3"),
		QuestionData.make_choice("какая тем перед мяу3?", ["мяу2", "мяу1", "мяу4", "мяу5"], 1),
		QuestionData.make_text("мяу?", "мяу"),
	]))
	quiz.themes.append(_theme("мяу4", [
		QuestionData.make_choice("сколько всего тем?", ["1", "2", "3", "5"], 3),
		QuestionData.make_text("хм?", "хм"),
		QuestionData.make_text("2+2=?", "4"),
		QuestionData.make_choice("4+4=?", ["4", "8", "16", "32"], 1),
		QuestionData.make_text("аврпа?", "апрапрпао"),
	]))
	quiz.themes.append(_theme("мяу5", [
		QuestionData.make_choice("мяу?", ["мя", "мяк", "мур", "мяф"], 2),
		QuestionData.make_text("лол?", "не знаю"),
		QuestionData.make_choice("мяу5?", ["да", "нет", "иногда", "не знаю"], 0),
		QuestionData.make_text("вопрос 4?", "да"),
		QuestionData.make_text("вопрос 2", "нет?"),
	]))

	return quiz


static func _theme(p_name: String, questions: Array) -> QuizTheme:
	var theme := QuizTheme.new()
	theme.name = p_name
	for question in questions:
		theme.questions.append(question)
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
