extends Node

signal mission_phase_changed(phase: int, phase_name: String)
signal dispatch_message_posted(message: String, accent: Color)
signal combo_changed(combo: int, time_remaining: float)
signal mission_completed(final_score: int, grade: String)

enum MissionPhase {
	SECURE = 0,
	CLEAR = 1,
	RESTORE = 2,
}

const PHASE_NAMES: Dictionary = {
	MissionPhase.SECURE: "阶段 1/3 · 警戒封控",
	MissionPhase.CLEAR: "阶段 2/3 · 现场清障",
	MissionPhase.RESTORE: "阶段 3/3 · 道路恢复",
}

const BASE_DISPATCH_FEE: int = 1000
const ROADBLOCK_FULL_BONUS: int = 300
const ROADBLOCK_PARTIAL_BONUS: int = 60
const FLARE_BONUS_PER_FLARE: int = 80
const FLARE_BONUS_CAP: int = 320
const COMBO_BONUS_PER_STEP: int = 20
const COMBO_BONUS_CAP: int = 360
const PAR_TIME_MAX_BONUS: int = 250
const INCIDENT_PENALTY: int = 150

# Existing HUD/world exports (preserved for backward compatibility)
@export var collection_zone: Area3D
@export var debris_container: Node3D
@export var spill_container: Node3D
@export var cone_slot_container: Node3D
@export var traffic_spawner: TrafficSpawner
@export var progress_label: Label
@export var roadblock_label: Label
@export var warning_label: Label
@export var damage_flash: ColorRect
@export var complete_label: Label
@export var settlement_panel: Control
@export var settlement_details_label: Label
@export var restart_button: Button

# Optional upgraded HUD & gameplay exports
@export var timer_label: Label
@export var combo_label: Label
@export var dispatch_label: Label
@export var phase_label: Label
@export var flare_label: Label
@export var safety_badge_label: Label
@export var grade_label: Label
@export var player_node: Node3D
@export var next_shift_button: Button
@export var title_button: Button
@export var shift_title_label: Label
@export var world_environment: WorldEnvironment
@export var rain_particles: Node3D

@export var combo_window: float = 9.5
@export var par_time_seconds: float = 180.0
@export var max_combo: int = 4

var cleaned_count: int = 0
var total_count: int = 0
var cleaned_debris_count: int = 0
var total_debris_count: int = 0
var cleaned_spill_count: int = 0
var total_spill_count: int = 0
var cones_placed: int = 0
var total_cones: int = 0
var flares_deployed: int = 0
var flares_remaining: int = -1
var flares_max: int = -1
var incident_count: int = 0

var combo: int = 0
var max_combo_reached: int = 0
var combo_bonus_total: int = 0
var elapsed_time: float = 0.0
var current_phase: int = MissionPhase.SECURE

var _road_blocked: bool = false
var _halfway_announced: bool = false
var _near_miss_radio_cooldown: float = 0.0
var _flare_poll_timer: float = 0.0
var _flare_announced: bool = false
var _combo_timer: float = 0.0
var _completed: bool = false
var _player_connected: bool = false
var _safety_level: int = 0
var _safety_text: String = "危险 · 未封控"

var _active_shift_idx: int = 0
var _active_shift_name: String = "雨夜追尾"
var _active_base_fee: int = BASE_DISPATCH_FEE
var _active_traffic_speed_mult: float = 1.0
var _active_dispatch_intro: String = "调度中心：东向主线夜间事故，请先布设锥桶与耀斑封控车道。"
var _is_new_best: bool = false

var _progress_tween: Tween
var _combo_tween: Tween
var _dispatch_tween: Tween
var _complete_tween: Tween
var _flash_tween: Tween
var _warning_tween: Tween


