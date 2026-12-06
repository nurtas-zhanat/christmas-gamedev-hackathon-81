extends RigidBody2D

@export var lifetime: float = 2.5
@export var from_enemy: bool = false

func _ready() -> void:
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)
	get_tree().create_timer(lifetime).timeout.connect(queue_free)

func setup_impulse(vel: Vector2) -> void:
	apply_central_impulse(vel)

func _on_body_entered(body: Node) -> void:
	if from_enemy:
		if body.is_in_group("enemies"):
			return
		if body.is_in_group("player"):
			if "is_hiding" in body and body.is_hiding:
				queue_free()
				return
			if body.has_method("take_damage"):
				var push_dir: int = 1 if body.global_position.x >= global_position.x else -1
				body.take_damage(1, push_dir)
			queue_free()
	else:
		if body.is_in_group("player"):
			return
		if body.is_in_group("enemies") and body.has_method("take_damage"):
			body.take_damage()
		queue_free()
