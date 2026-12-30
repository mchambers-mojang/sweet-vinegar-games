extends GutTest

## Focused regressions for CrownGridGameScreen session-ceremony and
## Crown-hint replay recording.
##
## Uses lightweight mock dependencies (no scene tree required).
## All @onready-dependent methods are overridden in TestCrownGridScreen so
## the screen can be instantiated via .new() without a live scene.

# ---------------------------------------------------------------------------
# Mock helpers (mirrors test_game_screen.gd)
# ---------------------------------------------------------------------------

class MockRecorder:
	var started := false
	var last_game_mode := ""
	var last_seed := 0
	var initial_state := {}
	var final_state := {}
	var inputs: Array = []
	var finished := false

	func start_session(game_mode: String, seed: int, initial: Dictionary, _settings: Dictionary = {}) -> String:
		started = true
		last_game_mode = game_mode
		last_seed = seed
		initial_state = initial
		return "mock-replay-id"

	func resume_session(_game_mode: String, _data: Dictionary) -> bool:
		return started and not finished

	func active_frame_count() -> int:
		return inputs.size()

	func record_input(timestamp: float, event_type: String, payload: Dictionary = {}) -> void:
		inputs.append({"t": timestamp, "type": event_type, "payload": payload})

	func finish_session(outcome: String, _count: int, _elapsed: float, extra: Dictionary = {}) -> Dictionary:
		finished = true
		final_state = extra
		return {"outcome": outcome, "mock": true}

	func flush_active_replay() -> void:
		pass


class MockStorage:
	func save_replay(_completed: Dictionary) -> void:
		pass

	func bookmark_latest_replay() -> bool:
		return true


class MockCrash:
	func register_state_provider(_provider: Callable) -> void:
		pass

	func unregister_state_provider(_provider: Callable) -> void:
		pass

	func register_user_action(_action: String, _metadata: Dictionary = {}) -> void:
		pass


class MockAnalytics:
	func log_event(_name: String, _params: Dictionary = {}) -> void:
		pass


class MockAchievements:
	func track(_event_key: String, _value: int = 1) -> void:
		pass

	func check_stats(_on_result := Callable()) -> void:
		pass


class MockSaves:
	var data: Dictionary = {}

	func save_game(game_id: String, state: Dictionary, _mark_played := false) -> void:
		data[game_id] = state

	func clear_save(game_id: String) -> void:
		data.erase(game_id)

	func has_saved_game(game_id: String) -> bool:
		return data.has(game_id)

	func load_game(game_id: String) -> Dictionary:
		return data.get(game_id, {})


class MockStats:
	var counters: Dictionary = {}
	var records: Array = []

	func record(game_id: String, entry: Dictionary) -> void:
		records.append({"game": game_id, "entry": entry})

	func increment_counter(game_id: String, key: String, amount: int = 1) -> void:
		var full_key := game_id + "." + key
		counters[full_key] = counters.get(full_key, 0) + amount

	func set_counter(game_id: String, key: String, value: int) -> void:
		counters[game_id + "." + key] = value

	func get_counter(game_id: String, key: String) -> int:
		return counters.get(game_id + "." + key, 0)


class MockSound:
	func play_cue(_cue: StringName) -> void: pass
	func play_place() -> void: pass
	func play_win() -> void: pass
	func play_pencil() -> void: pass
	func play_erase() -> void: pass
	func play_error() -> void: pass
	func play_select() -> void: pass
	func play_unit_complete() -> void: pass


class MockHaptic:
	func vibrate_light() -> void: pass
	func vibrate_medium() -> void: pass
	func vibrate_heavy() -> void: pass
	func vibrate_error() -> void: pass
	func vibrate_success() -> void: pass
	func stop() -> void: pass


# ---------------------------------------------------------------------------
# Minimal CrownGridGameScreen subclass for testing
# All methods that access @onready board/button/spinner nodes are overridden.
# ---------------------------------------------------------------------------

class TestCrownGridScreen extends CrownGridGameScreen:
	## Override to skip @onready-dependent signal connections.
	func _on_game_screen_ready() -> void:
		pass

	## Override to skip board setup and button state updates.
	func _apply_board_from_logic() -> void:
		pass

	func _update_button_states() -> void:
		pass

	func _apply_game_theme() -> void:
		pass

	func navigate_to_menu(_menu_scene: String) -> void:
		pass

	## Override to skip the win ceremony — it accesses board/@onready nodes
	## and get_tree(), which are unavailable outside a live scene tree.
	func _handle_win() -> void:
		pass


