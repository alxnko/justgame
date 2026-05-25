extends Control

@export var teamans: Node # This is now the GlobalHeader
@export var game_board: GridContainer
@export var result: VBoxContainer

const THEME_COLUMN_SCENE = preload("res://Game/ThemeColumn.tscn")
const QU_BUTTON_SCENE = preload("res://Game/QuButton.tscn")

func _ready() -> void:
	# Robust node referencing for Game
	if not teamans: teamans = find_child("Header", true, false)
	if not game_board: game_board = find_child("GameBoard", true, false)
	if not result: result = find_child("Results", true, false)
	
	_connect_btn("End", _on_EndButton_down)
		
	load_data()
	
	GlobalSettings.settings_updated.connect(_on_settings_updated)
	_on_settings_updated()

func _connect_btn(node_name: String, method: Callable) -> void:
	var btn = find_child(node_name, true, false)
	if btn and btn is Button:
		if btn.pressed.is_connected(method): btn.pressed.disconnect(method)
		btn.pressed.connect(method)

func _on_settings_updated() -> void:
	var bg = get_node_or_null("Background")
	if bg: bg.color = GlobalSettings.bg_color

func load_data() -> void:
	if teamans and teamans.has_method("set_status") and not Game.teams.is_empty() and Game.teamans < Game.teams.size():
		teamans.set_status("ОТВЕЧАЕТ: " + Game.teams[Game.teamans].name)
	
	_populate_game_board()
	_populate_results()

func _populate_game_board() -> void:
	if not game_board: return
	for child in game_board.get_children(): child.queue_free()
	
	game_board.columns = Game.data.size()
	
	for theme_idx in range(Game.data.size()):
		var theme_data = Game.data[theme_idx]
		var theme_column = THEME_COLUMN_SCENE.instantiate()
		
		var label = theme_column.find_child("ThemeName", true, false)
		if label: label.text = theme_data.name
		elif theme_column.has_method("set_theme_name"): theme_column.set_theme_name(theme_data.name)
		
		for qu_idx in range(theme_data.questions.size()):
			var qu_button = QU_BUTTON_SCENE.instantiate()
			qu_button.qtheme = theme_idx
			qu_button.qu = qu_idx
			theme_column.add_child(qu_button)
		
		game_board.add_child(theme_column)

func _populate_results() -> void:
	if not result: return
	for n in result.get_children(): n.queue_free()
	
	var score: Array = [] + Game.teams
	score.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	
	for team_info in score:
		var panel = PanelContainer.new()
		var margin = MarginContainer.new()
		margin.add_theme_constant_override("margin_left", 10)
		margin.add_theme_constant_override("margin_right", 10)
		margin.add_theme_constant_override("margin_top", 5)
		margin.add_theme_constant_override("margin_bottom", 5)
		
		var hbox = HBoxContainer.new()
		var name_l = Label.new()
		name_l.text = team_info.name
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		
		var score_l = Label.new()
		score_l.text = str(team_info.score)
		score_l.add_theme_color_override("font_color", Color(0.9, 0.8, 0.2))
		
		hbox.add_child(name_l)
		hbox.add_child(score_l)
		margin.add_child(hbox)
		panel.add_child(margin)
		result.add_child(panel)

func _on_BackButton_down() -> void: Game.back()
func _on_EndButton_down() -> void: Game.end_game()
