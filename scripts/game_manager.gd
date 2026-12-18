extends Node

@export var collection_zone: Area3D
@export var debris_container: Node3D
@export var spill_container: Node3D
@export var progress_label: Label
@export var complete_label: Label

var cleaned_count: int = 0
var total_count: int = 0
var cleaned_debris_count: int = 0
var total_debris_count: int = 0
var cleaned_spill_count: int = 0
var total_spill_count: int = 0
var _progress_tween: Tween
var _complete_tween: Tween
var _completed: bool = false


func _ready() -> void:
	total_debris_count = _count_initial_debris()
	total_spill_count = _setup_initial_spills()
	total_count = total_debris_count + total_spill_count
	if complete_label != null:
		complete_label.visible = false
	_update_ui()

	if collection_zone != null:
		collection_zone.body_entered.connect(_on_collection_zone_body_entered)
	else:
		push_warning("GameManager: collection_zone is not assigned.")

	print("[RoadClear] 事故现场初始化完成，待清理散落物: %d，地面污渍: %d" % [total_debris_count, total_spill_count])


func _count_initial_debris() -> int:
	if debris_container == null:
		return 0
	var count: int = 0
	for child in debris_container.get_children():
		if child is DebrisItem:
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


func _on_collection_zone_body_entered(body: Node3D) -> void:
	if not (body is DebrisItem):
		return
	var item := body as DebrisItem
	if item.is_collected:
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


func _show_complete_ui() -> void:
	if complete_label == null:
		return
	if _complete_tween and _complete_tween.is_valid():
		_complete_tween.kill()

	complete_label.text = "路段已畅通！\n全部 %d 处散落物与污渍已清理完毕" % total_count
	complete_label.visible = true
	complete_label.pivot_offset = complete_label.size * 0.5
	complete_label.scale = Vector2(0.75, 0.75)
	complete_label.modulate = Color(1.0, 1.0, 1.0, 0.0)

	_complete_tween = create_tween().set_parallel(true)
	_complete_tween.set_ignore_time_scale(true)
	_complete_tween.tween_property(complete_label, "scale", Vector2.ONE, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_complete_tween.tween_property(complete_label, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
