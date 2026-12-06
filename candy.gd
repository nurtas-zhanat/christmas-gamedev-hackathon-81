extends Area2D

@export var heal_amount: int = 1
@export var boost_duration: float = 5.0

func _on_body_entered(body: Node2D) -> void:
	if body.has_method("collect_candy"):
		body.collect_candy(heal_amount, boost_duration)
		queue_free()
