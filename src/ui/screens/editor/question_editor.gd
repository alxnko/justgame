class_name QuestionEditor
extends PanelContainer

## Edits one QuestionData in place. Every keystroke writes straight into the
## shared model object (the editor never rewrites the whole working quiz),
## and every rich field (question, answer, each option) offers inline image
## editing: a "+ Картинка" toolbar with S/M/L sizes, insertion at the text
## caret via RichText.make_image_token, a thumbnail strip with remove/resize,
## and a live RichContentView preview using the question screen's slot kinds.

signal changed
signal remove_requested(editor: QuestionEditor)
signal attach_image_requested(editor: QuestionEditor, field: int, size_code: String)
signal image_preview_clicked(texture: Texture2D, filename: String)

enum Field {
	QUESTION = 0,
	ANSWER = 1,
	OPTION_1 = 2,
	OPTION_2 = 3,
	OPTION_3 = 4,
	OPTION_4 = 5,
}

const ICON_X: Texture2D = preload("res://assets/icons/x.svg")
const SIZE_MENU_LABELS: Array[String] = [
	"Маленькая (S)",
	"Средняя (M)",
	"Большая (L)",
]
const SIZE_MENU_CODES: Array[String] = [
	RichText.SIZE_SMALL,
	RichText.SIZE_MEDIUM,
	RichText.SIZE_LARGE,
]
const ALL_FIELDS: Array[int] = [
	Field.QUESTION,
	Field.ANSWER,
	Field.OPTION_1,
	Field.OPTION_2,
	Field.OPTION_3,
	Field.OPTION_4,
]
const THUMB_SIZE := Vector2(56, 40)
const CHIP_BUTTON_SIZE := Vector2(38, 34)
const PREVIEW_FONT_QUESTION := 18
const PREVIEW_FONT_ANSWER := 16
const PREVIEW_FONT_OPTION := 14

@onready var _header_label: Label = %HeaderLabel
@onready var _type_select: OptionButton = %TypeSelect
@onready var _remove_button: Button = %RemoveButton
@onready var _question_edit: TextEdit = %QuestionEdit
@onready var _question_image_button: Button = %QuestionImageButton
@onready var _question_strip: HFlowContainer = %QuestionStrip
@onready var _question_preview: RichContentView = %QuestionPreview
@onready var _text_box: VBoxContainer = %TextBox
@onready var _answer_edit: LineEdit = %AnswerEdit
@onready var _answer_image_button: Button = %AnswerImageButton
@onready var _answer_strip: HFlowContainer = %AnswerStrip
@onready var _answer_preview: RichContentView = %AnswerPreview
@onready var _choice_box: VBoxContainer = %ChoiceBox
@onready var _option_1: LineEdit = %Option1
@onready var _option_2: LineEdit = %Option2
@onready var _option_3: LineEdit = %Option3
@onready var _option_4: LineEdit = %Option4
@onready var _option_button_1: Button = %OptionImageButton1
@onready var _option_button_2: Button = %OptionImageButton2
@onready var _option_button_3: Button = %OptionImageButton3
@onready var _option_button_4: Button = %OptionImageButton4
@onready var _option_strip_1: HFlowContainer = %OptionStrip1
@onready var _option_strip_2: HFlowContainer = %OptionStrip2
@onready var _option_strip_3: HFlowContainer = %OptionStrip3
@onready var _option_strip_4: HFlowContainer = %OptionStrip4
@onready var _option_preview_1: RichContentView = %OptionPreview1
@onready var _option_preview_2: RichContentView = %OptionPreview2
@onready var _option_preview_3: RichContentView = %OptionPreview3
@onready var _option_preview_4: RichContentView = %OptionPreview4
@onready var _correct_select: OptionButton = %CorrectSelect

