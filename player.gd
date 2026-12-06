extends CharacterBody2D

signal stats_changed(hp: int, max_hp: int, freeze: float, gears: int)

@export_group("Movement & Dash")
@export var base_speed: float = 260.0
@export var boost_speed: float = 380.0
@export var jump_velocity: float = -480.0
@export var dash_speed: float = 560.0
@export var dash_duration: float = 0.18
@export var dash_cooldown: float = 0.7

@export_group("Combat & Aiming")
@export var max_hp: int = 5
@export var invuln_duration: float = 1.0
@export var attack_duration: float = 0.22
@export var snowball_scene: PackedScene
@export var throw_cooldown: float = 0.5
@export var throw_lock_duration: float = 0.25
@export var still_speed_threshold: float = 12.0

@export_group("Aim Zoom")
@export var normal_zoom: float = 1.0
@export var aim_zoom: float = 1.35
@export var zoom_lerp_speed: float = 10.0

@export_group("Stealth & Layers")
@export var one_way_layer_bit: int = 4
@export var enemy_layer_bit: int = 3
@export var freeze_fill_time: float = 6.0
@export var debug_logs: bool = true

var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")
var hp: int = 5
var gears_collected: int = 0
var facing_dir: int = 1

# Флаги пряток (оба имени синхронизированы для совместимости со всеми врагами)
var can_hide: bool = false
var is_hidden: bool = false
var is_hiding: bool = false
var freeze_meter: float = 0.0
var freeze_lockout_timer: float = 0.0 # Чтобы после выпрыгивания от холода не прятался обратно в тот же кадр
var overlapping_drifts: Array[Node] = []
var active_snowdrift: Node = null

var is_aiming: bool = false
var is_dashing: bool = false
var dash_timer: float = 0.0
var dash_cd_timer: float = 0.0

var is_attacking: bool = false
var attack_timer: float = 0.0
var throw_timer: float = 0.0
var throw_lock_timer: float = 0.0
var throw_anim_timer: float = 0.0
var invuln_timer: float = 0.0
var boost_timer: float = 0.0

var joy_aim_active: bool = false
var joy_aim_dir: Vector2 = Vector2.RIGHT

@onready var anim_sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
@onready var fallback_rect: CanvasItem = get_node_or_null("ColorRect") as CanvasItem
@onready var camera: Camera2D = get_node_or_null("Camera2D") as Camera2D
@onready var aim_line: Line2D = get_node_or_null("AimLine") as Line2D

func _ready() -> void:
	hp = max_hp
	add_to_group("player")
	if camera:
		camera.zoom = Vector2(normal_zoom, normal_zoom)
	if aim_line:
		aim_line.visible = false
	_emit_stats()

