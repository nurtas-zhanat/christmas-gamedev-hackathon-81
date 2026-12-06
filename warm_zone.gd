extends Area2D

func _on_body_entered(body: Node2D) -> void:
	if body.has_method("set_in_warm_zone"):
		body.set_in_warm_zone(true)

func _on_body_exited(body: Node2D) -> void:
	if body.has_method("set_in_warm_zone"):
		body.set_in_warm_zone(false)
