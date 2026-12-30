extends GutTest

const GAME := preload("res://scenes/domino_weave_game.tscn")
const ROOT := "user://test_domino_weave/"

var _save_path: String
var _stats_path: String
var _submission_enabled: bool
var _replay: Node


func before_each() -> void:
	_save_path = GameSaveManager.save_path
	_stats_path = GameStatsManager.save_path
	_submission_enabled = PlayerIdentity.leaderboard_data_enabled
	PlayerIdentity.leaderboard_data_enabled = false
	GameSaveManager.save_path = ROOT + "saves.cfg"
	GameStatsManager.save_path = ROOT + "stats.cfg"
	GameStatsManager.clear_all()
	_replay = preload("res://scripts/autoload/replay_system.gd").new()
	_replay.active_replay_path = ROOT + "active.json"
	_replay.replays_dir = ROOT
	_replay.index_path = ROOT + "index.json"
	_replay.legacy_replays_path = ROOT + "legacy.json"
	add_child_autofree(_replay)


func after_each() -> void:
	PuzzlePrefetchCache.clear()
	PlayerIdentity.leaderboard_data_enabled = _submission_enabled
	GameStatsManager.clear_all()
	GameSaveManager.save_path = _save_path
	GameStatsManager.save_path = _stats_path
	GameStatsManager._load_all()
	var dir := DirAccess.open(ROOT)
	if dir:
		for filename in dir.get_files():
			DirAccess.remove_absolute(ROOT + filename)
		DirAccess.remove_absolute(ROOT)


func _screen():
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	viewport.notify_mouse_entered()
	var screen := GAME.instantiate()
	screen._recorder = _replay
	screen._storage = _replay
	viewport.add_child(screen)
	return screen


func _click(control: Control, pos: Vector2) -> void:
	var target := control.get_global_transform() * pos
	control.get_viewport().push_input(GutInputFactory.mouse_left_button_down(target), true)
	control.get_viewport().push_input(GutInputFactory.mouse_left_button_up(target), true)


func _drag(board: DominoWeaveBoard, start: Vector2, path: Array[Vector2]) -> void:
	var viewport := board.get_viewport()
	viewport.push_input(GutInputFactory.mouse_left_button_down(board.global_position + start), true)
	for point in path:
		var motion := GutInputFactory.mouse_motion(board.global_position + point)
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_up(board.global_position + path.back()), true)


func _open():
	var screen = _screen()
	# A saved seven-tile board keeps gesture targets independent of the generator.
	screen.resume_game({
		"size": 7, "random_seed": 42, "hints_used": 0, "undo": [], "redo": [],
		"pieces": [[0, 0], [4, 5], [3, 4], [3, 6], [1, 1], [2, 5], [5, 5]],
		"placements": [[-1, -1], [-1, -1], [-1, -1], [-1, -1], [-1, -1], [-1, -1], [-1, -1]],
		"clues": [
			{"cells": [4, 9], "kind": "free", "target": 0},
			{"cells": [10, 15], "kind": "distinct", "target": 0},
			{"cells": [13], "kind": "more", "target": 4},
			{"cells": [2, 3], "kind": "sum", "target": 4},
			{"cells": [1], "kind": "sum", "target": 4},
			{"cells": [14], "kind": "less", "target": 3},
			{"cells": [16], "kind": "less", "target": 5},
			{"cells": [11, 12], "kind": "sum", "target": 3},
			{"cells": [17, 18], "kind": "sum", "target": 5},
		],
	})
	await wait_process_frames(2)
	return screen


func test_default_launch_and_play_again_from_retired_sizes_start_at_eight() -> void:
	for count in [0, 6, 7]:
		var screen = _screen()
		screen.start_new_game(count, 42)
		await wait_until(func() -> bool: return screen._is_initialized(), 3.0)
		assert_eq(screen.logic.pieces.size(), 8)
		screen.queue_free()
		await wait_process_frames(1)


func test_larger_boards_keep_every_tile_and_square_reachable_on_a_phone() -> void:
	var screen = _screen()
	var board: DominoWeaveBoard = screen.board
	await wait_process_frames(2)
	for count in [8, 9, 10, 11, 12]:
		board.setup(DominoWeaveGenerator.new().generate(count, 42))
		var bounds := Rect2(Vector2.ZERO, board.size)
		assert_true(bounds.encloses(board.grid_rect()))
		assert_gt(board.cell_rect(0).size.x, 44.0)
		for cell in board.logic.region.size():
			if board.logic.region[cell] >= 0:
				assert_eq(board._cell_at(board.cell_rect(cell).get_center()), cell)
		for slot in count:
			var dock := board.tray_rect(slot)
			assert_true(bounds.encloses(dock))
			assert_gt(dock.position.y, board.grid_rect().end.y)
			assert_gte(dock.size.x, dock.size.y * board.TRAY_PITCH * 2)
			assert_eq(board._tile_at(dock.get_center()), slot)


