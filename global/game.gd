extends Node

signal score_updated(team_idx: int, new_score: int)
signal game_started

var TeamCount: int = 2
var data: Array = [] # Array of Themes (Dictionaries: {"name": string, "questions": Array})
var teams: Array = [] # Array of Team Dictionaries: {"name": string, "score": int}

var qunow: Dictionary = {}
var teamans: int = 0
var answered: Dictionary = {} # Key: Vector2i(theme_idx, qu_idx), Value: team_idx
var themeint: int = 0
var quint: int = 0
var total_qu_count: int = 0


func openGame(datac: Variant, teamc: int) -> void:
	resetGame()
	TeamCount = teamc
	if datac == 'demo' or datac == 'тест':
		data = DefaultData.get_demo_data()
	else:
		data = Saves.Load(datac)
	
	for i in range(teamc):
		teams.append({
			'name':'',
			'score':0
		})
	
	total_qu_count = 0
	for theme in data:
		total_qu_count += theme.questions.size()
		
	game_started.emit()
	get_tree().change_scene_to_file("res://Game/Teams.tscn")

func Back() -> void:
	resetGame()
	get_tree().change_scene_to_file("res://Menu/Menu.tscn")

func startGame() -> void:
	get_tree().change_scene_to_file("res://Game/Game.tscn")

func openQu(qtheme: int, qu: int) -> void:
	if qtheme < 0 or qtheme >= data.size():
		push_error("Invalid qtheme index: ", qtheme)
		return
	if qu < 0 or qu >= data[qtheme].questions.size():
		push_error("Invalid qu index: ", qu)
		return
		
	themeint = qtheme
	quint = qu
	qunow = data[qtheme].questions[qu]
	answered[Vector2i(qtheme, qu)] = -1
	
	match qunow.type:
		0: get_tree().change_scene_to_file("res://Game/QuTypes/Qu0.tscn")
		1: get_tree().change_scene_to_file("res://Game/QuTypes/Qu1.tscn")

func nextQu(is_correct: bool) -> void:
	if(is_correct): 
		teams[teamans].score += (quint + 1) * 100
		score_updated.emit(teamans, teams[teamans].score)
		answered[Vector2i(themeint, quint)] = teamans
	
	if teamans+1 < TeamCount: teamans += 1 
	else: teamans = 0
	
	if answered.size() >= total_qu_count: endGame()
	else: get_tree().change_scene_to_file("res://Game/Game.tscn")

func endGame() -> void:
	get_tree().change_scene_to_file("res://Game/Result.tscn")

func resetGame() -> void:
	TeamCount = 2
	data = []
	teams = []
	qunow = {}
	teamans = 0
	answered = {}
	themeint = 0
	quint = 0
	total_qu_count = 0
