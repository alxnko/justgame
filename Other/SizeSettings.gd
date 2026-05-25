extends Control

func _ready() -> void:
	var plus = find_child("PlusScale", true, false)
	var minus = find_child("MinusScale", true, false)
	var full = find_child("FullScreen", true, false)
	
	if plus:
		if plus.pressed.is_connected(_on_plus_pressed): plus.pressed.disconnect(_on_plus_pressed)
		plus.pressed.connect(_on_plus_pressed)
	if minus:
		if minus.pressed.is_connected(_on_minus_pressed): minus.pressed.disconnect(_on_minus_pressed)
		minus.pressed.connect(_on_minus_pressed)
	if full:
		if full.pressed.is_connected(_on_full_screen_pressed): full.pressed.disconnect(_on_full_screen_pressed)
		full.pressed.connect(_on_full_screen_pressed)

func _on_plus_pressed() -> void:
	GlobalSettings.set_scale(GlobalSettings.scale_factor + 0.1)

func _on_minus_pressed() -> void:
	GlobalSettings.set_scale(GlobalSettings.scale_factor - 0.1)

func _on_full_screen_pressed() -> void:
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