func test_tray_drop_places_a_whole_tile_without_tracing_a_path() -> void:
	var screen = await _open()
	var board: DominoWeaveBoard = screen.board
	var target := board.cell_rect(1).merge(board.cell_rect(2)).get_center()
	_drag(board, board.tray_rect(2).get_center(), [target])
	assert_eq(board.logic.placements[2], Vector2i(1, 2))
	assert_eq(board.logic.history.undo_size(), 1)
	screen._on_undo()
	_drag(board, board.tray_rect(2).get_center(), [board.cell_rect(3).get_center(), target])
	assert_eq(board.logic.placements[2], Vector2i(1, 2))
	assert_true(screen.rotate_button.disabled, "Neither end has a free vertical neighbor")
	_drag(board, board.cell_rect(1).get_center(), [board.cell_rect(7).get_center()])
	assert_eq(board.logic.placements[2], Vector2i(1, 2), "Invalid drops leave the tile in place")
	assert_eq(board.logic.history.undo_size(), 1)


func test_drag_turns_into_a_vertical_gap_and_keeps_the_grabbed_face_under_the_pointer() -> void:
	var screen = await _open()
	var board: DominoWeaveBoard = screen.board
	var tray := board.tray_rect(2)
	var end := Vector2.RIGHT * tray.size.x * 0.22
	var target := board.cell_rect(9).get_center()
	_drag(board, tray.get_center() + end, [target])
	assert_eq(board.logic.placements[2], Vector2i(4, 9))
	assert_eq(board.logic.history.undo_size(), 1)
	screen._on_undo()
	assert_eq(board.logic.placements[2], DominoWeaveLogic.IN_TRAY)
	_drag(board, tray.get_center() - end, [target])
	assert_eq(board.logic.placements[2], Vector2i(9, 14))
	_drag(board, board.cell_rect(9).get_center(), [board.cell_rect(2).get_center()])
	assert_eq(board.logic.placements[2], Vector2i(2, 1))
	screen._on_undo()
	assert_eq(board.logic.placements[2], Vector2i(9, 14))


func test_tap_turns_only_when_blocked_and_never_overlaps_or_redirects_a_swipe() -> void:
	var screen = await _open()
	var board: DominoWeaveBoard = screen.board
	_click(board, board.tray_rect(1).get_center())
	_click(board, board.cell_rect(11).get_center())
	assert_eq(board.logic.placements[1], Vector2i(11, 12), "Both axes fit; keep horizontal")
	_click(board, board.tray_rect(2).get_center())
	_drag(board, board.cell_rect(10).get_center(), [board.cell_rect(11).get_center()])
	assert_eq(board.logic.placements[2], DominoWeaveLogic.IN_TRAY, "An explicit swipe fixes both ends")
	_click(board, board.cell_rect(10).get_center())
	assert_eq(board.logic.placements[2], Vector2i(10, 15), "A neighbor blocks horizontal placement")
	_drag(board, board.tray_rect(3).get_center(), [board.cell_rect(10).get_center()])
	assert_eq(board.logic.placements[3], DominoWeaveLogic.IN_TRAY)
	assert_eq(board.logic.history.undo_size(), 2)


func test_touch_drop_can_turn_counterclockwise_to_keep_the_grabbed_end_in_place() -> void:
	var screen = await _open()
	var board: DominoWeaveBoard = screen.board
	# Block the square above 9 so the grabbed right face must become the top face.
	assert_true(board.logic.apply_placement(1, Vector2i(3, 4)))
	var tray := board.tray_rect(2)
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = board.global_position + tray.get_center() + Vector2.RIGHT * tray.size.x * 0.22
	board.get_viewport().push_input(touch, true)
	var drag := InputEventScreenDrag.new()
	drag.position = board.global_position + board.cell_rect(9).get_center()
	board.get_viewport().push_input(drag, true)
	assert_eq(board.preview_pair, Vector2i(14, 9))
	assert_eq(board.logic.placements[2], DominoWeaveLogic.IN_TRAY)
	touch.position = drag.position
	touch.pressed = false
	board.get_viewport().push_input(touch, true)
	assert_eq(board.logic.placements[2], Vector2i(14, 9))
	assert_eq(board.logic.history.undo_size(), 1)


