class_name UnlockPresenter
extends Node

signal platform_unlock_requested(payload: Dictionary)

var _toast_layer: CanvasLayer
var _toast_queue: Array[Dictionary] = []
var _toast_showing := false


class UnlockBadge extends Label:
	func _ready() -> void:
		mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
		var rim := Color("ffdb82")
		var pill := MenuStyle.panel(Color("11172b"), 12, rim)
		pill.content_margin_left = 28
		pill.content_margin_right = 12
		add_theme_stylebox_override("normal", pill)
		add_theme_color_override("font_color", Color("fff5d6"))
		add_theme_font_override("font", MenuStyle.bold())
		add_theme_font_size_override("font_size", 14)
		vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		clip_text = true
		text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var trophy := TextureRect.new()
		trophy.texture = preload("res://assets/icons/trophy.svg")
		trophy.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		trophy.modulate = rim
		trophy.size = Vector2(16, 16)
		trophy.position = Vector2(8, 3)
		add_child(trophy)
		get_viewport().size_changed.connect(place, CONNECT_DEFERRED)
		SceneTransition.transition_completed.connect(place)
		place()
		place.call_deferred()

	func place() -> void:
		var view := get_viewport_rect()
		var insets := SafeAreaManager.get_insets()
		var center := view.get_center().x
		var top := float(insets.top) + 6.0
		var scene := get_tree().current_scene
		var header := scene.get_node_or_null("%Header") as Control if scene else null
		if header and header.is_visible_in_tree():
			var bounds := header.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, header.size)
			center = bounds.get_center().x
			top = maxf(top, bounds.end.y)
		var width := get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 44.0
		var left := float(insets.left) + 6.0
		var right := view.end.x - float(insets.right) - 6.0
		size = Vector2(minf(width, right - left), 22)
		position = Vector2(clampf(center - size.x * 0.5, left, right - size.x), minf(top, view.end.y - insets.bottom - size.y))
		pivot_offset = size * 0.5

	func slide(t: float) -> void:
		place()
		if not PlatformSettings.reduce_motion:
			position.x += (1.0 - t) * 12.0
		modulate.a = t

	func fold(t: float) -> void:
		scale.y = 1.0 if PlatformSettings.reduce_motion else t
		modulate.a = t


func present_unlock(definition: Dictionary) -> void:
	if definition.is_empty():
		return
	var payload: Dictionary = definition.get("platform_payload", {})
	if not payload.is_empty():
		platform_unlock_requested.emit(payload)
	_toast_queue.append(definition)
	if not _toast_showing:
		_show_next_toast()


func _show_next_toast() -> void:
	while not _toast_queue.is_empty() and not AchievementCatalog.is_available(_toast_queue.front().id):
		_toast_queue.pop_front()
	if _toast_queue.is_empty():
		_toast_showing = false
		return
	_toast_showing = true
	var definition: Dictionary = _toast_queue.pop_front()
	var root: Window = get_tree().root
	if root == null:
		_toast_showing = false
		return
	if _toast_layer == null or not is_instance_valid(_toast_layer):
		_toast_layer = CanvasLayer.new()
		_toast_layer.layer = 120
		_toast_layer.name = "AchievementToastLayer"
		root.add_child(_toast_layer)

	var label := UnlockBadge.new()
	label.text = "Unlocked: %s" % definition.title
	label.accessibility_name = "Achievement unlocked: %s" % definition.title
	_toast_layer.add_child(label)
	FeedbackManager.play_unit_complete()

	var tween: Tween = create_tween()
	label.modulate.a = 0.0
	tween.tween_method(label.slide, 0.0, 1.0, 0.15).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_interval(2.8)
	tween.tween_method(label.fold, 1.0, 0.0, 0.14)
	tween.tween_callback(func() -> void:
		label.queue_free()
		_show_next_toast()
	)
