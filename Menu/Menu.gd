extends Control

@export var dataList: OptionButton
@export var teamCount: Label
@export var scaleCount: Label
@export var appName: Label

func _ready() -> void:
	# 1. Robust Node discovery
	if not dataList: dataList = find_child("dataList", true, false)
	if not teamCount: teamCount = find_child("Value", true, false)
	if not scaleCount: scaleCount = find_child("ScaleValue", true, false)
	if not appName: appName = find_child("Title", true, false)
	
	# 2. Manual Signal Connection for Menu Buttons
	_connect_btn("Play", _on_PlayButton_pressed)
	_connect_btn("Editor", _on_EditorButton_pressed)
	_connect_btn("Quit", _on_QuitButton_pressed)
	
	var slider = find_child("Slider", true, false)
	if slider and slider is Slider:
		if slider.value_changed.is_connected(_on_TeamSlider_value_changed):
			slider.value_changed.disconnect(_on_TeamSlider_value_changed)
		slider.value_changed.connect(_on_TeamSlider_value_changed)

	reload_data_list()
	if appName: appName.text = "JUST GAME"
	
	if GlobalSettings.settings_updated.is_connected(_on_settings_updated):
		GlobalSettings.settings_updated.disconnect(_on_settings_updated)
	GlobalSettings.settings_updated.connect(_on_settings_updated)
	_on_settings_updated()

func _connect_btn(node_name: String, method: Callable) -> void:
	var btn = find_child(node_name, true, false)
	if btn and btn is Button:
		if btn.pressed.is_connected(method): btn.pressed.disconnect(method)
		btn.pressed.connect(method)

func _on_settings_updated() -> void:
	if scaleCount:
		scaleCount.text = str(snapped(GlobalSettings.scale_factor, 0.1))
	
	var bg = get_node_or_null("Background")
	if not bg: bg = get_node_or_null("BG")
	if bg: bg.color = GlobalSettings.bg_color

func reload_data_list() -> void:
	if dataList:
		dataList.clear()
		dataList.add_item('тест')
		var saves = Saves.get_saves()
		for i in saves:
			dataList.add_item(i)

func _on_EditorButton_pressed() -> void:
	get_tree().change_scene_to_file("res://Editor/Editor.tscn")

func _on_QuitButton_pressed() -> void:
	get_tree().quit()

func _on_TeamSlider_value_changed(value: float) -> void:
	if teamCount: teamCount.text = str(int(value))

func _on_PlayButton_pressed() -> void:
	if not dataList or not teamCount: return
	Game.open_game(dataList.get_item_text(dataList.selected), int(teamCount.text))
