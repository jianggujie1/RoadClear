extends CharacterBody3D

enum ToolMode {
	CARRY,
	BROOM,
}

@export var walk_speed: float = 4.5
@export var sprint_speed: float = 7.5
@export var mouse_sensitivity: float = 0.0022
@export var touch_look_sensitivity: float = 0.004
@export var joystick_max_radius: float = 54.0
@export var force_touch_controls: bool = false
@export var throw_speed: float = 8.0
@export var throw_upward_bias: float = 0.22
@export var hold_follow_speed: float = 16.0
@export_range(0.0, 1.0) var shake_strength: float = 0.8
@export_range(0.1, 10.0) var shake_decay: float = 2.4
@export var max_shake_offset: Vector3 = Vector3(0.035, 0.035, 0.015)
@export var max_shake_angle: float = 0.018

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var broom_model: Node3D = $Head/Camera3D/BroomModel
@onready var flashlight: SpotLight3D = $Head/Flashlight
@onready var interact_ray: RayCast3D = $Head/InteractRay
@onready var hold_point: Marker3D = $Head/HoldPoint
@onready var crosshair: Control = $PlayerHUD/HUDRoot/Crosshair
@onready var prompt_label: Label = $PlayerHUD/HUDRoot/PromptLabel
@onready var tool_label: Label = $PlayerHUD/HUDRoot/ToolLabel
@onready var touch_hud: CanvasLayer = $TouchHUD
@onready var joystick_base: Panel = $TouchHUD/TouchRoot/JoystickBase
@onready var joystick_knob: Panel = $TouchHUD/TouchRoot/JoystickBase/JoystickKnob
@onready var interact_button: Button = $TouchHUD/TouchRoot/InteractButton
@onready var flashlight_button: Button = $TouchHUD/TouchRoot/FlashlightButton
@onready var tool_switch_button: Button = $TouchHUD/TouchRoot/ToolSwitchButton

var _gravity: float = 9.8
var _current_tool: ToolMode = ToolMode.CARRY
var _held_item: DebrisItem = null
var _looked_item: DebrisItem = null
var _looked_spill: SpillPatch = null
var _looked_cone_slot: ConeSlot = null
var _knockback_vel: Vector3 = Vector3.ZERO
var _hit_cooldown: float = 0.0
var _is_sweeping: bool = false
var _sweep_anim_t: float = 0.0
var _sweep_sfx_cooldown: float = 0.0
var _broom_rest_pos: Vector3 = Vector3.ZERO
var _broom_rest_rot: Vector3 = Vector3.ZERO
var _trauma: float = 0.0
var _shake_t: float = 0.0
var _shake_last_usec: int = 0
var _camera_rest_pos: Vector3 = Vector3.ZERO
var _camera_rest_rot: Vector3 = Vector3.ZERO
var _touch_enabled: bool = false
var _joystick_touch_idx: int = -1
var _look_touch_idx: int = -1
var _touch_move_vec: Vector2 = Vector2.ZERO
var _joystick_knob_rest_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	add_to_group("player")
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	_camera_rest_pos = camera.position
	_camera_rest_rot = camera.rotation
	_broom_rest_pos = broom_model.position
	_broom_rest_rot = broom_model.rotation
	_joystick_knob_rest_pos = joystick_knob.position

	_touch_enabled = force_touch_controls or OS.has_feature("mobile")
	touch_hud.visible = _touch_enabled
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _touch_enabled else Input.MOUSE_MODE_CAPTURED
	prompt_label.visible = false

	interact_button.pressed.connect(_on_interact_action)
	flashlight_button.pressed.connect(_toggle_flashlight)
	tool_switch_button.pressed.connect(_toggle_tool)
	_set_tool(ToolMode.CARRY)


func add_trauma(amount: float) -> void:
	if _trauma <= 0.0:
		_shake_last_usec = Time.get_ticks_usec()
	_trauma = minf(_trauma + maxf(0.0, amount), 1.0)


func on_traffic_hit(push_dir_x: float) -> void:
	if _hit_cooldown > 0.0:
		return
	_hit_cooldown = 1.2
	add_trauma(0.55)
	_knockback_vel = Vector3(push_dir_x * 11.5, 2.8, 0.0)