var _question: QuestionData = null
var _question_index: int = 0
var _quiz_id: String = ""
var _syncing: bool = false
var _can_remove: bool = true
var _option_edits: Array[LineEdit] = []
var _option_buttons: Array[Button] = []
var _option_strips: Array[HFlowContainer] = []
var _option_previews: Array[RichContentView] = []
var _strip_signatures: Dictionary = {}
var _size_menu: PopupMenu = null
var _resize_menu: PopupMenu = null
var _size_menu_field: int = Field.QUESTION
var _resize_field: int = Field.QUESTION
var _resize_occurrence: int = 0


func _ready() -> void:
	_option_edits = [_option_1, _option_2, _option_3, _option_4]
	_option_buttons = [_option_button_1, _option_button_2, _option_button_3, _option_button_4]
	_option_strips = [_option_strip_1, _option_strip_2, _option_strip_3, _option_strip_4]
	_option_previews = [_option_preview_1, _option_preview_2, _option_preview_3, _option_preview_4]

	_type_select.clear()
	_type_select.add_item("Текст", QuestionData.Type.TEXT)
	_type_select.add_item("Выбор", QuestionData.Type.CHOICE)

	_correct_select.clear()
	for index in 4:
		_correct_select.add_item("Вариант %d" % (index + 1), index)

	_type_select.item_selected.connect(_on_type_selected)
	_remove_button.pressed.connect(_on_remove_pressed)
	_question_edit.text_changed.connect(_on_question_text_changed)
	_answer_edit.text_changed.connect(_on_answer_text_changed)
	_question_image_button.pressed.connect(_open_size_menu.bind(Field.QUESTION, _question_image_button))
	_answer_image_button.pressed.connect(_open_size_menu.bind(Field.ANSWER, _answer_image_button))
	_question_preview.image_clicked.connect(_on_preview_image_clicked)
	_answer_preview.image_clicked.connect(_on_preview_image_clicked)
	for index in _option_edits.size():
		_option_edits[index].text_changed.connect(_on_option_text_changed.bind(index))
		_option_buttons[index].pressed.connect(
			_open_size_menu.bind(Field.OPTION_1 + index, _option_buttons[index])
		)
		_option_previews[index].image_clicked.connect(_on_preview_image_clicked)
	_correct_select.item_selected.connect(_on_correct_selected)

	_build_size_menu()
	_build_resize_menu()

	_update_header()
	_remove_button.disabled = not _can_remove
	_apply_type_visibility(QuestionData.Type.TEXT)


func setup(index: int) -> void:
	_question_index = index
	if is_node_ready():
		_update_header()


func get_question_index() -> int:
	return _question_index


func set_removable(can_remove: bool) -> void:
	_can_remove = can_remove
	if is_node_ready():
		_remove_button.disabled = not _can_remove


func set_quiz_id(quiz_id: String) -> void:
	if _quiz_id == quiz_id:
		return
	_quiz_id = quiz_id
	_strip_signatures.clear()
	for field in ALL_FIELDS:
		_refresh_field_media(field)


func get_quiz_id() -> String:
	return _quiz_id


func read_into(question: QuestionData) -> void:
	_syncing = true
	_question = question
	if question == null:
		_type_select.select(0)
		_question_edit.text = ""
		_answer_edit.text = ""
		for edit in _option_edits:
			edit.text = ""
		_correct_select.select(0)
		_apply_type_visibility(QuestionData.Type.TEXT)
	else:
		_type_select.select(1 if question.is_choice() else 0)
		_question_edit.text = question.text
		_answer_edit.text = question.answer
		for index in _option_edits.size():
			if index < question.options.size():
				_option_edits[index].text = question.options[index]
			else:
				_option_edits[index].text = ""
		_correct_select.select(clampi(question.correct_index, 0, 3))
		_apply_type_visibility(question.type)
	_syncing = false
	_strip_signatures.clear()
	for field in ALL_FIELDS:
		_refresh_field_media(field)


