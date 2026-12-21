extends Node3D

const MAIN_SCENE_PATH: String = "res://scenes/main.tscn"

@export var camera: Camera3D
@export var world_environment: WorldEnvironment
@export var sedan_node: Node3D
@export var van_node: Node3D
@export var rain_particles: CPUParticles3D
@export var pause_menu: Node
@export var play_button: Button
@export var settings_button: Button
@export var quit_button: Button
@export var shift_cards_container: Container
@export var selected_info_label: Label

var _orbit_t: float = 0.0
var _selected_idx: int = 0
var _card_buttons: Array[Button] = []
var _normal_style: StyleBoxFlat
var _selected_style: StyleBoxFlat


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false

	_normal_style = StyleBoxFlat.new()
	_normal_style.bg_color = Color(0.05, 0.075, 0.125, 0.80)
	_normal_style.border_color = Color(0.32, 0.46, 0.68, 0.58)
	_normal_style.set_border_width_all(1)
	_normal_style.border_width_left = 3
	_normal_style.set_corner_radius_all(8)
	_normal_style.content_margin_left = 14
	_normal_style.content_margin_right = 14
	_normal_style.content_margin_top = 10
	_normal_style.content_margin_bottom = 10

	_selected_style = _normal_style.duplicate() as StyleBoxFlat
	_selected_style.bg_color = Color(0.10, 0.14, 0.21, 0.90)
	_selected_style.border_color = Color(1.0, 0.72, 0.18, 0.95)
	_selected_style.set_border_width_all(2)
	_selected_style.border_width_left = 4

	var gs := _get_settings()
	if gs != null:
		_selected_idx = int(gs.get("selected_shift"))
		if gs.has_signal("settings_changed"):
			gs.connect("settings_changed", _refresh_shift_ui)

	if play_button != null:
		play_button.pressed.connect(_on_play_pressed)
	if settings_button != null:
		settings_button.pressed.connect(_on_settings_pressed)
	if quit_button != null:
		quit_button.pressed.connect(_on_quit_pressed)

	_build_shift_cards()
	_apply_shift_preview(_selected_idx)


func _process(delta: float) -> void:
	if camera == null:
		return
	_orbit_t += delta * 0.16
	# Slow silky orbital camera gliding over the wet rain-slicked accident diorama
	var cam_x := -1.8 + sin(_orbit_t) * 2.8
	var cam_z := 11.2 + cos(_orbit_t * 0.75) * 2.2
	var cam_y := 2.35 + sin(_orbit_t * 0.5) * 0.28
	camera.position = Vector3(cam_x, cam_y, cam_z)
	camera.look_at(Vector3(1.4, 1.05, -4.5), Vector3.UP)


func _build_shift_cards() -> void:
	if shift_cards_container == null:
		return
	for c in shift_cards_container.get_children():
		c.queue_free()
	_card_buttons.clear()

	var gs := _get_settings()
	var count := 3
	if gs != null and gs.has_method("get_shift_count"):
		count = int(gs.call("get_shift_count"))

	for i in count:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(228, 86)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 15)
		btn.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0, 1.0))
		btn.pressed.connect(_on_shift_selected.bind(i))
		shift_cards_container.add_child(btn)
		_card_buttons.append(btn)

	_refresh_shift_ui()


func _refresh_shift_ui() -> void:
	var gs := _get_settings()
	for i in _card_buttons.size():
		var btn := _card_buttons[i]
		var info := _get_shift_info(i)
		var code := str(info.get("code", "S-0%d" % (i + 1)))
		var title := str(info.get("name", "班次 %d" % (i + 1)))
		var best_line := "暂无纪录"
		if gs != null and gs.has_method("get_best_result"):
			var best: Dictionary = gs.call("get_best_result", i)
			if not best.is_empty():
				best_line = "最佳: [%s] %d 分" % [str(best.get("grade", "C")), int(best.get("score", 0))]
		btn.text = "%s · %s\n%s" % [code, title, best_line]
		var style := _selected_style if i == _selected_idx else _normal_style
		btn.add_theme_stylebox_override("normal", style)
		btn.add_theme_stylebox_override("hover", _selected_style)
		btn.add_theme_stylebox_override("pressed", _selected_style)

	if selected_info_label != null:
		var sel := _get_shift_info(_selected_idx)
		selected_info_label.text = "%s  |  基础出车费 +%d  |  标准耗时 %ds" % [
			str(sel.get("description", "")),
			int(sel.get("base_fee", 1000)),
			int(sel.get("par_time", 180)),
		]


func _apply_shift_preview(idx: int) -> void:
	var info := _get_shift_info(idx)
	if world_environment != null and world_environment.environment != null:
		var env := world_environment.environment
		env.fog_density = float(info.get("fog_density", 0.018))
		var fc: Variant = info.get("fog_color", null)
		if fc is Color:
			env.fog_light_color = fc as Color
	if rain_particles != null:
		var target_amt := maxi(40, int(info.get("rain_amount", 120)))
		rain_particles.amount = target_amt

	var use_van := (str(info.get("wreck_type", "sedan")) == "van")
	if sedan_node != null:
		sedan_node.visible = not use_van
		for c in sedan_node.get_children():
			if c is CPUParticles3D:
				(c as CPUParticles3D).emitting = not use_van
			elif c is Light3D:
				(c as Light3D).visible = not use_van
	if van_node != null:
		van_node.visible = use_van
		for c in van_node.get_children():
			if c is CPUParticles3D:
				(c as CPUParticles3D).emitting = use_van
			elif c is Light3D:
				(c as Light3D).visible = use_van


func _on_shift_selected(idx: int) -> void:
	_selected_idx = idx
	var gs := _get_settings()
	if gs != null and gs.has_method("set_selected_shift"):
		gs.call("set_selected_shift", idx)
	_refresh_shift_ui()
	_apply_shift_preview(idx)


func _on_play_pressed() -> void:
	var gs := _get_settings()
	if gs != null and gs.has_method("set_selected_shift"):
		gs.call("set_selected_shift", _selected_idx, false)
	get_tree().change_scene_to_file(MAIN_SCENE_PATH)


func _on_settings_pressed() -> void:
	if pause_menu != null and pause_menu.has_method("open_settings_only"):
		pause_menu.call("open_settings_only")


func _on_quit_pressed() -> void:
	get_tree().quit()


func _get_settings() -> Node:
	return get_node_or_null("/root/GameSettings")


func _get_shift_info(idx: int) -> Dictionary:
	var gs := _get_settings()
	if gs != null and gs.has_method("get_shift_data"):
		return gs.call("get_shift_data", idx)
	var fallback: Array[Dictionary] = [
		{"code": "S-01", "name": "雨夜追尾", "description": "东向主线夜间双车追尾，路面湿滑，中雨。", "base_fee": 1000, "par_time": 180, "fog_density": 0.018, "rain_amount": 120, "wreck_type": "sedan"},
		{"code": "S-02", "name": "危险品漏油", "description": "厢式货车碰撞漏油，暴雨强反光，需优先封控。", "base_fee": 1350, "par_time": 200, "fog_density": 0.024, "rain_amount": 180, "wreck_type": "van"},
		{"code": "S-03", "name": "浓雾连环", "description": "浓雾低能见度高速路段，车流更快，高危出警。", "base_fee": 1600, "par_time": 220, "fog_density": 0.036, "rain_amount": 100, "wreck_type": "sedan"},
	]
	return fallback[clampi(idx, 0, fallback.size() - 1)]