func _ready() -> void:
	total_debris_count = _count_initial_debris()
	total_spill_count = _setup_initial_spills()
	total_cones = _setup_cone_slots()
	total_count = total_debris_count + total_spill_count

	if complete_label != null:
		complete_label.visible = false
	if settlement_panel != null:
		settlement_panel.visible = false
	if warning_label != null:
		warning_label.visible = false
	if combo_label != null:
		combo_label.visible = false
	if grade_label != null:
		grade_label.visible = false
	if damage_flash != null:
		var col := damage_flash.color
		col.a = 0.0
		damage_flash.color = col
	if restart_button != null:
		restart_button.pressed.connect(_on_restart_pressed)
	if next_shift_button != null:
		next_shift_button.pressed.connect(next_shift)
	if title_button != null:
		title_button.pressed.connect(return_to_title)

	_apply_shift_preset()
	_connect_player_signals()

	if collection_zone != null:
		collection_zone.body_entered.connect(_on_collection_zone_body_entered)
	else:
		push_warning("GameManager: collection_zone is not assigned.")

	if traffic_spawner != null:
		traffic_spawner.incident_triggered.connect(_on_incident_triggered)
		if traffic_spawner.has_signal("safety_state_changed"):
			traffic_spawner.safety_state_changed.connect(_on_safety_state_changed)
		if traffic_spawner.has_signal("near_miss_triggered"):
			traffic_spawner.near_miss_triggered.connect(_on_near_miss_triggered)
		if not is_equal_approx(_active_traffic_speed_mult, 1.0):
			traffic_spawner.child_entered_tree.connect(_on_traffic_child_entered)
		_safety_level = traffic_spawner.get_safety_level()
		_safety_text = traffic_spawner.get_safety_label()

	_update_ui()
	_post_dispatch(_active_dispatch_intro, Color(1.0, 0.82, 0.36, 1.0))

	print("[RoadClear] 事故现场初始化完成，待清理散落物: %d，地面污渍: %d，封路点位: %d" % [
		total_debris_count,
		total_spill_count,
		total_cones,
	])


func _process(delta: float) -> void:
	if not _completed:
		elapsed_time += delta
		_update_timer_ui()

	if _near_miss_radio_cooldown > 0.0:
		_near_miss_radio_cooldown = maxf(0.0, _near_miss_radio_cooldown - delta)

	if combo > 0:
		_combo_timer -= delta
		if _combo_timer <= 0.0:
			combo = 0
			_combo_timer = 0.0
			if combo_label != null:
				combo_label.visible = false
			combo_changed.emit(0, 0.0)
		else:
			_update_combo_label_only()

	_flare_poll_timer -= delta
	if _flare_poll_timer <= 0.0:
		_flare_poll_timer = 0.4
		if not _player_connected:
			_connect_player_signals()
		_poll_world_flares()


func _unhandled_input(event: InputEvent) -> void:
	if _completed and event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo and key_event.physical_keycode == KEY_R:
			_on_restart_pressed()


func get_elapsed_time_formatted() -> String:
	var total_sec := int(elapsed_time)
	var mins := total_sec / 60
	var secs := total_sec % 60
	return "%02d:%02d" % [mins, secs]


func get_current_phase_name() -> String:
	return str(PHASE_NAMES.get(current_phase, "现场处置"))


func is_completed() -> bool:
	return _completed


func next_shift() -> void:
	get_tree().paused = false
	var gs := get_node_or_null("/root/GameSettings")
	if gs != null and gs.has_method("advance_shift"):
		var advanced := bool(gs.call("advance_shift"))
		if not advanced and gs.has_method("set_selected_shift"):
			gs.call("set_selected_shift", 0)
	get_tree().reload_current_scene()


func return_to_title() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if ResourceLoader.exists("res://scenes/title.tscn"):
		get_tree().change_scene_to_file("res://scenes/title.tscn")
	else:
		get_tree().reload_current_scene()


