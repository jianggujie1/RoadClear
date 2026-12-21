class_name DebrisItem
extends RigidBody3D

enum DebrisType {
	TIRE,
	CONE,
	CRATE,
	OTHER,
}

enum WeightClass {
	LIGHT,
	MEDIUM,
	HEAVY,
}

enum ItemCategory {
	CONE,
	TIRE,
	CRATE,
	OIL_DRUM,
	BUMPER,
	TRIANGLE,
	MISC,
}

const DEFAULT_NAMES: Dictionary = {
	ItemCategory.CONE: "反光锥桶",
	ItemCategory.TIRE: "破损轮胎",
	ItemCategory.CRATE: "散落货箱",
	ItemCategory.OIL_DRUM: "危险油桶",
	ItemCategory.BUMPER: "脱落保险杠",
	ItemCategory.TRIANGLE: "警示三脚架",
	ItemCategory.MISC: "道路散落物",
}

const DEFAULT_WEIGHT_LABELS: Dictionary = {
	WeightClass.LIGHT: "轻型",
	WeightClass.MEDIUM: "中型",
	WeightClass.HEAVY: "重型",
}

const DEFAULT_SCORES: Dictionary = {
	ItemCategory.CONE: 100,
	ItemCategory.TRIANGLE: 120,
	ItemCategory.CRATE: 150,
	ItemCategory.TIRE: 180,
	ItemCategory.BUMPER: 220,
	ItemCategory.OIL_DRUM: 250,
	ItemCategory.MISC: 120,
}

const DEFAULT_MATERIALS: Dictionary = {
	ItemCategory.CONE: "plastic",
	ItemCategory.TIRE: "rubber",
	ItemCategory.CRATE: "wood",
	ItemCategory.OIL_DRUM: "metal",
	ItemCategory.BUMPER: "plastic",
	ItemCategory.TRIANGLE: "metal",
	ItemCategory.MISC: "rubber",
}

@export var debris_type: DebrisType = DebrisType.TIRE
@export var item_category: ItemCategory = ItemCategory.MISC
@export var weight_class: WeightClass = WeightClass.MEDIUM
@export var display_name: String = ""
@export var score_value: int = 0
@export var material_sfx: String = ""
@export var counts_for_cleanup: bool = true

var is_collected: bool = false
var is_held: bool = false
var is_highlighted: bool = false

var _saved_collision_layer: int = 4
var _saved_collision_mask: int = 7
var _can_emit_impact: bool = false
var _last_impact_msec: int = 0
var _prev_speed: float = 0.0
var _cached_meshes: Array[MeshInstance3D] = []
var _meshes_cached: bool = false
var _highlight_mat: StandardMaterial3D


func _ready() -> void:
	add_to_group("debris")
	_infer_defaults()
	contact_monitor = true
	max_contacts_reported = 2
	body_entered.connect(_on_body_entered)

	# Allow impacts shortly after scene start without spawning noise.
	get_tree().create_timer(0.65).timeout.connect(_enable_impact_after_settle)


func _infer_defaults() -> void:
	if item_category == ItemCategory.MISC:
		match debris_type:
			DebrisType.CONE:
				item_category = ItemCategory.CONE
			DebrisType.TIRE:
				item_category = ItemCategory.TIRE
			DebrisType.CRATE:
				item_category = ItemCategory.CRATE
			_:
				var lower_name := (name + " " + display_name).to_lower()
				if lower_name.contains("drum") or lower_name.contains("油桶"):
					item_category = ItemCategory.OIL_DRUM
				elif lower_name.contains("bumper") or lower_name.contains("保险杠"):
					item_category = ItemCategory.BUMPER
				elif lower_name.contains("triangle") or lower_name.contains("三角"):
					item_category = ItemCategory.TRIANGLE

	if weight_class == WeightClass.MEDIUM:
		if item_category == ItemCategory.CONE or item_category == ItemCategory.TRIANGLE or mass <= 2.5:
			weight_class = WeightClass.LIGHT
		elif item_category == ItemCategory.TIRE or item_category == ItemCategory.OIL_DRUM or mass >= 7.0:
			weight_class = WeightClass.HEAVY

	if display_name.is_empty():
		display_name = str(DEFAULT_NAMES.get(item_category, "道路散落物"))
	if score_value <= 0:
		score_value = int(DEFAULT_SCORES.get(item_category, 120))
	if material_sfx.is_empty():
		material_sfx = str(DEFAULT_MATERIALS.get(item_category, "rubber"))


func _enable_impact_after_settle() -> void:
	if not is_held and not is_collected:
		_can_emit_impact = true


func _physics_process(_delta: float) -> void:
	if not freeze:
		_prev_speed = linear_velocity.length()


func get_weight_label() -> String:
	return str(DEFAULT_WEIGHT_LABELS.get(weight_class, "中型"))


func get_hold_sag() -> float:
	match weight_class:
		WeightClass.LIGHT:
			return 0.015
		WeightClass.MEDIUM:
			return 0.075
		WeightClass.HEAVY:
			return 0.155
	return 0.075


func get_follow_speed_factor() -> float:
	match weight_class:
		WeightClass.LIGHT:
			return 1.2
		WeightClass.MEDIUM:
			return 0.92
		WeightClass.HEAVY:
			return 0.65
	return 0.92


func get_throw_mass_factor() -> float:
	match weight_class:
		WeightClass.LIGHT:
			return 1.15
		WeightClass.MEDIUM:
			return 0.95
		WeightClass.HEAVY:
			return 0.78
	return 0.95


func get_prompt_text() -> String:
	return "[E / 左键] 拾取 %s · %s" % [display_name, get_weight_label()]


func set_highlighted(enabled: bool) -> void:
	if is_highlighted == enabled:
		return
	is_highlighted = enabled
	_ensure_meshes_cached()
	if enabled and _highlight_mat == null:
		_highlight_mat = StandardMaterial3D.new()
		_highlight_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_highlight_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_highlight_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_highlight_mat.albedo_color = Color(1.0, 0.80, 0.28, 0.20)
		_highlight_mat.cull_mode = BaseMaterial3D.CULL_BACK
		_highlight_mat.no_depth_test = false

	for mi in _cached_meshes:
		if is_instance_valid(mi):
			mi.material_overlay = _highlight_mat if enabled else null


func nudge(impulse: Vector3) -> void:
	if is_held or is_collected or freeze:
		return
	var scale_factor := 1.0
	match weight_class:
		WeightClass.LIGHT:
			scale_factor = 1.0
		WeightClass.MEDIUM:
			scale_factor = 0.5
		WeightClass.HEAVY:
			scale_factor = 0.2
	apply_central_impulse(impulse * scale_factor)


func pickup() -> void:
	is_held = true
	set_highlighted(false)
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
	if now_msec - _last_impact_msec < 160:
		return
	var impact_speed := maxf(_prev_speed, linear_velocity.length())
	if impact_speed < 1.8:
		return
	_last_impact_msec = now_msec
	var strength := clampf((impact_speed - 1.6) / 7.8, 0.14, 1.0)
	get_tree().call_group("sfx", "play_impact", material_sfx, strength)
	if weight_class == WeightClass.HEAVY or impact_speed >= 5.5:
		get_tree().call_group("player", "add_trauma", clampf(strength * 0.14, 0.04, 0.16))


func _ensure_meshes_cached() -> void:
	if _meshes_cached:
		return
	_meshes_cached = true
	_collect_meshes(self)


func _collect_meshes(node: Node) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			_cached_meshes.append(child as MeshInstance3D)
		_collect_meshes(child)
