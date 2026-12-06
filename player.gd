extends CharacterBody2D

@export var base_speed: float = 240.0
@export var boost_speed: float = 380.0
@export var jump_velocity: float = -460.0
@export var attack_duration: float = 0.18
@export var max_hp: int = 5
@export var invuln_duration: float = 1.0
@export var enemy_collision_layer: int = 3

@export var cold_per_second: float = 12.0
@export var snowball_scene: PackedScene
@export var throw_cooldown: float = 0.5
@export var still_speed_threshold: float = 12.0
@export var throw_lock_duration: float = 0.25
@export var player_collision_layer: int = 2

@export_group("Aim Zoom")
@export var normal_zoom: float = 1.0
@export var aim_zoom: float = 1.35
@export var zoom_lerp_speed: float = 10.0

@export_group("Debug")
@export var debug_logs: bool = true

var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")
var facing_dir: int = 1
var hp: int = 5
var cold: float = 0.0
var in_warm_zone: bool = false
var can_hide: bool = false
var is_hiding: bool = false
var is_aiming: bool = false
var is_attacking: bool = false
var attack_timer: float = 0.0
var boost_timer: float = 0.0
var invuln_timer: float = 0.0
var throw_timer: float = 0.0
var throw_lock_timer: float = 0.0

@onready var visual: CanvasItem = $ColorRect
@onready var camera: Camera2D = get_node_or_null("Camera2D")

func _ready() -> void:
	hp = max_hp
	add_to_group("player")
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 8.0
	_set_enemy_collision_enabled(true)
	if camera:
		camera.zoom = Vector2(normal_zoom, normal_zoom)
	_dbg("Ready | HP=%d, speed=%.1f, jump=%.1f, enemy_layer=%d" % [hp, base_speed, jump_velocity, enemy_collision_layer])

