extends Node

var score: int = 0
var is_victory: bool = false

func start_new_run() -> void:
	score = 0
	is_victory = false

func add_score(points: int = 10) -> void:
	score += points

func finish_game(victory: bool) -> void:
	is_victory = victory
	get_tree().change_scene_to_file("res://scenes/end_screen.tscn")
