extends GutTest

const GAME := preload("res://scenes/harbor_game.tscn")
const MENU := preload("res://scenes/harbor_menu.tscn")
const Doubles := preload("res://test/test_game_screen.gd")
const ROOT := "user://test_harbor/"

var _replay: Node
var _save_path: String
var _settings_path: String
var _stats_path: String
var _submission: bool
var _original_counts: bool


func before_each() -> void:
	_save_path = GameSaveManager.save_path
	_settings_path = PlatformSettings.save_path
	_stats_path = GameStatsManager.save_path
	_submission = PlayerIdentity.leaderboard_data_enabled
	_original_counts = GameRulesRegistry.get_rule("harbor", "show_counts", false)
	PlayerIdentity.leaderboard_data_enabled = false
	GameSaveManager.save_path = ROOT + "saves.cfg"
	GameStatsManager.save_path = ROOT + "stats.cfg"
	PlatformSettings.save_path = ROOT + "settings.cfg"
	_replay = preload("res://scripts/autoload/replay_system.gd").new()
	_replay.active_replay_path = ROOT + "active.json"
	_replay.replays_dir = ROOT
	_replay.index_path = ROOT + "index.json"
	_replay.legacy_replays_path = ROOT + "legacy.json"
	add_child_autofree(_replay)
	GameStatsManager.clear_all()


func after_each() -> void:
	PuzzlePrefetchCache.clear()
	GameRulesRegistry.set_rule("harbor", "show_counts", _original_counts)
	PlayerIdentity.leaderboard_data_enabled = _submission
	GameSaveManager.save_path = _save_path
	PlatformSettings.save_path = _settings_path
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
	screen._achievements = Doubles.MockAchievements.new()
	screen._sound = Doubles.MockSound.new()
	screen._haptic = Doubles.MockHaptic.new()
	viewport.add_child(screen)
	return screen


func _click(ctrl: Control, position: Vector2, right := false) -> void:
	var point := ctrl.get_global_transform() * position
	var viewport := ctrl.get_viewport()
	if right:
		viewport.push_input(GutInputFactory.mouse_right_button_down(point), true)
		viewport.push_input(GutInputFactory.mouse_right_button_up(point), true)
	else:
		viewport.push_input(GutInputFactory.mouse_left_button_down(point), true)
		viewport.push_input(GutInputFactory.mouse_left_button_up(point), true)


func _solve(screen: GameScreen) -> void:
	var model: HarborLogic = screen.get_node("%HarborBoard").logic
	for i in model.cells.size():
		if model.puzzle.has_ship(i) and model.cells[i] != HarborLogic.SHIP:
			screen.get_node("%HarborBoard").cell_tapped.emit(i, false)


func test_chart_wakes_overlap_and_line_fill_can_be_undone_before_they_settle() -> void:
	var screen = _screen()
	screen.resume_game(HarborLogic.new(HarborGenerator.example(5)).serialize())
	var board: HarborBoard = screen.board
	var was_reduced := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	board.cell_tapped.emit(2, false)
	board._motion._tweens[2].custom_step(0.04)
	var first := board._motion.progress(2)
	board.cell_tapped.emit(3, false)
	assert_eq(board._motion.progress(2), first)
	assert_lt(board._motion.progress(-1), 1.0, "Completing row 1 draws its check")
	board.line_tapped.emit(1)
	for i in range(5, 10):
		assert_eq(board.logic.cells[i], HarborLogic.WATER)
		assert_lt(board._motion.progress(i), 1.0)
	screen._on_undo()
	await wait_until(func() -> bool: return board._motion._tweens.is_empty(), 1.0)
	assert_true(board._motion._tweens.is_empty())
	assert_eq(board.logic.cells.count(HarborLogic.WATER), 2)
	assert_false(board.is_processing())
	PlatformSettings.reduce_motion = was_reduced


