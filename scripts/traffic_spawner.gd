class_name TrafficSpawner
extends Node3D

signal incident_triggered

const CAR_COLORS: Array[Color] = [
	Color(0.22, 0.25, 0.3, 1.0),
	Color(0.62, 0.65, 0.68, 1.0),
	Color(0.14, 0.2, 0.34, 1.0),
	Color(0.38, 0.14, 0.14, 1.0),
	Color(0.74, 0.72, 0.68, 1.0),
]

@export var vehicle_scene: PackedScene = preload("res://scenes/traffic_vehicle.tscn")
@export var danger_lane_x: float = 0.25
@export var safe_lane_x: float = -2.55
@export var spawn_z: float = 24.5
@export var end_z: float = -25.5
@export var spawn_interval_min: float = 3.0
@export var spawn_interval_max: float = 5.0
@export var initial_delay: float = 2.0

var is_road_blocked: bool = false
var _timer: float = 0.0
var _vehicles: Array[TrafficVehicle] = []
var _player: Node3D = null


func _ready() -> void:
	_timer = initial_delay
	_player = get_tree().get_first_node_in_group("player") as Node3D


func set_road_blocked(blocked: bool) -> void:
	is_road_blocked = blocked
	var lane_x := safe_lane_x if blocked else danger_lane_x
	var alive: Array[TrafficVehicle] = []
	for v in _vehicles:
		if is_instance_valid(v):
			v.set_road_blocked(blocked, lane_x)
			alive.append(v)
	_vehicles = alive


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		_spawn_vehicle()
		var mult := 1.25 if is_road_blocked else 1.0
		_timer = randf_range(spawn_interval_min, spawn_interval_max) * mult


func _spawn_vehicle() -> void:
	if vehicle_scene == null:
		return
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node3D

	var alive: Array[TrafficVehicle] = []
	for v in _vehicles:
		if is_instance_valid(v):
			alive.append(v)
	_vehicles = alive

	var vehicle := vehicle_scene.instantiate() as TrafficVehicle
	if vehicle == null:
		return
	add_child(vehicle)

	var lane_x := safe_lane_x if is_road_blocked else danger_lane_x
	var color := CAR_COLORS[randi() % CAR_COLORS.size()]
	vehicle.end_z = end_z
	vehicle.setup(Vector3(lane_x, 0.0, spawn_z), lane_x, is_road_blocked, color, _player)
	vehicle.player_hit.connect(_on_vehicle_player_hit)
	vehicle.near_miss.connect(_on_vehicle_near_miss)
	_vehicles.append(vehicle)


func _on_vehicle_near_miss(_vehicle: TrafficVehicle, player_node: Node3D) -> void:
	get_tree().call_group("sfx", "play_horn")
	if player_node != null and player_node.has_method("add_trauma"):
		player_node.add_trauma(0.08)


func _on_vehicle_player_hit(vehicle: TrafficVehicle, player_node: Node3D) -> void:
	if is_road_blocked:
		return
	if player_node != null and player_node.has_method("on_traffic_hit"):
		var push_dir := 1.0 if player_node.global_position.x >= vehicle.global_position.x - 0.15 else -1.0
		player_node.on_traffic_hit(push_dir)
	get_tree().call_group("sfx", "play_impact", 0.95, 10.0)
	incident_triggered.emit()