func test_tray_drag_keeps_the_grabbed_end_over_the_target_square() -> void:
	var screen = await _open()
	var board: DominoWeaveBoard = screen.board
	var tray := board.tray_rect(2)
	var end := Vector2(tray.size.x * 0.22, 0)
	var target := board.cell_rect(2).get_center()
	_drag(board, tray.get_center() + end, [target])
	assert_eq(board.logic.placements[2], Vector2i(1, 2))
	screen._on_undo()
	_drag(board, tray.get_center() - end, [target])
	assert_eq(board.logic.placements[2], Vector2i(2, 3))
	screen._on_undo()
	_click(board, tray.get_center())
	_click(board, tray.get_center())
	_drag(board, tray.get_center() + Vector2.DOWN * tray.size.y * 0.25, [board.cell_rect(9).get_center()])
	assert_eq(board.logic.placements[2], Vector2i(4, 9))


func test_tray_tile_can_turn_vertical_before_touching_the_board() -> void:
	var screen = await _open()
	var board: DominoWeaveBoard = screen.board
	var tray := board.tray_rect(2).get_center()
	_click(board, tray)
	_click(board, tray)
	_click(board, board.cell_rect(4).get_center())
	assert_eq(board.logic.placements[2], Vector2i(4, 9))
	assert_eq(board.logic.history.undo_size(), 1)
	_click(board, board.cell_rect(4).get_center())
	assert_eq(board.logic.placements[2], Vector2i(4, 3))
	screen._on_undo()
	assert_eq(board.logic.placements[2], Vector2i(4, 9))


func test_tapping_a_placed_domino_turns_around_the_touched_square() -> void:
	var screen = await _open()
	var board: DominoWeaveBoard = screen.board
	_drag(board, board.tray_rect(2).get_center(), [board.cell_rect(11).merge(board.cell_rect(12)).get_center()])
	_click(board, board.cell_rect(12).get_center())
	assert_eq(board.logic.placements[2], Vector2i(12, 17))
	screen._on_undo()
	assert_eq(board.logic.placements[2], Vector2i(11, 12))


func test_undo_mid_turn_keeps_the_domino_pose_and_hit_targets_follow_the_committed_move() -> void:
	var screen = await _open()
	var board: DominoWeaveBoard = screen.board
	var was_reduced := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	board.placement_requested.emit(2, Vector2i(11, 12))
	board._motion._tweens[2].custom_step(0.2)
	_click(board, board.cell_rect(12).get_center())
	assert_eq(board._tile_at(board.cell_rect(17).get_center()), 2)
	board._motion._tweens[2].custom_step(0.025)
	var offset := board._tile_offset(2)
	assert_between(offset.z, -PI / 2, 0.0)
	screen._on_undo()
	assert_eq(board._tile_at(board.cell_rect(17).get_center()), -1)
	assert_almost_eq(board._tile_offset(2).z, offset.z + PI / 2, 0.001)
	screen._on_redo()
	assert_almost_eq(board._tile_offset(2).z, offset.z, 0.001)
	screen._on_pause()
	assert_true(board._motion._tweens.is_empty())
	PlatformSettings.reduce_motion = was_reduced


func test_right_click_while_dragging_turns_the_held_tile_without_returning_another() -> void:
	var screen = await _open()
	var board: DominoWeaveBoard = screen.board
	var viewport := board.get_viewport()
	var target := board.cell_rect(1).merge(board.cell_rect(2)).get_center()
	_drag(board, board.tray_rect(1).get_center(), [target])
	var start := board.global_position + board.tray_rect(2).get_center()
	viewport.push_input(GutInputFactory.mouse_left_button_down(start), true)
	var motion := GutInputFactory.mouse_motion(board.global_position + target)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	viewport.push_input(motion, true)
	var turn := GutInputFactory.mouse_right_button_down(motion.position)
	turn.button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
	viewport.push_input(turn, true)
	turn.pressed = false
	turn.button_mask = MOUSE_BUTTON_MASK_LEFT
	viewport.push_input(turn, true)
	motion.position = board.global_position + board.cell_rect(4).merge(board.cell_rect(9)).get_center()
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
	assert_eq(board.logic.placements[1], Vector2i(1, 2))
	assert_eq(board.logic.placements[2], Vector2i(4, 9))


func _press_r(viewport: Viewport) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_R
	key.pressed = true
	viewport.push_input(key, true)
	key.pressed = false
	viewport.push_input(key, true)
	await wait_process_frames(1)