func test_menu_remembers_challenge_but_practice_leaves_preferences_progress_and_rank_untouched() -> void:
	var menu := MENU.instantiate() as GameMenu
	add_child_autofree(menu)
	assert_eq(menu._get_current_option_value(), 5)
	menu.get_node("%SizeButton").get_child(1).pressed.emit()
	var reopened := MENU.instantiate() as GameMenu
	add_child_autofree(reopened)
	assert_eq(reopened._get_current_option_value(), 7)
	var entries := reopened._get_leaderboard_entries()
	assert_eq(entries.modes[entries.selected_index], "7")
	var regular = _screen()
	regular.launch(reopened._build_launch_params(reopened._get_current_option_value()))
	await wait_until(regular._is_initialized, 5.0)
	assert_eq(regular.logic.puzzle.size, 7)
	var adapter := HarborSaveAdapter.new()
	var original := adapter.restore_if_resumable()
	assert_eq(regular.puzzle_code().text(), "HARBOR-7C-%d" % original.random_seed)
	regular.queue_free()
	await wait_process_frames(2)
	var code := PuzzleCode.parse("HARBOR-5C-42")
	var screen = _screen()
	screen.launch_practice(code, Scenes.GAME_PICKER)
	await wait_until(screen._is_initialized, 5.0)
	assert_eq(screen.logic.puzzle.serialize(), HarborGenerator.generate(5, 42).serialize())
	assert_eq(PuzzleCode.from_state("harbor", screen._serialize_state()).text(), "HARBOR-5C-42")
	assert_null(PuzzleCode.parse("HARBOR-6C-42"))
	assert_null(PuzzleCode.parse("HARBOR-7W-42"))
	watch_signals(GameEvents)
	_solve(screen)
	assert_true(screen.logic.is_completed)
	assert_signal_not_emitted(GameEvents, "leaderboard_score_ready")
	assert_signal_not_emitted(GameEvents, "move_made")
	assert_eq(_replay._active_replay.frames.size(), 0)
	assert_true(_replay.is_recording(original.replay_id))
	assert_eq(adapter.restore_if_resumable(), original)
	assert_eq(PlatformSettings.get_section_value("last_mode", "harbor", -1), 1)
	assert_eq(GameStatsManager.get_counter("harbor", "games_won"), 0)
	assert_eq(screen._achievements.calls, [])


func test_taps_water_shortcut_fill_pause_hints_and_audio() -> void:
	var screen = _screen()
	screen.resume_game(HarborLogic.new(HarborGenerator.example(5)).serialize())
	await wait_process_frames(3)
	var board: HarborBoard = screen.board
	var model := board.logic
	_click(board, board.cell_rect(1).get_center())
	_click(board, board.line_rect(0).get_center())
	assert_false(screen.is_timer_started())
	assert_eq(screen._sound.calls.back(), "play_error")
	_click(board, board.cell_rect(2).get_center())
	assert_eq(screen._sound.calls.back(), "play_cue:wood")
	assert_true(screen.is_timer_started())
	_click(board, board.cell_rect(3).get_center(), true)
	assert_eq(model.cells[3], HarborLogic.WATER)
	assert_eq(screen._sound.calls.back(), "play_cue:water")
	assert_true(screen.ship_button.button_pressed)
	screen._on_hint()
	assert_eq(screen._sound.calls.back(), "play_cue:hint")
	assert_true(screen.water_button.button_pressed)
	assert_eq(board.hint, 3)
	assert_eq(model.cells[3], HarborLogic.WATER)
	_click(board, board.cell_rect(3).get_center())
	assert_eq(screen._sound.calls.back(), "play_erase")
	screen._on_hint()
	assert_true(screen.ship_button.button_pressed)
	assert_eq(board.hint, 3)
	_click(board, board.cell_rect(3).get_center())
	_click(board, board.line_rect(1).get_center())
	assert_eq(model.cells.count(HarborLogic.WATER), 7)
	screen._on_undo()
	assert_eq(model.cells.count(HarborLogic.WATER), 2)
	screen._on_pause()
	screen._on_redo()
	screen._on_hint()
	assert_eq(model.hints_used, 2)
	assert_eq(model.cells.count(HarborLogic.WATER), 2)
	screen._on_pause()
	screen._on_redo()
	assert_eq(model.cells.count(HarborLogic.WATER), 7)
	_click(board, board.cell_rect(5).get_center())
	assert_eq(screen._sound.calls.back(), "play_error")
	assert_true(screen.get_node("%Status").text.contains("corners"))
	assert_eq(model.conflicts[5], 1)


