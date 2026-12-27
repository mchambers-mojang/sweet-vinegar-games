extends GutTest

const GAME := preload("res://scenes/crosslights_game.tscn")
const MENU := preload("res://scenes/crosslights_menu.tscn")
const Doubles := preload("res://test/test_game_screen.gd")
const ReplayStore := preload("res://scripts/autoload/replay_system.gd")
const Achievements := preload("res://scripts/autoload/achievement_engine.gd")
const ROOT := "user://test_crosslights/"

var _replays: ReplayStore
var _achievements: Achievements
var _save_path: String
var _settings_path: String
var _stats_path: String
var _submission: bool


class SilentPresenter extends UnlockPresenter:
	func present_unlock(_definition: Dictionary) -> void:
		pass


func before_each() -> void:
	_save_path = GameSaveManager.save_path
	_settings_path = PlatformSettings.save_path
	_stats_path = GameStatsManager.save_path
	_submission = PlayerIdentity.leaderboard_data_enabled
	PlayerIdentity.leaderboard_data_enabled = false
	GameSaveManager.save_path = ROOT + "saves.cfg"
	GameStatsManager.save_path = ROOT + "stats.cfg"
	PlatformSettings.save_path = ROOT + "settings.cfg"
	_replays = ReplayStore.new()
	_replays.active_replay_path = ROOT + "active.json"
	_replays.replays_dir = ROOT
	_replays.index_path = ROOT + "index.json"
	_replays.legacy_replays_path = ROOT + "legacy.json"
	add_child_autofree(_replays)
	GameStatsManager.clear_all()
	_achievements = Achievements.new()
	_achievements.save_path = ROOT + "achievements.cfg"
	var presenter := SilentPresenter.new()
	presenter.name = "UnlockPresenter"
	_achievements.add_child(presenter)
	add_child_autofree(_achievements)


func after_each() -> void:
	PuzzlePrefetchCache.clear()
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


func _screen() -> DeductionGameScreen:
	return _game_screen(GAME) as DeductionGameScreen


func _game_screen(scene: PackedScene) -> GameScreen:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	viewport.notify_mouse_entered()
	var screen := scene.instantiate() as GameScreen
	screen._recorder = _replays
	screen._storage = _replays
	screen._achievements = _achievements
	screen._sound = Doubles.MockSound.new()
	screen._haptic = Doubles.MockHaptic.new()
	viewport.add_child(screen)
	screen.set_process(false)
	return screen


func test_back_and_a_harbor_detour_keep_the_whole_crosslights_replay() -> void:
	var first := _screen()
	first.start_new_game(0, 0)
	await wait_until(first._is_initialized, 5.0)
	var original_id := first.replay_id
	first.elapsed_time = 1.25
	first.board.move_requested.emit(7, CrosslightsLogic.SLASH)
	first.get_node("%BackButton").pressed.emit()
	SceneTransition.cancel_transition()
	assert_true(_replays.is_recording(original_id))
	first.queue_free()

	var harbor := _game_screen(preload("res://scenes/harbor_game.tscn"))
	harbor.resume_game(HarborLogic.new(HarborGenerator.example(5)).serialize())
	harbor.get_node("%HarborBoard").cell_tapped.emit(2, false)
	harbor.get_node("%BackButton").pressed.emit()
	SceneTransition.cancel_transition()
	assert_true(_replays.is_recording(harbor.replay_id))
	harbor.queue_free()
	await wait_process_frames(2)

	var resumed := _screen()
	var saved := CrosslightsSaveAdapter.new().restore_if_resumable()
	assert_eq(saved.replay_id, original_id)
	resumed.resume_game(saved)
	assert_eq(resumed.replay_id, original_id)
	assert_eq(resumed.logic.values[7], CrosslightsLogic.SLASH)
	resumed.elapsed_time = 3.5
	resumed.board.move_requested.emit(7, CrosslightsLogic.BACKSLASH)
	resumed.board.move_requested.emit(10, CrosslightsLogic.SLASH)
	assert_true(resumed.logic.is_completed)
	var replay := _replays.get_replay_by_id(resumed.replay_id)
	assert_eq(int(replay.header.initial_state.cursor), 0)
	assert_eq(replay.frames.map(func(f): return int(f.input_event.payload.index)), [7, 7, 10])
	assert_eq(replay.frames.map(func(f): return int(f.tick)), [1250, 3500, 3500])
	assert_eq(replay.frames.map(func(f): return int(f.seq)), [0, 1, 2])
	assert_eq(_replays.get_recent_replays().size(), 1)


