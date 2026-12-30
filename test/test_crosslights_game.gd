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
	func present_unlock(definition: Dictionary, on_result := Callable()) -> void:
		if on_result.is_valid():
			super(definition, on_result)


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


func test_rapid_mirror_cycles_retarget_from_the_visible_pose_without_delaying_moves() -> void:
	var screen := _screen()
	screen.start_new_game(0, 0)
	await wait_until(screen._is_initialized, 5.0)
	var board := screen.board as CrosslightsBoard
	var was_reduced := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	board.keyboard_link = 7
	board._cycle(false)
	board._motion._tweens[7].custom_step(0.04)
	var placing := board._mirror_pose(7)
	assert_between(placing.y, 0.01, 0.99)
	board._cycle(false)
	assert_eq(board.logic.values[7], CrosslightsLogic.BACKSLASH)
	assert_true(board._mirror_pose(7).is_equal_approx(placing))
	assert_eq(board._exits[0], board.logic.ends[0])
	assert_lt(board._motion.progress(-1), 1.0, "The connected beam pulses immediately")
	board._motion._tweens[7].custom_step(0.025)
	var turning := board._mirror_pose(7)
	assert_gt(turning.x, placing.x)
	board._cycle(false)
	assert_eq(board.logic.values[7], CrosslightsLogic.EMPTY)
	assert_true(board._mirror_pose(7).is_equal_approx(turning))
	assert_ne(board._exits[0], board.logic.ends[0])
	assert_eq(CrosslightsSaveAdapter.new().restore_if_resumable().cursor, 3)
	assert_eq(_replays._active_replay.frames.size(), 3)
	board._motion._tweens[7].custom_step(0.035)
	var shrinking := board._mirror_pose(7)
	assert_lt(shrinking.y, turning.y)
	screen.get_node("%UndoButton").pressed.emit()
	assert_true(board._mirror_pose(7).is_equal_approx(shrinking))
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_true(board._motion._tweens.is_empty())
	assert_true(board._mirror_pose(7).is_equal_approx(Vector2(PI / 4, 1)))
	board._cycle(false)
	assert_eq(board._mirror_pose(7).y, 0.0)
	PlatformSettings.reduce_motion = was_reduced
	PlatformSettings.settings_changed.emit()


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


