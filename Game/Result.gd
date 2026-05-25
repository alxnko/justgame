extends Control

@export var result: VBoxContainer

func _ready() -> void:
	if not result:
		result = find_child("Results", true, false)
		
	if result:
		for n in result.get_children():
			n.queue_free()
			
		var score: Array = [] + Game.teams
		score.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
		
		for i in score:
			var node = HBoxContainer.new()
			var namel = Label.new()
			namel.text = i.name + ":"
			node.add_child(namel)
			var scorel = Label.new()
			scorel.text = str(i.score)
			node.add_child(scorel)
			result.add_child(node)
	
	GlobalSettings.settings_updated.connect(_on_settings_updated)
	_on_settings_updated()

func _on_settings_updated() -> void:
	var bg = get_node_or_null("Background")
	if bg: bg.color = GlobalSettings.bg_color

func _on_BackButton_down() -> void:
	Game.back()

func _on_ExitButton_down() -> void:
	get_tree().quit()