func after_each() -> void:
	PuzzlePrefetchCache.clear()


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Build a minimal valid 6x6 generation result without running the generator.
## Uses column regions (region i = column i) and a zigzag solution that is
## non-diagonally-adjacent: [0, 2, 4, 1, 3, 5].
func _minimal_gen_result() -> Dictionary:
	var sz := 6
	var regions := PackedInt32Array()
	regions.resize(sz * sz)
	for r in range(sz):
		for c in range(sz):
			regions[r * sz + c] = c
	var solution: Array[int] = [0, 2, 4, 1, 3, 5]
	return {"size": sz, "regions": regions, "solution": solution}


func _make_screen(rec: MockRecorder, sta: MockStats) -> TestCrownGridScreen:
	return autofree(TestCrownGridScreen.new(
		rec, MockStorage.new(), MockCrash.new(),
		MockAnalytics.new(), MockAchievements.new(),
		MockSaves.new(), sta, MockSound.new(), MockHaptic.new()
	))


func _make_playable_screen(recorder: MockRecorder) -> CrownGridGameScreen:
	var screen := _mount_screen(recorder)
	var gen := _minimal_gen_result()
	screen.logic.init_new_game(gen.size, gen.regions, gen.solution)
	screen._apply_board_from_logic()
	await wait_process_frames(2)
	return screen


func _mount_screen(recorder: MockRecorder) -> CrownGridGameScreen:
	var screen := preload("res://scenes/crown_grid_game.tscn").instantiate() as CrownGridGameScreen
	screen._recorder = recorder
	screen._storage = MockStorage.new()
	screen._stats = MockStats.new()
	screen._achievements = MockAchievements.new()
	screen._analytics = MockAnalytics.new()
	screen._saves = MockSaves.new()
	screen._sound = MockSound.new()
	screen._haptic = MockHaptic.new()
	add_child_autofree(screen)
	screen._save_adapter = null
	return screen


func test_master_save_replay_code_and_win_keep_the_classic_tier() -> void:
	var recorder := MockRecorder.new()
	var screen := _mount_screen(recorder)
	screen.start_new_game(CrownGridGenerator.TIER_MASTER, CrownGridLogic.RULE_CLASSIC, 6)
	await wait_until(screen._is_initialized, 10.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	assert_eq(screen.get_node("%Progress").text, "0 / 10 crowns")
	assert_eq(screen._stats.get_counter("crown_grid", "started_t4"), 1)
	var last := Vector2i(9, 9)
	assert_eq(screen.board.screen_to_grid(screen.board.get_cell_center(9, 9)), last)
	screen._on_cell_tapped(last)
	var saved := screen._serialize_state()
	assert_true(CrownGridSaveAdapter.new()._can_resume_from(saved))
	assert_eq(saved.tier, 4)
	var code := PuzzleCode.from_state("crown_grid", saved)
	assert_not_null(code)
	if code:
		var parsed := PuzzleCode.parse(code.text())
		assert_eq(parsed.option, 4)
		assert_eq(parsed.rules, CrownGridLogic.RULE_CLASSIC)
		assert_eq(parsed.seed_value, 6)
		assert_eq(parsed.description(), "Master")
	var replay := CrownGridReplayAdapter.new()
	var playback: CrownGridBoard = autofree(CrownGridBoard.new())
	replay.reset_to_state(recorder.initial_state, playback)
	replay.apply_frame({"input_event": recorder.inputs[0]}, playback, true)
	assert_eq(playback.cell_states, screen.logic.cells)
	replay.reset_to_state(recorder.initial_state, playback)
	assert_eq(playback.cell_states[99], CrownGridLogic.CELL_EMPTY)

	var resumed := _mount_screen(recorder)
	resumed.resume_game(saved)
	assert_eq(resumed.logic.cells, screen.logic.cells)
	assert_eq(resumed.logic.regions, screen.logic.regions)
	assert_eq(resumed.get_node("%Title").text, "Crown Grid  ·  Master")
	resumed._on_undo()
	assert_eq(resumed.logic.get_cell(9, 9), CrownGridLogic.CELL_EMPTY)
	watch_signals(GameEvents)
	var enabled := PlayerIdentity.leaderboard_data_enabled
	PlayerIdentity.leaderboard_data_enabled = false
	resumed.elapsed_time = 91.5
	for row in resumed.logic.size:
		var cell := Vector2i(resumed.logic.solution[row], row)
		resumed._on_cell_tapped(cell)
		resumed._on_cell_tapped(cell)
	PlayerIdentity.leaderboard_data_enabled = enabled
	assert_true(resumed.logic.is_completed)
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["crown_grid", "master", 91.5, code.text()])
	assert_eq(resumed._stats.get_counter("crown_grid", "completed_t4"), 1)
	assert_eq(resumed._stats.get_counter("crown_grid", "best_t4"), 91500)
	assert_eq(resumed._stats.records[0].entry.tier, 4)
	assert_eq(recorder.final_state.rule_set, CrownGridLogic.RULE_CLASSIC)