## Inserts an image token for `filename` at the field's text caret.
## Godot 4.7's programmatic text setters never emit `text_changed`, so the
## LineEdit path syncs the model explicitly (TextEdit's insert does emit).
func attach_image(filename: String, size_code: String, field: int) -> bool:
	var token := RichText.make_image_token(filename, size_code)
	if token.is_empty():
		return false
	if field == Field.QUESTION:
		_question_edit.insert_text_at_caret(token)
		_question_edit.grab_focus()
	else:
		var edit := _line_edit_for(field)
		var column := clampi(edit.caret_column, 0, edit.text.length())
		edit.text = edit.text.substr(0, column) + token + edit.text.substr(column)
		edit.caret_column = column + token.length()
		edit.grab_focus()
		if field == Field.ANSWER:
			_on_answer_text_changed(edit.text)
		else:
			_on_option_text_changed(edit.text, field - Field.OPTION_1)
	return true


# ---------------------------------------------------------------------------
# Direct model mutation (single question, no whole-quiz rewrite)
# ---------------------------------------------------------------------------

func _on_question_text_changed() -> void:
	if _syncing:
		return
	if _question != null:
		_question.text = _question_edit.text
	_refresh_field_media(Field.QUESTION)
	_emit_changed()


func _on_answer_text_changed(_new_text: String) -> void:
	if _syncing:
		return
	if _question != null:
		_question.answer = _answer_edit.text
	_refresh_field_media(Field.ANSWER)
	_emit_changed()


func _on_option_text_changed(_new_text: String, index: int) -> void:
	if _syncing:
		return
	if _question != null:
		while _question.options.size() < 4:
			_question.options.append("")
		_question.options[index] = _option_edits[index].text
	_refresh_field_media(Field.OPTION_1 + index)
	_emit_changed()


func _on_type_selected(index: int) -> void:
	if _syncing:
		return
	var question_type := QuestionData.Type.CHOICE if index == 1 else QuestionData.Type.TEXT
	if _question != null:
		_question.type = question_type
	_apply_type_visibility(question_type)
	_emit_changed()


func _on_correct_selected(index: int) -> void:
	if _syncing:
		return
	if _question != null:
		_question.correct_index = index
	_emit_changed()


# ---------------------------------------------------------------------------
# Attachment strips and live previews
# ---------------------------------------------------------------------------

func _refresh_field_media(field: int) -> void:
	var text := _field_text(field)
	var signature := _image_signature(text)
	if str(_strip_signatures.get(field, "")) != signature:
		_strip_signatures[field] = signature
		_rebuild_strip(field)
	_update_preview(field)


func _image_signature(text: String) -> String:
	if not text.contains("[[img:"):
		return ""
	var parts := PackedStringArray()
	for run in RichText.parse(text):
		if run.is_image():
			parts.append("%s|%s" % [run.file, run.size])
	return ";".join(parts)


func _image_occurrences(text: String) -> Array[Dictionary]:
	var occurrences: Array[Dictionary] = []
	if not text.contains("[[img:"):
		return occurrences
	var counters: Dictionary = {}
	for run in RichText.parse(text):
		if not run.is_image():
			continue
		var token := RichText.make_image_token(run.file, run.size)
		var occurrence := int(counters.get(token, 0))
		counters[token] = occurrence + 1
		occurrences.append({
			"file": run.file,
			"size": run.size,
			"token": token,
			"occurrence": occurrence,
		})
	return occurrences


func _rebuild_strip(field: int) -> void:
	var strip := _strip_for(field)
	for child in strip.get_children():
		strip.remove_child(child)
		child.queue_free()
	var occurrences := _image_occurrences(_field_text(field))
	strip.visible = not occurrences.is_empty()
	for index in occurrences.size():
		strip.add_child(_build_chip(field, index, occurrences[index]))


