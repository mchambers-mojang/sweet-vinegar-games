extends GutTest

const GAME := preload("res://scenes/islands_game.tscn")
const TEST_ROOT := "user://test_islands/"

var _save_path: String
var _stats_path: String
var _submission_enabled: bool
var _replay: Node


func before_each() -> void:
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


func _screen():
	var screen := GAME.instantiate()
	screen._recorder = _replay
	screen._storage = _replay
	add_child_autofree(screen)
	return screen


func _cell_center(board: IslandsBoard, index: int) -> Vector2:
	var n := board.logic.puzzle.size
	return board.cell_rect(index % n, index / n).get_center()


func test_painting_neighbor_keeps_the_first_tide_running_and_undo_reverses_in_place() -> void:
	var old_motion := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	var clues := PackedInt32Array()
	clues.resize(25)
	clues[6] = 3
	var model := IslandsLogic.new(IslandsPuzzle.new(5, clues))
	var board := IslandsBoard.new()
	add_child_autofree(board)
	board.setup(model)
	model.toggle_cell(1, IslandsLogic.SEA)
	board.refresh()
	var tide := board._cell_tweens[1]
	tide.custom_step(0.05)
	var level := board._sea_levels[1]
	assert_between(level, 0.01, 0.99)
	model.toggle_cell(2, IslandsLogic.SEA)
	board.refresh()
	assert_same(board._cell_tweens[1], tide)
	model.undo()
	model.undo()
	board.refresh()
	assert_false(tide.is_valid())
	assert_eq(board._sea_levels[1], level)
	board._cell_tweens[1].custom_step(0.04)
	assert_lt(board._sea_levels[1], level)
	# Enclose an L-shaped island, then reopen it before the trace finishes.
	var edits := []
	for i in [1, 2, 5, 8, 10, 12, 16]:
		edits.append({"index": i, "to": IslandsLogic.SEA})
	model.apply_stroke(edits)
	board.refresh()
	var coast := board._coasts[6]
	assert_eq(coast[0], coast[-1])
	assert_lt(board._coast_motion.progress(6), 1.0)
	model.undo()
	board.refresh()
	assert_false(board._coasts.has(6))
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_eq(board._sea_levels[1], 0.0)
	assert_null(board._cell_tweens[1])
	PlatformSettings.reduce_motion = old_motion
	PlatformSettings.settings_changed.emit()


func test_custom_light_and_dark_palettes_update_live_and_preserve_tool() -> void:
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	AppTheme.set_theme_mode("light")

	var screen = _screen()
	screen.land_button.button_pressed = true
	screen._on_tool_changed()

	var clues := PackedInt32Array([
		1, 0, 0, 0, 2,
		0, 0, 0, 0, 0,
		0, 0, 3, 0, 0,
		0, 0, 0, 0, 0,
		2, 0, 0, 0, 1,
	])
	screen.logic = IslandsLogic.new(IslandsPuzzle.new(5, clues))
	screen.logic.apply_stroke([
		{"index": 1, "to": IslandsLogic.SEA},
		{"index": 2, "to": IslandsLogic.SEA},
		{"index": 6, "to": IslandsLogic.SEA},
		{"index": 7, "to": IslandsLogic.SEA},
	])
	screen._setup_game({})
	assert_string_contains(screen.status.text, "2×2")

	# Switch to Dark Custom palette (with glow).
	remove_child(screen)
	var dark_accent := Color(1.5, 1.1, 0.2)
	var dark_secondary := Color(0.2, 1.4, 0.6)
	var dark_err := Color.RED
	var dark_idx := palette.add_custom_palette("IslandsDark", Color("120a24"), dark_accent, dark_secondary, dark_err)
	palette.active_custom_palette_index = dark_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_true(AppTheme.uses_glow())
	assert_eq(screen.status.get_theme_color("font_color"), dark_err)
	assert_true(screen.land_button.button_pressed)

	# Switch to Light Custom palette (no glow, same board & tool retained).
	remove_child(screen)
	var light_accent := Color("123b66")
	var light_secondary := Color("0d6b56")
	var light_err := Color("b81434")
	var light_idx := palette.add_custom_palette("IslandsLight", Color("f7f5ee"), light_accent, light_secondary, light_err)
	palette.active_custom_palette_index = light_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_false(AppTheme.uses_glow())
	assert_eq(screen.status.get_theme_color("font_color"), light_err)
	assert_true(screen.land_button.button_pressed)

	# Clearing conflict returns status to ordinary instruction color.
	screen.logic.undo()
	screen._refresh_controls()
	assert_eq(screen.status.get_theme_color("font_color"), MenuStyle.muted())

	palette.remove_custom_palette(light_idx)
	palette.remove_custom_palette(dark_idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)


