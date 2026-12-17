extends CharacterBody3D

@export var walk_speed: float = 4.5
@export var sprint_speed: float = 7.5
@export var mouse_sensitivity: float = 0.0022
@export var throw_speed: float = 7.5
@export var hold_follow_speed: float = 20.0

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var flashlight: SpotLight3D = $Head/Flashlight
@onready var interact_ray: RayCast3D = $Head/InteractRay
@onready var hold_point: Marker3D = $Head/HoldPoint
@onready var prompt_label: Label = $PlayerHUD/HUDRoot/PromptLabel

var _gravity: float = 9.8
var _held_item: DebrisItem = null
var _looked_item: DebrisItem = null


func _ready() -> void:
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	prompt_label.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		rotate_y(-motion.relative.x * mouse_sensitivity)
		head.rotation.x = clampf(
			head.rotation.x - motion.relative.y * mouse_sensitivity,
			deg_to_rad(-80.0),
			deg_to_rad(80.0)
		)
		return

	if event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo:
			match key_event.physical_keycode:
				KEY_ESCAPE:
					if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
						Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
					else:
						Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				KEY_F:
					flashlight.visible = not flashlight.visible
				KEY_E:
					if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
						if _held_item != null:
							_throw_held_item()
						else:
							_try_pickup()
		return

	if event is InputEventMouseButton:
		var mouse_btn := event as InputEventMouseButton
		if mouse_btn.pressed and mouse_btn.button_index == MOUSE_BUTTON_LEFT:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			elif _held_item != null:
				_throw_held_item()


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta

	var input_x: float = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	var input_z: float = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	var move_dir: Vector3 = (transform.basis * Vector3(input_x, 0.0, input_z)).normalized()
	var target_speed: float = sprint_speed if Input.is_physical_key_pressed(KEY_SHIFT) else walk_speed

	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and move_dir != Vector3.ZERO:
		velocity.x = move_dir.x * target_speed
		velocity.z = move_dir.z * target_speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, target_speed * 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, target_speed * 12.0 * delta)

	move_and_slide()

	if _held_item != null:
		if not is_instance_valid(_held_item) or _held_item.is_collected:
			_held_item = null
		else:
			var blend: float = clampf(hold_follow_speed * delta, 0.0, 1.0)
			_held_item.global_position = _held_item.global_position.lerp(hold_point.global_position, blend)
			_held_item.global_basis = _held_item.global_basis.orthonormalized().slerp(
				hold_point.global_basis.orthonormalized(),
				blend
			)
		_looked_item = null
	else:
		_looked_item = _detect_debris()

	_update_prompt()


func _detect_debris() -> DebrisItem:
	if not interact_ray.is_colliding():
		return null
	var collider: Object = interact_ray.get_collider()
	if collider is DebrisItem:
		var item := collider as DebrisItem
		if not item.is_collected:
			return item
	return null


func _try_pickup() -> void:
	var item: DebrisItem = _detect_debris()
	if item == null:
		return
	_held_item = item
	_held_item.pickup()
	_looked_item = null
	_update_prompt()


func _throw_held_item() -> void:
	if _held_item == null or not is_instance_valid(_held_item):
		_held_item = null
		_update_prompt()
		return

	var throw_dir: Vector3 = (-camera.global_transform.basis.z + Vector3(0.0, 0.2, 0.0)).normalized()
	var throw_vel: Vector3 = velocity * 0.35 + throw_dir * throw_speed
	var spin: Vector3 = Vector3(
		randf_range(-2.5, 2.5),
		randf_range(-2.5, 2.5),
		randf_range(-2.5, 2.5)
	)
	_held_item.release(throw_vel, spin)
	_held_item = null
	_update_prompt()


func _update_prompt() -> void:
	if _held_item != null and is_instance_valid(_held_item):
		prompt_label.text = "[E / 左键] 丢出 %s" % _held_item.display_name
		prompt_label.visible = true
	elif _looked_item != null and is_instance_valid(_looked_item):
		prompt_label.text = "[E] 拾取 %s" % _looked_item.display_name
		prompt_label.visible = true
	else:
		prompt_label.visible = false
