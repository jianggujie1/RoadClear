extends CharacterBody3D

signal active_tool_changed(tool_mode: int)
signal flare_count_changed(remaining: int, max_count: int)
signal flare_deployed(flare: Node3D)
signal charge_ratio_changed(ratio: float)
signal sweep_progress_changed(ratio: float, label: String)
signal reticle_state_changed(is_interactive: bool, is_holding: bool)
signal prompt_changed(text: String)

enum ToolMode {
	HAND = 0,
	BROOM = 1,
	FLARE = 2,
}

const SpillPatchScript := preload("res://scripts/spill_patch.gd")
const DEFAULT_FLARE_SCENE_PATH: String = "res://scenes/road_flare.tscn"
const ARC_DOT_COUNT: int = 14
const ARC_SIM_STEP: float = 0.065

@export var walk_speed: float = 4.6
@export var sprint_speed: float = 7.6
@export var jump_velocity: float = 4.2
@export var mouse_sensitivity: float = 0.0022
@export var touch_look_sensitivity: float = 0.004
@export var joystick_max_radius: float = 54.0
@export var force_touch_controls: bool = false
@export var throw_speed: float = 8.4
@export var min_throw_speed: float = 4.8
@export var max_throw_speed: float = 14.5
@export var charge_duration: float = 0.85
@export var throw_upward_bias: float = 0.24
@export var hold_follow_speed: float = 16.0
@export var flare_scene: PackedScene
@export var flare_count: int = 5
@export var max_flare_count: int = 5
@export var flare_throw_speed: float = 7.6
@export var max_stamina: float = 100.0
@export var stamina_drain_rate: float = 20.0
@export var stamina_regen_rate: float = 32.0
@export_range(0.0, 1.0) var shake_strength: float = 0.8
@export_range(0.1, 10.0) var shake_decay: float = 2.6
@export var max_shake_offset: Vector3 = Vector3(0.036, 0.036, 0.016)
@export var max_shake_angle: float = 0.018

# Optional external HUD overrides (all null-guarded)
@export var tool_belt_label: Label
@export var charge_bar: ProgressBar
@export var sweep_ring_bar: ProgressBar
@export var flare_count_label: Label

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var tool_rig: Node3D = get_node_or_null("Head/Camera3D/ToolRig") as Node3D
@onready var flashlight_model: Node3D = get_node_or_null("Head/Camera3D/ToolRig/FlashlightModel") as Node3D
@onready var flashlight_lens: MeshInstance3D = get_node_or_null("Head/Camera3D/ToolRig/FlashlightModel/MeshPivot/LensMesh") as MeshInstance3D
@onready var hand_model: Node3D = get_node_or_null("Head/Camera3D/ToolRig/HandModel") as Node3D
@onready var broom_model: Node3D = _resolve_broom_model()
@onready var flare_model: Node3D = get_node_or_null("Head/Camera3D/ToolRig/FlareModel") as Node3D
@onready var flashlight: SpotLight3D = $Head/Flashlight
@onready var interact_ray: RayCast3D = $Head/InteractRay
@onready var hold_point: Marker3D = $Head/HoldPoint
@onready var crosshair: Control = $PlayerHUD/HUDRoot/Crosshair
@onready var prompt_label: Label = $PlayerHUD/HUDRoot/PromptLabel
@onready var tool_label: Label = $PlayerHUD/HUDRoot/ToolLabel
@onready var builtin_charge_bar: ProgressBar = get_node_or_null("PlayerHUD/HUDRoot/ChargeBar") as ProgressBar
@onready var builtin_sweep_bar: ProgressBar = get_node_or_null("PlayerHUD/HUDRoot/SweepBar") as ProgressBar
@onready var builtin_flare_label: Label = get_node_or_null("PlayerHUD/HUDRoot/FlareBadge") as Label
@onready var stamina_bar: ProgressBar = get_node_or_null("PlayerHUD/HUDRoot/StaminaBar") as ProgressBar
@onready var touch_hud: CanvasLayer = $TouchHUD
@onready var joystick_base: Panel = $TouchHUD/TouchRoot/JoystickBase
@onready var joystick_knob: Panel = $TouchHUD/TouchRoot/JoystickBase/JoystickKnob
@onready var interact_button: Button = $TouchHUD/TouchRoot/InteractButton
@onready var flashlight_button: Button = $TouchHUD/TouchRoot/FlashlightButton
@onready var tool_switch_button: Button = $TouchHUD/TouchRoot/ToolSwitchButton

var _gravity: float = 9.8
var _base_fov: float = 75.0
var _current_tool: ToolMode = ToolMode.HAND
var _held_item: DebrisItem = null
var _looked_item: DebrisItem = null
var _looked_spill: SpillPatchScript = null
var _looked_cone_slot: Area3D = null
var _prev_highlighted_item: DebrisItem = null
var _prev_highlighted_spill: SpillPatchScript = null

var _knockback_vel: Vector3 = Vector3.ZERO
var _hit_cooldown: float = 0.0
var _is_sweeping: bool = false
var _sweep_anim_t: float = 0.0
var _sweep_sfx_cooldown: float = 0.0
var _nudge_cooldown: float = 0.0

var _is_charging_throw: bool = false
var _charge_elapsed: float = 0.0
var _charge_ratio: float = 0.0
var _last_emitted_charge: float = -1.0
var _is_aiming_flare: bool = false
var _flare_aim_elapsed: float = 0.0

var _equip_blend: float = 1.0
var _flashlight_kick: float = 0.0
var _bob_phase: float = 0.0
var _prev_bob_sin: float = 0.0
var _sway_offset: Vector2 = Vector2.ZERO
var _strafe_tilt: float = 0.0
var _landing_bob: float = 0.0
var _was_on_floor: bool = true
var _prev_vy: float = 0.0

var _stamina: float = 100.0
var _sprint_exhausted: bool = false

var _tool_rig_rest_pos: Vector3 = Vector3.ZERO
var _tool_rig_rest_rot: Vector3 = Vector3.ZERO
var _broom_rest_pos: Vector3 = Vector3.ZERO
var _broom_rest_rot: Vector3 = Vector3.ZERO
var _hand_rest_pos: Vector3 = Vector3.ZERO
var _hand_rest_rot: Vector3 = Vector3.ZERO
var _flare_rest_pos: Vector3 = Vector3.ZERO
var _flare_rest_rot: Vector3 = Vector3.ZERO
var _flash_rest_rot: Vector3 = Vector3.ZERO
var _head_rest_pos: Vector3 = Vector3.ZERO
var _camera_rest_pos: Vector3 = Vector3.ZERO
var _camera_rest_rot: Vector3 = Vector3.ZERO
var _flashlight_lens_mat: StandardMaterial3D

