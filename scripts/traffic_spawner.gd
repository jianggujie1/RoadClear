class_name TrafficSpawner
extends Node3D

signal incident_triggered
signal safety_state_changed(level: int, label_text: String)
signal near_miss_triggered(vehicle: TrafficVehicle)

enum SafetyLevel {
	DANGER = 0,
	PARTIAL = 1,
	SAFE = 2,
}

const SAFETY_LABELS: Dictionary = {
	SafetyLevel.DANGER: "危险 · 未封控",
	SafetyLevel.PARTIAL: "警戒 · 部分减速",
	SafetyLevel.SAFE: "安全 · 已绕行",
}

const CAR_COLORS: Array[Color] = [
	Color(0.22, 0.25, 0.30, 1.0),
	Color(0.66, 0.69, 0.72, 1.0),
	Color(0.14, 0.22, 0.38, 1.0),
	Color(0.42, 0.14, 0.14, 1.0),
	Color(0.76, 0.74, 0.68, 1.0),
	Color(0.18, 0.26, 0.24, 1.0),
]

@export var vehicle_scene: PackedScene = preload("res://scenes/traffic_vehicle.tscn")
@export var vehicle_scenes: Array[PackedScene] = []
@export var vehicle_weights: Array[float] = []
@export var danger_lane_x: float = 0.25
@export var safe_lane_x: float = -2.55
@export var spawn_z: float = 24.5
@export var end_z: float = -25.5
@export var spawn_interval_min: float = 3.0
@export var spawn_interval_max: float = 5.0
@export var initial_delay: float = 2.0
@export var max_active_vehicles: int = 5
@export var min_spawn_clearance_z: float = 11.0
@export var flare_safety_threshold: int = 1

var is_road_blocked: bool = false
var roadblock_ratio: float = 0.0
var active_flare_count: int = 0
var safety_level: int = SafetyLevel.DANGER

var _timer: float = 0.0
var _flare_poll_timer: float = 0.0
var _vehicles: Array[TrafficVehicle] = []
var _player: Node3D = null
var _last_emitted_level: int = -1
var _last_hit_msec: int = 0


func _ready() -> void:
	_timer = initial_delay
	_player = get_tree().get_first_node_in_group("player") as Node3D
	_refresh_flare_count()
	_recompute_safety_state(true)


func set_road_blocked(blocked: bool) -> void:
	is_road_blocked = blocked
	if blocked:
		roadblock_ratio = 1.0
	_broadcast_protection()
	_recompute_safety_state(false)


func set_roadblock_ratio(ratio: float) -> void:
	roadblock_ratio = clampf(ratio, 0.0, 1.0)
	if roadblock_ratio >= 1.0:
		is_road_blocked = true
	_broadcast_protection()
	_recompute_safety_state(false)


func get_safety_level() -> int:
	return safety_level


func get_safety_label() -> String:
	return str(SAFETY_LABELS.get(safety_level, "未知"))


func get_active_flare_count() -> int:
	return active_flare_count


func _process(delta: float) -> void:
	_flare_poll_timer -= delta
	if _flare_poll_timer <= 0.0:
		_flare_poll_timer = 0.25
		_refresh_flare_count()
		_recompute_safety_state(false)

	_timer -= delta
	if _timer <= 0.0:
		if _can_spawn_now():
			_spawn_vehicle()
		var mult := 1.28 if is_road_blocked else (1.12 if safety_level == SafetyLevel.PARTIAL else 1.0)
		_timer = randf_range(spawn_interval_min, spawn_interval_max) * mult


func _can_spawn_now() -> bool:
	_prune_vehicles()
	if _vehicles.size() >= max_active_vehicles:
		return false
	for v in _vehicles:
		if absf(v.global_position.z - spawn_z) < min_spawn_clearance_z:
			return false
	return true


func _pick_vehicle_scene() -> PackedScene:
	var pool: Array[PackedScene] = []
	for s in vehicle_scenes:
		if s != null:
			pool.append(s)

	if pool.is_empty():
		return vehicle_scene

	if vehicle_weights.size() == pool.size():
		var total_w := 0.0
		for w in vehicle_weights:
			total_w += maxf(w, 0.0)
		if total_w > 0.001:
			var roll := randf() * total_w
			var acc := 0.0
			for i in pool.size():
				acc += maxf(vehicle_weights[i], 0.0)
				if roll <= acc:
					return pool[i]

	return pool[randi() % pool.size()]


