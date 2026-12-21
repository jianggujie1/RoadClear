class_name SfxController
extends Node

const SAMPLE_RATE: int = 22050

@export var ambient_enabled: bool = true
@export var ambient_volume_db: float = -16.0

@export var sfx_pickup: AudioStream
@export var sfx_throw: AudioStream
@export var sfx_impact_plastic: AudioStream
@export var sfx_impact_rubber: AudioStream
@export var sfx_impact_wood: AudioStream
@export var sfx_impact_metal: AudioStream
@export var sfx_collect: AudioStream
@export var sfx_combo: AudioStream
@export var sfx_complete: AudioStream
@export var sfx_sweep: AudioStream
@export var sfx_horn: AudioStream
@export var sfx_pass_by: AudioStream
@export var sfx_warning: AudioStream
@export var sfx_flashlight_on: AudioStream
@export var sfx_flashlight_off: AudioStream
@export var sfx_tool_switch: AudioStream
@export var sfx_flare_ignite: AudioStream
@export var sfx_cone_snap: AudioStream
@export var sfx_radio_beep: AudioStream
@export var sfx_footstep: AudioStream
@export var sfx_land: AudioStream
@export var sfx_ambient: AudioStream

var _pickup_player: AudioStreamPlayer
var _throw_player: AudioStreamPlayer
var _impact_players: Dictionary = {}
var _collect_player: AudioStreamPlayer
var _combo_player: AudioStreamPlayer
var _complete_player: AudioStreamPlayer
var _sweep_player: AudioStreamPlayer
var _horn_player: AudioStreamPlayer
var _pass_by_player: AudioStreamPlayer
var _warning_player: AudioStreamPlayer
var _flash_on_player: AudioStreamPlayer
var _flash_off_player: AudioStreamPlayer
var _tool_switch_player: AudioStreamPlayer
var _flare_ignite_player: AudioStreamPlayer
var _cone_snap_player: AudioStreamPlayer
var _radio_beep_player: AudioStreamPlayer
var _footstep_player: AudioStreamPlayer
var _land_player: AudioStreamPlayer
var _ambient_player: AudioStreamPlayer

var _cooldowns_msec: Dictionary = {}


func _ready() -> void:
	add_to_group("sfx")
	_ensure_default_streams()

	_pickup_player = _create_player("PickupPlayer", sfx_pickup, 4, -6.5)
	_throw_player = _create_player("ThrowPlayer", sfx_throw, 4, -5.5)
	_impact_players["plastic"] = _create_player("ImpactPlasticPlayer", sfx_impact_plastic, 4, -6.0)
	_impact_players["rubber"] = _create_player("ImpactRubberPlayer", sfx_impact_rubber, 4, -5.5)
	_impact_players["wood"] = _create_player("ImpactWoodPlayer", sfx_impact_wood, 4, -6.0)
	_impact_players["metal"] = _create_player("ImpactMetalPlayer", sfx_impact_metal, 4, -7.0)
	_collect_player = _create_player("CollectPlayer", sfx_collect, 4, -4.5)
	_combo_player = _create_player("ComboPlayer", sfx_combo, 3, -4.0)
	_complete_player = _create_player("CompletePlayer", sfx_complete, 1, -3.5)
	_sweep_player = _create_player("SweepPlayer", sfx_sweep, 3, -10.5)
	_horn_player = _create_player("HornPlayer", sfx_horn, 2, -6.5)
	_pass_by_player = _create_player("PassByPlayer", sfx_pass_by, 3, -11.5)
	_warning_player = _create_player("WarningPlayer", sfx_warning, 2, -5.0)
	_flash_on_player = _create_player("FlashOnPlayer", sfx_flashlight_on, 2, -7.0)
	_flash_off_player = _create_player("FlashOffPlayer", sfx_flashlight_off, 2, -7.5)
	_tool_switch_player = _create_player("ToolSwitchPlayer", sfx_tool_switch, 2, -8.5)
	_flare_ignite_player = _create_player("FlareIgnitePlayer", sfx_flare_ignite, 2, -5.5)
	_cone_snap_player = _create_player("ConeSnapPlayer", sfx_cone_snap, 3, -5.0)
	_radio_beep_player = _create_player("RadioBeepPlayer", sfx_radio_beep, 2, -8.0)
	_footstep_player = _create_player("FootstepPlayer", sfx_footstep, 3, -17.0)
	_land_player = _create_player("LandPlayer", sfx_land, 2, -10.0)

	_ambient_player = _create_player("AmbientPlayer", sfx_ambient, 1, ambient_volume_db)
	_bind_game_settings()
	if ambient_enabled and _ambient_player.stream != null:
		_apply_ambient_volume()


