class_name TrafficVehicle
extends Node3D

signal player_hit(vehicle: TrafficVehicle, player_node: Node3D)
signal near_miss(vehicle: TrafficVehicle, player_node: Node3D)
signal passed_by(vehicle: TrafficVehicle, player_node: Node3D)

@export var fast_speed: float = 21.0
@export var safe_speed: float = 10.5
@export var brake_speed: float = 6.2
@export var end_z: float = -25.5
@export var flare_detect_distance: float = 18.0
@export var max_decel: float = 18.0
@export var max_accel: float = 8.0
@export var lane_change_speed: float = 5.0
@export var tint_body_mesh: bool = true
@export var wheelbase_pitch_strength: float = 0.045
@export var horn_distance_z: float = 8.5
@export var horn_distance_x: float = 4.6
@export var pass_by_distance_z: float = 3.2
@export var brake_emission_boost: float = 4.2

var is_road_blocked: bool = false
var roadblock_ratio: float = 0.0
var target_lane_x: float = 0.25
var danger_lane_x: float = 0.25
var safe_lane_x: float = -2.55
var current_speed: float = 21.0
var is_braking: bool = false

var _visual_root: Node3D
var _body_mesh: MeshInstance3D
var _cabin_mesh: MeshInstance3D
var _hit_area: Area3D
var _taillight_mats: Array[StandardMaterial3D] = []
var _headlight_beam: SpotLight3D
var _honked: bool = false
var _passed_emitted: bool = false
var _hit_emitted: bool = false
var _player_ref: Node3D = null
var _brake_blend: float = 0.0
var _pitch_angle: float = 0.0
var _flare_check_timer: float = 0.0
var _flare_ahead: bool = false
var _base_headlight_energy: float = 3.2


func _ready() -> void:
	_visual_root = get_node_or_null("VisualRoot") as Node3D
	_body_mesh = get_node_or_null("BodyMesh") as MeshInstance3D
	_cabin_mesh = get_node_or_null("CabinMesh") as MeshInstance3D
	_hit_area = get_node_or_null("HitArea") as Area3D
	_headlight_beam = get_node_or_null("HeadlightBeam") as SpotLight3D
	if _headlight_beam != null:
		_base_headlight_energy = _headlight_beam.light_energy

	_setup_taillight_materials()

	if _hit_area != null:
		_hit_area.body_entered.connect(_on_hit_area_body_entered)


func setup(
	start_pos: Vector3,
	lane_x: float,
	road_blocked: bool,
	body_color: Color,
	player_node: Node3D,
	initial_ratio: float = 0.0,
	safe_lane: float = -2.55,
	danger_lane: float = 0.25
) -> void:
	global_position = start_pos
	target_lane_x = lane_x
	safe_lane_x = safe_lane
	danger_lane_x = danger_lane
	is_road_blocked = road_blocked
	roadblock_ratio = 1.0 if road_blocked else clampf(initial_ratio, 0.0, 1.0)
	current_speed = _compute_desired_speed(false)
	_player_ref = player_node
	_apply_body_color(body_color)


func set_road_blocked(blocked: bool, lane_x: float) -> void:
	is_road_blocked = blocked
	roadblock_ratio = 1.0 if blocked else 0.0
	target_lane_x = lane_x


func set_road_protection(blocked: bool, ratio: float, lane_x: float) -> void:
	is_road_blocked = blocked
	roadblock_ratio = 1.0 if blocked else clampf(ratio, 0.0, 1.0)
	target_lane_x = lane_x


