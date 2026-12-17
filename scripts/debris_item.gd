class_name DebrisItem
extends RigidBody3D

@export var display_name: String = "轮胎"

var is_collected: bool = false

var _saved_collision_layer: int = 4
var _saved_collision_mask: int = 7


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
