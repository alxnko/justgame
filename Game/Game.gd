extends Control

@export var teamans: Label
@export var game_board: GridContainer
@export var result: VBoxContainer

const THEME_COLUMN_SCENE = preload("res://Game/ThemeColumn.tscn")
const QU_BUTTON_SCENE = preload("res://Game/QuButton.tscn")

func _ready() -> void:
	load_data()

func load_data() -> void:
	if not Game.teams.is_empty() and Game.teamans < Game.teams.size():
		teamans.text = Game.teams[Game.teamans].name
	
	_populate_game_board()
	_populate_results()

func _populate_game_board() -> void:
	# Clear existing columns
	for child in game_board.get_children():
		child.queue_free()
	
	game_board.columns = Game.data.size()
	
	for theme_idx in range(Game.data.size()):
		var theme_data = Game.data[theme_idx]
		var theme_column = THEME_COLUMN_SCENE.instantiate()
		
		# Set theme name
		var theme_label = theme_column.get_node("ThemeName")
		theme_label.text = theme_data.name
		
		# Add questions
		for qu_idx in range(theme_data.questions.size()):
			var qu_button = QU_BUTTON_SCENE.instantiate()
			qu_button.qtheme = theme_idx
			qu_button.qu = qu_idx
			theme_column.add_child(qu_button)
		
		game_board.add_child(theme_column)

func _populate_results() -> void:
	for n in result.get_children():
		n.queue_free()
		
	var label = Label.new()
	label.text = "Счет:"
	result.add_child(label)
	
	var score: Array = [] + Game.teams
	score.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	
	for team_info in score:
		var node = HBoxContainer.new()
		var namel = Label.new()
		namel.text = team_info.name + ":"
		node.add_child(namel)
		
		var scorel = Label.new()
		scorel.text = str(team_info.score)
		node.add_child(scorel)
		
		result.add_child(node)

func _on_BackButton_down() -> void:
	Game.back()

func _on_EndButton_down() -> void:
	Game.end_game()