func _bind_game_settings() -> void:
	var gs := get_node_or_null("/root/GameSettings")
	if gs == null:
		return
	if gs.has_signal("settings_changed") and not gs.is_connected("settings_changed", _apply_ambient_volume):
		gs.connect("settings_changed", _apply_ambient_volume)


func _apply_ambient_volume() -> void:
	if _ambient_player == null or _ambient_player.stream == null:
		return
	var rain_mult := 1.0
	var gs := get_node_or_null("/root/GameSettings")
	if gs != null:
		var rv: Variant = gs.get("rain_volume")
		if rv != null:
			rain_mult = clampf(float(rv), 0.0, 1.5)
	if not ambient_enabled or rain_mult <= 0.001:
		_ambient_player.volume_db = -80.0
		if _ambient_player.playing:
			_ambient_player.stop()
		return
	_ambient_player.volume_db = ambient_volume_db + linear_to_db(rain_mult)
	if not _ambient_player.playing:
		_ambient_player.play()


func set_ambient_enabled(enabled: bool) -> void:
	ambient_enabled = enabled
	_apply_ambient_volume()


func play_pickup() -> void:
	if not _check_cooldown("pickup", 70):
		return
	_play_varied(_pickup_player, 0.94, 1.07, -6.5)


func play_throw(charge: float = 0.5) -> void:
	if not _check_cooldown("throw", 80):
		return
	var c := clampf(charge, 0.0, 1.0)
	var pitch := lerpf(0.86, 1.18, c)
	var vol := lerpf(-9.5, -4.5, c)
	_play_varied(_throw_player, pitch * 0.96, pitch * 1.04, vol)


func play_impact(material_kind: String = "rubber", intensity: float = 0.7) -> void:
	var key := material_kind.to_lower()
	if not _impact_players.has(key):
		key = "rubber"
	if not _check_cooldown("impact_" + key, 65):
		return
	var player: AudioStreamPlayer = _impact_players[key]
	var t := clampf(intensity, 0.05, 1.0)
	var vol := lerpf(-16.0, -4.5, t)
	var base_pitch := lerpf(0.92, 1.08, 1.0 - t * 0.3)
	_play_varied(player, base_pitch * 0.93, base_pitch * 1.07, vol)


func play_collect() -> void:
	if not _check_cooldown("collect", 70):
		return
	_play_varied(_collect_player, 0.98, 1.04, -4.5)


func play_combo(combo: int = 1) -> void:
	if not _check_cooldown("combo", 90):
		return
	var steps: Array[float] = [1.0, 1.122, 1.26, 1.335, 1.498, 1.682, 1.888, 2.0]
	var idx := clampi(combo - 1, 0, steps.size() - 1)
	var pitch := steps[idx]
	_play_varied(_combo_player, pitch * 0.99, pitch * 1.01, -4.5)


func play_complete() -> void:
	if _complete_player != null and _complete_player.stream != null:
		_complete_player.pitch_scale = 1.0
		_complete_player.volume_db = -3.5
		_complete_player.play()


func play_flashlight_toggle(is_on: bool = true) -> void:
	if not _check_cooldown("flash", 60):
		return
	if is_on:
		_play_varied(_flash_on_player, 0.98, 1.04, -7.0)
	else:
		_play_varied(_flash_off_player, 0.95, 1.02, -7.5)


func play_tool_switch() -> void:
	if not _check_cooldown("tool", 60):
		return
	_play_varied(_tool_switch_player, 0.93, 1.08, -8.5)


func play_sweep() -> void:
	play_sweep_tick()


func play_sweep_tick() -> void:
	if not _check_cooldown("sweep", 130):
		return
	_play_varied(_sweep_player, 0.86, 1.18, -10.5)


func play_flare_ignite() -> void:
	if not _check_cooldown("flare", 180):
		return
	_play_varied(_flare_ignite_player, 0.96, 1.05, -5.5)


func play_horn() -> void:
	if not _check_cooldown("horn", 450):
		return
	_play_varied(_horn_player, 0.94, 1.08, -6.5)


func play_pass_by() -> void:
	if not _check_cooldown("pass_by", 500):
		return
	_play_varied(_pass_by_player, 0.85, 1.16, -11.5)