func test_keyboard_focus_describes_bows_and_reaches_line_controls() -> void:
	var screen = _screen()
	screen.resume_game(HarborLogic.new(HarborGenerator.example(5)).serialize())
	var board: HarborBoard = screen.board
	board.grab_focus()
	await wait_process_frames(3)
	assert_string_contains(board.accessibility_name, "Row 1, column 1")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_RIGHT
	board.get_viewport().push_input(key, true)
	await wait_process_frames(2)
	assert_string_contains(board.accessibility_name, "bow pointing right, locked")
	for code in [KEY_RIGHT, KEY_SPACE, KEY_W, KEY_W, KEY_LEFT, KEY_LEFT, KEY_LEFT, KEY_DOWN]:
		key.keycode = code
		board.get_viewport().push_input(key, true)
	await wait_process_frames(2)
	assert_eq(board.logic.cells[2], HarborLogic.EMPTY)
	assert_string_contains(board.accessibility_name, "Row 2: 0 of 0")
	assert_string_contains(board.accessibility_name, "Press Space")
	key.keycode = KEY_ENTER
	board.get_viewport().push_input(key, true)
	assert_eq(board.logic.cells.count(HarborLogic.WATER), 7)
	assert_false(board.accessibility_name.contains("Press Space"))
	screen._on_undo()
	assert_string_contains(board.accessibility_name, "Press Space")


func test_fleet_is_manual_and_saves_each_duplicate_without_starting_play() -> void:
	var screen = _screen()
	screen._on_generated(HarborGenerator.example(7))
	await wait_process_frames(3)
	var fleet: HarborFleet = screen.fleet
	var first := fleet.get_child(2) as Button
	var second := fleet.get_child(3) as Button
	var single := fleet.get_child(7) as Button
	assert_string_contains(first.accessibility_name, "2-square ship, 1 of 2")
	assert_string_contains(second.accessibility_name, "2-square ship, 2 of 2")
	assert_string_contains(single.accessibility_name, "1-square ship, 4 of 4")
	var board_state: Dictionary = screen.logic.serialize()
	watch_signals(GameEvents)
	_click(first, first.size * 0.5)
	_click(single, single.size * 0.5)
	assert_true(first.button_pressed)
	assert_false(second.button_pressed)
	assert_string_contains(first.accessibility_description, "Crossed off")
	second.grab_focus()
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	for pressed in [true, false]:
		key.pressed = pressed
		screen.get_viewport().push_input(key, true)
	_click(first, first.size * 0.5)
	assert_false(first.button_pressed)
	assert_true(second.button_pressed)
	assert_true(single.button_pressed)
	var saved := HarborSaveAdapter.new().restore_if_resumable()
	screen.queue_free()
	await wait_process_frames(2)
	screen = _screen()
	screen.resume_game(saved)
	await wait_process_frames(3)
	fleet = screen.fleet
	for button: Button in fleet.get_children():
		assert_eq(button.button_pressed, button.get_index() in [3, 7])
		if not button.button_pressed:
			_click(button, button.size * 0.5)
	assert_false(screen.logic.is_completed)
	assert_false(screen.is_timer_started())
	assert_eq(screen.logic.serialize(), board_state)
	assert_signal_not_emitted(GameEvents, "move_made")
	assert_eq(_replay._active_replay.frames.size(), 0)
	screen._on_pause()
	first = fleet.get_child(0)
	_click(first, first.size * 0.5)
	assert_true(first.button_pressed)
	screen._on_pause()
	screen._on_generated(HarborGenerator.example(5))
	assert_eq(fleet.get_child_count(), 4)
	assert_eq(fleet.marks(), 0)


