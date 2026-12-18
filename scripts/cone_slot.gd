class_name ConeSlot
extends Area3D

signal cone_placed(slot: ConeSlot, used_item: DebrisItem)

@export var display_name: String = "封路锥桶点"

@onready var placeholder_group: Node3D = $PlaceholderGroup
@onready var placed_cone: Node3D = $PlacedCone

var is_filled: bool = false
var _pulse_t: float = 0.0
var _placeholder_mats: Array[StandardMaterial3D] = []


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	if placed_cone != null:
		placed_cone.visible = false
	_setup_placeholder_visuals()


func _process(delta: float) -> void:
	if is_filled or placeholder_group == null or not placeholder_group.visible:
		return
	_pulse_t += delta * 4.2
	var pulse := 0.52 + 0.38 * sin(_pulse_t)
	for mat in _placeholder_mats:
		var col := mat.albedo_color
		col.a = pulse
		mat.albedo_color = col
	var s := 1.0 + 0.05 * sin(_pulse_t)
	placeholder_group.scale = Vector3(s, 1.0, s)


func place_cone(used_item: DebrisItem = null) -> bool:
	if is_filled:
		return false

	is_filled = true
	collision_layer = 0
	collision_mask = 0
	set_deferred("monitoring", false)
	set_deferred("monitorable", false)

	if placeholder_group != null:
		placeholder_group.visible = false
	if placed_cone != null:
		placed_cone.visible = true

	if used_item != null and is_instance_valid(used_item):
		used_item.is_collected = true

	cone_placed.emit(self, used_item)

	if used_item != null and is_instance_valid(used_item):
		used_item.queue_free()

	get_tree().call_group("sfx", "play_collect")
	return true


func _on_body_entered(body: Node3D) -> void:
	if is_filled or not (body is DebrisItem):
		return
	var item := body as DebrisItem
	if item.debris_type != DebrisItem.DebrisType.CONE:
		return
	if item.is_held or item.is_collected:
		return
	call_deferred("place_cone", item)


func _setup_placeholder_visuals() -> void:
	if placeholder_group == null:
		return
	_placeholder_mats.clear()
	for child in placeholder_group.get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			if mi.name == "CenterPad":
				mat.albedo_color = Color(1.0, 0.65, 0.1, 0.25)
			else:
				mat.albedo_color = Color(1.0, 0.78, 0.18, 0.85)
			mi.material_override = mat
			_placeholder_mats.append(mat)
