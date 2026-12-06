extends Area2D

@export var tex_empty: Texture2D
@export var tex_hidden: Texture2D

@onready var sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D

func _ready() -> void:
	# Гарантируем, что Area2D видит игрока и на 1-м, и на 2-м физическом слое!
	monitoring = true
	set_collision_mask_value(1, true)
	set_collision_mask_value(2, true)

	if sprite and tex_empty:
		sprite.texture = tex_empty

	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	if not body_exited.is_connected(_on_body_exited):
		body_exited.connect(_on_body_exited)

func set_occupied(occupied: bool) -> void:
	if sprite == null:
		return
	if occupied and tex_hidden != null:
		sprite.texture = tex_hidden
	elif not occupied and tex_empty != null:
		sprite.texture = tex_empty
	else:
		# Визуальный отклик на случай, если вторые текстуры ещё не подгружены
		sprite.modulate = Color(0.75, 0.9, 1.0, 1.0) if occupied else Color.WHITE

func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		if body.has_method("register_snowdrift"):
			body.register_snowdrift(self)
		elif body.has_method("set_can_hide"):
			body.set_can_hide(true)

func _on_body_exited(body: Node2D) -> void:
	if body.is_in_group("player"):
		if body.has_method("unregister_snowdrift"):
			body.unregister_snowdrift(self)
		elif body.has_method("set_can_hide"):
			body.set_can_hide(false)
