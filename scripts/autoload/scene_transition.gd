extends CanvasLayer

## Fade-to-black scene transition overlay.
## Usage:
##   SceneTransition.navigate("res://scenes/sudoku_menu.tscn")
##   SceneTransition.navigate("res://scenes/sudoku_game.tscn", func(s): s.start_new_game())
##   SceneTransition.push("res://scenes/settings.tscn")  # caller stays on stack
##   SceneTransition.pop()                               # restores previous scene

## Emitted when the active fade-in completes and the overlay becomes idle.
## Connect once (CONNECT_ONE_SHOT) to queue work that must wait for the
## current transition — e.g. a deferred navigate() from a setup callback.
signal transition_completed

var _overlay: ColorRect
var _tween: Tween
var _preview: Control
var _return_preview: Callable
const FADE_DURATION := 0.15
const REDUCED_MOTION_FADE_DURATION := 0.0
var _transitioning := false
var _initial_fade_pending := true

## Monotonically-increasing counter incremented by cancel_transition().
## Each pop()/navigate() captures the value at call time as expected_gen;
## the deferred _fade_in() callback is skipped when _transition_gen no
## longer matches, preventing a cancelled transition's pending callback
## from interfering with a subsequent transition.
var _transition_gen := 0

## True while a fade is running (fade-out → scene swap → fade-in).
## Use this together with transition_completed to avoid calling navigate()
## while a transition is already in progress.
var is_transitioning: bool:
	get: return _transitioning

## Navigation stack — Node instances held alive off the scene tree.
var _nav_stack: Array[Node] = []


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		# Scene roots behind Settings are alive but outside the notification tree.
		for scene in _nav_stack:
			scene.notification(what)


func _ready() -> void:
	layer = 100
	_overlay = ColorRect.new()
	# Start fully opaque so the first scene fades in cleanly
	_overlay.color = _get_fade_color(1.0)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_overlay)
	AppTheme.theme_changed.connect(func(_d: bool) -> void: _update_overlay_color())
	# Fade in after the first scene has had time to render
	get_tree().process_frame.connect(func() -> void:
		get_tree().process_frame.connect(_initial_fade_in, CONNECT_ONE_SHOT)
	, CONNECT_ONE_SHOT)


func _exit_tree() -> void:
	PuzzlePrefetchCache.clear()


## Navigate to target_path, fully replacing the current scene.
## SceneTransition always owns instantiation and scene lifecycle.
## The optional setup Callable receives the new scene after its _ready() runs.
## Clears the navigation stack, freeing any stacked scenes.
func navigate(target_path: String, setup: Callable = Callable(), preview: Control = null) -> void:
	_do_navigate(func() -> Node: return load(target_path).instantiate(), setup, true, preview)


## Push the current scene onto the navigation stack and navigate to target_path.
## The displaced scene is kept alive off the scene tree and restored by pop().
func push(target_path: String, setup: Callable = Callable()) -> void:
	_do_navigate(func() -> Node: return load(target_path).instantiate(), setup, false)


## Active fade duration in seconds; 0.0 when Reduce Motion is enabled.
func get_fade_duration() -> float:
	if is_instance_valid(PlatformSettings) and PlatformSettings.reduce_motion:
		return REDUCED_MOTION_FADE_DURATION
	return FADE_DURATION


## Return to the previous scene on the navigation stack.
## Frees the current scene and re-attaches the scene at the top of the stack.
func pop() -> void:
	if _nav_stack.is_empty():
		push_warning("SceneTransition.pop() called with an empty navigation stack")
		return
	if _transitioning:
		return
	AppTheme.clear_screen_shake()
	_transitioning = true
	var expected_gen: int = _transition_gen
	FeedbackManager.stop()
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.color = _get_fade_color(0.0)
	if _tween and _tween.is_valid():
		_tween.kill()
	var duration := get_fade_duration()
	if duration <= 0.0:
		get_tree().process_frame.connect(func() -> void:
			if _transition_gen != expected_gen:
				return
			_swap_to_previous_scene()
			_queue_fade_in(expected_gen)
		, CONNECT_ONE_SHOT)
		return
	_tween = create_tween()
	_tween.tween_property(_overlay, "color:a", 1.0, duration)
	_tween.tween_callback(func() -> void:
		_swap_to_previous_scene()
		_queue_fade_in(expected_gen)
	)


