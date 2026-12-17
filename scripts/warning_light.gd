extends OmniLight3D

@export var min_energy: float = 0.25
@export var max_energy: float = 6.0
@export var flash_period: float = 1.1
@export var bulb_mesh: MeshInstance3D

var _elapsed: float = 0.0


func _process(delta: float) -> void:
	_elapsed += delta
	var phase: float = fmod(_elapsed, flash_period) / flash_period
	var pulse: float = 0.0

	# Double-blink amber roadside hazard strobe
	if phase < 0.16:
		pulse = sin((phase / 0.16) * PI)
	elif phase >= 0.26 and phase < 0.42:
		pulse = sin(((phase - 0.26) / 0.16) * PI)

	light_energy = lerpf(min_energy, max_energy, pulse)

	if bulb_mesh != null:
		var mat := bulb_mesh.get_active_material(0) as StandardMaterial3D
		if mat != null:
			mat.emission_energy_multiplier = lerpf(0.6, 5.5, pulse)