func _spawn_vehicle() -> void:
	var chosen_scene := _pick_vehicle_scene()
	if chosen_scene == null:
		return
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node3D

	var vehicle := chosen_scene.instantiate() as TrafficVehicle
	if vehicle == null:
		return
	add_child(vehicle)

	var lane_x := _get_target_lane_x()
	var color := CAR_COLORS[randi() % CAR_COLORS.size()]
	vehicle.end_z = end_z
	vehicle.setup(
		Vector3(lane_x, 0.0, spawn_z),
		lane_x,
		is_road_blocked,
		color,
		_player,
		roadblock_ratio,
		safe_lane_x,
		danger_lane_x
	)
	vehicle.player_hit.connect(_on_vehicle_player_hit)
	vehicle.near_miss.connect(_on_vehicle_near_miss)
	vehicle.passed_by.connect(_on_vehicle_passed_by)
	_vehicles.append(vehicle)


func _broadcast_protection() -> void:
	_prune_vehicles()
	var lane_x := _get_target_lane_x()
	for v in _vehicles:
		v.set_road_protection(is_road_blocked, roadblock_ratio, lane_x)


func _get_target_lane_x() -> float:
	if is_road_blocked or active_flare_count >= flare_safety_threshold or roadblock_ratio >= 0.5:
		return safe_lane_x
	if roadblock_ratio > 0.0:
		return lerpf(danger_lane_x, safe_lane_x, roadblock_ratio * 0.6)
	return danger_lane_x


func _refresh_flare_count() -> void:
	var count := 0
	for node in get_tree().get_nodes_in_group("road_flares"):
		if not is_instance_valid(node):
			continue
		var lit_val: Variant = node.get("is_lit")
		if lit_val == null or bool(lit_val):
			count += 1
	active_flare_count = count


func _recompute_safety_state(force_emit: bool) -> void:
	var next_level := SafetyLevel.DANGER
	if is_road_blocked:
		next_level = SafetyLevel.SAFE
	elif roadblock_ratio > 0.0 or active_flare_count >= flare_safety_threshold:
		next_level = SafetyLevel.PARTIAL

	safety_level = next_level
	if force_emit or next_level != _last_emitted_level:
		_last_emitted_level = next_level
		safety_state_changed.emit(next_level, get_safety_label())


func _prune_vehicles() -> void:
	var alive: Array[TrafficVehicle] = []
	for v in _vehicles:
		if is_instance_valid(v):
			alive.append(v)
	_vehicles = alive


func _on_vehicle_passed_by(_vehicle: TrafficVehicle, _player_node: Node3D) -> void:
	var sfx := get_tree().get_first_node_in_group("sfx")
	if sfx != null and sfx.has_method("play_pass_by"):
		sfx.call("play_pass_by")


func _on_vehicle_near_miss(vehicle: TrafficVehicle, player_node: Node3D) -> void:
	var sfx := get_tree().get_first_node_in_group("sfx")
	if sfx != null and sfx.has_method("play_horn"):
		sfx.call("play_horn")
	if player_node != null and player_node.has_method("add_trauma"):
		player_node.call("add_trauma", 0.09)
	near_miss_triggered.emit(vehicle)


func _on_vehicle_player_hit(vehicle: TrafficVehicle, player_node: Node3D) -> void:
	if is_road_blocked:
		return
	var now_msec := Time.get_ticks_msec()
	if now_msec - _last_hit_msec < 650:
		return
	_last_hit_msec = now_msec

	if player_node != null and player_node.has_method("on_traffic_hit"):
		var push_dir := 1.0 if player_node.global_position.x >= vehicle.global_position.x - 0.15 else -1.0
		player_node.call("on_traffic_hit", push_dir)
		# Keep player safely above asphalt surface after impulse
		if player_node.global_position.y < 0.02:
			player_node.global_position.y = 0.05

	_play_crash_sfx()
	incident_triggered.emit()


func _play_crash_sfx() -> void:
	var sfx := get_tree().get_first_node_in_group("sfx")
	if sfx != null and sfx.has_method("play_impact"):
		sfx.call("play_impact", "metal", 0.95)
