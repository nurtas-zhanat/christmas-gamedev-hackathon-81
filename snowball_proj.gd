extends RigidBody2D

@export var lifetime: float = 4.0
@export var from_enemy: bool = false
@export var max_bounces: int = 0
@export var bounce_restitution: float = 0.72

var bounces_left: int = 0
var _last_vel: Vector2 = Vector2.ZERO

func _ready() -> void:
	bounces_left = max_bounces
	contact_monitor = true
	max_contacts_reported = 4
	if physics_material_override == null and max_bounces > 0:
		var mat := PhysicsMaterial.new()
		mat.bounce = bounce_restitution
		physics_material_override = mat
	body_entered.connect(_on_body_entered)
	get_tree().create_timer(lifetime).timeout.connect(queue_free)

func _physics_process(_delta: float) -> void:
	_last_vel = linear_velocity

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
			return

		if bounces_left > 0:
			bounces_left -= 1
			if abs(_last_vel.y) > 40.0:
				linear_velocity.y = -abs(_last_vel.y) * bounce_restitution
			return
		queue_free()
	else:
		if body.is_in_group("player"):
			return
		if body.is_in_group("enemies") and body.has_method("take_damage"):
			body.take_damage()
		queue_free()