func play_warning() -> void:
	if not _check_cooldown("warning", 280):
		return
	_play_varied(_warning_player, 0.98, 1.03, -5.0)


func play_cone_snap() -> void:
	if not _check_cooldown("cone_snap", 100):
		return
	_play_varied(_cone_snap_player, 0.97, 1.04, -5.0)


func play_radio_beep() -> void:
	if not _check_cooldown("radio", 320):
		return
	_play_varied(_radio_beep_player, 0.99, 1.02, -8.0)


func play_footstep(sprinting: bool = false) -> void:
	var cd := 220 if sprinting else 320
	if not _check_cooldown("footstep", cd):
		return
	var vol := -14.0 if sprinting else -18.5
	var min_p := 0.96 if sprinting else 0.86
	var max_p := 1.14 if sprinting else 1.04
	_play_varied(_footstep_player, min_p, max_p, vol)


func play_land(intensity: float = 0.5) -> void:
	if not _check_cooldown("land", 160):
		return
	var t := clampf(intensity, 0.1, 1.0)
	_play_varied(_land_player, 0.88, 1.06, lerpf(-15.0, -7.5, t))


func _check_cooldown(key: String, min_interval_msec: int) -> bool:
	var now := Time.get_ticks_msec()
	var prev: int = int(_cooldowns_msec.get(key, -100000))
	if now - prev < min_interval_msec:
		return false
	_cooldowns_msec[key] = now
	return true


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
		sfx_pickup = _synth_pickup()
	if sfx_throw == null:
		sfx_throw = _synth_whoosh(0.16, 540.0, 140.0, 0.42)
	if sfx_impact_plastic == null:
		sfx_impact_plastic = _synth_impact_plastic()
	if sfx_impact_rubber == null:
		sfx_impact_rubber = _synth_impact_rubber()
	if sfx_impact_wood == null:
		sfx_impact_wood = _synth_impact_wood()
	if sfx_impact_metal == null:
		sfx_impact_metal = _synth_impact_metal()
	if sfx_collect == null:
		sfx_collect = _synth_chime([523.25, 659.25], 0.11, 0.42)
	if sfx_combo == null:
		sfx_combo = _synth_chime([440.0, 554.37, 659.25], 0.08, 0.38)
	if sfx_complete == null:
		sfx_complete = _synth_chime([523.25, 659.25, 783.99, 1046.5], 0.14, 0.44)
	if sfx_sweep == null:
		sfx_sweep = _synth_brush(0.14, 0.38)
	if sfx_horn == null:
		sfx_horn = _synth_horn(0.28, 0.40)
	if sfx_pass_by == null:
		sfx_pass_by = _synth_pass_by(1.05, 0.42)
	if sfx_warning == null:
		sfx_warning = _synth_double_tone(780.0, 520.0, 0.09, 0.44)
	if sfx_flashlight_on == null:
		sfx_flashlight_on = _synth_click(true)
	if sfx_flashlight_off == null:
		sfx_flashlight_off = _synth_click(false)
	if sfx_tool_switch == null:
		sfx_tool_switch = _synth_tool_switch()
	if sfx_flare_ignite == null:
		sfx_flare_ignite = _synth_flare_ignite()
	if sfx_cone_snap == null:
		sfx_cone_snap = _synth_cone_snap()
	if sfx_radio_beep == null:
		sfx_radio_beep = _synth_radio_beep()
	if sfx_footstep == null:
		sfx_footstep = _synth_footstep()
	if sfx_land == null:
		sfx_land = _synth_impact_rubber()
	if sfx_ambient == null:
		sfx_ambient = _synth_rain_highway_loop(3.2)


func _synth_pickup() -> AudioStreamWAV:
	var duration := 0.085
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var phase := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 1103
	var lp := 0.0
	for i in sample_count:
		var t := float(i) / float(sample_count)
		var env := sin(minf(t * 9.0, 1.0) * PI * 0.5) * pow(1.0 - t, 1.8)
		phase += TAU * lerpf(210.0, 490.0, t) / float(SAMPLE_RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.25)
		var s := sin(phase) * 0.72 + lp * 0.28
		data.encode_s16(i * 2, clampi(int(s * env * 0.36 * 32767.0), -32768, 32767))
	return _build_wav(data)


