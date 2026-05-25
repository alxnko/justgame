extends Control

@export var teamName: Label
@export var themeName: Label
@export var quInt: Label
@export var quText: Label

@export var option1: Button
@export var option2: Button
@export var option3: Button
@export var option4: Button

func _ready() -> void:
	if teamName and Game.teams.size() > Game.teamans:
		teamName.text = Game.teams[Game.teamans].name
	
	if themeName and Game.data.size() > Game.themeint:
		themeName.text = Game.data[Game.themeint].name
		
	if quInt:
		quInt.text = str((Game.quint + 1) * 100)
		
	if quText and Game.qunow.has("text"):
		quText.text = Game.qunow.text
	
	if Game.qunow.has("answer") and typeof(Game.qunow.answer) == TYPE_ARRAY:
		var answers = Game.qunow.answer
		if option1 and answers.size() > 0: option1.text = answers[0]
		if option2 and answers.size() > 1: option2.text = answers[1]
		if option3 and answers.size() > 2: option3.text = answers[2]
		if option4 and answers.size() > 3: option4.text = answers[3]
	
	GlobalSettings.settings_updated.connect(_on_settings_updated)
	_on_settings_updated()

func _on_settings_updated() -> void:
	var bg = get_node_or_null("Background")
	if bg: bg.color = GlobalSettings.bg_color

func _on_back_pressed() -> void:
	Game.close_qu()
