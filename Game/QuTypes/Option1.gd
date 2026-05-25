extends Button

@export var id: int

@export var Good: ColorRect
@export var Bad: ColorRect

func _ready() -> void:
	if not pressed.is_connected(_on_button_pressed):
		pressed.connect(_on_button_pressed)

func _on_button_pressed() -> void:
	# Disable button to prevent double clicks during the timer
	disabled = true
	
	var is_correct = (id == Game.qunow.get("correct", 0))
	
	if is_correct:
		if Good: Good.show()
	else:
		if Bad: Bad.show()
		
	# Wait for 2 seconds
	await get_tree().create_timer(2).timeout
	
	if is_inside_tree():
		Game.next_qu(is_correct)

# Compatibility alias
func _on_button_down() -> void: _on_button_pressed()
