extends Control

@export var dataList: OptionButton
@export var newName: LineEdit
@export var saveData: Label
@export var theme_list: TabContainer # Explicitly TabContainer

@onready var theme_scene = preload("res://Editor/theme.tscn")

var data: Array = []

func _ready() -> void:
	print("[Editor] Initializing One Style Tabbed Editor...")
	
	# 1. Robust Discovery
	if not theme_list: theme_list = find_child("TabContainer", true, false)
	if not dataList: dataList = find_child("dataList", true, false)
	if not newName: newName = find_child("NameEdit", true, false)
	if not saveData: saveData = find_child("Status", true, false)
	
	# 2. Manual Signal Connection
	_connect_btn("LoadButton", set_data)
	_connect_btn("ReloadButton", reload_data_list)
	_connect_btn("NewButton", _on_new_button_pressed)
	_connect_btn("AddTheme", _on_add_theme_button_pressed)
	_connect_btn("Back", _on_back_button_pressed)

	reload_data_list()
	
	GlobalSettings.settings_updated.connect(_on_settings_updated)
	_on_settings_updated()
	
	# Initial tab if empty
	if theme_list and theme_list.get_child_count() == 0:
		_on_add_theme_button_pressed()

func _on_settings_updated() -> void:
	var bg = get_node_or_null("Background")
	if bg: bg.color = GlobalSettings.bg_color

func _connect_btn(node_name: String, method: Callable) -> void:
	var btn = find_child(node_name, true, false)
	if btn and btn is Button:
		if btn.pressed.is_connected(method): btn.pressed.disconnect(method)
		btn.pressed.connect(method)

func reload_data_list() -> void:
	if dataList:
		dataList.clear()
		dataList.add_item("тест")
		var saves = Saves.get_saves()
		for i in saves: dataList.add_item(i)

func save() -> void:
	if not newName: return
	var name = newName.text.replace(" ", "")
	if name == "" or !name.is_valid_filename(): return
	get_data()
	Saves.save_data(name, data)
	if saveData: saveData.text = 'сохранено'

func _on_back_button_pressed() -> void:
	get_tree().change_scene_to_file("res://Menu/Menu.tscn")

func get_data() -> Array:
	data.clear()
	if theme_list:
		for child in theme_list.get_children():
			if child.has_method("get_data") and not child.is_queued_for_deletion():
				data.append(child.get_data())
	return data

func set_data() -> void:
	if not dataList or dataList.selected == -1: return
	var loaded_data = Saves.load_data(dataList.get_item_text(dataList.selected))
	if loaded_data == null or typeof(loaded_data) != TYPE_ARRAY: return
	data = loaded_data
	if theme_list:
		for child in theme_list.get_children(): child.queue_free()
		for theme_data in data:
			var theme_inst = theme_scene.instantiate()
			theme_list.add_child(theme_inst)
			if theme_inst.has_method("set_data"): theme_inst.set_data(theme_data)
			
			var tab_idx = theme_list.get_child_count() - 1
			theme_list.set_tab_title(tab_idx, theme_data.get("name", "Тема " + str(tab_idx + 1)))

func _on_new_button_pressed() -> void:
	save()

func _on_name_edit_text_changed(new_text: String) -> void:
	if not saveData: return
	new_text = new_text.replace(" ", "")
	if new_text == "" or !new_text.is_valid_filename():
		saveData.text = 'недопустимое имя'
		return
	if Saves.has_save(new_text): saveData.text = 'перезапись'
	else: saveData.text = 'новый'

func _on_add_theme_button_pressed() -> void:
	if theme_list and theme_scene:
		var theme_inst = theme_scene.instantiate()
		theme_list.add_child(theme_inst)
		var tab_idx = theme_list.get_child_count() - 1
		theme_list.set_tab_title(tab_idx, "Новая тема")
		theme_list.current_tab = tab_idx

func update_tab_title(child: Node, title: String) -> void:
	if theme_list and child.get_parent() == theme_list:
		theme_list.set_tab_title(child.get_index(), title)
