extends GutTest

const GAME := preload("res://scenes/tents_game.tscn")
const TEST_ROOT := "user://test_tents/"

var _save_path: String
var _stats_path: String
var _submission_enabled: bool
var _orig_auto_grass: bool
var _orig_reduce_motion: bool
var _replay: Node


func before_each() -> void:
	PuzzlePrefetchCache.clear()
	_orig_auto_grass = bool(GameRulesRegistry.get_rule("tents", "auto_grass", false))
	_orig_reduce_motion = PlatformSettings.reduce_motion
	GameRulesRegistry.set_rule("tents", "auto_grass", false)
	PlatformSettings.reduce_motion = false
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
	GameRulesRegistry.set_rule("tents", "auto_grass", _orig_auto_grass)
	PlatformSettings.reduce_motion = _orig_reduce_motion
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


func _cell_center(board: TentsBoard, index: int) -> Vector2:
	var n := board.logic.puzzle.size
	return board.cell_rect(index % n, index / n).get_center()


func test_custom_light_and_dark_palettes_update_live_and_preserve_tool() -> void:
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	AppTheme.set_theme_mode("light")

	var screen = _screen()
	screen.grass_button.button_pressed = true
	screen._on_tool_changed()

	var trees := PackedByteArray()
	trees.resize(25)
	trees[0] = 1
	trees[24] = 1
	screen.logic = TentsLogic.new(TentsPuzzle.new(5, trees, PackedInt32Array([1, 0, 0, 0, 1]), PackedInt32Array([0, 1, 0, 1, 0])))
	screen.logic.toggle_tent(1)
	screen.logic.toggle_tent(7)  # diagonally touching tent conflict!
	screen._setup_game({})
	assert_string_contains(screen.status.text, "Tents cannot touch")

	# Dark custom palette.
	remove_child(screen)
	var dark_err := Color.RED
	var dark_idx := palette.add_custom_palette("TentsDark", Color("0b1512"), Color(1.5, 1.2, 0.2), Color(0.2, 1.5, 0.8), dark_err)
	palette.active_custom_palette_index = dark_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_true(AppTheme.uses_glow())
	assert_eq(screen.status.get_theme_color("font_color"), dark_err)
	assert_true(screen.grass_button.button_pressed)

	# Light custom palette.
	remove_child(screen)
	var light_err := Color("b01630")
	var light_idx := palette.add_custom_palette("TentsLight", Color("f4f6f0"), Color("184d35"), Color("9c4a12"), light_err)
	palette.active_custom_palette_index = light_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_false(AppTheme.uses_glow())
	assert_eq(screen.status.get_theme_color("font_color"), light_err)
	assert_true(screen.grass_button.button_pressed)

	screen.logic.undo()
	screen._refresh_controls()
	assert_eq(screen.status.get_theme_color("font_color"), MenuStyle.muted())

	palette.remove_custom_palette(light_idx)
	palette.remove_custom_palette(dark_idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)


