extends CanvasLayer

@export var hp_icon_texture: Texture2D

@export_group("Marie Sequence")
@export var auto_start_marie_hints: bool = true
@export var marie_hint_interval: float = 10.0
@export var marie_hint_duration: float = 6.0
@export var marie_hints: PackedStringArray = ["HINT_HIDE", "HINT_AIM", "HINT_CANDY"]

var _current_hint_key: String = ""
var _current_phase: int = 0
var _current_wind_dir: int = 1
var _wind_tween: Tween

var _sequence_running: bool = false
var _sequence_token: int = 0
var _hide_timer_token: int = 0

func _ready() -> void:
	add_to_group("hud")

	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_signal("stats_changed"):
		player.stats_changed.connect(_on_player_stats_changed)
		_on_player_stats_changed(player.hp, player.max_hp, player.freeze_meter, player.gears_collected)

	var bm := get_node_or_null("/root/BlizzardManager")
	if bm and bm.has_signal("phase_changed"):
		bm.phase_changed.connect(_on_blizzard_phase_changed)
		_on_blizzard_phase_changed(bm.phase, bm.wind_dir)
	else:
		_update_wind_text()

	var btn_ru := _find_node("BtnRU") as BaseButton
	var btn_kz := _find_node("BtnKZ") as BaseButton
	var btn_en := _find_node("BtnEN") as BaseButton
	if btn_ru:
		btn_ru.pressed.connect(func() -> void: set_game_locale("ru"))
	if btn_kz:
		btn_kz.pressed.connect(func() -> void: set_game_locale("kk"))
	if btn_en:
		btn_en.pressed.connect(func() -> void: set_game_locale("en"))

	var marie_panel := _get_marie_panel()
	if marie_panel:
		marie_panel.visible = false

	if player and has_node("AimJoystick"):
		var joy := $AimJoystick
		if joy.has_signal("aim_started") and player.has_method("on_joy_aim_started"):
			joy.aim_started.connect(player.on_joy_aim_started)
		if joy.has_signal("aim_updated") and player.has_method("on_joy_aim_updated"):
			joy.aim_updated.connect(player.on_joy_aim_updated)
		if joy.has_signal("aim_released") and player.has_method("on_joy_aim_released"):
			joy.aim_released.connect(player.on_joy_aim_released)
		if joy.has_signal("aim_canceled") and player.has_method("on_joy_aim_canceled"):
			joy.aim_canceled.connect(player.on_joy_aim_canceled)

	if auto_start_marie_hints:
		start_marie_sequence()

func _find_node(node_name: String) -> Node:
	return find_child(node_name, true, false)

func _get_hp_box() -> HBoxContainer:
	return _find_node("HPBox") as HBoxContainer

func _get_freeze_bar() -> Range:
	return _find_node("FreezeBar") as Range

func _get_gear_label() -> Label:
	return _find_node("GearLabel") as Label

func _get_wind_label() -> Label:
	var lbl := _find_node("WindLabel") as Label
	if lbl:
		return lbl
	return _find_node("Label") as Label

func _get_marie_panel() -> CanvasItem:
	var panel := _find_node("PanelContainer2") as CanvasItem
	if panel:
		return panel
	return _find_node("MarieText") as CanvasItem

func _get_marie_text() -> Label:
	return _find_node("MarieText") as Label

func _on_player_stats_changed(hp: int, max_hp: int, freeze: float, gears: int) -> void:
	var hp_box := _get_hp_box()
	if hp_box:
		_rebuild_hp_icons(hp_box, hp, max_hp)

	var freeze_bar := _get_freeze_bar()
	if freeze_bar:
		freeze_bar.value = freeze
		freeze_bar.visible = freeze > 1.0

	var gear_label := _get_gear_label()
	if gear_label:
		gear_label.text = "x %d" % gears

