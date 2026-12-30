extends GutTest

const GAME := preload("res://scenes/calcudoku_game.tscn")
const TEST_ROOT := "user://test_calcudoku/"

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
	screen.notes_button.button_pressed = true
	screen._on_tool_changed()
	var light_ink: Color = screen.notes_button.get_theme_color("font_color")

	var fb := CalcudokuGenerator._raw_fallback(4)
	screen.logic = CalcudokuLogic.new()
	screen.logic.setup(4, fb["cages"], fb["solution"])
	screen.logic.set_value(0, 2)
	screen.logic.set_value(1, 2) # Row duplicate conflict
	screen._setup_game({})
	assert_string_contains(screen.status.text, "Duplicate")
	remove_child(screen)

	# Dark custom palette
	var accent := Color(1.5, 1.1, 0.2)
	var secondary := Color(0.2, 1.4, 0.5)
	var dark_idx := palette.add_custom_palette("Calcudoku Dark", Color("120b24"), accent, secondary, Color.RED)
	palette.active_custom_palette_index = dark_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_eq(screen.status.get_theme_color("font_color"), Color.RED)
	assert_eq(screen.notes_button.get_theme_color("font_pressed_color"), accent)
	assert_eq(screen.undo_button.get_theme_color("font_color"), accent)
	assert_eq(screen.hint_button.get_theme_color("font_color"), secondary)
	assert_true(screen.notes_button.button_pressed)
	assert_true(screen.board.notes_mode)

	# Hint status uses text_secondary role and follows palette switches
	screen.hint_button.pressed.emit()
	assert_eq(screen.status.get_theme_color("font_color"), secondary.clamp())

	# Light custom palette
	remove_child(screen)
	var l_accent := Color("123b82")
	var l_secondary := Color("6a1b9a")
	var l_error := Color("b00020")
	var light_idx := palette.add_custom_palette("Calcudoku Light", Color("f7f9fc"), l_accent, l_secondary, l_error)
	palette.active_custom_palette_index = light_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_false(AppTheme.uses_glow(), "Light custom palette must not enable glow")
	assert_eq(screen.status.get_theme_color("font_color"), l_secondary)
	assert_true(screen.notes_button.button_pressed)

	AppTheme.set_theme_mode("light")
	assert_eq(screen.notes_button.get_theme_color("font_color"), light_ink)
	assert_true(screen.notes_button.button_pressed)

	palette.remove_custom_palette(light_idx)
	palette.remove_custom_palette(dark_idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)


