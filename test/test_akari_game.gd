extends GutTest

const GAME := preload("res://scenes/akari_game.tscn")
const TEST_ROOT := "user://test_akari/"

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


func test_custom_glass_palette_follows_theme_changes_without_switching_tools() -> void:
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	AppTheme.set_theme_mode("light")
	var screen = _screen()
	screen.mark_button.button_pressed = true
	var light_ink: Color = screen.mark_button.get_theme_color("font_color")
	var tiles := PackedInt32Array()
	tiles.resize(25)
	tiles.fill(AkariPuzzle.OPEN)
	screen.logic = AkariLogic.new(AkariPuzzle.new(5, tiles))
	screen.logic.toggle(0)
	screen.logic.toggle(1)
	screen._setup_game({})
	assert_string_contains(screen.status.text, "Two bulbs")
	remove_child(screen)
	var accent := Color(1.5, 1.1, 0.2)
	var secondary := Color(0.2, 1.4, 0.5)
	var index := palette.add_custom_palette("Glass test", Color("160924"), accent, secondary, Color.RED)
	palette.active_custom_palette_index = index
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_eq(screen.status.get_theme_color("font_color"), Color.RED)
	screen.logic.undo()
	screen._refresh_controls()
	assert_eq(screen.status.get_theme_color("font_color"), MenuStyle.muted())
	assert_eq(screen.mark_button.get_theme_color("font_pressed_color"), accent)
	assert_eq(screen.undo_button.get_theme_color("font_color"), accent)
	assert_eq(screen.hint_button.get_theme_color("font_color"), secondary)
	assert_true(screen.mark_button.button_pressed)
	AppTheme.set_theme_mode("light")
	assert_eq(screen.mark_button.get_theme_color("font_color"), light_ink)
	assert_true(screen.mark_button.button_pressed)
	palette.remove_custom_palette(index)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)


