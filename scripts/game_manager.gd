extends Node

const BASE_DISPATCH_FEE: int = 1000
const ROADBLOCK_FULL_BONUS: int = 300
const ROADBLOCK_PARTIAL_BONUS: int = 50
const INCIDENT_PENALTY: int = 150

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

var cleaned_count: int = 0
var total_count: int = 0
var cleaned_debris_count: int = 0
var total_debris_count: int = 0
var cleaned_spill_count: int = 0
var total_spill_count: int = 0
var cones_placed: int = 0
var total_cones: int = 0
var incident_count: int = 0

var _road_blocked: bool = false
var _progress_tween: Tween
var _complete_tween: Tween
var _flash_tween: Tween
var _warning_tween: Tween
var _completed: bool = false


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
	if damage_flash != null:
		var col := damage_flash.color
		col.a = 0.0
		damage_flash.color = col
	if restart_button != null:
		restart_button.pressed.connect(_on_restart_pressed)

	_update_ui()

	if collection_zone != null:
		collection_zone.body_entered.connect(_on_collection_zone_body_entered)
	else:
		push_warning("GameManager: collection_zone is not assigned.")

	if traffic_spawner != null:
		traffic_spawner.incident_triggered.connect(_on_incident_triggered)

	print("[RoadClear] 事故现场初始化完成，待清理散落物: %d，地面污渍: %d，封路点位: %d" % [
		total_debris_count,
		total_spill_count,
		total_cones,
	])


func _unhandled_input(event: InputEvent) -> void:
	if _completed and event is InputEventKey:
		var key_event := event as InputEventKey
		if key_event.pressed and not key_event.echo and key_event.physical_keycode == KEY_R:
			_on_restart_pressed()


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
	_on_progress_changed(0.16)


func _on_spill_cleaned(patch: SpillPatch) -> void:
	cleaned_spill_count += 1
	cleaned_count += 1
	print("[RoadClear] 已清理 %s (%d / %d)" % [patch.display_name, cleaned_count, total_count])
	_on_progress_changed(0.08)


func _on_cone_placed(_slot: ConeSlot, used_item: DebrisItem) -> void:
	cones_placed += 1
	var counted_as_debris := false
	if used_item != null and is_instance_valid(used_item) and used_item.counts_for_cleanup:
		cleaned_debris_count += 1
		cleaned_count += 1
		counted_as_debris = true

	if not _road_blocked and total_cones > 0 and cones_placed >= total_cones:
		_road_blocked = true
		if traffic_spawner != null:
			traffic_spawner.set_road_blocked(true)
		_show_warning_banner("✓ 封路完成！来车已减速并绕行安全车道", Color(0.42, 1.0, 0.65, 1.0))
		print("[RoadClear] 封路完成！来车已减速绕行")
	else:
		print("[RoadClear] 封路进度: %d / %d" % [cones_placed, total_cones])

	_update_ui()
	if counted_as_debris:
		_on_progress_changed(0.08)
	else:
		get_tree().call_group("player", "add_trauma", 0.06)


func _on_incident_triggered() -> void:
	if _completed:
		return
	incident_count += 1
	_play_damage_flash()
	_show_warning_banner("⚠ 险情！未封路进入行车道 (-%d 分)" % INCIDENT_PENALTY, Color(1.0, 0.35, 0.32, 1.0))
	get_tree().call_group("sfx", "play_warning")
	_update_ui()
	print("[RoadClear] 发生险情！累计险情: %d" % incident_count)


func _on_progress_changed(trauma_amount: float) -> void:
	_update_ui()
	_pop_progress_ui()
	get_tree().call_group("sfx", "play_collect")
	get_tree().call_group("player", "add_trauma", trauma_amount)

	if not _completed and total_count > 0 and cleaned_count >= total_count:
		_completed = true
		_show_complete_ui()
		get_tree().call_group("sfx", "play_complete")
		print("[RoadClear] 路段已畅通！")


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


func _pop_progress_ui() -> void:
	if progress_label == null:
		return
	if _progress_tween and _progress_tween.is_valid():
		_progress_tween.kill()

	progress_label.pivot_offset = Vector2(0.0, progress_label.size.y * 0.5)
	progress_label.scale = Vector2(1.24, 1.24)
	var rest_modulate := Color(0.55, 1.0, 0.72, 1.0) if cleaned_count >= total_count else Color.WHITE
	progress_label.modulate = Color(0.55, 1.0, 0.72, 1.0)

	_progress_tween = create_tween().set_parallel(true)
	_progress_tween.set_ignore_time_scale(true)
	_progress_tween.tween_property(progress_label, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_progress_tween.tween_property(progress_label, "modulate", rest_modulate, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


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
	_warning_tween.tween_interval(1.6)
	_warning_tween.tween_property(warning_label, "modulate:a", 0.0, 0.45)
	_warning_tween.tween_callback(func() -> void: warning_label.visible = false)


func _show_complete_ui() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var roadblock_bonus := ROADBLOCK_FULL_BONUS if (total_cones > 0 and cones_placed >= total_cones) else cones_placed * ROADBLOCK_PARTIAL_BONUS
	var penalty := incident_count * INCIDENT_PENALTY
	var final_score := maxi(0, BASE_DISPATCH_FEE + roadblock_bonus - penalty)

	if settlement_panel != null and settlement_details_label != null:
		settlement_details_label.text = (
			"清障完成: %d / %d\n"
			+ "封路完成度: %d / %d\n"
			+ "险情 / 撞击: %d 次\n"
			+ "────────────────────\n"
			+ "基础出车费: +%d\n"
			+ "封路合规奖励: +%d\n"
			+ "险情扣款: -%d\n"
			+ "最终得分: %d"
		) % [
			cleaned_count,
			total_count,
			cones_placed,
			total_cones,
			incident_count,
			BASE_DISPATCH_FEE,
			roadblock_bonus,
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

	complete_label.text = "路段已畅通！\n最终得分: %d" % final_score
	complete_label.visible = true
	complete_label.pivot_offset = complete_label.size * 0.5
	complete_label.scale = Vector2(0.75, 0.75)
	complete_label.modulate = Color(1.0, 1.0, 1.0, 0.0)

	_complete_tween = create_tween().set_parallel(true)
	_complete_tween.set_ignore_time_scale(true)
	_complete_tween.tween_property(complete_label, "scale", Vector2.ONE, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_complete_tween.tween_property(complete_label, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _on_restart_pressed() -> void:
	get_tree().reload_current_scene()
