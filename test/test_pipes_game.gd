extends GutTest

const GAME := preload("res://scenes/pipes_game.tscn")
const TEST_ROOT := "user://test_pipes/"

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
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["pipes", "4", 19.25])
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