func test_size_selection_launch_keypad_touch_and_keyboard_input() -> void:
	var menu := load(Scenes.CALCUDOKU_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	var options := menu.get_node("%SizeButton") as MenuChoices
	options.selected = 2 # 6x6 Challenge
	assert_eq(menu._get_leaderboard_entries().selected_index, 2)

	var screen = _screen()
	screen.launch(menu._build_launch_params(menu._get_current_option_value()))
	var deadline := Time.get_ticks_msec() + 3000
	while not screen._is_initialized() and Time.get_ticks_msec() < deadline:
		await wait_process_frames(1)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	await wait_process_frames(2)

	var board: CalcudokuBoard = screen.board
	var logic: CalcudokuLogic = screen.logic
	assert_eq(logic.grid_size, 6)
	var grid := board.grid_rect()
	var keys := board._keys_rect()
	assert_gt(grid.size.x, 0.0)
	assert_gt(keys.size.x, 0.0)

	# Tap cell (1, 2) = index 8 via touch
	var cell_pos := grid.position + Vector2(2.5, 1.5) * (grid.size.x / 6.0)
	var touch := InputEventScreenTouch.new()
	touch.position = cell_pos
	touch.pressed = true
	board._gui_input(touch)
	assert_eq(board.selected, 8)

	# Tap digit 4 on built-in keypad
	var key4_pos := Vector2(keys.position.x + (3.5 / 7.0) * keys.size.x, keys.get_center().y)
	touch.position = key4_pos
	board._gui_input(touch)
	assert_eq(logic.values[8], 4)

	# Emulated mouse event must not double-act
	var emu := InputEventMouseButton.new()
	emu.device = InputEvent.DEVICE_ID_EMULATION
	emu.button_index = MOUSE_BUTTON_LEFT
	emu.pressed = true
	emu.position = Vector2(keys.position.x + (6.5 / 7.0) * keys.size.x, keys.get_center().y)
	board._gui_input(emu)
	assert_eq(logic.values[8], 4, "Emulated mouse must be ignored")

	# Keyboard navigation: Right arrow -> cell 9, N -> Notes ON, '5' -> note 5, Backspace -> clear note
	board.grab_focus()
	var key_right := InputEventKey.new()
	key_right.keycode = KEY_RIGHT
	key_right.pressed = true
	board._gui_input(key_right)
	assert_eq(board.selected, 9)

	var key_n := InputEventKey.new()
	key_n.keycode = KEY_N
	key_n.pressed = true
	board._gui_input(key_n)
	assert_true(screen.notes_button.button_pressed)
	assert_true(board.notes_mode)

	var key_5 := InputEventKey.new()
	key_5.keycode = KEY_5
	key_5.pressed = true
	board._gui_input(key_5)
	assert_true(logic.has_note(9, 5))

	var key_bs := InputEventKey.new()
	key_bs.keycode = KEY_BACKSPACE
	key_bs.pressed = true
	board._gui_input(key_bs)
	assert_eq(logic.notes[9], 0)

	# Pause hides board and blocks hints & undo
	screen.pause_button.pressed.emit()
	assert_false(board.visible)
	assert_true(screen.undo_button.disabled)
	screen._on_hint()
	assert_eq(logic.hints_used, 0)
	screen.pause_button.pressed.emit()
	assert_true(board.visible)


func test_save_adapter_rejects_malformed_unsolvable_and_completed_games() -> void:
	var p := CalcudokuGenerator.generate(4, 42)
	var logic := CalcudokuLogic.new()
	logic.setup(4, p["cages"], p["solution"])
	logic.set_value(0, p["solution"][0])
	logic.toggle_note(1, 2)
	var data := logic.serialize()
	data.merge({"elapsed_time": 11.5, "random_seed": 42})

	var adapter := CalcudokuSaveAdapter.new()
	adapter.save(data)
	assert_true(adapter.can_resume())

	# Reject negative time
	var bad := data.duplicate(true)
	bad["elapsed_time"] = -3.0
	adapter.save(bad)
	assert_false(adapter.can_resume())

	# Reject out-of-range value
	bad = data.duplicate(true)
	bad["values"][0] = 9
	adapter.save(bad)
	assert_false(adapter.can_resume())

	# Reject unsolvable cages (impossible target)
	bad = data.duplicate(true)
	bad["cages"][0]["target"] = 999
	adapter.save(bad)
	assert_false(adapter.can_resume())

	# Reject solved board even if is_completed flag was tampered to false
	bad = data.duplicate(true)
	bad["values"] = Array(p["solution"])
	bad["notes"] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
	bad["is_completed"] = false
	adapter.save(bad)
	assert_false(adapter.can_resume())


func test_menu_abandon_and_quit_default_to_cancel_and_track_size_bucket() -> void:
	var p := CalcudokuGenerator.generate(5, 19)
	var logic := CalcudokuLogic.new()
	logic.setup(5, p["cages"], p["solution"])
	logic.set_value(0, p["solution"][0])
	var data := logic.serialize()
	data.merge({"elapsed_time": 14.0, "random_seed": 19})

	GameSaveManager.save_game("other", {"score": 50}, true)
	CalcudokuSaveAdapter.new().save(data, true)
	var menu := load(Scenes.CALCUDOKU_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	var quit := menu.get_node("%QuitButton") as Button
	quit.pressed.emit()
	var prompt := menu.find_children("*", "ConfirmationDialog", false, false)[0] as ConfirmationDialog
	await wait_process_frames(2)
	assert_true(prompt.get_cancel_button().has_focus())
	prompt.get_cancel_button().pressed.emit()
	await wait_process_frames(2)
	assert_eq(GameStatsManager.get_counter("calcudoku", "abandoned_s5"), 0)
	assert_eq(GameSaveManager.get_last_played(), "calcudoku")

	quit.pressed.emit()
	var dialog := menu.find_children("*", "ConfirmationDialog", false, false)[0] as ConfirmationDialog
	dialog.confirmed.emit()
	SceneTransition.cancel_transition()
	assert_false(GameSaveManager.has_saved_game("calcudoku"))
	assert_eq(GameSaveManager.get_last_played(), "")
	assert_eq(GameSaveManager.load_game("other"), {"score": 50})
	assert_eq(GameStatsManager.get_counter("calcudoku", "abandoned_s5"), 1)


func test_resume_history_win_stats_leaderboard_and_replay_scrub() -> void:
	var screen = _screen()
	screen.start_new_game(4, 0)
	await wait_until(func() -> bool: return screen._is_initialized(), 3.0)
	assert_eq(screen.random_seed, 0)
	var sol: PackedInt32Array = screen.logic.solution.duplicate()
	screen.elapsed_time = 24.5

	# Add a note, place cell 0, undo, then save & resume.
	screen.notes_button.button_pressed = true
	screen._on_tool_changed()
	screen._on_digit_entered(1, 2)
	screen.value_button.button_pressed = true
	screen._on_tool_changed()
	screen._on_digit_entered(0, sol[0])
	screen.undo_button.pressed.emit()

	var adapter := CalcudokuSaveAdapter.new()
	var saved := adapter.restore_if_resumable()
	assert_false(saved.is_empty())
	assert_eq(GameSaveManager.get_last_played(), "calcudoku")

	screen.queue_free()
	await wait_process_frames(1)

	screen = _screen()
	screen.resume_game(saved)
	assert_eq(screen.elapsed_time, 24.5)
	assert_true(screen.logic.has_note(1, 2))
	assert_eq(screen.logic.values[0], 0)
	assert_eq(GameStatsManager.get_counter("calcudoku", "started_s4"), 1)

	# Redo cell 0 and finish the puzzle cleanly with 0 hints.
	screen.redo_button.pressed.emit()
	assert_eq(screen.logic.values[0], sol[0])

	watch_signals(GameEvents)
	for i in range(1, sol.size()):
		screen._on_digit_entered(i, sol[i])

	assert_true(screen.logic.is_completed)
	assert_false(adapter.has_save())
	assert_eq(GameSaveManager.get_last_played(), "")
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["calcudoku", "4", 24.5, "CALCUDOKU-4C-0"])
	assert_eq(GameStatsManager.get_counter("calcudoku", "completed_s4"), 1)
	assert_eq(GameStatsManager.get_counter("calcudoku", "best_s4"), 24500)
	assert_eq(GameStatsManager.get_counter("calcudoku", "unassisted_wins"), 1)

	# Verify ReplayUI details and full forward + backward scrub playback.
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	assert_eq(ReplayUI.details(replay), "Starter · 4×4")

	var player := CalcudokuReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as CalcudokuBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	for frame in replay["frames"]:
		player.apply_frame(frame, visual, true)
	assert_eq(visual.logic.values, screen.logic.values)
	assert_true(visual.logic.is_completed)

	# Backward scrub back to initial state, then replay frame 0 (note 2 on cell 1).
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.filled_count, 0)
	player.apply_frame(replay["frames"][0], visual)
	assert_true(visual.logic.has_note(1, 2))

	await wait_seconds(0.6)
	assert_eq(screen.find_children("*", "AcceptDialog", true, false).size(), 1)