func test_menu_launch_tent_taps_grass_swipe_right_click_and_emulation_guard() -> void:
	var menu := load(Scenes.TENTS_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	var options := menu.get_node("%SizeButton") as MenuChoices
	options.selected = 1  # 7x7 Classic
	assert_eq(menu._get_leaderboard_entries().selected_index, 1)

	var screen = _screen()
	screen.launch(menu._build_launch_params(menu._get_current_option_value()))
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	await wait_process_frames(2)

	var board: TentsBoard = screen.board
	var logic: TentsLogic = screen.logic
	assert_eq(logic.puzzle.size, 7)

	# Find two adjacent editable cells.
	var c_a := -1
	var c_b := -1
	for r in 7:
		for c in 6:
			var a := r * 7 + c
			var b := a + 1
			if logic.can_edit(a) and logic.can_edit(b):
				c_a = a
				c_b = b
				break
		if c_a >= 0:
			break
	assert_gte(c_a, 0)

	var pos_a := _cell_center(board, c_a)
	for expected: int in [TentsLogic.TENT, TentsLogic.EMPTY]:
		var down := InputEventScreenTouch.new()
		down.index = 0
		down.pressed = true
		down.position = pos_a
		board._gui_input(down)
		var up := InputEventScreenTouch.new()
		up.index = 0
		up.pressed = false
		up.position = pos_a
		board._gui_input(up)
		assert_eq(logic.cells[c_a], expected)

	screen.grass_button.button_pressed = true
	screen.grass_button.pressed.emit()
	board._gui_input(GutInputFactory.mouse_left_button_down(pos_a))
	board._gui_input(GutInputFactory.mouse_left_button_up(pos_a))
	assert_eq(logic.cells[c_a], TentsLogic.GRASS)
	screen.play_button.button_pressed = true
	screen.play_button.pressed.emit()
	board._gui_input(GutInputFactory.mouse_left_button_down(pos_a))
	board._gui_input(GutInputFactory.mouse_left_button_up(pos_a))
	assert_eq(logic.cells[c_a], TentsLogic.TENT)
	screen.undo_button.pressed.emit()
	assert_eq(logic.cells[c_a], TentsLogic.GRASS)
	screen.undo_button.pressed.emit()
	assert_eq(logic.cells[c_a], TentsLogic.EMPTY)

	# Drag from Blank across c_a -> c_b paints Grass in one stroke.
	var d_down := InputEventMouseButton.new()
	d_down.button_index = MOUSE_BUTTON_LEFT
	d_down.pressed = true
	d_down.position = pos_a
	board._gui_input(d_down)
	var d_move := InputEventMouseMotion.new()
	d_move.position = _cell_center(board, c_b)
	board._gui_input(d_move)
	assert_eq(logic.cells[c_b], TentsLogic.EMPTY, "The spring starts in preview, before commit")
	board._motion._tweens[c_b].custom_step(0.04)
	var growth := board._motion.progress(c_b)
	assert_between(growth, 0.01, 0.99)
	var d_up := InputEventMouseButton.new()
	d_up.button_index = MOUSE_BUTTON_LEFT
	d_up.pressed = false
	d_up.position = _cell_center(board, c_b)
	board._gui_input(d_up)
	assert_eq(logic.cells[c_a], TentsLogic.GRASS)
	assert_eq(logic.cells[c_b], TentsLogic.GRASS)
	assert_eq(board._motion.progress(c_b), growth, "Releasing must not restart the swipe")

	# Drag starting from Grass erases Grass cleanly!
	board._gui_input(d_down)
	board._gui_input(d_move)
	board._gui_input(d_up)
	assert_eq(logic.cells[c_a], TentsLogic.EMPTY)
	assert_eq(logic.cells[c_b], TentsLogic.EMPTY)

	# Right-click toggles Tent directly.
	var rclick := InputEventMouseButton.new()
	rclick.button_index = MOUSE_BUTTON_RIGHT
	rclick.pressed = true
	rclick.position = pos_a
	board._gui_input(rclick)
	assert_eq(logic.cells[c_a], TentsLogic.TENT)
	assert_lt(board._motion.progress(c_a), 1.0)
	assert_eq(board._motion.progress(c_b), 1.0, "Erasing clears the old tuft")

	# Emulated mouse event must be ignored.
	var emu := InputEventMouseButton.new()
	emu.device = InputEvent.DEVICE_ID_EMULATION
	emu.button_index = MOUSE_BUTTON_LEFT
	emu.pressed = true
	emu.position = pos_a
	board._gui_input(emu)
	assert_eq(logic.cells[c_a], TentsLogic.TENT)


func test_save_resume_completion_leaderboard_and_replay_scrub() -> void:
	var screen = _screen()
	screen.start_new_game(5, 42)
	await wait_until(func() -> bool: return screen._is_initialized(), 3.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return

	var puzzle: TentsPuzzle = screen.logic.puzzle
	var sol := puzzle.solve()
	screen.elapsed_time = 21.25
	screen._on_hint()
	assert_eq(screen.logic.hints_used, 1)
	assert_string_contains(screen.status.text, "Hint:")

	var adapter := TentsSaveAdapter.new()
	var saved := adapter.restore_if_resumable()
	assert_false(saved.is_empty())
	assert_eq(GameSaveManager.get_last_played(), "tents")

	screen.queue_free()
	await wait_process_frames(1)

	screen = _screen()
	screen.resume_game(saved)
	assert_eq(screen.elapsed_time, 21.25)
	assert_eq(screen.logic.hints_used, 1)
	assert_eq(GameStatsManager.get_counter("tents", "started_s5"), 1)

	watch_signals(GameEvents)
	for i in sol.size():
		if sol[i] == 1 and screen.logic.cells[i] != TentsLogic.TENT:
			screen._on_tent_toggled(i)

	assert_true(screen.logic.is_completed)
	assert_false(adapter.has_save())
	assert_eq(GameSaveManager.get_last_played(), "")
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["tents", "5", 21.25, "TENTS-5C-42"])
	assert_eq(GameStatsManager.get_counter("tents", "completed_s5"), 1)
	assert_eq(GameStatsManager.get_counter("tents", "best_s5"), 21250)
	assert_eq(GameStatsManager.get_counter("tents", "unassisted_wins"), 0)

	# Replay playback + backward seek verification.
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	var player := TentsReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as TentsBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.tent_count, 0)
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_eq(visual.logic.cells, screen.logic.cells)
	assert_true(visual.logic.is_completed)
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.tent_count, 0)
	assert_false(visual.logic.is_completed)
	await wait_seconds(0.6)
	assert_eq(screen.find_children("*", "AcceptDialog", true, false).size(), 1)