func _physics_process(delta: float) -> void:
	_tick_timers(delta)

	var down_pressed: bool = _is_hide_input_pressed()
	var move_input: float = Input.get_axis("move_left", "move_right")
	var has_snowdrift: bool = can_hide or not overlapping_drifts.is_empty()

	# 1. Прятки в сугробе по зажатию S / Вниз (сразу тормозит инерцию!)
	var wants_hide: bool = (
		has_snowdrift
		and down_pressed
		and is_on_floor()
		and not is_dashing
		and not is_aiming
		and freeze_lockout_timer <= 0.0
	)

	if wants_hide and not is_hidden:
		velocity.x = 0.0
		_set_hidden_state(true)
	elif not wants_hide and is_hidden:
		_set_hidden_state(false)

	# Шкала замерзания в сугробе (0 -> 100 за 6 секунд)
	var prev_freeze: float = freeze_meter
	if is_hidden:
		freeze_meter = min(freeze_meter + (100.0 / freeze_fill_time) * delta, 100.0)
		if freeze_meter >= 100.0:
			_dbg("Замёрз в сугробе на 100%! Выпрыгиваем!")
			freeze_lockout_timer = 0.45
			_set_hidden_state(false)
			velocity.y = jump_velocity * 0.75
	else:
		freeze_meter = max(freeze_meter - 35.0 * delta, 0.0)

	if abs(freeze_meter - prev_freeze) > 0.05:
		_emit_stats()

	# 2. Гравитация
	if not is_on_floor() and not is_dashing:
		velocity.y += gravity * delta
		if is_aiming:
			is_aiming = false
			joy_aim_active = false

	# 3. Прыжок ИЛИ спрыгивание вниз с односторонней полки (S + Прыжок, когда рядом нет сугроба)
	if Input.is_action_just_pressed("jump") and is_on_floor() and not is_dashing:
		if down_pressed and not has_snowdrift:
			_drop_through_platform()
		else:
			_set_hidden_state(false)
			is_aiming = false
			joy_aim_active = false
			throw_lock_timer = 0.0
			velocity.y = jump_velocity

	# 4. Рывок (Dash) — только если есть такой экшен в Input Map
	if InputMap.has_action("dash") and Input.is_action_just_pressed("dash"):
		if dash_cd_timer <= 0.0 and not is_hidden and not is_dashing and not is_aiming:
			is_dashing = true
			dash_timer = dash_duration
			dash_cd_timer = dash_cooldown
			velocity.y = 0.0

	# 5. Прицеливание с места и бросок снежка
	_handle_aim_and_throw()

	# 6. Горизонтальное движение (заблокировано при прятках, прицеливании и замахе броска)
	var wind: float = 0.0
	var bm := get_node_or_null("/root/BlizzardManager")
	if bm and not is_hidden:
		wind = bm.current_wind_force

	if is_dashing:
		velocity.x = facing_dir * dash_speed + wind * 0.5
	elif is_hidden or is_aiming or throw_lock_timer > 0.0:
		velocity.x = 0.0
	else:
		var move_speed: float = boost_speed if boost_timer > 0.0 else base_speed
		if move_input != 0.0:
			facing_dir = 1 if move_input > 0.0 else -1
			velocity.x = move_input * move_speed + wind
		else:
			var target_x: float = wind if not is_on_floor() else 0.0
			velocity.x = move_toward(velocity.x, target_x, move_speed * 0.3)

	# 7. Удар саблей
	if InputMap.has_action("attack") and Input.is_action_just_pressed("attack"):
		if not is_attacking and not is_hidden and not is_dashing and not is_aiming:
			_start_sword_attack()

	_update_camera_zoom(delta)
	_update_aim_line()
	_update_visuals()
	move_and_slide()

func _is_hide_input_pressed() -> bool:
	# Работает и через экшен "hide" (включая тач-кнопку), и напрямую по клавишам S / Down!
	if InputMap.has_action("hide") and Input.is_action_pressed("hide"):
		return true
	if InputMap.has_action("ui_down") and Input.is_action_pressed("ui_down"):
		return true
	return Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)

func _handle_aim_and_throw() -> void:
	if joy_aim_active:
		if not _can_start_aim():
			joy_aim_active = false
			is_aiming = false
		else:
			is_aiming = true
			velocity.x = 0.0
			if abs(joy_aim_dir.x) > 0.08:
				facing_dir = 1 if joy_aim_dir.x > 0.0 else -1
		return

	if not InputMap.has_action("throw_snowball"):
		return

	if is_aiming:
		if Input.is_action_pressed("throw_snowball"):
			if not is_on_floor() or is_hidden or is_dashing:
				is_aiming = false
			else:
				velocity.x = 0.0
				_update_aim_facing()
		else:
			is_aiming = false
			if is_on_floor() and not is_hidden and snowball_scene != null:
				var mouse_dir: Vector2 = (get_global_mouse_position() - global_position).normalized()
				_throw_snowball(mouse_dir)
	else:
		if Input.is_action_pressed("throw_snowball") and _can_start_aim():
			is_aiming = true
			velocity.x = 0.0
			_update_aim_facing()

func _can_start_aim() -> bool:
	if snowball_scene == null:
		return false
	if throw_timer > 0.0 or throw_lock_timer > 0.0:
		return false
	if is_hidden or is_dashing or is_attacking or not is_on_floor():
		return false
	return true

func _tick_timers(delta: float) -> void:
	if invuln_timer > 0.0: invuln_timer -= delta
	if boost_timer > 0.0: boost_timer -= delta
	if throw_timer > 0.0: throw_timer -= delta
	if throw_lock_timer > 0.0: throw_lock_timer -= delta
	if throw_anim_timer > 0.0: throw_anim_timer -= delta
	if dash_cd_timer > 0.0: dash_cd_timer -= delta
	if freeze_lockout_timer > 0.0: freeze_lockout_timer -= delta
	if is_dashing:
		dash_timer -= delta
		if dash_timer <= 0.0:
			is_dashing = false
	if is_attacking:
		attack_timer -= delta
		if attack_timer <= 0.0:
			is_attacking = false
			_set_sword_hitbox(false)