func test_double_menu_launch_and_win_use_separate_difficulty_and_stats() -> void:
	var original := PlatformSettings.save_path
	PlatformSettings.save_path = "user://test_crown_grid_launch.cfg"
	var menu := preload("res://scenes/crown_grid_menu.tscn").instantiate() as CrownGridMenu
	add_child_autofree(menu)
	var modes := menu.get_node("%ModeButton") as MenuChoices
	var classic := menu.get_node("%TierButton") as MenuChoices
	var doubles := menu.get_node("%DoubleTierButton") as MenuChoices
	classic.selected = 3
	assert_eq(menu._build_launch_params(3).rule_set, CrownGridLogic.RULE_CLASSIC)
	modes.get_child(1).pressed.emit()
	assert_false(classic.visible)
	assert_true(doubles.visible)
	assert_eq(menu._get_help_topic(), "crown_grid_double")
	assert_not_null(HowToPlay._load_help(menu._get_help_topic()))
	assert_lt(modes.get_index(), doubles.get_index())
	doubles.get_child(2).pressed.emit()
	var entries := menu._get_leaderboard_entries()
	assert_eq(entries.modes[entries.selected_index], "double_hard")
	var params := menu._build_launch_params(menu._get_current_option_value())
	modes.get_child(0).pressed.emit()
	assert_eq(menu._get_current_option_value(), 3)
	assert_true(classic.visible)
	assert_false(doubles.visible)
	DirAccess.remove_absolute(PlatformSettings.save_path)
	PlatformSettings.save_path = original

	var recorder := MockRecorder.new()
	var screen := _mount_screen(recorder)
	screen.launch(params)
	await wait_until(func() -> bool: return screen._is_initialized(), 5.0)
	assert_eq(screen.logic.size, 10)
	assert_eq(screen.get_node("%Progress").text, "0 / 20 crowns")
	assert_eq(screen._get_help_topic(), "crown_grid_double")
	assert_eq(screen._stats.get_counter("crown_grid", "started_double_t2"), 1)
	assert_eq(screen._stats.get_counter("crown_grid", "started_t2"), 0)
	assert_eq(recorder.initial_state.rule_set, CrownGridLogic.RULE_DOUBLE)
	var solution := screen.logic.solution
	for i in solution.size() - 1:
		screen.logic.tap_cell(solution[i], i / 2, true)
	assert_false(screen.logic.is_completed)
	watch_signals(GameEvents)
	var enabled := PlayerIdentity.leaderboard_data_enabled
	PlayerIdentity.leaderboard_data_enabled = false
	screen.elapsed_time = 42.5
	screen._on_cell_tapped(Vector2i(solution.back(), 9), true)
	PlayerIdentity.leaderboard_data_enabled = enabled
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready",
			["crown_grid", "double_hard", 42.5, "CROWNGRID-2D2-%d" % screen.random_seed])
	assert_true(screen.logic.is_completed)
	assert_eq(screen._stats.get_counter("crown_grid", "completed_double_t2"), 1)
	assert_eq(screen._stats.get_counter("crown_grid", "best_double_t2"), 42500)
	assert_eq(screen._stats.get_counter("crown_grid", "completed_t2"), 0)
	assert_eq(screen._stats.records[0].entry.rule_set, CrownGridLogic.RULE_DOUBLE)
	assert_eq(recorder.final_state.rule_set, CrownGridLogic.RULE_DOUBLE)
	assert_false(screen._saves.has_saved_game("crown_grid"))


func test_practice_reproduces_the_saved_generation_after_resume(mode = use_parameters([0, 1])) -> void:
	var game := _mount_screen(MockRecorder.new())
	game.start_new_game(2, mode, 73)
	await wait_until(game._is_initialized, 5.0)
	var saved := game._serialize_state()
	var resumed := _mount_screen(MockRecorder.new())
	resumed.resume_game(saved)
	var token := "C" if mode == CrownGridLogic.RULE_CLASSIC else "D"
	var text := resumed.puzzle_code().text()
	assert_eq(text, "CROWNGRID-2C3-73" if mode == CrownGridLogic.RULE_CLASSIC else "CROWNGRID-2D2-73")
	var entry := GameRegistry.get_entry("crown_grid")
	var params := entry.menu_config.build_launch_params(2)
	params.rule_set = mode
	assert_eq(PuzzleCode.example(entry, params).generator_version, saved.generator_version)
	var practice := _mount_screen(MockRecorder.new())
	practice.launch_practice(PuzzleCode.parse(text), Scenes.GAME_PICKER)
	await wait_until(practice._is_initialized, 5.0)
	assert_eq(practice.logic.regions, game.logic.regions)
	assert_eq(practice.logic.solution, game.logic.solution)

	# A pre-upgrade save must keep its original code, even after another save.
	var original := "CROWNGRID-2%s-73" % token
	var legacy := _mount_screen(MockRecorder.new())
	legacy.launch_practice(PuzzleCode.parse(original), Scenes.GAME_PICKER)
	await wait_until(legacy._is_initialized, 5.0)
	var old_save := legacy._serialize_state()
	old_save.erase("generator_version")
	resumed.resume_game(old_save)
	assert_eq(resumed.puzzle_code().text(), original)
	assert_eq(resumed.logic.regions, legacy.logic.regions)
	assert_eq(PuzzleCode.from_state("crown_grid", resumed._serialize_state()).text(), original)