var _trauma: float = 0.0
var _shake_t: float = 0.0
var _shake_last_usec: int = 0
var _hitstop_end_usec: int = 0

var _last_prompt_text: String = ""
var _last_sweep_ratio: float = -1.0
var _last_sweep_label: String = ""
var _last_reticle_interactive: bool = false
var _last_reticle_holding: bool = false

var _arc_dots: Array[MeshInstance3D] = []
var _arc_mat_throw: StandardMaterial3D
var _arc_mat_flare: StandardMaterial3D
var _arc_visible: bool = false

var _touch_enabled: bool = false
var _joystick_touch_idx: int = -1
var _look_touch_idx: int = -1
var _touch_move_vec: Vector2 = Vector2.ZERO
var _joystick_knob_rest_pos: Vector2 = Vector2.ZERO


func _resolve_broom_model() -> Node3D:
	var n := get_node_or_null("Head/Camera3D/ToolRig/BroomModel") as Node3D
	if n != null:
		return n
	return get_node_or_null("Head/Camera3D/BroomModel") as Node3D


func _ready() -> void:
	add_to_group("player")
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	_base_fov = camera.fov
	_head_rest_pos = head.position
	_camera_rest_pos = camera.position
	_camera_rest_rot = camera.rotation

	if tool_rig != null:
		_tool_rig_rest_pos = tool_rig.position
		_tool_rig_rest_rot = tool_rig.rotation
	if broom_model != null:
		_broom_rest_pos = broom_model.position
		_broom_rest_rot = broom_model.rotation
	if hand_model != null:
		_hand_rest_pos = hand_model.position
		_hand_rest_rot = hand_model.rotation
	if flare_model != null:
		_flare_rest_pos = flare_model.position
		_flare_rest_rot = flare_model.rotation
	if flashlight_model != null:
		_flash_rest_rot = flashlight_model.rotation
	if flashlight_lens != null:
		var mat := flashlight_lens.material_override
		if mat is StandardMaterial3D:
			_flashlight_lens_mat = (mat as StandardMaterial3D).duplicate()
			flashlight_lens.material_override = _flashlight_lens_mat
	_sync_flashlight_lens()

	if flare_scene == null and ResourceLoader.exists(DEFAULT_FLARE_SCENE_PATH):
		flare_scene = load(DEFAULT_FLARE_SCENE_PATH) as PackedScene

	_stamina = max_stamina
	_joystick_knob_rest_pos = joystick_knob.position
	_build_arc_preview()

	_touch_enabled = force_touch_controls or OS.has_feature("mobile")
	touch_hud.visible = _touch_enabled
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _touch_enabled else Input.MOUSE_MODE_CAPTURED
	prompt_label.visible = false
	_bind_game_settings()

	interact_button.pressed.connect(_on_touch_interact_pressed)
	flashlight_button.pressed.connect(_toggle_flashlight)
	tool_switch_button.pressed.connect(_cycle_tool)

	_set_tool(ToolMode.HAND, true)
	flare_count_changed.emit(flare_count, max_flare_count)
	_update_flare_ui()
	_update_bars(0.0)


func _exit_tree() -> void:
	if Engine.time_scale != 1.0:
		Engine.time_scale = 1.0
	_clear_highlights()
	for dot in _arc_dots:
		if is_instance_valid(dot):
			dot.queue_free()
	_arc_dots.clear()


func get_hold_item() -> DebrisItem:
	if _held_item != null and is_instance_valid(_held_item) and not _held_item.is_collected:
		return _held_item
	return null


func is_holding() -> bool:
	return get_hold_item() != null


func get_tool_mode() -> int:
	return int(_current_tool)


func set_tool_mode(mode: int) -> void:
	_set_tool(clampi(mode, ToolMode.HAND, ToolMode.FLARE) as ToolMode)


func get_flare_count() -> int:
	return flare_count


func get_stamina_ratio() -> float:
	if max_stamina <= 0.0:
		return 1.0
	return clampf(_stamina / max_stamina, 0.0, 1.0)


func reset_state() -> void:
	if _held_item != null and is_instance_valid(_held_item) and not _held_item.is_collected:
		_held_item.release(Vector3.ZERO, Vector3.ZERO)
	_held_item = null
	_clear_highlights()
	_cancel_charge()
	_is_aiming_flare = false
	_flare_aim_elapsed = 0.0
	_is_sweeping = false
	_knockback_vel = Vector3.ZERO
	_hit_cooldown = 0.0
	_trauma = 0.0
	_landing_bob = 0.0
	_stamina = max_stamina
	_sprint_exhausted = false
	flare_count = max_flare_count
	if Engine.time_scale != 1.0:
		Engine.time_scale = 1.0
	_hitstop_end_usec = 0
	_set_arc_visible(false)
	_set_tool(ToolMode.HAND, true)
	flare_count_changed.emit(flare_count, max_flare_count)
	_update_flare_ui()
	_update_prompt()


func add_trauma(amount: float) -> void:
	if _trauma <= 0.0:
		_shake_last_usec = Time.get_ticks_usec()
	_trauma = minf(_trauma + maxf(0.0, amount), 1.0)


func on_traffic_hit(push_dir_x: float) -> void:
	if _hit_cooldown > 0.0:
		return
	_hit_cooldown = 1.2
	add_trauma(0.62)
	_trigger_hitstop(0.045)
	_knockback_vel = Vector3(push_dir_x * 11.5, 2.8, 0.0)


func _trigger_hitstop(duration_sec: float) -> void:
	var now_usec := Time.get_ticks_usec()
	_hitstop_end_usec = maxi(_hitstop_end_usec, now_usec + int(duration_sec * 1_000_000.0))
	Engine.time_scale = 0.18


func _process(delta: float) -> void:
	if _hitstop_end_usec > 0 and Time.get_ticks_usec() >= _hitstop_end_usec:
		_hitstop_end_usec = 0
		Engine.time_scale = 1.0

	var real_dt := minf(delta / maxf(Engine.time_scale, 0.1), 0.1)
	_update_crosshair(real_dt)
	_update_viewmodel(real_dt)
	_update_dynamic_camera(real_dt)
	_update_camera_shake()
	_update_bars(real_dt)


