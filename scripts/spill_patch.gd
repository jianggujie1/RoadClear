class_name SpillPatch
extends Area3D

signal cleaned(patch: SpillPatch)

enum SpillType {
	OIL,
	GLASS,
	COOLANT,
}

const DEFAULT_NAMES: Dictionary = {
	SpillType.OIL: "油污",
	SpillType.GLASS: "碎玻璃",
	SpillType.COOLANT: "冷却液",
}

@export var spill_type: SpillType = SpillType.OIL
@export var display_name: String = ""
@export var clean_duration: float = 1.6
@export var patch_size: Vector2 = Vector2(1.9, 1.9)

@onready var patch_mesh: MeshInstance3D = $PatchMesh
@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var sweep_particles: CPUParticles3D = $SweepParticles

var is_cleaned: bool = false
var is_highlighted: bool = false

var _progress: float = 0.0
var _material: StandardMaterial3D
var _ring_mesh: MeshInstance3D
var _ring_material: StandardMaterial3D
var _base_alpha: float = 0.88
var _base_emission_energy: float = 0.0
var _sweep_active_this_frame: bool = false
var _particles_rest_pos: Vector3 = Vector3(0.0, 0.08, 0.0)


func _ready() -> void:
	add_to_group("spill_patches")
	if display_name.is_empty():
		display_name = str(DEFAULT_NAMES.get(spill_type, "地面污渍"))

	if sweep_particles != null:
		_particles_rest_pos = sweep_particles.position

	_setup_visuals()
	_setup_progress_ring()
	_setup_collider()
	_setup_particles()


func _physics_process(_delta: float) -> void:
	if sweep_particles != null:
		sweep_particles.emitting = _sweep_active_this_frame and not is_cleaned
	_sweep_active_this_frame = false


func sweep(delta: float, world_hit_pos: Vector3 = Vector3.INF) -> bool:
	if is_cleaned:
		return true

	_sweep_active_this_frame = true
	if sweep_particles != null and world_hit_pos.is_finite():
		sweep_particles.global_position = world_hit_pos + Vector3(0.0, 0.06, 0.0)
	elif sweep_particles != null:
		sweep_particles.position = _particles_rest_pos

	_progress = minf(_progress + delta / maxf(clean_duration, 0.1), 1.0)

	var remaining := 1.0 - _progress
	if _material != null:
		var col := _material.albedo_color
		col.a = _base_alpha * lerpf(0.08, 1.0, remaining)
		_material.albedo_color = col
	if patch_mesh != null:
		var s := lerpf(0.48, 1.0, remaining)
		patch_mesh.scale = Vector3(s, 1.0, s)

	if _ring_mesh != null and _ring_material != null:
		_ring_mesh.visible = _progress > 0.01
		var ring_s := lerpf(0.32, 1.0, remaining)
		_ring_mesh.scale = Vector3(ring_s, 1.0, ring_s)
		var rc := _ring_material.albedo_color
		rc.a = clampf(0.28 + 0.55 * sin(_progress * PI), 0.15, 0.85)
		_ring_material.albedo_color = rc

	if _progress >= 1.0:
		_complete_clean()
		return true
	return false


func set_highlighted(enabled: bool) -> void:
	if is_highlighted == enabled:
		return
	is_highlighted = enabled
	if _ring_mesh != null and not is_cleaned:
		_ring_mesh.visible = enabled or _progress > 0.01
	if _material != null:
		if enabled:
			_material.emission_enabled = true
			_material.emission_energy_multiplier = maxf(_base_emission_energy + 0.25, 0.25)
			if spill_type == SpillType.OIL:
				_material.emission = Color(0.28, 0.55, 0.72)
			elif spill_type == SpillType.COOLANT:
				_material.emission = Color(0.14, 0.48, 0.34)
			else:
				_material.emission = Color(0.68, 0.92, 1.0)
		else:
			_material.emission_enabled = _base_emission_energy > 0.0
			_material.emission_energy_multiplier = _base_emission_energy


