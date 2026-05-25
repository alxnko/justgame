extends Button

@export var qtheme: int
@export var qu: int

func _ready() -> void:
	text = str((qu + 1) * 100)
	if not pressed.is_connected(_on_pressed):
		pressed.connect(_on_pressed)
	refresh()

func refresh() -> void:
	if Game.answered.has(Vector2i(qtheme, qu)):
		hide()
	else:
		show()

func _on_pressed() -> void:
	Game.open_qu(qtheme, qu)
