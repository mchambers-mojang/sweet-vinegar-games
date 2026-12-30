extends GutTest

const GAME := preload("res://scenes/minesweeper_game.tscn")
const TEST_ROOT := "user://test_minesweeper/"

var _save_path: String
var _stats_path: String
var _submission_enabled: bool
var _orig_auto_flag: bool
var _orig_no_flag: bool
var _orig_tap_to_flag: bool
var _orig_lens: bool
var _replay: Node


func before_each() -> void:
	PuzzlePrefetchCache.clear()
	_orig_auto_flag = bool(GameRulesRegistry.get_rule("minesweeper", "auto_flag_numbers", false))
	_orig_no_flag = bool(GameRulesRegistry.get_rule("minesweeper", "no_flag_mode", false))
	_orig_tap_to_flag = bool(GameRulesRegistry.get_rule("minesweeper", "tap_to_flag", false))
	_orig_lens = PlatformSettings.precision_lens_enabled
	GameRulesRegistry.set_rule("minesweeper", "auto_flag_numbers", false)
	GameRulesRegistry.set_rule("minesweeper", "no_flag_mode", false)
	GameRulesRegistry.set_rule("minesweeper", "tap_to_flag", false)
	_save_path = GameSaveManager.save_path
	_stats_path = GameStatsManager.save_path
	_submission_enabled = PlayerIdentity.leaderboard_data_enabled
	PlayerIdentity.leaderboard_data_enabled = false
	GameSaveManager.save_path = TEST_ROOT + "saves.cfg"
	GameStatsManager.save_path = TEST_ROOT + "stats.cfg"
	GameStatsManager.clear_all()
	_replay = preload("res://scripts/autoload/replay_system.gd").new()
	_replay.active_replay_path = TEST_ROOT + "active.json"
	_replay.replays_dir = TEST_ROOT
	_replay.index_path = TEST_ROOT + "index.json"
	_replay.legacy_replays_path = TEST_ROOT + "legacy.json"
	add_child_autofree(_replay)


func after_each() -> void:
	PuzzlePrefetchCache.clear()
	GameRulesRegistry.set_rule("minesweeper", "auto_flag_numbers", _orig_auto_flag)
	GameRulesRegistry.set_rule("minesweeper", "no_flag_mode", _orig_no_flag)
	GameRulesRegistry.set_rule("minesweeper", "tap_to_flag", _orig_tap_to_flag)
	PlatformSettings.precision_lens_enabled = _orig_lens
	PlayerIdentity.leaderboard_data_enabled = _submission_enabled
	GameStatsManager.clear_all()
	GameSaveManager.save_path = _save_path
	GameStatsManager.save_path = _stats_path
	GameStatsManager._load_all()
	var dir := DirAccess.open(TEST_ROOT)
	if dir:
		for filename in dir.get_files():
			DirAccess.remove_absolute(TEST_ROOT + filename)
		DirAccess.remove_absolute(TEST_ROOT)


func _screen(viewport: SubViewport = null):
	var screen := GAME.instantiate()
	screen._recorder = _replay
	screen._storage = _replay
	if viewport:
		viewport.add_child(screen)
	else:
		add_child_autofree(screen)
	return screen


func _gesture_viewport() -> SubViewport:
	GameRulesRegistry.set_rule("minesweeper", "tap_to_flag", true)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	viewport.notify_mouse_entered()
	return viewport


func _gesture_screen(side := 6):
	var screen = _screen(_gesture_viewport())
	var mines := PackedByteArray()
	mines.resize(side * side)
	mines[0] = 1
	mines[3] = 1
	screen.logic = MinesweeperLogic.new(MinesweeperPuzzle.new(side, mines, 1))
	screen.begin_session({}, 55)
	await wait_process_frames(3)
	return screen