func _synth_whoosh(duration: float, freq_start: float, freq_end: float, amp: float) -> AudioStreamWAV:
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var phase := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 2049
	var lp := 0.0
	var hp_prev := 0.0
	for i in sample_count:
		var t := float(i) / float(sample_count)
		var env := sin(minf(t * 5.0, 1.0) * PI * 0.5) * pow(1.0 - t, 1.35)
		var white := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, lerpf(0.32, 0.09, t))
		var bp := lp - hp_prev * 0.55
		hp_prev = lp
		phase += TAU * lerpf(freq_start, freq_end, t) / float(SAMPLE_RATE)
		var s := bp * 0.78 + sin(phase) * 0.22
		data.encode_s16(i * 2, clampi(int(s * env * amp * 32767.0), -32768, 32767))
	return _build_wav(data)


func _synth_impact_plastic() -> AudioStreamWAV:
	var duration := 0.14
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var phase_a := 0.0
	var phase_b := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 3111
	for i in sample_count:
		var t := float(i) / float(sample_count)
		var env := exp(-t * 22.0) * minf(t * 60.0, 1.0)
		phase_a += TAU * lerpf(520.0, 210.0, pow(t, 0.45)) / float(SAMPLE_RATE)
		phase_b += TAU * lerpf(870.0, 410.0, pow(t, 0.5)) / float(SAMPLE_RATE)
		var snap := rng.randf_range(-1.0, 1.0) * exp(-t * 75.0) * 0.45
		var body := (sin(phase_a) * 0.65 + sin(phase_b) * 0.35) * env
		data.encode_s16(i * 2, clampi(int((body + snap) * 0.48 * 32767.0), -32768, 32767))
	return _build_wav(data)


func _synth_impact_rubber() -> AudioStreamWAV:
	var duration := 0.20
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var phase := 0.0
	var phase2 := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 3229
	var lp := 0.0
	for i in sample_count:
		var t := float(i) / float(sample_count)
		var env := exp(-t * 14.0) * minf(t * 48.0, 1.0)
		var bounce_env := exp(-pow((t - 0.36) * 18.0, 2.0)) * 0.28
		phase += TAU * lerpf(155.0, 52.0, pow(t, 0.5)) / float(SAMPLE_RATE)
		phase2 += TAU * lerpf(98.0, 44.0, t) / float(SAMPLE_RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.14)
		var s := sin(phase) * env + sin(phase2) * bounce_env + lp * exp(-t * 32.0) * 0.35
		data.encode_s16(i * 2, clampi(int(s * 0.58 * 32767.0), -32768, 32767))
	return _build_wav(data)


func _synth_impact_wood() -> AudioStreamWAV:
	var duration := 0.16
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var phase_a := 0.0
	var phase_b := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 3371
	for i in sample_count:
		var t := float(i) / float(sample_count)
		var env := exp(-t * 20.0) * minf(t * 70.0, 1.0)
		phase_a += TAU * lerpf(310.0, 185.0, pow(t, 0.35)) / float(SAMPLE_RATE)
		phase_b += TAU * lerpf(640.0, 420.0, pow(t, 0.4)) / float(SAMPLE_RATE)
		var crack := rng.randf_range(-1.0, 1.0) * exp(-t * 58.0) * 0.5
		var s := (sin(phase_a) * 0.6 + sin(phase_b) * 0.4) * env + crack
		data.encode_s16(i * 2, clampi(int(s * 0.50 * 32767.0), -32768, 32767))
	return _build_wav(data)


func _synth_impact_metal() -> AudioStreamWAV:
	var duration := 0.34
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var p1 := 0.0
	var p2 := 0.0
	var p3 := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 3557
	for i in sample_count:
		var t := float(i) / float(sample_count)
		var attack := minf(t * 100.0, 1.0)
		p1 += TAU * 590.0 / float(SAMPLE_RATE)
		p2 += TAU * 972.0 / float(SAMPLE_RATE)
		p3 += TAU * 1495.0 / float(SAMPLE_RATE)
		var ring := (
			sin(p1) * exp(-t * 9.5) * 0.48
			+ sin(p2) * exp(-t * 13.0) * 0.32
			+ sin(p3) * exp(-t * 18.0) * 0.22
		) * attack
		var clang := rng.randf_range(-1.0, 1.0) * exp(-t * 50.0) * 0.42
		data.encode_s16(i * 2, clampi(int((ring + clang) * 0.46 * 32767.0), -32768, 32767))
	return _build_wav(data)


