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

var is_collected: bool = false

var _saved_collision_layer: int = 4
var _saved_collision_mask: int = 7


func _ready() -> void:
	if display_name.is_empty():
		display_name = str(DEFAULT_NAMES.get(debris_type, "散落物"))


func pickup() -> void:
	_saved_collision_layer = collision_layer
	_saved_collision_mask = collision_mask
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	collision_layer = 0
	collision_mask = 0
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO


func release(throw_velocity: Vector3, spin: Vector3) -> void:
	collision_layer = _saved_collision_layer
	collision_mask = _saved_collision_mask
	freeze = false
	linear_velocity = throw_velocity
	angular_velocity = spin
