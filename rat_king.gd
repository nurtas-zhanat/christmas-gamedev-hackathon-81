extends CharacterBody2D

enum State { IDLE, AIMING, SHOOTING, CASTING, DEAD }

signal boss_defeated

@export_group("Health & Combat")
@export var max_hp: int = 8
@export var sight_range: float = 960.0
@export var aim_duration: float = 1.05
@export var fire_cooldown: float = 2.0
@export var throw_speed: float = 470.0
@export var arc_lift: float = -195.0
@export var king_snowball_bounces: int = 3
@export var aim_at_player_x: bool = true
@export var snowball_scene: PackedScene

@export_group("Blizzard")
@export var enable_blizzard: bool = true
@export var blizzard_interval: float = 10.0
@export var cast_duration: float = 0.75

@export_group("Visuals & Orientation")
@export var look_dir: Vector2 = Vector2.LEFT
@export var sprite_faces_right_by_default: bool = true
@export var debug_logs: bool = true

var hp: int = 8
var state: State = State.IDLE
var player_ref: Node2D = null

var aim_timer: float = 0.0
var cooldown_timer: float = 1.0
var shoot_anim_timer: float = 0.0
var cast_timer: float = 0.0
var blizzard_timer: float = 8.0

var base_scale_x: float = 1.0
var base_shoot_x: float = 40.0
var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")

@onready var visual: CanvasItem = get_node_or_null("Visuals") as CanvasItem
@onready var anim_sprite: AnimatedSprite2D = get_node_or_null("Visuals") as AnimatedSprite2D
@onready var shoot_point: Marker2D = get_node_or_null("ShootPoint") as Marker2D
@onready var wind_gust_node: CanvasItem = get_node_or_null("WindGustVisual") as CanvasItem

func _ready() -> void:
	hp = max_hp
	blizzard_timer = blizzard_interval
	add_to_group("enemies")
	add_to_group("boss")

	if wind_gust_node:
		wind_gust_node.visible = false

	if visual:
		base_scale_x = abs(visual.scale.x)
		if is_zero_approx(base_scale_x):
			base_scale_x = 1.0
		var init_dir: float = sign(look_dir.x) if not is_zero_approx(look_dir.x) else -1.0
		_apply_facing(init_dir)

	if shoot_point:
		base_shoot_x = abs(shoot_point.position.x)
		shoot_point.position.x = base_shoot_x * _get_facing_x()

	_play_anim("idle")
	_dbg("Король готов | HP=%d/%d, bounces=%d" % [hp, max_hp, king_snowball_bounces])

func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		return

	# Держим короля на платформе без сдвига по горизонтали
	if not is_on_floor():
		velocity.y += gravity * delta
	else:
		velocity.y = 0.0
	velocity.x = 0.0
	move_and_slide()

	if player_ref == null or not is_instance_valid(player_ref):
		player_ref = get_tree().get_first_node_in_group("player") as Node2D

	if cooldown_timer > 0.0:
		cooldown_timer -= delta
	if shoot_anim_timer > 0.0:
		shoot_anim_timer -= delta
		if shoot_anim_timer <= 0.0 and wind_gust_node and state != State.CASTING:
			wind_gust_node.visible = false

	# Вызов бури по таймеру
	if state == State.CASTING:
		cast_timer -= delta
		_play_anim("cast")
		if cast_timer <= 0.0:
			state = State.IDLE
			if wind_gust_node:
				wind_gust_node.visible = false
			_start_blizzard()
			_play_anim("idle")
		return

	if enable_blizzard and state == State.IDLE:
		blizzard_timer -= delta
		if blizzard_timer <= 0.0:
			blizzard_timer = blizzard_interval
			state = State.CASTING
			cast_timer = cast_duration
			_set_wind_gust_visible(true)
			_play_anim("cast")
			_dbg("Король вызывает бурю!")
			return

	# Поворот лицом к игроку, если тот не спрятан
	if player_ref != null and is_instance_valid(player_ref):
		if not _is_player_hidden(player_ref):
			var dx_face: float = player_ref.global_position.x - global_position.x
			if abs(dx_face) > 10.0:
				_apply_facing(sign(dx_face))

	# Прицеливание и выстрел отскакивающим снежком
	if state == State.AIMING:
		aim_timer -= delta
		_play_anim("aim")
		if aim_timer <= 0.0:
			state = State.SHOOTING
			_fire_bouncing_snowball()
			shoot_anim_timer = 0.25
			state = State.IDLE
			cooldown_timer = fire_cooldown
			return

	var sees_player: bool = _can_see_player()

	if sees_player and state == State.IDLE and cooldown_timer <= 0.0:
		state = State.AIMING
		aim_timer = aim_duration
		_play_anim("aim")
		_dbg("Заметил игрока — целюсь!")
	elif not sees_player and state == State.AIMING:
		state = State.IDLE
		aim_timer = 0.0
		_play_anim("idle")
	elif state == State.IDLE and shoot_anim_timer <= 0.0:
		_play_anim("idle")

