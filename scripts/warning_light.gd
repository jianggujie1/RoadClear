class_name WarningLight
extends OmniLight3D

enum StrobeMode {
	AMBER_DOUBLE_FLASH = 0,
	RED_BLUE_ALTERNATE = 1,
	SODIUM_FLICKER = 2,
	ARROW_SWEEP = 3,
	STEADY_HAZARD = 4,
}

@export var strobe_mode: StrobeMode = StrobeMode.AMBER_DOUBLE_FLASH
@export var min_energy: float = 0.35
@export var max_energy: float = 7.5
@export var flash_period: float = 1.25
@export var phase_offset: float = 0.0
@export var bulb_mesh: MeshInstance3D
@export var secondary_bulb_mesh: MeshInstance3D
@export var beam_halo: MeshInstance3D
@export var color_primary: Color = Color(1.0, 0.62, 0.08, 1.0)
@export var color_secondary: Color = Color(0.16, 0.46, 1.0, 1.0)
@export var bulb_min_emission: float = 0.7
@export var bulb_max_emission: float = 6.5
@export var halo_min_opacity: float = 0.03
@export var halo_max_opacity: float = 0.28
@export var halo_rotate_speed: float = 0.0

var _elapsed: float = 0.0
var _primary_mat: StandardMaterial3D
var _secondary_mat: StandardMaterial3D
var _halo_shader_mat: ShaderMaterial
var _halo_std_mat: StandardMaterial3D
var _halo_base_scale: Vector3 = Vector3.ONE
var _base_flicker_seed: float = 0.0


func _ready() -> void:
	_base_flicker_seed = float(get_instance_id() % 97) * 0.37
	_primary_mat = _duplicate_std_material(bulb_mesh)
	_secondary_mat = _duplicate_std_material(secondary_bulb_mesh)

	if beam_halo != null:
		_halo_base_scale = beam_halo.scale
		var active_mat := beam_halo.get_active_material(0)
		if active_mat is ShaderMaterial:
			_halo_shader_mat = (active_mat as ShaderMaterial).duplicate() as ShaderMaterial
			beam_halo.material_override = _halo_shader_mat
		elif active_mat is StandardMaterial3D:
			_halo_std_mat = (active_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
			beam_halo.material_override = _halo_std_mat

	if strobe_mode == StrobeMode.RED_BLUE_ALTERNATE and color_primary.is_equal_approx(Color(1.0, 0.62, 0.08, 1.0)):
		color_primary = Color(1.0, 0.14, 0.12, 1.0)

	light_color = color_primary


func _process(delta: float) -> void:
	_elapsed += delta
	var period := maxf(flash_period, 0.15)
	var phase := fposmod((_elapsed + phase_offset) / period, 1.0)

	var pulse_primary: float = 0.0
	var pulse_secondary: float = 0.0
	var out_color: Color = color_primary

	match strobe_mode:
		StrobeMode.AMBER_DOUBLE_FLASH:
			pulse_primary = _double_flash_curve(phase)
			out_color = color_primary
		StrobeMode.RED_BLUE_ALTERNATE:
			# Crisp alternating twin-burst police lightbar pattern
			pulse_primary = _double_flash_curve(phase, 0.0, 0.11, 0.16, 0.27)
			pulse_secondary = _double_flash_curve(phase, 0.50, 0.61, 0.66, 0.77)
			var mix_ratio := 0.0
			var total := pulse_primary + pulse_secondary
			if total > 0.01:
				mix_ratio = pulse_secondary / total
			out_color = color_primary.lerp(color_secondary, mix_ratio)
		StrobeMode.SODIUM_FLICKER:
			var t := _elapsed + _base_flicker_seed
			var wave := 0.86 + 0.08 * sin(t * 9.3) + 0.06 * sin(t * 23.7)
			var dip_gate := sin(t * 1.43) * sin(t * 3.17)
			var dip := 0.45 if dip_gate > 0.88 else 1.0
			pulse_primary = clampf(wave * dip, 0.2, 1.0)
			out_color = color_primary
		StrobeMode.ARROW_SWEEP:
			# Sharp directional strobe pulse with warm ramp-up for arrow boards
			var ramp := fposmod(phase + 0.0, 1.0)
			if ramp < 0.22:
				pulse_primary = sin((ramp / 0.22) * PI * 0.5)
			elif ramp < 0.48:
				pulse_primary = 1.0 - (ramp - 0.22) / 0.26 * 0.15
			else:
				pulse_primary = maxf(0.0, (1.0 - (ramp - 0.48) / 0.52) * 0.85)
			pulse_primary = pow(clampf(pulse_primary, 0.0, 1.0), 1.4)
			out_color = color_primary
		StrobeMode.STEADY_HAZARD:
			pulse_primary = 0.72 + 0.28 * (0.5 + 0.5 * sin(phase * TAU))
			out_color = color_primary

	var main_pulse := maxf(pulse_primary, pulse_secondary)
	light_color = out_color
	light_energy = lerpf(min_energy, max_energy, main_pulse)

	if _primary_mat != null:
		_primary_mat.emission_enabled = true
		_primary_mat.emission = color_primary
		_primary_mat.emission_energy_multiplier = lerpf(bulb_min_emission, bulb_max_emission, pulse_primary)

	if _secondary_mat != null:
		_secondary_mat.emission_enabled = true
		_secondary_mat.emission = color_secondary
		_secondary_mat.emission_energy_multiplier = lerpf(bulb_min_emission * 0.5, bulb_max_emission, pulse_secondary)

	if beam_halo != null:
		var halo_alpha := lerpf(halo_min_opacity, halo_max_opacity, main_pulse)
		var scale_boost := 1.0 + 0.12 * main_pulse
		beam_halo.scale = Vector3(
			_halo_base_scale.x * scale_boost,
			_halo_base_scale.y,
			_halo_base_scale.z * scale_boost
		)
		if halo_rotate_speed != 0.0:
			beam_halo.rotation.y += halo_rotate_speed * delta

		if _halo_shader_mat != null:
			_halo_shader_mat.set_shader_parameter("beam_color", out_color)
			_halo_shader_mat.set_shader_parameter("opacity", halo_alpha)
		elif _halo_std_mat != null:
			var col := out_color
			col.a = halo_alpha
			_halo_std_mat.albedo_color = col


func _double_flash_curve(
	phase: float,
	p1_start: float = 0.0,
	p1_end: float = 0.14,
	p2_start: float = 0.22,
	p2_end: float = 0.36
) -> float:
	if phase >= p1_start and phase < p1_end:
		var u := (phase - p1_start) / maxf(p1_end - p1_start, 0.001)
		return sin(u * PI) * pow(1.0 - u * 0.42, 1.35)
	if phase >= p2_start and phase < p2_end:
		var u := (phase - p2_start) / maxf(p2_end - p2_start, 0.001)
		return sin(u * PI) * pow(1.0 - u * 0.42, 1.35)
	return 0.0


func _duplicate_std_material(mesh_node: MeshInstance3D) -> StandardMaterial3D:
	if mesh_node == null:
		return null
	var active := mesh_node.get_active_material(0)
	if active is StandardMaterial3D:
		var dup := (active as StandardMaterial3D).duplicate() as StandardMaterial3D
		mesh_node.material_override = dup
		return dup
	return null