func _update_crosshair(delta: float) -> void:
	var target_scale := Vector2.ONE
	var target_color := Color(1.0, 1.0, 1.0, 0.85)
	var interactive := false
	var holding := is_holding()

	if _current_tool == ToolMode.HAND:
		if holding:
			if _is_charging_throw:
				var s := lerpf(0.76, 1.42, _charge_ratio)
				target_scale = Vector2(s, s)
				target_color = Color(1.0, lerpf(0.88, 0.36, _charge_ratio), lerpf(0.45, 0.18, _charge_ratio), 1.0)
				interactive = true
			elif _looked_cone_slot != null and is_instance_valid(_looked_cone_slot) and not bool(_looked_cone_slot.get("is_filled")):
				target_scale = Vector2(1.32, 1.32)
				target_color = Color(0.45, 1.0, 0.65, 1.0)
				interactive = true
			else:
				target_scale = Vector2(0.8, 0.8)
				target_color = Color(0.75, 0.92, 1.0, 0.85)
		elif _looked_item != null and is_instance_valid(_looked_item):
			target_scale = Vector2(1.38, 1.38)
			target_color = Color(1.0, 0.84, 0.3, 1.0)
			interactive = true
	elif _current_tool == ToolMode.BROOM:
		if _looked_spill != null and is_instance_valid(_looked_spill):
			target_scale = Vector2(1.34, 1.34)
			target_color = Color(0.42, 0.96, 0.78, 1.0)
			interactive = true
	elif _current_tool == ToolMode.FLARE:
		if flare_count > 0:
			target_scale = Vector2(1.16, 1.16) if _is_aiming_flare else Vector2(0.95, 0.95)
			target_color = Color(1.0, 0.42, 0.28, 0.96)
			interactive = true
		else:
			target_scale = Vector2(0.8, 0.8)
			target_color = Color(0.65, 0.65, 0.68, 0.55)

	if interactive != _last_reticle_interactive or holding != _last_reticle_holding:
		_last_reticle_interactive = interactive
		_last_reticle_holding = holding
		reticle_state_changed.emit(interactive, holding)

	var blend := 1.0 - exp(-16.0 * delta)
	crosshair.scale = crosshair.scale.lerp(target_scale, blend)
	crosshair.modulate = crosshair.modulate.lerp(target_color, blend)


func _update_viewmodel(delta: float) -> void:
	_equip_blend = minf(_equip_blend + delta * 6.0, 1.0)
	_flashlight_kick = maxf(_flashlight_kick - delta * 6.5, 0.0)
	_sway_offset = _sway_offset.lerp(Vector2.ZERO, 1.0 - exp(-10.0 * delta))

	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var move_factor := clampf(horiz_speed / maxf(walk_speed, 0.1), 0.0, 1.5)
	var bob_x := sin(_bob_phase) * 0.012 * move_factor
	var bob_y := -absf(cos(_bob_phase)) * 0.016 * move_factor

	if tool_rig != null:
		var equip_drop := (1.0 - ease(_equip_blend, 0.35)) * -0.22
		var target_pos := _tool_rig_rest_pos + Vector3(
			_sway_offset.x + bob_x,
			_sway_offset.y + bob_y + equip_drop - _landing_bob * 0.35,
			0.0
		)
		var target_rot := _tool_rig_rest_rot + Vector3(
			_sway_offset.y * 1.4 - (1.0 - _equip_blend) * 0.35,
			-_sway_offset.x * 1.8,
			_strafe_tilt * 0.9
		)
		var blend := 1.0 - exp(-14.0 * delta)
		tool_rig.position = tool_rig.position.lerp(target_pos, blend)
		tool_rig.rotation = tool_rig.rotation.lerp(target_rot, blend)

	if flashlight_model != null:
		var kick_rot := _flash_rest_rot + Vector3(sin(_flashlight_kick * PI) * -0.14, 0.0, 0.0)
		flashlight_model.rotation = flashlight_model.rotation.lerp(kick_rot, 1.0 - exp(-18.0 * delta))

	if hand_model != null and hand_model.visible:
		var pullback := Vector3(0.0, -0.05 * _charge_ratio, 0.14 * _charge_ratio) if _is_charging_throw else Vector3.ZERO
		var blend := 1.0 - exp(-14.0 * delta)
		hand_model.position = hand_model.position.lerp(_hand_rest_pos + pullback, blend)
		hand_model.rotation = hand_model.rotation.lerp(_hand_rest_rot + Vector3(-0.22 * _charge_ratio, 0.0, 0.0), blend)

	if broom_model != null and broom_model.visible:
		if _is_sweeping:
			_sweep_anim_t += delta * 15.0
			var swing := sin(_sweep_anim_t)
			var target_pos := _broom_rest_pos + Vector3(swing * 0.11, -0.03 + absf(swing) * 0.025, -0.06)
			var target_rot := _broom_rest_rot + Vector3(-0.18, swing * 0.25, swing * 0.16)
			var blend := 1.0 - exp(-18.0 * delta)
			broom_model.position = broom_model.position.lerp(target_pos, blend)
			broom_model.rotation = broom_model.rotation.lerp(target_rot, blend)
		else:
			var blend := 1.0 - exp(-12.0 * delta)
			broom_model.position = broom_model.position.lerp(_broom_rest_pos, blend)
			broom_model.rotation = broom_model.rotation.lerp(_broom_rest_rot, blend)

	if flare_model != null and flare_model.visible:
		var aim_pull := Vector3(0.0, -0.04, 0.11) if _is_aiming_flare else Vector3.ZERO
		var aim_rot := Vector3(-0.28, 0.0, 0.0) if _is_aiming_flare else Vector3.ZERO
		var blend := 1.0 - exp(-14.0 * delta)
		flare_model.position = flare_model.position.lerp(_flare_rest_pos + aim_pull, blend)
		flare_model.rotation = flare_model.rotation.lerp(_flare_rest_rot + aim_rot, blend)