func test_classic_c2_practice_and_resume_keep_the_original_board() -> void:
	var game := _mount_screen(MockRecorder.new())
	game.launch_practice(PuzzleCode.parse("CROWNGRID-2C2-3"), Scenes.GAME_PICKER)
	await wait_until(game._is_initialized, 5.0)
	assert_true(game._is_initialized())
	if not game._is_initialized():
		return
	var saved := game._serialize_state()
	var layout := ""
	for region in saved.regions:
		layout += str(region)
	assert_eq(layout, "5555522233551224333311243333174463337770666070006660000066600000")
	assert_true(CrownGridSaveAdapter.new()._can_resume_from(saved))
	var resumed := _mount_screen(MockRecorder.new())
	resumed.resume_game(saved)
	assert_eq(resumed.puzzle_code().text(), "CROWNGRID-2C2-3")
	assert_eq(resumed.logic.regions, game.logic.regions)


func test_crown_drop_staggers_only_new_auto_marks_and_never_delays_a_swipe() -> void:
	var old_motion := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	var board := CrownGridBoard.new()
	add_child_autofree(board)
	var regions := PackedInt32Array()
	for i in 36:
		regions.append(i / 6)
	board.setup(6, regions, CrownGridLogic.RULE_CLASSIC, true)
	var states := board.cell_states.duplicate()
	states[0] = CrownGridLogic.CELL_CROWN
	states[1] = CrownGridLogic.CELL_EXCLUDED
	states[5] = CrownGridLogic.CELL_EXCLUDED
	board.set_cells(states)
	var cascade := board._motion._tweens[-1]
	for frame in 4:
		cascade.custom_step(1.0 / 60.0)
	assert_gt(board._mark_scale(1), board._mark_scale(5))
	assert_lt(board._motion.progress(0), 1.0)
	board._motion._tweens[0].custom_step(0.15)
	for frame in 9:
		if not cascade.custom_step(1.0 / 60.0):
			break
	assert_eq(board._mark_scale(5), 1.0)
	states[0] = CrownGridLogic.CELL_EMPTY
	states[6] = CrownGridLogic.CELL_EXCLUDED
	board.set_cells(states)
	assert_eq(board._mark_scale(6), 1.0)
	assert_eq(board._motion.progress(0), 1.0)
	board.hide()
	assert_true(board._motion._tweens.is_empty())
	PlatformSettings.reduce_motion = old_motion


func test_double_auto_marks_follow_crowns_and_replay_with_manual_swipes_and_hints() -> void:
	var recorder := MockRecorder.new()
	var screen := _mount_screen(recorder)
	var gen := DoubleCrownGenerator.generate(0, 42)
	screen.logic.init_new_game(gen.size, gen.regions, gen.solution, true, CrownGridLogic.ASSISTANCE_FREE,
			CrownGridLogic.RULE_DOUBLE)
	screen.begin_session({}, 42)
	await wait_process_frames(2)
	var board := screen.board
	var a: int = gen.solution[0]
	var b: int = gen.solution[1]
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	click.position = board.get_cell_center(a, 0)
	board._gui_input(click)
	assert_eq(board.counts[0], 1)
	assert_eq(board.blocked[a + 1], 1)
	assert_eq(board.blocked[b], 0)
	assert_eq(screen.logic.get_cell(a + 1, 0), CrownGridLogic.CELL_EMPTY)
	click.position = board.get_cell_center(b, 0)
	board._gui_input(click)
	assert_eq(board.counts[0], 2)
	assert_eq(board.blocked.slice(0, 8).count(1), 6)
	screen._on_undo()
	assert_eq(board.blocked[b], 0)
	screen._on_redo()
	board._gui_input(click)
	assert_eq(board.counts[0], 1)
	var path: Array[Vector2i] = [Vector2i(b, 0), Vector2i(a, 0), Vector2i(a + 1, 0)]
	board.cells_dragged.emit(path)
	screen._on_hint()
	assert_eq(board.hint_cells, [Vector2i(b, 0)])
	assert_eq(screen.logic.get_cell(b, 0), CrownGridLogic.CELL_EMPTY)
	assert_eq(screen.logic.get_cell(a, 0), CrownGridLogic.CELL_CROWN)
	screen._on_hint()
	assert_false(board.hint_cells.is_empty())
	var adapter := CrownGridReplayAdapter.new()
	var playback: CrownGridBoard = autofree(CrownGridBoard.new())
	adapter.reset_to_state(recorder.initial_state, playback)
	for event in recorder.inputs:
		adapter.apply_frame({"input_event": event}, playback)
	assert_eq(playback.cell_states, screen.logic.cells)
	assert_eq(playback.counts, board.counts)
	assert_eq(playback.blocked, board.blocked)
	assert_true(playback.auto_mark)


