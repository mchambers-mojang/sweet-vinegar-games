extends GutTest

const GAME := preload("res://scenes/pipes_game.tscn")
const TEST_ROOT := "user://test_pipes/"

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


func test_menu_code_describes_saved_board_and_rejects_bare_numbers() -> void:
	var data := PipesLogic.new(PipesGenerator.generate(4, 1403)).serialize()
	data.merge({"elapsed_time": 11.0, "random_seed": 1403})
	PipesSaveAdapter.new().save(data)
	var menu := load(Scenes.PIPES_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	menu.get_node("%PuzzleCodeButton").pressed.emit()
	var dialog := menu.find_children("*", "AcceptDialog", true, false).front() as PuzzleCodeDialog
	assert_string_contains(dialog.find_child("CopyPuzzleCode", true, false).text, "PIPES-4C-1403")
	var input := dialog.find_child("PuzzleCodeInput", true, false) as LineEdit
	input.text = "42"
	input.text_changed.emit(input.text)
	assert_true(dialog.get_ok_button().disabled)
	input.text = "pipes-6w-42"
	input.text_changed.emit(input.text)
	assert_false(dialog.get_ok_button().disabled)
	assert_false(dialog.find_child("CopyPuzzleCode", true, false).is_visible_in_tree())
	assert_not_null(dialog.find_children("*", "PipesBoard", true, false).front())


func test_replacing_a_saved_board_still_offers_the_unseen_guide() -> void:
	var data := PipesLogic.new(PipesGenerator.generate(4, 42)).serialize()
	data.merge({"elapsed_time": 2.0, "random_seed": 42})
	PipesSaveAdapter.new().save(data)
	var menu := load(Scenes.PIPES_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	menu.get_node("%NewGameButton").pressed.emit()
	var prompt := menu.find_children("*", "ConfirmationDialog", false, false).front() as ConfirmationDialog
	assert_true(GameSaveManager.has_saved_game("pipes"))
	prompt.confirmed.emit()
	SceneTransition.cancel_transition()
	assert_false(GameSaveManager.has_saved_game("pipes"))
	assert_eq(menu.find_children("*", "MicroTutorial", true, false).size(), 1)


func test_code_practice_leaves_existing_save_replay_and_stats_untouched() -> void:
	var original = _screen()
	original.start_new_game(4, 1403)
	await wait_until(func() -> bool: return original._is_initialized(), 4.0)
	original._on_tile_tapped(0, false)
	original._on_pause()
	var copy := original.find_child("CopyPuzzleCode", true, false) as Button
	assert_string_contains(copy.accessibility_name, "PIPES-4C-1403")
	var saved := GameSaveManager.load_game("pipes")
	var replay: Dictionary = _replay._active_replay.duplicate(true)
	var recent := GameSaveManager.get_recent_played()
	original.queue_free()
	await wait_process_frames(1)

	watch_signals(GameEvents)
	var practice = _screen()
	practice.launch_practice(PuzzleCode.parse("PIPES-6W-42"), Scenes.GAME_PICKER)
	await wait_until(func() -> bool: return practice._is_initialized(), 4.0)
	assert_eq(practice.logic.puzzle.initial_masks, PipesGenerator.generate(6, 42, Callable(), PipesPuzzle.RULE_TORUS).initial_masks)
	assert_eq(practice.random_seed, 42)
	assert_false(practice.is_timer_started())
	practice._on_tile_tapped(2, true)
	assert_true(practice.is_timer_started())
	practice._on_pause()
	assert_string_contains(practice.find_child("CopyPuzzleCode", true, false).text, "PIPES-6W-42")
	practice._on_back()
	var leave := practice.find_children("*", "AcceptDialog", true, false).front() as GameDialog
	assert_eq(leave.title, "Leave practice?")
	leave.confirmed.emit()
	await wait_process_frames(1)
	practice._on_pause()
	for i in 40:
		if practice.logic.is_completed:
			break
		practice._on_hint()
	assert_true(practice.logic.is_completed)
	await wait_seconds(0.6)
	var win := practice.find_children("*", "AcceptDialog", true, false).front() as GameDialog
	assert_string_contains(win.find_child("CopyPuzzleCode", true, false).text, "PIPES-6W-42")
	assert_false(win.find_children("*", "Button", true, false).any(func(b: Button) -> bool: return b.text == "Save Replay"))
	assert_signal_not_emitted(GameEvents, "game_started")
	assert_signal_not_emitted(GameEvents, "game_ended")
	assert_signal_not_emitted(GameEvents, "move_made")
	assert_signal_not_emitted(GameEvents, "leaderboard_score_ready")
	assert_eq(GameStatsManager.get_counter("general", "games_played"), 1)
	assert_eq(GameStatsManager.get_counter("pipes", "completed_torus_s6"), 0)
	assert_eq(GameSaveManager.load_game("pipes"), saved)
	assert_eq(GameSaveManager.get_recent_played(), recent)
	assert_eq(_replay._active_replay, replay)


func test_custom_light_and_dark_palettes_update_loop_and_hint_without_switching_tools() -> void:
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	AppTheme.set_theme_mode("light")

	var screen = _screen()
	screen.lock_button.button_pressed = true
	var sol := PipesGenerator._build_fallback_tree(4, 10)
	var cur := sol.duplicate()
	cur[0] = PipesPuzzle.EAST | PipesPuzzle.SOUTH
	cur[1] = PipesPuzzle.WEST | PipesPuzzle.SOUTH
	cur[4] = PipesPuzzle.NORTH | PipesPuzzle.EAST
	cur[5] = PipesPuzzle.NORTH | PipesPuzzle.WEST
	screen.logic = PipesLogic.new(PipesPuzzle.new(4, 10, sol, cur), cur)
	screen._setup_game({})
	assert_string_contains(screen.status.text, "Closed loop")
	remove_child(screen)

	# Dark custom palette (bloom active)
	var dark_accent := Color(0.3, 1.5, 1.4)
	var dark_sec := Color(1.5, 1.2, 0.2)
	var dark_err := Color(1.6, 0.2, 0.3)
	var dark_idx := palette.add_custom_palette("Pipes Dark", Color("090d1f"), dark_accent, dark_sec, dark_err)
	palette.active_custom_palette_index = dark_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_true(AppTheme.uses_glow())
	assert_eq(screen.status.get_theme_color("font_color"), dark_err.clamp())
	assert_true(screen.lock_button.button_pressed)
	remove_child(screen)

	# Light custom palette (bloom off)
	var light_accent := Color("0a4b8f")
	var light_sec := Color("7d3a00")
	var light_err := Color("b8142c")
	var light_idx := palette.add_custom_palette("Pipes Light", Color("f6f3ec"), light_accent, light_sec, light_err)
	palette.active_custom_palette_index = light_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_false(AppTheme.uses_glow())
	assert_eq(screen.status.get_theme_color("font_color"), light_err)
	assert_true(screen.lock_button.button_pressed)

	palette.remove_custom_palette(light_idx)
	palette.remove_custom_palette(dark_idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)


func test_size_selection_launch_mouse_touch_and_pause() -> void:
	var menu := load(Scenes.PIPES_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	var options := menu.get_node("%SizeButton") as MenuChoices
	options.selected = 2
	assert_eq(menu._get_leaderboard_entries().selected_index, 2)

	var screen = _screen()
	screen.launch(menu._build_launch_params(menu._get_current_option_value()))
	var deadline := Time.get_ticks_msec() + 4000
	while not screen._is_initialized() and Time.get_ticks_msec() < deadline:
		await wait_process_frames(1)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	await wait_process_frames(2)

	var board: PipesBoard = screen.board
	var logic: PipesLogic = screen.logic
	assert_eq(logic.puzzle.size, 8)
	var grid := board.grid_rect()
	assert_gt(grid.size.x, 0.0)

	# Right-click toggles Lock directly.
	var pos := board.cell_rect(0).get_center()
	var rclick := InputEventMouseButton.new()
	rclick.position = pos
	rclick.pressed = true
	rclick.button_index = MOUSE_BUTTON_RIGHT
	board._gui_input(rclick)
	assert_eq(logic.locked[0], 1)

	# Emulated mouse must not toggle again.
	rclick.device = InputEvent.DEVICE_ID_EMULATION
	board._gui_input(rclick)
	assert_eq(logic.locked[0], 1)

	# Touch on unlocked tile 1 rotates it 90 degrees clockwise.
	var before := logic.masks[1]
	var touch := InputEventScreenTouch.new()
	touch.position = board.cell_rect(1).get_center()
	touch.pressed = true
	board._gui_input(touch)
	assert_eq(logic.masks[1], PipesPuzzle.rotate_mask(before, 1))

	# Pause hides board and disables controls.
	screen.pause_button.pressed.emit()
	assert_false(board.visible)
	assert_true(screen.undo_button.disabled)
	assert_true(screen.hint_button.disabled)
	screen.pause_button.pressed.emit()
	assert_true(board.visible)


func test_save_validation_rejects_malformed_shapes_and_completed_boards() -> void:
	var logic := PipesLogic.new(PipesGenerator.generate(4, 42))
	logic.rotate(0, 1)
	var data := logic.serialize()
	data.merge({"elapsed_time": 11.0, "random_seed": 42})
	var adapter := PipesSaveAdapter.new()
	adapter.save(data)
	assert_true(adapter.can_resume())

	# Invalid mask shape (4-way cross 15 is forbidden).
	var bad := data.duplicate(true)
	bad["masks"][0] = 15
	adapter.save(bad)
	assert_false(adapter.can_resume())

	# Invalid lock flag
	bad = data.duplicate(true)
	bad["locked"][0] = 2
	adapter.save(bad)
	assert_false(adapter.can_resume())

	# Completed board must not resume
	bad = data.duplicate(true)
	bad["masks"] = Array(logic.puzzle.solution_masks)
	adapter.save(bad)
	assert_false(adapter.can_resume())


func test_resume_win_leaderboard_stats_and_replay_seek() -> void:
	var screen = _screen()
	screen.start_new_game(4, 42)
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	var puzzle: PipesPuzzle = screen.logic.puzzle
	screen.elapsed_time = 19.25
	screen._on_tile_tapped(0, true)
	screen._on_hint()
	var saved := PipesSaveAdapter.new().restore_if_resumable()
	assert_false(saved.is_empty())
	assert_eq(GameSaveManager.get_last_played(), "pipes")

	screen.queue_free()
	await wait_process_frames(1)
	screen = _screen()
	screen.resume_game(saved)
	assert_eq(screen.elapsed_time, 19.25)
	assert_eq(screen.logic.hints_used, 1)
	assert_eq(GameStatsManager.get_counter("pipes", "started_s4"), 1)

	watch_signals(GameEvents)
	var guard := 0
	while not screen.logic.is_completed and guard < 32:
		screen._on_hint()
		guard += 1
	assert_true(screen.logic.is_completed)
	assert_false(PipesSaveAdapter.new().has_save())
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["pipes", "4", 19.25, "PIPES-4C-42"])
	assert_eq(GameStatsManager.get_counter("pipes", "completed_s4"), 1)
	assert_eq(GameStatsManager.get_counter("pipes", "best_s4"), 19250)

	# Replay playback + backward scrub check.
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	var player := PipesReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as PipesBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_eq(visual.logic.masks, screen.logic.masks)
	assert_true(visual.logic.is_completed)
	player.reset_to_state(initial, visual)
	assert_false(visual.logic.is_completed)
	assert_eq(visual._visual_angles[0], 0.0)
	await wait_seconds(0.6)
	assert_eq(screen.find_children("*", "AcceptDialog", true, false).size(), 1)


func test_torus_menu_persists_variant_updates_help_leaderboards_abandons_and_prefetch() -> void:
	var menu := load(Scenes.PIPES_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	await wait_process_frames(2)

	var mode_choices := menu.get_node("%ModeButton") as MenuChoices
	var size_choices := menu.get_node("%SizeButton") as MenuChoices
	assert_eq(mode_choices.selected, PipesPuzzle.RULE_CLASSIC)
	assert_eq(menu._get_help_topic(), "pipes")

	# Switch to Wrap-Around (Torus) and 6x6
	mode_choices.get_child(PipesPuzzle.RULE_TORUS).pressed.emit()
	size_choices.get_child(1).pressed.emit()
	assert_eq(menu._get_help_topic(), "pipes_torus")
	assert_not_null(HowToPlay._load_help(menu._get_help_topic()))
	var params: LaunchParams = menu._build_launch_params(menu._get_current_option_value())
	assert_eq(params.option_value, 6)
	assert_eq(params.rule_set, PipesPuzzle.RULE_TORUS)

	var lb: Dictionary = menu._get_leaderboard_entries()
	assert_eq(Array(lb.modes), ["4", "6", "8", "torus_4", "torus_6", "torus_8", "split_4", "split_6", "split_8"])
	assert_eq(lb.modes[lb.selected_index], "torus_6")

	# Prefetch cache warms keyed by (size, rule_set)
	var expected_key := PuzzlePrefetchCache.make_key("pipes", 6, PipesPuzzle.RULE_TORUS)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(expected_key), 4.0)
	assert_true(PuzzlePrefetchCache.has_ready(expected_key), "PipesMenu must prefetch active (size, rule_set)")

	# Re-opening PipesMenu restores persisted Torus choice from PlatformSettings
	menu.queue_free()
	await wait_process_frames(1)
	var reopened := load(Scenes.PIPES_MENU).instantiate() as GameMenu
	add_child_autofree(reopened)
	await wait_process_frames(2)
	assert_eq((reopened.get_node("%ModeButton") as MenuChoices).selected, PipesPuzzle.RULE_TORUS)
	assert_eq(reopened._get_help_topic(), "pipes_torus")

	# Abandoning a saved Torus board increments abandoned_torus_s* (not Classic abandoned_s*)
	var torus_save := PipesLogic.new(PipesGenerator.generate(6, 77, Callable(), PipesPuzzle.RULE_TORUS)).serialize()
	torus_save.merge({"elapsed_time": 12.0, "random_seed": 77})
	PipesSaveAdapter.new().save(torus_save)
	reopened._on_abandon_confirmed()
	assert_eq(GameStatsManager.get_counter("pipes", "abandoned_torus_s6"), 1)
	assert_eq(GameStatsManager.get_counter("pipes", "abandoned_s6"), 0)

	# GameCard save_details reflects Torus vs Classic
	const GameCardScript := preload("res://scripts/menu/game_card.gd")
	assert_string_contains(GameCardScript.save_details(torus_save, reopened.config), "Torus 6×6")


func test_torus_launch_prefetch_bypass_on_seed_resume_win_stats_and_replay() -> void:
	# 1. Warm cache for (4, RULE_TORUS) and confirm explicit seed bypasses cache while normal launch consumes it.
	var key := PuzzlePrefetchCache.make_key("pipes", 4, PipesPuzzle.RULE_TORUS)
	var cached_puzzle := PipesGenerator.generate(4, 9001, Callable(), PipesPuzzle.RULE_TORUS)
	PuzzlePrefetchCache.prefetch(key, 9001, func(_c: Callable) -> PipesPuzzle: return cached_puzzle)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 3.0)

	var seeded_screen = _screen()
	seeded_screen.start_new_game(4, 42, PipesPuzzle.RULE_TORUS)
	await wait_until(func() -> bool: return seeded_screen._is_initialized(), 4.0)
	assert_eq(seeded_screen.random_seed, 42, "Explicit seed must bypass prefetch cache")
	assert_true(PuzzlePrefetchCache.has_ready(key), "Explicit seed must leave cached entry untouched")
	seeded_screen.queue_free()
	await wait_process_frames(1)

	# 2. Normal launch via LaunchParams consumes prefetch cache immediately.
	var params := LaunchParams.new()
	params.option_value = 4
	params.rule_set = PipesPuzzle.RULE_TORUS
	var screen = _screen()
	screen.launch(params)
	assert_true(screen._is_initialized(), "Cache hit must initialize Pipes Torus immediately")
	assert_eq(screen.random_seed, 9001)
	assert_eq(screen.logic.puzzle.rule_set, PipesPuzzle.RULE_TORUS)
	assert_eq(screen._get_help_topic(), "pipes_torus")
	assert_string_contains(screen.get_node("%Title").text, "Torus")
	assert_eq(GameStatsManager.get_counter("pipes", "started_torus_s4"), 2)
	assert_eq(GameStatsManager.get_counter("pipes", "started_s4"), 0)

	# 3. Save, Resume, complete, and verify isolated Torus stats & leaderboard key.
	screen.elapsed_time = 23.75
	screen._on_tile_tapped(0, true)
	screen._on_hint()
	var saved := PipesSaveAdapter.new().restore_if_resumable()
	assert_eq(int(saved.get("rule_set", -1)), PipesPuzzle.RULE_TORUS)

	screen.queue_free()
	await wait_process_frames(1)
	screen = _screen()
	screen.resume_game(saved)
	assert_eq(screen.logic.puzzle.rule_set, PipesPuzzle.RULE_TORUS)
	assert_eq(screen._get_help_topic(), "pipes_torus")

	watch_signals(GameEvents)
	var guard := 0
	while not screen.logic.is_completed and guard < 32:
		screen._on_hint()
		guard += 1
	assert_true(screen.logic.is_completed)
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["pipes", "torus_4", 23.75, "PIPES-4W-9001"])
	assert_eq(GameStatsManager.get_counter("pipes", "completed_torus_s4"), 1)
	assert_eq(GameStatsManager.get_counter("pipes", "best_torus_s4"), 23750)
	assert_eq(GameStatsManager.get_counter("pipes", "completed_s4"), 0)

	# 4. Replay details & playback preserve Torus rule_set.
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	assert_string_contains(ReplayUI.details(replay), "Torus")
	var player := PipesReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as PipesBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	assert_true(visual.logic.puzzle.is_torus())
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_true(visual.logic.is_completed)

	# 5. Stats screen instantiates with both Classic and Torus buckets cleanly.
	var stats_screen := (load(Scenes.PIPES_STATS) as PackedScene).instantiate() as Control
	add_child_autofree(stats_screen)
	await wait_process_frames(2)
	var headings: Array[String] = []
	for lbl: Label in stats_screen.find_children("*", "Label", true, false):
		headings.append(lbl.text)
	var joined := "\n".join(headings)
	assert_string_contains(joined, "Torus Quick (4×4)")
	assert_string_contains(joined, "Quick (4×4)")
	assert_string_contains(joined, "Split Circuit Challenge (8×8)")