func _apply_shift_preset() -> void:
	var gs := get_node_or_null("/root/GameSettings")
	if gs == null or not gs.has_method("get_shift_data"):
		if shift_title_label != null:
			shift_title_label.text = "班次 1/3 · %s" % _active_shift_name
		return

	var data: Dictionary = gs.call("get_shift_data", -1)
	if data.is_empty():
		return

	_active_shift_idx = int(data.get("id", 0))
	_active_shift_name = str(data.get("name", "雨夜追尾"))
	_active_base_fee = int(data.get("base_fee", BASE_DISPATCH_FEE))
	_active_traffic_speed_mult = maxf(0.5, float(data.get("traffic_speed_mult", 1.0)))
	_active_dispatch_intro = str(data.get("dispatch_intro", _active_dispatch_intro))
	par_time_seconds = float(data.get("par_time", par_time_seconds))

	var shift_count := int(gs.call("get_shift_count")) if gs.has_method("get_shift_count") else 3
	if shift_title_label != null:
		shift_title_label.text = "班次 %d/%d · %s" % [_active_shift_idx + 1, shift_count, _active_shift_name]

	if next_shift_button != null:
		next_shift_button.text = "下一班次" if (_active_shift_idx + 1 < shift_count) else "重新巡逻 (班次 1)"

	# Apply dynamic fog preset safely to WorldEnvironment
	var env_node := world_environment
	if env_node == null or not is_instance_valid(env_node):
		env_node = _find_node_by_type(get_tree().current_scene, WorldEnvironment) as WorldEnvironment
	if env_node != null and env_node.environment != null:
		var env_copy := env_node.environment.duplicate() as Environment
		if env_copy != null:
			env_copy.fog_density = float(data.get("fog_density", env_copy.fog_density))
			var fc: Variant = data.get("fog_color", env_copy.fog_light_color)
			if fc is Color:
				env_copy.fog_light_color = fc
			env_node.environment = env_copy

	# Apply rain density safely if RainParticles node is present
	var rain_node := rain_particles
	if rain_node == null or not is_instance_valid(rain_node):
		var root := get_tree().current_scene
		if root != null:
			rain_node = root.find_child("RainParticles", true, false) as Node3D
	if rain_node != null:
		var rain_amount := int(data.get("rain_amount", 120))
		if "amount_ratio" in rain_node:
			rain_node.set("amount_ratio", clampf(float(rain_amount) / 180.0, 0.3, 1.0))
		elif "amount" in rain_node:
			rain_node.set("amount", maxi(rain_amount, 24))


func _find_node_by_type(root: Node, target_type: Variant) -> Node:
	if root == null:
		return null
	if is_instance_of(root, target_type):
		return root
	for child in root.get_children():
		var found := _find_node_by_type(child, target_type)
		if found != null:
			return found
	return null


func _on_traffic_child_entered(node: Node) -> void:
	if not (node is TrafficVehicle):
		return
	var v := node as TrafficVehicle
	v.fast_speed *= _active_traffic_speed_mult
	v.safe_speed *= lerpf(1.0, _active_traffic_speed_mult, 0.65)
	v.brake_speed *= lerpf(1.0, _active_traffic_speed_mult, 0.45)
	v.current_speed *= _active_traffic_speed_mult


func _connect_player_signals() -> void:
	if _player_connected:
		return
	var target := player_node
	if target == null or not is_instance_valid(target):
		target = get_tree().get_first_node_in_group("player") as Node3D
	if target == null:
		return
	player_node = target
	_player_connected = true

	if target.has_signal("flare_deployed"):
		target.connect("flare_deployed", _on_flare_deployed)
	if target.has_signal("flare_count_changed"):
		target.connect("flare_count_changed", _on_flare_count_changed)
	var rem_val: Variant = target.get("flare_count")
	var max_val: Variant = target.get("max_flare_count")
	if rem_val != null and max_val != null:
		flares_remaining = int(rem_val)
		flares_max = int(max_val)
		_update_flare_ui()


func _poll_world_flares() -> void:
	var world_count := 0
	for node in get_tree().get_nodes_in_group("road_flares"):
		if is_instance_valid(node):
			world_count += 1
	if world_count > flares_deployed:
		flares_deployed = world_count
		if not _flare_announced and flares_deployed > 0:
			_flare_announced = true
			_post_dispatch("调度中心：收到道路耀斑信号，前方来车已提前减速。", Color(1.0, 0.52, 0.28, 1.0))
		_update_flare_ui()


func _on_flare_deployed(_flare: Node3D) -> void:
	flares_deployed += 1
	if not _flare_announced:
		_flare_announced = true
		_post_dispatch("调度中心：收到道路耀斑信号，前方来车已提前减速。", Color(1.0, 0.52, 0.28, 1.0))
	else:
		_show_warning_banner("✦ 道路耀斑已布设！来车提前制动 (+%d 安全分)" % FLARE_BONUS_PER_FLARE, Color(1.0, 0.62, 0.28, 1.0))
	_update_flare_ui()


func _on_flare_count_changed(remaining: int, max_count: int) -> void:
	flares_remaining = remaining
	flares_max = max_count
	_update_flare_ui()


func _count_initial_debris() -> int:
	if debris_container == null:
		return 0
	var count: int = 0
	for child in debris_container.get_children():
		if child is DebrisItem and (child as DebrisItem).counts_for_cleanup:
			count += 1
	return count


func _setup_initial_spills() -> int:
	if spill_container == null:
		return 0
	var count: int = 0
	for child in spill_container.get_children():
		if child is SpillPatch:
			var patch := child as SpillPatch
			patch.cleaned.connect(_on_spill_cleaned)
			count += 1
	return count


