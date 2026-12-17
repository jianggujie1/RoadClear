extends OmniLight3D

@export var min_energy: float = 0.35
@export var max_energy: float = 7.5
@export var flash_period: float = 1.25
@export var bulb_mesh: MeshInstance3D

var _elapsed: float = 0.0


func _process(delta: float) -> void:
	_elapsed += delta
	var phase: float = fmod(_elapsed, flash_period) / flash_period
	var pulse: float = 0.0

	# Double-blink amber roadside hazard strobe with crisp attack and exponential-like decay
	if phase < 0.14:
		var u := phase / 0.14
		pulse = sin(u * PI) * pow(1.0 - u * 0.45, 1.4)
	elif phase >= 0.22 and phase < 0.36:
		var u := (phase - 0.22) / 0.14
		pulse = sin(u * PI) * pow(1.0 - u * 0.45, 1.4)

	light_energy = lerpf(min_energy, max_energy, pulse)

	if bulb_mesh != null:
		var mat := bulb_mesh.get_active_material(0) as StandardMaterial3D
		if mat != null:
			mat.emission_energy_multiplier = lerpf(0.7, 6.5, pulse)