func _swap_to_previous_scene() -> void:
	var current := get_tree().current_scene
	var previous: Node = _nav_stack.pop_back()
	get_tree().root.add_child(previous)
	get_tree().current_scene = previous
	if current:
		current.queue_free()


func _queue_fade_in(expected_gen: int) -> void:
	if _preview:
		# Give the incoming containers both layout frames with their final insets.
		SafeAreaManager.apply_to_scene_root(get_tree().current_scene)
	# Wait two frames so the incoming/restored scene fully renders behind the overlay.
	# The generation check ensures a cancel_transition() between here and the
	# callback does not start a stale fade-in over a newer transition.
	get_tree().process_frame.connect(func() -> void:
		get_tree().process_frame.connect(func() -> void:
			if _transition_gen == expected_gen:
				_fade_in()
		, CONNECT_ONE_SHOT)
	, CONNECT_ONE_SHOT)


## Initial fade-in from _ready — skipped if a transition already started (e.g., first-boot redirect).
func _initial_fade_in() -> void:
	_initial_fade_pending = false
	if _transitioning:
		return
	_fade_in()


func _fade_in() -> void:
	_auto_apply_safe_area()
	if _tween and _tween.is_valid():
		_tween.kill()
	var duration := get_fade_duration()
	if duration <= 0.0:
		_finish_preview()
		_overlay.color = _get_fade_color(0.0)
		_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_transitioning = false
		transition_completed.emit()
		return
	_tween = create_tween()
	if _preview:
		# Reveal the destination only as the two boards line up.
		_tween.tween_property(_overlay, "color:a", 0.0, duration * 0.45).set_delay(duration * 0.55)
		var board := get_tree().current_scene.get("board") as Control
		if board and board.is_visible_in_tree() and _preview.get_child_count():
			_land_preview(board, duration * 0.75)
		_tween.parallel().tween_property(_preview, "modulate:a", 0.0, duration * 0.25).set_delay(duration * 0.75)
	else:
		_tween.tween_property(_overlay, "color:a", 0.0, duration)
	_tween.tween_callback(func() -> void:
		_finish_preview()
		_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_transitioning = false
		transition_completed.emit()
	)


## Cancel any in-progress transition tween and mark the overlay idle.
## Restores the overlay to non-blocking input, resets alpha to fully
## transparent (so a mid-fade cancel never leaves the scene dimmed), and
## increments _transition_gen so any already-queued two-frame _fade_in()
## callback (scheduled inside a _do_navigate or pop tween) is silently
## skipped — preventing it from overriding a subsequent transition.
func cancel_transition() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_finish_preview(true)
	_transitioning = false
	_transition_gen += 1
	if _overlay:
		_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay.color = _get_fade_color(0.0)


# Carry the disabled miniature above the fade instead of loading the save twice
# or reading a screenshot back from the GPU. Both legs share the fade clock.
func _lift_preview(preview: Control, duration: float) -> void:
	var parent := preview.get_parent()
	var pos := preview.position
	var pivot := preview.pivot_offset
	var angle := preview.rotation
	var scale := preview.scale
	var transform := preview.get_global_transform_with_canvas()
	_return_preview = func() -> void:
		if is_instance_valid(parent) and parent.is_inside_tree():
			preview.reparent(parent, false)
			preview.pivot_offset = pivot
			preview.position = pos
			preview.rotation = angle
			preview.scale = scale
			preview.modulate.a = 1.0
		else:
			preview.queue_free()
	_preview = preview
	preview.reparent(_overlay, false)
	preview.pivot_offset = preview.size * 0.5
	var center := transform * preview.pivot_offset
	preview.position = center - preview.pivot_offset
	preview.rotation = transform.get_rotation()
	preview.scale = transform.get_scale()
	var view := _overlay.size
	_fly_to(center.lerp(view * 0.5, 0.54), minf(view.x, view.y) * 0.52, duration)
	_tween.parallel().tween_property(preview, "rotation", 0.0, duration)