func _physics_process(delta: float) -> void:
	_flare_check_timer -= delta
	if _flare_check_timer <= 0.0:
		_flare_check_timer = 0.12
		_flare_ahead = _detect_flare_ahead()

	var effective_safe := is_road_blocked or _flare_ahead or roadblock_ratio >= 0.99
	var desired_lane := safe_lane_x if (is_road_blocked or _flare_ahead or roadblock_ratio >= 0.5) else danger_lane_x
	if not is_road_blocked and roadblock_ratio > 0.0 and roadblock_ratio < 0.5 and not _flare_ahead:
		desired_lane = lerpf(danger_lane_x, safe_lane_x, roadblock_ratio * 0.6)
	target_lane_x = desired_lane

	var desired_speed := _compute_desired_speed(_flare_ahead)
	var prev_speed := current_speed
	var rate := max_decel if desired_speed < current_speed else max_accel
	current_speed = move_toward(current_speed, desired_speed, rate * delta)

	var decel := (prev_speed - current_speed) / maxf(delta, 0.001)
	is_braking = decel > 1.2 or (_flare_ahead and current_speed <= brake_speed + 2.5)
	_brake_blend = move_toward(_brake_blend, 1.0 if is_braking else 0.0, 7.0 * delta)

	# Move forward along -Z
	global_position.z -= current_speed * delta

	var prev_x := global_position.x
	global_position.x = move_toward(global_position.x, target_lane_x, lane_change_speed * delta)
	var lateral_vel := (global_position.x - prev_x) / maxf(delta, 0.001)
	var yaw := clampf(-lateral_vel * 0.042, -0.20, 0.20)
	rotation.y = lerpf(rotation.y, yaw, 1.0 - exp(-10.0 * delta))

	# Subtle suspension pitch (nose dive on braking, gentle squat on acceleration)
	var target_pitch := clampf(-decel * wheelbase_pitch_strength * 0.06, -0.045, 0.025)
	_pitch_angle = lerpf(_pitch_angle, target_pitch, 1.0 - exp(-12.0 * delta))
	if _visual_root != null:
		_visual_root.rotation.x = _pitch_angle
		_visual_root.rotation.z = lerpf(_visual_root.rotation.z, clampf(lateral_vel * 0.012, -0.04, 0.04), 1.0 - exp(-8.0 * delta))
	else:
		rotation.x = _pitch_angle

	_update_lights()
	_check_player_proximity(effective_safe)

	if global_position.z <= end_z:
		queue_free()


func _compute_desired_speed(has_flare: bool) -> float:
	if is_road_blocked:
		return minf(safe_speed, brake_speed + 1.5) if has_flare else safe_speed
	if has_flare:
		return brake_speed
	if roadblock_ratio > 0.0:
		return lerpf(fast_speed, safe_speed, roadblock_ratio * 0.85)
	return fast_speed


func _detect_flare_ahead() -> bool:
	var flares := get_tree().get_nodes_in_group("road_flares")
	if flares.is_empty():
		return false
	for node in flares:
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		var flare := node as Node3D
		var lit_val: Variant = flare.get("is_lit")
		if lit_val != null and not bool(lit_val):
			continue
		var detect_r := flare_detect_distance
		var radius_val: Variant = flare.get("safety_radius")
		if radius_val != null:
			detect_r = maxf(detect_r, float(radius_val))

		# Vehicle travels toward -Z, so flare ahead has flare.z < vehicle.z
		var ahead_dz := global_position.z - flare.global_position.z
		var dx := absf(global_position.x - flare.global_position.x)
		if ahead_dz >= -3.5 and ahead_dz <= detect_r and dx <= 6.2:
			return true
	return false


func _check_player_proximity(is_protected: bool) -> void:
	if _player_ref == null or not is_instance_valid(_player_ref):
		return
	var dz := global_position.z - _player_ref.global_position.z
	var dx := absf(global_position.x - _player_ref.global_position.x)

	if not _passed_emitted and absf(dz) <= pass_by_distance_z and dx <= 8.0:
		_passed_emitted = true
		passed_by.emit(self, _player_ref)

	if not is_protected and not _honked and dz > -1.0 and dz <= horn_distance_z and dx <= horn_distance_x:
		_honked = true
		near_miss.emit(self, _player_ref)


func _on_hit_area_body_entered(body: Node3D) -> void:
	if is_road_blocked or _hit_emitted:
		return
	if body.is_in_group("player"):
		_hit_emitted = true
		player_hit.emit(self, body)


func _setup_taillight_materials() -> void:
	_taillight_mats.clear()
	for node_name in ["TaillightL", "TaillightR"]:
		var light_mesh := get_node_or_null(node_name) as MeshInstance3D
		if light_mesh == null:
			continue
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.92, 0.08, 0.08, 1.0)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.12, 0.08, 1.0)
		mat.emission_energy_multiplier = 1.15
		mat.roughness = 0.25
		light_mesh.material_override = mat
		_taillight_mats.append(mat)


func _update_lights() -> void:
	var tail_energy := lerpf(1.1, brake_emission_boost, _brake_blend)
	var tail_col := Color(0.88, 0.10, 0.08).lerp(Color(1.0, 0.06, 0.04), _brake_blend)
	for mat in _taillight_mats:
		mat.emission = tail_col
		mat.emission_energy_multiplier = tail_energy

	if _headlight_beam != null:
		# Subtle headlight dip when braking hard
		_headlight_beam.light_energy = _base_headlight_energy * (1.0 - _brake_blend * 0.12)


func _apply_body_color(body_color: Color) -> void:
	if not tint_body_mesh:
		return
	if _body_mesh == null and _cabin_mesh == null:
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = body_color
	mat.metallic = 0.28
	mat.roughness = 0.38
	if _body_mesh != null:
		_body_mesh.material_override = mat
	if _cabin_mesh != null:
		_cabin_mesh.material_override = mat