func _process(delta: float) -> void:
	_update_crosshair(delta)
	_update_camera_shake()
	_update_broom_anim(delta)


func _update_crosshair(delta: float) -> void:
	var target_scale := Vector2.ONE
	var target_color := Color(1.0, 1.0, 1.0, 0.85)
	if _current_tool == ToolMode.CARRY:
		if _held_item != null and is_instance_valid(_held_item):
			if _looked_cone_slot != null and is_instance_valid(_looked_cone_slot) and not _looked_cone_slot.is_filled:
				target_scale = Vector2(1.28, 1.28)
				target_color = Color(0.45, 1.0, 0.65, 1.0)
			else:
				target_scale = Vector2(0.78, 0.78)
				target_color = Color(0.75, 0.92, 1.0, 0.8)
		elif _looked_item != null and is_instance_valid(_looked_item):
			target_scale = Vector2(1.38, 1.38)
			target_color = Color(1.0, 0.84, 0.3, 1.0)
	elif _looked_spill != null and is_instance_valid(_looked_spill):
		target_scale = Vector2(1.32, 1.32)
		target_color = Color(0.42, 0.95, 0.78, 1.0)

	var blend := 1.0 - exp(-16.0 * delta)
	crosshair.scale = crosshair.scale.lerp(target_scale, blend)
	crosshair.modulate = crosshair.modulate.lerp(target_color, blend)


func _update_broom_anim(delta: float) -> void:
	if broom_model == null or not broom_model.visible:
		return
	if _is_sweeping:
		_sweep_anim_t += delta * 14.0
		var swing := sin(_sweep_anim_t)
		var target_pos := _broom_rest_pos + Vector3(swing * 0.09, -0.03 + absf(swing) * 0.02, -0.05)
		var target_rot := _broom_rest_rot + Vector3(-0.14, swing * 0.22, swing * 0.14)
		var blend := 1.0 - exp(-18.0 * delta)
		broom_model.position = broom_model.position.lerp(target_pos, blend)
		broom_model.rotation = broom_model.rotation.lerp(target_rot, blend)
	else:
		var blend := 1.0 - exp(-12.0 * delta)
		broom_model.position = broom_model.position.lerp(_broom_rest_pos, blend)
		broom_model.rotation = broom_model.rotation.lerp(_broom_rest_rot, blend)


func _update_camera_shake() -> void:
	if _trauma <= 0.0:
		if camera.position != _camera_rest_pos or camera.rotation != _camera_rest_rot:
			camera.position = _camera_rest_pos
			camera.rotation = _camera_rest_rot
		return
	var now_usec := Time.get_ticks_usec()
	var dt := clampf((now_usec - _shake_last_usec) / 1_000_000.0, 0.0, 0.1)
	_shake_last_usec = now_usec
	_trauma = maxf(_trauma - shake_decay * dt, 0.0)
	if _trauma <= 0.0:
		camera.position = _camera_rest_pos
		camera.rotation = _camera_rest_rot
		return
	var shake := _trauma * _trauma * shake_strength
	_shake_t += dt * 34.0
	camera.position = _camera_rest_pos + Vector3(
		sin(_shake_t * 1.7) * max_shake_offset.x,
		sin(_shake_t * 2.3) * max_shake_offset.y,
		sin(_shake_t * 1.3) * max_shake_offset.z
	) * shake
	camera.rotation = _camera_rest_rot + Vector3(
		sin(_shake_t * 1.9) * max_shake_angle,
		sin(_shake_t * 1.5) * max_shake_angle * 0.7,
		sin(_shake_t * 1.1) * max_shake_angle
	) * shake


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
		return

	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo:
			match key_event.physical_keycode:
				KEY_ESCAPE:
					if not _touch_enabled:
						if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
							Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
						else:
							Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				KEY_1:
					_set_tool(ToolMode.CARRY)
				KEY_2:
					_set_tool(ToolMode.BROOM)
				KEY_F:
					_toggle_flashlight()
				KEY_E:
					if _current_tool == ToolMode.CARRY and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or _touch_enabled):
						_on_interact_action()
		return

	if event is InputEventMouseButton and not _touch_enabled:
		var mouse_btn := event as InputEventMouseButton
		if mouse_btn.pressed and mouse_btn.button_index == MOUSE_BUTTON_LEFT:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			elif _current_tool == ToolMode.CARRY and _held_item != null:
				_try_place_or_throw()