func _set_hidden_state(hidden: bool) -> void:
	if is_hidden == hidden:
		return
	is_hidden = hidden
	is_hiding = hidden

	if hidden:
		is_aiming = false
		joy_aim_active = false
		active_snowdrift = overlapping_drifts.back() if not overlapping_drifts.is_empty() else null
		_dbg("Спрятался в сугробе!")
	else:
		_dbg("Вышел из сугроба!")

	# Отключаем столкновения с врагами на время пряток
	set_collision_mask_value(enemy_layer_bit, not hidden)
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy is CollisionObject2D:
			(enemy as CollisionObject2D).set_collision_mask_value(2, not hidden)

	# Проверяем, есть ли у сугроба отдельная картинка со шляпой игрока (tex_hidden)
	var drift_has_hidden_art: bool = false
	var target_drift: Node = active_snowdrift
	if target_drift and target_drift.has_method("set_occupied"):
		target_drift.set_occupied(hidden)
		if "tex_hidden" in target_drift and target_drift.tex_hidden != null:
			drift_has_hidden_art = true

	if not hidden:
		active_snowdrift = null

	# Если у сугроба есть свой спрайт пряток — полностью скрываем игрока; иначе делаем полупрозрачным, чтобы было видно!
	if anim_sprite:
		if hidden and drift_has_hidden_art:
			anim_sprite.visible = false
		else:
			anim_sprite.visible = true

	if fallback_rect:
		fallback_rect.visible = not (hidden and drift_has_hidden_art)
		fallback_rect.modulate.a = 0.35 if hidden else 1.0

func register_snowdrift(drift: Node) -> void:
	if not overlapping_drifts.has(drift):
		overlapping_drifts.append(drift)
	can_hide = true
	_dbg("Вошёл в зону сугроба: %s" % drift.name)

func unregister_snowdrift(drift: Node) -> void:
	overlapping_drifts.erase(drift)
	can_hide = not overlapping_drifts.is_empty()
	if overlapping_drifts.is_empty() and is_hidden:
		_set_hidden_state(false)
	_dbg("Покинул зону сугроба: %s" % drift.name)

# Обратная совместимость на случай старого скрипта сугроба
func set_can_hide(value: bool) -> void:
	can_hide = value
	if not can_hide and overlapping_drifts.is_empty() and is_hidden:
		_set_hidden_state(false)

func _update_aim_facing() -> void:
	var aim_dir: Vector2 = get_global_mouse_position() - global_position
	if abs(aim_dir.x) > 6.0:
		facing_dir = 1 if aim_dir.x > 0.0 else -1

func _update_camera_zoom(delta: float) -> void:
	if camera == null:
		return
	var target_z: float = aim_zoom if is_aiming else normal_zoom
	var next_z: float = lerp(camera.zoom.x, target_z, clamp(zoom_lerp_speed * delta, 0.0, 1.0))
	camera.zoom = Vector2(next_z, next_z)

func _update_aim_line() -> void:
	if aim_line == null:
		return
	aim_line.visible = is_aiming
	if is_aiming:
		var dir: Vector2 = joy_aim_dir if joy_aim_active else (get_global_mouse_position() - global_position).normalized()
		if dir.length_squared() < 0.01:
			dir = Vector2(facing_dir, -0.2).normalized()
		aim_line.points = PackedVector2Array([Vector2.ZERO, dir * 110.0])

func _throw_snowball(custom_dir: Vector2 = Vector2.ZERO) -> void:
	throw_timer = throw_cooldown
	throw_lock_timer = throw_lock_duration
	throw_anim_timer = 0.22
	velocity.x = 0.0

	var aim_dir: Vector2 = custom_dir
	if aim_dir.length_squared() < 0.01:
		aim_dir = (get_global_mouse_position() - global_position).normalized()
	if aim_dir.length_squared() < 0.01:
		aim_dir = Vector2(facing_dir, -0.2).normalized()

	if abs(aim_dir.x) > 0.05:
		facing_dir = 1 if aim_dir.x > 0.0 else -1

	var ball := snowball_scene.instantiate() as RigidBody2D
	get_parent().add_child(ball)
	ball.global_position = global_position + aim_dir * 36.0
	ball.apply_central_impulse(aim_dir * 480.0 + Vector2(0.0, -90.0))