func test_split_menu_remembers_setup_and_quits_the_saved_mode_not_the_selection() -> void:
	var menu := load(Scenes.PIPES_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	menu.get_node("%ModeButton").get_child(2).pressed.emit()
	menu.get_node("%SizeButton").get_child(2).pressed.emit()
	var key := PuzzlePrefetchCache.make_key("pipes", 8, PipesPuzzle.RULE_SPLIT)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 4.0)
	assert_true(PuzzlePrefetchCache.has_ready(key))
	menu.queue_free()
	await wait_process_frames(1)
	var saved := PipesLogic.new(PipesGenerator.generate(6, 42, Callable(), PipesPuzzle.RULE_SPLIT)).serialize()
	saved.merge({"elapsed_time": 9.0, "random_seed": 42})
	PipesSaveAdapter.new().save(saved)
	var reopened := load(Scenes.PIPES_MENU).instantiate() as GameMenu
	add_child_autofree(reopened)
	assert_eq(reopened._get_help_topic(), "pipes_split")
	assert_string_contains(reopened.get_node("%Details").text, "Split Circuit 6×6")
	var params := reopened._build_launch_params(reopened._get_current_option_value())
	assert_eq(params.option_value, 8)
	assert_eq(params.rule_set, 2)
	var entries := reopened._get_leaderboard_entries()
	assert_eq(entries.modes[entries.selected_index], "split_8")
	assert_eq(entries.labels[entries.selected_index], "Split Circuit 8×8")
	reopened.get_node("%ModeButton").get_child(0).pressed.emit()
	reopened._on_abandon_confirmed()
	assert_eq(GameStatsManager.get_counter("pipes", "abandoned_split_s6"), 1)
	assert_eq(GameStatsManager.get_counter("pipes", "abandoned_s8"), 0)