func _apply_look_delta(relative: Vector2, sensitivity: float) -> void:
	rotate_y(-relative.x * sensitivity)
	head.rotation.x = clampf(
		head.rotation.x - relative.y * sensitivity,
		deg_to_rad(-80.0),
		deg_to_rad(80.0)
	)


func _toggle_flashlight() -> void:
	flashlight.visible = not flashlight.visible


func _toggle_tool() -> void:
	if _current_tool == ToolMode.CARRY:
		_set_tool(ToolMode.BROOM)
	else:
		_set_tool(ToolMode.CARRY)


func _set_tool(mode: ToolMode) -> void:
	if _current_tool == mode and broom_model.visible == (mode == ToolMode.BROOM):
		_update_tool_ui()
		return
	_current_tool = mode
	if mode == ToolMode.BROOM and _held_item != null:
		if is_instance_valid(_held_item) and not _held_item.is_collected:
			_held_item.release(Vector3.ZERO, Vector3.ZERO)
		_held_item = null
	_looked_item = null
	_looked_spill = null
	_looked_cone_slot = null
	_is_sweeping = false
	broom_model.visible = (mode == ToolMode.BROOM)
	_update_tool_ui()
	_update_prompt()


func _update_tool_ui() -> void:
	if tool_label != null:
		if _current_tool == ToolMode.CARRY:
			tool_label.text = "▶ [1] 搬运   [2] 清扫"
		else:
			tool_label.text = "[1] 搬运   ▶ [2] 清扫"
	if tool_switch_button != null:
		tool_switch_button.text = "切换: 清扫" if _current_tool == ToolMode.CARRY else "切换: 搬运"


func _on_interact_action() -> void:
	if _current_tool != ToolMode.CARRY:
		return
	if _held_item != null:
		_try_place_or_throw()
	else:
		_try_pickup()


func _try_place_or_throw() -> void:
	if (
		_held_item != null
		and is_instance_valid(_held_item)
		and _held_item.debris_type == DebrisItem.DebrisType.CONE
		and _looked_cone_slot != null
		and is_instance_valid(_looked_cone_slot)
		and not _looked_cone_slot.is_filled
	):
		var slot := _looked_cone_slot
		var item := _held_item
		_held_item = null
		_looked_cone_slot = null
		slot.place_cone(item)
		_update_prompt()
		return
	_throw_held_item()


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
	if not is_on_floor():
		velocity.y -= _gravity * delta

	var input_vec := Vector2.ZERO
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		input_vec.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		input_vec.y = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	if _touch_enabled and _touch_move_vec.length_squared() > 0.01:
		input_vec = _touch_move_vec

	var move_dir: Vector3 = (transform.basis * Vector3(input_vec.x, 0.0, input_vec.y))
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()
	var target_speed: float = sprint_speed if Input.is_physical_key_pressed(KEY_SHIFT) else walk_speed

	if move_dir != Vector3.ZERO:
		velocity.x = move_dir.x * target_speed
		velocity.z = move_dir.z * target_speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, target_speed * 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, target_speed * 12.0 * delta)

	if absf(_knockback_vel.x) > 0.5:
		velocity.x = _knockback_vel.x
		_knockback_vel.x = move_toward(_knockback_vel.x, 0.0, 26.0 * delta)
	else:
		_knockback_vel.x = 0.0
	if _knockback_vel.y > 0.0:
		velocity.y = _knockback_vel.y
		_knockback_vel.y = 0.0

	move_and_slide()

	_sweep_sfx_cooldown = maxf(_sweep_sfx_cooldown - delta, 0.0)
	_is_sweeping = false

	if _current_tool == ToolMode.CARRY:
		_looked_spill = null
		if _held_item != null:
			if not is_instance_valid(_held_item) or _held_item.is_collected:
				_held_item = null
				_looked_cone_slot = null
			else:
				var target_pos: Vector3 = _get_safe_hold_position()
				var blend: float = 1.0 - exp(-hold_follow_speed * delta)
				_held_item.global_position = _held_item.global_position.lerp(target_pos, blend)
				_held_item.global_basis = _held_item.global_basis.orthonormalized().slerp(
					hold_point.global_basis.orthonormalized(),
					blend
				)
				if _held_item.debris_type == DebrisItem.DebrisType.CONE:
					_looked_cone_slot = _detect_cone_slot()
				else:
					_looked_cone_slot = null
			_looked_item = null
		else:
			_looked_cone_slot = null
			_looked_item = _detect_debris()
	else:
		_looked_item = null
		_looked_cone_slot = null
		_looked_spill = _detect_spill()
		_process_sweeping(delta)

	_update_prompt()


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