func test_double_back_and_continue_keep_recording_and_replacement_replay_starts_from_save() -> void:
	var stats := MockStats.new()
	stats.set_counter("general", "current_win_streak", 3)
	var recorder := MockRecorder.new()
	var screen := _make_screen(recorder, stats)
	screen.logic.rule_set = CrownGridLogic.RULE_DOUBLE
	screen._on_generation_done(DoubleCrownGenerator.generate(0, 42), 42)
	screen.logic.tap_cell(screen.logic.solution[0], 0, true)
	screen._on_back()
	assert_false(recorder.finished)
	assert_eq(stats.get_counter("general", "current_win_streak"), 3)
	var saved: Dictionary = screen._saves.load_game("crown_grid")
	var continued := _make_screen(recorder, stats)
	continued.resume_game(saved)
	assert_eq(continued.logic.cells, screen.logic.cells)
	assert_eq(stats.get_counter("crown_grid", "started_double_t0"), 1)
	var replacement := MockRecorder.new()
	var resumed := _make_screen(replacement, stats)
	resumed.resume_game(saved)
	var board: CrownGridBoard = autofree(CrownGridBoard.new())
	CrownGridReplayAdapter.new().reset_to_state(replacement.initial_state, board)
	assert_eq(board.rule_set, CrownGridLogic.RULE_DOUBLE)
	assert_eq(board.cell_states, screen.logic.cells)


func test_swipe_previews_then_commits_once_and_replays_in_both_directions() -> void:
	var recorder := MockRecorder.new()
	var screen := await _make_playable_screen(recorder)
	var board := screen.board
	var touch := InputEventScreenTouch.new()
	var drag := InputEventScreenDrag.new()
	touch.position = board.get_cell_center(0, 0)
	touch.pressed = true
	board._gui_input(touch)
	drag.position = board.get_cell_center(3, 0)
	board._gui_input(drag)
	assert_eq(screen.logic.cells.count(CrownGridLogic.CELL_EXCLUDED), 0)
	assert_eq(board.cell_states, screen.logic.cells)
	assert_true(recorder.inputs.is_empty())
	touch.pressed = false
	touch.position = drag.position
	board._gui_input(touch)
	assert_eq(screen.logic.cells.count(CrownGridLogic.CELL_EXCLUDED), 4)
	var marked := screen.logic.cells.duplicate()
	touch.pressed = true
	board._gui_input(touch)
	drag.position = board.get_cell_center(2, 0)
	board._gui_input(drag)
	assert_eq(screen.logic.cells, marked)
	touch.position = board.get_cell_center(1, 0)
	touch.pressed = false
	board._gui_input(touch)
	assert_eq(screen.logic.cells.count(CrownGridLogic.CELL_EXCLUDED), 1)
	assert_eq(screen.logic.get_cell(0, 0), CrownGridLogic.CELL_EXCLUDED)
	assert_eq(recorder.inputs.size(), 2)
	var replay := CrownGridReplayAdapter.new()
	var playback: CrownGridBoard = autofree(CrownGridBoard.new())
	playback.setup(screen.logic.size, screen.logic.regions)
	replay.apply_frame({"input_event": recorder.inputs[0]}, playback, true)
	assert_eq(playback.cell_states, marked)
	replay.apply_frame({"input_event": recorder.inputs[1]}, playback, true)
	assert_eq(playback.cell_states, screen.logic.cells)
	screen._on_undo()
	assert_eq(screen.logic.cells, marked)