func _update_dynamic_camera(delta: float) -> void:
	_landing_bob = move_toward(_landing_bob, 0.0, delta * 0.45)

	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	var sprinting := horiz_speed > walk_speed + 0.6 and is_on_floor()
	var target_fov := _base_fov
	if sprinting:
		target_fov += 3.8
	if _is_charging_throw:
		target_fov -= 4.2 * _charge_ratio
	elif _is_aiming_flare:
		target_fov -= 2.0
	camera.fov = lerpf(camera.fov, target_fov, 1.0 - exp(-10.0 * delta))

	var move_factor := clampf(horiz_speed / maxf(walk_speed, 0.1), 0.0, 1.4) if is_on_floor() else 0.0
	var head_bob_y := sin(_bob_phase * 2.0) * 0.032 * move_factor
	var head_bob_x := cos(_bob_phase) * 0.018 * move_factor
	var target_head_pos := _head_rest_pos + Vector3(head_bob_x, head_bob_y - _landing_bob, 0.0)
	head.position = head.position.lerp(target_head_pos, 1.0 - exp(-16.0 * delta))

	if _trauma <= 0.0:
		camera.rotation.z = lerpf(camera.rotation.z, _camera_rest_rot.z + _strafe_tilt, 1.0 - exp(-10.0 * delta))


func _update_camera_shake() -> void:
	if _trauma <= 0.0:
		if camera.position != _camera_rest_pos:
			camera.position = _camera_rest_pos
		return
	var now_usec := Time.get_ticks_usec()
	var dt := clampf((now_usec - _shake_last_usec) / 1_000_000.0, 0.0, 0.1)
	_shake_last_usec = now_usec
	_trauma = maxf(_trauma - shake_decay * dt, 0.0)
	if _trauma <= 0.0:
		camera.position = _camera_rest_pos
		camera.rotation = Vector3(_camera_rest_rot.x, _camera_rest_rot.y, _camera_rest_rot.z + _strafe_tilt)
		return
	var shake := _trauma * _trauma * shake_strength
	_shake_t += dt * 34.0
	camera.position = _camera_rest_pos + Vector3(
		sin(_shake_t * 1.7) * max_shake_offset.x,
		sin(_shake_t * 2.3) * max_shake_offset.y,
		sin(_shake_t * 1.3) * max_shake_offset.z
	) * shake
	camera.rotation = Vector3(
		_camera_rest_rot.x + sin(_shake_t * 1.9) * max_shake_angle * shake,
		_camera_rest_rot.y + sin(_shake_t * 1.5) * max_shake_angle * 0.7 * shake,
		_camera_rest_rot.z + _strafe_tilt + sin(_shake_t * 1.1) * max_shake_angle * shake
	)


func _update_bars(delta: float) -> void:
	var c_bar := charge_bar if charge_bar != null else builtin_charge_bar
	if c_bar != null:
		var show_charge := (_current_tool == ToolMode.HAND and _is_charging_throw) or (_current_tool == ToolMode.FLARE and _is_aiming_flare)
		c_bar.visible = show_charge
		if show_charge:
			c_bar.value = (_charge_ratio if _current_tool == ToolMode.HAND else clampf(_flare_aim_elapsed / 0.4, 0.25, 1.0)) * 100.0

	var s_bar := sweep_ring_bar if sweep_ring_bar != null else builtin_sweep_bar
	if s_bar != null:
		var show_sweep := _current_tool == ToolMode.BROOM and _looked_spill != null and is_instance_valid(_looked_spill)
		s_bar.visible = show_sweep
		if show_sweep:
			s_bar.value = _looked_spill.get_clean_progress() * 100.0

	if stamina_bar != null:
		var ratio := get_stamina_ratio()
		stamina_bar.value = ratio * 100.0
		var target_alpha := 0.0 if ratio >= 0.995 else 0.85
		stamina_bar.modulate.a = lerpf(stamina_bar.modulate.a, target_alpha, 1.0 - exp(-8.0 * delta))


func _unhandled_input(event: InputEvent) -> void:
	if _touch_enabled:
		if event is InputEventScreenTouch:
			_handle_screen_touch(event as InputEventScreenTouch)
			return
		if event is InputEventScreenDrag:
			_handle_screen_drag(event as InputEventScreenDrag)
			return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		_apply_look_delta(motion.relative, mouse_sensitivity)
		_sway_offset.x = clampf(_sway_offset.x - motion.relative.x * 0.00028, -0.045, 0.045)
		_sway_offset.y = clampf(_sway_offset.y + motion.relative.y * 0.00022, -0.032, 0.032)
		return

	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo:
			match key_event.physical_keycode:
				KEY_ESCAPE:
					if get_tree().get_nodes_in_group("pause_menu").size() > 0:
						return
					if not _touch_enabled:
						Input.mouse_mode = (
							Input.MOUSE_MODE_VISIBLE
							if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
							else Input.MOUSE_MODE_CAPTURED
						)
				KEY_1:
					_set_tool(ToolMode.HAND)
				KEY_2:
					_set_tool(ToolMode.BROOM)
				KEY_3:
					_set_tool(ToolMode.FLARE)
				KEY_Q:
					_cycle_tool()
				KEY_F:
					_toggle_flashlight()
				KEY_E:
					if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
						_on_primary_pressed()
		elif not key_event.pressed:
			if key_event.physical_keycode == KEY_E:
				_on_primary_released()
		return

	if event is InputEventMouseButton and not _touch_enabled:
		var mouse_btn := event as InputEventMouseButton
		if mouse_btn.pressed:
			if mouse_btn.button_index == MOUSE_BUTTON_WHEEL_UP:
				_cycle_tool(-1)
				return
			if mouse_btn.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_cycle_tool(1)
				return
			if mouse_btn.button_index == MOUSE_BUTTON_LEFT:
				if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
					Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				else:
					_on_primary_pressed()
			elif mouse_btn.button_index == MOUSE_BUTTON_RIGHT and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				_on_secondary_pressed()
		else:
			if mouse_btn.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				_on_primary_released()


func _bind_game_settings() -> void:
	var gs := get_node_or_null("/root/GameSettings")
	if gs == null:
		return
	_apply_game_settings()
	if gs.has_signal("settings_changed") and not gs.is_connected("settings_changed", _apply_game_settings):
		gs.connect("settings_changed", _apply_game_settings)


func _apply_game_settings() -> void:
	var gs := get_node_or_null("/root/GameSettings")
	if gs == null:
		return
	var sens: Variant = gs.get("mouse_sensitivity")
	if sens != null:
		mouse_sensitivity = clampf(float(sens), 0.0005, 0.01)


func _apply_look_delta(relative: Vector2, sensitivity: float) -> void:
	rotate_y(-relative.x * sensitivity)
	head.rotation.x = clampf(
		head.rotation.x - relative.y * sensitivity,
		deg_to_rad(-82.0),
		deg_to_rad(82.0)
	)


func _toggle_flashlight() -> void:
	flashlight.visible = not flashlight.visible
	_flashlight_kick = 1.0
	_sync_flashlight_lens()
	get_tree().call_group("sfx", "play_flashlight_toggle", flashlight.visible)