func _rebuild_hp_icons(hp_box: HBoxContainer, hp: int, max_hp: int) -> void:
	if hp_icon_texture == null:
		return

	while hp_box.get_child_count() < max_hp:
		var icon := TextureRect.new()
		icon.texture = hp_icon_texture
		icon.custom_minimum_size = Vector2(40, 40)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		hp_box.add_child(icon)

	for i in range(hp_box.get_child_count()):
		var item := hp_box.get_child(i) as CanvasItem
		if item:
			item.visible = i < max_hp
			item.modulate = Color.WHITE if i < hp else Color(0.25, 0.25, 0.25, 0.5)

func _on_blizzard_phase_changed(phase: int, wind_dir: int) -> void:
	_current_phase = phase
	_current_wind_dir = wind_dir
	_update_wind_text()

func _update_wind_text() -> void:
	var wind_label := _get_wind_label()
	if wind_label == null:
		return
	if _wind_tween and _wind_tween.is_running():
		_wind_tween.kill()
	wind_label.modulate.a = 1.0

	if _current_phase == 0:
		wind_label.text = tr("WIND_CALM")
		wind_label.modulate = Color(0.9, 0.95, 1.0)
	elif _current_phase == 1:
		wind_label.text = tr("WIND_WARN_R" if _current_wind_dir > 0 else "WIND_WARN_L")
		wind_label.modulate = Color(1.0, 0.85, 0.3)
		_wind_tween = create_tween().set_loops()
		_wind_tween.tween_property(wind_label, "modulate:a", 0.35, 0.3)
		_wind_tween.tween_property(wind_label, "modulate:a", 1.0, 0.3)
	elif _current_phase == 2:
		wind_label.text = tr("WIND_ACT_R" if _current_wind_dir > 0 else "WIND_ACT_L")
		wind_label.modulate = Color(0.55, 0.88, 1.0)

func start_marie_sequence(keys: PackedStringArray = PackedStringArray(), interval_sec: float = -1.0) -> void:
	var list: PackedStringArray = keys if keys.size() > 0 else marie_hints
	if list.is_empty():
		return
	var step_delay: float = interval_sec if interval_sec > 0.0 else marie_hint_interval

	_sequence_token += 1
	var my_token: int = _sequence_token
	_sequence_running = true
	_run_marie_step(list, 0, step_delay, my_token)

func stop_marie_sequence() -> void:
	_sequence_token += 1
	_sequence_running = false

func _run_marie_step(list: PackedStringArray, idx: int, step_delay: float, my_token: int) -> void:
	if my_token != _sequence_token or not is_inside_tree():
		return
	if idx >= list.size():
		_sequence_running = false
		return

	var key: String = list[idx]
	show_marie_hint(key, marie_hint_duration)

	if idx + 1 < list.size():
		var timer := get_tree().create_timer(step_delay)
		timer.timeout.connect(
			func() -> void:
				_run_marie_step(list, idx + 1, step_delay, my_token)
		)
	else:
		_sequence_running = false

func show_marie_hint(translation_key: String, duration: float = 6.0) -> void:
	_current_hint_key = translation_key
	var marie_panel := _get_marie_panel()
	var marie_text := _get_marie_text()

	if marie_text:
		marie_text.text = tr(translation_key)
	if marie_panel:
		marie_panel.visible = true

	_hide_timer_token += 1
	var my_hide_token: int = _hide_timer_token
	if duration > 0.0:
		get_tree().create_timer(duration).timeout.connect(
			func() -> void:
				if my_hide_token == _hide_timer_token and _current_hint_key == translation_key and marie_panel:
					marie_panel.visible = false
		)

func set_game_locale(locale_code: String) -> void:
	TranslationServer.set_locale(locale_code)
	_update_wind_text()
	var marie_panel := _get_marie_panel()
	var marie_text := _get_marie_text()
	if marie_panel and marie_panel.visible and _current_hint_key != "" and marie_text:
		marie_text.text = tr(_current_hint_key)
