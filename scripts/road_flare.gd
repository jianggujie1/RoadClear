class_name RoadFlare
extends RigidBody3D

signal ignited(flare: RoadFlare)
signal extinguished(flare: RoadFlare)

const SIZZLE_SAMPLE_RATE: int = 16000

@export var is_lit: bool = false
@export var auto_ignite_on_ready: bool = false
@export var safety_radius: float = 14.0
@export var burn_duration: float = 120.0
@export var base_light_energy: float = 3.6

@onready var flare_light: OmniLight3D = $FlareLight
@onready var ember_tip: MeshInstance3D = $MeshPivot/EmberTip
@onready var spark_particles: CPUParticles3D = $SparkParticles
@onready var smoke_particles: CPUParticles3D = $SmokeParticles
@onready var sizzle_player: AudioStreamPlayer3D = $SizzlePlayer

var _flicker_t: float = 0.0
var _burn_elapsed: float = 0.0
var _ember_mat: StandardMaterial3D
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_flicker_t = _rng.randf_range(0.0, 50.0)
	if ember_tip != null:
		var mat := ember_tip.material_override
		if mat is StandardMaterial3D:
			_ember_mat = (mat as StandardMaterial3D).duplicate()
		else:
			_ember_mat = StandardMaterial3D.new()
			_ember_mat.albedo_color = Color(0.38, 0.14, 0.08, 1.0)
			_ember_mat.emission_enabled = true
			_ember_mat.emission = Color(1.0, 0.24, 0.06, 1.0)
			_ember_mat.emission_energy_multiplier = 0.0
		ember_tip.material_override = _ember_mat

	if sizzle_player != null and sizzle_player.stream == null:
		sizzle_player.stream = _synth_sizzle_loop(1.4)

	if auto_ignite_on_ready or is_lit:
		_apply_lit_state(true)
	else:
		_apply_lit_state(false)


func _process(delta: float) -> void:
	if not is_lit:
		return
	_flicker_t += delta
	_burn_elapsed += delta

	var burn_fade := 1.0
	if burn_duration > 0.0 and _burn_elapsed > burn_duration * 0.85:
		burn_fade = clampf((burn_duration - _burn_elapsed) / (burn_duration * 0.15), 0.0, 1.0)
	if burn_duration > 0.0 and _burn_elapsed >= burn_duration:
		extinguish()
		return

	var flicker := (
		0.84
		+ 0.16 * sin(_flicker_t * 21.0)
		+ 0.10 * sin(_flicker_t * 47.0 + 1.3)
		+ _rng.randf_range(-0.08, 0.08)
	)
	var energy := maxf(0.4, base_light_energy * flicker) * burn_fade
	if flare_light != null:
		flare_light.light_energy = energy
		flare_light.omni_range = lerpf(9.5, 11.2, clampf(flicker, 0.0, 1.2)) * lerpf(0.55, 1.0, burn_fade)
	if _ember_mat != null:
		_ember_mat.emission_energy_multiplier = (4.5 + 2.2 * clampf(flicker, 0.0, 1.2)) * burn_fade


func ignite() -> void:
	if is_lit:
		return
	_burn_elapsed = 0.0
	_apply_lit_state(true)
	get_tree().call_group("sfx", "play_flare_ignite")
	ignited.emit(self)


func extinguish() -> void:
	if not is_lit:
		return
	_apply_lit_state(false)
	extinguished.emit(self)


func _apply_lit_state(lit: bool) -> void:
	is_lit = lit
	if lit:
		if not is_in_group("road_flares"):
			add_to_group("road_flares")
	else:
		if is_in_group("road_flares"):
			remove_from_group("road_flares")

	if flare_light != null:
		flare_light.visible = lit
		flare_light.shadow_enabled = false
		if lit:
			flare_light.light_energy = base_light_energy
	if spark_particles != null:
		spark_particles.emitting = lit
	if smoke_particles != null:
		smoke_particles.emitting = lit
	if _ember_mat != null:
		_ember_mat.emission_enabled = lit
		_ember_mat.emission_energy_multiplier = 5.5 if lit else 0.0
	if sizzle_player != null:
		if lit and not sizzle_player.playing:
			sizzle_player.play()
		elif not lit and sizzle_player.playing:
			sizzle_player.stop()


func _synth_sizzle_loop(duration: float) -> AudioStreamWAV:
	var count := maxi(int(duration * SIZZLE_SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4451
	var prev := 0.0
	for i in count:
		var white := rng.randf_range(-1.0, 1.0)
		var hp := white - prev * 0.72
		prev = white
		var pop := 0.55 if rng.randf() > 0.985 else 0.0
		var s := clampf(hp * 0.48 + white * pop, -1.0, 1.0)
		data.encode_s16(i * 2, clampi(int(s * 0.22 * 32767.0), -32768, 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SIZZLE_SAMPLE_RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	wav.data = data
	return wav
