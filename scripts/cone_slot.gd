class_name ConeSlot
extends Area3D

signal cone_placed(slot: ConeSlot, used_item: DebrisItem)

@export var display_name: String = "封路锥桶点"
@export var guide_shader: Shader
@export var guide_color: Color = Color(1.0, 0.72, 0.14, 0.92)
@export var guide_secondary_color: Color = Color(1.0, 0.42, 0.06, 0.24)
@export var border_color: Color = Color(1.0, 0.78, 0.18, 0.88)

var is_filled: bool = false

var _placeholder_group: Node3D
var _placed_cone: Node3D
var _pulse_t: float = 0.0
var _border_mats: Array[StandardMaterial3D] = []
var _pad_shader_mat: ShaderMaterial
var _pad_std_mat: StandardMaterial3D
var _placed_base_scale: Vector3 = Vector3.ONE
var _placed_base_pos: Vector3 = Vector3.ZERO
var _snap_tween: Tween


func _ready() -> void:
	_placeholder_group = get_node_or_null("PlaceholderGroup") as Node3D
	_placed_cone = get_node_or_null("PlacedCone") as Node3D

	body_entered.connect(_on_body_entered)
	if _placed_cone != null:
		_placed_base_scale = _placed_cone.scale
		_placed_base_pos = _placed_cone.position
		_placed_cone.visible = false
	_setup_placeholder_visuals()


func _process(delta: float) -> void:
	if is_filled or _placeholder_group == null or not _placeholder_group.visible:
		return
	_pulse_t += delta * 4.2
	var wave := sin(_pulse_t)
	var pulse_alpha := 0.50 + 0.38 * wave
	for mat in _border_mats:
		var col := mat.albedo_color
		col.a = pulse_alpha
		mat.albedo_color = col
	if _pad_std_mat != null:
		var pad_col := _pad_std_mat.albedo_color
		pad_col.a = 0.18 + 0.14 * wave
		_pad_std_mat.albedo_color = pad_col
	if _pad_shader_mat != null:
		_pad_shader_mat.set_shader_parameter("intensity", 1.15 + 0.45 * wave)

	var s := 1.0 + 0.045 * wave
	_placeholder_group.scale = Vector3(s, 1.0, s)


func set_guide_visible(visible_state: bool) -> void:
	if _placeholder_group == null:
		return
	_placeholder_group.visible = visible_state and not is_filled


func place_cone(used_item: DebrisItem = null) -> bool:
	if is_filled:
		return false

	is_filled = true
	collision_layer = 0
	collision_mask = 0
	set_deferred("monitoring", false)
	set_deferred("monitorable", false)

	if _placeholder_group != null:
		_placeholder_group.visible = false
	_play_snap_in_animation()

	if used_item != null and is_instance_valid(used_item):
		used_item.is_collected = true

	cone_placed.emit(self, used_item)

	if used_item != null and is_instance_valid(used_item):
		used_item.queue_free()

	_play_cone_snap_sfx()
	return true


func _play_snap_in_animation() -> void:
	if _placed_cone == null:
		return
	_placed_cone.visible = true
	_placed_cone.scale = Vector3(
		_placed_base_scale.x * 0.48,
		_placed_base_scale.y * 1.42,
		_placed_base_scale.z * 0.48
	)
	_placed_cone.position = _placed_base_pos + Vector3(0.0, 0.28, 0.0)

	if _snap_tween and _snap_tween.is_valid():
		_snap_tween.kill()
	_snap_tween = create_tween().set_parallel(true)
	_snap_tween.tween_property(_placed_cone, "scale", _placed_base_scale, 0.28)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_snap_tween.tween_property(_placed_cone, "position", _placed_base_pos, 0.22)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _play_cone_snap_sfx() -> void:
	var sfx := get_tree().get_first_node_in_group("sfx")
	if sfx == null:
		return
	if sfx.has_method("play_cone_snap"):
		sfx.call("play_cone_snap")
	elif sfx.has_method("play_collect"):
		sfx.call("play_collect")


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
	if _placeholder_group == null:
		return
	_border_mats.clear()
	_pad_shader_mat = null
	_pad_std_mat = null

	var shader_to_use := guide_shader
	if shader_to_use == null and ResourceLoader.exists("res://shaders/hazard_glow.gdshader"):
		shader_to_use = load("res://shaders/hazard_glow.gdshader") as Shader

	for child in _placeholder_group.get_children():
		if not (child is MeshInstance3D):
			continue
		var mi := child as MeshInstance3D
		if mi.name == "CenterPad":
			if shader_to_use != null:
				_pad_shader_mat = ShaderMaterial.new()
				_pad_shader_mat.shader = shader_to_use
				_pad_shader_mat.set_shader_parameter("glow_color", guide_color)
				_pad_shader_mat.set_shader_parameter("secondary_color", guide_secondary_color)
				_pad_shader_mat.set_shader_parameter("scroll_speed", 0.65)
				_pad_shader_mat.set_shader_parameter("pulse_speed", 4.0)
				_pad_shader_mat.set_shader_parameter("stripe_density", 5.0)
				_pad_shader_mat.set_shader_parameter("border_width", 0.14)
				_pad_shader_mat.set_shader_parameter("edge_fade", 0.08)
				_pad_shader_mat.set_shader_parameter("fill_alpha", 0.30)
				_pad_shader_mat.set_shader_parameter("intensity", 1.35)
				_pad_shader_mat.set_shader_parameter("chevron_mode", false)
				mi.material_override = _pad_shader_mat
			else:
				_pad_std_mat = StandardMaterial3D.new()
				_pad_std_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				_pad_std_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				_pad_std_mat.albedo_color = Color(guide_color.r, guide_color.g, guide_color.b, 0.25)
				mi.material_override = _pad_std_mat
		else:
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = border_color
			mi.material_override = mat
			_border_mats.append(mat)
