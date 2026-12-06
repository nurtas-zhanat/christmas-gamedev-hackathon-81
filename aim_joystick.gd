extends Control

signal aim_started
signal aim_updated(dir: Vector2)
signal aim_released(dir: Vector2)
signal aim_canceled

@export var max_radius: float = 75.0
@export var deadzone: float = 0.22 # Если вернуть палец в центр (< 22%), выстрел отменяется

@onready var base: Control = $Base
@onready var knob: Control = $Knob

var _touch_idx: int = -1
var _current_vec: Vector2 = Vector2.ZERO

func _ready() -> void:
	_reset_knob()

func _gui_input(event: InputEvent) -> void:
	# 1. Нажатие пальцем (или ЛКМ при включённом Emulate Touch From Mouse)
	if event is InputEventScreenTouch:
		if event.pressed and _touch_idx == -1:
			_touch_idx = event.index
			_update_stick(event.position)
			aim_started.emit()
			accept_event()
		elif not event.pressed and event.index == _touch_idx:
			_finish_aim()
			accept_event()

	# 2. Перетаскивание пальца
	elif event is InputEventScreenDrag and event.index == _touch_idx:
		_update_stick(event.position)
		accept_event()

func _update_stick(local_pos: Vector2) -> void:
	var center: Vector2 = size * 0.5
	var offset: Vector2 = local_pos - center
	var clamped: Vector2 = offset.limit_length(max_radius)

	if knob:
		knob.position = center + clamped - knob.size * 0.5

	_current_vec = clamped / max_radius # Длина от 0.0 до 1.0
	if _current_vec.length() >= deadzone:
		aim_updated.emit(_current_vec.normalized())

func _finish_aim() -> void:
	var final_vec: Vector2 = _current_vec
	_touch_idx = -1
	_current_vec = Vector2.ZERO
	_reset_knob()

	if final_vec.length() >= deadzone:
		aim_released.emit(final_vec.normalized())
	else:
		aim_canceled.emit()

func _reset_knob() -> void:
	if knob:
		knob.position = (size - knob.size) * 0.5
