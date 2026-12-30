extends GutTest

var _effects: Dictionary
var _saved_effects: Dictionary
var presenter: UnlockPresenter


func before_each() -> void:
	_saved_effects = PlatformSettings._reduce_motion_saved_effects.duplicate()
	_effects = {
		"screen_shake_enabled": PlatformSettings.screen_shake_enabled,
		"shockwave_enabled": PlatformSettings.shockwave_enabled,
		"particle_effects_enabled": PlatformSettings.particle_effects_enabled,
		"touch_ripples_enabled": PlatformSettings.touch_ripples_enabled,
	}
	presenter = UnlockPresenter.new()
	add_child_autofree(presenter)


func after_each() -> void:
	for key in _effects:
		PlatformSettings.set(key, _effects[key])
	PlatformSettings._reduce_motion_saved_effects = _saved_effects
	PlatformSettings.settings_changed.emit()


func _award(id := "first_game") -> Dictionary:
	var definition: Dictionary = AchievementCatalog.DEFINITIONS[id].duplicate(true)
	definition.id = id
	return definition


func test_medal_can_draw_the_last_subpixel_sparkles_before_they_disappear() -> void:
	PlatformSettings.particle_effects_enabled = true
	presenter.present_unlock(_award())
	var toast := presenter._active_toast
	var medal := toast._medal
	medal._reveal_tween.pause()
	# These late reveal frames used to fail triangulation at the outermost points.
	for progress in [0.998932, 0.998924]:
		medal._reveal = progress
		await wait_process_frames(2)
		assert_true(medal.is_visible_in_tree())
	assert_same(presenter._active_toast, toast)


func test_toast_has_readable_copy_and_dismiss_button_without_stealing_focus() -> void:
	var button := Button.new()
	add_child_autofree(button)
	button.grab_focus()
	presenter.present_unlock(_award())
	await wait_process_frames(3)
	var toast := presenter._active_toast
	assert_not_null(toast)
	assert_same(get_viewport().gui_get_focus_owner(), button)
	assert_eq(toast.find_child("AchievementTitle", true, false).text, "Getting Started")
	var close := toast.find_child("DismissButton", true, false) as Button
	assert_eq(close.accessibility_name, "Dismiss achievement notification")
	assert_gte(close.size.x, 44.0)
	assert_gte(close.size.y, 44.0)
	close.pressed.emit()
	await wait_process_frames(2)
	assert_null(presenter._active_toast)
	assert_false(presenter._toast_showing)
	assert_same(get_viewport().gui_get_focus_owner(), button)


func test_toast_dismiss_button_receives_pointer_input_without_blocking_outside_ui() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var button := Button.new()
	button.position = Vector2(30, 350)
	button.size = Vector2(100, 48)
	viewport.add_child(button)
	presenter._toast_layer = CanvasLayer.new()
	viewport.add_child(presenter._toast_layer)
	presenter.present_unlock(_award())
	var toast := presenter._active_toast
	await wait_process_frames(4)
	watch_signals(button)
	watch_signals(toast)
	var point := button.get_global_rect().get_center()
	viewport.push_input(GutInputFactory.mouse_motion(point), true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(point), true)
	viewport.push_input(GutInputFactory.mouse_left_button_up(point), true)
	assert_signal_emitted(button, "pressed", "UI outside the notification stays interactive")
	var close := toast.find_child("DismissButton", true, false) as Button
	point = close.get_global_rect().get_center()
	viewport.push_input(GutInputFactory.mouse_motion(point), true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(point), true)
	assert_false(toast.visible, "The X dismisses on press, not release")
	viewport.push_input(GutInputFactory.mouse_left_button_up(point), true)
	assert_signal_emit_count(toast, "dismissed", 1)


func _window_pointer(point: Vector2, touch: bool, pressed: bool) -> void:
	# Viewport.push_input skips the window's routing to exclusive dialogs.
	var pixel := get_tree().root.get_final_transform() * point
	if touch:
		var finger := InputEventScreenTouch.new()
		finger.position = pixel
		finger.pressed = pressed
		Input.parse_input_event(finger)
	else:
		Input.parse_input_event(GutInputFactory.new_mouse_button_event(pixel, pixel, pressed, MOUSE_BUTTON_LEFT))
	Input.flush_buffered_events()


