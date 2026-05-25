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

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	teamName.text = Game.teams[Game.teamans].name
	themeName.text = Game.data[Game.themeint].name
	quInt.text = str((Game.quint + 1) * 100)
	quText.text = Game.qunow.text
	ansText.text = Game.qunow.answer

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(_delta: float) -> void:
	pass


func _on_ShowButton_down() -> void:
	ansPanel.show()
	showButton.hide()
	trueFalse.show()

func _on_TrueButton_down() -> void:
	Good.show()
	await get_tree().create_timer(2).timeout
	Game.next_qu(true)

func _on_FalseButton_down() -> void:
	Bad.show()
	await get_tree().create_timer(2).timeout
	Game.next_qu(false)


func _on_back_pressed() -> void:
	Game.close_qu()
