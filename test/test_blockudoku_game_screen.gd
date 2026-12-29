extends GutTest

const Doubles := preload("res://test/test_game_screen.gd")

var viewport: SubViewport
var screen
var previous_offset: int
var previous_rotation: bool
var previous_auto_pause: bool


func before_each() -> void:
	previous_auto_pause = PlatformSettings.pause_on_app_switch
	previous_offset = GameRulesRegistry.get_rule("blockudoku", "drag_offset")
	previous_rotation = GameRulesRegistry.get_rule("blockudoku", "rotation_mode")
	viewport = SubViewport.new()
	add_child_autofree(viewport)
	screen = preload("res://scenes/blockudoku_game.tscn").instantiate()
	screen._recorder = Doubles.MockRecorder.new()
	screen._saves = Doubles.MockSaves.new()
	screen._analytics = Doubles.MockAnalytics.new()
	screen._achievements = Doubles.MockAchievements.new()
	screen._haptic = Doubles.MockHaptic.new()
	screen._sound = Doubles.MockSound.new()
	screen._stats = Doubles.MockStats.new()
	screen._stats.set_counter("blockudoku", "high_score", 20)


func after_each() -> void:
	PlatformSettings.pause_on_app_switch = previous_auto_pause
	GameRulesRegistry.set_rule("blockudoku", "drag_offset", previous_offset)
	GameRulesRegistry.set_rule("blockudoku", "rotation_mode", previous_rotation)
	AppTheme.clear_screen_shake()


func _open(size: Vector2i, offset: int, rotate: bool) -> void:
	GameRulesRegistry.set_rule("blockudoku", "drag_offset", offset)
	GameRulesRegistry.set_rule("blockudoku", "rotation_mode", rotate)
	viewport.size = size
	viewport.add_child(screen)
	screen._save_adapter = null
	var horizontal := [{"x": 0, "y": 0}, {"x": 1, "y": 0}]
	var vertical := [{"x": 0, "y": 0}, {"x": 0, "y": 1}]
	screen._setup_game({"available_blocks": [horizontal, vertical, horizontal]})
	await wait_process_frames(3)


func test_grab_interrupts_only_the_selected_piece_during_a_new_deal() -> void:
	var old_motion := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	await _open(Vector2i(390, 844), 1, false)
	for x in 9:
		screen.board.place_block([Vector2i.ZERO], x, 0)
	screen.board.check_and_clear()
	screen._deal_new_blocks()
	var third: Control = screen.block_tray.get_child(2)
	var dealing: BoardMotion = screen._deals[2]
	assert_true(screen.board.is_clear_animating)
	assert_lt(dealing.progress(), 1.0)
	viewport.push_input(GutInputFactory.mouse_left_button_down(third.get_global_rect().get_center()), true)
	assert_true(screen._dragging)
	assert_false(screen.board.is_clear_animating)
	assert_eq(screen._drag_shape, screen.logic.available_blocks[2])
	assert_eq(dealing.progress(), 1.0)
	assert_lt(screen._deals[0].progress(), 1.0)
	screen._finish_interaction()
	screen._on_pause()
	assert_eq(screen._deals[0].progress(), 1.0)
	PlatformSettings.reduce_motion = old_motion