func test_keyboard_rotation_updates_the_drop_while_dragging() -> void:
	var screen = await _open()
	var board: DominoWeaveBoard = screen.board
	var viewport := board.get_viewport()
	var tray := board.global_position + board.tray_rect(2).get_center()
	viewport.push_input(GutInputFactory.mouse_left_button_down(tray), true)
	var motion := GutInputFactory.mouse_motion(board.global_position + board.cell_rect(9).get_center())
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	viewport.push_input(motion, true)
	assert_eq(board.preview_pair, Vector2i(9, 14), "No horizontal space; preview a turn")
	assert_false(board.vertical, "A temporary fit must not rotate the tray tile")
	motion.position = board.global_position + board.cell_rect(11).get_center()
	viewport.push_input(motion, true)
	assert_eq(board.preview_pair, Vector2i(11, 12), "Restore the held orientation where it fits")
	await _press_r(viewport)
	assert_eq(board.preview_pair, Vector2i(11, 16))
	motion.position = board.global_position + board.cell_rect(9).get_center()
	viewport.push_input(motion, true)
	assert_eq(board.preview_pair, Vector2i(9, 14))
	assert_eq(board.logic.placed_count, 0)
	viewport.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
	assert_eq(board.logic.placements[2], Vector2i(9, 14))
	assert_eq(board.logic.history.undo_size(), 1)
	viewport.push_input(GutInputFactory.mouse_left_button_down(motion.position), true)
	motion.position = board.global_position + board.cell_rect(3).get_center()
	viewport.push_input(motion, true)
	await _press_r(viewport)
	assert_eq(board.logic.placements[2], Vector2i(9, 14), "Turning a held tile is only a preview")
	assert_eq(board.preview_pair, Vector2i(3, 2))
	viewport.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
	assert_eq(board.logic.placements[2], Vector2i(3, 2))
	screen._on_undo()
	assert_eq(board.logic.placements[2], Vector2i(9, 14))


func test_rotate_tool_turns_a_double_then_touch_drops_and_moves_it() -> void:
	var screen = await _open()
	var board: DominoWeaveBoard = screen.board
	var tray := board.tray_rect(4).get_center()
	_click(board, tray)
	var rotate: Button = screen.get_node("%RotateButton")
	_click(rotate, rotate.size * 0.5)
	assert_true(screen.flip_button.disabled)
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = board.global_position + tray
	board.get_viewport().push_input(touch, true)
	var motion := InputEventScreenDrag.new()
	motion.position = board.global_position + board.cell_rect(4).merge(board.cell_rect(9)).get_center()
	board.get_viewport().push_input(motion, true)
	assert_eq(board.logic.placed_count, 0)
	touch.position = motion.position
	touch.pressed = false
	board.get_viewport().push_input(touch, true)
	assert_eq(board.logic.placements[4], Vector2i(4, 9))
	_drag(board, board.cell_rect(9).get_center(), [board.cell_rect(14).get_center()])
	assert_eq(board.logic.placements[4], Vector2i(9, 14))
	_click(rotate, rotate.size * 0.5)
	assert_eq(board.logic.placements[4], Vector2i(13, 14))
	screen._on_undo()
	assert_eq(board.logic.placements[4], Vector2i(9, 14))


func test_tap_flip_return_swipe_and_pause() -> void:
	var screen = await _open()
	var board: DominoWeaveBoard = screen.board
	var logic: DominoWeaveLogic = screen.logic
	var step := logic.steps[0]
	var slot: int = step.slot
	var pair: Vector2i = step.cells
	var first := board.cell_rect(pair.x).get_center()
	var second := board.cell_rect(pair.y).get_center()
	_click(board, board.tray_rect(slot).get_center())
	screen.flip_button.pressed.emit()
	var target := board.global_position + (first + second) * 0.5
	board.get_viewport().push_input(GutInputFactory.mouse_motion(target), true)
	assert_eq(logic.placed_count, 0, "A preview is not an edit")
	assert_eq(board.preview_pair, pair)
	_click(board, (first + second) * 0.5)
	assert_eq(logic.placements[slot], pair)
	screen.flip_button.pressed.emit()
	assert_eq(logic.placements[slot], Vector2i(pair.y, pair.x))
	screen.return_button.pressed.emit()
	assert_eq(logic.placed_count, 0)
	_click(board, board.tray_rect(slot).get_center())
	var touch := InputEventScreenTouch.new()
	touch.position = board.global_position + first
	touch.pressed = true
	board.get_viewport().push_input(touch, true)
	var drag := InputEventScreenDrag.new()
	drag.position = board.global_position + second
	board.get_viewport().push_input(drag, true)
	assert_eq(logic.placed_count, 0)
	assert_eq(board.preview_pair, pair)
	touch.position = drag.position
	touch.pressed = false
	board.get_viewport().push_input(touch, true)
	assert_eq(logic.placements[slot], pair)
	assert_eq(logic.history.undo_size(), 4)
	screen.get_node("%PauseButton").pressed.emit()
	assert_false(board.visible)
	screen._on_hint()
	screen._on_undo()
	assert_eq(logic.placed_count, 1)
	assert_eq(logic.hints_used, 0)
	screen.get_node("%PauseButton").pressed.emit()
	assert_true(board.visible)
	assert_eq(board.selected, -1)


