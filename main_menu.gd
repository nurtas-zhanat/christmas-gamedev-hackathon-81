extends Control

@export var first_level_path: String = "res://scenes/level_1.tscn"

func _on_play_button_pressed() -> void:
	get_tree().change_scene_to_file(first_level_path)