func _physics_process(delta: float) -> void:
	if boost_timer > 0.0:
		boost_timer -= delta
		if boost_timer <= 0.0:
			_dbg("Эффект конфеты закончился")

	if invuln_timer > 0.0:
		invuln_timer -= delta
		if invuln_timer <= 0.0:
			_dbg("Неуязвимость закончилась")

	if throw_timer > 0.0:
		throw_timer -= delta
	if throw_lock_timer > 0.0:
		throw_lock_timer -= delta

	# Шкала холода: не растёт в зонах тепла и под эффектом конфеты
	var prev_cold_bucket: int = int(cold / 25.0)
	if in_warm_zone or boost_timer > 0.0:
		cold = max(cold - cold_per_second * 4.0 * delta, 0.0)
	else:
		cold = min(cold + cold_per_second * delta, 100.0)
		if cold >= 100.0:
			cold = 0.0
			_dbg("Холод достиг 100! Урон от холода")
			take_damage(1, -facing_dir)

	var curr_cold_bucket: int = int(cold / 25.0)
	if curr_cold_bucket != prev_cold_bucket:
		_dbg("Холод: %.1f%% | warm=%s | boost=%.1fs" % [cold, str(in_warm_zone), max(boost_timer, 0.0)])

	# Таймер удара саблей
	if is_attacking:
		attack_timer -= delta
		if attack_timer <= 0.0:
			is_attacking = false
			_set_sword_hitbox(false)

	# Гравитация
	if not is_on_floor():
		velocity.y += gravity * delta

	# Прыжок
	if Input.is_action_just_pressed("jump") and is_on_floor():
		_set_hiding(false)
		is_aiming = false
		throw_lock_timer = 0.0
		velocity.y = jump_velocity
		_dbg("Прыжок | pos=(%.1f, %.1f)" % [global_position.x, global_position.y])

	# Горизонтальное движение (заблокировано при прятках, прицеливании и замахе броска)
	var current_speed: float = boost_speed if boost_timer > 0.0 else base_speed
	var direction: float = 0.0
	if not is_hiding and not is_aiming and throw_lock_timer <= 0.0:
		direction = Input.get_axis("move_left", "move_right")

	if direction != 0.0:
		velocity.x = direction * current_speed
		facing_dir = 1 if direction > 0.0 else -1
		if visual:
			visual.scale.x = facing_dir
	else:
		velocity.x = move_toward(velocity.x, 0.0, current_speed * 0.25)

	# Удар саблей
	if Input.is_action_just_pressed("attack") and not is_attacking and not is_hiding and not is_aiming:
		_start_attack()

	# Прицеливание на зажатии кнопки снежка и бросок при отпускании (только с места)
	var holding_throw: bool = Input.is_action_pressed("throw_snowball")
	var released_throw: bool = Input.is_action_just_released("throw_snowball")

	if holding_throw:
		if not is_aiming:
			if _can_enter_aim():
				is_aiming = true
				velocity.x = 0.0
				_dbg("Начал прицеливание (кнопка зажата)")
			elif Input.is_action_just_pressed("throw_snowball"):
				_dbg("Нельзя прицелиться: on_floor=%s, speed=%.1f, hiding=%s, cd=%.2f" % [
					str(is_on_floor()), abs(velocity.x), str(is_hiding), throw_timer
				])
		if is_aiming:
			_update_aim_facing()
	else:
		if is_aiming:
			is_aiming = false
			_dbg("Отпустил прицеливание")

	if released_throw:
		if _can_throw_snowball():
			_throw_snowball()
		else:
			_dbg("Бросок отменён: on_floor=%s, speed=%.1f, hiding=%s, cd=%.2f" % [
				str(is_on_floor()), abs(velocity.x), str(is_hiding), throw_timer
			])

	# Плавный зум камеры при прицеливании
	_update_camera_zoom(delta)

	# Прятки в сугробе
	if can_hide and Input.is_action_pressed("hide") and is_on_floor() and abs(velocity.x) < still_speed_threshold:
		_set_hiding(true)
	elif not can_hide or Input.is_action_just_released("hide") or abs(velocity.x) > still_speed_threshold:
		_set_hiding(false)

	# Временный визуальный отклик состояний
	if visual:
		if is_hiding:
			visual.modulate = Color(1.0, 1.0, 1.0, 0.35)
		elif invuln_timer > 0.0:
			var a: float = 0.45 if int(invuln_timer * 16.0) % 2 == 0 else 1.0
			visual.modulate = Color(1.0, 1.0, 1.0, a)
		elif is_aiming:
			visual.modulate = Color(0.75, 0.92, 1.0, 1.0)
		elif boost_timer > 0.0:
			visual.modulate = Color(1.0, 0.85, 0.3, 1.0)
		else:
			visual.modulate = Color(1.0, 1.0, 1.0, 1.0)

	move_and_slide()

func _set_hiding(value: bool) -> void:
	if is_hiding == value:
		return
	is_hiding = value
	_set_enemy_collision_enabled(not is_hiding)
	if is_hiding:
		is_aiming = false
		_dbg("Спрятался в сугробе (коллизия с врагами выключена)")
	else:
		_dbg("Вышел из сугроба (коллизия с врагами включена)")

func _set_enemy_collision_enabled(enabled: bool) -> void:
	if enemy_collision_layer >= 1 and enemy_collision_layer <= 32:
		set_collision_mask_value(enemy_collision_layer, enabled)

	if player_collision_layer >= 1 and player_collision_layer <= 32:
		for enemy in get_tree().get_nodes_in_group("enemies"):
			if enemy is CollisionObject2D:
				(enemy as CollisionObject2D).set_collision_mask_value(player_collision_layer, enabled)

func _update_camera_zoom(delta: float) -> void:
	if camera == null:
		return
	var target_z: float = aim_zoom if is_aiming else normal_zoom
	var current_z: float = camera.zoom.x
	var next_z: float = lerp(current_z, target_z, clamp(zoom_lerp_speed * delta, 0.0, 1.0))
	camera.zoom = Vector2(next_z, next_z)

func _update_aim_facing() -> void:
	var aim_dir: Vector2 = get_global_mouse_position() - global_position
	if abs(aim_dir.x) > 6.0:
		facing_dir = 1 if aim_dir.x > 0.0 else -1
		if visual:
			visual.scale.x = facing_dir