func test_split_launch_input_resume_win_replay_and_practice() -> void:
	var screen = _screen()
	var params := LaunchParams.new()
	params.rule_set = PipesPuzzle.RULE_SPLIT
	params.option_value = 6
	screen.launch(params)
	await wait_until(screen._is_initialized, 4.0)
	await wait_process_frames(2)
	assert_eq(screen._get_help_topic(), "pipes_split")
	assert_string_contains(screen.get_node("%Title").text, "Split Circuit")
	var start: Dictionary = screen.logic.board_state()
	var code: PuzzleCode = screen.puzzle_code()
	assert_true(code.text().begins_with("PIPES-6S-"))
	var board: PipesBoard = screen.board
	var touch := InputEventScreenTouch.new()
	touch.position = board.cell_rect(0).get_center()
	touch.pressed = true
	board._gui_input(touch)
	assert_eq(screen.logic.masks[0], PipesPuzzle.rotate_mask(start.masks[0]))
	board._gui_input(GutInputFactory.mouse_right_button_down(touch.position))
	assert_eq(screen.logic.locked[0], 1)
	screen.elapsed_time = 41.25
	screen._on_pause()
	var saved := PipesSaveAdapter.new().restore_if_resumable()
	assert_eq(saved.source_b_index, start.source_b_index)
	screen.queue_free()
	await wait_process_frames(1)
	screen = _screen()
	screen.resume_game(saved)
	assert_eq(screen.logic.puzzle.source_b_index, start.source_b_index)
	assert_eq(screen.logic.puzzle.rule_set, 2)
	assert_eq(screen.logic.locked[0], 1)
	screen._on_undo()
	assert_eq(screen.logic.locked[0], 0)
	screen._on_redo()
	assert_eq(screen.logic.locked[0], 1)
	watch_signals(GameEvents)
	for _step in 36:
		if screen.logic.is_completed:
			break
		screen._on_hint()
	assert_true(screen.logic.is_completed)
	assert_false(PipesSaveAdapter.new().has_save())
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["pipes", "split_6", 41.25, code.text()])
	assert_eq(GameStatsManager.get_counter("pipes", "started_split_s6"), 1)
	assert_eq(GameStatsManager.get_counter("pipes", "completed_split_s6"), 1)
	assert_eq(GameStatsManager.get_counter("pipes", "best_split_s6"), 41250)
	assert_eq(GameStatsManager.get_counter("pipes", "split_wins"), 1)
	assert_eq(GameStatsManager.get_counter("pipes", "completed_s6"), 0)
	assert_eq(GameStatsManager.get_counter("pipes", "completed_torus_s6"), 0)
	assert_eq(GameStatsManager.get_history("pipes").back().rule_set, 2)
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	assert_string_contains(ReplayUI.details(replay), "Split Circuit")
	var player := PipesReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as PipesBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_eq(visual.logic.powered, screen.logic.powered)
	assert_true(visual.logic.is_completed)
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.board_state(), start)
	await wait_seconds(0.6)
	var dialog := screen.find_children("*", "AcceptDialog", true, false).front() as GameDialog
	assert_string_contains(dialog.title, "Split Circuit")
	screen.queue_free()
	await wait_process_frames(1)
	var practice = _screen()
	practice.launch_practice(PuzzleCode.parse(code.text()), Scenes.PIPES_MENU)
	await wait_until(practice._is_initialized, 4.0)
	assert_eq(practice.logic.board_state(), start)
	assert_false(PipesSaveAdapter.new().has_save())
	assert_eq(GameStatsManager.get_counter("pipes", "started_split_s6"), 1)