func _build_chip(field: int, occurrence_index: int, info: Dictionary) -> Control:
	var file := str(info["file"])
	var size := str(info["size"])

	var chip := HBoxContainer.new()
	chip.add_theme_constant_override("separation", 4)

	var thumb := TextureRect.new()
	thumb.name = "Thumb"
	thumb.custom_minimum_size = THUMB_SIZE
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thumb.tooltip_text = file
	if not _quiz_id.is_empty():
		var tex: Texture2D = Saves.load_media_texture(_quiz_id, file)
		thumb.texture = tex
	chip.add_child(thumb)

	var size_button := Button.new()
	size_button.name = "SizeButton"
	size_button.text = size.to_upper()
	size_button.tooltip_text = "Размер картинки (S/M/L)"
	size_button.custom_minimum_size = CHIP_BUTTON_SIZE
	size_button.pressed.connect(
		_open_resize_menu.bind(field, occurrence_index, size_button)
	)
	chip.add_child(size_button)

	var remove_button := Button.new()
	remove_button.name = "RemoveButton"
	remove_button.theme_type_variation = &"IconButton"
	remove_button.icon = ICON_X
	remove_button.tooltip_text = "Убрать картинку"
	remove_button.custom_minimum_size = CHIP_BUTTON_SIZE
	remove_button.pressed.connect(_remove_image.bind(field, occurrence_index))
	chip.add_child(remove_button)
	return chip


func _update_preview(field: int) -> void:
	var preview := _preview_for(field)
	var text := _field_text(field)
	var has_images := RichText.has_images(text)
	preview.visible = has_images
	if has_images:
		preview.set_content(
			_quiz_id,
			text,
			_slot_kind_for(field),
			_preview_font_size(field),
			HORIZONTAL_ALIGNMENT_LEFT,
			true
		)


func _slot_kind_for(field: int) -> RichContentView.SlotKind:
	match field:
		Field.QUESTION:
			return RichContentView.SlotKind.QUESTION
		Field.ANSWER:
			return RichContentView.SlotKind.ANSWER
		_:
			return RichContentView.SlotKind.OPTION


func _preview_font_size(field: int) -> int:
	match field:
		Field.QUESTION:
			return PREVIEW_FONT_QUESTION
		Field.ANSWER:
			return PREVIEW_FONT_ANSWER
		_:
			return PREVIEW_FONT_OPTION


# ---------------------------------------------------------------------------
# Token remove / resize
# ---------------------------------------------------------------------------

func _remove_image(field: int, occurrence_index: int) -> void:
	var text := _field_text(field)
	var occurrences := _image_occurrences(text)
	if occurrence_index >= occurrences.size():
		_refresh_field_media(field)
		return
	var info: Dictionary = occurrences[occurrence_index]
	var token := str(info["token"])
	var occurrence := int(info["occurrence"])
	var position := _find_token_position(text, token, occurrence)
	if position < 0:
		_refresh_field_media(field)
		return
	_set_field_text(field, text.substr(0, position) + text.substr(position + token.length()), position)


func _resize_image(field: int, occurrence_index: int, size_code: String) -> void:
	var text := _field_text(field)
	var occurrences := _image_occurrences(text)
	if occurrence_index >= occurrences.size():
		_refresh_field_media(field)
		return
	var info: Dictionary = occurrences[occurrence_index]
	var token := str(info["token"])
	var occurrence := int(info["occurrence"])
	var position := _find_token_position(text, token, occurrence)
	if position < 0:
		_refresh_field_media(field)
		return
	var replacement := RichText.make_image_token(str(info["file"]), size_code)
	if replacement.is_empty():
		return
	_set_field_text(
		field,
		text.substr(0, position) + replacement + text.substr(position + token.length()),
		position + replacement.length()
	)


func _find_token_position(text: String, token: String, occurrence: int) -> int:
	var position := -1
	var from := 0
	for _i in occurrence + 1:
		position = text.find(token, from)
		if position < 0:
			return -1
		from = position + token.length()
	return position