func _touch(board: MinesweeperBoard, pos: Vector2, down: bool, finger := 0, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.pressed = down
	event.canceled = canceled
	event.position = board.get_global_transform_with_canvas() * pos
	board.get_viewport().push_input(event, true)


func _drag(board: MinesweeperBoard, pos: Vector2) -> void:
	var drag := InputEventScreenDrag.new()
	drag.position = board.get_global_transform_with_canvas() * pos
	board.get_viewport().push_input(drag, true)


func test_touch_toggles_flags_holds_once_and_chords_regardless_of_mouse_tool() -> void:
	var screen = await _gesture_screen()
	var board: MinesweeperBoard = screen.board
	var logic := board.logic
	var mine := board.cell_rect(0).get_center()
	var safe := board.cell_rect(1).get_center()
	assert_true(screen.get_node("%TouchMapping").visible)
	assert_string_contains(screen.status.text, "Hold")
	assert_string_contains(screen.flag_button.text, "Mouse")
	_touch(board, mine, true)
	assert_false(logic.history.can_undo())
	var duplicate := GutInputFactory.mouse_left_button_down(board.global_position + mine)
	duplicate.device = InputEvent.DEVICE_ID_EMULATION
	board.get_viewport().push_input(duplicate, true)
	_drag(board, mine + Vector2(4, 3))
	_touch(board, mine + Vector2(4, 3), false)
	assert_eq(logic.cells[0], MinesweeperLogic.FLAGGED)
	_touch(board, mine, true)
	board._touch_start_ms -= MinesweeperBoard.HOLD_MS
	_touch(board, mine, false)
	assert_eq(logic.cells[0], MinesweeperLogic.FLAGGED, "A long release cannot undo a flag")
	_touch(board, mine, true)
	_touch(board, mine, false)
	assert_eq(logic.cells[0], MinesweeperLogic.HIDDEN)

	screen.flag_button.button_pressed = true
	var point := board.get_global_transform_with_canvas() * mine
	board.get_viewport().push_input(GutInputFactory.mouse_left_button_down(point), true)
	assert_eq(logic.cells[0], MinesweeperLogic.FLAGGED)
	board.get_viewport().push_input(GutInputFactory.mouse_left_button_up(point), true)
	_touch(board, safe, true, 3)
	await wait_until(func() -> bool: return logic.revealed_count > 0, 1.5)
	assert_eq(logic.revealed_count, 1, "Hold commits before release even with the Flag tool")
	_touch(board, safe, false, 3)
	assert_eq(_replay.active_frame_count(), 4, "No follow-up chord on release")
	assert_false(board.is_processing())
	_touch(board, safe, true)
	board._touch_start_ms -= MinesweeperBoard.HOLD_MS
	_touch(board, safe, false)
	assert_eq(logic.revealed_count, 1, "Long contact on a clue must not chord")
	_touch(board, safe, true)
	_touch(board, safe, false)
	assert_eq(logic.cells[2], MinesweeperLogic.REVEALED, "Short tap still chords the 1")
	assert_eq(_replay.active_frame_count(), 5)


func test_touch_cancel_drift_second_finger_and_lens_inspection_cannot_commit() -> void:
	PlatformSettings.precision_lens_enabled = true
	var screen = await _gesture_screen(12)
	var board: MinesweeperBoard = screen.board
	var cell := board.cell_rect(1)
	var pos := cell.get_center()
	_touch(board, pos, true)
	var lens := board.get_node("PrecisionLens") as ColorRect
	var start := lens.position
	_drag(board, board.cell_rect(143).get_center())
	assert_ne(lens.position, start)
	_drag(board, pos)
	_touch(board, pos, false)
	assert_false(lens.visible)
	_touch(board, pos, true)
	_touch(board, pos, false, 0, true)
	assert_false(lens.visible)
	_touch(board, pos, true)
	_touch(board, pos, true, 1)
	_touch(board, pos, false, 1)
	_touch(board, pos, false)
	assert_false(lens.visible)
	# Cross an edge within the slop, then release back where the gesture began.
	var edge := Vector2(cell.end.x - 1.0, pos.y)
	_touch(board, edge, true)
	_drag(board, edge + Vector2(2, 0))
	_touch(board, edge, false)
	_touch(board, pos, true)
	_touch(board, pos + Vector2(11, 0), false)
	assert_false(board.logic.history.can_undo())
	assert_false(board.is_processing())
	_touch(board, pos, true)
	board._touch_start_ms -= MinesweeperBoard.HOLD_MS
	_touch(board, pos, false)
	assert_eq(board.logic.cells[1], MinesweeperLogic.REVEALED, "Release between frames is still a hold")
	assert_false(lens.visible)


func test_pause_focus_and_settings_return_discard_pending_touch_and_resync_controls() -> void:
	var screen = await _gesture_screen()
	var board: MinesweeperBoard = screen.board
	var pos := board.cell_rect(1).get_center()
	_touch(board, pos, true)
	board.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_touch(board, pos, false)
	_touch(board, pos, true)
	screen.pause_button.pressed.emit()
	screen.pause_button.pressed.emit()
	_touch(board, pos, false)
	_touch(board, pos, true)
	var viewport := board.get_viewport()
	viewport.remove_child(screen)
	GameRulesRegistry.set_rule("minesweeper", "no_flag_mode", true)
	viewport.add_child(screen)
	await wait_process_frames(3)
	_touch(board, pos, false)
	assert_false(board.logic.history.can_undo())
	assert_false(board.is_processing())
	assert_false(screen.get_node("%TouchMapping").visible)
	assert_false(screen.get_node("%Tools").visible)
	_touch(board, pos, true)
	assert_eq(board.logic.cells[1], MinesweeperLogic.REVEALED, "No-Flag takes precedence on press")
	_touch(board, pos, false)
	GameRulesRegistry.set_rule("minesweeper", "no_flag_mode", false)
	assert_true(screen.get_node("%TouchMapping").visible)
	_touch(board, pos, true)
	GameRulesRegistry.set_rule("minesweeper", "tap_to_flag", false)
	_touch(board, pos, false)
	assert_false(board.is_processing())
	assert_eq(screen.flag_button.text, "Flag")


func test_touch_guide_uses_hold_flag_and_chord_without_switching_tools() -> void:
	var viewport := _gesture_viewport()
	var guide := preload("res://scenes/components/micro_tutorial.tscn").instantiate() as MicroTutorial
	guide.reduce_motion = true
	viewport.add_child(guide)
	assert_true(guide.setup("minesweeper"))
	await wait_process_frames(3)
	var board := guide.active_board as MinesweeperBoard
	assert_false(guide.action_button().visible)
	assert_string_contains(guide.steps[0].instruction, "Hold")
	var start := board.cell_rect(12).get_center()
	_touch(board, start, true)
	board._touch_start_ms -= MinesweeperBoard.HOLD_MS
	_touch(board, start, false)
	assert_eq(guide.step_index, 1)
	for index in [2, 6]:
		await wait_process_frames(2)
		var pos := board.cell_rect(index).get_center()
		_touch(board, pos, true)
		_touch(board, pos, false)
	assert_true(guide.is_completed)
	assert_true(board.logic.is_completed)


func test_losing_a_practice_board_cannot_reset_streaks_or_clear_the_regular_board() -> void:
	var saved := MinesweeperLogic.new(MinesweeperGenerator.generate(6, 17)).serialize()
	saved.merge({"random_seed": 17, "elapsed_time": 4.0})
	MinesweeperSaveAdapter.new().save(saved)
	GameStatsManager.set_counter("general", "current_win_streak", 4)
	GameStatsManager.set_counter("minesweeper", "current_streak", 3)
	var screen = _screen()
	screen.launch_practice(PuzzleCode.parse("MINESWEEPER-6C-42"), Scenes.MINESWEEPER_MENU)
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	screen._on_cell_tapped(screen.logic.puzzle.mines.find(1), false)
	assert_true(screen.logic.is_failed)
	assert_eq(GameStatsManager.get_counter("general", "current_win_streak"), 4)
	assert_eq(GameStatsManager.get_counter("minesweeper", "current_streak"), 3)
	assert_eq(GameStatsManager.get_counter("minesweeper", "losses"), 0)
	assert_eq(MinesweeperSaveAdapter.new().restore(), saved)
	await wait_seconds(0.55)
	var dialog := screen.find_children("*", "AcceptDialog", true, false).front() as GameDialog
	assert_eq(dialog.ok_button_text, "Retry Board")
	assert_string_contains(dialog.find_child("CopyPuzzleCode", true, false).text, "MINESWEEPER-6C-42")


func test_custom_light_and_dark_palettes_update_hint_and_conflict_without_switching_tools() -> void:
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	AppTheme.set_theme_mode("light")

	var screen = _screen()
	screen.flag_button.button_pressed = true
	var puzzle := MinesweeperGenerator.generate(6, 42)
	screen.logic = MinesweeperLogic.new(puzzle)
	screen._setup_game({})

	# Apply opening hint -> status should use text_secondary role.
	screen._on_hint()
	assert_string_contains(screen.status.text, "Hint:")
	remove_child(screen)

	# Switch to dark custom palette while off-tree (Settings return path).
	var dark_accent := Color(1.5, 1.1, 0.2)
	var dark_sec := Color(0.2, 1.4, 0.8)
	var dark_err := Color(1.5, 0.2, 0.3)
	var dark_idx := palette.add_custom_palette("MS Dark", Color("120920"), dark_accent, dark_sec, dark_err)
	palette.active_custom_palette_index = dark_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_eq(screen.status.get_theme_color("font_color"), dark_sec.clamp())
	assert_true(screen.flag_button.button_pressed)
	assert_true(AppTheme.uses_glow())
	remove_child(screen)

	# Switch to light custom palette -> bloom off, colors update, tool preserved.
	var light_accent := Color("123b7a")
	var light_sec := Color("7a1b68")
	var light_err := Color("b01025")
	var light_idx := palette.add_custom_palette("MS Light", Color("f6f3ec"), light_accent, light_sec, light_err)
	palette.active_custom_palette_index = light_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_false(AppTheme.uses_glow())
	assert_eq(screen.status.get_theme_color("font_color"), light_sec)
	assert_true(screen.flag_button.button_pressed)

	# Cleanup palettes.
	palette.remove_custom_palette(light_idx)
	palette.remove_custom_palette(dark_idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)


func test_size_selection_launch_mouse_touch_and_pause() -> void:
	var menu := load(Scenes.MINESWEEPER_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	var options := menu.get_node("%SizeButton") as MenuChoices
	options.selected = 1
	assert_eq(menu._get_leaderboard_entries().selected_index, 1)

	var screen = _screen()
	screen.launch(menu._build_launch_params(menu._get_current_option_value()))
	var deadline := Time.get_ticks_msec() + 5000
	while not screen._is_initialized() and Time.get_ticks_msec() < deadline:
		await wait_process_frames(1)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	await wait_process_frames(2)

	var board: MinesweeperBoard = screen.board
	var logic: MinesweeperLogic = screen.logic
	assert_eq(logic.puzzle.size, 9)
	var grid := board.grid_rect()
	assert_gt(grid.size.x, 0.0)

	# Right-click toggles Flag directly on a non-start cell.
	var target := 0 if logic.puzzle.start_index != 0 else 1
	var pos := board.cell_rect(target).get_center()
	var rclick := InputEventMouseButton.new()
	rclick.position = pos
	rclick.pressed = true
	rclick.button_index = MOUSE_BUTTON_RIGHT
	board._gui_input(rclick)
	assert_eq(logic.cells[target], MinesweeperLogic.FLAGGED)

	# Emulated mouse must not toggle again.
	rclick.device = InputEvent.DEVICE_ID_EMULATION
	board._gui_input(rclick)
	assert_eq(logic.cells[target], MinesweeperLogic.FLAGGED)

	# Touch on start_index reveals safe opening cascade.
	var start_pos := board.cell_rect(logic.puzzle.start_index).get_center()
	var touch := InputEventScreenTouch.new()
	touch.position = start_pos
	touch.pressed = true
	board._gui_input(touch)
	assert_gt(logic.revealed_count, 0)

	# Pause hides board and disables controls.
	screen.pause_button.pressed.emit()
	assert_false(board.visible)
	assert_true(screen.undo_button.disabled)
	assert_true(screen.hint_button.disabled)
	screen.pause_button.pressed.emit()
	assert_true(board.visible)


func test_save_validation_rejects_malformed_failed_and_completed_boards() -> void:
	var logic := MinesweeperLogic.new(MinesweeperGenerator.generate(6, 42))
	logic.reveal(logic.puzzle.start_index)
	var data := logic.serialize()
	data.merge({"elapsed_time": 9.5, "random_seed": 42})
	var adapter := MinesweeperSaveAdapter.new()
	adapter.save(data)
	assert_true(adapter.can_resume())

	# Bad elapsed time
	var bad := data.duplicate(true)
	bad["elapsed_time"] = -1.0
	adapter.save(bad)
	assert_false(adapter.can_resume())

	# Truncated cells
	bad = data.duplicate(true)
	bad["cells"].pop_back()
	adapter.save(bad)
	assert_false(adapter.can_resume())

	# Failed (mine revealed) board must not resume
	bad = data.duplicate(true)
	var mine_idx := logic.puzzle.mines.find(1)
	bad["cells"][mine_idx] = MinesweeperLogic.REVEALED
	adapter.save(bad)
	assert_false(adapter.can_resume())

	# Completed board must not resume
	bad = data.duplicate(true)
	for i in logic.puzzle.cell_count():
		if logic.puzzle.mines[i] == 0:
			bad["cells"][i] = MinesweeperLogic.REVEALED
	adapter.save(bad)
	assert_false(adapter.can_resume())


func test_share_code_keeps_a_large_board_and_every_move_compact() -> void:
	var screen = _screen()
	screen.start_new_game(12, 42)
	await wait_until(screen._is_initialized, 5.0)
	var puzzle: MinesweeperPuzzle = screen.logic.puzzle
	var mine := puzzle.mines.find(1)
	screen._on_cell_tapped(mine, true)
	screen._on_undo()
	screen._on_redo()
	screen._on_hint()
	for i in puzzle.cell_count():
		if puzzle.mines[i] == 0 and screen.logic.cells[i] == MinesweeperLogic.HIDDEN:
			screen.elapsed_time += 0.752
			screen._on_cell_tapped(i, false)
	assert_true(screen.logic.is_completed)
	var original: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	var code: String = _replay.export_replay_code(screen.replay_id)
	var shared: Dictionary = _replay.import_replay_code(code)
	var old_bytes := JSON.stringify({"format_version": 1, "replay": original}).to_utf8_buffer()
	var legacy := "SVG1_" + Marshalls.raw_to_base64(old_bytes.compress(FileAccess.COMPRESSION_GZIP))
	assert_eq(_replay.share_code(_replay.import_replay_code(legacy), legacy), code)
	assert_lt(code.length() * 3, legacy.length())
	assert_lt(code.length(), 650)
	assert_eq_deep(JSON.parse_string(JSON.stringify(shared.frames)), original.frames)
	assert_eq_deep(JSON.parse_string(JSON.stringify(shared.header)), original.header)
	assert_eq(PuzzleCode.from_replay(shared).text(), screen.puzzle_code().text())
	assert_eq_deep(shared.footer, original.footer)
	var bytes := Marshalls.base64_to_raw(code.substr(5)).decompress_dynamic(1024 * 1024, FileAccess.COMPRESSION_GZIP)
	bytes.resize(bytes.size() - 1)
	var truncated := "SVM1_" + Marshalls.raw_to_base64(bytes.compress(FileAccess.COMPRESSION_GZIP))
	assert_true(_replay.import_replay_code(truncated).is_empty())


func test_compact_code_preserves_resumed_cells_large_seed_and_long_gaps() -> void:
	var model := MinesweeperLogic.new(MinesweeperGenerator.generate(6, 42))
	model.reveal(model.puzzle.start_index)
	var state := model.board_state()
	const SEED := 9223372036854775799
	var id: String = _replay.start_session("minesweeper", SEED, state)
	for action in ["undo", "redo"]:
		var move := model.undo() if action == "undo" else model.redo()
		_replay.record_input(300.75, action + "_applied", {
				"action": action, "index": move.index, "changes": move.changes})
	_replay.save_replay(_replay.finish_session("abandoned", 0, 305.0))
	var code: String = _replay.export_replay_code(id)
	assert_true(code.begins_with("SVM1_"))
	var imported: Dictionary = _replay.import_replay_code(code)
	assert_eq(imported.header.seed, SEED)
	assert_eq(imported.frames[0].tick, 300750)
	assert_eq(imported.frames[1].tick, 300750)
	var replayed := MinesweeperLogic.from_board_state(imported.header.initial_state)
	assert_eq(replayed.cells, model.cells)
	replayed.apply_replay_changes(imported.frames[0].input_event.payload.changes)
	assert_eq(replayed.revealed_count, 0)
	replayed.apply_replay_changes(imported.frames[1].input_event.payload.changes)
	assert_eq(replayed.cells, model.cells)


func test_resume_win_leaderboard_stats_and_replay_seek() -> void:
	var screen = _screen()
	screen.start_new_game(6, 42)
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	var puzzle: MinesweeperPuzzle = screen.logic.puzzle
	screen.elapsed_time = 28.5
	screen._on_cell_tapped(puzzle.start_index, false)
	screen._on_hint()
	var saved := MinesweeperSaveAdapter.new().restore_if_resumable()
	assert_false(saved.is_empty())
	assert_eq(GameSaveManager.get_last_played(), "minesweeper")

	screen.queue_free()
	await wait_process_frames(1)
	screen = _screen()
	screen.resume_game(saved)
	assert_eq(screen.elapsed_time, 28.5)
	assert_eq(screen.logic.hints_used, 1)
	assert_eq(GameStatsManager.get_counter("minesweeper", "started_s6"), 1)

	watch_signals(GameEvents)
	for i in puzzle.cell_count():
		if puzzle.mines[i] == 0 and screen.logic.cells[i] == MinesweeperLogic.HIDDEN:
			screen._on_cell_tapped(i, false)
		if screen.logic.is_completed:
			break
	assert_true(screen.logic.is_completed)
	assert_false(MinesweeperSaveAdapter.new().has_save())
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["minesweeper", "6", 28.5, "MINESWEEPER-6C-42"])
	assert_eq(GameStatsManager.get_counter("minesweeper", "completed_s6"), 1)
	assert_eq(GameStatsManager.get_counter("minesweeper", "best_s6"), 28500)

	# Replay playback + backward seek verification.
	var replay: Dictionary = _replay.import_replay_code(_replay.export_replay_code(screen.replay_id))
	var player := MinesweeperReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as MinesweeperBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_eq(visual.logic.cells, screen.logic.cells)
	assert_true(visual.logic.is_completed)
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.revealed_count, 0)