func get_clean_progress() -> float:
	return clampf(_progress, 0.0, 1.0)


func get_remaining_ratio() -> float:
	return clampf(1.0 - _progress, 0.0, 1.0)


func get_prompt_text() -> String:
	var pct := int(round(_progress * 100.0))
	return "[按住左键 / E] 清扫 %s (%d%%)" % [display_name, pct]


func _complete_clean() -> void:
	if is_cleaned:
		return
	is_cleaned = true
	_sweep_active_this_frame = false
	collision_layer = 0
	monitorable = false
	if patch_mesh != null:
		patch_mesh.visible = false
	if _ring_mesh != null:
		_ring_mesh.visible = false
	if sweep_particles != null:
		sweep_particles.emitting = false
	_spawn_complete_puff()
	cleaned.emit(self)
	queue_free()


func _spawn_complete_puff() -> void:
	var parent_node := get_parent()
	if parent_node == null:
		return
	var puff := CPUParticles3D.new()
	puff.one_shot = true
	puff.explosiveness = 0.92
	puff.amount = 16
	puff.lifetime = 0.45
	puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	puff.direction = Vector3(0.0, 1.0, 0.0)
	puff.spread = 70.0
	puff.gravity = Vector3(0.0, -4.5, 0.0)
	puff.initial_velocity_min = 1.6
	puff.initial_velocity_max = 3.2

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	match spill_type:
		SpillType.OIL:
			mat.albedo_color = Color(0.55, 0.92, 0.85, 0.88)
		SpillType.COOLANT:
			mat.albedo_color = Color(0.28, 0.68, 0.50, 0.72)
		_:
			mat.albedo_color = Color(0.85, 0.96, 1.0, 0.95)

	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.045, 0.045, 0.045)
	mesh.material = mat
	puff.mesh = mesh

	parent_node.add_child(puff)
	puff.global_position = global_position + Vector3(0.0, 0.12, 0.0)
	puff.emitting = true
	puff.finished.connect(puff.queue_free)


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

	match spill_type:
		SpillType.OIL:
			_base_alpha = 0.92
			_base_emission_energy = 0.08
			_material.albedo_color = Color(0.055, 0.045, 0.075, _base_alpha)
			_material.metallic = 0.45
			_material.roughness = 0.10
			_material.emission_enabled = true
			_material.emission = Color(0.14, 0.08, 0.22)
			_material.emission_energy_multiplier = _base_emission_energy
		SpillType.GLASS:
			_base_alpha = 0.88
			_base_emission_energy = 0.12
			_material.albedo_color = Color(0.80, 0.93, 1.0, _base_alpha)
			_material.metallic = 0.35
			_material.roughness = 0.08
			_material.emission_enabled = true
			_material.emission = Color(0.55, 0.82, 1.0)
			_material.emission_energy_multiplier = _base_emission_energy
		SpillType.COOLANT:
			_base_alpha = 0.72
			_base_emission_energy = 0.05
			_material.albedo_color = Color(0.08, 0.25, 0.19, _base_alpha)
			_material.metallic = 0.34
			_material.roughness = 0.10
			_material.emission_enabled = true
			_material.emission = Color(0.08, 0.34, 0.24)
			_material.emission_energy_multiplier = _base_emission_energy

	patch_mesh.material_override = _material


func _setup_progress_ring() -> void:
	_ring_mesh = MeshInstance3D.new()
	_ring_mesh.name = "CleanProgressRing"
	_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring_mesh.position = Vector3(0.0, 0.024, 0.0)
	_ring_mesh.visible = false

	var torus := TorusMesh.new()
	var outer_r := maxf(patch_size.x, patch_size.y) * 0.46
	torus.inner_radius = outer_r - 0.045
	torus.outer_radius = outer_r
	torus.rings = 24
	torus.ring_segments = 6
	_ring_mesh.mesh = torus
	_ring_mesh.scale = Vector3(1.0, 0.15, 1.0)

	_ring_material = StandardMaterial3D.new()
	_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	match spill_type:
		SpillType.OIL:
			_ring_material.albedo_color = Color(0.35, 0.88, 0.95, 0.42)
		SpillType.COOLANT:
			_ring_material.albedo_color = Color(0.28, 0.76, 0.56, 0.40)
		_:
			_ring_material.albedo_color = Color(0.75, 0.95, 1.0, 0.46)
	_ring_mesh.material_override = _ring_material
	add_child(_ring_mesh)