func test_play_from_here_retries_the_paused_move_and_returns_to_the_unmodified_replay() -> void:
	var regular := _screen()
	regular.start_new_game(0, 0)
	await wait_until(regular._is_initialized, 5.0)
	regular.board.move_requested.emit(10, 1)
	var saved := CrosslightsSaveAdapter.new().restore_if_resumable()
	var stats := GameStatsManager.get_counters("crosslights")
	var recording: Dictionary = _replays.get_crash_recovery_payload().active_replay.duplicate(true)
	regular.queue_free()
	await wait_process_frames(1)

	var replay := {
		"header": {"game_mode": "crosslights", "initial_state": recording.header.initial_state, "seed": 0},
		"frames": [],
	}
	for move in [[7, 1], [7, 2], [10, 1]]:
		replay.frames.append({"tick": 1500, "input_event": {
			"type": "puzzle_edit", "payload": {"index": move[0], "value": move[1]}}})
	var previous := get_tree().current_scene
	var viewer := preload("res://scenes/replay_viewer.tscn").instantiate()
	get_tree().root.add_child(viewer)
	get_tree().current_scene = viewer
	viewer._load_replay(JSON.parse_string(JSON.stringify(replay)))
	viewer.setup_actions({}, "imported")
	assert_true(viewer.practice_button.visible)
	viewer.scrub_to(3)
	assert_true(viewer.practice_button.disabled)
	viewer.scrub_to(1)
	assert_false(viewer.practice_button.disabled)
	viewer.practice_button.pressed.emit()
	await wait_until(func(): return not SceneTransition.is_transitioning, 4.0)
	var branch := get_tree().current_scene as DeductionGameScreen
	assert_not_null(branch)
	if branch:
		branch._recorder = _replays
		branch._storage = _replays
		branch._achievements = _achievements
		assert_eq(branch.logic.values[7], 1)
		assert_eq(branch.logic.values[10], 0)
		assert_eq(branch.elapsed_time, 0.0)
		assert_eq(branch.puzzle_code().text(), "CROSSLIGHTS-0C-0")
		watch_signals(GameEvents)
		branch.board.move_requested.emit(10, 1)
		branch.board.move_requested.emit(7, 2)
		assert_true(branch.logic.is_completed)
		await wait_until(func(): return not branch.find_children("*", "AcceptDialog", true, false).is_empty(), 2.0)
		var dialog := branch.find_children("*", "AcceptDialog", true, false)[0] as AcceptDialog
		assert_eq(dialog.ok_button_text, "Retry from here")
		dialog.confirmed.emit()
		assert_eq(branch.logic.values[7], 1)
		assert_eq(branch.logic.values[10], 0)
		assert_false(branch.is_timer_started())
		assert_signal_not_emitted(GameEvents, "move_made")
		assert_signal_not_emitted(GameEvents, "game_ended")
		branch.get_node("%BackButton").pressed.emit()
		await wait_until(func(): return not SceneTransition.is_transitioning, 4.0)
		assert_eq(get_tree().current_scene, viewer)
		assert_eq(viewer._current_frame, 1)
		assert_eq(viewer._visual.puzzle.values[7], 1)
		assert_eq(viewer._visual.puzzle.values[10], 0)
		assert_false(viewer._playing)
	get_tree().current_scene = previous
	viewer.queue_free()
	assert_eq(CrosslightsSaveAdapter.new().restore_if_resumable(), saved)
	assert_eq(GameStatsManager.get_counters("crosslights"), stats)
	assert_eq(_replays.get_crash_recovery_payload().active_replay, recording)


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
	var choices := menu.get_node("%TierButton") as MenuChoices
	assert_eq(Array(choices.captions), ["Challenge", "Hard", "Expert", "Master"])
	var modes := menu.get_node("%ModeButton") as MenuChoices
	assert_eq(Array(modes.labels), ["Classic", "Detours"])
	assert_eq(menu._get_current_option_value(), 2)
	var regular := _screen()
	for rules in 2:
		modes.get_child(rules).pressed.emit()
		for index in choices.labels.size():
			var tier := index + 2
			choices.get_child(index).pressed.emit()
			var entries := menu._get_leaderboard_entries()
			assert_eq(Array(entries.modes), ["challenge", "classic_hard", "classic_expert", "classic_master",
					"detours_challenge", "detours", "expert", "master"])
			assert_eq(entries.selected_index, rules * 4 + index)
			var params := menu._build_launch_params(menu._get_current_option_value())
			assert_eq(params.rule_set, rules)
			regular.launch(params)
			await wait_until(regular._is_initialized, 5.0)
			var model := regular.logic as CrosslightsLogic
			assert_not_null(model)
			if not model:
				return
			assert_eq(model.tier, tier)
			assert_eq(model.side, [5, 7, 9, 10][index])
			assert_eq(model.walls.is_empty(), rules == 0)
			assert_eq(regular._get_help_topic(), menu._get_help_topic())
			assert_eq(regular.puzzle_code().rules, rules)
			assert_eq(model.puzzle_data(), CrosslightsGenerator.generate_open(tier, regular.random_seed, Callable(), rules).puzzle_data())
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
	assert_eq(PlatformSettings.get_section_value("last_mode", "crosslights", -1), 5)