func _sync_flashlight_lens() -> void:
	if _flashlight_lens_mat != null:
		_flashlight_lens_mat.emission_enabled = flashlight.visible
		_flashlight_lens_mat.emission_energy_multiplier = 3.2 if flashlight.visible else 0.0


func _cycle_tool(step: int = 1) -> void:
	var next_idx := posmod(int(_current_tool) + step, 3)
	_set_tool(next_idx as ToolMode)


func _set_tool(mode: ToolMode, silent: bool = false) -> void:
	if not silent and _current_tool == mode:
		_update_tool_ui()
		return

	_current_tool = mode
	_equip_blend = 0.0
	_cancel_charge()
	_is_aiming_flare = false
	_flare_aim_elapsed = 0.0
	_is_sweeping = false
	_set_arc_visible(false)

	if mode != ToolMode.HAND and _held_item != null:
		if is_instance_valid(_held_item) and not _held_item.is_collected:
			_held_item.release(Vector3.ZERO, Vector3.ZERO)
		_held_item = null

	_clear_highlights()
	_looked_item = null
	_looked_spill = null
	_looked_cone_slot = null

	if broom_model != null:
		broom_model.visible = (mode == ToolMode.BROOM)
	if flare_model != null:
		flare_model.visible = (mode == ToolMode.FLARE and flare_count > 0)
	if hand_model != null:
		hand_model.visible = (mode == ToolMode.HAND and not is_holding())

	if not silent:
		get_tree().call_group("sfx", "play_tool_switch")

	_update_tool_ui()
	_update_flare_ui()
	_update_prompt()
	active_tool_changed.emit(int(_current_tool))


func _update_tool_ui() -> void:
	var belt_text := "%s[1] 搬运   %s[2] 清扫   %s[3] 耀斑 (%d)" % [
		"▶" if _current_tool == ToolMode.HAND else "",
		"▶" if _current_tool == ToolMode.BROOM else "",
		"▶" if _current_tool == ToolMode.FLARE else "",
		flare_count,
	]
	if tool_label != null:
		tool_label.text = belt_text
	if tool_belt_label != null:
		tool_belt_label.text = belt_text
	if tool_switch_button != null:
		match _current_tool:
			ToolMode.HAND:
				tool_switch_button.text = "切换: 清扫"
			ToolMode.BROOM:
				tool_switch_button.text = "切换: 耀斑"
			ToolMode.FLARE:
				tool_switch_button.text = "切换: 搬运"


func _update_flare_ui() -> void:
	var f_text := "道路耀斑: %d / %d" % [flare_count, max_flare_count]
	if flare_count_label != null:
		flare_count_label.text = f_text
	if builtin_flare_label != null:
		builtin_flare_label.text = f_text
		builtin_flare_label.modulate = Color(1.0, 0.56, 0.36, 1.0) if flare_count > 0 else Color(0.65, 0.68, 0.72, 0.8)
	if flare_model != null:
		flare_model.visible = (_current_tool == ToolMode.FLARE and flare_count > 0)
	_update_tool_ui()


func _on_touch_interact_pressed() -> void:
	if _current_tool == ToolMode.HAND:
		if is_holding():
			_try_place_or_throw(0.45)
		else:
			_try_pickup()
	elif _current_tool == ToolMode.FLARE:
		_deploy_flare()


func _on_primary_pressed() -> void:
	if _current_tool == ToolMode.HAND:
		if is_holding():
			_is_charging_throw = true
			_charge_elapsed = 0.0
			_charge_ratio = 0.0
		else:
			_try_pickup()
	elif _current_tool == ToolMode.FLARE:
		if flare_count > 0:
			_is_aiming_flare = true
			_flare_aim_elapsed = 0.0
		else:
			get_tree().call_group("sfx", "play_warning")


func _on_primary_released() -> void:
	if _current_tool == ToolMode.HAND and _is_charging_throw:
		var ratio := _charge_ratio
		var elapsed := _charge_elapsed
		_cancel_charge()
		if elapsed < 0.12:
			_try_place_or_throw(0.18)
		else:
			_throw_held_item(ratio)
	elif _current_tool == ToolMode.FLARE and _is_aiming_flare:
		_is_aiming_flare = false
		_flare_aim_elapsed = 0.0
		_set_arc_visible(false)
		_deploy_flare()


func _on_secondary_pressed() -> void:
	if _current_tool == ToolMode.HAND and is_holding():
		_cancel_charge()
		_gentle_place_held_item()


func _cancel_charge() -> void:
	_is_charging_throw = false
	_charge_elapsed = 0.0
	_charge_ratio = 0.0
	if _last_emitted_charge != 0.0:
		_last_emitted_charge = 0.0
		charge_ratio_changed.emit(0.0)
	_set_arc_visible(false)


func _try_place_or_throw(charge: float) -> void:
	var item := get_hold_item()
	if item == null:
		_held_item = null
		return
	if (
		item.debris_type == DebrisItem.DebrisType.CONE
		and _looked_cone_slot != null
		and is_instance_valid(_looked_cone_slot)
		and not bool(_looked_cone_slot.get("is_filled"))
	):
		var slot: Area3D = _looked_cone_slot
		_held_item = null
		_looked_cone_slot = null
		slot.call("place_cone", item)
		if hand_model != null:
			hand_model.visible = (_current_tool == ToolMode.HAND)
		_update_prompt()
		return
	_throw_held_item(charge)


func _gentle_place_held_item() -> void:
	var item := get_hold_item()
	if item == null:
		return
	if (
		item.debris_type == DebrisItem.DebrisType.CONE
		and _looked_cone_slot != null
		and is_instance_valid(_looked_cone_slot)
		and not bool(_looked_cone_slot.get("is_filled"))
	):
		var slot: Area3D = _looked_cone_slot
		_held_item = null
		_looked_cone_slot = null
		slot.call("place_cone", item)
		if hand_model != null:
			hand_model.visible = (_current_tool == ToolMode.HAND)
		_update_prompt()
		return

	var place_origin := _get_safe_hold_position()
	var query := PhysicsRayQueryParameters3D.create(
		place_origin + Vector3(0.0, 0.25, 0.0),
		place_origin + Vector3(0.0, -2.6, 0.0),
		1
	)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var target_pos := place_origin
	if not hit.is_empty():
		var hit_pos: Vector3 = hit["position"]
		target_pos = hit_pos + Vector3(0.0, 0.42, 0.0)

	item.global_position = target_pos
	item.global_rotation = Vector3(0.0, rotation.y, 0.0)
	item.release(Vector3(0.0, -0.35, 0.0), Vector3.ZERO)
	_held_item = null
	if hand_model != null:
		hand_model.visible = (_current_tool == ToolMode.HAND)
	get_tree().call_group("sfx", "play_cone_snap")
	_update_prompt()