func test_menu_launch_drag_paint_single_stroke_right_click_and_emulation_guard() -> void:
	var menu := load(Scenes.ISLANDS_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	var options := menu.get_node("%SizeButton") as MenuChoices
	options.selected = 1  # 7x7 Classic
	assert_eq(menu._get_leaderboard_entries().selected_index, 1)

	var screen = _screen()
	screen.launch(menu._build_launch_params(menu._get_current_option_value()))
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	await wait_process_frames(2)

	var board: IslandsBoard = screen.board
	var logic: IslandsLogic = screen.logic
	assert_eq(logic.puzzle.size, 7)

	# Find two horizontally adjacent editable cells for a drag stroke.
	var start_idx := -1
	var end_idx := -1
	for r in 7:
		for c in 6:
			var a := r * 7 + c
			var b := a + 1
			if logic.can_edit(a) and logic.can_edit(b):
				start_idx = a
				end_idx = b
				break
		if start_idx >= 0:
			break
	assert_gte(start_idx, 0)

	# Touch drag across both cells paints Sea in ONE stroke.
	var t_down := InputEventScreenTouch.new()
	t_down.index = 0
	t_down.pressed = true
	t_down.position = _cell_center(board, start_idx)
	board._gui_input(t_down)

	var t_drag := InputEventScreenDrag.new()
	t_drag.index = 0
	t_drag.position = _cell_center(board, end_idx)
	board._gui_input(t_drag)

	var t_up := InputEventScreenTouch.new()
	t_up.index = 0
	t_up.pressed = false
	t_up.position = _cell_center(board, end_idx)
	board._gui_input(t_up)

	assert_eq(logic.cells[start_idx], IslandsLogic.SEA)
	assert_eq(logic.cells[end_idx], IslandsLogic.SEA)

	# Single Undo reverts the ENTIRE drag stroke.
	screen.undo_button.pressed.emit()
	assert_eq(logic.cells[start_idx], IslandsLogic.EMPTY)
	assert_eq(logic.cells[end_idx], IslandsLogic.EMPTY)

	# Right-click toggles Land dot directly without switching tool.
	var rclick := InputEventMouseButton.new()
	rclick.button_index = MOUSE_BUTTON_RIGHT
	rclick.pressed = true
	rclick.position = _cell_center(board, start_idx)
	board._gui_input(rclick)
	assert_eq(logic.cells[start_idx], IslandsLogic.LAND)
	assert_true(screen.sea_button.button_pressed)

	# Emulated mouse event must be ignored.
	var emu := InputEventMouseButton.new()
	emu.device = InputEvent.DEVICE_ID_EMULATION
	emu.button_index = MOUSE_BUTTON_LEFT
	emu.pressed = true
	emu.position = _cell_center(board, start_idx)
	board._gui_input(emu)
	assert_eq(logic.cells[start_idx], IslandsLogic.LAND)

	# Pause disables editing and hints.
	screen.pause_button.pressed.emit()
	assert_false(board.visible)
	assert_true(screen.hint_button.disabled)
	screen._on_hint()
	assert_eq(logic.hints_used, 0)


func test_save_resume_completion_leaderboard_and_replay_scrub() -> void:
	var screen = _screen()
	screen.start_new_game(5, 42)
	await wait_until(func() -> bool: return screen._is_initialized(), 3.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return

	var puzzle: IslandsPuzzle = screen.logic.puzzle
	var sol := puzzle.solve()
	screen.elapsed_time = 27.5
	screen._on_hint()
	assert_eq(screen.logic.hints_used, 1)
	assert_string_contains(screen.status.text, "Hint:")

	var adapter := IslandsSaveAdapter.new()
	var saved := adapter.restore_if_resumable()
	assert_false(saved.is_empty())
	assert_eq(GameSaveManager.get_last_played(), "islands")

	screen.queue_free()
	await wait_process_frames(1)

	screen = _screen()
	screen.resume_game(saved)
	assert_eq(screen.elapsed_time, 27.5)
	assert_eq(screen.logic.hints_used, 1)
	assert_eq(GameStatsManager.get_counter("islands", "started_s5"), 1)

	watch_signals(GameEvents)
	var remaining: Array[Dictionary] = []
	for i in sol.size():
		if sol[i] == 1 and screen.logic.cells[i] != IslandsLogic.SEA:
			remaining.append({"index": i, "from": screen.logic.cells[i], "to": IslandsLogic.SEA})
	screen._on_stroke_finished(remaining)

	assert_true(screen.logic.is_completed)
	assert_false(adapter.has_save())
	assert_eq(GameSaveManager.get_last_played(), "")
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["islands", "5", 27.5, "ISLANDS-5C-42"])
	assert_eq(GameStatsManager.get_counter("islands", "completed_s5"), 1)
	assert_eq(GameStatsManager.get_counter("islands", "best_s5"), 27500)
	assert_eq(GameStatsManager.get_counter("islands", "unassisted_wins"), 0)

	# Replay playback + backward seek verification.
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	var player := IslandsReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as IslandsBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.sea_count, 0)
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_eq(visual.logic.cells, screen.logic.cells)
	assert_true(visual.logic.is_completed)
	# Seek back to start.
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.sea_count, 0)
	assert_false(visual.logic.is_completed)
	await wait_seconds(0.6)
	assert_eq(screen.find_children("*", "AcceptDialog", true, false).size(), 1)


