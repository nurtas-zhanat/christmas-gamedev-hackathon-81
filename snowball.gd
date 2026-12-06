extends RigidBody2D

@export var push_impulse: float = 260.0

func _ready() -> void:
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node) -> void:
	if body.is_in_group("player"):
		var dir: float = 1.0 if global_position.x >= body.global_position.x else -1.0
		apply_central_impulse(Vector2(dir * push_impulse, -40.0))
