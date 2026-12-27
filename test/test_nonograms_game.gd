extends GutTest

const GAME := preload("res://scenes/nonograms_game.tscn")
const TEST_ROOT := "user://test_nonograms/"

var _save_path: String
var _stats_path: String
var _settings_path: String
var _submission_enabled: bool
var _replay: Node


func before_each() -> void:
	PuzzlePrefetchCache.clear()
	_save_path = GameSaveManager.save_path
	_stats_path = GameStatsManager.save_path
	_settings_path = PlatformSettings.save_path
	_submission_enabled = PlayerIdentity.leaderboard_data_enabled
	PlayerIdentity.leaderboard_data_enabled = false
	GameSaveManager.save_path = TEST_ROOT + "saves.cfg"
	GameStatsManager.save_path = TEST_ROOT + "stats.cfg"
	PlatformSettings.save_path = TEST_ROOT + "settings.cfg"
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
	PlatformSettings.save_path = _settings_path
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


func _cell_center(board: NonogramsBoard, col: int, row: int) -> Vector2:
	return board.get_cell_rect(col, row).get_center()


func test_beta_gate_matches_carom_and_reveals_both_on_secret_tap() -> void:
	var carom := GameRegistry.get_entry("carom")
	var nono := GameRegistry.get_entry("nonograms")
	assert_not_null(carom)
	assert_not_null(nono)
	assert_eq(nono.unlock_rule, "secret_tap")
	assert_eq(nono.tap_mouse_count, carom.tap_mouse_count)
	assert_eq(nono.tap_mouse_window_sec, carom.tap_mouse_window_sec)
	assert_eq(nono.tap_touch_count, carom.tap_touch_count)
	assert_eq(nono.tap_touch_window_sec, carom.tap_touch_window_sec)
	assert_false("nonograms" in GameRegistry.default_hub_order(),
		"Beta-gated Nonograms must not appear in default public hub order")

	# Verify Hub starts with both Carom and Nonograms hidden and reveals both together
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var was_setup := PlayerIdentity.is_setup_complete
	PlayerIdentity.is_setup_complete = true
	var hub := load(Scenes.GAME_PICKER).instantiate() as Control
	viewport.add_child(hub)
	await wait_process_frames(4)

	var carom_btn := hub._game_buttons["carom"] as Button
	var nono_btn := hub._game_buttons["nonograms"] as Button
	assert_false(carom_btn.visible)
	assert_false(nono_btn.visible)
	assert_false(AchievementCatalog.is_available("nonograms_first_win"))

	for i in 5:
		hub._handle_unlock_taps(float(i) * 0.12, false)
	await wait_process_frames(4)
	assert_true(carom_btn.visible, "Carom reveals on 5 rapid clicks")
	assert_true(nono_btn.visible, "Nonograms reveals alongside Carom on 5 rapid clicks")
	assert_true(AchievementCatalog.is_available("nonograms_first_win"))

	hub.queue_free()
	viewport.add_child(load(Scenes.GAME_PICKER).instantiate())
	PlayerIdentity.is_setup_complete = was_setup
	assert_false(AchievementCatalog.is_available("nonograms_first_win"), "Reveals expire on a fresh Hub visit")


