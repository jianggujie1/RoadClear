extends Node3D

@export var sedan_node: Node3D
@export var van_node: Node3D


func _ready() -> void:
	var wreck_type := "sedan"
	var gs := get_node_or_null("/root/GameSettings")
	if gs != null and gs.has_method("get_shift_data"):
		var data: Dictionary = gs.call("get_shift_data")
		wreck_type = str(data.get("wreck_type", "sedan"))

	var use_van := (wreck_type == "van")
	_set_wreck_active(sedan_node, not use_van)
	_set_wreck_active(van_node, use_van)


func _set_wreck_active(node: Node3D, active: bool) -> void:
	if node == null:
		return
	node.visible = active
	if node is CollisionObject3D:
		var co := node as CollisionObject3D
		co.collision_layer = 1 if active else 0
	for child in node.get_children():
		if child is CollisionShape3D:
			(child as CollisionShape3D).disabled = not active
		elif child is CPUParticles3D:
			(child as CPUParticles3D).emitting = active
		elif child is Light3D:
			(child as Light3D).visible = active