func _synth_click(is_on: bool) -> AudioStreamWAV:
	var duration := 0.065
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5003 if is_on else 5009
	var f1 := 1420.0 if is_on else 1020.0
	var f2 := 2150.0 if is_on else 760.0
	var p1 := 0.0
	var p2 := 0.0
	for i in sample_count:
		var t := float(i) / float(sample_count)
		p1 += TAU * f1 / float(SAMPLE_RATE)
		p2 += TAU * f2 / float(SAMPLE_RATE)
		var e1 := exp(-t * 110.0)
		var e2 := 0.0
		if t > 0.36:
			e2 = exp(-(t - 0.36) * 120.0) * 0.85
		var noise := rng.randf_range(-1.0, 1.0) * (e1 + e2) * 0.35
		var tone := sin(p1) * e1 * 0.55 + sin(p2) * e2 * 0.55
		data.encode_s16(i * 2, clampi(int((tone + noise) * 0.45 * 32767.0), -32768, 32767))
	return _build_wav(data)


func _synth_tool_switch() -> AudioStreamWAV:
	var duration := 0.09
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6101
	var p := 0.0
	var lp := 0.0
	for i in sample_count:
		var t := float(i) / float(sample_count)
		p += TAU * lerpf(620.0, 940.0, t) / float(SAMPLE_RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.35)
		var click := exp(-t * 48.0) * sin(p) * 0.5
		var slide := sin(t * PI) * lp * 0.32
		data.encode_s16(i * 2, clampi(int((click + slide) * 0.42 * 32767.0), -32768, 32767))
	return _build_wav(data)


func _synth_flare_ignite() -> AudioStreamWAV:
	var duration := 0.52
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7717
	var prev := 0.0
	for i in sample_count:
		var t := float(i) / float(sample_count)
		var white := rng.randf_range(-1.0, 1.0)
		var hp := white - prev * 0.65
		prev = white
		var strike := exp(-t * 36.0) * 1.1
		var hiss := sin(minf(t * 7.0, 1.0) * PI * 0.5) * pow(1.0 - t, 0.9) * 0.55
		var crackle := 0.25 if rng.randf() > 0.96 else 0.0
		var s := hp * (strike * 0.55 + hiss + crackle)
		data.encode_s16(i * 2, clampi(int(clampf(s, -1.0, 1.0) * 0.42 * 32767.0), -32768, 32767))
	return _build_wav(data)


func _synth_cone_snap() -> AudioStreamWAV:
	var duration := 0.16
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var p1 := 0.0
	var p2 := 0.0
	for i in sample_count:
		var t := float(i) / float(sample_count)
		p1 += TAU * lerpf(240.0, 110.0, t) / float(SAMPLE_RATE)
		p2 += TAU * 880.0 / float(SAMPLE_RATE)
		var thud := sin(p1) * exp(-t * 28.0) * 0.65
		var tick := sin(p2) * exp(-maxf(t - 0.18, 0.0) * 32.0) * (1.0 if t >= 0.18 else 0.0) * 0.45
		data.encode_s16(i * 2, clampi(int((thud + tick) * 0.46 * 32767.0), -32768, 32767))
	return _build_wav(data)


func _synth_radio_beep() -> AudioStreamWAV:
	var duration := 0.19
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var p := 0.0
	for i in sample_count:
		var t := float(i) / float(sample_count)
		var s := 0.0
		if t < 0.36:
			p += TAU * 1320.0 / float(SAMPLE_RATE)
			s = sin(p) * sin(t / 0.36 * PI)
		elif t > 0.52 and t < 0.90:
			p += TAU * 1760.0 / float(SAMPLE_RATE)
			s = sin(p) * sin((t - 0.52) / 0.38 * PI)
		data.encode_s16(i * 2, clampi(int(s * 0.30 * 32767.0), -32768, 32767))
	return _build_wav(data)


func _synth_footstep() -> AudioStreamWAV:
	var duration := 0.08
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8081
	var lp := 0.0
	var p := 0.0
	for i in sample_count:
		var t := float(i) / float(sample_count)
		var env := exp(-t * 34.0) * minf(t * 75.0, 1.0)
		p += TAU * lerpf(115.0, 58.0, t) / float(SAMPLE_RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.28)
		var s := sin(p) * 0.52 + lp * 0.48
		data.encode_s16(i * 2, clampi(int(s * env * 0.42 * 32767.0), -32768, 32767))
	return _build_wav(data)