func test_split_short_survives_settings_and_retints_without_losing_lock_tool() -> void:
	var sol := PackedByteArray([2, 14, 8, 4, 2, 13, 6, 13, 2, 9, 5, 1, 2, 10, 11, 8])
	var initial := sol.duplicate()
	initial[0] = PipesPuzzle.NORTH # Leave another move so the hint does not trigger the win dialog.
	initial[5] = 7
	var screen = _screen()
	screen.logic = PipesLogic.new(PipesPuzzle.new(4, 5, sol, initial, PipesPuzzle.RULE_SPLIT, 14))
	screen._setup_game({})
	screen._on_tile_tapped(6, false)
	screen.lock_button.button_pressed = true
	assert_string_contains(screen.status.text, "Short circuit")
	var old_mode := AppTheme.palette.get_mode()
	var old_index := AppTheme.palette.active_custom_palette_index
	remove_child(screen)
	var error_color := Color("b8142c")
	var index := AppTheme.palette.add_custom_palette("Split", Color("f6f3ec"), Color("0a4b8f"), Color("7d3a00"), error_color)
	AppTheme.palette.active_custom_palette_index = index
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_eq(screen.status.get_theme_color("font_color"), error_color)
	assert_true(screen.lock_button.button_pressed)
	assert_true(screen.logic.has_short)
	assert_eq(screen.board._surface.get_shader_parameter("second_source_cell"), Vector2(2, 3))
	screen._on_undo()
	assert_false(screen.logic.has_short)
	screen._on_hint()
	assert_string_contains(screen.status.text, "Hint:")
	assert_eq(screen.status.get_theme_color("font_color"), Color("7d3a00"))
	AppTheme.palette.remove_custom_palette(index)
	AppTheme.palette.active_custom_palette_index = old_index
	AppTheme.set_theme_mode(old_mode)