func _setup_cone_slots() -> int:
	if cone_slot_container == null:
		return 0
	var count: int = 0
	for child in cone_slot_container.get_children():
		if child is ConeSlot:
			var slot := child as ConeSlot
			slot.cone_placed.connect(_on_cone_placed)
			count += 1
	return count


func _on_collection_zone_body_entered(body: Node3D) -> void:
	if not (body is DebrisItem):
		return
	var item := body as DebrisItem
	if item.is_collected or not item.counts_for_cleanup:
		return

	item.is_collected = true
	cleaned_debris_count += 1
	cleaned_count += 1
	print("[RoadClear] 已回收 %s (%d / %d)" % [item.display_name, cleaned_count, total_count])
	item.queue_free()
	_advance_combo()
	_on_progress_changed(0.16)


func _on_spill_cleaned(patch: SpillPatch) -> void:
	cleaned_spill_count += 1
	cleaned_count += 1
	print("[RoadClear] 已清理 %s (%d / %d)" % [patch.display_name, cleaned_count, total_count])
	_advance_combo()
	_on_progress_changed(0.08)


func _on_cone_placed(_slot: ConeSlot, used_item: DebrisItem) -> void:
	cones_placed += 1
	var counted_as_debris := false
	if used_item != null and is_instance_valid(used_item) and used_item.counts_for_cleanup:
		cleaned_debris_count += 1
		cleaned_count += 1
		counted_as_debris = true

	var ratio := float(cones_placed) / float(maxi(total_cones, 1))
	if traffic_spawner != null:
		traffic_spawner.set_roadblock_ratio(ratio)

	if not _road_blocked and total_cones > 0 and cones_placed >= total_cones:
		_road_blocked = true
		if traffic_spawner != null:
			traffic_spawner.set_road_blocked(true)
		_set_phase(MissionPhase.CLEAR)
		_show_warning_banner("✓ 封路完成！来车已减速并绕行安全车道", Color(0.42, 1.0, 0.65, 1.0))
		_post_dispatch("干得漂亮！封控到位，车流已减速绕行。", Color(0.42, 1.0, 0.65, 1.0))
		print("[RoadClear] 封路完成！来车已减速绕行")
	else:
		_post_dispatch("调度中心：封控进行中 (%d/%d)，继续补齐剩余锥桶。" % [cones_placed, total_cones], Color(1.0, 0.80, 0.34, 1.0))
		print("[RoadClear] 封路进度: %d / %d" % [cones_placed, total_cones])

	_update_ui()
	if counted_as_debris:
		_advance_combo()
		_on_progress_changed(0.08)
	else:
		get_tree().call_group("player", "add_trauma", 0.06)


func _on_safety_state_changed(level: int, label_text: String) -> void:
	_safety_level = level
	_safety_text = label_text
	_update_safety_badge_ui()


func _on_near_miss_triggered(_vehicle: TrafficVehicle) -> void:
	if _completed or _road_blocked or _near_miss_radio_cooldown > 0.0:
		return
	_near_miss_radio_cooldown = 9.0
	_post_dispatch("注意！前方来车未减速，请尽快完成封控！", Color(1.0, 0.48, 0.30, 1.0))


func _on_incident_triggered() -> void:
	if _completed:
		return
	incident_count += 1
	_play_damage_flash()
	_show_warning_banner("⚠ 险情！未封路进入行车道 (-%d 分)" % INCIDENT_PENALTY, Color(1.0, 0.35, 0.32, 1.0))
	_post_dispatch("调度中心：监测到险情！注意自身安全，立即完善警戒！", Color(1.0, 0.35, 0.32, 1.0))
	_call_sfx("play_warning")
	_update_ui()
	print("[RoadClear] 发生险情！累计险情: %d" % incident_count)


func _advance_combo() -> void:
	if _combo_timer > 0.0:
		combo = mini(combo + 1, max_combo)
	else:
		combo = 1
	_combo_timer = combo_window
	max_combo_reached = maxi(max_combo_reached, combo)
	if combo >= 2:
		combo_bonus_total = mini(combo_bonus_total + (combo - 1) * COMBO_BONUS_PER_STEP, COMBO_BONUS_CAP)
		_call_sfx_arg("play_combo", combo)
	_pop_combo_ui()
	combo_changed.emit(combo, _combo_timer)