func test_canceled_erase_discards_preview_and_next_tap_still_places_crown() -> void:
	var recorder := MockRecorder.new()
	var screen := await _make_playable_screen(recorder)
	var board := screen.board
	screen.logic.paint_excluded([Vector2i(0, 0), Vector2i(1, 0)])
	screen._refresh_board()
	var before := screen.logic.serialize()
	var touch := InputEventScreenTouch.new()
	touch.position = board.get_cell_center(0, 0)
	touch.pressed = true
	board._gui_input(touch)
	var drag := InputEventScreenDrag.new()
	drag.position = board.get_cell_center(1, 0)
	board._gui_input(drag)
	touch.pressed = false
	touch.canceled = true
	board._gui_input(touch)
	assert_eq(screen.logic.serialize(), before)
	assert_true(recorder.inputs.is_empty())
	touch.canceled = false
	touch.pressed = true
	board._gui_input(touch)
	touch.pressed = false
	board._gui_input(touch)
	assert_eq(screen.logic.get_cell(0, 0), CrownGridLogic.CELL_CROWN)
	assert_eq(screen.logic.get_cell(1, 0), CrownGridLogic.CELL_EXCLUDED)


func test_inspect_region_does_not_paint_or_record_and_play_reenables_moves() -> void:
	var recorder := MockRecorder.new()
	var screen := await _make_playable_screen(recorder)
	screen.logic.tap_cell(0, 0)
	screen._refresh_board()
	var before := screen.logic.serialize()
	screen.inspect_button.button_pressed = true
	var touch := InputEventScreenTouch.new()
	touch.position = screen.board.get_cell_center(3, 4)
	touch.pressed = true
	screen.board._gui_input(touch)
	touch.pressed = false
	screen.board._gui_input(touch)
	assert_eq(screen.board.inspected_region, 3)
	assert_true(screen.undo_button.disabled)
	assert_true(screen.hint_button.disabled)
	var path: Array[Vector2i] = [Vector2i(3, 4), Vector2i(4, 4)]
	screen.board.cells_dragged.emit(path)
	screen._on_undo()
	screen._on_hint()
	assert_eq(screen.logic.serialize(), before)
	assert_true(recorder.inputs.is_empty())
	screen.get_node("%FirstTool").button_pressed = true
	assert_eq(screen.board.inspected_region, -1)
	screen.board.cells_dragged.emit(path)
	assert_eq(screen.logic.get_cell(3, 4), CrownGridLogic.CELL_EXCLUDED)
	assert_eq(screen.logic.get_cell(4, 4), CrownGridLogic.CELL_EXCLUDED)
	assert_eq(recorder.inputs.size(), 1)


# ---------------------------------------------------------------------------
# Session-ceremony regression
# ---------------------------------------------------------------------------

## After _on_generation_done() completes with a valid result, begin_session()
## must have been called (new-game path, not resume).  The recorder must be
## started, random_seed must match the generation seed, and Crown Grid stats
## must reflect a new game.
func test_generation_done_starts_session_ceremony() -> void:
	var recorder := MockRecorder.new()
	var stats := MockStats.new()
	var screen := _make_screen(recorder, stats)

	screen._tier = CrownGridGenerator.TIER_EASY
	screen._tier_size = 6

	screen._on_generation_done(_minimal_gen_result(), 12345)

	assert_true(recorder.started,
			"begin_session() must be called after generation — recorder must be started")
	assert_eq(recorder.last_game_mode, "crown_grid",
			"Replay must be started with game_mode 'crown_grid'")
	assert_eq(screen.random_seed, 12345,
			"random_seed must match the generation seed")
	assert_eq(recorder.last_seed, 12345,
			"recorder must receive the generation seed via preset_seed")
	assert_eq(stats.counters.get("crown_grid.games_started", 0), 1,
			"_increment_stats() must increment crown_grid.games_started for a new game")
	assert_eq(stats.counters.get("general.games_played", 0), 1,
			"begin_session() must increment general.games_played")


## A cancelled generation must NOT start a session ceremony.
func test_generation_done_cancelled_skips_ceremony() -> void:
	var recorder := MockRecorder.new()
	var stats := MockStats.new()
	var screen := _make_screen(recorder, stats)

	screen._async_gen.cancel()

	screen._on_generation_done(_minimal_gen_result(), 12345)

	assert_false(recorder.started,
			"A cancelled generation must not start a session ceremony")