func test_last_tier_keeps_stable_ids_when_intro_tiles_are_retired() -> void:
	for saved_tier in [0, 1, 2, 3, 4, 5]:
		PlatformSettings.set_section_value("last_mode", "crosslights", saved_tier)
		var menu := MENU.instantiate() as GameMenu
		add_child_autofree(menu)
		assert_eq(menu._get_current_option_value(), maxi(2, saved_tier))
		assert_eq(menu._get_help_topic(), "crosslights_detours" if saved_tier >= 3 else "crosslights")
		menu.queue_free()
		await wait_process_frames(1)


func test_difficulty_and_mode_are_remembered_independently() -> void:
	var menu := MENU.instantiate() as GameMenu
	add_child_autofree(menu)
	menu.get_node("%TierButton").get_child(3).pressed.emit()
	var reopened := MENU.instantiate() as GameMenu
	add_child_autofree(reopened)
	assert_eq(reopened._get_current_option_value(), 5)
	assert_eq(reopened._get_help_topic(), "crosslights")
	var classic := reopened._prefetch_key
	reopened.get_node("%ModeButton").get_child(1).pressed.emit()
	assert_ne(reopened._prefetch_key, classic)
	assert_eq(reopened._get_current_option_value(), 5)
	assert_eq(reopened._get_help_topic(), "crosslights_detours")
	reopened.get_node("%TierButton").get_child(0).pressed.emit()
	var again := MENU.instantiate() as GameMenu
	add_child_autofree(again)
	assert_eq(again._get_current_option_value(), 2)
	assert_eq(again._get_help_topic(), "crosslights_detours")


func test_detours_walls_resume_completion_and_large_replay_edits() -> void:
	var screen := _screen()
	screen._on_generated(CrosslightsGenerator.generate(3, 3), 3)
	await wait_until(screen._is_initialized, 5.0)
	await wait_process_frames(2)
	var board := screen.board as CrosslightsBoard
	assert_eq(screen._get_help_topic(), "crosslights_detours")
	assert_string_contains(board.accessibility_description, "Blocked by a wall")
	_click(board, 7)
	assert_string_contains(board.accessibility_name, "wall")
	assert_string_contains(screen.status.text, "Striped walls")
	assert_eq(screen._sound.calls.back(), "play_error")
	assert_false(screen.logic.history.can_undo())
	_click(board, 34, true)
	_click(board, 26, true)
	screen.get_node("%UndoButton").pressed.emit()
	var saves := CrosslightsSaveAdapter.new()
	var saved := saves.restore_if_resumable()
	var bad := saved.duplicate(true)
	bad.actions.append([7, 1])
	assert_null(saves.decode(bad), "A redo cannot place a mirror inside a wall")
	var menu := MENU.instantiate() as GameMenu
	add_child_autofree(menu)
	var preview := menu.get_node("%Preview").get_child(0).get_child(0) as CrosslightsBoard
	assert_eq(preview.logic.walls, board.logic.walls)
	assert_eq(preview.logic.values[34], 2)
	screen.queue_free()
	await wait_process_frames(2)
	var resumed := _screen()
	resumed.resume_game(saved)
	await wait_process_frames(2)
	assert_eq(resumed.puzzle_code().text(), "CROSSLIGHTS-3C-3")
	assert_eq(resumed.logic.values, preview.logic.values)
	resumed.get_node("%RedoButton").pressed.emit()
	assert_eq(resumed.logic.values[26], 2)
	resumed.elapsed_time = 55.25
	watch_signals(GameEvents)
	for index in [0, 4, 5, 18, 21]:
		_click(resumed.board, index, index >= 18)
	assert_true(resumed.logic.solved())
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["crosslights", "detours", 55.25, "CROSSLIGHTS-3C-3"])
	assert_eq(GameStatsManager.get_counter("crosslights", "completed_t3"), 1)
	assert_eq(GameStatsManager.get_counter("crosslights", "best_t3"), 55250)
	assert_true(_achievements._progress.crosslights_detours_win.unlocked)
	assert_false(_achievements._progress.crosslights_challenge_win.unlocked)
	var replay := _replays.get_replay_by_id(resumed.replay_id)
	var player := CrosslightsReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as CrosslightsBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	for frame in replay.frames:
		assert_true(player.should_include_frame(frame))
		player.apply_frame(frame, visual, true)
	assert_true(visual.logic.solved())
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.walls, preview.logic.walls)
	assert_eq(visual.logic.mirrors_left(), 7)
	player.apply_frame(replay.frames[0], visual)
	assert_eq(visual.logic.values[34], 2)