func test_preview_resume_undo_and_replay_seek_preserve_whole_line_moves() -> void:
	var screen = _screen()
	screen._on_generated(HarborGenerator.example(5))
	screen.set_process(false)
	await wait_process_frames(3)
	var single := screen.fleet.get_child(2) as Button
	_click(single, single.size * 0.5)
	screen.elapsed_time = 24.75
	screen._on_line(1)
	screen._on_cell(2, false)
	screen._on_undo()
	screen._on_redo()
	screen.water_button.button_pressed = true
	screen._on_tool()
	var adapter := HarborSaveAdapter.new()
	var saved := adapter.restore_if_resumable()
	assert_eq(GameSaveManager.get_last_played(), "harbor")
	assert_eq(saved.size, 5)
	var menu := MENU.instantiate()
	add_child_autofree(menu)
	var preview := menu.get_node("%Preview").get_child(0).get_child(0) as HarborBoard
	assert_eq(preview.logic.cells, screen.logic.cells)
	assert_eq(preview.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	screen.queue_free()
	await wait_process_frames(2)
	screen = _screen()
	screen.set_process(false)
	screen.resume_game(saved)
	assert_true(screen.fleet.get_child(2).button_pressed)
	assert_false(screen.fleet.get_child(3).button_pressed)
	assert_true(screen.water_button.button_pressed)
	assert_eq(screen.elapsed_time, 24.75)
	assert_eq(screen.logic.cells, preview.logic.cells)
	screen.ship_button.button_pressed = true
	watch_signals(GameEvents)
	_solve(screen)
	screen._on_undo()
	assert_true(screen.logic.is_completed)
	assert_true(screen.fleet.get_child(0).disabled)
	assert_false(screen.fleet.get_child(0).button_pressed)
	assert_eq(screen._sound.calls.back(), "play_win")
	assert_false(adapter.has_save())
	assert_eq(GameSaveManager.get_last_played(), "")
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["harbor", "5", 24.75, screen.puzzle_code().text()])
	assert_signal_emit_count(GameEvents, "game_ended", 1)
	assert_eq(GameStatsManager.get_counter("harbor", "started_s5"), 1)
	assert_eq(GameStatsManager.get_counter("harbor", "completed_s5"), 1)
	assert_eq(GameStatsManager.get_counter("harbor", "best_s5"), 24750)
	assert_eq(GameStatsManager.get_counter("harbor", "unassisted_wins"), 1)
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	assert_eq(ReplayUI.details(replay), "Starter · 5×5")
	var player := HarborReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as HarborBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	assert_eq(replay.frames.size(), 9)
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_eq(visual.logic.cells, screen.logic.cells)
	assert_true(visual.logic.is_completed)
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.ship_count, 1)
	player.apply_frame(replay.frames[0], visual)
	assert_eq(visual.logic.cells.count(HarborLogic.WATER), 7)
	assert_false(player.should_include_frame({"input_event": {"type": "harbor_fill", "payload": {"line": -1}}}))


func test_large_sizes_keep_menu_code_and_leaderboard_identity(n = use_parameters([9, 10])) -> void:
	var menu := MENU.instantiate() as GameMenu
	add_child_autofree(menu)
	menu.get_node("%SizeButton").get_child(2 if n == 9 else 3).pressed.emit()
	var reopened := MENU.instantiate() as GameMenu
	add_child_autofree(reopened)
	var entries := reopened._get_leaderboard_entries()
	assert_eq(entries.modes[entries.selected_index], str(n))
	assert_eq(reopened._get_prefetch_spec().key, PuzzlePrefetchCache.make_key("harbor", n))
	var screen = _screen()
	screen.launch(reopened._build_launch_params(reopened._get_current_option_value()))
	await wait_until(screen._is_initialized, 5.0)
	assert_eq(screen.logic.puzzle.size, n)
	var saved := HarborSaveAdapter.new().restore_if_resumable()
	var code := PuzzleCode.parse("HARBOR-%dC-%d" % [n, saved.random_seed])
	assert_not_null(code)
	if not code:
		return
	var practice = _screen()
	practice.launch_practice(code, Scenes.HARBOR_MENU)
	await wait_until(practice._is_initialized, 5.0)
	assert_eq(practice.logic.puzzle.serialize(), screen.logic.puzzle.serialize())
	assert_eq(GameStatsManager.get_counter("harbor", "started_s%d" % n), 1)


func test_last_cell_and_column_survive_touch_resume_and_replay(n = use_parameters([9, 10])) -> void:
	var screen = _screen()
	screen._on_generated(HarborGenerator.example(n))
	await wait_process_frames(3)
	var board: HarborBoard = screen.board
	var last: int = n * n - 1
	var touch := InputEventScreenTouch.new()
	touch.position = board.get_global_transform() * board.cell_rect(last).get_center()
	for pressed in [true, false]:
		touch.pressed = pressed
		board.get_viewport().push_input(touch, true)
	assert_eq(board.logic.cells[last], HarborLogic.SHIP)
	for i in range(n - 1, last, n):
		if board.logic.puzzle.has_ship(i) and not board.logic.fixed(i):
			_click(board, board.cell_rect(i).get_center())
	var line: int = 2 * n - 1
	assert_true(board.logic.can_fill_line(line))
	_click(board, board.line_rect(line).get_center())
	var ship := screen.fleet.get_child(-1) as Button
	_click(ship, ship.size * 0.5)
	var saved := HarborSaveAdapter.new().restore_if_resumable()
	var before := board.logic.cells.duplicate()
	screen.queue_free()
	await wait_process_frames(2)
	screen = _screen()
	screen.resume_game(saved)
	assert_true(screen.fleet.get_child(-1).button_pressed)
	assert_eq(screen.logic.cells, before)
	screen._on_undo()
	assert_true(screen.logic.can_fill_line(line))
	screen._on_redo()
	_solve(screen)
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	assert_eq(ReplayUI.details(replay), "Hard · 9×9" if n == 9 else "Expert · 10×10")
	var adapter := HarborReplayAdapter.new()
	var initial := adapter.get_initial_state(replay)
	var visual := adapter.setup_playback(initial) as HarborBoard
	add_child_autofree(visual)
	adapter.reset_to_state(initial, visual)
	for frame in replay.frames:
		assert_true(adapter.should_include_frame(frame))
		adapter.apply_frame(frame, visual, true)
	assert_eq(visual.logic.cells, screen.logic.cells)
	assert_true(visual.logic.is_completed)
	adapter.reset_to_state(initial, visual)
	assert_eq(visual.logic.cells[last], HarborLogic.EMPTY)
	assert_false(adapter.should_include_frame({"input_event": {"type": "harbor_fill", "payload": {"line": line + 1}}}))


