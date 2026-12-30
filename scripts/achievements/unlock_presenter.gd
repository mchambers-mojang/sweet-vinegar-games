class_name UnlockPresenter
extends Node

signal platform_unlock_requested(payload: Dictionary)

const Toast := preload("res://scripts/achievements/achievement_toast.gd")
const DISPLAY_SECONDS := 5.5

var _toast_layer: CanvasLayer
var _toast_queue: Array[Dictionary] = []
var _toast_showing := false
var _active_toast: Toast
var _lifetime: Tween
var _entrance: Tween
var _expiring := false


func _ready() -> void:
	get_tree().root.size_changed.connect(_layout_toast)
	PlatformSettings.settings_changed.connect(_sync_motion)


func _exit_tree() -> void:
	if _lifetime:
		_lifetime.kill()
	if _entrance:
		_entrance.kill()
	if is_instance_valid(_toast_layer):
		_toast_layer.queue_free()
	_toast_layer = null
	_active_toast = null
	_toast_queue.clear()
	_toast_showing = false
	_expiring = false


func present_unlock(definition: Dictionary, on_result := Callable()) -> void:
	if definition.is_empty():
		return
	var payload: Dictionary = definition.get("platform_payload", {})
	if not payload.is_empty():
		platform_unlock_requested.emit(payload)
	if not AchievementCatalog.is_available(definition.id):
		return
	var is_result := on_result.is_valid()
	if is_result:
		on_result.call(definition)
	# Completion already has its own sound. Keep the toast without stacking chimes.
	_toast_queue.append({"definition": definition, "play_chime": not is_result})
	if not _toast_showing:
		_show_next_toast()


func _show_next_toast() -> void:
	while not _toast_queue.is_empty() and not AchievementCatalog.is_available(_toast_queue.front().definition.id):
		_toast_queue.pop_front()
	if _toast_queue.is_empty():
		_toast_showing = false
		return
	_toast_showing = true
	var notification: Dictionary = _toast_queue.pop_front()
	var root: Window = get_tree().root
	if root == null:
		_toast_showing = false
		return
	if _toast_layer == null or not is_instance_valid(_toast_layer):
		_toast_layer = CanvasLayer.new()
		_toast_layer.layer = 120
		_toast_layer.name = "AchievementToastLayer"
		root.add_child(_toast_layer)

	_active_toast = Toast.new(notification.definition)
	_toast_layer.add_child(_active_toast)
	_active_toast.dismissed.connect(_dismiss_toast)
	_layout_toast()
	_active_toast.minimum_size_changed.connect(_layout_toast)
	_active_toast.resized.connect(func() -> void:
		if is_instance_valid(_active_toast):
			_active_toast.pivot_offset = _active_toast.size * 0.5
	)
	if notification.play_chime:
		FeedbackManager.play_unit_complete()

	if not PlatformSettings.reduce_motion:
		_active_toast.scale = Vector2.ONE * 0.94
		_active_toast.modulate.a = 0.0
		_entrance = create_tween().set_parallel(true)
		_entrance.tween_property(_active_toast, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_entrance.tween_property(_active_toast, "modulate:a", 1.0, 0.2)
	_lifetime = create_tween()
	_lifetime.tween_interval(DISPLAY_SECONDS)
	_lifetime.tween_callback(_expire_toast)


func _layout_toast() -> void:
	if not is_instance_valid(_active_toast):
		return
	var available := get_tree().root.get_visible_rect().size
	var insets := SafeAreaManager.get_insets()
	var width := minf(460.0, available.x - insets.left - insets.right)
	_active_toast.size = Vector2(width, 0)
	_active_toast.position = Vector2(insets.left + (available.x - insets.left - insets.right - width) * 0.5, insets.top + 8)
	_active_toast.pivot_offset = _active_toast.size * 0.5


func _sync_motion() -> void:
	if PlatformSettings.reduce_motion and is_instance_valid(_active_toast):
		if _expiring:
			_dismiss_toast()
			return
		if _entrance:
			_entrance.kill()
		_active_toast.scale = Vector2.ONE
		_active_toast.modulate.a = 1.0


func _expire_toast() -> void:
	if not is_instance_valid(_active_toast):
		return
	if PlatformSettings.reduce_motion:
		_dismiss_toast()
		return
	_expiring = true
	_entrance = create_tween()
	_entrance.tween_property(_active_toast, "modulate:a", 0.0, 0.25)
	_entrance.tween_callback(_dismiss_toast)


func _dismiss_toast() -> void:
	if not is_instance_valid(_active_toast):
		return
	if _lifetime:
		_lifetime.kill()
	if _entrance:
		_entrance.kill()
	_active_toast.hide()
	_active_toast.queue_free()
	_active_toast = null
	_expiring = false
	# Don't let the pointer event that closed one notification dismiss the next.
	_show_next_toast.call_deferred()