func _start_blizzard() -> void:
	var bm := get_node_or_null("/root/BlizzardManager")
	if bm and bm.has_method("_enter_active"):
		bm._enter_active()
		_dbg("Буря запущена через BlizzardManager")

func _set_wind_gust_visible(show_gust: bool) -> void:
	if wind_gust_node == null:
		return
	wind_gust_node.visible = show_gust
	if show_gust:
		wind_gust_node.scale.x = _get_facing_x()

func _apply_facing(dir_x: float) -> void:
	if is_zero_approx(dir_x):
		return
	look_dir.x = sign(dir_x)
	if visual:
		var flip_sign: float = sign(dir_x) if sprite_faces_right_by_default else -sign(dir_x)
		visual.scale.x = flip_sign * base_scale_x
	if shoot_point:
		shoot_point.position.x = base_shoot_x * sign(dir_x)
	if wind_gust_node and wind_gust_node.visible:
		wind_gust_node.scale.x = sign(dir_x)

func _get_facing_x() -> float:
	if not is_zero_approx(look_dir.x):
		return sign(look_dir.x)
	return -1.0

func _is_player_hidden(p: Node2D) -> bool:
	if "is_hidden" in p and p.is_hidden:
		return true
	if "is_hiding" in p and p.is_hiding:
		return true
	return false

func _can_see_player() -> bool:
	if player_ref == null or not is_instance_valid(player_ref):
		return false
	if _is_player_hidden(player_ref):
		return false
	var mult: float = 1.0
	var bm := get_node_or_null("/root/BlizzardManager")
	if bm and "sight_multiplier" in bm:
		mult = bm.sight_multiplier
	return player_ref.global_position.distance_to(global_position) <= sight_range * mult

func _fire_bouncing_snowball() -> void:
	if snowball_scene == null:
		_dbg("ОШИБКА: snowball_scene не назначен в Инспекторе!")
		return

	_set_wind_gust_visible(true)
	_play_anim("shoot")
	var spawn_pos: Vector2 = shoot_point.global_position if shoot_point else global_position
	var dir_x: float = _get_facing_x()
	var vx: float = dir_x * throw_speed

	if aim_at_player_x and player_ref != null and is_instance_valid(player_ref):
		var dx: float = player_ref.global_position.x - spawn_pos.x
		if abs(dx) > 12.0:
			var flight_time: float = clamp(abs(dx) / throw_speed, 0.35, 1.4)
			vx = dx / flight_time

	var impulse: Vector2 = Vector2(vx, arc_lift)
	var ball := snowball_scene.instantiate() as Node2D
	get_parent().add_child(ball)
	ball.global_position = spawn_pos

	if "from_enemy" in ball:
		ball.from_enemy = true
	if "max_bounces" in ball:
		ball.max_bounces = king_snowball_bounces

	if ball.has_method("setup_impulse"):
		ball.setup_impulse(impulse)
	elif ball is RigidBody2D:
		(ball as RigidBody2D).apply_central_impulse(impulse)

	_dbg("Выстрел снежком (отскоков: %d) | impulse=(%.1f, %.1f)" % [king_snowball_bounces, impulse.x, impulse.y])

func _play_anim(anim_name: String) -> void:
	if anim_sprite == null or anim_sprite.sprite_frames == null:
		return
	var sf: SpriteFrames = anim_sprite.sprite_frames
	var chosen: String = anim_name
	if not sf.has_animation(chosen):
		if anim_name == "cast" and sf.has_animation("shoot"):
			chosen = "shoot"
		elif anim_name == "cast" and sf.has_animation("aim"):
			chosen = "aim"
		else:
			return
	if anim_sprite.animation != chosen or not anim_sprite.is_playing():
		anim_sprite.play(chosen)

func take_damage(amount: int = 1) -> void:
	if state == State.DEAD:
		return
	hp = max(hp - amount, 0)
	_dbg("Король получил урон (-%d)! HP: %d/%d" % [amount, hp, max_hp])

	if visual:
		visual.modulate = Color(1.0, 0.4, 0.4)
		var tw := create_tween()
		tw.tween_property(visual, "modulate", Color.WHITE, 0.15)

	if hp <= 0:
		state = State.DEAD
		if wind_gust_node:
			wind_gust_node.visible = false
		_dbg("Крысиный король побеждён!")
		boss_defeated.emit()
		queue_free()

func _dbg(msg: String) -> void:
	if debug_logs:
		print("[RatKing] %s" % msg)
