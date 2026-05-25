extends Control

@export var team_list: VBoxContainer

func _ready() -> void:
	if not team_list:
		team_list = find_child("TeamList", true, false)
	
	_connect_btn("Back", _on_BackButton_down)
	_connect_btn("Play", _on_PlayButton_down)
		
	if team_list:
		# Clear any placeholder children
		for child in team_list.get_children():
			child.queue_free()
			
		for i in range(Game.team_count):
			var le = LineEdit.new()
			le.placeholder_text = "Имя команды " + str(i + 1)
			le.alignment = HORIZONTAL_ALIGNMENT_CENTER
			le.custom_minimum_size.y = 45
			le.max_length = 22
			team_list.add_child(le)
	
	GlobalSettings.settings_updated.connect(_on_settings_updated)
	_on_settings_updated()

func _connect_btn(node_name: String, method: Callable) -> void:
	var btn = find_child(node_name, true, false)
	if btn and btn is Button:
		if btn.pressed.is_connected(method): btn.pressed.disconnect(method)
		btn.pressed.connect(method)

func _on_settings_updated() -> void:
	var bg = get_node_or_null("Background")
	if not bg: bg = get_node_or_null("BG")
	if bg: bg.color = GlobalSettings.bg_color

func _on_BackButton_down() -> void:
	Game.back()

func _on_PlayButton_down() -> void:
	if not team_list: return
	
	var children = team_list.get_children()
	for i in range(Game.team_count):
		var name: String = ""
		if i < children.size():
			name = children[i].text
		
		if name.strip_edges() == "": 
			name = "Команда " + str(i + 1)
		
		if i < Game.teams.size():
			Game.teams[i].name = name
			
	Game.start_game()