func test_resuming_an_older_save_discards_only_moves_after_its_replay_position() -> void:
	var first := _screen()
	first.start_new_game(0, 0)
	await wait_until(first._is_initialized, 5.0)
	first.board.move_requested.emit(7, CrosslightsLogic.SLASH)
	var backup := CrosslightsSaveAdapter.new().restore_if_resumable()
	first.board.move_requested.emit(8, CrosslightsLogic.SLASH)
	first.queue_free()
	await wait_process_frames(1)

	var resumed := _screen()
	resumed.resume_game(backup)
	resumed.board.move_requested.emit(7, CrosslightsLogic.BACKSLASH)
	resumed.board.move_requested.emit(10, CrosslightsLogic.SLASH)
	var replay := _replays.get_replay_by_id(backup.replay_id)
	assert_eq(replay.frames.map(func(f): return int(f.input_event.payload.index)), [7, 7, 10])
	assert_eq(replay.frames.map(func(f): return int(f.seq)), [0, 1, 2])


func _click(board: CrosslightsBoard, cell: int, reverse := false) -> void:
	var point := board.get_global_transform() * board.cell_rect(cell).get_center()
	var viewport := board.get_viewport()
	if reverse:
		viewport.push_input(GutInputFactory.mouse_right_button_down(point), true)
		viewport.push_input(GutInputFactory.mouse_right_button_up(point), true)
	else:
		viewport.push_input(GutInputFactory.mouse_left_button_down(point), true)
		viewport.push_input(GutInputFactory.mouse_left_button_up(point), true)


func test_menu_launch_and_practice_do_not_replace_each_others_sessions() -> void:
	assert_eq(GameRegistry.hub_order().count("crosslights"), 1)
	GameRegistry.save_hub_order(["sudoku", "bridges"])
	assert_eq(GameRegistry.hub_order().count("crosslights"), 1)
	var menu := MENU.instantiate() as GameMenu
	add_child_autofree(menu)
	var regular := _screen()
	for tier in 3:
		menu.get_node("%TierButton").get_child(tier).pressed.emit()
		var entries := menu._get_leaderboard_entries()
		assert_eq(entries.modes[entries.selected_index], ["starter", "tricky", "challenge"][tier])
		regular.launch(menu._build_launch_params(menu._get_current_option_value()))
		await wait_until(regular._is_initialized, 5.0)
		assert_eq(regular.logic.tier, tier)
		assert_eq(regular.logic.puzzle_data(), CrosslightsGenerator.generate(tier, regular.random_seed).puzzle_data())
	var saves := CrosslightsSaveAdapter.new()
	var saved := saves.restore_if_resumable()
	regular.queue_free()
	await wait_process_frames(2)
	var screen := _screen()
	screen.launch_practice(PuzzleCode.parse("CROSSLIGHTS-0C-0"), Scenes.GAME_PICKER)
	await wait_until(screen._is_initialized, 5.0)
	assert_eq(screen.logic.puzzle_data(), CrosslightsGenerator.EXAMPLES[0])
	assert_eq(screen.random_seed, 0)
	watch_signals(GameEvents)
	for cell in [7, 7, 10]:
		_click(screen.board, cell)
	assert_true(screen.logic.solved())
	assert_signal_not_emitted(GameEvents, "leaderboard_score_ready")
	assert_signal_not_emitted(GameEvents, "move_made")
	assert_true(_replays.is_recording(saved.replay_id))
	assert_eq(saves.restore_if_resumable(), saved)
	assert_eq(GameStatsManager.get_counter("crosslights", "unassisted_wins"), 0)
	assert_eq(PlatformSettings.get_section_value("last_mode", "crosslights", -1), 2)