## resume_game() must call begin_session(saved_data), starting the recorder.
func test_resume_game_starts_session_from_save() -> void:
	var recorder := MockRecorder.new()
	var stats := MockStats.new()
	var screen := _make_screen(recorder, stats)

	var gen := _minimal_gen_result()
	var sz: int = gen["size"]
	var cells: Array = []
	for _i in range(sz * sz):
		cells.append(0)
	var saved: Dictionary = {
		"size": sz,
		"tier": CrownGridGenerator.TIER_EASY,
		"regions": gen["regions"],
		"solution": gen["solution"],
		"cells": cells,
		"is_completed": false,
		"assistance_mode": 0,
		"elapsed_time": 30.0,
		"random_seed": 99,
		"replay_id": "old-id",
	}

	screen.resume_game(saved)

	assert_true(recorder.started,
			"resume_game() must call begin_session() to start the recorder")
	assert_eq(screen.elapsed_time, 30.0,
			"elapsed_time must be restored from save")


# ---------------------------------------------------------------------------
# Crown-hint replay regression
# ---------------------------------------------------------------------------

## When a Crown hint fires with auto_mark=true, the HintResult must carry the
## auto-marked cells so the game screen can record the "exclusions_painted"
## replay event.  This test confirms the logic contract that the recording
## logic in _on_hint() depends on.
##
## Fixture: 6x6 column-region board, solution [0, 2, 4, 1, 3, 5].
## Five solution-correct Crowns are placed in rows 1-5 (with auto_mark disabled
## so no cells are pre-excluded), leaving only (col=0, row=0) as a candidate.
## auto_mark is then enabled so the hint Crown at (0,0) generates auto-marks.
func test_hint_crown_result_carries_auto_marked_cells() -> void:
	var logic := CrownGridLogic.new()
	var sz := 6
	var regions := PackedInt32Array()
	regions.resize(sz * sz)
	for r in range(sz):
		for c in range(sz):
			regions[r * sz + c] = c
	var solution: Array[int] = [0, 2, 4, 1, 3, 5]

	# Init WITHOUT auto_mark so setup Crowns do not pre-exclude adjacent cells.
	logic.init_new_game(sz, regions, solution, false)

	# Place solution-correct Crowns in rows 1-5, forcing a naked single in row 0.
	# tap_cell cycles Empty→Excluded→Crown, so call it twice per cell.
	for r in range(1, sz):
		var c: int = int(solution[r])
		logic.tap_cell(c, r)  # Empty → Excluded
		logic.tap_cell(c, r)  # Excluded → Crown

	# Enable auto_mark before hinting so the hint Crown generates auto-marks.
	logic.auto_mark = true

	var hint := logic.use_hint()
	assert_true(hint.applied, "Hint must be applied")
	assert_eq(hint.new_state, CrownGridLogic.CELL_CROWN,
			"Hint must place a Crown")
	assert_false(hint.auto_marked.is_empty(),
			"Crown hint with auto_mark=true must populate auto_marked — "
			+ "this is the data the game screen uses to record exclusions_painted")


## _on_hint() must record a hint_applied event followed by an exclusions_painted
## event when auto_mark fires; replaying those frames against a CrownGridBoard
## must produce the same cell state that the logic has.
##
## Fixture: same 6x6 column-region board as _minimal_gen_result.
## Five solution-correct Crowns are placed in rows 1-5 (auto_mark disabled
## during setup), leaving only (col=0, row=0) as a candidate.
## auto_mark is enabled before calling _on_hint() so the Crown hint at (0,0)
## records both hint_applied and exclusions_painted events.
func test_on_hint_records_and_replays_correctly() -> void:
	var recorder := MockRecorder.new()
	var stats := MockStats.new()
	var screen := _make_screen(recorder, stats)

	# Start session via _on_generation_done() with the 6x6 minimal result.
	var gen := _minimal_gen_result()
	screen._tier = CrownGridGenerator.TIER_EASY
	screen._tier_size = 6
	screen._on_generation_done(gen, 42)

	# Re-init logic WITHOUT auto_mark so setup Crowns do not pre-exclude cells.
	var sz: int = gen["size"]
	var regions: PackedInt32Array = gen["regions"]
	var solution: Array[int] = gen["solution"]  # [0, 2, 4, 1, 3, 5]
	screen.logic.init_new_game(sz, regions, solution, false)

	# Place solution-correct Crowns in rows 1-5, forcing a naked single in row 0.
	# tap_cell cycles Empty→Excluded→Crown, so call it twice per cell.
	for r in range(1, sz):
		var c: int = int(solution[r])
		screen.logic.tap_cell(c, r)  # Empty → Excluded
		screen.logic.tap_cell(c, r)  # Excluded → Crown

	# Enable auto_mark so the hint Crown at (0,0) generates auto-marks for recording.
	screen.logic.auto_mark = true

	# Snapshot recorder state before the hint so we can find the new events.
	var inputs_before := recorder.inputs.size()

	screen._on_hint()

	# --- Verify recorded events ---
	var new_inputs: Array = recorder.inputs.slice(inputs_before)
	var hint_events: Array = new_inputs.filter(func(e): return e["type"] == "hint_applied")
	var excl_events: Array = new_inputs.filter(func(e): return e["type"] == "exclusions_painted")

	assert_false(hint_events.is_empty(),
			"_on_hint() must record a hint_applied event")
	if hint_events.is_empty():
		return
	var hint_payload: Dictionary = hint_events[0]["payload"]
	assert_eq(hint_payload.get("col", -1), 0,
			"hint_applied col must be 0 (crown position in row 0)")
	assert_eq(hint_payload.get("row", -1), 0,
			"hint_applied row must be 0")
	assert_eq(hint_payload.get("new_state", -1), CrownGridLogic.CELL_CROWN,
			"hint_applied new_state must be CELL_CROWN")

	assert_false(excl_events.is_empty(),
			"Crown hint with auto_mark=true must also record an exclusions_painted event")

	# --- Verify replay faithfully reproduces the hint ---
	var board: CrownGridBoard = autofree(CrownGridBoard.new())
	board.setup(sz, regions)

	var adapter := CrownGridReplayAdapter.new()
	for evt in new_inputs:
		var frame := {"input_event": {"type": evt["type"], "payload": evt["payload"]}}
		adapter.apply_frame(frame, board)

	# The crown at (col=0, row=0) must be reflected in board.cell_states.
	assert_eq(int(board.cell_states[0 * sz + 0]), CrownGridLogic.CELL_CROWN,
			"Replayed board must show CELL_CROWN at (0,0) after hint_applied frame")

	# All cells in col 0 except row 0 must be CELL_EXCLUDED after exclusions_painted.
	for r in range(1, sz):
		assert_eq(int(board.cell_states[r * sz + 0]), CrownGridLogic.CELL_EXCLUDED,
				"Column-0 cell in row %d must be CELL_EXCLUDED after auto-mark replay" % r)