func _on_progress_changed(trauma_amount: float) -> void:
	if current_phase == MissionPhase.SECURE and cleaned_count > 0:
		_set_phase(MissionPhase.CLEAR)

	if not _halfway_announced and total_count >= 4 and cleaned_count * 2 >= total_count and cleaned_count < total_count:
		_halfway_announced = true
		_post_dispatch("调度中心：清理进度过半，保持节奏！", Color(0.55, 0.92, 1.0, 1.0))

	_update_ui()
	_pop_progress_ui()
	_call_sfx("play_collect")
	get_tree().call_group("player", "add_trauma", trauma_amount)

	if not _completed and total_count > 0 and cleaned_count >= total_count:
		_completed = true
		_set_phase(MissionPhase.RESTORE)
		if total_cones == 0 or _road_blocked:
			_post_dispatch("道路即将恢复通行，辛苦了！", Color(0.45, 1.0, 0.65, 1.0))
		else:
			_post_dispatch("调度中心：路面已清障完毕，下次记得先完成封控！", Color(1.0, 0.82, 0.36, 1.0))
		_show_complete_ui()
		_call_sfx("play_complete")
		print("[RoadClear] 路段已畅通！")


func _set_phase(next_phase: int) -> void:
	if current_phase == next_phase:
		return
	current_phase = next_phase
	_update_phase_ui()
	mission_phase_changed.emit(current_phase, get_current_phase_name())


func _update_ui() -> void:
	if progress_label != null:
		if total_count > 0 and cleaned_count >= total_count:
			progress_label.text = "已清理: %d / %d (全部完成)" % [cleaned_count, total_count]
		elif total_spill_count > 0:
			progress_label.text = "已清理: %d / %d (大件 %d/%d · 污渍 %d/%d)" % [
				cleaned_count,
				total_count,
				cleaned_debris_count,
				total_debris_count,
				cleaned_spill_count,
				total_spill_count,
			]
		else:
			progress_label.text = "已清理: %d / %d" % [cleaned_count, total_count]

	if roadblock_label != null:
		if total_cones > 0 and _road_blocked:
			roadblock_label.text = "封路: %d/%d (已安全绕行)  |  险情: %d" % [cones_placed, total_cones, incident_count]
			roadblock_label.modulate = Color(0.55, 1.0, 0.72, 1.0) if incident_count == 0 else Color(1.0, 0.85, 0.45, 1.0)
		else:
			roadblock_label.text = "封路: %d/%d (未封路·注意来车)  |  险情: %d" % [cones_placed, total_cones, incident_count]
			roadblock_label.modulate = Color(1.0, 0.78, 0.35, 1.0) if incident_count == 0 else Color(1.0, 0.42, 0.38, 1.0)

	_update_timer_ui()
	_update_phase_ui()
	_update_flare_ui()
	_update_safety_badge_ui()


func _update_timer_ui() -> void:
	if timer_label != null:
		timer_label.text = "耗时 %s" % get_elapsed_time_formatted()


func _update_phase_ui() -> void:
	if phase_label == null:
		return
	phase_label.text = get_current_phase_name()
	match current_phase:
		MissionPhase.SECURE:
			phase_label.modulate = Color(1.0, 0.82, 0.36, 1.0)
		MissionPhase.CLEAR:
			phase_label.modulate = Color(0.48, 0.90, 1.0, 1.0)
		MissionPhase.RESTORE:
			phase_label.modulate = Color(0.42, 1.0, 0.65, 1.0)


func _update_flare_ui() -> void:
	if flare_label == null:
		return
	if flares_max > 0:
		flare_label.text = "耀斑: %d/%d (已布设 %d)" % [flares_remaining, flares_max, flares_deployed]
	else:
		flare_label.text = "耀斑已布设: %d" % flares_deployed


func _update_safety_badge_ui() -> void:
	if safety_badge_label == null:
		return
	safety_badge_label.text = _safety_text
	match _safety_level:
		0:
			safety_badge_label.modulate = Color(1.0, 0.36, 0.32, 1.0)
		1:
			safety_badge_label.modulate = Color(1.0, 0.80, 0.30, 1.0)
		_:
			safety_badge_label.modulate = Color(0.42, 1.0, 0.65, 1.0)