func test_reverse_cycle_cap_keyboard_and_restart_keep_a_single_history() -> void:
	var screen := _screen()
	screen.start_new_game(0, 0)
	await wait_until(screen._is_initialized, 5.0)
	await wait_process_frames(2)
	var board := screen.board as CrosslightsBoard
	_click(board, 7, true)
	assert_eq(board.logic.values[7], CrosslightsLogic.BACKSLASH)
	assert_eq(screen._sound.calls.back(), "play_cue:electric")
	_click(board, 7, true)
	assert_eq(board.logic.values[7], CrosslightsLogic.SLASH)
	_click(board, 7, true)
	assert_eq(board.logic.values[7], CrosslightsLogic.EMPTY)
	assert_eq(screen._sound.calls.back(), "play_erase")
	_click(board, 7, true)
	_click(board, 8)
	_click(board, 9)
	assert_string_contains(screen.status.text, "No spare mirrors")
	assert_eq(screen._sound.calls.back(), "play_error")
	assert_eq(board.logic.history.undo_size(), 5)
	screen.get_node("%PauseButton").pressed.emit()
	screen.get_node("%HintButton").pressed.emit()
	assert_eq(board.logic.hints_used, 0)
	assert_false(board.visible)
	screen.get_node("%PauseButton").pressed.emit()
	screen.elapsed_time = 12.0
	screen.get_node("%FirstTool").pressed.emit()
	assert_eq(board.logic.mirrors_left(), 2)
	assert_eq(screen.elapsed_time, 12.0)
	screen.get_node("%UndoButton").pressed.emit()
	assert_eq(board.logic.mirrors_left(), 0)
	screen.get_node("%RedoButton").pressed.emit()
	board.grab_focus()
	board.get_viewport().push_input(GutInputFactory.key_down(KEY_RIGHT), true)
	var key := GutInputFactory.key_down(KEY_SPACE)
	key.shift_pressed = true
	board.get_viewport().push_input(key, true)
	assert_string_contains(board.accessibility_name, "Row 3, column 3: backslash")
	assert_string_contains(board.accessibility_description, "A from left row 2")
	assert_eq(board.logic.values[10], CrosslightsLogic.BACKSLASH)
	for undo_key in [KEY_Z, KEY_BACKSPACE]:
		board.get_viewport().push_input(GutInputFactory.key_down(undo_key), true)
		assert_eq(board.logic.values[10], CrosslightsLogic.EMPTY)
		board.get_viewport().push_input(GutInputFactory.key_down(KEY_Y), true)
		assert_eq(board.logic.values[10], CrosslightsLogic.BACKSLASH)


func test_replaying_the_guide_does_not_edit_the_underlying_puzzle() -> void:
	var screen := _screen()
	screen.start_new_game(0, 0)
	await wait_until(screen._is_initialized, 5.0)
	_click(screen.board, 7)
	var guide := MicroTutorial.present(screen, "crosslights", Callable(), false)
	await wait_process_frames(2)
	var undo := GutInputFactory.key_down(KEY_Z)
	undo.command_or_control_autoremap = true
	screen.get_viewport().push_input(undo, true)
	screen.get_viewport().push_input(GutInputFactory.key_down(KEY_H), true)
	assert_eq(screen.logic.values[7], CrosslightsLogic.SLASH)
	assert_eq(screen.logic.hints_used, 0)
	guide.skip_tutorial()
	await wait_process_frames(2)
	screen.get_viewport().push_input(undo, true)
	assert_eq(screen.logic.values[7], CrosslightsLogic.EMPTY)


func test_saved_preview_redo_win_achievements_and_replay_seek() -> void:
	var screen := _screen()
	screen.start_new_game(2, 0)
	await wait_until(screen._is_initialized, 5.0)
	screen.elapsed_time = 24.75
	screen.board.move_requested.emit(3, 2)
	screen.board.move_requested.emit(5, 1)
	screen.get_node("%FirstTool").pressed.emit()
	screen.get_node("%UndoButton").pressed.emit()
	var saves := CrosslightsSaveAdapter.new()
	var saved := saves.restore_if_resumable()
	assert_eq(GameSaveManager.get_last_played(), "crosslights")
	assert_eq(screen.puzzle_code().text(), "CROSSLIGHTS-2C-0")
	assert_eq(saved.cursor, 2)
	var menu := MENU.instantiate()
	add_child_autofree(menu)
	var preview := menu.get_node("%Preview").get_child(0).get_child(0) as CrosslightsBoard
	assert_eq(preview.logic.values, screen.logic.values)
	assert_eq(preview.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	screen.queue_free()
	await wait_process_frames(2)
	var resumed := _screen()
	resumed.resume_game(saved)
	assert_eq(resumed.elapsed_time, 24.75)
	assert_eq(resumed.logic.values, preview.logic.values)
	resumed.get_node("%RedoButton").pressed.emit()
	assert_eq(resumed.logic.values, resumed.logic.initial)
	resumed.get_node("%UndoButton").pressed.emit()
	GameStatsManager.set_counter("crosslights", "current_streak", 4)
	watch_signals(GameEvents)
	resumed.board.move_requested.emit(16, 2)
	resumed.board.move_requested.emit(19, 1)
	assert_true(resumed.logic.is_completed)
	assert_false(saves.has_save())
	assert_eq(resumed._sound.calls.back(), "play_win")
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["crosslights", "challenge", 24.75])
	assert_signal_emit_count(GameEvents, "game_ended", 1)
	assert_eq(GameStatsManager.get_counter("crosslights", "started_t2"), 1)
	assert_eq(GameStatsManager.get_counter("crosslights", "completed_t2"), 1)
	assert_eq(GameStatsManager.get_counter("crosslights", "best_t2"), 24750)
	for suffix in ["first_win", "unassisted", "challenge_win", "streak_5"]:
		assert_true(_achievements._progress["crosslights_" + suffix].unlocked)
	var replay := _replays.get_replay_by_id(resumed.replay_id)
	var player := CrosslightsReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as CrosslightsBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	assert_eq(replay.frames.size(), 8)
	for frame in replay.frames:
		assert_true(player.should_include_frame(frame))
		player.apply_frame(frame, visual, true)
	assert_eq(visual.logic.values, resumed.logic.values)
	assert_true(visual.logic.solved())
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.mirrors_left(), 4)
	player.apply_frame(replay.frames[0], visual)
	assert_eq(visual.logic.values[3], 2)


