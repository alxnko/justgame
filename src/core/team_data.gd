class_name TeamData
extends RefCounted

## Runtime team state. Never persisted; the session is recreated each game.

var order: int = 0
var name: String = ""
var score: int = 0
var color: Color = Color.WHITE


func clone() -> TeamData:
	var copy := TeamData.new()
	copy.order = order
	copy.name = name
	copy.score = score
	copy.color = color
	return copy