func test_size_selection_launch_and_mouse_touch_input(n = use_parameters([9, 11, 13])) -> void:
	var menu := load(Scenes.AKARI_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	var options := menu.get_node("%SizeButton") as MenuChoices
	options.selected = [5, 7, 9, 11, 13].find(n)
	var entries := menu._get_leaderboard_entries()
	assert_eq(entries.selected_index, options.selected)
	assert_eq(entries.modes[entries.selected_index], str(n))
	assert_eq(menu._get_prefetch_spec().key, PuzzlePrefetchCache.make_key("akari", n))
	var screen = _screen()
	screen.launch(menu._build_launch_params(menu._get_current_option_value()))
	var deadline := Time.get_ticks_msec() + 3000
	while not screen._is_initialized() and Time.get_ticks_msec() < deadline:
		await wait_process_frames(1)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	await wait_process_frames(2)
	var board: AkariBoard = screen.board
	var logic: AkariLogic = screen.logic
	assert_eq(logic.puzzle.size, n)
	var grid := board.grid_rect()
	assert_gt(grid.size.x, 0.0)
	var index := logic.puzzle.tiles.rfind(AkariPuzzle.OPEN)
	var pos: Vector2 = grid.position + Vector2(index % n + 0.5, index / n + 0.5) * grid.size.x / n
	var mouse := InputEventMouseButton.new()
	mouse.position = pos
	mouse.pressed = true
	mouse.button_index = MOUSE_BUTTON_RIGHT
	board._gui_input(mouse)
	assert_eq(logic.cells[index], AkariLogic.MARK)
	var touch := InputEventScreenTouch.new()
	touch.position = pos
	touch.pressed = true
	board._gui_input(touch)
	assert_eq(logic.cells[index], AkariLogic.BULB)
	mouse.device = InputEvent.DEVICE_ID_EMULATION
	mouse.button_index = MOUSE_BUTTON_LEFT
	board._gui_input(mouse)
	assert_eq(logic.cells[index], AkariLogic.BULB, "Emulated mouse must not double-toggle touch")
	screen.pause_button.pressed.emit()
	assert_false(board.visible)
	assert_true(screen.undo_button.disabled)
	screen._on_hint()
	assert_eq(logic.hints_used, 0)
	screen.pause_button.pressed.emit()
	screen.mark_button.button_pressed = true
	board._gui_input(touch)
	assert_eq(logic.cells[index], AkariLogic.MARK)


func test_beams_reach_the_last_cell_across_the_full_master_board() -> void:
	var tiles := PackedInt32Array()
	tiles.resize(13 * 13)
	tiles.fill(AkariPuzzle.OPEN)
	var logic := AkariLogic.new(AkariPuzzle.new(13, tiles))
	logic.toggle(12)
	logic.toggle(12 * 13)
	var board := AkariBoard.new()
	add_child_autofree(board)
	board.setup(logic)
	var rays: PackedVector2Array = board._surface.get_shader_parameter("rays")
	assert_eq(rays[168], Vector2(12, 12))
	assert_eq(rays[166], Vector2(10, AkariBoard.UNLIT))
	assert_gt(rays[14].x, rays[168].x, "An unlit cell must be distinct from the longest beam")


func test_bulb_removal_preserves_crossing_light_and_reverses_immediately() -> void:
	var old_motion := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	var tiles := PackedInt32Array()
	tiles.resize(25)
	tiles.fill(AkariPuzzle.OPEN)
	tiles[13] = AkariPuzzle.WALL
	var model := AkariLogic.new(AkariPuzzle.new(5, tiles))
	model.toggle(2)
	model.toggle(10)
	var board := AkariBoard.new()
	add_child_autofree(board)
	board.setup(model)
	board.refresh(model.toggle(10))
	board._tween.custom_step(0.08)
	var prior: PackedVector2Array = board._surface.get_shader_parameter("previous_rays")
	assert_gt(float(board._surface.get_shader_parameter("retract")), 0.0)
	assert_eq(prior[11].x, 1.0)
	assert_eq(board._rays[11].x, AkariBoard.UNLIT)
	assert_eq(board._rays[12].y, 2.0)
	assert_eq(prior[14].x, AkariBoard.UNLIT)
	board.refresh(model.undo())
	assert_eq(board._surface.get_shader_parameter("retract"), 0.0)
	assert_eq(board._rays[12], Vector2(2, 2))
	PlatformSettings.reduce_motion = old_motion


func test_replay_light_crosses_marks_but_stops_at_walls_and_clears_on_seek() -> void:
	var tiles := PackedInt32Array()
	tiles.resize(25)
	tiles.fill(AkariPuzzle.OPEN)
	tiles[13] = AkariPuzzle.WALL
	var logic := AkariLogic.new(AkariPuzzle.new(5, tiles))
	logic.toggle(2)
	logic.toggle(12, true)
	var initial := logic.board_state()
	var player := AkariReplayAdapter.new()
	var board := player.setup_playback(initial) as AkariBoard
	add_child_autofree(board)
	player.reset_to_state(initial, board)
	var frame := {"input_event": {"type": "cell_changed", "payload": {"index": 10, "value": AkariLogic.BULB}}}
	player.apply_frame(frame, board)
	board._tween.custom_step(0.1)
	var rays: PackedVector2Array = board._surface.get_shader_parameter("rays")
	assert_eq(rays[12], Vector2(2, 2), "Two beams meet on the marked square")
	assert_eq(rays[14].x, AkariBoard.UNLIT, "No horizontal beam beyond the wall")
	player.reset_to_state(initial, board)
	rays = board._surface.get_shader_parameter("rays")
	assert_eq(rays[12], Vector2(AkariBoard.UNLIT, 2))
	assert_eq(board._surface.get_shader_parameter("pulse"), 0.0)


func test_save_rejects_invalid_tiles_history_and_finished_games() -> void:
	var logic := AkariLogic.new(AkariGenerator.generate(7, 42))
	var solution := logic.puzzle.solve()
	logic.toggle(solution[0])
	var data := logic.serialize()
	data.merge({"elapsed_time": 2.0, "random_seed": 42})
	var adapter := AkariSaveAdapter.new()
	adapter.save(data)
	assert_true(adapter.can_resume())
	var bad := data.duplicate(true)
	bad.cells[logic.puzzle.tiles.find(AkariPuzzle.WALL)] = AkariLogic.BULB
	adapter.save(bad)
	assert_false(adapter.can_resume())
	bad = data.duplicate(true)
	bad.undo[0].index = 1000
	adapter.save(bad)
	assert_false(adapter.can_resume())
	bad = data.duplicate(true)
	bad.tiles.pop_back()
	adapter.save(bad)
	assert_false(adapter.can_resume())
	for index in solution:
		data.cells[index] = AkariLogic.BULB
	adapter.save(data)
	assert_false(adapter.can_resume())


func test_menu_abandon_and_quit_default_to_cancel_and_preserve_other_saves() -> void:
	var data := AkariLogic.new(AkariGenerator.generate(5, 42)).serialize()
	data.merge({"elapsed_time": 12.0, "random_seed": 42})
	GameSaveManager.save_game("other", {"score": 20}, true)
	AkariSaveAdapter.new().save(data, true)
	var menu := load(Scenes.AKARI_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	var quit := menu.get_node("%QuitButton") as Button
	for action: Button in [menu.get_node("%NewGameButton"), quit]:
		assert_true(action.is_visible_in_tree())
		action.pressed.emit()
		var prompt := menu.find_children("*", "ConfirmationDialog", false, false)[0] as ConfirmationDialog
		await wait_process_frames(2)
		assert_true(prompt.borderless)
		var confirm := prompt.get_ok_button()
		var cancel := prompt.get_cancel_button()
		assert_true(cancel.has_focus())
		assert_eq(confirm.size, cancel.size)
		assert_gte(confirm.size.y, 48.0)
		assert_gte(absf(confirm.position.x - cancel.position.x) - confirm.size.x, 8.0)
		for choice: Button in [confirm, cancel]:
			var resting := choice.get_theme_stylebox("normal") as StyleBoxFlat
			assert_gt(resting.bg_color.a, 0.0, "Both actions must look tappable without focus or hover")
		cancel.pressed.emit()
		await wait_process_frames(2)
		assert_false(is_instance_valid(prompt))
		assert_eq(GameSaveManager.get_last_played(), "akari")
		assert_eq(AkariSaveAdapter.new().restore(), data)
		assert_eq(GameStatsManager.get_counter("akari", "abandoned_s5"), 0)

	quit.pressed.emit()
	var dialog := menu.find_children("*", "ConfirmationDialog", false, false)[0] as ConfirmationDialog
	dialog.confirmed.emit()
	SceneTransition.cancel_transition()
	assert_false(GameSaveManager.has_saved_game("akari"))
	assert_eq(GameSaveManager.get_last_played(), "")
	assert_eq(GameSaveManager.load_game("other"), {"score": 20})
	assert_eq(GameStatsManager.get_counter("akari", "abandoned_s5"), 1)


func test_resuming_an_older_board_does_not_record_into_another_game() -> void:
	var other_id: String = _replay.start_session("aquarium", 21, {})
	var data := AkariLogic.new(AkariGenerator.generate(5, 42)).serialize()
	data.merge({"random_seed": 42, "elapsed_time": 12.0, "replay_id": "previous"})
	var screen = _screen()
	screen.resume_game(data)
	var saved := AkariSaveAdapter.new().restore_if_resumable()
	assert_ne(saved.replay_id, other_id)
	_replay.abandon_saved_session(saved)
	assert_false(_replay.has_active_session())
	var recorded: Dictionary = _replay.get_replay_by_id(saved.replay_id)
	assert_eq(recorded.get("header", {}).get("game_mode"), "akari")


func test_resume_history_win_stats_leaderboard_and_replay_scrub(n = use_parameters([5, 11, 13])) -> void:
	var screen = _screen()
	screen.start_new_game(n, 0)
	await wait_until(func() -> bool: return screen._is_initialized(), 3.0)
	assert_eq(screen.random_seed, 0)
	var puzzle: AkariPuzzle = screen.logic.puzzle
	var solution := puzzle.solve()
	screen.elapsed_time = 32.5
	screen._on_cell_tapped(solution[0], true)
	screen._on_hint()
	screen.undo_button.pressed.emit()
	var adapter := AkariSaveAdapter.new()
	var saved := adapter.restore_if_resumable()
	assert_false(saved.is_empty())
	assert_eq(PuzzleCode.from_state("akari", saved).text(), "AKARI-%dC2-0" % n)
	assert_eq(GameSaveManager.get_last_played(), "akari")
	screen.queue_free()
	await wait_process_frames(1)
	screen = _screen()
	screen.resume_game(saved)
	assert_eq(screen.puzzle_code().text(), "AKARI-%dC2-0" % n)
	assert_eq(screen.elapsed_time, 32.5)
	assert_eq(screen.logic.hints_used, 1)
	assert_eq(screen.logic.cells[solution[0]], AkariLogic.MARK)
	assert_eq(GameStatsManager.get_counter("akari", "started_s%d" % n), 1)
	screen.redo_button.pressed.emit()
	assert_eq(screen.logic.cells[solution[0]], AkariLogic.BULB)
	watch_signals(GameEvents)
	for index in solution.slice(1):
		screen._on_cell_tapped(index, false)
	assert_true(screen.logic.is_completed)
	assert_false(adapter.has_save())
	assert_eq(GameSaveManager.get_last_played(), "")
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["akari", str(n), 32.5, "AKARI-%dC2-0" % n])
	assert_eq(GameStatsManager.get_counter("akari", "completed_s%d" % n), 1)
	assert_eq(GameStatsManager.get_counter("akari", "best_s%d" % n), 32500)
	assert_eq(GameStatsManager.get_counter("akari", "unassisted_wins"), 0)
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	var label: String = {5: "Quick", 11: "Expert", 13: "Master"}[n]
	assert_eq(ReplayUI.details(replay), "%s · %d×%d" % [label, n, n])
	var player := AkariReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	assert_eq(int(initial.generator_version), 2)
	var visual := player.setup_playback(initial) as AkariBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_eq(visual.logic.cells, screen.logic.cells)
	assert_true(visual.logic.is_completed)
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.lit_count, 0)
	player.apply_frame(replay.frames[0], visual)
	assert_eq(visual.logic.cells[solution[0]], AkariLogic.MARK)
	await wait_seconds(0.6)
	assert_eq(screen.find_children("*", "AcceptDialog", true, false).size(), 1)


