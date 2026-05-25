extends Control

@export var teamName: Label
@export var themeName: Label
@export var quInt: Label
@export var quText: Label
@export var ansText: Label

@export var ansPanel: PanelContainer
@export var showButton: Button
@export var trueFalse: HBoxContainer

@export var Good: ColorRect
@export var Bad: ColorRect

func _ready() -> void:
	if teamName and Game.teams.size() > Game.teamans:
		teamName.text = Game.teams[Game.teamans].name
	
	if themeName and Game.data.size() > Game.themeint:
		themeName.text = Game.data[Game.themeint].name
		
	if quInt:
		quInt.text = str((Game.quint + 1) * 100)
		
	if quText and Game.qunow.has("text"):
		quText.text = Game.qunow.text
		
	if ansText and Game.qunow.has("answer"):
		ansText.text = Game.qunow.answer
	
	GlobalSettings.settings_updated.connect(_on_settings_updated)
	_on_settings_updated()

func _on_settings_updated() -> void:
	var bg = get_node_or_null("Background")
	if bg: bg.color = GlobalSettings.bg_color

func _on_ShowButton_down() -> void:
	if ansPanel: ansPanel.show()
	if showButton: showButton.hide()
	if trueFalse: trueFalse.show()

func _on_TrueButton_down() -> void:
	if Good: Good.show()
	await get_tree().create_timer(2).timeout
	if is_inside_tree():
		Game.next_qu(true)

func _on_FalseButton_down() -> void:
	if Bad: Bad.show()
	await get_tree().create_timer(2).timeout
	if is_inside_tree():
		Game.next_qu(false)

func _on_back_pressed() -> void:
	Game.close_qu()