func test_pointer_tap_and_drag_completion_triggers_win_and_unsuppresses_drag() -> void:
	var screen = _screen()
	screen.start_new_game(5, 77)
	await wait_until(func() -> bool: return screen._is_initialized(), 3.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	await wait_process_frames(2)

	var board: IslandsBoard = screen.board
	var logic: IslandsLogic = screen.logic
	var sol := logic.puzzle.solve()
	var sea_indices: Array[int] = []
	for i in sol.size():
		if sol[i] == 1:
			sea_indices.append(i)
	assert_gt(sea_indices.size(), 1)

	# Paint all but the last Sea cell via logic, then finish via real mouse press+release.
	var prep: Array[Dictionary] = []
	for k in range(sea_indices.size() - 1):
		var idx := sea_indices[k]
		prep.append({"index": idx, "from": logic.cells[idx], "to": IslandsLogic.SEA})
	screen._on_stroke_finished(prep)
	assert_false(logic.is_completed)

	watch_signals(GameEvents)
	var final_idx := sea_indices[sea_indices.size() - 1]
	var pos := _cell_center(board, final_idx)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = pos
	board._gui_input(down)

	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = pos
	board._gui_input(up)

	assert_true(logic.is_completed, "Real pointer click on final Sea square must complete Islands")
	assert_true(screen._win_handled, "Win handler must run when completing via pointer input")
	assert_false(board._drag_active, "Drag state must reset immediately on completion")
	assert_signal_emitted(GameEvents, "leaderboard_score_ready")
	assert_eq(GameStatsManager.get_counter("islands", "completed_s5"), 1)
	await wait_seconds(0.6)
	assert_eq(screen.find_children("*", "AcceptDialog", true, false).size(), 1, "Completion dialog must appear")