func test_five_beam_detours_code_resume_and_replay_keep_the_last_cell() -> void:
	var screen := _screen()
	screen._on_generated(CrosslightsGenerator.generate(3, 4), 4)
	await wait_until(screen._is_initialized, 5.0)
	await wait_process_frames(2)
	var board := screen.board as CrosslightsBoard
	assert_eq(screen.puzzle_code().text(), "CROSSLIGHTS-3D-4")
	assert_string_contains(board.accessibility_description, "E from")
	_click(board, 63, true)
	var saved := CrosslightsSaveAdapter.new().restore_if_resumable()
	var restored := CrosslightsSaveAdapter.new().decode(JSON.parse_string(JSON.stringify(saved)))
	assert_eq(restored.values[63], CrosslightsLogic.BACKSLASH)
	assert_eq(restored.solution, screen.logic.solution)
	var player := CrosslightsReplayAdapter.new()
	var initial := player.get_initial_state(_replays._active_replay)
	var visual := player.setup_playback(initial) as CrosslightsBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	player.apply_frame(_replays._active_replay.frames[0], visual)
	assert_eq(visual.logic.values, restored.values)
	assert_eq(visual.logic.progress(), restored.progress())
	var practice := _screen()
	practice.launch_practice(PuzzleCode.parse(screen.puzzle_code().text()), Scenes.CROSSLIGHTS_MENU)
	await wait_until(practice._is_initialized, 5.0)
	assert_eq(practice.logic.puzzle_data(), restored.puzzle_data())
	assert_eq(practice.logic.values, restored.initial)
	assert_null(PuzzleCode.parse("CROSSLIGHTS-2D-4"))
	var legacy := _screen()
	legacy.launch_practice(PuzzleCode.parse("CROSSLIGHTS-3C-44"), Scenes.CROSSLIGHTS_MENU)
	await wait_until(legacy._is_initialized, 5.0)
	assert_eq(legacy.logic.progress(), Vector2i(0, 3))
	assert_eq(legacy.logic.puzzle_data().ports, [21, 8, 4])


