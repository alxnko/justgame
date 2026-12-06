extends Control

## Team naming screen before starting a game session.

const TEAM_NAME_ROW_SCENE: PackedScene = preload("res://src/ui/components/team_name_row.tscn")

@onready var _content: VBoxContainer = %Content
@onready var _back_button: Button = %BackButton
@onready var _settings_button: Button = %SettingsButton
@onready var _subtitle: Label = %Subtitle
@onready var _quiz_title: Label = %QuizTitle
@onready var _rows_container: VBoxContainer = %TeamRows
@onready var _start_button: Button = %StartButton
@onready var _validation_label: Label = %ValidationLabel

var _rows: Array[TeamNameRow] = []
var _number_labels: Array[Label] = []


func _ready() -> void:
	_back_button.pressed.connect(_on_back_pressed)
	_settings_button.pressed.connect(App.open_settings)
	_start_button.pressed.connect(_on_start_pressed)

	if not GameState.has_pending_game():
		App.goto_menu.call_deferred()
		return

	_subtitle.text = GameState.pending_quiz.title
	_quiz_title.text = GameState.pending_quiz.title
	_build_team_rows()
	if not _rows.is_empty():
		_rows[0].focus_edit()
	_animate_in()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_back_pressed()
		get_viewport().set_input_as_handled()


func _build_team_rows() -> void:
	for child in _rows_container.get_children():
		child.queue_free()
	_rows.clear()
	_number_labels.clear()

	var count := clampi(GameState.pending_team_count, GameSession.MIN_TEAMS, GameSession.MAX_TEAMS)
	for index in count:
		var row_container := HBoxContainer.new()
		row_container.add_theme_constant_override("separation", 10)
		_rows_container.add_child(row_container)

		var number_label := Label.new()
		number_label.custom_minimum_size = Vector2(24, 0)
		number_label.theme_type_variation = &"MutedLabel"
		number_label.text = "%d." % (index + 1)
		number_label.vertical_alignment = 1
		row_container.add_child(number_label)
		_number_labels.append(number_label)

		var row: TeamNameRow = TEAM_NAME_ROW_SCENE.instantiate() as TeamNameRow
		row_container.add_child(row)
		var color: Color = GameSession.TEAM_COLORS[index % GameSession.TEAM_COLORS.size()]
		row.setup(index, color, "Команда %d" % (index + 1))
		row.submitted.connect(_on_row_submitted.bind(index))
		_rows.append(row)


func _on_row_submitted(index: int) -> void:
	if index + 1 < _rows.size():
		_rows[index + 1].focus_edit()
	else:
		_on_start_pressed()


func _on_start_pressed() -> void:
	if not GameState.has_pending_game():
		App.goto_menu()
		return

	var names: Array[String] = []
	for row in _rows:
		names.append(row.get_team_name())

	var duplicate := _has_duplicate_names(names)
	if duplicate:
		_validation_label.text = "Названия команд должны быть уникальными. Проверьте повторы."
		App.toast("Названия команд должны быть уникальными", AppToast.Kind.ERROR)
		return

	_validation_label.text = "Пустые поля получат названия по умолчанию. Enter — переход к следующей команде."

	if not GameState.begin_game(names):
		App.toast("Не удалось начать игру", AppToast.Kind.ERROR)
		App.goto_menu()
		return
	App.goto_board()


func _has_duplicate_names(names: Array[String]) -> bool:
	var seen: Dictionary = {}
	for name in names:
		var key := name.strip_edges().to_lower()
		if key.is_empty():
			continue
		if seen.has(key):
			return true
		seen[key] = true
	return false


func _on_back_pressed() -> void:
	App.goto_menu()


func _animate_in() -> void:
	_content.modulate.a = 0.0
	_content.position.y += 8.0
	var tween := create_tween()
	tween.set_parallel(true)
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(_content, "modulate:a", 1.0, 0.2)
	tween.tween_property(_content, "position:y", _content.position.y - 8.0, 0.25)