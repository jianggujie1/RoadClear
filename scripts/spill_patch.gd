class_name SpillPatch
extends Area3D

signal cleaned(patch: SpillPatch)

enum SpillType {
	OIL,
	GLASS,
}

const DEFAULT_NAMES: Dictionary = {
	SpillType.OIL: "油污",
	SpillType.GLASS: "碎玻璃",
}

@export var spill_type: SpillType = SpillType.OIL
@export var display_name: String = ""
@export var clean_duration: float = 1.6
@export var patch_size: Vector2 = Vector2(1.9, 1.9)

@onready var patch_mesh: MeshInstance3D = $PatchMesh
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var sweep_particles: CPUParticles3D = $SweepParticles

var is_cleaned: bool = false
var _progress: float = 0.0
var _material: StandardMaterial3D
var _base_alpha: float = 0.88
var _sweep_active_this_frame: bool = false


func _ready() -> void:
	if display_name.is_empty():
		display_name = str(DEFAULT_NAMES.get(spill_type, "地面污渍"))

	_setup_visuals()
	_setup_collider()
	_setup_particles()


func _physics_process(_delta: float) -> void:
	if sweep_particles != null:
		sweep_particles.emitting = _sweep_active_this_frame and not is_cleaned
	_sweep_active_this_frame = false


func sweep(delta: float) -> bool:
	if is_cleaned:
		return true

	_sweep_active_this_frame = true
	_progress = minf(_progress + delta / maxf(clean_duration, 0.1), 1.0)

	var remaining := 1.0 - _progress
	if _material != null:
		var col := _material.albedo_color
		col.a = _base_alpha * remaining
		_material.albedo_color = col

	if _progress >= 1.0:
		_complete_clean()
		return true
	return false


func get_remaining_ratio() -> float:
	return clampf(1.0 - _progress, 0.0, 1.0)


func _complete_clean() -> void:
	if is_cleaned:
		return
	is_cleaned = true
	_sweep_active_this_frame = false
	collision_layer = 0
	monitorable = false
	if patch_mesh != null:
		patch_mesh.visible = false
	if sweep_particles != null:
		sweep_particles.emitting = false
	cleaned.emit(self)
	queue_free()


func _setup_visuals() -> void:
	if patch_mesh == null:
		return

	var plane := PlaneMesh.new()
	plane.size = patch_size
	patch_mesh.mesh = plane

	_material = StandardMaterial3D.new()
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_material.albedo_texture = _create_blob_texture(spill_type)

	if spill_type == SpillType.OIL:
		_base_alpha = 0.9
		_material.albedo_color = Color(0.05, 0.045, 0.065, _base_alpha)
		_material.metallic = 0.35
		_material.roughness = 0.12
	else:
		_base_alpha = 0.82
		_material.albedo_color = Color(0.76, 0.88, 0.96, _base_alpha)
		_material.metallic = 0.25
		_material.roughness = 0.15

	patch_mesh.material_override = _material


func _setup_collider() -> void:
	if collision_shape == null:
		return
	var box := BoxShape3D.new()
	box.size = Vector3(patch_size.x * 0.92, 0.1, patch_size.y * 0.92)
	collision_shape.shape = box


func _setup_particles() -> void:
	if sweep_particles == null:
		return
	var p_mat := StandardMaterial3D.new()
	p_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	p_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if spill_type == SpillType.OIL:
		p_mat.albedo_color = Color(0.18, 0.16, 0.2, 0.8)
	else:
		p_mat.albedo_color = Color(0.82, 0.92, 1.0, 0.85)

	var p_mesh := BoxMesh.new()
	p_mesh.size = Vector3(0.035, 0.035, 0.035)
	p_mesh.material = p_mat
	sweep_particles.mesh = p_mesh


func _create_blob_texture(kind: SpillType) -> ImageTexture:
	const TEX_SIZE := 64
	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	var center := Vector2(TEX_SIZE * 0.5, TEX_SIZE * 0.5)
	var max_r := TEX_SIZE * 0.46
	var rng := RandomNumberGenerator.new()
	rng.seed = 104729 if kind == SpillType.OIL else 224737

	for y in TEX_SIZE:
		for x in TEX_SIZE:
			var p := Vector2(float(x), float(y)) - center
			var angle := atan2(p.y, p.x)
			var wobble := 1.0 + 0.18 * sin(angle * 3.0 + 0.7) + 0.12 * cos(angle * 5.0 - 1.1)
			var dist := p.length() / (max_r * wobble)

			var alpha := 0.0
			if kind == SpillType.OIL:
				alpha = clampf(1.0 - smoothstep(0.42, 1.0, dist), 0.0, 1.0)
				var shade := 0.88 + rng.randf_range(-0.08, 0.08)
				img.set_pixel(x, y, Color(shade, shade, shade, alpha))
			else:
				var falloff := clampf(1.0 - smoothstep(0.35, 1.0, dist), 0.0, 1.0)
				var sparkle := rng.randf()
				if sparkle > 0.76 and falloff > 0.15:
					alpha = falloff
					img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
				else:
					alpha = falloff * 0.28
					img.set_pixel(x, y, Color(0.85, 0.92, 1.0, alpha))

	return ImageTexture.create_from_image(img)