func test_menu_launch_is_unranked_and_supports_all_sizes() -> void:
	var menu := load(Scenes.NONOGRAMS_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	await wait_process_frames(2)

	var choices := menu.get_node("%SizeButton") as MenuChoices
	assert_eq(Array(choices.labels), ["5×5", "7×7", "10×10"])
	assert_eq(Array(menu.config.option_values), [5, 7, 10])
	assert_true(menu.config.leaderboard_modes.is_empty(), "Beta Nonograms must be unranked")
	assert_false(menu.get_node("%LeaderboardButton").visible, "Unranked game hides Leaderboard button")
	assert_true(menu.get_node("%StatsButton").visible)
	assert_true(menu.get_node("%HelpButton").visible)

	choices.selected = 2
	var params: LaunchParams = menu._build_launch_params(menu._get_current_option_value())
	assert_eq(params.option_value, 10)

	var screen = _screen()
	screen.launch(params)
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	assert_eq(screen.logic.size, 10)
	assert_string_contains(screen.get_node("%Title").text, "10×10")


func test_drag_paint_mouse_touch_right_click_emulation_and_single_stroke_undo() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var screen := GAME.instantiate()
	screen._recorder = _replay
	screen._storage = _replay
	screen._suppress_auto_resume = true
	viewport.add_child(screen)

	var puzzle := NonogramsGenerator.fallback_puzzle(5)
	screen.logic = NonogramsLogic.new(5, puzzle["row_clues"], puzzle["col_clues"], puzzle["solution"])
	screen.begin_session({}, 42)
	await wait_process_frames(3)

	var board: NonogramsBoard = screen.board
	var logic: NonogramsLogic = screen.logic
	assert_gt(board.grid_rect().size.x, 0.0)

	# 1. Mouse drag-paint across cells (0,1) -> (3,1) in Fill mode: fills 4 cells as ONE undo stroke
	var p0 := _cell_center(board, 0, 1)
	var p3 := _cell_center(board, 3, 1)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = p0
	board._gui_input(down)
	assert_true(DragEffect._suppressed, "DragEffect must be suppressed during board drag")

	var move := InputEventMouseMotion.new()
	move.position = p3
	board._gui_input(move)

	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = p3
	board._gui_input(up)
	assert_false(DragEffect._suppressed, "DragEffect must be unsuppressed after drag release")

	for c in [0, 1, 2, 3]:
		assert_eq(logic.cells[5 + c], NonogramsLogic.FILLED, "Cell (%d,1) should be filled" % c)
	assert_eq(logic.history.undo_size(), 1, "4-cell drag must commit as 1 undo stroke")

	# 2. Right-click toggles Mark X directly without switching tool
	var rc_pos := _cell_center(board, 0, 0)
	var rdown := InputEventMouseButton.new()
	rdown.button_index = MOUSE_BUTTON_RIGHT
	rdown.pressed = true
	rdown.position = rc_pos
	board._gui_input(rdown)
	var rup := InputEventMouseButton.new()
	rup.button_index = MOUSE_BUTTON_RIGHT
	rup.pressed = false
	rup.position = rc_pos
	board._gui_input(rup)
	assert_eq(logic.cells[0], NonogramsLogic.MARKED_X)

	# 3. Touch drag in Mark X mode across row 1 marks blank (4,1) while protecting filled (3,1)
	screen.mark_button.button_pressed = true
	var tdown := InputEventScreenTouch.new()
	tdown.index = 0
	tdown.pressed = true
	tdown.position = _cell_center(board, 4, 1)
	board._gui_input(tdown)
	var tdrag := InputEventScreenDrag.new()
	tdrag.index = 0
	tdrag.position = _cell_center(board, 2, 1)
	board._gui_input(tdrag)
	var tup := InputEventScreenTouch.new()
	tup.index = 0
	tup.pressed = false
	tup.position = _cell_center(board, 2, 1)
	board._gui_input(tup)
	assert_eq(logic.cells[9], NonogramsLogic.MARKED_X, "Blank cell (4,1) marked X")
	assert_eq(logic.cells[8], NonogramsLogic.FILLED, "Already-filled (3,1) protected during blank->X sweep")

	# 4. Emulated mouse from touch must be ignored
	screen.fill_button.button_pressed = true
	var emu := InputEventMouseButton.new()
	emu.device = InputEvent.DEVICE_ID_EMULATION
	emu.button_index = MOUSE_BUTTON_LEFT
	emu.pressed = true
	emu.position = _cell_center(board, 4, 1)
	board._gui_input(emu)
	assert_eq(logic.cells[9], NonogramsLogic.MARKED_X, "Emulated mouse event must be ignored")

	# 5. Drag from filled cell (0,1) -> (3,1) erases cleanly
	down.position = p0
	board._gui_input(down)
	move.position = p3
	board._gui_input(move)
	up.position = p3
	board._gui_input(up)
	for c in [0, 1, 2, 3]:
		assert_eq(logic.cells[5 + c], NonogramsLogic.EMPTY, "Drag from filled must erase")

	# Undo restores the erased 4-cell stroke in one step
	screen.undo_button.pressed.emit()
	for c in [0, 1, 2, 3]:
		assert_eq(logic.cells[5 + c], NonogramsLogic.FILLED)


func test_pause_blocks_input_and_preserves_state() -> void:
	var screen = _screen()
	var puzzle := NonogramsGenerator.fallback_puzzle(5)
	screen.logic = NonogramsLogic.new(5, puzzle["row_clues"], puzzle["col_clues"], puzzle["solution"])
	screen.begin_session({}, 12)
	await wait_process_frames(2)

	screen.pause_button.pressed.emit()
	assert_true(screen.is_paused)
	assert_false(screen.board.visible)
	assert_true(screen.hint_button.disabled)
	assert_true(screen.undo_button.disabled)
	screen._on_hint()
	assert_eq(screen.logic.hints_used, 0, "Hint must not fire while paused")

	screen.pause_button.pressed.emit()
	assert_false(screen.is_paused)
	assert_true(screen.board.visible)
	assert_false(screen.hint_button.disabled)


func test_custom_dark_and_light_palette_switch_mid_game_updates_colors_and_keeps_state() -> void:
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	AppTheme.set_theme_mode("light")

	var screen = _screen()
	screen.start_new_game(5, 1)
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	screen.mark_button.button_pressed = true
	# Force a conflict on row 0 ([1, 1]) by filling 3 squares
	screen.logic.apply_stroke([0, 1, 2], NonogramsLogic.FILLED)
	screen._refresh_controls()
	assert_true(screen.logic.has_conflict)
	assert_string_contains(screen.status.text, "conflict")

	# Simulate Settings push (screen leaves tree, palette changes, screen returns)
	remove_child(screen)
	var dark_accent := Color(1.4, 1.1, 0.2)
	var dark_sec := Color(0.2, 1.4, 0.6)
	var dark_err := Color(1.0, 0.2, 0.3)
	var dark_idx := palette.add_custom_palette("NonoDark", Color("0c0820"), dark_accent, dark_sec, dark_err)
	palette.active_custom_palette_index = dark_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_true(AppTheme.uses_glow(), "Dark custom palette uses glow")
	assert_eq(screen.status.get_theme_color("font_color"), dark_err)
	assert_eq(screen.hint_button.get_theme_color("font_color"), dark_sec)
	assert_true(screen.mark_button.button_pressed, "Tool selection must survive theme switch")

	# Switch to a light custom palette (must disable glow and update colors)
	remove_child(screen)
	var light_accent := Color(0.08, 0.16, 0.48)
	var light_sec := Color(0.45, 0.12, 0.58)
	var light_err := Color(0.75, 0.08, 0.18)
	var light_idx := palette.add_custom_palette("NonoLight", Color("f7f8fb"), light_accent, light_sec, light_err)
	palette.active_custom_palette_index = light_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_false(AppTheme.uses_glow(), "Light custom palette must not enable bloom")
	assert_eq(screen.status.get_theme_color("font_color"), light_err)
	assert_eq(screen.hint_button.get_theme_color("font_color"), light_sec)
	assert_true(screen.mark_button.button_pressed)
	assert_true(screen.logic.has_conflict)
	assert_eq(screen.logic.picture.subject, "a heart")
	assert_eq(screen.board.accessibility_name, "", "Returning from Settings must not reveal the answer")

	palette.remove_custom_palette(light_idx)
	palette.remove_custom_palette(dark_idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)


func test_resume_unranked_win_stats_and_replay_stroke_playback_and_seek() -> void:
	var screen = _screen()
	screen.start_new_game(5, 0)
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	assert_eq(screen.random_seed, 0)
	assert_eq(screen.logic.reveal_message(), "", "The subject stays hidden until solved")
	var sol: PackedByteArray = screen.logic.solution.duplicate()
	var sol_fills: Array[int] = []
	for i in sol.size():
		if sol[i] == 1:
			sol_fills.append(i)
	assert_gt(sol_fills.size(), 2)

	# Paint a 2-cell stroke, apply a hint, then undo the hint
	screen.elapsed_time = 24.5
	screen._on_stroke_started(sol_fills[0], false)
	screen._on_stroke_continued(sol_fills[1])
	screen._on_stroke_ended()
	screen._on_hint()
	screen.undo_button.pressed.emit()

	var adapter := NonogramsSaveAdapter.new()
	var saved := adapter.restore_if_resumable()
	assert_false(saved.is_empty())

	# Verify show_saved_board displays in-progress cells on passive preview board
	var replay_adapter := NonogramsReplayAdapter.new()
	var preview := replay_adapter.setup_playback(saved) as NonogramsBoard
	add_child_autofree(preview)
	replay_adapter.show_saved_board(saved, preview)
	assert_eq(preview.accessibility_name, "")
	assert_eq(preview.logic.cells[sol_fills[0]], NonogramsLogic.FILLED)
	assert_eq(preview.logic.cells[sol_fills[1]], NonogramsLogic.FILLED)

	# Destroy screen and resume from save
	screen.queue_free()
	await wait_process_frames(1)
	screen = _screen()
	screen.resume_game(saved)
	assert_eq(screen.elapsed_time, 24.5)
	assert_eq(screen.logic.hints_used, 1)
	assert_eq(screen.logic.cells[sol_fills[0]], NonogramsLogic.FILLED)
	assert_eq(GameStatsManager.get_counter("nonograms", "started_s5"), 1)

	# Complete the puzzle via strokes & verify UNRANKED (no leaderboard_score_ready)
	watch_signals(GameEvents)
	screen.redo_button.pressed.emit()
	for idx in sol_fills:
		if screen.logic.cells[idx] != NonogramsLogic.FILLED and not screen.logic.is_completed:
			screen._on_stroke_started(idx, false)
			screen._on_stroke_ended()

	assert_true(screen.logic.is_completed)
	assert_eq(screen.board.accessibility_name, "You revealed a ghost!")
	assert_true(screen.continue_button.visible)
	assert_false(screen.get_node("%Tools").visible)
	assert_false(adapter.has_save(), "Win must clear save")
	assert_signal_not_emitted(GameEvents, "leaderboard_score_ready",
		"Beta-gated Nonograms must not submit leaderboard scores")
	assert_eq(GameStatsManager.get_counter("nonograms", "completed_s5"), 1)
	assert_eq(GameStatsManager.get_counter("nonograms", NonogramsPicture.win_counter(5, 0)), 1)
	assert_eq(GameStatsManager.get_counter("nonograms", "best_s5"), 24500)
	assert_eq(GameStatsManager.get_counter("nonograms", "unassisted_wins"), 0)

	# Verify full replay playback AND backward seeking via reset_to_state
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	assert_false(replay.is_empty())
	var initial := replay_adapter.get_initial_state(replay)
	var visual := replay_adapter.setup_playback(initial) as NonogramsBoard
	add_child_autofree(visual)
	replay_adapter.reset_to_state(initial, visual)
	assert_eq(visual.logic.filled_count, 0)
	for frame in replay["frames"]:
		replay_adapter.apply_frame(frame, visual, true)
	assert_eq(visual.logic.cells, screen.logic.cells)
	assert_true(visual.logic.is_completed)
	assert_eq(visual.accessibility_name, "You revealed a ghost!")

	# Seek backward to frame 0 (first 2-cell stroke)
	replay_adapter.reset_to_state(initial, visual)
	assert_eq(visual.logic.filled_count, 0)
	assert_eq(visual.accessibility_name, "")
	replay_adapter.apply_frame(replay["frames"][0], visual, false)
	assert_eq(visual.logic.cells[sol_fills[0]], NonogramsLogic.FILLED)
	assert_eq(visual.logic.cells[sol_fills[1]], NonogramsLogic.FILLED)

	await wait_seconds(0.6)
	assert_true(screen.find_children("*", "AcceptDialog", true, false).is_empty(),
		"Keep the full picture visible until the player continues")
	screen.continue_button.pressed.emit()
	var dialogs := screen.find_children("*", "AcceptDialog", true, false)
	assert_eq(dialogs.size(), 1)
	if not dialogs.is_empty():
		assert_eq(dialogs[0].title, "You revealed a ghost!")
		var artwork := dialogs[0].find_child("RevealedArtwork", true, false)
		assert_not_null(artwork, "Win dialog must display the clean revealed mini-artwork")
		assert_eq(artwork.accessibility_name, "You revealed a ghost!")
		dialogs[0].canceled.emit()
		await wait_process_frames(2)
		assert_false(screen.continue_button.disabled)


func test_picture_reveal_fades_board_and_respects_reduce_motion() -> void:
	var orig_reduce := PlatformSettings.reduce_motion
	var puzzle := NonogramsGenerator.fallback_puzzle(5)
	var sol: PackedByteArray = puzzle["solution"]

	# 1. With reduce_motion enabled, win triggers an instant clean reveal (progress = 1.0, tray faded out).
	PlatformSettings.set_reduce_motion(true)
	var screen = _screen()
	screen.logic = NonogramsLogic.new(5, puzzle["row_clues"], puzzle["col_clues"], sol)
	screen.begin_session({}, 55)
	await wait_process_frames(2)
	assert_eq(screen.board.get_reveal_progress(), 0.0)
	assert_almost_eq(screen.board._tray.modulate.a, 1.0, 0.01)

	# Mark an empty cell with X and fill every solution cell via real strokes so replay records all moves.
	var first_empty := -1
	var sol_fills: Array[int] = []
	for i in sol.size():
		if sol[i] == 0 and first_empty < 0:
			first_empty = i
		elif sol[i] == 1:
			sol_fills.append(i)
	if first_empty >= 0:
		screen._on_stroke_started(first_empty, true)
		screen._on_stroke_ended()
	for idx in sol_fills:
		if not screen.logic.is_completed:
			screen._on_stroke_started(idx, false)
			screen._on_stroke_ended()

	assert_true(screen.logic.is_completed)
	assert_eq(screen.board.accessibility_name, "Picture complete!", "Legacy games have no guessed subject")
	assert_eq(screen.board.get_reveal_progress(), 1.0,
		"reduce_motion must snap picture reveal straight to 1.0")
	assert_true(screen.board.is_picture_revealed())
	assert_almost_eq(screen.board._tray.modulate.a, 0.0, 0.01,
		"Glass tile gridlines must fade out completely on reveal")

	# Reset restores gameplay board chrome cleanly.
	screen.board.reset_picture_reveal()
	assert_eq(screen.board.get_reveal_progress(), 0.0)
	assert_almost_eq(screen.board._tray.modulate.a, 1.0, 0.01)

	# 2. With reduce_motion disabled, reveal starts smoothly (< 1.0) and finishes to 1.0.
	PlatformSettings.set_reduce_motion(false)
	screen.board.start_picture_reveal(true)
	assert_lt(screen.board.get_reveal_progress(), 1.0,
		"Animated picture reveal should tween smoothly rather than snapping immediately")
	await wait_seconds(0.55)
	assert_true(screen.board.is_picture_revealed(),
		"Animated picture reveal must complete to 1.0")
	assert_almost_eq(screen.board._tray.modulate.a, 0.0, 0.01)

	# 3. Replay adapter reveals on final frame and resets on backward seek.
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	var replay_adapter := NonogramsReplayAdapter.new()
	var initial := replay_adapter.get_initial_state(replay)
	var visual := replay_adapter.setup_playback(initial) as NonogramsBoard
	add_child_autofree(visual)
	replay_adapter.reset_to_state(initial, visual)
	assert_eq(visual.get_reveal_progress(), 0.0)
	for frame in replay["frames"]:
		replay_adapter.apply_frame(frame, visual, true)
	assert_true(visual.is_picture_revealed(), "Replay reaching completion should showcase picture reveal")
	replay_adapter.reset_to_state(initial, visual)
	assert_eq(visual.get_reveal_progress(), 0.0, "Backward seek must restore gameplay gridlines & clues")

	PlatformSettings.set_reduce_motion(orig_reduce)


func test_nonograms_prefetch_warms_by_size_and_bypasses_explicit_seed() -> void:
	# Menu warms prefetch for selected size.
	var menu := load(Scenes.NONOGRAMS_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	await wait_process_frames(2)
	var key5 := PuzzlePrefetchCache.make_key("nonograms", 5)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key5), 4.0)
	assert_true(PuzzlePrefetchCache.has_ready(key5), "NonogramsMenu must warm prefetch cache for active size")
	menu.queue_free()
	await wait_process_frames(1)

	# Seed a deterministic cache entry and verify explicit seed bypasses it while normal launch consumes it.
	PuzzlePrefetchCache.clear()
	var fallback := NonogramsGenerator.fallback_puzzle(5)
	PuzzlePrefetchCache.prefetch(key5, 4242, func(_c: Callable) -> Dictionary: return fallback)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key5), 3.0)

	var seeded = _screen()
	seeded.start_new_game(5, 77)
	await wait_until(func() -> bool: return seeded._is_initialized(), 4.0)
	assert_eq(seeded.random_seed, 77, "Explicit seed must bypass prefetch cache")
	assert_true(PuzzlePrefetchCache.has_ready(key5), "Explicit seed must not consume cached puzzle")
	seeded.queue_free()
	await wait_process_frames(1)

	var params := LaunchParams.new()
	params.option_value = 5
	var screen = _screen()
	screen.launch(params)
	assert_true(screen._is_initialized(), "Launch without explicit seed must consume prefetched Nonograms puzzle")
	assert_eq(screen.random_seed, 4242)