func test_auto_grass_rule_applies_on_start_resume_and_live_toggle_with_atomic_undo() -> void:
	# 5x5 with 0-clue rows (1, 2, 3) and 0-clue cols (0, 2, 4)
	var trees := PackedByteArray()
	trees.resize(25)
	trees[0] = 1
	trees[24] = 1
	var puzzle := TentsPuzzle.new(5, trees, PackedInt32Array([1, 0, 0, 0, 1]), PackedInt32Array([0, 1, 0, 1, 0]))

	# 1. Start with auto_grass = true -> 0-clue lines auto-marked immediately without enabling Undo.
	GameRulesRegistry.set_rule("tents", "auto_grass", true)
	var screen = _screen()
	screen.logic = TentsLogic.new(puzzle)
	screen.begin_session({}, 77)
	assert_true(screen.logic.auto_grass)
	assert_eq(screen.logic.cells[1 * 5 + 1], TentsLogic.GRASS)
	assert_eq(screen.logic.cells[0 * 5 + 2], TentsLogic.GRASS)
	assert_true(screen.undo_button.disabled)

	# Placing a tent at (0,1)=1 satisfies row 0 & col 1 and marks (0,3)=3 and (4,1)=21 as Grass atomically.
	screen.board.cell_tapped.emit(1)
	assert_eq(screen.logic.cells[1], TentsLogic.TENT)
	assert_eq(screen.logic.cells[3], TentsLogic.GRASS)
	assert_eq(screen.logic.cells[4 * 5 + 1], TentsLogic.GRASS)
	assert_false(screen.undo_button.disabled)

	# Pressing Undo reverts both the tent and auto-marked grass in one step.
	screen.undo_button.pressed.emit()
	assert_eq(screen.logic.cells[1], TentsLogic.EMPTY)
	assert_eq(screen.logic.cells[3], TentsLogic.EMPTY)
	assert_eq(screen.logic.cells[4 * 5 + 1], TentsLogic.EMPTY)
	screen.queue_free()
	await wait_process_frames(1)

	# 2. Save with auto_grass = false, then resume with auto_grass = true -> auto-grass runs on resume and is undoable!
	GameRulesRegistry.set_rule("tents", "auto_grass", false)
	var screen2 = _screen()
	screen2.logic = TentsLogic.new(puzzle)
	screen2.begin_session({}, 78)
	screen2._on_tent_toggled(1)
	assert_eq(screen2.logic.cells[3], TentsLogic.EMPTY)
	var saved := TentsSaveAdapter.new().restore_if_resumable()
	assert_false(saved.is_empty())
	screen2.queue_free()
	await wait_process_frames(1)

	_replay.start_session("harbor", 42, {})
	GameRulesRegistry.set_rule("tents", "auto_grass", true)
	var resumed = _screen()
	resumed.resume_game(saved)
	assert_eq(resumed.logic.cells[3], TentsLogic.GRASS, "Resuming with auto_grass=true must mark satisfied row")
	assert_eq(resumed.logic.cells[1 * 5 + 1], TentsLogic.GRASS, "Resuming with auto_grass=true must mark 0-clue rows")
	var replay: Dictionary = _replay.get_crash_recovery_payload().active_replay
	assert_eq(replay.id, saved.replay_id)
	assert_eq(replay.frames.size(), 2, "Both the original tent and auto-grass during setup must be recorded")
	resumed.undo_button.pressed.emit()
	assert_eq(resumed.logic.cells[3], TentsLogic.EMPTY, "Undo after resume auto-grass must cleanly revert it")