func _setup_collider() -> void:
	if collision_shape == null:
		return
	var box := BoxShape3D.new()
	box.size = Vector3(patch_size.x * 0.94, 0.12, patch_size.y * 0.94)
	collision_shape.shape = box


func _setup_particles() -> void:
	if sweep_particles == null:
		return
	var p_mat := StandardMaterial3D.new()
	p_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	p_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	match spill_type:
		SpillType.OIL:
			p_mat.albedo_color = Color(0.22, 0.20, 0.28, 0.85)
		SpillType.COOLANT:
			p_mat.albedo_color = Color(0.22, 0.62, 0.46, 0.78)
		_:
			p_mat.albedo_color = Color(0.84, 0.96, 1.0, 0.92)

	var p_mesh := BoxMesh.new()
	p_mesh.size = Vector3(0.036, 0.036, 0.036)
	p_mesh.material = p_mat
	sweep_particles.mesh = p_mesh


func _create_blob_texture(kind: SpillType) -> ImageTexture:
	const TEX_SIZE := 64
	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
	var center := Vector2(TEX_SIZE * 0.5, TEX_SIZE * 0.5)
	var max_r := TEX_SIZE * 0.46
	var rng := RandomNumberGenerator.new()
	match kind:
		SpillType.OIL:
			rng.seed = 104729
		SpillType.GLASS:
			rng.seed = 224737
		SpillType.COOLANT:
			rng.seed = 339817

	for y in TEX_SIZE:
		for x in TEX_SIZE:
			var p := Vector2(float(x), float(y)) - center
			var angle := atan2(p.y, p.x)
			var wobble := 1.0 + 0.19 * sin(angle * 3.0 + 0.7) + 0.12 * cos(angle * 5.0 - 1.1)
			var dist := p.length() / (max_r * wobble)

			var alpha := 0.0
			if kind == SpillType.OIL:
				alpha = clampf(1.0 - smoothstep(0.42, 1.0, dist), 0.0, 1.0)
				# Subtle iridescent oil sheen bands
				var band := sin(dist * 14.0 + angle * 2.0)
				var r := clampf(0.75 + 0.25 * band, 0.4, 1.0)
				var g := clampf(0.72 + 0.25 * sin(dist * 14.0 + 2.1), 0.4, 1.0)
				var b := clampf(0.92 + 0.12 * cos(dist * 12.0), 0.5, 1.0)
				img.set_pixel(x, y, Color(r, g, b, alpha))
			elif kind == SpillType.COOLANT:
				var falloff := clampf(1.0 - smoothstep(0.42, 1.0, dist), 0.0, 1.0)
				var swirl := 0.72 + 0.28 * sin(dist * 11.0 - angle * 3.0)
				var edge_tint := clampf(smoothstep(0.2, 0.9, dist), 0.0, 1.0)
				var r := lerpf(0.55, 0.72, edge_tint) * swirl
				var g := lerpf(0.95, 0.82, edge_tint) * swirl
				var b := lerpf(0.76, 0.86, edge_tint) * swirl
				img.set_pixel(x, y, Color(r, g, b, falloff * 0.92))
			else:
				var falloff := clampf(1.0 - smoothstep(0.32, 1.0, dist), 0.0, 1.0)
				var sparkle := rng.randf()
				if sparkle > 0.74 and falloff > 0.14:
					alpha = falloff
					img.set_pixel(x, y, Color(0.96, 1.0, 1.0, alpha))
				else:
					alpha = falloff * 0.24
					img.set_pixel(x, y, Color(0.80, 0.92, 1.0, alpha))

	return ImageTexture.create_from_image(img)