func _synth_pass_by(duration: float, amp: float) -> AudioStreamWAV:
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9013
	var lp := 0.0
	var lp2 := 0.0
	var hum_p := 0.0
	for i in sample_count:
		var t := float(i) / float(sample_count)
		var env := pow(sin(t * PI), 1.8)
		var cutoff := lerpf(0.06, 0.26, env)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), cutoff)
		lp2 = lerpf(lp2, lp, cutoff)
		hum_p += TAU * lerpf(130.0, 68.0, t) / float(SAMPLE_RATE)
		var s := lp2 * 1.45 + sin(hum_p) * 0.14
		data.encode_s16(i * 2, clampi(int(clampf(s, -1.0, 1.0) * env * amp * 32767.0), -32768, 32767))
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
			var env := sin(minf(t * 10.0, 1.0) * PI * 0.5) * pow(1.0 - t, 1.25)
			phase += TAU * freq / float(SAMPLE_RATE)
			var sample := sin(phase) * 0.78 + sin(phase * 2.0) * 0.18 + sin(phase * 3.0) * 0.04
			var pcm := clampi(int(sample * env * amp * 32767.0), -32768, 32767)
			data.encode_s16((base_offset + i) * 2, pcm)

	return _build_wav(data)


func _synth_double_tone(freq_a: float, freq_b: float, note_duration: float, amp: float) -> AudioStreamWAV:
	var notes: Array[float] = [freq_a, freq_b]
	return _synth_chime(notes, note_duration, amp)


func _synth_brush(duration: float, amp: float) -> AudioStreamWAV:
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var prev := 0.0
	var lp := 0.0

	for i in sample_count:
		var t := float(i) / float(sample_count)
		var env := sin(t * PI) * pow(1.0 - t, 0.55)
		var white := rng.randf_range(-1.0, 1.0)
		var hp := white - prev * 0.68
		prev = white
		lp = lerpf(lp, hp, 0.42)
		var pcm := clampi(int(lp * env * amp * 32767.0), -32768, 32767)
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
		var env := sin(minf(t * 11.0, 1.0) * PI * 0.5) * sin(minf((1.0 - t) * 9.0, 1.0) * PI * 0.5)
		phase_a += TAU * 392.0 / float(SAMPLE_RATE)
		phase_b += TAU * 493.88 / float(SAMPLE_RATE)
		var tone := sin(phase_a) * 0.55 + sin(phase_b) * 0.45
		var harmonic := sin(phase_a * 2.0) * 0.12 + sin(phase_b * 2.0) * 0.08
		var sample := clampf((tone + harmonic) * 1.25, -1.0, 1.0)
		var pcm := clampi(int(sample * env * amp * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, pcm)

	return _build_wav(data)


func _synth_rain_highway_loop(duration: float) -> AudioStreamWAV:
	var sample_count := maxi(int(duration * SAMPLE_RATE), 1)
	var data := PackedByteArray()
	data.resize(sample_count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261221
	var b0 := 0.0
	var b1 := 0.0
	var hp_prev := 0.0
	var lp_hum := 0.0
	var fade_samples := mini(int(0.18 * SAMPLE_RATE), sample_count / 4)
	var raw := PackedFloat32Array()
	raw.resize(sample_count)

	for i in sample_count:
		var white := rng.randf_range(-1.0, 1.0)
		# Soft pink-ish rain bed
		b0 = 0.96 * b0 + white * 0.14
		b1 = 0.80 * b1 + white * 0.22
		var rain := (b0 + b1) * 0.48
		var mist := (white - hp_prev * 0.78) * 0.09
		hp_prev = white
		# Distant muffled highway rumble
		lp_hum = lerpf(lp_hum, white, 0.015)
		var t := float(i) / float(sample_count)
		var hum_mod := 0.75 + 0.25 * sin(t * TAU * 1.0)
		raw[i] = clampf((rain + mist) * 0.65 + lp_hum * 1.4 * hum_mod, -0.95, 0.95)

	# Seamless crossfade at loop boundary
	for i in fade_samples:
		var alpha := float(i) / float(fade_samples)
		var tail_idx := sample_count - fade_samples + i
		var blended := lerpf(raw[tail_idx], raw[i], alpha)
		raw[i] = blended

	for i in sample_count:
		var pcm := clampi(int(raw[i] * 0.30 * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, pcm)

	var wav := _build_wav(data)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = sample_count
	return wav


func _build_wav(pcm_data: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = pcm_data
	return wav