func test_meadow_shader_mounts_and_syncs_across_all_five_palettes() -> void:
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index

	var trees := PackedByteArray()
	trees.resize(25)
	trees[0] = 1
	trees[24] = 1
	var puzzle := TentsPuzzle.new(5, trees, PackedInt32Array([1, 0, 0, 0, 1]), PackedInt32Array([0, 1, 0, 1, 0]))
	var screen = _screen()
	screen.logic = TentsLogic.new(puzzle)
	screen.logic.toggle_tent(1)
	screen.logic.toggle_grass(6)
	screen._setup_game({})

	var board: TentsBoard = screen.board
	assert_eq(board._surface.shader, TentsBoard.MEADOW_SHADER, "TentsBoard must mount tents_meadow.gdshader")
	assert_eq(board._surface.get_shader_parameter("side"), 5)
	var tree_mask: PackedInt32Array = board._surface.get_shader_parameter("tree_mask")
	var tent_mask: PackedInt32Array = board._surface.get_shader_parameter("tent_mask")
	var grass_mask: PackedInt32Array = board._surface.get_shader_parameter("grass_mask")
	var row_met: PackedInt32Array = board._surface.get_shader_parameter("row_met")
	assert_eq(tree_mask[0], 1)
	assert_eq(tent_mask[1], 1)
	assert_eq(grass_mask[6], 1)
	assert_eq(row_met[0], 1)

	var dark_err := Color(0.95, 0.15, 0.25)
	var dark_idx := palette.add_custom_palette("TentsMeadowDark", Color("0b0618"), Color(2.0, 1.4, 0.0), Color(2.0, 0.2, 1.6), dark_err)
	var light_err := Color("b51232")
	var light_idx := palette.add_custom_palette("TentsMeadowLight", Color("f6f7fc"), Color("122973"), Color("6b1a8f"), light_err)

	var modes := [
		{"name": "neon", "mode": "neon", "idx": -1, "dark": true, "glow": true, "custom": false},
		{"name": "dark", "mode": "dark", "idx": -1, "dark": true, "glow": false, "custom": false},
		{"name": "light", "mode": "light", "idx": -1, "dark": false, "glow": false, "custom": false},
		{"name": "custom", "mode": "custom", "idx": dark_idx, "dark": true, "glow": true, "custom": true},
		{"name": "custom_light", "mode": "custom", "idx": light_idx, "dark": false, "glow": false, "custom": true},
	]
	for cfg in modes:
		if int(cfg["idx"]) >= 0:
			palette.active_custom_palette_index = int(cfg["idx"])
		AppTheme.set_theme_mode(str(cfg["mode"]))
		assert_eq(board._surface.get_shader_parameter("dark_mode"), bool(cfg["dark"]), cfg["name"])
		assert_eq(board._surface.get_shader_parameter("uses_glow"), bool(cfg["glow"]), cfg["name"])
		assert_eq(board._surface.get_shader_parameter("custom_palette"), bool(cfg["custom"]), cfg["name"])
		var pal := board._palette_colors()
		var min_c := 9.0 if bool(cfg["glow"]) else 6.5
		assert_gte(ThemePalette.contrast_ratio(pal["clue_ink"], pal["clue_bg"]), min_c, cfg["name"] + " clue contrast")
		assert_gte(ThemePalette.contrast_ratio(pal["met_ink"], pal["met_bg"]), min_c, cfg["name"] + " met contrast")
		assert_gte(ThemePalette.contrast_ratio(pal["over_ink"], pal["over_bg"]), min_c, cfg["name"] + " over contrast")
		if str(cfg["name"]) == "custom_light":
			assert_true(ThemePalette.is_dark_color(pal["tree_outline"]), "custom_light tree outline must stay dark on light paper")
			assert_true(ThemePalette.is_dark_color(pal["tent_outline"]), "custom_light tent outline must stay dark on light paper")
			assert_eq(pal["err"], light_err)
		elif str(cfg["name"]) == "custom":
			assert_eq(pal["err"], dark_err)

	palette.remove_custom_palette(light_idx)
	palette.remove_custom_palette(dark_idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)