func test_classic_hint_displays_reason_highlights_cells_and_survives_palette_switch() -> void:
	var recorder := MockRecorder.new()
	var screen := _mount_screen(recorder)
	var gen := CrownGridGenerator.generate(CrownGridGenerator.TIER_EASY, 42)
	screen._tier = CrownGridGenerator.TIER_EASY
	screen._tier_size = int(gen["size"])
	screen.logic.init_new_game(int(gen["size"]), gen["regions"], gen["solution"], false)
	screen.begin_session({}, 42)

	screen._on_hint()
	var status := screen.get_node("%Status") as Label
	assert_eq(screen.logic.hints_used, 1)
	assert_false(status.text.is_empty())
	assert_false(status.text.contains(" 0"), "Hint reason must use 1-based coordinates, got: %s" % status.text)
	assert_false(status.text.contains("Vector2i"), "Hint reason must not expose raw Vector2i, got: %s" % status.text)
	assert_false(screen.board.hint_cells.is_empty(), "Classic hint must highlight affected cells")

	var expected_text := status.text
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	var secondary := Color(0.2, 1.3, 0.7)
	var idx := palette.add_custom_palette("Crown hint test", Color("121024"), Color(1.2, 1.0, 0.3), secondary, Color.RED)
	palette.active_custom_palette_index = idx
	AppTheme.set_theme_mode("custom")
	assert_eq(status.text, expected_text)
	assert_eq(status.get_theme_color("font_color"), secondary.clamp())
	palette.remove_custom_palette(idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)

	# Next move clears hint highlight and restores standard instructions.
	screen._on_cell_tapped(Vector2i(0, 0))
	assert_true(screen.board.hint_cells.is_empty())
	assert_ne(status.text, expected_text)


func test_double_crown_hint_reason_survives_palette_switch() -> void:
	var recorder := MockRecorder.new()
	var screen := _mount_screen(recorder)
	var gen := DoubleCrownGenerator.generate(0, 42)
	screen.logic.init_new_game(gen.size, gen.regions, gen.solution, true, CrownGridLogic.ASSISTANCE_FREE,
			CrownGridLogic.RULE_DOUBLE)
	screen.begin_session({}, 42)
	screen._on_hint()
	var status := screen.get_node("%Status") as Label
	var expected_text := status.text
	assert_false(expected_text.is_empty())
	assert_false(screen.board.hint_cells.is_empty())

	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	var secondary := Color(0.35, 1.25, 0.95)
	var idx := palette.add_custom_palette("Double hint test", Color("121024"), Color(1.2, 1.0, 0.3), secondary, Color.RED)
	palette.active_custom_palette_index = idx
	AppTheme.set_theme_mode("custom")
	assert_eq(status.text, expected_text)
	assert_eq(status.get_theme_color("font_color"), secondary.clamp())
	palette.remove_custom_palette(idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)