func test_code_zero_hinted_win_and_return_from_settings(n = use_parameters([7, 9, 10])) -> void:
	var screen = _screen()
	screen.start_new_game(n, 0)
	await wait_until(screen._is_initialized, 5.0)
	screen.set_process(false)
	var viewport: SubViewport = screen.get_viewport()
	var board: HarborBoard = screen.board
	var model := board.logic
	assert_eq(screen.puzzle_code().text(), "HARBOR-%dC-0" % n)
	var i := model.hint_cell()
	screen._on_cell(i, true)
	screen._on_hint()
	var ship := screen.fleet.get_child(1) as Button
	var hint_count := model.hints_used
	_click(ship, ship.size * 0.5)
	assert_true(ship.button_pressed)
	assert_eq(model.hints_used, hint_count)
	var before := model.cells.duplicate()
	var palette := AppTheme.palette
	var mode := palette.get_mode()
	var old_index := palette.active_custom_palette_index
	var timer := PlatformSettings.show_timer
	for bg in [Color.WHITE, Color.BLACK]:
		viewport.remove_child(screen)
		PlatformSettings.show_timer = false
		GameRulesRegistry.set_rule("harbor", "show_counts", true)
		var hint := Color.PURPLE if bg == Color.WHITE else Color.CYAN
		var index := palette.add_custom_palette("Port", bg, Color.BLUE, hint, Color.RED)
		palette.active_custom_palette_index = index
		AppTheme.set_theme_mode("custom")
		viewport.add_child(screen)
		await wait_process_frames(2)
		assert_eq(board.logic.cells, before)
		assert_eq(board.hint, i)
		assert_true(ship.button_pressed)
		assert_true(board.show_counts)
		assert_true(screen.water_button.button_pressed)
		assert_false(screen.timer_label.visible)
		assert_eq(screen.get_node("%Status").get_theme_color("font_color"), hint)
		palette.remove_custom_palette(index)
	PlatformSettings.show_timer = timer
	palette.active_custom_palette_index = old_index
	AppTheme.set_theme_mode(mode)
	for size: Vector2i in [Vector2i(320, 568), Vector2i(390, 844), Vector2i(1280, 844)]:
		viewport.size = size
		await wait_process_frames(3)
		var bounds := Rect2(Vector2.ZERO, size)
		assert_true(bounds.encloses(board.get_global_rect()))
		assert_true(bounds.encloses(screen.get_node("%Deck").get_global_rect()))
		assert_gt(board.grid_rect().size.x, 190.0)
		if size.y >= 844:
			assert_gte(board.cell_rect(n * n - 1).size.x, 30.0)
		for button: Button in screen.fleet.get_children():
			var rect := button.get_global_rect()
			assert_true(bounds.encloses(rect), "%s at %s" % [rect, size])
			assert_false(board.get_global_rect().intersects(rect))
			assert_gte(rect.size.x, 44.0)
			assert_gte(rect.size.y, 32.0 if size.y == 568 else 44.0)
	screen._on_cell(i, false)
	screen.ship_button.button_pressed = true
	screen.elapsed_time = 60.0
	watch_signals(GameEvents)
	_solve(screen)
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["harbor", str(n), 60.0, "HARBOR-%dC-0" % n])
	assert_eq(GameStatsManager.get_counter("harbor", "completed_s%d" % n), 1)
	assert_eq(GameStatsManager.get_counter("harbor", "unassisted_wins"), 0)
