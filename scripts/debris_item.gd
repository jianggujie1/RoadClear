class_name DebrisItem
extends RigidBody3D

enum DebrisType {
	TIRE,
	CONE,
	CRATE,
	OTHER,
}

const DEFAULT_NAMES: Dictionary = {
	DebrisType.TIRE: "轮胎",
	DebrisType.CONE: "反光锥桶",
	DebrisType.CRATE: "货箱",
	DebrisType.OTHER: "散落物",
}

@export var debris_type: DebrisType = DebrisType.TIRE
@export var display_name: String = ""
@export var counts_for_cleanup: bool = true

var is_collected: bool = false
var is_held: bool = false

var _saved_collision_layer: int = 4
var _saved_collision_mask: int = 7
var _can_emit_impact: bool = false
var _last_impact_msec: int = 0
var _prev_speed: float = 0.0


func _ready() -> void:
	if display_name.is_empty():
		display_name = str(DEFAULT_NAMES.get(debris_type, "散落物"))
	contact_monitor = true
	max_contacts_reported = 2
	body_entered.connect(_on_body_entered)


func _physics_process(_delta: float) -> void:
	if not freeze:
		_prev_speed = linear_velocity.length()


func pickup() -> void:
	is_held = true
	_can_emit_impact = false
	_saved_collision_layer = collision_layer
	_saved_collision_mask = collision_mask
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	collision_layer = 0
	collision_mask = 0
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO


func release(throw_velocity: Vector3, spin: Vector3) -> void:
	is_held = false
	_can_emit_impact = true
	_prev_speed = throw_velocity.length()
	collision_layer = _saved_collision_layer
	collision_mask = _saved_collision_mask
	freeze = false
	linear_velocity = throw_velocity
	angular_velocity = spin


func _on_body_entered(_body: Node) -> void:
	if not _can_emit_impact or is_held or is_collected:
		return
	var now_msec := Time.get_ticks_msec()
	if now_msec - _last_impact_msec < 180:
		return
	var impact_speed := maxf(_prev_speed, linear_velocity.length())
	if impact_speed < 2.2:
		return
	_last_impact_msec = now_msec
	var strength := clampf((impact_speed - 2.0) / 8.0, 0.15, 1.0)
	get_tree().call_group("sfx", "play_impact", strength, mass)
	if mass >= 5.0 or impact_speed >= 5.5:
		get_tree().call_group("player", "add_trauma", clampf(strength * 0.16, 0.05, 0.18))
