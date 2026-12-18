class_name TrafficVehicle
extends Node3D

signal player_hit(vehicle: TrafficVehicle, player_node: Node3D)
signal near_miss(vehicle: TrafficVehicle, player_node: Node3D)

@export var fast_speed: float = 21.0
@export var safe_speed: float = 10.5
@export var end_z: float = -25.5

@onready var body_mesh: MeshInstance3D = $BodyMesh
@onready var cabin_mesh: MeshInstance3D = $CabinMesh
@onready var hit_area: Area3D = $HitArea

var is_road_blocked: bool = false
var target_lane_x: float = 0.25
var current_speed: float = 21.0

var _honked: bool = false
var _hit_emitted: bool = false
var _player_ref: Node3D = null


func _ready() -> void:
	if hit_area != null:
		hit_area.body_entered.connect(_on_hit_area_body_entered)


func setup(start_pos: Vector3, lane_x: float, road_blocked: bool, body_color: Color, player_node: Node3D) -> void:
	global_position = start_pos
	target_lane_x = lane_x
	is_road_blocked = road_blocked
	current_speed = safe_speed if road_blocked else fast_speed
	_player_ref = player_node
	_apply_body_color(body_color)


func set_road_blocked(blocked: bool, lane_x: float) -> void:
	is_road_blocked = blocked
	target_lane_x = lane_x


func _physics_process(delta: float) -> void:
	var desired_speed := safe_speed if is_road_blocked else fast_speed
	current_speed = move_toward(current_speed, desired_speed, 16.0 * delta)
	global_position.z -= current_speed * delta

	var prev_x := global_position.x
	global_position.x = move_toward(global_position.x, target_lane_x, 4.8 * delta)
	var lateral_vel := (global_position.x - prev_x) / maxf(delta, 0.001)
	rotation.y = lerpf(rotation.y, clampf(-lateral_vel * 0.04, -0.18, 0.18), 1.0 - exp(-10.0 * delta))

	if not is_road_blocked and not _honked and _player_ref != null and is_instance_valid(_player_ref):
		var dz := absf(global_position.z - _player_ref.global_position.z)
		var dx := absf(global_position.x - _player_ref.global_position.x)
		if dz < 7.5 and dx < 4.5:
			_honked = true
			near_miss.emit(self, _player_ref)

	if global_position.z <= end_z:
		queue_free()


func _on_hit_area_body_entered(body: Node3D) -> void:
	if is_road_blocked or _hit_emitted:
		return
	if body.is_in_group("player"):
		_hit_emitted = true
		player_hit.emit(self, body)


func _apply_body_color(body_color: Color) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = body_color
	mat.metallic = 0.25
	mat.roughness = 0.42
	if body_mesh != null:
		body_mesh.material_override = mat
	if cabin_mesh != null:
		cabin_mesh.material_override = mat
