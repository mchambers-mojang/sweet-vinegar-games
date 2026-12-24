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
	var screen := GAME.instantiate()
	screen._recorder = _replay
	screen._storage = _replay
	add_child_autofree(screen)
	return screen


func _click(board: DominoWeaveBoard, pos: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = pos
	event.pressed = true
	board._gui_input(event)
	event.pressed = false
	board._gui_input(event)


func test_tap_flip_return_swipe_and_pause() -> void:
	var screen = _screen()
	screen.start_new_game(7, 42)
	await wait_until(func() -> bool: return screen._is_initialized(), 3.0)
	await wait_process_frames(2)
	var board: DominoWeaveBoard = screen.board
	var logic: DominoWeaveLogic = screen.logic
	var step := logic.steps[0]
	var slot: int = step.slot
	var pair: Vector2i = step.cells
	var first := board.cell_rect(pair.x).get_center()
	var second := board.cell_rect(pair.y).get_center()
	_click(board, board.tray_rect(slot).get_center())
	_click(board, first)
	assert_eq(logic.placed_count, 0, "A preview is not an edit")
	_click(board, second)
	assert_eq(logic.placements[slot], pair)
	screen.flip_button.pressed.emit()
	assert_eq(logic.placements[slot], Vector2i(pair.y, pair.x))
	screen.return_button.pressed.emit()
	assert_eq(logic.placed_count, 0)
	_click(board, board.tray_rect(slot).get_center())
	var touch := InputEventScreenTouch.new()
	touch.position = first
	touch.pressed = true
	board._gui_input(touch)
	var drag := InputEventScreenDrag.new()
	drag.position = second
	board._gui_input(drag)
	assert_eq(logic.placed_count, 0)
	touch.position = second
	touch.pressed = false
	board._gui_input(touch)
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
	var screen = _screen()
	screen.start_new_game(7, 42)
	await wait_until(func() -> bool: return screen._is_initialized(), 3.0)
	await wait_process_frames(2)
	var board: DominoWeaveBoard = screen.board
	var logic: DominoWeaveLogic = screen.logic
	var step := logic.steps[0]
	var slot: int = step.slot
	var pair: Vector2i = step.cells
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = board.tray_rect(slot).get_center()
	board._gui_input(touch)
	var drag := InputEventScreenDrag.new()
	drag.position = board.cell_rect(pair.x).get_center()
	board._gui_input(drag)
	drag.position = board.cell_rect(pair.y).get_center()
	board._gui_input(drag)
	assert_eq(logic.placed_count, 0)
	touch.pressed = false
	touch.canceled = true
	board._gui_input(touch)
	assert_eq(board.selected, -1)
	assert_false(logic.history.can_undo())
	_click(board, board.tray_rect(slot).get_center())
	screen.flip_button.pressed.emit()
	_click(board, board.cell_rect(pair.y).get_center())
	_click(board, board.cell_rect(pair.x).get_center())
	assert_eq(logic.placements[slot], pair)
	# Seed 42 starts with the 3-4 at squares 2 and 1. Move across 3 and 2.
	_click(board, board.cell_rect(3).get_center())
	_click(board, board.cell_rect(2).get_center())
	assert_eq(logic.placements[slot], Vector2i(3, 2))
	screen._on_undo()
	assert_eq(logic.placements[slot], pair)


func test_resume_win_and_replay_with_undo_redo_and_hints() -> void:
	var screen = _screen()
	screen.start_new_game(8, 0)
	await wait_until(func() -> bool: return screen._is_initialized(), 3.0)
	assert_eq(screen.random_seed, 0)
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
	assert_eq(screen.elapsed_time, 65.5)
	assert_eq(screen.logic.hints_used, 2)
	assert_eq(screen.logic.placed_count, 1)
	screen._on_redo()
	assert_eq(screen.logic.placed_count, 2)
	watch_signals(GameEvents)
	var board: DominoWeaveBoard = screen.board
	board.size = Vector2(358, 412)
	for step in screen.logic.steps.slice(2):
		_click(board, board.tray_rect(step.slot).get_center())
		_click(board, board.cell_rect(step.cells.x).get_center())
		_click(board, board.cell_rect(step.cells.y).get_center())
	assert_true(screen.logic.is_completed)
	assert_false(adapter.has_save())
	assert_eq(GameSaveManager.get_last_played(), "")
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["domino_weave", "8", 65.5])
	assert_eq(GameStatsManager.get_counter("domino_weave", "started_s8"), 1)
	assert_eq(GameStatsManager.get_counter("domino_weave", "completed_s8"), 1)
	assert_eq(GameStatsManager.get_counter("domino_weave", "best_s8"), 65500)
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	var player := DominoWeaveReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as DominoWeaveBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	assert_eq(replay.frames.size(), 10)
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