func test_menu_and_play_again_use_persistent_picture_wins_after_history_expires() -> void:
	var n := 7
	var last_id := NonogramsPicture.count(n) - 1
	for id in last_id:
		GameStatsManager.increment_counter("nonograms", NonogramsPicture.win_counter(n, id))
	var menu := load(Scenes.NONOGRAMS_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	var choices := menu.get_node("%SizeButton") as MenuChoices
	choices.selected = 1
	menu._warm_prefetch()
	var key := PuzzlePrefetchCache.make_key("nonograms", n)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 4.0)
	var screen = _screen()
	screen.start_new_game(n)
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	assert_eq(screen.logic.picture.id, last_id)
	for i in n * n:
		if screen.logic.solution[i] == 1:
			screen._on_stroke_started(i, false)
			screen._on_stroke_ended()
	assert_true(screen.logic.is_completed)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 4.0)
	var next := PuzzlePrefetchCache.take(key)
	assert_false(next.is_empty())
	if not next.is_empty():
		assert_ne(next.result.picture.id, last_id, "The new round should not open with the previous picture")


func test_solving_a_shared_picture_does_not_advance_the_regular_rotation() -> void:
	GameRegistry.reveal_for_visit(GameRegistry.get_entry("nonograms"))
	var screen = _screen()
	var code := PuzzleCode.parse("NONOGRAMS-10P-47")
	screen.launch_practice(code, Scenes.GAME_PICKER)
	GameRegistry.begin_hub_visit()
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	for i in screen.logic.target_filled_count:
		screen._on_hint()
	assert_eq(screen.logic.reveal_message(), "You revealed a snow globe!")
	assert_true(GameStatsManager.get_counters("nonograms").is_empty())
	assert_true(GameStatsManager.get_history("nonograms").is_empty())
