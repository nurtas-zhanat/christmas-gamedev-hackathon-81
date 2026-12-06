extends CharacterBody2D

# Состояния: Спит/Ждёт, Целится, Стреляет
enum State { IDLE, AIMING, SHOOTING, DEAD }

@export var sight_range: float = 460.0 # Дальность видимости
@export var aim_duration: float = 1.0   # Время прицеливания перед выстрелом
@export var fire_cooldown: float = 2.5  # Пауза между выстрелами
@export var snowball_scene: PackedScene # Сцена снежка, который кидает мышь
@export var look_dir: Vector2 = Vector2.LEFT # Направление взгляда по умолчанию (в инспекторе)

var state: State = State.IDLE
var player_ref: Node2D = null
var aim_timer: float = 0.0
var cooldown_timer: float = 0.0

@onready var visual: CanvasItem = $Visuals # Условный узел спрайта/ColorRect
@onready var shoot_point: Marker2D = $ShootPoint # Точка, откуда вылетает снежок

func _ready() -> void:
	add_to_group("enemies")
	# Поворачиваем спрайт в начальное направление
	if look_dir.x != 0 and visual:
		visual.scale.x = sign(look_dir.x)
	# Убедимся, что гравитация на мышь не действует (она статист)
	# или если действует, то она стоит на полу.
	# Если она висит в воздухе, уберите CharacterBody2D и используйте StaticBody2D

func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		return

	if player_ref == null or not is_instance_valid(player_ref):
		player_ref = get_tree().get_first_node_in_group("player") as Node2D

	# Логика таймеров
	if aim_timer > 0.0:
		aim_timer -= delta
		if aim_timer <= 0.0:
			_fire_snowball()
			state = State.IDLE # После выстрела возвращаемся в режим ожидания
			cooldown_timer = fire_cooldown

	if cooldown_timer > 0.0:
		cooldown_timer -= delta

	# Логика обнаружения
	var sees_player: bool = _can_see_player()

	if sees_player and state == State.IDLE and cooldown_timer <= 0.0:
		state = State.AIMING
		aim_timer = aim_duration
		_dbg("Заметил игрока! Прицеливание...")

	elif not sees_player and state == State.AIMING:
		state = State.IDLE
		aim_timer = 0.0
		_dbg("Игрок потерян, прицел сброшен")

func _can_see_player() -> bool:
	if player_ref == null:
		return false

	# В сугробе мышь не видит игрока (стелс-условие)
	if "is_hiding" in player_ref and player_ref.is_hiding:
		return false

	var to_player: Vector2 = player_ref.global_position - global_position
	var dist: float = to_player.length()
	if dist > sight_range:
		return false

	# Проверяем направление взгляда. Мышь смотрит только в одну сторону (Left или Right)
	# или в ту сторону, куда повернут её спрайт.
	var current_dir = Vector2(sign(visual.scale.x), 0)
	if sign(to_player.x) != current_dir.x:
		return false

	# RayCast2D можно оставить, чтобы мышь не стреляла сквозь стены,
	# но для ускорения хакатона можно разрешить — это добавит хаоса.
	# Если нужен RayCast, добавьте его и проверьте здесь.

	return true

func _fire_snowball() -> void:
	if snowball_scene == null:
		return
	_dbg("ВЫСТРЕЛ!")
	var ball := snowball_scene.instantiate() as Node2D # Это может быть RigidBody2D или Area2D
	get_parent().add_child(ball)

	var current_dir = Vector2(sign(visual.scale.x), 0)
	ball.global_position = shoot_point.global_position

	# Задаем скорость снежку мыши (летит по прямой или по дуге)
	if ball.has_method("setup_impulse"):
		ball.setup_impulse(current_dir * 450.0) # Кастомный метод в снежке
	elif ball.has_method("set_velocity"):
		ball.set_velocity(current_dir * 450.0) # Или Area2D с движением

func investigate_noise(noise_pos: Vector2) -> void:
	# Стреляющие мыши не ходят на шум, но могут развернуться
	var to_noise: Vector2 = noise_pos - global_position
	if visual:
		visual.scale.x = sign(to_noise.x)

func take_damage() -> void:
	state = State.DEAD
	_dbg("Уничтожен!")
	queue_free()

func _on_hitbox_body_entered(body: Node2D) -> void:
	# Hitbox мыши нужен, чтобы игрок мог её ударить саблей,
	# или если мышь стоит на пути игрока (как препятствие).
	# Урон игроку от касания можно оставить или убрать,
	# т.к. теперь мышь — стрелок.
	if body.is_in_group("player") and not ("is_hiding" in body and body.is_hiding):
		if body.has_method("take_damage"):
			var push_dir: int = 1 if body.global_position.x >= global_position.x else -1
			body.take_damage(1, push_dir)

func _dbg(msg: String) -> void:
	# Используем имя ноды для дебага, если включено
	if get_parent().get_node_or_null("Player") and get_parent().get_node("Player").debug_logs:
		print("[%s] %s" % [name, msg])
