class_name PauseMenu
extends CanvasLayer

signal opened()
signal closed()
signal restart_requested()
signal return_to_title_requested()

const TITLE_SCENE_PATH: String = "res://scenes/title.tscn"
const SENS_MIN: float = 0.0008
const SENS_MAX: float = 0.0060

@export var allow_pause: bool = true

@onready var overlay: Control = $Overlay
@onready var title_label: Label = $Overlay/CenterCard/Margin/VBox/HeaderLabel
@onready var subtitle_label: Label = $Overlay/CenterCard/Margin/VBox/SubtitleLabel
@onready var master_slider: HSlider = $Overlay/CenterCard/Margin/VBox/MasterRow/MasterSlider
@onready var master_val_label: Label = $Overlay/CenterCard/Margin/VBox/MasterRow/MasterValue
@onready var rain_slider: HSlider = $Overlay/CenterCard/Margin/VBox/RainRow/RainSlider
@onready var rain_val_label: Label = $Overlay/CenterCard/Margin/VBox/RainRow/RainValue
@onready var sens_slider: HSlider = $Overlay/CenterCard/Margin/VBox/SensRow/SensSlider
@onready var sens_val_label: Label = $Overlay/CenterCard/Margin/VBox/SensRow/SensValue
@onready var fullscreen_check: CheckButton = $Overlay/CenterCard/Margin/VBox/FullscreenRow/FullscreenCheck
@onready var resume_button: Button = $Overlay/CenterCard/Margin/VBox/Buttons/ResumeButton
@onready var restart_button: Button = $Overlay/CenterCard/Margin/VBox/Buttons/RestartButton
@onready var title_button: Button = $Overlay/CenterCard/Margin/VBox/Buttons/TitleButton

var _is_open: bool = false
var _settings_only: bool = false
var _mission_completed: bool = false
var _syncing_ui: bool = false
var _prev_mouse_mode: int = Input.MOUSE_MODE_CAPTURED


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("pause_menu")
	if overlay != null:
		overlay.visible = false

	if master_slider != null:
		master_slider.value_changed.connect(_on_master_changed)
	if rain_slider != null:
		rain_slider.value_changed.connect(_on_rain_changed)
	if sens_slider != null:
		sens_slider.value_changed.connect(_on_sens_changed)
	if fullscreen_check != null:
		fullscreen_check.toggled.connect(_on_fullscreen_toggled)

	if resume_button != null:
		resume_button.pressed.connect(close)
	if restart_button != null:
		restart_button.pressed.connect(_on_restart_pressed)
	if title_button != null:
		title_button.pressed.connect(_on_title_pressed)

	_connect_settings_signal()
	_sync_from_settings()


func _exit_tree() -> void:
	if _is_open and not _settings_only and get_tree() != null and get_tree().paused:
		get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	if key_event.physical_keycode != KEY_ESCAPE:
		return

	if _is_open:
		get_viewport().set_input_as_handled()
		close()
	elif allow_pause and _can_open_pause():
		get_viewport().set_input_as_handled()
		open_pause()


func is_open() -> bool:
	return _is_open


func set_mission_completed(done: bool) -> void:
	_mission_completed = done


func open_pause() -> void:
	if _is_open:
		return
	_settings_only = false
	_is_open = true
	_prev_mouse_mode = Input.mouse_mode
	_sync_from_settings()
	_apply_mode_labels()
	if overlay != null:
		overlay.visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	opened.emit()


func open_settings_only() -> void:
	_settings_only = true
	_is_open = true
	_prev_mouse_mode = Input.mouse_mode
	_sync_from_settings()
	_apply_mode_labels()
	if overlay != null:
		overlay.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	opened.emit()


func close() -> void:
	if not _is_open:
		return
	_is_open = false
	if overlay != null:
		overlay.visible = false
	var gs := _get_settings()
	if gs != null and gs.has_method("save_settings"):
		gs.call("save_settings")

	if not _settings_only:
		get_tree().paused = false
		if not OS.has_feature("mobile"):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = _prev_mouse_mode
	closed.emit()


func _can_open_pause() -> bool:
	if _mission_completed:
		return false
	var scene_root := get_tree().current_scene
	if scene_root != null:
		var gm := scene_root.find_child("GameManager", true, false)
		if gm != null and bool(gm.get("_completed")):
			return false
	return true


func _apply_mode_labels() -> void:
	if _settings_only:
		if title_label != null:
			title_label.text = "系统设置"
		if subtitle_label != null:
			subtitle_label.text = "调整音量、鼠标灵敏度与显示模式"
		if resume_button != null:
			resume_button.text = "完成并关闭"
		if restart_button != null:
			restart_button.visible = false
		if title_button != null:
			title_button.visible = false
	else:
		if title_label != null:
			title_label.text = "暂停 · 现场指挥"
		if subtitle_label != null:
			subtitle_label.text = "按 [ESC] 继续作业 · 调整实时设置"
		if resume_button != null:
			resume_button.text = "继续出警"
		if restart_button != null:
			restart_button.visible = true
		if title_button != null:
			title_button.visible = true


