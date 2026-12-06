extends Control

@export var restart_scene_path: String = "res://level_1.tscn"

@onready var result_label: Label = $ResultLabel
@onready var score_label: Label = $ScoreLabel

func _ready() -> void:
	result_label.text = "Победа!" if GameState.is_victory else "Поражение"
	score_label.text = "Очки: %d" % GameState.score

func _on_restart_button_pressed() -> void:
	GameState.start_new_run()
	get_tree().change_scene_to_file(restart_scene_path)