func test_reduce_motion_halts_idle_meadow_animation_and_pause_gates_processing() -> void:
	var trees := PackedByteArray()
	trees.resize(25)
	trees[0] = 1
	var puzzle := TentsPuzzle.new(5, trees, PackedInt32Array([1, 0, 0, 0, 0]), PackedInt32Array([0, 1, 0, 0, 0]))

	PlatformSettings.reduce_motion = false
	var screen = _screen()
	screen.logic = TentsLogic.new(puzzle)
	screen._setup_game({})
	var board: TentsBoard = screen.board
	assert_true(board._surface.get_shader_parameter("animate_meadow"))
	assert_true(board.is_processing())

	# Enabling Reduce Motion freezes shader sway and stops idle _process ticks.
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_false(board._surface.get_shader_parameter("animate_meadow"))
	assert_false(board.is_processing())

	# Re-enabling motion restores meadow animation cleanly.
	PlatformSettings.reduce_motion = false
	PlatformSettings.settings_changed.emit()
	assert_true(board._surface.get_shader_parameter("animate_meadow"))
	assert_true(board.is_processing())

	# Pausing hides the board and halts idle processing.
	screen.pause_button.pressed.emit()
	assert_false(board.visible)
	assert_false(board.is_processing())
	screen.pause_button.pressed.emit()
	assert_true(board.visible)
	assert_true(board.is_processing())


func test_replay_preview_safety_and_keyboard_focus_controls() -> void:
	var trees := PackedByteArray()
	trees.resize(25)
	trees[0] = 1
	trees[24] = 1
	var puzzle := TentsPuzzle.new(5, trees, PackedInt32Array([1, 0, 0, 0, 1]), PackedInt32Array([0, 1, 0, 1, 0]))
	var model := TentsLogic.new(puzzle)

	# 1. Replay preview board (MOUSE_FILTER_IGNORE) mounts meadow shader statically,
	# refuses focus/input, and never spins idle processing.
	var adapter := TentsReplayAdapter.new()
	var preview := adapter.setup_playback(model.board_state()) as TentsBoard
	add_child_autofree(preview)
	adapter.reset_to_state(model.board_state(), preview)
	await wait_process_frames(1)
	assert_eq(preview._surface.shader, TentsBoard.MEADOW_SHADER)
	assert_eq(preview.focus_mode, Control.FOCUS_NONE)
	assert_false(preview.is_processing(), "Replay preview must not run idle meadow redraw loop")
	assert_false(preview._surface.get_shader_parameter("animate_meadow"))

	watch_signals(preview)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = _cell_center(preview, 1)
	preview._gui_input(click)
	var key_t := InputEventKey.new()
	key_t.keycode = KEY_T
	key_t.pressed = true
	preview._gui_input(key_t)
	assert_signal_not_emitted(preview, "cell_tapped")
	assert_signal_not_emitted(preview, "tent_toggled")

	# 2. Keyboard focus, selected tool and direct Tent/Grass shortcuts.
	var screen = _screen()
	screen.logic = TentsLogic.new(puzzle)
	screen._setup_game({})
	var board: TentsBoard = screen.board
	assert_eq(board.focus_mode, Control.FOCUS_ALL)
	board.grab_focus()
	assert_true(board.has_focus())

	var right_key := InputEventKey.new()
	right_key.keycode = KEY_RIGHT
	right_key.pressed = true
	board._gui_input(right_key)  # Moves focus from tree (0,0) -> editable cell (1,0) = idx 1
	board._gui_input(key_t)
	assert_eq(screen.logic.cells[1], TentsLogic.TENT)

	var down_key := InputEventKey.new()
	down_key.keycode = KEY_DOWN
	down_key.pressed = true
	board._gui_input(down_key)  # Moves focus from (1,0) -> (1,1) = idx 6
	var key_g := InputEventKey.new()
	key_g.keycode = KEY_G
	key_g.pressed = true
	board._gui_input(key_g)
	assert_eq(screen.logic.cells[6], TentsLogic.GRASS)
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	board._gui_input(space)
	assert_eq(screen.logic.cells[6], TentsLogic.TENT)
	board._gui_input(space)
	assert_eq(screen.logic.cells[6], TentsLogic.EMPTY)
	board._gui_input(space)
	assert_eq(screen.logic.cells[6], TentsLogic.TENT)