func test_drag_preview_can_be_cancelled_and_tiles_can_move_onto_their_own_square() -> void:
	var screen = await _open()
	var board: DominoWeaveBoard = screen.board
	var logic: DominoWeaveLogic = screen.logic
	var step := logic.steps[0]
	var slot: int = step.slot
	var pair: Vector2i = step.cells
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = board.global_position + board.tray_rect(slot).get_center()
	board.get_viewport().push_input(touch, true)
	var drag := InputEventScreenDrag.new()
	drag.position = board.global_position + board.cell_rect(pair.x).get_center()
	board.get_viewport().push_input(drag, true)
	drag.position = board.global_position + board.cell_rect(pair.y).get_center()
	board.get_viewport().push_input(drag, true)
	assert_eq(logic.placed_count, 0)
	touch.pressed = false
	touch.canceled = true
	board.get_viewport().push_input(touch, true)
	assert_eq(board.selected, -1)
	assert_false(logic.history.can_undo())
	_click(board, board.tray_rect(slot).get_center())
	screen.flip_button.pressed.emit()
	_click(board, board.cell_rect(pair.y).get_center())
	assert_eq(logic.placements[slot], pair)
	# Seed 42 starts with the 3-4 at squares 2 and 1. Move across 3 and 2.
	_drag(board, board.cell_rect(2).get_center(), [board.cell_rect(3).get_center()])
	assert_eq(logic.placements[slot], Vector2i(3, 2))
	screen._on_undo()
	assert_eq(logic.placements[slot], pair)


func test_resume_win_and_replay_with_undo_redo_and_hints() -> void:
	var screen = _screen()
	screen.start_new_game(12, 0)
	await wait_until(func() -> bool: return screen._is_initialized(), 3.0)
	assert_eq(screen.logic.board_state(), DominoWeaveGenerator.new().generate(12, screen.random_seed).board_state())
	screen.elapsed_time = 65.5
	screen._on_hint()
	screen._on_hint()
	screen._on_undo()
	var adapter := DominoWeaveSaveAdapter.new()
	var saved := adapter.restore_if_resumable()
	assert_eq(GameSaveManager.get_last_played(), "domino_weave")
	screen.queue_free()
	await wait_process_frames(1)
	screen = _screen()
	screen.resume_game(saved)
	screen.set_process(false)
	assert_eq(screen.elapsed_time, 65.5)
	assert_eq(screen.logic.hints_used, 2)
	assert_eq(screen.logic.placed_count, 1)
	screen._on_redo()
	assert_eq(screen.logic.placed_count, 2)
	watch_signals(GameEvents)
	var board: DominoWeaveBoard = screen.board
	await wait_process_frames(2)
	for step in screen.logic.steps.slice(2):
		_click(board, board.tray_rect(step.slot).get_center())
		_drag(board, board.cell_rect(step.cells.x).get_center(), [board.cell_rect(step.cells.y).get_center()])
	assert_true(screen.logic.is_completed)
	assert_false(adapter.has_save())
	assert_eq(GameSaveManager.get_last_played(), "")
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["domino_weave", "12", 65.5, "DOMINOWEAVE-12C2-0"])
	assert_eq(GameStatsManager.get_counter("domino_weave", "started_s12"), 1)
	assert_eq(GameStatsManager.get_counter("domino_weave", "completed_s12"), 1)
	assert_eq(GameStatsManager.get_counter("domino_weave", "best_s12"), 65500)
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	var player := DominoWeaveReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as DominoWeaveBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	assert_eq(replay.frames.size(), 14)
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_eq(visual.logic.placements, screen.logic.placements)
	assert_true(visual.logic.is_completed)
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.placed_count, 0)
	player.apply_frame(replay.frames[0], visual)
	assert_eq(visual.logic.placed_count, 1)
	assert_false(player.should_include_frame({"input_event": {"type": "tile_moved",
			"payload": {"slot": 0, "first": 0.5, "second": 1}}}))