func test_hint_survives_palette_changes_without_playing_or_earning_unassisted() -> void:
	var screen := _screen()
	screen.start_new_game(1, 0)
	await wait_until(screen._is_initialized, 5.0)
	screen.board.move_requested.emit(8, 2)
	assert_string_contains(screen.status.text, "C hits ring B")
	assert_eq(screen._sound.calls.back(), "play_error")
	var before := screen.logic.values.duplicate()
	screen.get_node("%HintButton").pressed.emit()
	assert_eq(screen._sound.calls.back(), "play_cue:hint")
	assert_eq(screen.logic.hints_used, 1)
	assert_eq(_replays._active_replay.frames.size(), 1)
	var viewport := screen.get_viewport()
	var palette := AppTheme.palette
	var mode := palette.get_mode()
	var old_index := palette.active_custom_palette_index
	var timer := PlatformSettings.show_timer
	for bg in [Color.WHITE, Color.BLACK]:
		viewport.remove_child(screen)
		PlatformSettings.show_timer = false
		var hint := Color.PURPLE if bg == Color.WHITE else Color.CYAN
		var index := palette.add_custom_palette("Prism", bg, Color.BLUE, hint, Color.RED)
		palette.active_custom_palette_index = index
		AppTheme.set_theme_mode("custom")
		viewport.add_child(screen)
		await wait_process_frames(2)
		assert_false(screen.timer_label.visible)
		assert_eq(screen.board.highlight, 16)
		assert_eq(screen.logic.values, before)
		assert_eq(screen.status.get_theme_color("font_color"), hint)
		palette.remove_custom_palette(index)
	PlatformSettings.show_timer = timer
	palette.active_custom_palette_index = old_index
	AppTheme.set_theme_mode(mode)
	screen.get_node("%HintButton").pressed.emit()
	assert_eq(screen.board.highlight, -1)
	assert_eq(screen.logic.hints_used, 1)
	screen.board.move_requested.emit(16, 1)
	screen.board.move_requested.emit(21, 2)
	assert_true(screen.logic.solved())
	assert_true(_achievements._progress.crosslights_first_win.unlocked)
	assert_false(_achievements._progress.crosslights_unassisted.unlocked)
	assert_eq(GameStatsManager.get_counter("crosslights", "unassisted_wins"), 0)


func test_invalid_or_completed_saves_and_malformed_replay_frames_are_rejected() -> void:
	var model := CrosslightsGenerator.generate(0, 0)
	var saves := CrosslightsSaveAdapter.new()
	var data := model.serialize()
	data.merge({"random_seed": 0, "elapsed_time": 0.0})
	assert_true(saves._can_resume_from(data))
	assert_not_null(saves.decode(JSON.parse_string(JSON.stringify(data))))
	for edits in [[[1, 0]], [[3, 3]], [[-1, 1]], [[0, 2], [1, 1], [2, 2]], [[7, 2], [10, 1]]]:
		data.actions = edits
		assert_null(saves.decode(data))
	data.actions = []
	data.puzzle.ends[0] = data.puzzle.ports[1]
	assert_null(saves.decode(data))
	data.puzzle.ends[0] = 9
	assert_null(saves.decode(data))
	data.tier = 3
	assert_null(saves.decode(data))
	var player := CrosslightsReplayAdapter.new()
	for bad in [{"index": 2, "value": 3}, {"index": 2.5, "value": 1}, {"index": 25, "value": 1}]:
		assert_false(player.should_include_frame({"input_event": {"type": "puzzle_edit", "payload": bad}}))