func _deploy_flare() -> void:
	if flare_count <= 0 or flare_scene == null:
		return
	var instance := flare_scene.instantiate()
	if not (instance is Node3D):
		instance.queue_free()
		return
	var flare := instance as Node3D
	var parent_node := get_parent() if get_parent() != null else get_tree().current_scene
	if parent_node == null:
		flare.queue_free()
		return

	parent_node.add_child(flare)
	var spawn_pos := camera.global_position + (-camera.global_transform.basis.z * 0.55) + Vector3(0.0, -0.18, 0.0)
	flare.global_position = spawn_pos
	flare.global_rotation = Vector3(0.0, rotation.y, 0.0)

	if flare is RigidBody3D:
		var rb := flare as RigidBody3D
		rb.linear_velocity = _compute_flare_launch_velocity()
		rb.angular_velocity = Vector3(randf_range(-2.0, 2.0), randf_range(-4.0, 4.0), randf_range(-2.0, 2.0))

	if flare.has_method("ignite"):
		flare.call("ignite")

	flare_count = maxi(flare_count - 1, 0)
	add_trauma(0.08)
	_update_flare_ui()
	flare_count_changed.emit(flare_count, max_flare_count)
	flare_deployed.emit(flare)
	_update_prompt()


func _handle_screen_touch(touch: InputEventScreenTouch) -> void:
	if touch.pressed:
		if (
			interact_button.get_global_rect().has_point(touch.position)
			or flashlight_button.get_global_rect().has_point(touch.position)
			or tool_switch_button.get_global_rect().has_point(touch.position)
		):
			return
		if _joystick_touch_idx == -1 and joystick_base.get_global_rect().grow(36.0).has_point(touch.position):
			_joystick_touch_idx = touch.index
			_update_joystick(touch.position)
		elif _look_touch_idx == -1 and touch.position.x >= get_viewport().get_visible_rect().size.x * 0.45:
			_look_touch_idx = touch.index
	else:
		if touch.index == _joystick_touch_idx:
			_joystick_touch_idx = -1
			_touch_move_vec = Vector2.ZERO
			joystick_knob.position = _joystick_knob_rest_pos
		elif touch.index == _look_touch_idx:
			_look_touch_idx = -1


func _handle_screen_drag(drag: InputEventScreenDrag) -> void:
	if drag.index == _joystick_touch_idx:
		_update_joystick(drag.position)
	elif drag.index == _look_touch_idx:
		_apply_look_delta(drag.relative, touch_look_sensitivity)


func _update_joystick(touch_pos: Vector2) -> void:
	var base_center: Vector2 = joystick_base.get_global_rect().get_center()
	var offset: Vector2 = touch_pos - base_center
	if offset.length() > joystick_max_radius:
		offset = offset.normalized() * joystick_max_radius
	joystick_knob.position = _joystick_knob_rest_pos + offset
	_touch_move_vec = offset / joystick_max_radius


func _physics_process(delta: float) -> void:
	_hit_cooldown = maxf(_hit_cooldown - delta, 0.0)
	_nudge_cooldown = maxf(_nudge_cooldown - delta, 0.0)
	_sweep_sfx_cooldown = maxf(_sweep_sfx_cooldown - delta, 0.0)

	var on_floor_now := is_on_floor()
	if not on_floor_now:
		velocity.y -= _gravity * delta
	elif not _was_on_floor and _prev_vy < -3.2:
		var impact := clampf((-_prev_vy - 3.0) / 8.0, 0.15, 1.0)
		_landing_bob = lerpf(0.06, 0.16, impact)
		add_trauma(impact * 0.14)
		get_tree().call_group("sfx", "play_land", impact)
	_was_on_floor = on_floor_now

	var input_vec := Vector2.ZERO
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		input_vec.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		input_vec.y = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	if _touch_enabled and _touch_move_vec.length_squared() > 0.01:
		input_vec = _touch_move_vec

	var move_dir: Vector3 = (transform.basis * Vector3(input_vec.x, 0.0, input_vec.y))
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()

	var wants_sprint := (
		Input.is_physical_key_pressed(KEY_SHIFT)
		and move_dir != Vector3.ZERO
		and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	)
	var is_sprinting := wants_sprint and not _sprint_exhausted and _stamina > 0.5
	if is_sprinting:
		_stamina = maxf(_stamina - stamina_drain_rate * delta, 0.0)
		if _stamina <= 0.1:
			_sprint_exhausted = true
	else:
		_stamina = minf(_stamina + stamina_regen_rate * delta, max_stamina)
		if _sprint_exhausted and _stamina >= max_stamina * 0.15:
			_sprint_exhausted = false

	var target_speed: float = sprint_speed if is_sprinting else walk_speed
	if move_dir != Vector3.ZERO:
		velocity.x = move_dir.x * target_speed
		velocity.z = move_dir.z * target_speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, target_speed * 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, target_speed * 12.0 * delta)

	if (
		on_floor_now
		and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		and Input.is_physical_key_pressed(KEY_SPACE)
	):
		velocity.y = jump_velocity

	if absf(_knockback_vel.x) > 0.5:
		velocity.x = _knockback_vel.x
		_knockback_vel.x = move_toward(_knockback_vel.x, 0.0, 26.0 * delta)
	else:
		_knockback_vel.x = 0.0
	if _knockback_vel.y > 0.0:
		velocity.y = _knockback_vel.y
		_knockback_vel.y = 0.0

	_prev_vy = velocity.y
	move_and_slide()

	# Smooth strafe tilt & footstep cadence
	var target_tilt := -input_vec.x * deg_to_rad(1.8)
	_strafe_tilt = lerpf(_strafe_tilt, target_tilt, 1.0 - exp(-10.0 * delta))
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and horiz_speed > 0.8:
		var bob_rate := lerpf(6.5, 11.2, clampf((horiz_speed - walk_speed * 0.5) / maxf(sprint_speed, 1.0), 0.0, 1.0))
		_bob_phase += delta * bob_rate
		var cur_sin := sin(_bob_phase)
		if (_prev_bob_sin < 0.0 and cur_sin >= 0.0) or (_prev_bob_sin > 0.0 and cur_sin <= 0.0):
			get_tree().call_group("sfx", "play_footstep", is_sprinting)
		_prev_bob_sin = cur_sin
	else:
		_bob_phase = lerpf(_bob_phase, 0.0, 1.0 - exp(-6.0 * delta))
		_prev_bob_sin = 0.0

	_is_sweeping = false
	var show_arc := false

	if _current_tool == ToolMode.HAND:
		_looked_spill = null
		var held := get_hold_item()
		if held != null:
			var target_pos: Vector3 = _get_safe_hold_position()
			target_pos.y -= held.get_hold_sag()
			if _is_charging_throw:
				_charge_elapsed = minf(_charge_elapsed + delta, charge_duration)
				_charge_ratio = clampf(_charge_elapsed / maxf(charge_duration, 0.1), 0.0, 1.0)
				if absf(_charge_ratio - _last_emitted_charge) >= 0.02:
					_last_emitted_charge = _charge_ratio
					charge_ratio_changed.emit(_charge_ratio)
				target_pos += camera.global_transform.basis.z * (0.20 * _charge_ratio)
				show_arc = true
				_update_arc_preview(
					held.global_position,
					_compute_throw_velocity(held, _charge_ratio),
					_arc_mat_throw,
					[get_rid()]
				)
			var follow_speed := hold_follow_speed * held.get_follow_speed_factor()
			var blend: float = 1.0 - exp(-follow_speed * delta)
			held.global_position = held.global_position.lerp(target_pos, blend)
			held.global_basis = held.global_basis.orthonormalized().slerp(
				hold_point.global_basis.orthonormalized(),
				blend
			)
			_looked_cone_slot = _detect_cone_slot() if held.debris_type == DebrisItem.DebrisType.CONE else null
			_looked_item = null
		else:
			if _held_item != null:
				_held_item = null
				_cancel_charge()
				if hand_model != null:
					hand_model.visible = true
			_looked_cone_slot = null
			_looked_item = _detect_debris()
	elif _current_tool == ToolMode.BROOM:
		_looked_item = null
		_looked_cone_slot = null
		_looked_spill = _detect_spill()
		_process_sweeping(delta)
	elif _current_tool == ToolMode.FLARE:
		_looked_item = null
		_looked_cone_slot = null
		_looked_spill = null
		if _is_aiming_flare and flare_count > 0:
			_flare_aim_elapsed += delta
			show_arc = true
			var spawn_pos := camera.global_position + (-camera.global_transform.basis.z * 0.55) + Vector3(0.0, -0.18, 0.0)
			_update_arc_preview(spawn_pos, _compute_flare_launch_velocity(), _arc_mat_flare, [get_rid()])

	_set_arc_visible(show_arc)
	_sync_highlights()
	_emit_sweep_progress()
	_update_prompt()