func _update_combo_label_only() -> void:
	if combo_label == null or combo <= 0:
		return
	combo_label.visible = true
	if combo >= 2:
		combo_label.text = "连击 x%d  (%.1fs)" % [combo, _combo_timer]
		combo_label.modulate = _combo_color(combo)
	else:
		combo_label.text = "效率 x1  (%.1fs)" % _combo_timer
		combo_label.modulate = Color(0.86, 0.90, 0.96, 0.85)


func _combo_color(level: int) -> Color:
	if level >= 4:
		return Color(1.0, 0.42, 0.25, 1.0)
	if level == 3:
		return Color(1.0, 0.78, 0.24, 1.0)
	return Color(0.48, 0.96, 0.74, 1.0)


func _pop_progress_ui() -> void:
	if progress_label == null:
		return
	if _progress_tween and _progress_tween.is_valid():
		_progress_tween.kill()

	progress_label.pivot_offset = Vector2(0.0, progress_label.size.y * 0.5)
	progress_label.scale = Vector2(1.22, 1.22)
	var rest_modulate := Color(0.55, 1.0, 0.72, 1.0) if cleaned_count >= total_count else Color.WHITE
	progress_label.modulate = Color(0.55, 1.0, 0.72, 1.0)

	_progress_tween = create_tween().set_parallel(true)
	_progress_tween.set_ignore_time_scale(true)
	_progress_tween.tween_property(progress_label, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_progress_tween.tween_property(progress_label, "modulate", rest_modulate, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _pop_combo_ui() -> void:
	if combo_label == null:
		return
	_update_combo_label_only()
	if _combo_tween and _combo_tween.is_valid():
		_combo_tween.kill()
	combo_label.pivot_offset = combo_label.size * 0.5
	combo_label.scale = Vector2(1.28, 1.28) if combo >= 2 else Vector2(1.08, 1.08)
	_combo_tween = create_tween()
	_combo_tween.set_ignore_time_scale(true)
	_combo_tween.tween_property(combo_label, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _post_dispatch(message: String, accent: Color) -> void:
	dispatch_message_posted.emit(message, accent)
	if dispatch_label == null:
		return
	_call_sfx("play_radio_beep")
	if _dispatch_tween and _dispatch_tween.is_valid():
		_dispatch_tween.kill()
	dispatch_label.text = message
	dispatch_label.modulate = Color(accent.r, accent.g, accent.b, 1.0)
	dispatch_label.visible = true
	_dispatch_tween = create_tween()
	_dispatch_tween.tween_interval(4.2)
	_dispatch_tween.tween_property(dispatch_label, "modulate:a", 0.55, 0.65)


func _play_damage_flash() -> void:
	if damage_flash == null:
		return
	if _flash_tween and _flash_tween.is_valid():
		_flash_tween.kill()
	var col := damage_flash.color
	col.a = 0.48
	damage_flash.color = col
	_flash_tween = create_tween()
	_flash_tween.tween_property(damage_flash, "color:a", 0.0, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _show_warning_banner(msg: String, text_color: Color) -> void:
	if warning_label == null:
		return
	if _warning_tween and _warning_tween.is_valid():
		_warning_tween.kill()
	warning_label.text = msg
	warning_label.modulate = Color(text_color.r, text_color.g, text_color.b, 1.0)
	warning_label.visible = true
	_warning_tween = create_tween()
	_warning_tween.tween_interval(1.8)
	_warning_tween.tween_property(warning_label, "modulate:a", 0.0, 0.45)
	_warning_tween.tween_callback(func() -> void: warning_label.visible = false)


func _compute_grade(final_score: int) -> String:
	var roadblock_ok := total_cones == 0 or _road_blocked
	var partial_roadblock_ok := total_cones == 0 or cones_placed * 5 >= total_cones * 3
	if incident_count == 0 and roadblock_ok and final_score >= 1650:
		return "S"
	if incident_count <= 1 and partial_roadblock_ok and final_score >= 1350:
		return "A"
	if final_score >= 1000:
		return "B"
	return "C"


func _grade_color(grade: String) -> Color:
	match grade:
		"S":
			return Color(1.0, 0.84, 0.24, 1.0)
		"A":
			return Color(0.42, 1.0, 0.65, 1.0)
		"B":
			return Color(0.48, 0.82, 1.0, 1.0)
		_:
			return Color(0.86, 0.68, 0.56, 1.0)


func _show_complete_ui() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var roadblock_bonus := ROADBLOCK_FULL_BONUS if (total_cones > 0 and cones_placed >= total_cones) else cones_placed * ROADBLOCK_PARTIAL_BONUS
	var flare_bonus := mini(flares_deployed * FLARE_BONUS_PER_FLARE, FLARE_BONUS_CAP)
	var time_bonus := 0
	if elapsed_time < par_time_seconds and par_time_seconds > 0.0:
		time_bonus = int(round(((par_time_seconds - elapsed_time) / par_time_seconds) * float(PAR_TIME_MAX_BONUS)))
	var penalty := incident_count * INCIDENT_PENALTY
	var final_score := maxi(0, _active_base_fee + roadblock_bonus + flare_bonus + combo_bonus_total + time_bonus - penalty)
	var grade := _compute_grade(final_score)

	var gs := get_node_or_null("/root/GameSettings")
	if gs != null and gs.has_method("record_shift_result"):
		_is_new_best = bool(gs.call("record_shift_result", _active_shift_idx, final_score, grade, elapsed_time))

	mission_completed.emit(final_score, grade)

	if grade_label != null:
		grade_label.text = grade
		grade_label.modulate = _grade_color(grade)
		grade_label.visible = true

	if settlement_panel != null and settlement_details_label != null:
		var cone_note := "" if (total_cones == 0 or _road_blocked) else " (未封满)"
		var best_tag := "  ★ 新纪录!" if _is_new_best else ""
		settlement_details_label.text = (
			"班次: %s    |    评级: %s%s\n"
			+ "耗时: %s  (目标 %02d:%02d)\n"
			+ "清障: %d/%d  (大件 %d/%d · 污渍 %d/%d)\n"
			+ "封路锥桶: %d/%d%s  |  耀斑: %d\n"
			+ "最高连击: x%d  |  险情: %d 次\n"
			+ "────────────────────────\n"
			+ "基础出车费: +%d\n"
			+ "封路合规奖: +%d   |   耀斑安全奖: +%d\n"
			+ "连击效率奖: +%d   |   准时速度奖: +%d\n"
			+ "险情扣款: -%d\n"
			+ "最终结算得分: %d"
		) % [
			_active_shift_name,
			grade,
			best_tag,
			get_elapsed_time_formatted(),
			int(par_time_seconds) / 60,
			int(par_time_seconds) % 60,
			cleaned_count,
			total_count,
			cleaned_debris_count,
			total_debris_count,
			cleaned_spill_count,
			total_spill_count,
			cones_placed,
			total_cones,
			cone_note,
			flares_deployed,
			maxi(1, max_combo_reached),
			incident_count,
			_active_base_fee,
			roadblock_bonus,
			flare_bonus,
			combo_bonus_total,
			time_bonus,
			penalty,
			final_score,
		]
		settlement_panel.visible = true
		settlement_panel.pivot_offset = settlement_panel.size * 0.5
		settlement_panel.scale = Vector2(0.82, 0.82)
		settlement_panel.modulate = Color(1.0, 1.0, 1.0, 0.0)

		if _complete_tween and _complete_tween.is_valid():
			_complete_tween.kill()
		_complete_tween = create_tween().set_parallel(true)
		_complete_tween.set_ignore_time_scale(true)
		_complete_tween.tween_property(settlement_panel, "scale", Vector2.ONE, 0.34).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_complete_tween.tween_property(settlement_panel, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		return

	if complete_label == null:
		return
	if _complete_tween and _complete_tween.is_valid():
		_complete_tween.kill()

	complete_label.text = "路段已畅通！[%s]\n最终得分: %d  |  耗时 %s" % [grade, final_score, get_elapsed_time_formatted()]
	complete_label.visible = true
	complete_label.pivot_offset = complete_label.size * 0.5
	complete_label.scale = Vector2(0.75, 0.75)
	complete_label.modulate = Color(1.0, 1.0, 1.0, 0.0)

	_complete_tween = create_tween().set_parallel(true)
	_complete_tween.set_ignore_time_scale(true)
	_complete_tween.tween_property(complete_label, "scale", Vector2.ONE, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_complete_tween.tween_property(complete_label, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _call_sfx(method_name: String) -> void:
	var sfx := get_tree().get_first_node_in_group("sfx")
	if sfx != null and sfx.has_method(method_name):
		sfx.call(method_name)


func _call_sfx_arg(method_name: String, arg: Variant) -> void:
	var sfx := get_tree().get_first_node_in_group("sfx")
	if sfx != null and sfx.has_method(method_name):
		sfx.call(method_name, arg)


func _on_restart_pressed() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()
