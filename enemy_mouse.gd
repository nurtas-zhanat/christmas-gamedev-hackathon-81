extends CharacterBody2D

enum State { IDLE, AIMING, SHOOTING, DEAD }

@export var sight_range: float = 520.0
@export var aim_duration: float = 1.0
@export var fire_cooldown: float = 2.5
@export var throw_speed: float = 420.0
@export var arc_lift: float = -160.0
@export var aim_at_player_x: bool = true
@export var look_dir: Vector2 = Vector2.LEFT
@export var snowball_scene: PackedScene
@export var debug_logs: bool = true

var state: State = State.IDLE
var player_ref: Node2D = null
var aim_timer: float = 0.0
var cooldown_timer: float = 0.0
var shoot_anim_timer: float = 0.0

@onready var visual: CanvasItem = get_node_or_null("Visuals") as CanvasItem
@onready var anim_sprite: AnimatedSprite2D = get_node_or_null("Visuals") as AnimatedSprite2D
@onready var shoot_point: Marker2D = get_node_or_null("ShootPoint") as Marker2D

func _ready() -> void:
	add_to_group("enemies")
	if visual and look_dir.x != 0.0:
		visual.scale.x = sign(look_dir.x)
	_play_anim("idle")
	_dbg("Готов | range=%.1f, speed=%.1f, lift=%.1f" % [sight_range, throw_speed, arc_lift])

func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		return

	if player_ref == null or not is_instance_valid(player_ref):
		player_ref = get_tree().get_first_node_in_group("player") as Node2D

	if cooldown_timer > 0.0:
		cooldown_timer -= delta

	if shoot_anim_timer > 0.0:
		shoot_anim_timer -= delta

	if state == State.AIMING:
		aim_timer -= delta
		_play_anim("aim")
		if aim_timer <= 0.0:
			state = State.SHOOTING
			_fire_snowball()
			shoot_anim_timer = 0.25
			state = State.IDLE
			cooldown_timer = fire_cooldown
			return

	var sees_player: bool = _can_see_player()

	if sees_player and state == State.IDLE and cooldown_timer <= 0.0:
		state = State.AIMING
		aim_timer = aim_duration
		_play_anim("aim")
		_dbg("Заметил игрока! Начинаю прицеливание...")
	elif not sees_player and state == State.AIMING:
		state = State.IDLE
		aim_timer = 0.0
		_play_anim("idle")
		_dbg("Игрок скрылся — прицел сброшен")
	elif state == State.IDLE and shoot_anim_timer <= 0.0:
		_play_anim("idle")

func _can_see_player() -> bool:
	if player_ref == null:
		return false
	if "is_hiding" in player_ref and player_ref.is_hiding:
		return false

	var to_player: Vector2 = player_ref.global_position - global_position
	if to_player.length() > sight_range:
		return false

	var dir_x: float = _get_facing_x()
	if abs(to_player.x) > 8.0 and sign(to_player.x) != dir_x:
		return false

	return true

func _get_facing_x() -> float:
	if visual and visual.scale.x != 0.0:
		return sign(visual.scale.x)
	if look_dir.x != 0.0:
		return sign(look_dir.x)
	return -1.0

func _fire_snowball() -> void:
	if snowball_scene == null:
		_dbg("ОШИБКА: snowball_scene не назначен в Инспекторе!")
		return

	_play_anim("shoot")
	var spawn_pos: Vector2 = shoot_point.global_position if shoot_point else global_position
	var dir_x: float = _get_facing_x()

	var vx: float = dir_x * throw_speed
	if aim_at_player_x and player_ref != null and is_instance_valid(player_ref):
		var dx: float = player_ref.global_position.x - spawn_pos.x
		if abs(dx) > 12.0 and sign(dx) == dir_x:
			var flight_time: float = clamp(abs(dx) / throw_speed, 0.35, 1.4)
			vx = dx / flight_time

	var impulse: Vector2 = Vector2(vx, arc_lift)
	var ball := snowball_scene.instantiate() as Node2D
	get_parent().add_child(ball)
	ball.global_position = spawn_pos

	if "from_enemy" in ball:
		ball.from_enemy = true

	if ball.has_method("setup_impulse"):
		ball.setup_impulse(impulse)
	elif ball is RigidBody2D:
		(ball as RigidBody2D).apply_central_impulse(impulse)

	_dbg("Выстрел навесом! impulse=(%.1f, %.1f)" % [impulse.x, impulse.y])

func _play_anim(anim_name: String) -> void:
	if anim_sprite == null:
		_dbg("ОШИБКА: узел Visuals не найден или это не AnimatedSprite2D")
		return
	if anim_sprite.sprite_frames == null:
		_dbg("ОШИБКА: у Visuals (AnimatedSprite2D) не назначен SpriteFrames")
		return
	if not anim_sprite.sprite_frames.has_animation(anim_name):
		_dbg("ОШИБКА: в SpriteFrames нет анимации '%s'" % anim_name)
		return
	if anim_sprite.animation != anim_name or not anim_sprite.is_playing():
		anim_sprite.play(anim_name)

func investigate_noise(noise_pos: Vector2) -> void:
	var dx: float = noise_pos.x - global_position.x
	if abs(dx) > 8.0 and visual:
		visual.scale.x = sign(dx)
		_dbg("Повернулся на шум в сторону (%.1f, %.1f)" % [noise_pos.x, noise_pos.y])

func take_damage() -> void:
	if state == State.DEAD:
		return
	state = State.DEAD
	_dbg("Мышь уничтожена!")
	queue_free()

func _on_hitbox_body_entered(body: Node2D) -> void:
	if state == State.DEAD:
		return
	if body.is_in_group("player") and not ("is_hiding" in body and body.is_hiding):
		if body.has_method("take_damage"):
			var push_dir: int = 1 if body.global_position.x >= global_position.x else -1
			body.take_damage(1, push_dir)

func _dbg(msg: String) -> void:
	if debug_logs:
		print("[%s] %s" % [name, msg])