func test_mine_hit_clears_save_resets_streak_and_shows_game_over_dialog() -> void:
	GameStatsManager.set_counter("minesweeper", "current_streak", 3)
	GameStatsManager.set_counter("general", "current_win_streak", 3)
	var screen = _screen()
	screen.start_new_game(6, 42)
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	var mine_idx: int = screen.logic.puzzle.mines.find(1)
	screen._on_cell_tapped(mine_idx, false)
	assert_true(screen.logic.is_failed)
	var shared: Dictionary = _replay.import_replay_code(_replay.export_replay_code(screen.replay_id))
	assert_eq(shared.footer.outcome, "failed")
	assert_eq(int(shared.footer.final_state.exploded_index), mine_idx)
	assert_false(MinesweeperSaveAdapter.new().has_save())
	assert_eq(GameStatsManager.get_counter("minesweeper", "current_streak"), 0)
	assert_eq(GameStatsManager.get_counter("general", "current_win_streak"), 0)
	await wait_seconds(0.55)
	var dialogs := screen.find_children("*", "AcceptDialog", true, false)
	assert_eq(dialogs.size(), 1)
	assert_eq((dialogs[0] as AcceptDialog).title, "Mine Hit!")


func test_auto_flag_numbers_and_no_flag_mode_ui_and_undo() -> void:
	var mines := PackedByteArray()
	mines.resize(36)
	mines[0] = 1
	mines[6] = 1
	mines[35] = 1
	var puzzle := MinesweeperPuzzle.new(6, mines, 18)

	# Auto-flag numbers enabled via GameRulesRegistry
	GameRulesRegistry.set_rule("minesweeper", "auto_flag_numbers", true)
	var screen = _screen()
	screen.logic = MinesweeperLogic.new(puzzle)
	for idx in [1, 2, 7, 8]:
		screen.logic.cells[idx] = MinesweeperLogic.REVEALED
	screen.logic._refresh()
	screen.begin_session({}, 55)
	assert_true(screen.flag_button.visible)
	assert_true(screen.get_node("%Tools").visible)

	# Tapping revealed clue 2 at index 1 auto-flags 0 and 6 in one undoable move.
	screen._on_cell_tapped(1, false)
	assert_eq(screen.logic.cells[0], MinesweeperLogic.FLAGGED)
	assert_eq(screen.logic.cells[6], MinesweeperLogic.FLAGGED)
	assert_false(screen.undo_button.disabled)

	# Undo reverts both flags in one click.
	screen.undo_button.pressed.emit()
	assert_eq(screen.logic.cells[0], MinesweeperLogic.HIDDEN)
	assert_eq(screen.logic.cells[6], MinesweeperLogic.HIDDEN)

	# Live toggle No-Flag Mode ON -> hides Flag button & Tools, disables right-click flagging.
	screen.flag_button.button_pressed = true
	GameRulesRegistry.set_rule("minesweeper", "no_flag_mode", true)
	assert_false(screen.flag_button.visible)
	assert_false(screen.get_node("%Tools").visible)
	assert_true(screen.reveal_button.button_pressed)
	assert_false(screen.flag_button.button_pressed)

	# Right-click flagging must do nothing; tapping saturated number must NOT auto-flag.
	screen._on_cell_tapped(0, true)
	assert_eq(screen.logic.cells[0], MinesweeperLogic.HIDDEN)
	screen._on_cell_tapped(1, false)
	assert_eq(screen.logic.cells[0], MinesweeperLogic.HIDDEN)
	assert_eq(screen.logic.cells[6], MinesweeperLogic.HIDDEN)

	# Left-click still reveals safe cells normally!
	screen._on_cell_tapped(3, false)
	assert_eq(screen.logic.cells[3], MinesweeperLogic.REVEALED)
