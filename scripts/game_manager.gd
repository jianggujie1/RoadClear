extends Node

@export var collection_zone: Area3D
@export var debris_container: Node3D
@export var progress_label: Label
@export var complete_label: Label

var cleaned_count: int = 0
var total_count: int = 0


func _ready() -> void:
	total_count = _count_initial_debris()
	if complete_label != null:
		complete_label.visible = false
	_update_ui()

	if collection_zone != null:
		collection_zone.body_entered.connect(_on_collection_zone_body_entered)
	else:
		push_warning("GameManager: collection_zone is not assigned.")

	print("[RoadClear] 事故现场初始化完成，待清理散落物: %d" % total_count)


func _count_initial_debris() -> int:
	if debris_container == null:
		return 8
	var count: int = 0
	for child in debris_container.get_children():
		if child is DebrisItem:
			count += 1
	return count


func _on_collection_zone_body_entered(body: Node3D) -> void:
	if not (body is DebrisItem):
		return
	var item := body as DebrisItem
	if item.is_collected:
		return

	item.is_collected = true
	cleaned_count += 1
	print("[RoadClear] 已回收 %s (%d / %d)" % [item.display_name, cleaned_count, total_count])
	item.queue_free()
	_update_ui()

	if cleaned_count >= total_count:
		if complete_label != null:
			complete_label.text = "路段已畅通！"
			complete_label.visible = true
		print("[RoadClear] 路段已畅通！")


func _update_ui() -> void:
	if progress_label != null:
		progress_label.text = "已清理: %d / %d" % [cleaned_count, total_count]
