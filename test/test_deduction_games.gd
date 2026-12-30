extends GutTest

const ROOT := "user://test_deduction_games/"
const GAMES := ["bridges", "slitherlink", "skyscrapers"]
const ReplayStore := preload("res://scripts/autoload/replay_system.gd")
const SaveStore := preload("res://scripts/autoload/game_save_manager.gd")
const StatsStore := preload("res://scripts/autoload/game_stats_manager.gd")

var _replays: ReplayStore
var _saves: SaveStore
var _stats: StatsStore
var _submission_enabled: bool


func before_each() -> void:
	_submission_enabled = PlayerIdentity.leaderboard_data_enabled
	PlayerIdentity.leaderboard_data_enabled = false
	_replays = ReplayStore.new()
	_replays.active_replay_path = ROOT + "active.json"
	_replays.replays_dir = ROOT
	_replays.index_path = ROOT + "index.json"
	_replays.legacy_replays_path = ROOT + "legacy.json"
	add_child_autofree(_replays)
	_saves = autofree(SaveStore.new())
	_saves.save_path = ROOT + "saves.cfg"
	_stats = autofree(StatsStore.new())
	_stats.save_path = ROOT + "stats.cfg"


func after_each() -> void:
	PuzzlePrefetchCache.clear()
	PlayerIdentity.leaderboard_data_enabled = _submission_enabled
	var dir := DirAccess.open(ROOT)
	if dir:
		for filename in dir.get_files():
			DirAccess.remove_absolute(ROOT + filename)
		DirAccess.remove_absolute(ROOT)


func _screen(entry: GameEntry) -> DeductionGameScreen:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var scene := load(entry.menu_config.game_scene_path) as PackedScene
	var screen := scene.instantiate() as DeductionGameScreen
	screen._recorder = _replays
	screen._storage = _replays
	screen._stats = _stats
	viewport.add_child(screen)
	screen._save_adapter._store = _saves
	screen.set_process(false)
	return screen


func _wait_initialized(screen: DeductionGameScreen, timeout_ms := 10000) -> void:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not screen._is_initialized() and Time.get_ticks_msec() < deadline:
		await wait_process_frames(1)
	assert_true(screen._is_initialized(), "Async puzzle generation must complete")


func test_menu_launch_pause_and_layout(game = use_parameters(GAMES)) -> void:
	var entry := GameRegistry.get_entry(game)
	var menu := (load(entry.menu_scene_path) as PackedScene).instantiate() as GameMenu
	add_child_autofree(menu)
	var screen := _screen(entry)
	var expected_modes := entry.menu_config.leaderboard_modes
	for tier in expected_modes.size():
		menu.get_node("%TierButton").selected = tier
		var entries := menu._get_leaderboard_entries()
		assert_eq(entries.modes[entries.selected_index], expected_modes[tier])
		screen.launch(menu._build_launch_params(menu._get_current_option_value()))
		await _wait_initialized(screen)
		assert_eq(screen.logic.tier, tier)
		assert_same(screen.board.puzzle, screen.logic)
		screen.get_node("%PauseButton").pressed.emit()
		assert_false(screen.board.visible)
		assert_true(screen.get_node("%HintButton").disabled)
		assert_true(screen.get_node("%SecondTool").disabled)
		screen.get_node("%HintButton").pressed.emit()
		assert_eq(screen.logic.values, screen.logic.initial)
		screen.get_node("%PauseButton").pressed.emit()
		assert_true(screen.board.visible)
		for size: Vector2i in [Vector2i(390, 844), Vector2i(1280, 844)]:
			screen.get_viewport().size = size
			await wait_process_frames(3)
			var bounds := Rect2(Vector2.ZERO, size)
			assert_true(bounds.encloses(screen.board.get_global_rect()))
			assert_true(bounds.encloses(screen.get_node("%Deck").get_global_rect()))
			assert_gt(screen.board.grid_rect().size.x, 300.0)


func test_keyboard_moves_and_undo_use_the_same_history(game = use_parameters(GAMES)) -> void:
	var screen := _screen(GameRegistry.get_entry(game))
	screen.start_new_game(1, 42)
	await _wait_initialized(screen)
	var viewport := screen.get_viewport()
	screen.board.grab_focus()
	viewport.push_input(GutInputFactory.key_down(KEY_RIGHT), true)
	viewport.push_input(GutInputFactory.key_down(KEY_1 if game == "skyscrapers" else KEY_SPACE), true)
	assert_eq(screen.logic.values[1], 1)
	var undo := GutInputFactory.key_down(KEY_Z)
	undo.command_or_control_autoremap = true
	viewport.push_input(undo, true)
	assert_eq(screen.logic.values, screen.logic.initial)
	assert_true(screen.logic.history.can_redo())


