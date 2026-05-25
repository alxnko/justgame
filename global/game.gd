extends Node

signal score_updated(team_idx: int, new_score: int)
signal game_started

var team_count: int = 2
var data: Array = [] # Array of Themes (Dictionaries: {"name": string, "questions": Array})
var teams: Array = [] # Array of Team Dictionaries: {"name": string, "score": int}

var qunow: Dictionary = {}
var teamans: int = 0
var answered: Dictionary = {} # Key: Vector2i(theme_idx, qu_idx), Value: team_idx
var themeint: int = 0
var quint: int = 0
var total_qu_count: int = 0


func open_game(datac: Variant, teamc: int) -> void:
	reset_game()
	team_count = teamc
	if datac == 'demo' or datac == 'тест':
		data = DefaultData.get_demo_data()
	else:
		data = Saves.load_data(datac)
	
	if data == null or typeof(data) != TYPE_ARRAY:
		data = DefaultData.get_demo_data()
	
	for i in range(teamc):
		teams.append({
			'name':'',
			'score':0
		})
	
	total_qu_count = 0
	for theme in data:
		if theme.has("questions") and typeof(theme.questions) == TYPE_ARRAY:
			total_qu_count += theme.questions.size()
		
	game_started.emit()
	get_tree().change_scene_to_file("res://Game/Teams.tscn")

func back() -> void:
	reset_game()
	get_tree().change_scene_to_file("res://Menu/Menu.tscn")

func start_game() -> void:
	get_tree().change_scene_to_file("res://Game/Game.tscn")

func open_qu(qtheme: int, qu: int) -> void:
	if qtheme < 0 or qtheme >= data.size(): return
	if qu < 0 or qu >= data[qtheme].questions.size(): return
		
	themeint = qtheme
	quint = qu
	qunow = data[qtheme].questions[qu]
	
	var qu_scene_path: String = ""
	match int(qunow.get("type", 0)):
		0: qu_scene_path = "res://Game/QuTypes/Qu0.tscn"
		1: qu_scene_path = "res://Game/QuTypes/Qu1.tscn"
	
	if qu_scene_path != "":
		var qu_scene = load(qu_scene_path).instantiate()
		var overlay = get_tree().current_scene.find_child("Overlay", true, false)
		if overlay:
			overlay.add_child(qu_scene)
		else:
			get_tree().current_scene.add_child(qu_scene)

func close_qu() -> void:
	# Always mark as answered when closed/opened (so it disappears)
	answered[Vector2i(themeint, quint)] = -1 # -1 means 'opened but not awarded to team yet'
	
	var overlay = get_tree().current_scene.find_child("Overlay", true, false)
	if overlay:
		for child in overlay.get_children(): child.queue_free()
	
	if get_tree().current_scene.has_method("load_data"):
		get_tree().current_scene.load_data()

func next_qu(is_correct: bool) -> void:
	if(is_correct): 
		teams[teamans].score += (quint + 1) * 100
		score_updated.emit(teamans, teams[teamans].score)
		answered[Vector2i(themeint, quint)] = teamans
	else:
		# If incorrect, we still mark it as used so it disappears from board
		answered[Vector2i(themeint, quint)] = -1
	
	if teamans+1 < team_count: teamans += 1 
	else: teamans = 0
	
	if answered.size() >= total_qu_count: 
		end_game()
	else:
		close_qu_without_award()

func close_qu_without_award() -> void:
	var overlay = get_tree().current_scene.find_child("Overlay", true, false)
	if overlay:
		for child in overlay.get_children(): child.queue_free()
	
	if get_tree().current_scene.has_method("load_data"):
		get_tree().current_scene.load_data()

func end_game() -> void:
	get_tree().change_scene_to_file("res://Game/Result.tscn")

func reset_game() -> void:
	team_count = 2
	data = []
	teams = []
	qunow = {}
	teamans = 0
	answered = {}
	themeint = 0
	quint = 0
	total_qu_count = 0

# Aliases for backward compatibility
func openGame(datac: Variant, teamc: int) -> void: open_game(datac, teamc)
func startGame() -> void: start_game()
func openQu(qtheme: int, qu: int) -> void: open_qu(qtheme, qu)
func nextQu(is_correct: bool) -> void: next_qu(is_correct)
func endGame() -> void: end_game()
func resetGame() -> void: reset_game()
func Back() -> void: back()