func _detect_spill() -> SpillPatch:
	if not interact_ray.is_colliding():
		return null
	var collider: Object = interact_ray.get_collider()
	if collider is SpillPatch:
		var spill := collider as SpillPatch
		if not spill.is_cleaned:
			return spill
	return null


func _detect_cone_slot() -> ConeSlot:
	if not interact_ray.is_colliding():
		return null
	var collider: Object = interact_ray.get_collider()
	if collider is ConeSlot:
		var slot := collider as ConeSlot
		if not slot.is_filled:
			return slot
	return null


func _process_sweeping(delta: float) -> void:
	if _looked_spill == null or not is_instance_valid(_looked_spill):
		return
	var holding_sweep := false
	if _touch_enabled:
		holding_sweep = interact_button.button_pressed
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		holding_sweep = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_physical_key_pressed(KEY_E)

	if not holding_sweep:
		return

	_is_sweeping = true
	if _sweep_sfx_cooldown <= 0.0:
		get_tree().call_group("sfx", "play_sweep")
		_sweep_sfx_cooldown = 0.19
	var finished := _looked_spill.sweep(delta)
	if finished:
		_looked_spill = null


func _try_pickup() -> void:
	var item: DebrisItem = _detect_debris()
	if item == null:
		return
	_held_item = item
	_held_item.pickup()
	_looked_item = null
	get_tree().call_group("sfx", "play_pickup")
	_update_prompt()


func _throw_held_item() -> void:
	if _held_item == null or not is_instance_valid(_held_item):
		_held_item = null
		_update_prompt()
		return

	var item_mass: float = _held_item.mass
	var throw_dir: Vector3 = (-camera.global_transform.basis.z + Vector3(0.0, throw_upward_bias, 0.0)).normalized()
	var throw_vel: Vector3 = velocity * 0.35 + throw_dir * throw_speed
	var spin: Vector3 = Vector3(
		randf_range(-2.5, 2.5),
		randf_range(-2.5, 2.5),
		randf_range(-2.5, 2.5)
	)
	_held_item.release(throw_vel, spin)
	_held_item = null
	add_trauma(clampf(0.12 + item_mass * 0.012, 0.12, 0.24))
	get_tree().call_group("sfx", "play_throw")
	_update_prompt()


func _update_prompt() -> void:
	if _current_tool == ToolMode.BROOM:
		if _looked_spill != null and is_instance_valid(_looked_spill):
			var pct := int(round((1.0 - _looked_spill.get_remaining_ratio()) * 100.0))
			prompt_label.text = "[按住左键 / E] 清扫 %s (%d%%)" % [_looked_spill.display_name, pct]
			prompt_label.visible = true
			interact_button.text = "按住清扫"
		else:
			prompt_label.visible = false
			interact_button.text = "按住清扫"
		return

	if _held_item != null and is_instance_valid(_held_item):
		if _looked_cone_slot != null and is_instance_valid(_looked_cone_slot) and not _looked_cone_slot.is_filled:
			prompt_label.text = "[E / 左键] 放置封路锥桶"
			prompt_label.visible = true
			interact_button.text = "放置锥桶"
		else:
			prompt_label.text = "[E / 左键] 丢出 %s" % _held_item.display_name
			prompt_label.visible = true
			interact_button.text = "丢出"
	elif _looked_item != null and is_instance_valid(_looked_item):
		prompt_label.text = "[E] 拾取 %s" % _looked_item.display_name
		prompt_label.visible = true
		interact_button.text = "拾取"
	else:
		prompt_label.visible = false
		interact_button.text = "拾取 / 丢出"