func _get_settings() -> Node:
	return get_node_or_null("/root/GameSettings")


func _connect_settings_signal() -> void:
	var gs := _get_settings()
	if gs != null and gs.has_signal("settings_changed"):
		if not gs.is_connected("settings_changed", _sync_from_settings):
			gs.connect("settings_changed", _sync_from_settings)


func _sync_from_settings() -> void:
	var gs := _get_settings()
	var master_v := 0.85
	var rain_v := 0.70
	var sens_v := 0.0024
	var full_v := false

	if gs != null:
		var mv: Variant = gs.get("master_volume")
		if mv != null:
			master_v = clampf(float(mv), 0.0, 1.0)
		var rv: Variant = gs.get("rain_volume")
		if rv != null:
			rain_v = clampf(float(rv), 0.0, 1.0)
		var sv: Variant = gs.get("mouse_sensitivity")
		if sv != null:
			sens_v = clampf(float(sv), SENS_MIN, SENS_MAX)
		var fv: Variant = gs.get("fullscreen")
		if fv != null:
			full_v = bool(fv)
	else:
		full_v = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN

	_syncing_ui = true
	if master_slider != null:
		master_slider.value = master_v * 100.0
	if master_val_label != null:
		master_val_label.text = "%d%%" % int(round(master_v * 100.0))
	if rain_slider != null:
		rain_slider.value = rain_v * 100.0
	if rain_val_label != null:
		rain_val_label.text = "%d%%" % int(round(rain_v * 100.0))
	if sens_slider != null:
		sens_slider.value = sens_v
	if sens_val_label != null:
		sens_val_label.text = "%.4f" % sens_v
	if fullscreen_check != null:
		fullscreen_check.button_pressed = full_v
	_syncing_ui = false


func _on_master_changed(value: float) -> void:
	if _syncing_ui:
		return
	var norm := clampf(value / 100.0, 0.0, 1.0)
	if master_val_label != null:
		master_val_label.text = "%d%%" % int(round(value))
	var gs := _get_settings()
	if gs != null:
		gs.set("master_volume", norm)
		if gs.has_method("apply_audio"):
			gs.call("apply_audio")
		if gs.has_signal("settings_changed"):
			gs.emit_signal("settings_changed")
	else:
		var bus_idx := AudioServer.get_bus_index("Master")
		if bus_idx >= 0:
			AudioServer.set_bus_mute(bus_idx, norm <= 0.001)
			AudioServer.set_bus_volume_db(bus_idx, linear_to_db(maxf(norm, 0.001)))


func _on_rain_changed(value: float) -> void:
	if _syncing_ui:
		return
	var norm := clampf(value / 100.0, 0.0, 1.0)
	if rain_val_label != null:
		rain_val_label.text = "%d%%" % int(round(value))
	var gs := _get_settings()
	if gs != null:
		gs.set("rain_volume", norm)
		if gs.has_signal("settings_changed"):
			gs.emit_signal("settings_changed")


func _on_sens_changed(value: float) -> void:
	if _syncing_ui:
		return
	var clamped := clampf(value, SENS_MIN, SENS_MAX)
	if sens_val_label != null:
		sens_val_label.text = "%.4f" % clamped
	var gs := _get_settings()
	if gs != null:
		gs.set("mouse_sensitivity", clamped)
		if gs.has_signal("settings_changed"):
			gs.emit_signal("settings_changed")


func _on_fullscreen_toggled(toggled_on: bool) -> void:
	if _syncing_ui:
		return
	var gs := _get_settings()
	if gs != null:
		gs.set("fullscreen", toggled_on)
		if gs.has_method("apply_display"):
			gs.call("apply_display")
		if gs.has_signal("settings_changed"):
			gs.emit_signal("settings_changed")
	else:
		DisplayServer.window_set_mode(
			DisplayServer.WINDOW_MODE_FULLSCREEN if toggled_on else DisplayServer.WINDOW_MODE_WINDOWED
		)


func _on_restart_pressed() -> void:
	var gs := _get_settings()
	if gs != null and gs.has_method("save_settings"):
		gs.call("save_settings")
	_is_open = false
	get_tree().paused = false
	restart_requested.emit()
	get_tree().reload_current_scene()


func _on_title_pressed() -> void:
	var gs := _get_settings()
	if gs != null and gs.has_method("save_settings"):
		gs.call("save_settings")
	_is_open = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return_to_title_requested.emit()
	if ResourceLoader.exists(TITLE_SCENE_PATH):
		get_tree().change_scene_to_file(TITLE_SCENE_PATH)
