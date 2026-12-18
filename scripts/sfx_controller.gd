class_name SfxController
extends Node

const SAMPLE_RATE: int = 22050

@export var sfx_pickup: AudioStream
@export var sfx_throw: AudioStream
@export var sfx_impact: AudioStream
@export var sfx_collect: AudioStream
@export var sfx_complete: AudioStream
@export var sfx_sweep: AudioStream
@export var sfx_horn: AudioStream
@export var sfx_warning: AudioStream

var _pickup_player: AudioStreamPlayer
var _throw_player: AudioStreamPlayer
var _impact_player: AudioStreamPlayer
var _collect_player: AudioStreamPlayer
var _complete_player: AudioStreamPlayer
var _sweep_player: AudioStreamPlayer
var _horn_player: AudioStreamPlayer
var _warning_player: AudioStreamPlayer


func _ready() -> void:
	add_to_group("sfx")
	_ensure_default_streams()
	_pickup_player = _create_player("PickupPlayer", sfx_pickup, 4, -6.0)
	_throw_player = _create_player("ThrowPlayer", sfx_throw, 4, -5.0)
	_impact_player = _create_player("ImpactPlayer", sfx_impact, 4, -7.0)
	_collect_player = _create_player("CollectPlayer", sfx_collect, 4, -4.0)
	_complete_player = _create_player("CompletePlayer", sfx_complete, 1, -3.0)
	_sweep_player = _create_player("SweepPlayer", sfx_sweep, 3, -9.0)
	_horn_player = _create_player("HornPlayer", sfx_horn, 2, -6.0)
	_warning_player = _create_player("WarningPlayer", sfx_warning, 2, -4.0)


func play_pickup() -> void:
	_play_varied(_pickup_player, 0.95, 1.06, -6.0)


func play_throw() -> void:
	_play_varied(_throw_player, 0.94, 1.06, -5.0)


func play_impact(strength: float = 0.6, item_mass: float = 5.0) -> void:
	var pitch_bias := clampf(1.12 - item_mass * 0.03, 0.78, 1.12)
	var vol_db := lerpf(-14.0, -4.0, clampf(strength, 0.0, 1.0))
	_play_varied(_impact_player, pitch_bias * 0.94, pitch_bias * 1.06, vol_db)


func play_collect() -> void:
	_play_varied(_collect_player, 0.97, 1.04, -4.0)


func play_complete() -> void:
	if _complete_player != null and _complete_player.stream != null:
		_complete_player.pitch_scale = 1.0
		_complete_player.play()


func play_sweep() -> void:
	_play_varied(_sweep_player, 0.9, 1.15, -9.0)


func play_horn() -> void:
	_play_varied(_horn_player, 0.94, 1.08, -6.0)


func play_warning() -> void:
	_play_varied(_warning_player, 0.98, 1.03, -4.0)


func _play_varied(player: AudioStreamPlayer, min_pitch: float, max_pitch: float, volume_db: float) -> void:
	if player == null or player.stream == null:
		return
	player.pitch_scale = randf_range(min_pitch, max_pitch)
	player.volume_db = volume_db
	player.play()


func _create_player(node_name: String, stream: AudioStream, polyphony: int, volume_db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = node_name
	player.bus = &"Master"
	player.stream = stream
	player.max_polyphony = polyphony
	player.volume_db = volume_db
	add_child(player)
	return player


func _ensure_default_streams() -> void:
	if sfx_pickup == null:
		sfx_pickup = _synth_sweep(0.09, 320.0, 620.0, 0.45, false)
	if sfx_throw == null:
		sfx_throw = _synth_sweep(0.13, 380.0, 130.0, 0.4, true)
	if sfx_impact == null:
		sfx_impact = _synth_sweep(0.11, 150.0, 52.0, 0.55, true)
	if sfx_collect == null:
		sfx_collect = _synth_chime([523.25, 659.25], 0.11, 0.45)
	if sfx_complete == null:
		sfx_complete = _synth_chime([523.25, 659.25, 783.99, 1046.5], 0.13, 0.5)
	if sfx_sweep == null:
		sfx_sweep = _synth_brush(0.11, 0.36)
	if sfx_horn == null:
		sfx_horn = _synth_horn(0.24, 0.42)
	if sfx_warning == null:
		sfx_warning = _synth_chime([660.0, 440.0], 0.1, 0.52)


func _synth_sweep(duration: float, freq_start: float, freq_end: float, amp: float, add_noise: bool) -> AudioStreamWAV:
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var phase := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = int(freq_start * 100.0 + freq_end)

	for i in sample_count:
		var t := float(i) / float(sample_count)
		var env := sin(minf(t * 8.0, 1.0) * PI * 0.5) * pow(1.0 - t, 1.6)
		var freq := lerpf(freq_start, freq_end, t)
		phase += TAU * freq / float(SAMPLE_RATE)
		var sample := sin(phase)
		if add_noise:
			sample = sample * 0.65 + rng.randf_range(-1.0, 1.0) * 0.35
		var pcm := clampi(int(sample * env * amp * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, pcm)

	return _build_wav(data)


func _synth_chime(notes: Array[float], note_duration: float, amp: float) -> AudioStreamWAV:
	var samples_per_note := maxi(int(note_duration * SAMPLE_RATE), 1)
	var total_samples := samples_per_note * notes.size()
	var data := PackedByteArray()
	data.resize(total_samples * 2)

	for n_idx in notes.size():
		var freq := notes[n_idx]
		var phase := 0.0
		var base_offset := n_idx * samples_per_note
		for i in samples_per_note:
			var t := float(i) / float(samples_per_note)
			var env := sin(minf(t * 10.0, 1.0) * PI * 0.5) * pow(1.0 - t, 1.3)
			phase += TAU * freq / float(SAMPLE_RATE)
			var sample := sin(phase) * 0.8 + sin(phase * 2.0) * 0.2
			var pcm := clampi(int(sample * env * amp * 32767.0), -32768, 32767)
			data.encode_s16((base_offset + i) * 2, pcm)

	return _build_wav(data)


func _synth_brush(duration: float, amp: float) -> AudioStreamWAV:
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var prev := 0.0

	for i in sample_count:
		var t := float(i) / float(sample_count)
		var env := sin(t * PI) * pow(1.0 - t, 0.7)
		var white := rng.randf_range(-1.0, 1.0)
		var hp := white - prev * 0.72
		prev = white
		var pcm := clampi(int(hp * env * amp * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, pcm)

	return _build_wav(data)


func _synth_horn(duration: float, amp: float) -> AudioStreamWAV:
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var phase_a := 0.0
	var phase_b := 0.0

	for i in sample_count:
		var t := float(i) / float(sample_count)
		var env := sin(minf(t * 10.0, 1.0) * PI * 0.5) * sin(minf((1.0 - t) * 8.0, 1.0) * PI * 0.5)
		phase_a += TAU * 392.0 / float(SAMPLE_RATE)
		phase_b += TAU * 494.0 / float(SAMPLE_RATE)
		var tone := sin(phase_a) * 0.55 + sin(phase_b) * 0.45
		var sample := clampf(tone * 1.35, -1.0, 1.0)
		var pcm := clampi(int(sample * env * amp * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, pcm)

	return _build_wav(data)


func _build_wav(pcm_data: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = pcm_data
	return wav
