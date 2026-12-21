extends Node

signal settings_changed

const SETTINGS_PATH: String = "user://settings.cfg"

const SHIFTS: Array[Dictionary] = [
	{
		"id": 0,
		"name": "雨夜追尾",
		"code": "S-01",
		"description": "东向主线夜间双车追尾，路面湿滑，中雨。",
		"fog_density": 0.018,
		"fog_color": Color(0.055, 0.075, 0.14, 1.0),
		"rain_amount": 120,
		"par_time": 180.0,
		"base_fee": 1000,
		"traffic_speed_mult": 1.0,
		"wreck_type": "sedan",
		"dispatch_intro": "调度中心：东向主线雨夜追尾，请先布设锥桶与耀斑封控车道。",
	},
	{
		"id": 1,
		"name": "危险品漏油",
		"code": "S-02",
		"description": "厢式货车碰撞漏油，暴雨强反光，需优先封控。",
		"fog_density": 0.024,
		"fog_color": Color(0.042, 0.062, 0.115, 1.0),
		"rain_amount": 180,
		"par_time": 200.0,
		"base_fee": 1350,
		"traffic_speed_mult": 1.10,
		"wreck_type": "van",
		"dispatch_intro": "调度中心：厢式货车碰撞漏油！注意防滑与油桶，务必优先封控！",
	},
	{
		"id": 2,
		"name": "浓雾连环",
		"code": "S-03",
		"description": "浓雾低能见度高速路段，车流更快，高危出警。",
		"fog_density": 0.036,
		"fog_color": Color(0.075, 0.105, 0.165, 1.0),
		"rain_amount": 100,
		"par_time": 220.0,
		"base_fee": 1600,
		"traffic_speed_mult": 1.18,
		"wreck_type": "sedan",
		"dispatch_intro": "调度中心：浓雾能见度极低！来车速度更快，请立即部署耀斑警戒！",
	},
]

const GRADE_RANK: Dictionary = {
	"C": 1,
	"B": 2,
	"A": 3,
	"S": 4,
}

var master_volume: float = 0.85
var rain_volume: float = 0.70
var mouse_sensitivity: float = 0.0024
var fullscreen: bool = false
var selected_shift: int = 0
var best_scores: Dictionary = {}


func _ready() -> void:
	load_settings()
	apply_audio()
	apply_display()


func get_shift_count() -> int:
	return SHIFTS.size()


func get_shift_data(idx: int = -1) -> Dictionary:
	var target := selected_shift if idx < 0 else idx
	var clamped := clampi(target, 0, SHIFTS.size() - 1)
	return SHIFTS[clamped].duplicate(true)


func set_master_volume(val: float, emit_now: bool = true) -> void:
	master_volume = clampf(val, 0.0, 1.0)
	apply_audio()
	save_settings()
	if emit_now:
		settings_changed.emit()


func set_rain_volume(val: float, emit_now: bool = true) -> void:
	rain_volume = clampf(val, 0.0, 1.0)
	save_settings()
	if emit_now:
		settings_changed.emit()


func set_mouse_sensitivity(val: float, emit_now: bool = true) -> void:
	mouse_sensitivity = clampf(val, 0.0008, 0.0060)
	save_settings()
	if emit_now:
		settings_changed.emit()


func set_fullscreen(enabled: bool, emit_now: bool = true) -> void:
	fullscreen = enabled
	apply_display()
	save_settings()
	if emit_now:
		settings_changed.emit()


func set_selected_shift(idx: int, emit_now: bool = true) -> void:
	selected_shift = clampi(idx, 0, SHIFTS.size() - 1)
	save_settings()
	if emit_now:
		settings_changed.emit()


func apply_audio() -> void:
	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx < 0:
		return
	if master_volume <= 0.001:
		AudioServer.set_bus_mute(master_idx, true)
		AudioServer.set_bus_volume_db(master_idx, -80.0)
	else:
		AudioServer.set_bus_mute(master_idx, false)
		AudioServer.set_bus_volume_db(master_idx, linear_to_db(master_volume))


func apply_display() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var target_mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != target_mode:
		DisplayServer.window_set_mode(target_mode)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("audio", "rain_volume", rain_volume)
	cfg.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("progress", "selected_shift", selected_shift)
	for key in best_scores.keys():
		var entry: Dictionary = best_scores[key]
		cfg.set_value("best_scores", str(key), entry)
	var err := cfg.save(SETTINGS_PATH)
	if err != OK:
		push_warning("GameSettings: failed to save settings (%d)." % err)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	var err := cfg.load(SETTINGS_PATH)
	if err != OK:
		return
	master_volume = clampf(float(cfg.get_value("audio", "master_volume", master_volume)), 0.0, 1.0)
	rain_volume = clampf(float(cfg.get_value("audio", "rain_volume", rain_volume)), 0.0, 1.0)
	mouse_sensitivity = clampf(float(cfg.get_value("controls", "mouse_sensitivity", mouse_sensitivity)), 0.0008, 0.0060)
	fullscreen = bool(cfg.get_value("display", "fullscreen", fullscreen))
	selected_shift = clampi(int(cfg.get_value("progress", "selected_shift", selected_shift)), 0, SHIFTS.size() - 1)
	best_scores.clear()
	if cfg.has_section("best_scores"):
		for key in cfg.get_section_keys("best_scores"):
			var raw: Variant = cfg.get_value("best_scores", key, null)
			if raw is Dictionary:
				best_scores[str(key)] = (raw as Dictionary).duplicate(true)


func record_shift_result(shift_idx: int, score: int, grade: String, elapsed_sec: float) -> bool:
	var clamped_idx := clampi(shift_idx, 0, SHIFTS.size() - 1)
	var key := str(clamped_idx)
	var is_new_best := false

	if not best_scores.has(key):
		is_new_best = true
	else:
		var prev: Dictionary = best_scores[key]
		var prev_score := int(prev.get("score", -1))
		var prev_time := float(prev.get("time_sec", 999999.0))
		var prev_rank := int(GRADE_RANK.get(str(prev.get("grade", "C")), 0))
		var next_rank := int(GRADE_RANK.get(grade, 0))
		if score > prev_score:
			is_new_best = true
		elif score == prev_score and (next_rank > prev_rank or (next_rank == prev_rank and elapsed_sec < prev_time)):
			is_new_best = true

	if is_new_best:
		best_scores[key] = {
			"score": score,
			"grade": grade,
			"time_sec": elapsed_sec,
		}
		save_settings()
		settings_changed.emit()

	return is_new_best


func get_best_result(shift_idx: int) -> Dictionary:
	var key := str(clampi(shift_idx, 0, SHIFTS.size() - 1))
	if best_scores.has(key):
		return (best_scores[key] as Dictionary).duplicate(true)
	return {}


func advance_shift() -> bool:
	if selected_shift + 1 < SHIFTS.size():
		selected_shift += 1
		save_settings()
		settings_changed.emit()
		return true
	return false
