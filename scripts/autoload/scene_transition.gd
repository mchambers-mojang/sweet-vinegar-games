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
var _outgoing_menu: Control
var _opening: Label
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
	if _transitioning:
		return
	if preview and preview.is_visible_in_tree() and preview.size.x > 0 and get_fade_duration() > 0.0:
		_begin_transition()
		_prepare_resume(target_path, setup, preview)
		return
	_do_navigate(func() -> Node: return load(target_path).instantiate(), setup, true)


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
	_begin_transition()
	var expected_gen: int = _transition_gen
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
	if not _preview:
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
		_animate_resume(duration * 2.0)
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


# Only load the chosen game after the tap. Keep the menu on screen until
# the live board has its safe-area layout, so loading never splits the zoom.
func _prepare_resume(path: String, setup: Callable, preview: Control) -> void:
	var expected_gen := _transition_gen
	_lift_preview(preview)
	var err := ResourceLoader.load_threaded_request(path, "PackedScene")
	if err != OK:
		push_error("Could not load %s: %s" % [path, error_string(err)])
		cancel_transition()
		return
	await get_tree().process_frame
	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await get_tree().process_frame
	# Collect the request even if the user cancelled during the load.
	var scene := ResourceLoader.load_threaded_get(path) as PackedScene
	if _transition_gen != expected_gen:
		return
	if scene == null:
		push_error("Could not load resume scene: " + path)
		cancel_transition()
		return
	_outgoing_menu = get_tree().current_scene as Control
	var game := scene.instantiate()
	_attach_scene(game, setup)
	SafeAreaManager.apply_to_scene_root(game)
	if _outgoing_menu:
		get_tree().root.move_child(game, _outgoing_menu.get_index())
		_outgoing_menu.process_mode = Node.PROCESS_MODE_DISABLED
	_clear_stack()
	_queue_fade_in(expected_gen)


func _lift_preview(preview: Control) -> void:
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
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_overlay, "color:a", 0.32, 0.25)
	_tween.tween_property(preview, "scale", preview.scale * 1.08, 0.25)
	_tween.tween_property(preview, "rotation", preview.rotation * 0.6, 0.25)
	_tween.chain().tween_callback(_show_opening).set_delay(0.15)


func _show_opening() -> void:
	_opening = Label.new()
	_opening.text = "Opening puzzle…"
	_opening.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill := MenuStyle.panel(MenuStyle.background(), 18, Color(MenuStyle.accent(), 0.5))
	pill.set_content_margin_all(9)
	pill.content_margin_left = 18
	pill.content_margin_right = 18
	_opening.add_theme_stylebox_override("normal", pill)
	_opening.add_theme_color_override("font_color", MenuStyle.ink())
	_overlay.add_child(_opening)
	_opening.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE)
	_opening.position.y -= SafeAreaManager.get_insets().bottom + 92
	_opening.modulate.a = 0.0
	_opening.create_tween().tween_property(_opening, "modulate:a", 1.0, 0.12)


func _animate_resume(duration: float) -> void:
	if _opening:
		_tween.tween_property(_opening, "self_modulate:a", 0.0, duration * 0.35)
		_tween.parallel()
	var board := get_tree().current_scene.get("board") as Control
	var miniature := _preview.get_child(0) as Control if _preview.get_child_count() else null
	var grid: Rect2 = miniature.grid_rect() if miniature and miniature.has_method("grid_rect") else Rect2()
	var target: Rect2 = board.grid_rect() if board and board.has_method("grid_rect") else Rect2()
	if not grid.has_area() or not target.has_area() or not board.is_visible_in_tree():
		_tween.tween_property(_overlay, "color:a", 1.0, duration * 0.5)
		_tween.parallel().tween_property(_preview, "modulate:a", 0.0, duration * 0.5)
		_tween.tween_callback(_hide_menu)
		_tween.tween_property(_overlay, "color:a", 0.0, duration * 0.5)
		return
	# Scale about the actual grid, not the preview frame, tray or keypad.
	# Resizing the miniature every frame reflows its cells and rounds font sizes.
	var start := miniature.get_global_transform_with_canvas() * grid.get_center()
	_preview.pivot_offset = miniature.get_transform() * grid.get_center()
	_preview.position = start - _preview.pivot_offset
	var scale := _preview.scale
	var angle := _preview.rotation
	var dim := _overlay.color.a
	_tween.tween_method(func(t: float) -> void:
		var end: Rect2 = board.get_global_transform_with_canvas() * board.grid_rect()
		var travel := smoothstep(0.0, 0.87, t)
		_preview.position = start.lerp(end.get_center(), travel) - _preview.pivot_offset
		_preview.scale = scale.lerp(end.size / grid.size, travel)
		_preview.rotation = angle * (1.0 - smoothstep(0.0, 0.72, t))
		_preview.self_modulate.a = 1.0 - smoothstep(0.12, 0.82, t)
		_preview.modulate.a = 1.0 - smoothstep(0.85, 1.0, t)
		_overlay.color.a = lerpf(dim, 1.0, smoothstep(0.0, 0.4, t)) * (1.0 - smoothstep(0.73, 1.0, t))
		if t >= 0.45:
			_hide_menu()
	, 0.0, 1.0, duration)


func _hide_menu() -> void:
	if _outgoing_menu and _outgoing_menu.visible:
		_outgoing_menu.hide()


func _finish_preview(cancelled := false) -> void:
	if not _preview:
		return
	if _opening:
		_opening.queue_free()
		_opening = null
	if cancelled and not _outgoing_menu:
		_return_preview.call()
	else:
		_preview.queue_free()
	if _outgoing_menu:
		_outgoing_menu.queue_free()
		_outgoing_menu = null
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


func _begin_transition() -> void:
	AppTheme.clear_screen_shake()
	_transitioning = true
	FeedbackManager.stop()
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.color = _get_fade_color(0.0)
	if _tween and _tween.is_valid():
		_tween.kill()


## Internal: fade out, swap scenes, fade in.
func _do_navigate(factory: Callable, setup: Callable, free_old: bool) -> void:
	if _transitioning:
		return
	_begin_transition()
	var expected_gen := _transition_gen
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
	_tween.tween_callback(func() -> void:
		_swap_to_new_scene(factory, setup, free_old)
		_queue_fade_in(expected_gen)
	)


func _clear_stack() -> void:
	for stacked in _nav_stack:
		stacked.queue_free()
	_nav_stack.clear()


func _swap_to_new_scene(factory: Callable, setup: Callable, free_old: bool) -> void:
	var old_scene := get_tree().current_scene
	var new_scene: Node = factory.call()
	_attach_scene(new_scene, setup)
	if free_old:
		_clear_stack()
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
