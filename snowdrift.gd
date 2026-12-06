extends Area2D

func _on_body_entered(body: Node2D) -> void:
	if body.has_method("set_can_hide"):
		body.set_can_hide(true)

func _on_body_exited(body: Node2D) -> void:
	if body.has_method("set_can_hide"):
		body.set_can_hide(false)