func test_resume_with_redo_timed_win_and_scrub(game = use_parameters(GAMES)) -> void:
	var entry := GameRegistry.get_entry(game)
	var screen := _screen(entry)
	screen.start_new_game(1, 0)
	await _wait_initialized(screen)
	screen.elapsed_time = 65.5
	screen.get_node("%HintButton").pressed.emit()
	var first := screen.logic.values.duplicate()
	assert_ne(first, screen.logic.initial)
	assert_false(screen.logic.last_hint_reason.is_empty())
	assert_eq(screen.status.text, screen.logic.last_hint_reason)
	screen.get_node("%FirstTool").pressed.emit()
	assert_eq(screen.logic.values, screen.logic.initial)
	screen.get_node("%UndoButton").pressed.emit()
	var adapter := screen._save_adapter
	var saved := adapter.restore_if_resumable()
	assert_eq(saved.random_seed, 0)
	assert_eq(_saves.get_last_played(), game)
	var player := GameRegistry.create_replay_adapter(game)
	var visual := player.setup_playback(saved) as DeductionBoard
	add_child_autofree(visual)
	player.show_saved_board(saved, visual)
	assert_eq(visual.puzzle.values, first)
	assert_eq(visual.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	var resumed := _screen(entry)
	resumed._try_auto_resume()
	assert_eq(resumed.replay_id, screen.replay_id)
	assert_eq(resumed.elapsed_time, 65.5)
	assert_eq(resumed.logic.hints_used, 1)
	resumed.get_node("%RedoButton").pressed.emit()
	assert_eq(resumed.logic.values, resumed.logic.initial)
	resumed.get_node("%UndoButton").pressed.emit()
	assert_eq(resumed.logic.values, first)
	watch_signals(GameEvents)
	for i in resumed.logic.values.size():
		if resumed.logic.values[i] != resumed.logic.solution[i]:
			resumed.board.move_requested.emit(i, resumed.logic.solution[i])
	assert_true(resumed.logic.is_completed)
	assert_false(adapter.has_save())
	assert_eq(_saves.get_last_played(), "")
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", [game, "challenge", 65.5, resumed.puzzle_code().text()])
	assert_eq(_stats.get_counter(game, "started_t1"), 1)
	assert_eq(_stats.get_counter(game, "completed_t1"), 1)
	assert_eq(_stats.get_counter(game, "best_t1"), 65500)
	assert_eq(_stats.get_counter(game, "completed_t0"), 0)
	var replay := _replays.get_replay_by_id(resumed.replay_id)
	assert_eq(ReplayUI.details(replay), "Challenge")
	var initial := player.get_initial_state(replay)
	if game == "slitherlink":
		assert_eq(resumed.puzzle_code().text(), "SLITHERLINK-1C2-0")
		var viewer := preload("res://scenes/replay_viewer.tscn").instantiate()
		add_child_autofree(viewer)
		viewer._load_replay(JSON.parse_string(JSON.stringify(replay)))
		assert_eq(viewer._practice_code.text(), "SLITHERLINK-1C2-0")
	player.reset_to_state(initial, visual)
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_eq(visual.puzzle.values, resumed.logic.values)
	assert_true(visual.puzzle.is_completed)
	player.reset_to_state(initial, visual)
	assert_eq(visual.puzzle.values, visual.puzzle.initial)
	player.apply_frame(replay.frames[0], visual)
	assert_eq(visual.puzzle.values, first)
	var practice := (adapter as DeductionSaveAdapter).decode(player.practice_state(visual))
	assert_eq(practice.values, first)
	assert_eq(practice.hints_used, 0)
	assert_true(practice.undo())
	assert_eq(visual.puzzle.values, first)


func test_unsupported_generator_cannot_be_resumed_as_a_different_puzzle() -> void:
	var adapter := SlitherlinkSaveAdapter.new(_saves)
	var save := SlitherlinkGenerator.generate(0, 42).serialize()
	save.merge({"random_seed": 42, "elapsed_time": 15.0, "generator_version": 2})
	adapter.save(save)
	assert_true(adapter.can_resume())
	for invalid in [0, 3, "2"]:
		save.generator_version = invalid
		adapter.save(save)
		assert_false(adapter.can_resume())


func test_resume_without_recording_keeps_prior_undo_and_rejects_invalid_history() -> void:
	var model := SlitherlinkGenerator.generate(0, 42, Callable(), true)
	model.move(0, SlitherlinkLogic.CROSS)
	var save := model.serialize()
	save.merge({"random_seed": 42, "elapsed_time": 15.0, "replay_id": "missing"})
	var adapter := SlitherlinkSaveAdapter.new(_saves)
	adapter.save(save)
	var screen := _screen(GameRegistry.get_entry("slitherlink"))
	screen._try_auto_resume()
	assert_eq(screen.puzzle_code().text(), "SLITHERLINK-0C-42")
	screen.get_node("%UndoButton").pressed.emit()
	var replay := _replays.finish_session("abandoned", 0, screen.elapsed_time)
	assert_eq(ReplayUI.details(replay), "Starter")
	var player := SlitherlinkReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as DeductionBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	assert_eq(visual.puzzle.values[0], SlitherlinkLogic.CROSS)
	player.apply_frame(replay.frames[0], visual)
	assert_eq(visual.puzzle.values, model.initial)
	for invalid in [[], [1.5, 1], [0, 2], [0, 0], [model.values.size(), 1]]:
		save.actions = [invalid]
		assert_null(adapter.decode(save))
	save.actions = []
	assert_null(adapter.decode(save), "Cursor beyond last edit")
	for i in model.solution.size():
		if model.solution[i] == SlitherlinkLogic.LINE:
			save.actions.append([i, SlitherlinkLogic.LINE])
	save.cursor = save.actions.size()
	assert_null(adapter.decode(save), "Already solved")


func test_slitherlink_touch_stroke_is_one_checkpoint_save_and_replay_move() -> void:
	var entry := GameRegistry.get_entry("slitherlink")
	var screen := _screen(entry)
	screen.start_new_game(0, 42)
	await _wait_initialized(screen)
	var board := screen.board as SlitherlinkBoard
	var viewport := screen.get_viewport()
	var transform := board.get_global_transform_with_canvas()
	var grid := board.grid_rect()
	var step := grid.size.x / (board.logic.size + 1)
	var checkpoint := screen.get_node("%SecondTool") as Button
	checkpoint.pressed.emit()
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = transform * board._dot_position(0, grid, step)
	viewport.push_input(touch, true)
	var drag := InputEventScreenDrag.new()
	for dot in [3, 1, 6]:
		drag.position = transform * board._dot_position(dot, grid, step)
		viewport.push_input(drag, true)
	assert_eq(board.logic.values, board.logic.initial)
	assert_eq(board.logic.history.undo_size(), 0)
	touch.pressed = false
	touch.position = transform * board._dot_position(7, grid, step)
	touch.index = 1
	viewport.push_input(touch, true)
	assert_eq(board.logic.history.undo_size(), 0)
	touch.index = 0
	viewport.push_input(touch, true)
	var after := board.logic.values.duplicate()
	assert_eq(after.count(SlitherlinkLogic.LINE), 3)
	assert_eq(after[board.logic.edge_between(0, 1)], SlitherlinkLogic.LINE)
	assert_eq(after[board.logic.edge_between(1, 6)], SlitherlinkLogic.LINE)
	assert_eq(after[board.logic.edge_between(6, 7)], SlitherlinkLogic.LINE)
	assert_eq(board.logic.history.undo_size(), 1)
	checkpoint.pressed.emit()
	assert_eq(board.logic.values, board.logic.initial)
	var resumed := _screen(entry)
	resumed._try_auto_resume()
	assert_eq(resumed.logic.history.checkpoint_depth(), 0)
	resumed.get_node("%RedoButton").pressed.emit()
	assert_eq(resumed.logic.values, after)
	var replay := _replays.finish_session("abandoned", 0, resumed.elapsed_time)
	assert_eq(replay.frames.size(), 3)
	var player := SlitherlinkReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as SlitherlinkBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	for i in replay.frames.size():
		var frame: Dictionary = JSON.parse_string(JSON.stringify(replay.frames[i]))
		assert_has(player.get_visual_event_types(), frame.input_event.type)
		assert_true(player.should_include_frame(frame))
		player.apply_frame(frame, visual, true)
		assert_eq(visual.logic.values, visual.logic.initial if i == 1 else after)


func test_skyscrapers_hold_and_shift_arrow_show_a_temporary_read_only_view() -> void:
	var screen := _screen(GameRegistry.get_entry("skyscrapers"))
	screen.start_new_game(1, 42)
	await _wait_initialized(screen)
	var board := screen.board as SkyscrapersBoard
	var city := screen.logic as SkyscrapersLogic
	var clue := city.clues.find(city.clues.max())
	var line := city.lines[clue]
	board.move_requested.emit(line[0], 2)
	board.move_requested.emit(line[1], 1)
	board.note_requested.emit(line[2], 4)
	board.refresh(line[0], "Keep this hint")
	var before := city.serialize()
	var rect := board._city_rect()
	var point := board._clue_center(clue, rect, rect.size.x / city.n)
	var viewport := screen.get_viewport()
	var transform := board.get_global_transform_with_canvas()
	viewport.push_input(GutInputFactory.mouse_left_button_down(transform * point), true)
	assert_string_contains(screen.status.text, "+ Visible: 2")
	assert_string_contains(screen.status.text, "- Blocked: 1")
	viewport.push_input(GutInputFactory.mouse_left_button_up(transform * rect.get_center()), true)
	assert_eq(screen.status.text, "Keep this hint")
	var touch := InputEventScreenTouch.new()
	touch.position = point
	touch.pressed = true
	board._gui_input(touch)
	assert_eq(board._view_clue, clue)
	touch.pressed = false
	touch.canceled = true
	board._gui_input(touch)
	assert_eq(screen.status.text, "Keep this hint")
	var key := GutInputFactory.key_down([KEY_UP, KEY_RIGHT, KEY_DOWN, KEY_LEFT][clue / city.n])
	key.shift_pressed = true
	viewport.push_input(key, true)
	assert_eq(board._view_clue, clue)
	viewport.push_input(GutInputFactory.key_up(key.keycode), true)
	assert_eq(screen.status.text, "Keep this hint")
	assert_eq(board.highlight, line[0])
	assert_eq(board._selected, line[0])
	assert_eq(city.serialize(), before)
	var replay := _replays.finish_session("abandoned", 0, screen.elapsed_time)
	assert_eq(replay.frames.size(), 3, "Two heights and a note, no view events")


func test_largest_tier_save_resume_replay_and_leaderboard(game = use_parameters(GAMES)) -> void:
	const GameCardScript := preload("res://scripts/menu/game_card.gd")
	var entry := GameRegistry.get_entry(game)
	var max_tier := entry.menu_config.leaderboard_modes.size() - 1
	var mode_key := entry.menu_config.leaderboard_modes[max_tier]
	var screen := _screen(entry)
	screen.start_new_game(max_tier, 7)
	await _wait_initialized(screen)
	assert_eq(screen.logic.tier, max_tier)
	screen.elapsed_time = 123.25
	if game == "skyscrapers":
		var six_idx := screen.logic.solution.find(6)
		assert_gte(six_idx, 0)
		screen.board.move_requested.emit(six_idx, 6)
		assert_eq(screen.logic.values[six_idx], 6)
	else:
		screen.get_node("%HintButton").pressed.emit()
	var after_first := screen.logic.values.duplicate()
	var saved := screen._save_adapter.restore_if_resumable()
	assert_false(saved.is_empty())
	assert_eq(int(saved.tier), max_tier)
	assert_true(GameCardScript.save_details(saved, entry.menu_config).begins_with(mode_key.capitalize()))

	var resumed := _screen(entry)
	resumed._try_auto_resume()
	assert_eq(resumed.logic.tier, max_tier)
	assert_eq(resumed.logic.values, after_first)
	watch_signals(GameEvents)
	for i in resumed.logic.values.size():
		if resumed.logic.values[i] != resumed.logic.solution[i]:
			resumed.board.move_requested.emit(i, resumed.logic.solution[i])
	assert_true(resumed.logic.is_completed)
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", [game, mode_key, 123.25, resumed.puzzle_code().text()])
	assert_eq(_stats.get_counter(game, "started_t%d" % max_tier), 1)
	assert_eq(_stats.get_counter(game, "completed_t%d" % max_tier), 1)
	assert_eq(_stats.get_counter(game, "best_t%d" % max_tier), 123250)

	var replay := _replays.get_replay_by_id(resumed.replay_id)
	assert_eq(ReplayUI.details(replay), mode_key.capitalize())
	var player := GameRegistry.create_replay_adapter(game) as DeductionReplayAdapter
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as DeductionBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	for frame in replay.frames:
		assert_true(player.should_include_frame(frame))
		player.apply_frame(frame, visual, true)
	assert_eq(visual.puzzle.values, resumed.logic.values)
	assert_true(visual.puzzle.is_completed)


func test_skyscrapers_rejects_tier_three_in_launch_and_save_decode() -> void:
	var entry := GameRegistry.get_entry("skyscrapers")
	var screen := _screen(entry)
	screen.start_new_game(3, 1)
	assert_null(screen.logic)
	assert_false(screen._generator.is_running())
	var game := SkyscrapersGenerator.generate(2, 1)
	var bad_save := game.serialize()
	bad_save.tier = 3
	assert_null(screen._save_adapter.decode(bad_save))


func test_palette_switch_preserves_board_state_and_hint_role_on_largest_tier(game = use_parameters(GAMES)) -> void:
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	var entry := GameRegistry.get_entry(game)
	var max_tier := entry.menu_config.leaderboard_modes.size() - 1
	var screen := _screen(entry)
	screen.start_new_game(max_tier, 11)
	await _wait_initialized(screen)
	screen.get_node("%HintButton").pressed.emit()
	var before := screen.logic.values.duplicate()
	var expected_highlight := screen.board.highlight
	var expected_reason := screen.logic.last_hint_reason
	assert_false(expected_reason.is_empty())
	assert_eq(screen.status.text, expected_reason)
	for bg in [Color("0f1024"), Color("f6f8fc")]:
		var accent := Color("ffe37a") if bg == Color("0f1024") else Color("173a8a")
		var secondary := Color("66f2df") if bg == Color("0f1024") else Color("6a2ca0")
		var conflict := Color("ff6e89") if bg == Color("0f1024") else Color("b01638")
		var idx := palette.add_custom_palette("DeductionTest", bg, accent, secondary, conflict)
		palette.active_custom_palette_index = idx
		AppTheme.set_theme_mode("custom")
		await wait_process_frames(2)
		assert_eq(screen.logic.values, before)
		assert_eq(screen.board.highlight, expected_highlight)
		assert_eq(screen.status.text, expected_reason)
		assert_eq(screen.status.get_theme_color("font_color"), secondary)
		assert_eq(screen.get_node("%Title").get_theme_color("font_color"), accent)
		palette.remove_custom_palette(idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)


func test_checkpoint_revert_redo_save_and_replay(game = use_parameters(GAMES)) -> void:
	var entry := GameRegistry.get_entry(game)
	var screen := _screen(entry)
	screen.start_new_game(0, 19)
	await _wait_initialized(screen)
	var cp_btn := screen.get_node("%SecondTool") as Button
	assert_eq(cp_btn.text, "Checkpoint")

	# Make one initial move, then bookmark a checkpoint.
	screen.get_node("%HintButton").pressed.emit()
	var at_cp := screen.logic.values.duplicate()
	cp_btn.pressed.emit()
	assert_true(screen.logic.history.has_checkpoint())
	assert_eq(screen.logic.history.checkpoint_depth(), 1)
	assert_eq(cp_btn.text, "Unmark")

	# Make two more moves on the branch.
	screen.get_node("%HintButton").pressed.emit()
	screen.get_node("%HintButton").pressed.emit()
	var after_branch := screen.logic.values.duplicate()
	assert_ne(after_branch, at_cp)
	assert_true(screen.logic.history.can_revert_to_checkpoint())
	assert_eq(cp_btn.text, "Revert")

	# Save and resume preserves the checkpoint depth.
	var resumed := _screen(entry)
	resumed._try_auto_resume()
	assert_true(resumed.logic.history.can_revert_to_checkpoint())
	assert_eq(resumed.logic.history.checkpoint_depth(), 1)
	var resumed_cp := resumed.get_node("%SecondTool") as Button
	assert_eq(resumed_cp.text, "Revert")

	# Revert unwinds back to checkpoint depth while keeping Redo available.
	resumed_cp.pressed.emit()
	assert_eq(resumed.logic.values, at_cp)
	assert_eq(resumed.logic.history.undo_size(), 1)
	assert_true(resumed.logic.history.can_redo())
	assert_eq(resumed_cp.text, "Unmark")

	# Redo steps back into the explored branch.
	resumed.get_node("%RedoButton").pressed.emit()
	resumed.get_node("%RedoButton").pressed.emit()
	assert_eq(resumed.logic.values, after_branch)
	assert_eq(resumed_cp.text, "Revert")

	# Revert again, then tap Unmark to clear checkpoint.
	resumed_cp.pressed.emit()
	resumed_cp.pressed.emit()
	assert_false(resumed.logic.history.has_checkpoint())
	assert_eq(resumed_cp.text, "Checkpoint")

	# Replay playback of emitted undo_applied events stays valid and accurate.
	var replay := _replays.finish_session("abandoned", 0, resumed.elapsed_time)
	var player := GameRegistry.create_replay_adapter(game) as DeductionReplayAdapter
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as DeductionBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	for frame in replay.frames:
		assert_true(player.should_include_frame(frame))
		player.apply_frame(frame, visual, true)
	assert_eq(visual.puzzle.values, at_cp)


func test_skyscrapers_notes_button_shortcut_replay_and_portrait_layout() -> void:
	var entry := GameRegistry.get_entry("skyscrapers")
	var screen := _screen(entry)
	screen.start_new_game(2, 5)
	await _wait_initialized(screen)
	var viewport := screen.get_viewport()
	viewport.size = Vector2i(390, 844)
	await wait_process_frames(3)
	var deck_rect: Rect2 = (screen.get_node("%Deck") as Control).get_global_rect()
	assert_true(Rect2(Vector2.ZERO, Vector2(390, 844)).encloses(deck_rect))
	for btn_name in ["%FirstTool", "%SecondTool", "%NotesButton"]:
		var btn := screen.get_node(btn_name) as Button
		assert_true(btn.visible)
		assert_true(deck_rect.encloses(btn.get_global_rect()), "%s must fit inside 390px deck" % btn_name)
		assert_lte(btn.get_combined_minimum_size().x, btn.size.x + 0.5, "%s must not clip at 390px" % btn_name)

	var notes_btn := screen.get_node("%NotesButton") as Button
	var city := screen.logic as SkyscrapersLogic
	var city_board := screen.board as SkyscrapersBoard
	assert_false(notes_btn.button_pressed)
	assert_false(city_board.notes_mode)

	# Press N shortcut to toggle Notes mode on, then enter candidates 2 and 6.
	city_board.grab_focus()
	viewport.push_input(GutInputFactory.key_down(KEY_N), true)
	assert_true(notes_btn.button_pressed)
	assert_true(city_board.notes_mode)
	var target := city_board._selected
	assert_gte(target, 0)
	viewport.push_input(GutInputFactory.key_down(KEY_2), true)
	viewport.push_input(GutInputFactory.key_down(KEY_6), true)
	assert_eq(city.note_heights(target), [2, 6])

	# Save and resume preserves pencil marks.
	var resumed := _screen(entry)
	resumed._try_auto_resume()
	var resumed_city := resumed.logic as SkyscrapersLogic
	assert_eq(resumed_city.note_heights(target), [2, 6])

	# Replay playback includes note_edit frames cleanly.
	var replay := _replays.finish_session("abandoned", 0, resumed.elapsed_time)
	var player := SkyscrapersReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as SkyscrapersBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	for frame in replay.frames:
		assert_true(player.should_include_frame(frame))
		player.apply_frame(frame, visual, true)
	assert_eq((visual.puzzle as SkyscrapersLogic).note_heights(target), [2, 6])


func test_async_generation_cancellation_on_exit_does_not_save_partial_board(game = use_parameters(GAMES)) -> void:
	var entry := GameRegistry.get_entry(game)
	var max_tier := entry.menu_config.leaderboard_modes.size() - 1
	var screen := _screen(entry)
	screen.start_new_game(max_tier, 99)
	assert_null(screen.logic)
	screen.get_parent().remove_child(screen)
	await wait_process_frames(2)
	assert_false(screen._generator.is_running())
	assert_null(screen.logic)
	assert_false(screen._save_adapter.has_save())
	screen.free()