func test_close_works_while_the_win_dialog_owns_input(touch = use_parameters([false, true])) -> void:
	PlatformSettings.reduce_motion = true
	var awards: Array[Dictionary] = []
	presenter.present_unlock(_award("sudoku_no_errors"), func(award: Dictionary) -> void: awards.append(award))
	presenter.present_unlock(_award("sudoku_10_wins"))
	var first := presenter._active_toast
	var dialog := GameDialog.new()
	dialog.setup(self, "sudoku", "Puzzle solved!", "Play Again")
	dialog.set_result("Sudoku solved")
	dialog.add_rewards(false, awards)
	dialog.present()
	await wait_process_frames(4)
	assert_same(get_tree().root.get_last_exclusive_window(), dialog)
	watch_signals(first)
	var point := first._close.get_global_rect().get_center()
	_window_pointer(point, touch, true)
	assert_false(first.visible, "The win dialog must not block the visible X")
	assert_signal_emit_count(first, "dismissed", 1)
	_window_pointer(point, touch, false)
	await wait_process_frames(2)
	assert_true(dialog.visible)
	assert_true(dialog.find_children("*", "Label", true, false).any(
			func(label: Label) -> bool: return label.text == AchievementCatalog.DEFINITIONS.sudoku_no_errors.title))
	assert_eq(presenter._active_toast._definition.id, "sudoku_10_wins")
	dialog.position = Vector2i(dialog.position.x, 0)
	point = presenter._active_toast.get_global_rect().get_center()
	_window_pointer(point, touch, true)
	_window_pointer(point, touch, false)
	assert_not_null(presenter._active_toast, "Tapping a dialog over the toast belongs to the dialog")
	dialog.hide()
	dialog.queue_free()


func test_tapping_notification_body_dismisses_one_queued_unlock_at_a_time() -> void:
	presenter.present_unlock(_award())
	presenter.present_unlock(_award("sudoku_10_wins"))
	var first := presenter._active_toast
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	first._gui_input(touch)
	assert_null(presenter._active_toast)
	assert_false(first.visible, "Dismissed notifications stop covering the game immediately")
	await wait_process_frames(2)
	assert_not_null(presenter._active_toast)
	assert_eq(presenter._active_toast._definition.id, "sudoku_10_wins")
	presenter._active_toast.find_child("DismissButton", true, false).pressed.emit()
	await wait_process_frames(2)
	assert_false(presenter._toast_showing)


func test_notification_is_bounded_by_safe_area_and_wraps_long_titles() -> void:
	var definition := _award()
	definition.title = "An exceptionally long achievement title that needs multiple lines on a phone"
	presenter.present_unlock(definition)
	await wait_process_frames(4)
	var toast := presenter._active_toast
	var insets := SafeAreaManager.get_insets()
	var bounds := get_tree().root.get_visible_rect()
	assert_gte(toast.position.x, float(insets.left))
	assert_lte(toast.get_rect().end.x, bounds.end.x - insets.right)
	assert_gte(toast.position.y, float(insets.top))
	var title := toast.find_child("AchievementTitle", true, false) as Label
	assert_gt(title.get_line_count(), 1)
	assert_true(toast.get_global_rect().encloses(title.get_global_rect()))
	assert_lte(toast.get_rect().end.y, bounds.end.y - insets.bottom)


func test_reduced_motion_is_static_and_still_expires_or_can_be_dismissed() -> void:
	PlatformSettings.reduce_motion = true
	presenter.present_unlock(_award())
	var toast := presenter._active_toast
	assert_eq(toast.scale, Vector2.ONE)
	assert_eq(toast.modulate.a, 1.0)
	assert_null(presenter._entrance)
	assert_null(toast._medal._reveal_tween)
	presenter._lifetime.custom_step(UnlockPresenter.DISPLAY_SECONDS - 0.1)
	assert_not_null(presenter._active_toast, "Reduced Motion must not shorten reading time")
	presenter._lifetime.custom_step(0.2)
	await wait_process_frames(2)
	assert_null(presenter._active_toast)
	assert_false(presenter._toast_showing)


func test_enabling_reduced_motion_finishes_active_animations() -> void:
	PlatformSettings.screen_shake_enabled = true
	presenter.present_unlock(_award())
	var toast := presenter._active_toast
	assert_ne(toast.scale, Vector2.ONE)
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_eq(toast.scale, Vector2.ONE)
	assert_eq(toast.modulate.a, 1.0)
	assert_false(presenter._entrance.is_running())
	assert_false(toast._medal._reveal_tween.is_running())
	assert_not_null(presenter._active_toast, "The notification remains available to read and dismiss")


func test_theme_changes_restyle_an_active_toast_without_restarting_it() -> void:
	presenter.present_unlock(_award())
	var toast := presenter._active_toast
	AppTheme.theme_changed.emit(AppTheme.is_dark)
	assert_same(presenter._active_toast, toast)
	assert_eq(toast._title.get_theme_color("font_color"), MenuStyle.ink())
	assert_eq(toast._subtitle.get_theme_color("font_color"), MenuStyle.ink().lerp(MenuStyle.muted(), 0.4))


func test_reduced_motion_during_exit_does_not_leave_a_stuck_notification() -> void:
	PlatformSettings.screen_shake_enabled = true
	presenter.present_unlock(_award())
	presenter._expire_toast()
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	await wait_process_frames(2)
	assert_null(presenter._active_toast)
	assert_false(presenter._toast_showing)