func test_six_beam_phone_touch_resume_practice_and_replay(tier = use_parameters([4, 5])) -> void:
	var screen := _screen()
	screen._on_generated(CrosslightsGenerator.generate(tier, 0), 0)
	await wait_until(screen._is_initialized, 5.0)
	await wait_process_frames(2)
	var board := screen.board as CrosslightsBoard
	assert_string_contains(board.accessibility_description, "F from")
	assert_gt(board.cell_rect(0).size.x, 30.0)
	var last := board.logic.values.size() - 1
	var touch := InputEventScreenTouch.new()
	touch.position = board.get_global_transform() * board.cell_rect(last).get_center()
	touch.pressed = true
	board.get_viewport().push_input(touch, true)
	touch.pressed = false
	board.get_viewport().push_input(touch, true)
	assert_eq(board.logic.values[last], CrosslightsLogic.SLASH)
	await _check_hint_after_settings(screen, last)
	var saves := CrosslightsSaveAdapter.new()
	var saved := saves.restore_if_resumable()
	var code := screen.puzzle_code()
	assert_eq(code.text(), "CROSSLIGHTS-%dD-0" % tier)
	assert_null(PuzzleCode.parse("CROSSLIGHTS-%dC-0" % tier))
	var practice := _screen()
	practice.launch_practice(PuzzleCode.parse(code.text()), Scenes.CROSSLIGHTS_MENU)
	await wait_until(practice._is_initialized, 5.0)
	assert_eq(practice.logic.puzzle_data(), saved.puzzle)
	assert_eq(practice.logic.values, board.logic.initial)
	screen.queue_free()
	await wait_process_frames(1)

	var resumed := _screen()
	resumed.resume_game(saved)
	assert_eq(resumed.logic.values[last], CrosslightsLogic.SLASH)
	assert_eq(resumed.puzzle_code().text(), code.text())
	resumed.get_node("%UndoButton").pressed.emit()
	resumed.elapsed_time = 60.0
	watch_signals(GameEvents)
	for index in resumed.logic.solution.size():
		if resumed.logic.solution[index] != CrosslightsLogic.EMPTY:
			resumed.board.move_requested.emit(index, resumed.logic.solution[index])
	assert_true(resumed.logic.solved())
	assert_eq(GameStatsManager.get_counter("crosslights", "completed_t%d" % tier), 1)
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready",
			["crosslights", "expert" if tier == 4 else "master", 60.0, code.text()])
	var replay: Dictionary = JSON.parse_string(JSON.stringify(_replays.get_replay_by_id(resumed.replay_id)))
	var player := CrosslightsReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as CrosslightsBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	for frame in replay.frames:
		assert_true(player.should_include_frame(frame))
		player.apply_frame(frame, visual, true)
	assert_true(visual.logic.solved())
	player.reset_to_state(initial, visual)
	player.apply_frame(replay.frames[0], visual)
	assert_eq(visual.logic.values[last], CrosslightsLogic.SLASH)
	assert_eq(player.practice_state(visual).rule_set, 1)


func test_new_modes_keep_their_identity_on_resume_completion_and_replay(sample = use_parameters([
		[5, 0, "5C2", "Classic · Master", "classic_master", "classic_t5"],
		[5, 1, "5D2", "Detours · Master", "master", "t5"],
		[2, 1, "2D2", "Detours · Challenge", "detours_challenge", "detours_t2"],
])) -> void:
	var screen := _screen()
	screen.start_new_game(sample[0], 42, sample[1])
	await wait_until(screen._is_initialized, 5.0)
	var first := screen.logic.hint()
	screen.board.move_requested.emit(first.x, first.y)
	var saved := CrosslightsSaveAdapter.new().restore_if_resumable()
	var resumed := _screen()
	resumed.resume_game(saved)
	assert_eq(resumed.puzzle_code().text(), "CROSSLIGHTS-%s-42" % sample[2])
	assert_eq(resumed.puzzle_code().description(), sample[3])
	assert_eq(resumed.logic.values, screen.logic.values)
	assert_eq(resumed._get_help_topic(), screen._get_help_topic())
	resumed.elapsed_time = 70.0
	watch_signals(GameEvents)
	for i in resumed.logic.solution.size():
		if resumed.logic.solution[i] != resumed.logic.values[i]:
			resumed.board.move_requested.emit(i, resumed.logic.solution[i])
	assert_true(resumed.logic.solved())
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready",
			["crosslights", sample[4], 70.0, "CROSSLIGHTS-%s-42" % sample[2]])
	assert_eq(GameStatsManager.get_counter("crosslights", "completed_" + sample[5]), 1)
	assert_eq(GameStatsManager.get_counter("crosslights", "best_" + sample[5]), 70000)
	var replay: Dictionary = JSON.parse_string(JSON.stringify(_replays.get_replay_by_id(resumed.replay_id)))
	assert_eq(ReplayUI.details(replay), sample[3])
	var adapter := CrosslightsReplayAdapter.new()
	var visual := adapter.setup_playback(replay.header.initial_state) as CrosslightsBoard
	add_child_autofree(visual)
	adapter.reset_to_state(replay.header.initial_state, visual)
	for frame in replay.frames:
		adapter.apply_frame(frame, visual, true)
	assert_true(visual.logic.solved())
	assert_eq(visual.logic.rule_set, sample[1])