func test_hint_displays_explanation_and_preserves_custom_palette_color() -> void:
	var screen = _screen()
	screen.logic = AkariLogic.new(AkariPuzzle.new(3, PackedInt32Array([
		AkariPuzzle.OPEN, AkariPuzzle.OPEN, AkariPuzzle.OPEN,
		AkariPuzzle.OPEN, 4, AkariPuzzle.OPEN,
		AkariPuzzle.OPEN, AkariPuzzle.OPEN, AkariPuzzle.OPEN,
	])))
	screen._setup_game({})
	screen._on_hint()
	assert_eq(screen.status.text, "Wall 4 at R2 C2 needs bulbs on all remaining open sides.")
	assert_eq(screen.status.text, screen.logic.last_hint_reason)

	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	var secondary := Color(0.25, 1.35, 0.85)
	var idx := palette.add_custom_palette("Akari hint test", Color("160924"), Color(1.4, 1.1, 0.2), secondary, Color.RED)
	palette.active_custom_palette_index = idx
	AppTheme.set_theme_mode("custom")
	assert_eq(screen.status.text, "Wall 4 at R2 C2 needs bulbs on all remaining open sides.")
	assert_eq(screen.status.get_theme_color("font_color"), secondary.clamp())
	palette.remove_custom_palette(idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)