func _can_enter_aim() -> bool:
	if snowball_scene == null:
		_dbg("ОШИБКА: snowball_scene не назначен в Инспекторе!")
		return false
	if throw_timer > 0.0 or throw_lock_timer > 0.0:
		return false
	if is_hiding or not is_on_floor():
		return false
	if abs(velocity.x) > still_speed_threshold:
		return false
	return true

func _can_throw_snowball() -> bool:
	return _can_enter_aim()

func _throw_snowball() -> void:
	throw_timer = throw_cooldown
	throw_lock_timer = throw_lock_duration
	is_aiming = false
	velocity.x = 0.0

	var aim_pos: Vector2 = get_global_mouse_position()
	var aim_dir: Vector2 = (aim_pos - global_position).normalized()
	if aim_dir.length_squared() < 0.001:
		aim_dir = Vector2(facing_dir, -0.2).normalized()

	if abs(aim_dir.x) > 0.05:
		facing_dir = 1 if aim_dir.x > 0.0 else -1
		if visual:
			visual.scale.x = facing_dir

	var ball := snowball_scene.instantiate() as RigidBody2D
	get_parent().add_child(ball)
	ball.global_position = global_position + aim_dir * 28.0
	var launch_velocity: Vector2 = aim_dir * 460.0 + Vector2(0.0, -90.0)
	ball.apply_central_impulse(launch_velocity)
	_dbg("Бросок снежка! aim=(%.1f, %.1f), dir=(%.2f, %.2f)" % [aim_pos.x, aim_pos.y, aim_dir.x, aim_dir.y])

func set_in_warm_zone(value: bool) -> void:
	if in_warm_zone != value:
		in_warm_zone = value
		_dbg("Зона тепла: %s" % str(in_warm_zone))

func set_can_hide(value: bool) -> void:
	can_hide = value
	if not can_hide:
		_set_hiding(false)

func collect_candy(heal_amount: int, duration: float) -> void:
	hp = min(hp + heal_amount, max_hp)
	boost_timer = duration
	cold = max(cold - 35.0, 0.0)
	_dbg("Подобрана Карагандинская конфета! HP=%d/%d, boost=%.1fs, cold=%.1f" % [hp, max_hp, boost_timer, cold])

func take_damage(amount: int = 1, knockback_dir: int = 0) -> void:
	if is_hiding:
		_dbg("Урон проигнорирован: игрок в сугробе")
		return
	if invuln_timer > 0.0:
		_dbg("Урон проигнорирован: неуязвимость (%.2fs)" % invuln_timer)
		return
	if hp <= 0:
		return

	hp = max(hp - amount, 0)
	invuln_timer = invuln_duration

	if knockback_dir != 0:
		velocity.x = knockback_dir * 220.0
		velocity.y = -180.0

	_dbg("Получен урон: -%d | HP=%d/%d | invuln=%.1fs" % [amount, hp, max_hp, invuln_duration])

	if hp <= 0:
		_die()

func _die() -> void:
	_dbg("HP=0 -> поражение")
	if Engine.has_singleton("GameState") or get_node_or_null("/root/GameState"):
		get_node("/root/GameState").finish_game(false)
	else:
		get_tree().reload_current_scene()

func _start_attack() -> void:
	is_attacking = true
	attack_timer = attack_duration
	_set_sword_hitbox(true)
	_dbg("Удар саблей! dir=%d" % facing_dir)

func _set_sword_hitbox(active: bool) -> void:
	var hitbox := get_node_or_null("SwordHitbox") as Area2D
	if not hitbox:
		return
	hitbox.monitoring = active
	hitbox.position.x = abs(hitbox.position.x) * facing_dir
	if active:
		for body in hitbox.get_overlapping_bodies():
			if body.is_in_group("enemies") and body.has_method("take_damage"):
				_dbg("Сабля попала по врагу: %s" % body.name)
				body.take_damage()

func _dbg(msg: String) -> void:
	if debug_logs:
		print("[PLAYER] %s" % msg)
