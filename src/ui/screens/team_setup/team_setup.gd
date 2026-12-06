extends Control

## Team naming screen before starting a game session.

const TEAM_NAME_ROW_SCENE: PackedScene = preload("res://src/ui/components/team_name_row.tscn")

@onready var _content: VBoxContainer = %Content
@onready var _back_button: Button = %BackButton
@onready var _settings_button: Button = %SettingsButton
@onready var _subtitle: Label = %Subtitle
@onready var _rows_container: VBoxContainer = %TeamRows
@onready var _start_button: Button = %StartButton

var _rows: Array[TeamNameRow] = []


func _ready() -> void:
	_back_button.pressed.connect(_on_back_pressed)
	_settings_button.pressed.connect(App.open_settings)
	_start_button.pressed.connect(_on_start_pressed)

	if not GameState.has_pending_game():
		App.goto_menu.call_deferred()
		return

	_subtitle.text = GameState.pending_quiz.title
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

	var count := clampi(GameState.pending_team_count, GameSession.MIN_TEAMS, GameSession.MAX_TEAMS)
	for index in count:
		var row: TeamNameRow = TEAM_NAME_ROW_SCENE.instantiate() as TeamNameRow
		_rows_container.add_child(row)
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

	if not GameState.begin_game(names):
		App.toast("Не удалось начать игру", AppToast.Kind.ERROR)
		App.goto_menu()
		return
	App.goto_board()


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