func test_reverse_cycle_cap_keyboard_and_restart_keep_a_single_history() -> void:
	var screen := _screen()
	screen.start_new_game(0, 0)
	await wait_until(screen._is_initialized, 5.0)
	await wait_process_frames(2)
	var board := screen.board as CrosslightsBoard
	_click(board, 7, true)
	assert_eq(board.logic.values[7], CrosslightsLogic.BACKSLASH)
	assert_eq(screen._sound.calls.back(), "play_cue:mirror_place")
	_click(board, 7, true)
	assert_eq(board.logic.values[7], CrosslightsLogic.SLASH)
	assert_eq(screen._sound.calls.back(), "play_cue:mirror_turn")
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
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["crosslights", "challenge", 24.75, "CROSSLIGHTS-2C-0"])
	assert_signal_emit_count(GameEvents, "game_ended", 1)
	assert_eq(GameStatsManager.get_counter("crosslights", "started_t2"), 1)
	assert_eq(GameStatsManager.get_counter("crosslights", "completed_t2"), 1)
	assert_eq(GameStatsManager.get_counter("crosslights", "best_t2"), 24750)
	for suffix in ["first_win", "unassisted", "challenge_win", "streak_5"]:
		assert_true(_achievements._progress["crosslights_" + suffix].unlocked)
		assert_true(resumed._result_awards.any(func(award: Dictionary): return award.id == "crosslights_" + suffix))
	var finished := resumed.board as CrosslightsBoard
	for beam in finished.logic.beam_count:
		assert_eq(finished._pulse_from[beam], 0.0, "Every solved beam starts at its emitter")
		if not PlatformSettings.reduce_motion:
			assert_lt(finished._motion.progress(-1 - beam), 1.0)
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
	assert_true(visual._motion._tweens.is_empty())
	assert_eq(visual._exits, visual.logic.ends)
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
	await _check_hint_after_settings(screen, 16)
	assert_eq(_replays._active_replay.frames.size(), 1)
	screen.get_node("%HintButton").pressed.emit()
	assert_eq(screen.board.highlight, -1)
	assert_eq(screen.logic.hints_used, 1)
	screen.board.move_requested.emit(16, 1)
	screen.board.move_requested.emit(21, 2)
	assert_true(screen.logic.solved())
	assert_true(_achievements._progress.crosslights_first_win.unlocked)
	assert_false(_achievements._progress.crosslights_unassisted.unlocked)
	assert_eq(GameStatsManager.get_counter("crosslights", "unassisted_wins"), 0)


func test_detours_practice_preserves_walls_and_hint_across_settings() -> void:
	var screen := _screen()
	screen.launch_practice(PuzzleCode.parse("CROSSLIGHTS-3C-0"), Scenes.CROSSLIGHTS_MENU)
	await wait_until(screen._is_initialized, 5.0)
	screen.board.move_requested.emit(18, 1)
	await _check_hint_after_settings(screen, 18)
	assert_string_contains(screen.status.text, "Clear")
	assert_eq(screen.logic.puzzle_data(), CrosslightsGenerator.DETOURS_EXAMPLES[0])
	assert_false(CrosslightsSaveAdapter.new().has_save())


func _check_hint_after_settings(screen: DeductionGameScreen, cell: int) -> void:
	var before := screen.logic.values.duplicate()
	screen.get_node("%HintButton").pressed.emit()
	assert_eq(screen._sound.calls.back(), "play_cue:hint")
	assert_eq(screen.logic.hints_used, 1)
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
		assert_eq(screen.board.highlight, cell)
		assert_eq(screen.logic.values, before)
		assert_eq(screen.status.get_theme_color("font_color"), hint)
		palette.remove_custom_palette(index)
	PlatformSettings.show_timer = timer
	palette.active_custom_palette_index = old_index
	AppTheme.set_theme_mode(mode)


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