func _set_field_text(field: int, new_text: String, caret: int) -> void:
	# The programmatic setters are silent in Godot 4.7, so the matching change
	# handler is invoked explicitly to keep the model, strip and preview live.
	match field:
		Field.QUESTION:
			_question_edit.text = new_text
			_question_edit.set_caret_line(0)
			_question_edit.set_caret_column(clampi(caret, 0, new_text.length()))
			_on_question_text_changed()
		Field.ANSWER:
			_answer_edit.text = new_text
			_answer_edit.caret_column = clampi(caret, 0, new_text.length())
			_on_answer_text_changed(new_text)
		_:
			var edit := _line_edit_for(field)
			edit.text = new_text
			edit.caret_column = clampi(caret, 0, new_text.length())
			_on_option_text_changed(new_text, field - Field.OPTION_1)


# ---------------------------------------------------------------------------
# Field accessors
# ---------------------------------------------------------------------------

func _field_text(field: int) -> String:
	match field:
		Field.QUESTION:
			return _question_edit.text
		Field.ANSWER:
			return _answer_edit.text
		_:
			return _line_edit_for(field).text


func _line_edit_for(field: int) -> LineEdit:
	if field == Field.ANSWER:
		return _answer_edit
	var index := field - Field.OPTION_1
	return _option_edits[index]


func _strip_for(field: int) -> HFlowContainer:
	match field:
		Field.QUESTION:
			return _question_strip
		Field.ANSWER:
			return _answer_strip
		_:
			return _option_strips[field - Field.OPTION_1]


func _preview_for(field: int) -> RichContentView:
	match field:
		Field.QUESTION:
			return _question_preview
		Field.ANSWER:
			return _answer_preview
		_:
			return _option_previews[field - Field.OPTION_1]


# ---------------------------------------------------------------------------
# S/M/L menus
# ---------------------------------------------------------------------------

func _build_size_menu() -> void:
	_size_menu = PopupMenu.new()
	_size_menu.name = "SizeMenu"
	for index in SIZE_MENU_LABELS.size():
		_size_menu.add_item(SIZE_MENU_LABELS[index], index)
	_size_menu.id_pressed.connect(_on_size_menu_id)
	add_child(_size_menu)


func _build_resize_menu() -> void:
	_resize_menu = PopupMenu.new()
	_resize_menu.name = "ResizeMenu"
	for index in SIZE_MENU_LABELS.size():
		_resize_menu.add_item(SIZE_MENU_LABELS[index], index)
	_resize_menu.id_pressed.connect(_on_resize_menu_id)
	add_child(_resize_menu)


func _open_size_menu(field: int, anchor: Control) -> void:
	_size_menu_field = field
	_popup_menu_at(_size_menu, anchor)


func _open_resize_menu(field: int, occurrence_index: int, anchor: Control) -> void:
	_resize_field = field
	_resize_occurrence = occurrence_index
	_popup_menu_at(_resize_menu, anchor)


func _popup_menu_at(menu: PopupMenu, anchor: Control) -> void:
	menu.reset_size()
	menu.position = anchor.get_global_rect().position
	menu.popup()


func _on_size_menu_id(id: int) -> void:
	if id < 0 or id >= SIZE_MENU_CODES.size():
		return
	attach_image_requested.emit(self, _size_menu_field, SIZE_MENU_CODES[id])


func _on_resize_menu_id(id: int) -> void:
	if id < 0 or id >= SIZE_MENU_CODES.size():
		return
	_resize_image(_resize_field, _resize_occurrence, SIZE_MENU_CODES[id])


func _on_preview_image_clicked(texture: Texture2D, filename: String) -> void:
	image_preview_clicked.emit(texture, filename)


# ---------------------------------------------------------------------------
# Misc
# ---------------------------------------------------------------------------

func _update_header() -> void:
	var value := (_question_index + 1) * GameSession.POINTS_PER_QUESTION_STEP
	_header_label.text = "Вопрос %d · %d" % [_question_index + 1, value]


func _apply_type_visibility(question_type: QuestionData.Type) -> void:
	var is_choice := question_type == QuestionData.Type.CHOICE
	_text_box.visible = not is_choice
	_choice_box.visible = is_choice


func _on_remove_pressed() -> void:
	remove_requested.emit(self)


func _emit_changed() -> void:
	if _syncing:
		return
	changed.emit()