func _compute_throw_velocity(item: DebrisItem, charge: float) -> Vector3:
	var c := clampf(charge, 0.0, 1.0)
	var base_speed := lerpf(min_throw_speed, max_throw_speed, c)
	var speed := base_speed * item.get_throw_mass_factor()
	var upward := lerpf(throw_upward_bias * 0.75, throw_upward_bias * 1.25, c)
	var throw_dir := (-camera.global_transform.basis.z + Vector3(0.0, upward, 0.0)).normalized()
	return velocity * 0.25 + throw_dir * speed


func _compute_flare_launch_velocity() -> Vector3:
	var dir := (-camera.global_transform.basis.z + Vector3(0.0, 0.22, 0.0)).normalized()
	return velocity * 0.2 + dir * flare_throw_speed


func _get_safe_hold_position() -> Vector3:
	var origin: Vector3 = head.global_position
	var desired: Vector3 = hold_point.global_position
	var to_hold: Vector3 = desired - origin
	var dist: float = to_hold.length()
	if dist <= 0.001:
		return desired

	var query := PhysicsRayQueryParameters3D.create(origin, desired, 1)
	query.exclude = [get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return desired

	var hit_pos: Vector3 = hit["position"]
	var dir: Vector3 = to_hold / dist
	var clamped_dist: float = maxf(origin.distance_to(hit_pos) - 0.28, 0.55)
	return origin + dir * minf(dist, clamped_dist)


func _detect_debris() -> DebrisItem:
	if not interact_ray.is_colliding():
		return null
	var collider: Object = interact_ray.get_collider()
	if collider is DebrisItem:
		var item := collider as DebrisItem
		if not item.is_collected:
			return item
	return null


func _detect_spill() -> SpillPatchScript:
	if not interact_ray.is_colliding():
		return null
	var collider: Object = interact_ray.get_collider()
	if collider is SpillPatchScript:
		var spill := collider as SpillPatchScript
		if not spill.is_cleaned:
			return spill
	return null


func _detect_cone_slot() -> Area3D:
	if not interact_ray.is_colliding():
		return null
	var collider: Object = interact_ray.get_collider()
	if collider is Area3D and collider.has_method("place_cone"):
		var slot := collider as Area3D
		if not bool(slot.get("is_filled")):
			return slot
	return null


func _sync_highlights() -> void:
	if _prev_highlighted_item != _looked_item:
		if _prev_highlighted_item != null and is_instance_valid(_prev_highlighted_item):
			_prev_highlighted_item.set_highlighted(false)
		if _looked_item != null and is_instance_valid(_looked_item):
			_looked_item.set_highlighted(true)
		_prev_highlighted_item = _looked_item

	if _prev_highlighted_spill != _looked_spill:
		if _prev_highlighted_spill != null and is_instance_valid(_prev_highlighted_spill):
			_prev_highlighted_spill.set_highlighted(false)
		if _looked_spill != null and is_instance_valid(_looked_spill):
			_looked_spill.set_highlighted(true)
		_prev_highlighted_spill = _looked_spill


func _clear_highlights() -> void:
	if _prev_highlighted_item != null and is_instance_valid(_prev_highlighted_item):
		_prev_highlighted_item.set_highlighted(false)
	_prev_highlighted_item = null
	if _prev_highlighted_spill != null and is_instance_valid(_prev_highlighted_spill):
		_prev_highlighted_spill.set_highlighted(false)
	_prev_highlighted_spill = null


func _process_sweeping(delta: float) -> void:
	var holding_sweep := false
	if _touch_enabled:
		holding_sweep = interact_button.button_pressed
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		holding_sweep = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_physical_key_pressed(KEY_E)

	if not holding_sweep:
		return

	_is_sweeping = true
	if _sweep_sfx_cooldown <= 0.0:
		get_tree().call_group("sfx", "play_sweep_tick")
		_sweep_sfx_cooldown = 0.17

	if _looked_spill != null and is_instance_valid(_looked_spill):
		var hit_pos := interact_ray.get_collision_point() if interact_ray.is_colliding() else Vector3.INF
		var finished := _looked_spill.sweep(delta, hit_pos)
		if finished:
			add_trauma(0.06)
			_looked_spill = null
	elif _nudge_cooldown <= 0.0 and interact_ray.is_colliding():
		var collider := interact_ray.get_collider()
		if collider is DebrisItem:
			var item := collider as DebrisItem
			var push_dir := -camera.global_transform.basis.z
			push_dir.y = 0.12
			item.nudge(push_dir.normalized() * 3.2)
			_nudge_cooldown = 0.25


func _emit_sweep_progress() -> void:
	var ratio := 0.0
	var label := ""
	if _current_tool == ToolMode.BROOM and _looked_spill != null and is_instance_valid(_looked_spill):
		ratio = _looked_spill.get_clean_progress()
		label = _looked_spill.display_name
	if absf(ratio - _last_sweep_ratio) >= 0.01 or label != _last_sweep_label:
		_last_sweep_ratio = ratio
		_last_sweep_label = label
		sweep_progress_changed.emit(ratio, label)


func _try_pickup() -> void:
	var item: DebrisItem = _detect_debris()
	if item == null:
		return
	_held_item = item
	_held_item.pickup()
	_looked_item = null
	_sync_highlights()
	if hand_model != null:
		hand_model.visible = false
	get_tree().call_group("sfx", "play_pickup")
	_update_prompt()


func _throw_held_item(charge: float = 0.5) -> void:
	var item := get_hold_item()
	if item == null:
		_held_item = null
		_update_prompt()
		return

	var c := clampf(charge, 0.0, 1.0)
	var throw_vel := _compute_throw_velocity(item, c)
	var spin := Vector3(
		randf_range(-2.8, 2.8),
		randf_range(-2.4, 2.4),
		randf_range(-2.8, 2.8)
	) * lerpf(0.6, 1.35, c)
	item.release(throw_vel, spin)
	_held_item = null
	if hand_model != null:
		hand_model.visible = (_current_tool == ToolMode.HAND)
	add_trauma(clampf(0.10 + c * 0.14 + item.mass * 0.008, 0.10, 0.28))
	get_tree().call_group("sfx", "play_throw", c)
	_update_prompt()


func _build_arc_preview() -> void:
	_arc_mat_throw = StandardMaterial3D.new()
	_arc_mat_throw.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_arc_mat_throw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_arc_mat_throw.albedo_color = Color(1.0, 0.86, 0.34, 0.82)

	_arc_mat_flare = StandardMaterial3D.new()
	_arc_mat_flare.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_arc_mat_flare.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_arc_mat_flare.albedo_color = Color(1.0, 0.32, 0.18, 0.86)

	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.042
	dot_mesh.height = 0.084
	dot_mesh.radial_segments = 8
	dot_mesh.rings = 4

	for i in ARC_DOT_COUNT:
		var dot := MeshInstance3D.new()
		dot.name = "ArcDot_%d" % i
		dot.top_level = true
		dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dot.mesh = dot_mesh
		dot.material_override = _arc_mat_throw
		dot.visible = false
		add_child(dot)
		_arc_dots.append(dot)


func _set_arc_visible(vis: bool) -> void:
	if _arc_visible == vis:
		return
	_arc_visible = vis
	if not vis:
		for dot in _arc_dots:
			if is_instance_valid(dot):
				dot.visible = false


func _update_arc_preview(origin: Vector3, launch_vel: Vector3, mat: StandardMaterial3D, exclude_rids: Array[RID]) -> void:
	var space := get_world_3d().direct_space_state
	var g := Vector3(0.0, -_gravity, 0.0)
	var prev_pos := origin
	var hit_found := false

	for i in _arc_dots.size():
		var dot := _arc_dots[i]
		if hit_found:
			dot.visible = false
			continue
		var t := float(i + 1) * ARC_SIM_STEP
		var next_pos := origin + launch_vel * t + 0.5 * g * t * t
		var query := PhysicsRayQueryParameters3D.create(prev_pos, next_pos, 1)
		query.exclude = exclude_rids
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			dot.global_position = (hit["position"] as Vector3) + Vector3(0.0, 0.04, 0.0)
			dot.scale = Vector3(2.2, 0.55, 2.2)
			hit_found = true
		else:
			dot.global_position = next_pos
			var s := lerpf(1.0, 0.52, float(i) / float(ARC_DOT_COUNT))
			dot.scale = Vector3(s, s, s)
		dot.material_override = mat
		dot.visible = true
		prev_pos = next_pos


func _update_prompt() -> void:
	var msg := ""
	var touch_btn := "操作"

	if _current_tool == ToolMode.BROOM:
		if _looked_spill != null and is_instance_valid(_looked_spill):
			msg = _looked_spill.get_prompt_text()
		touch_btn = "按住清扫"
	elif _current_tool == ToolMode.FLARE:
		if flare_count > 0:
			msg = "[左键 / E] 抛投道路耀斑 (剩余 %d)" % flare_count
			touch_btn = "抛投耀斑"
		else:
			msg = "道路耀斑已用完"
			touch_btn = "已用完"
	else:
		var held := get_hold_item()
		if held != null:
			if _looked_cone_slot != null and is_instance_valid(_looked_cone_slot) and not bool(_looked_cone_slot.get("is_filled")):
				msg = "[左键 / E / 右键] 放置封路锥桶"
				touch_btn = "放置锥桶"
			elif _is_charging_throw:
				msg = "蓄力投掷 %s  %d%%" % [held.display_name, int(round(_charge_ratio * 100.0))]
				touch_btn = "投掷"
			else:
				msg = "[按住左键/E] 蓄力丢出 %s  |  [右键] 轻放" % held.display_name
				touch_btn = "丢出"
		elif _looked_item != null and is_instance_valid(_looked_item):
			msg = _looked_item.get_prompt_text()
			touch_btn = "拾取"
		else:
			touch_btn = "拾取 / 丢出"

	prompt_label.text = msg
	prompt_label.visible = not msg.is_empty()
	interact_button.text = touch_btn

	if msg != _last_prompt_text:
		_last_prompt_text = msg
		prompt_changed.emit(msg)
