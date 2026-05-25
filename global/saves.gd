extends Node

var settings: String = "./data/settings"
var data_dir: String = "./data/"

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	if(!DirAccess.dir_exists_absolute(data_dir)):
		DirAccess.make_dir_absolute(data_dir)

func get_saves() -> Array:
	var inp: PackedStringArray = DirAccess.get_files_at(data_dir)
	var out: Array = []
	for file in inp:
		if file.ends_with(".json"):
			var fname: String = file.get_basename()
			if is_valid_save(fname):
				out.append(fname)
	return out

# Aliases for backward compatibility
func getSaves() -> Array: return get_saves()
func hasSave(fname: String) -> bool: return has_save(fname)
func saveData(fname: String, data: Variant) -> void: save_data(fname, data)
func loadData(fname: String) -> Variant: return load_data(fname)
func saveSettings(data: Variant) -> void: save_settings(data)
func loadSettings() -> Dictionary: return load_settings()

func has_save(fname: String) -> bool:
	return FileAccess.file_exists(data_dir + fname + ".json")

func save_data(fname: String, data: Variant) -> void:
	var file: FileAccess = FileAccess.open(data_dir + fname + ".json", FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(data))

func load_data(fname: String) -> Variant:
	var path: String = data_dir + fname + ".json"
	if FileAccess.file_exists(path):
		return JSON.parse_string(FileAccess.get_file_as_string(path))
	return null

func save_settings(data: Variant) -> void:
	var file: FileAccess = FileAccess.open(settings, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(data))

func load_settings() -> Dictionary:
	if FileAccess.file_exists(settings):
		var content: String = FileAccess.get_file_as_string(settings)
		var data: Variant = JSON.parse_string(content)
		if typeof(data) == TYPE_DICTIONARY:
			return data
	return {}

func is_valid_save(fname: String) -> bool:
	var path: String = data_dir + fname + ".json"
	if !FileAccess.file_exists(path): return false
	
	var raw_data: String = FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(raw_data)
	if data == null: return false
	if typeof(data) != TYPE_ARRAY: return false
	
	for theme in data:
		if typeof(theme) != TYPE_DICTIONARY: return false
		if !theme.has("name") or !theme.has("questions"): return false
		if typeof(theme.questions) != TYPE_ARRAY: return false
		
	return true