func test_portrait_drop_keeps_other_slots_in_place_through_undo_and_redo() -> void:
	await _open(Vector2i(390, 844), 1, false)
	var tray: HBoxContainer = screen.block_tray
	var board: BlockudokuBoard = screen.board
	var from: Vector2 = tray.get_child(0).get_global_rect().get_center()
	var last: Rect2 = tray.get_child(2).get_global_rect()
	assert_true(viewport.get_visible_rect().encloses(tray.get_global_rect()))
	assert_gt(from.y, board.get_global_rect().end.y)
	var target := board.global_position + board.get_cell_center(2, 4)
	viewport.push_input(GutInputFactory.mouse_left_button_down(from), true)
	var move := GutInputFactory.mouse_motion(target)
	move.button_mask = MOUSE_BUTTON_MASK_LEFT
	viewport.push_input(move, true)
	assert_eq(board.preview_cells, [Vector2i(2, 3), Vector2i(3, 3)])
	viewport.push_input(GutInputFactory.mouse_left_button_up(target), true)
	await wait_process_frames(2)
	assert_eq(board.get_filled_count(), 2)
	assert_eq(screen._sound.calls.count("play_cue:stone"), 1)
	assert_eq(screen.logic.score, 2)
	assert_eq(tray.get_child(2).get_global_rect(), last)
	screen.undo_button.pressed.emit()
	assert_eq(board.get_filled_count(), 0)
	screen.redo_button.pressed.emit()
	assert_eq(board.get_filled_count(), 2)
	assert_eq(tray.get_child(0).mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_false(screen._sound.calls.has("play_cue:shatter"))


func _touch(pos: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = pos
	event.pressed = pressed
	viewport.push_input(event, true)


func test_app_interruption_cancels_drag_without_dropping_or_allowing_undo() -> void:
	PlatformSettings.pause_on_app_switch = true
	await _open(Vector2i(390, 844), 1, false)
	screen.set_process(false)
	var board: BlockudokuBoard = screen.board
	var target := board.global_position + board.get_cell_center(2, 4)
	_touch(screen.block_tray.get_child(0).get_global_rect().get_center(), true)
	_touch(target, false)
	assert_eq(board.get_filled_count(), 2)
	screen._process(8.0)
	_touch(screen.block_tray.get_child(1).get_global_rect().get_center(), true)
	var drag := InputEventScreenDrag.new()
	drag.position = board.global_position + board.get_cell_center(5, 4)
	viewport.push_input(drag, true)
	assert_true(board.preview_valid)
	screen.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	screen.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	screen.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	screen._process(40.0)
	assert_eq(screen.elapsed_time, 8.0)
	assert_eq(screen._saves.load_game("blockudoku").elapsed_time, 8.0)
	assert_false(board.visible)
	assert_false(screen.block_tray.visible)
	assert_true(screen.undo_button.disabled)
	assert_true(board.preview_cells.is_empty())
	assert_false(DragEffect._suppressed)
	var resume := screen.get_node("%PauseButton") as Button
	assert_true(resume.is_visible_in_tree())
	assert_eq(resume.text, "Resume")
	await wait_process_frames(2)
	assert_true(viewport.get_visible_rect().encloses(resume.get_global_rect()))
	var button_center := resume.get_global_rect().get_center()
	viewport.push_input(GutInputFactory.mouse_left_button_down(button_center), true)
	viewport.push_input(GutInputFactory.mouse_left_button_up(button_center), true)
	_touch(drag.position, false)
	assert_eq(board.get_filled_count(), 2)
	assert_true(board.visible)
	assert_true(screen.block_tray.visible)
	assert_false(screen.undo_button.disabled)
	screen._process(1.0)
	assert_eq(screen.elapsed_time, 9.0)


func test_app_interruption_before_first_drop_cancels_a_pending_rotation() -> void:
	PlatformSettings.pause_on_app_switch = false
	await _open(Vector2i(390, 844), 1, true)
	var from: Vector2 = screen.block_tray.get_child(0).get_global_rect().get_center()
	_touch(from, true)
	screen.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_touch(from, false)
	assert_false(DragEffect._suppressed)
	assert_eq(BlockudokuShapes.get_bounds(screen.logic.available_blocks[0]), Vector2i(2, 1))
	assert_false(screen.is_timer_started())
	assert_true(screen.board.visible)
	assert_true(screen._saves.data.is_empty())


func test_compact_tray_can_drag_from_near_divider_to_last_row() -> void:
	await _open(Vector2i(390, 844), 3, false)
	var tray: Rect2 = screen.block_tray.get_global_rect()
	var board: BlockudokuBoard = screen.board
	assert_gte(board.size.x, 358.0)
	assert_lt(tray.position.y - board.get_global_rect().end.y, 48.0)
	var from := Vector2(tray.position.x + tray.size.x / 3.0 - 2.0, tray.get_center().y)
	_touch(from, true)
	var drag := InputEventScreenDrag.new()
	drag.position = Vector2(board.global_position.x + board.get_cell_center(7, 8).x, tray.position.y - 5)
	viewport.push_input(drag, true)
	assert_eq(board.preview_cells, [Vector2i(7, 8), Vector2i(8, 8)])
	assert_true(board.preview_valid)
	_touch(drag.position, false)
	assert_eq(board.get_filled_count(), 2)
	assert_true(screen.logic.available_blocks[0].is_empty())


func test_scaled_side_tray_rotates_and_drops_at_bottom_edge_with_large_offset() -> void:
	await _open(Vector2i(1500, 844), 3, true)
	var board: BlockudokuBoard = screen.board
	var from: Vector2 = screen.block_tray.get_child(1).get_global_rect().get_center()
	assert_gt(from.x, board.get_global_rect().end.x)
	_touch(from, true)
	_touch(from, false)
	assert_eq(BlockudokuShapes.get_bounds(screen.logic.available_blocks[1]), Vector2i(2, 1))
	_touch(from, true)
	await wait_process_frames(2)
	var drag := InputEventScreenDrag.new()
	drag.position = Vector2(board.global_position.x + board.get_cell_center(7, 8).x, viewport.size.y - 12)
	viewport.push_input(drag, true)
	assert_true(board.preview_valid)
	_touch(drag.position, false)
	assert_true(board.preview_cells.is_empty())
	assert_eq(board.grid[79], 1)
	assert_eq(board.grid[80], 1)


func test_large_drag_offset_does_not_turn_a_tray_tap_into_a_drop() -> void:
	await _open(Vector2i(390, 844), 3, false)
	var pos: Vector2 = screen.block_tray.get_child(0).global_position + Vector2(50, 22)
	_touch(pos, true)
	_touch(pos, false)
	assert_eq(screen.board.get_filled_count(), 0)


func test_cross_clear_plays_one_shatter_after_the_flash() -> void:
	await _open(Vector2i(390, 844), 1, false)
	var board: BlockudokuBoard = screen.board
	for i in board.GRID_SIZE:
		if i != 4 and i != 5:
			board.place_block([Vector2i.ZERO], i, 4)
		if i != 4:
			board.place_block([Vector2i.ZERO], 4, i)
	screen.logic.board_grid.assign(board.grid)
	screen._start_drag(0, screen.block_tray.get_child(0).get_global_rect().get_center())
	screen._sound.calls.clear()
	screen._end_drag(board.global_position + board.get_cell_center(4, 5))
	assert_true(screen._sound.calls.is_empty(), "A clearing drop stays silent until the first tile breaks")
	board._clear_anim_tween.custom_step(board.CLEAR_FLASH_DURATION + 0.01)
	assert_eq(screen._sound.calls, ["play_cue:shatter"])
	board._clear_anim_tween.custom_step(board.CLEAR_SWEEP_DURATION)
	assert_eq(screen._sound.calls, ["play_cue:shatter"])


func test_box_shatter_waits_for_the_first_tile_and_skips_suppressed_clears() -> void:
	await _open(Vector2i(390, 844), 1, false)
	var board: BlockudokuBoard = screen.board
	for row in range(6, 9):
		for col in range(6, 9):
			board.place_block([Vector2i.ZERO], col, row)
	var saved := board.get_state()
	board.check_and_clear(true)
	assert_false(screen._sound.calls.has("play_cue:shatter"))
	board.set_state(saved)
	board.check_and_clear()
	board._clear_anim_tween.custom_step(board.CLEAR_FLASH_DURATION + 0.01)
	assert_false(screen._sound.calls.has("play_cue:shatter"))
	board._clear_anim_tween.custom_step(board.CLEAR_CELL_DELAY_MAX)
	assert_eq(screen._sound.calls.count("play_cue:shatter"), 1)


func test_game_over_shatters_bottom_row_first_and_stops_on_restart() -> void:
	await _open(Vector2i(390, 844), 1, false)
	var particles := PlatformSettings.particle_effects_enabled
	PlatformSettings.particle_effects_enabled = true
	var board: BlockudokuBoard = screen.board
	board.place_block([Vector2i.ZERO, Vector2i.RIGHT], 0, 8)
	board.place_block([Vector2i.ZERO], 4, 0)
	screen._play_board_shatter()
	screen._shatter_tween.pause()
	assert_false(screen._sound.calls.has("play_cue:shatter"))
	screen._shatter_tween.custom_step(0.31)
	assert_eq(screen._sound.calls.count("play_cue:shatter"), 1)
	assert_eq(board.get_filled_count(), 1)
	assert_eq(board.grid[4], 1)
	assert_eq(board.find_children("*", "TileShatter", false, false).size(), 1)
	screen._shatter_tween.custom_step(0.07)
	assert_eq(screen._sound.calls.count("play_cue:shatter"), 1)
	screen._stop_shatter()
	await wait_process_frames(2)
	assert_eq(board.get_filled_count(), 0)
	assert_eq(board.find_children("*", "TileShatter", false, false).size(), 0)
	PlatformSettings.particle_effects_enabled = particles
