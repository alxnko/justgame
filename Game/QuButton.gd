extends Button

@export var qtheme: int
@export var qu: int

func _ready() -> void:
	if Game.answered.has(Vector2i(qtheme, qu)):
		hide()
	
	text = str((qu + 1) * 100)
	pressed.connect(_on_pressed)

func _on_pressed() -> void:
	Game.open_qu(qtheme, qu)
