extends Node

enum Phase { CALM, WARNING, ACTIVE }

signal phase_changed(new_phase: Phase, wind_dir: int)
signal wind_updated(current_wind_force: float)

@export var calm_duration: float = 20.0
@export var warning_duration: float = 3.0
@export var active_duration: float = 7.0
@export var base_wind_speed: float = 130.0

var phase: Phase = Phase.CALM
var wind_dir: int = 1 
var current_wind_force: float = 0.0
var sight_multiplier: float = 1.0 

var _timer: float = 20.0

func _ready() -> void:
	_enter_calm()

func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		match phase:
			Phase.CALM:
				_enter_warning()
			Phase.WARNING:
				_enter_active()
			Phase.ACTIVE:
				_enter_calm()

func _enter_calm() -> void:
	phase = Phase.CALM
	_timer = calm_duration
	current_wind_force = 0.0
	sight_multiplier = 1.0
	phase_changed.emit(phase, wind_dir)
	wind_updated.emit(current_wind_force)

func _enter_warning() -> void:
	phase = Phase.WARNING
	_timer = warning_duration
	wind_dir = 1 if randf() > 0.5 else -1
	phase_changed.emit(phase, wind_dir)

func _enter_active() -> void:
	phase = Phase.ACTIVE
	_timer = active_duration
	current_wind_force = wind_dir * base_wind_speed
	sight_multiplier = 0.4
	phase_changed.emit(phase, wind_dir)
	wind_updated.emit(current_wind_force)
	_fade_all_footprints()

func _fade_all_footprints() -> void:
	for fp in get_tree().get_nodes_in_group("footprints"):
		if fp.has_method("fade_out"):
			fp.fade_out()
