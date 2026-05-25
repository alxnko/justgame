extends PanelContainer

var data: Dictionary = {}

@export var tname: LineEdit
@export var qu_list: VBoxContainer
@onready var qu_scene = preload("res://Editor/qu.tscn")

func _ready() -> void:
	# 1. Robust node referencing
	if not tname: tname = find_child("Name", true, false)
	if not qu_list: qu_list = find_child("QuList", true, false)

	# 2. Signal Connections
	var add_qu_btn = find_child("AddQu", true, false)
	if add_qu_btn: add_qu_btn.pressed.connect(_on_add_qu_button_pressed)
	
	var remove_theme_btn = find_child("RemoveTheme", true, false)
	if remove_theme_btn: remove_theme_btn.pressed.connect(_on_remove_theme_button_pressed)
	
	if tname:
		tname.text_changed.connect(_on_name_changed)

	if qu_list and qu_list.get_child_count() == 0:
		for i in range(5): 
			_on_add_qu_button_pressed()

func _on_name_changed(new_text: String) -> void:
	var editor = get_tree().current_scene
	if editor and editor.has_method("update_tab_title"):
		editor.update_tab_title(self, new_text if new_text != "" else "Без названия")

func get_data() -> Dictionary:
	var questions: Array = []
	if qu_list:
		for child in qu_list.get_children():
			if child.has_method("get_data") and not child.is_queued_for_deletion():
				questions.append(child.get_data())
			
	data = {
		"name": tname.text if tname else "",
		"questions": questions
	}
	return data

func set_data(p_data: Dictionary) -> void:
	if tname:
		tname.text = p_data.get("name", "")
	
	var questions_data = p_data.get("questions", [])
	if qu_list:
		for child in qu_list.get_children():
			child.queue_free()
			
		for q_data in questions_data:
			var qu_inst = qu_scene.instantiate()
			qu_list.add_child(qu_inst)
			if qu_inst.has_method("set_data"):
				qu_inst.set_data(q_data)
			if qu_inst.has_signal("removed"):
				qu_inst.removed.connect(update_qu_labels)
		
		update_qu_labels()

func _on_add_qu_button_pressed() -> void:
	if qu_list:
		var qu_inst = qu_scene.instantiate()
		qu_list.add_child(qu_inst)
		if qu_inst.has_signal("removed"):
			qu_inst.removed.connect(update_qu_labels)
		update_qu_labels()

func _on_remove_theme_button_pressed() -> void:
	queue_free()

func update_qu_labels() -> void:
	if not qu_list: return
	
	var i = 1
	for child in qu_list.get_children():
		if child.is_queued_for_deletion():
			continue
		if child.has_method("set_label"):
			child.set_label("ВОПРОС " + str(i))
			i += 1
