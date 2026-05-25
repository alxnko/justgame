extends PanelContainer

signal removed

@export var labelText: String = "ВОПРОС"
@export var label: Label

var data: Dictionary = {}

@onready var type0 = preload("res://Editor/ans_text.tscn")
@onready var type1 = preload("res://Editor/ans_list.tscn")
@onready var trueAns = preload("res://Editor/true_ans.tscn")

func _ready() -> void:
	# 1. Robust discovery
	if not label: label = find_child("Label", true, false)
	if label: label.text = labelText
	
	var remove_btn = find_child("Remove", true, false)
	if remove_btn: remove_btn.pressed.connect(_on_remove_button_pressed)
	
	var qu_type_btn = find_child("QuType", true, false)
	if qu_type_btn: qu_type_btn.item_selected.connect(_on_QuType_selected)

func _on_remove_button_pressed() -> void:
	removed.emit()
	queue_free()

func set_label(p_text: String) -> void:
	labelText = p_text
	if label: label.text = labelText

func get_data() -> Dictionary:
	var qu_type_btn = find_child("QuType", true, false)
	var qu_text_edit = find_child("QuText", true, false)
	var type_idx = qu_type_btn.selected if qu_type_btn else 0
	
	data = {
		"text": qu_text_edit.text if qu_text_edit else "",
		"type": type_idx
	}
	
	if type_idx == 0:
		var ans_node = find_child("AnsText", true, false)
		data["answer"] = ans_node.text if (ans_node and "text" in ans_node) else ""
	elif type_idx == 1:
		var true_ans_node = find_child("TrueAns", true, false)
		data["correct"] = true_ans_node.selected if true_ans_node else 0
		var ans_list = find_child("AnsList", true, false)
		if ans_list:
			data["answer"] = [
				ans_list.get_node("Option1").text if ans_list.has_node("Option1") else "",
				ans_list.get_node("Option2").text if ans_list.has_node("Option2") else "",
				ans_list.get_node("Option3").text if ans_list.has_node("Option3") else "",
				ans_list.get_node("Option4").text if ans_list.has_node("Option4") else ""
			]
	return data

func set_data(p_data: Dictionary) -> void:
	var qu_text_edit = find_child("QuText", true, false)
	if qu_text_edit: qu_text_edit.text = p_data.get("text", "")
	
	var type_idx = p_data.get("type", 0)
	var qu_type_btn = find_child("QuType", true, false)
	if qu_type_btn: 
		qu_type_btn.selected = type_idx
		set_type(type_idx)
	
	if type_idx == 0:
		var ans_node = find_child("AnsText", true, false)
		if ans_node and "text" in ans_node: ans_node.text = p_data.get("answer", "")
	elif type_idx == 1:
		var true_ans_node = find_child("TrueAns", true, false)
		if true_ans_node: true_ans_node.selected = p_data.get("correct", 0)
		var ans_list = find_child("AnsList", true, false)
		if ans_list:
			var answers = p_data.get("answer", ["", "", "", ""])
			if typeof(answers) == TYPE_ARRAY and answers.size() >= 4:
				if ans_list.has_node("Option1"): ans_list.get_node("Option1").text = answers[0]
				if ans_list.has_node("Option2"): ans_list.get_node("Option2").text = answers[1]
				if ans_list.has_node("Option3"): ans_list.get_node("Option3").text = answers[2]
				if ans_list.has_node("Option4"): ans_list.get_node("Option4").text = answers[3]

func _on_QuType_selected(index: int) -> void:
	set_type(index)

func set_type(index: int) -> void:
	var ans_container = find_child("AnsContainer", true, false)
	if not ans_container: return
	
	var qu_info = find_child("QuInfo", true, false)
	
	match index:
		0:
			for c in ans_container.get_children(): c.queue_free()
			var true_ans = find_child("TrueAns", true, false)
			if true_ans: true_ans.queue_free()
			ans_container.add_child(type0.instantiate())
		1:
			for c in ans_container.get_children(): c.queue_free()
			if qu_info and not find_child("TrueAns", true, false):
				qu_info.add_child(trueAns.instantiate())
			ans_container.add_child(type1.instantiate())