func _land_preview(board: Control, duration: float) -> void:
	var miniature := _preview.get_child(0) as Control
	if not miniature or not miniature.has_method("grid_rect") or not board.has_method("grid_rect"):
		return
	var start_size := miniature.size
	var start: Rect2 = miniature.get_global_transform_with_canvas() * miniature.grid_rect()
	if not start.has_area():
		return
	# A tray may reflow as the miniature grows. A keypad may only exist in play.
	# Match the grid itself, not the frame or the surrounding controls.
	_tween.parallel().tween_method(func(t: float) -> void:
		var target: Rect2 = board.get_global_transform_with_canvas() * board.grid_rect()
		if not target.has_area():
			return
		miniature.size = start_size.lerp(board.size, t)
		var grid: Rect2 = miniature.grid_rect()
		var center := start.get_center().lerp(target.get_center(), t)
		_preview.size = miniature.size + miniature.position * 2.0
		_preview.pivot_offset = _preview.size * 0.5
		_preview.scale = start.size.lerp(target.size, t) / grid.size
		_preview.position = center - _preview.pivot_offset \
				- (grid.get_center() - miniature.size * 0.5) * _preview.scale
		_preview.self_modulate.a = 1.0 - t
	, 0.0, 1.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _fly_to(center: Vector2, side: float, duration: float) -> void:
	_tween.parallel().tween_property(_preview, "position", center - _preview.pivot_offset, duration) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.parallel().tween_property(_preview, "scale", Vector2.ONE * side / _preview.size.x, duration) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _finish_preview(cancelled := false) -> void:
	if not _preview:
		return
	if cancelled:
		_return_preview.call()
	else:
		_preview.queue_free()
	_preview = null
	_return_preview = Callable()


## Auto-apply safe area to every scene root under the tree root.
## Skips nodes that set the "skip_safe_area" metadata flag to true.
## Safe to call on autoloads — they simply won't have a MarginContainer child.
func _auto_apply_safe_area() -> void:
	for child in get_tree().root.get_children():
		SafeAreaManager.apply_to_scene_root(child)


func _get_fade_color(alpha: float) -> Color:
	var bg := AppTheme.get_color("background")
	bg.a = alpha
	return bg


func _update_overlay_color() -> void:
	var a := _overlay.color.a
	_overlay.color = _get_fade_color(a)


## Internal: fade out, swap scenes, fade in.
## factory creates the new scene Node; setup (optional) runs after _ready(); free_old
## controls whether the old scene is freed (navigate) or pushed onto the
## navigation stack (push).
func _do_navigate(factory: Callable, setup: Callable, free_old: bool, preview: Control = null) -> void:
	if _transitioning:
		return
	AppTheme.clear_screen_shake()
	_transitioning = true
	var expected_gen: int = _transition_gen
	FeedbackManager.stop()
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.color = _get_fade_color(0.0)
	if _tween and _tween.is_valid():
		_tween.kill()
	var duration := get_fade_duration()
	if duration <= 0.0:
		get_tree().process_frame.connect(func() -> void:
			if _transition_gen != expected_gen:
				return
			_swap_to_new_scene(factory, setup, free_old)
			_queue_fade_in(expected_gen)
		, CONNECT_ONE_SHOT)
		return
	_tween = create_tween()
	_tween.tween_property(_overlay, "color:a", 1.0, duration)
	if preview and preview.is_visible_in_tree() and preview.size.x > 0:
		_lift_preview(preview, duration)
	_tween.tween_callback(func() -> void:
		_swap_to_new_scene(factory, setup, free_old)
		_queue_fade_in(expected_gen)
	)


func _swap_to_new_scene(factory: Callable, setup: Callable, free_old: bool) -> void:
	var old_scene := get_tree().current_scene
	var new_scene: Node = factory.call()
	_attach_scene(new_scene, setup)
	if free_old:
		for stacked in _nav_stack:
			stacked.queue_free()
		_nav_stack.clear()
		if old_scene:
			old_scene.queue_free()
	else:
		if old_scene:
			get_tree().root.remove_child(old_scene)
			_nav_stack.push_back(old_scene)


func _attach_scene(new_scene: Node, setup: Callable) -> void:
	var setup_on_ready := setup.is_valid() and not new_scene.is_node_ready()
	if setup_on_ready:
		new_scene.ready.connect(setup.bind(new_scene), CONNECT_ONE_SHOT)
	get_tree().root.add_child(new_scene)
	get_tree().current_scene = new_scene
	if setup.is_valid() and not setup_on_ready:
		setup.call(new_scene)