func on_joy_aim_started() -> void:
	if _can_start_aim():
		joy_aim_active = true
		is_aiming = true
		velocity.x = 0.0
		joy_aim_dir = Vector2(facing_dir, -0.2).normalized()

func on_joy_aim_updated(dir: Vector2) -> void:
	joy_aim_dir = dir

func on_joy_aim_released(dir: Vector2) -> void:
	if joy_aim_active and is_on_floor() and not is_hidden and snowball_scene != null:
		is_aiming = false
		_throw_snowball(dir)
	joy_aim_active = false
	is_aiming = false

func on_joy_aim_canceled() -> void:
	joy_aim_active = false
	is_aiming = false

func _drop_through_platform() -> void:
	set_collision_mask_value(one_way_layer_bit, false)
	position.y += 2.0
	get_tree().create_timer(0.15).timeout.connect(
		func() -> void: set_collision_mask_value(one_way_layer_bit, true)
	)

func _start_sword_attack() -> void:
	is_attacking = true
	attack_timer = attack_duration
	_set_sword_hitbox(true)

func _set_sword_hitbox(active: bool) -> void:
	var hitbox := get_node_or_null("SwordHitbox") as Area2D
	if not hitbox:
		return
	hitbox.monitoring = active
	hitbox.position.x = abs(hitbox.position.x) * facing_dir
	if active:
		for body in hitbox.get_overlapping_bodies():
			if body.is_in_group("enemies") and body.has_method("take_damage"):
				body.take_damage()

func take_damage(amount: int = 1, knockback_dir: int = 0) -> void:
	if is_hidden or invuln_timer > 0.0 or hp <= 0:
		return
	hp = max(hp - amount, 0)
	invuln_timer = invuln_duration
	is_aiming = false
	joy_aim_active = false
	_emit_stats()
	if knockback_dir != 0:
		velocity = Vector2(knockback_dir * 220.0, -180.0)
	if hp <= 0:
		get_tree().reload_current_scene()

func collect_candy(heal_amount: int, duration: float) -> void:
	hp = min(hp + heal_amount, max_hp)
	boost_timer = duration
	freeze_meter = 0.0
	_emit_stats()

func collect_gear(value: int = 1) -> void:
	gears_collected += value
	_emit_stats()

func set_in_warm_zone(_value: bool) -> void:
	if _value:
		freeze_meter = 0.0
		_emit_stats()

func _emit_stats() -> void:
	stats_changed.emit(hp, max_hp, freeze_meter, gears_collected)

func _update_visuals() -> void:
	if anim_sprite == null or anim_sprite.sprite_frames == null:
		return
	if not anim_sprite.visible:
		return

	anim_sprite.flip_h = facing_dir < 0

	if is_hidden:
		# Полупрозрачный режим пряток, если у сугроба нет отдельной текстуры tex_hidden
		anim_sprite.modulate = Color(0.8, 0.92, 1.0, 0.35)
	elif invuln_timer > 0.0:
		var a: float = 0.45 if int(invuln_timer * 16.0) % 2 == 0 else 1.0
		anim_sprite.modulate = Color(1.0, 1.0, 1.0, a)
	elif boost_timer > 0.0:
		anim_sprite.modulate = Color(1.0, 0.88, 0.4, 1.0)
	else:
		anim_sprite.modulate = Color.WHITE

	var anim: String = "idle"
	var sf: SpriteFrames = anim_sprite.sprite_frames
	if invuln_timer > 0.0 and sf.has_animation("hit"):
		anim = "hit"
	elif invuln_timer > 0.0 and sf.has_animation("damage"):
		anim = "damage"
	elif is_dashing and sf.has_animation("dash"):
		anim = "dash"
	elif is_attacking and sf.has_animation("attack"):
		anim = "attack"
	elif throw_anim_timer > 0.0 and sf.has_animation("throw"):
		anim = "throw"
	elif is_aiming and sf.has_animation("aim"):
		anim = "aim"
	elif not is_on_floor():
		anim = "jump" if velocity.y < 0.0 else "fall"
	elif abs(velocity.x) > still_speed_threshold and not is_hidden:
		anim = "run" if sf.has_animation("run") else "walk"

	if sf.has_animation(anim) and (anim_sprite.animation != anim or not anim_sprite.is_playing()):
		anim_sprite.play(anim)

func _dbg(msg: String) -> void:
	if debug_logs:
		print("[PLAYER] %s" % msg)
