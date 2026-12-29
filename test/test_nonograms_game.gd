extends GutTest

const GAME := preload("res://scenes/nonograms_game.tscn")
const TEST_ROOT := "user://test_nonograms/"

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


func _cell_center(board: NonogramsBoard, col: int, row: int) -> Vector2:
	return board.get_cell_rect(col, row).get_center()


func _gallery_menu() -> GameMenu:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	viewport.gui_embed_subwindows = true
	add_child_autofree(viewport)
	var menu := load(Scenes.NONOGRAMS_MENU).instantiate() as GameMenu
	viewport.add_child(menu)
	menu.get_node("%GalleryButton").pressed.emit()
	return menu


func _follow_navigation(action: Callable) -> Node:
	# Exercise the real scene callback without replacing GUT or writing to the global recorder.
	var previous := get_tree().current_scene
	get_tree().current_scene = null
	get_tree().root.child_entered_tree.connect(func(scene: Node) -> void:
		if scene is GameScreen:
			scene._recorder = _replay
			scene._storage = _replay
	, CONNECT_ONE_SHOT)
	action.call()
	await wait_until(func() -> bool: return not SceneTransition.is_transitioning, 4.0)
	var destination := get_tree().current_scene
	get_tree().current_scene = previous
	assert_not_null(destination)
	if destination:
		autoqfree(destination)
	return destination


func _follow_launch(action: Callable) -> GameScreen:
	var game := await _follow_navigation(action) as GameScreen
	assert_not_null(game)
	if game:
		await wait_until(game._is_initialized, 4.0)
	return game


func _solve_and_continue(screen: GameScreen) -> GameDialog:
	for i in screen.logic.target_filled_count:
		screen._on_hint()
	assert_true(screen.continue_button.visible)
	assert_true(screen.find_children("*", "AcceptDialog", true, false).is_empty())
	screen.continue_button.pressed.emit()
	return screen.find_children("*", "AcceptDialog", true, false)[0] as GameDialog


func _save_picture(n: int, id: int) -> Dictionary:
	var data := NonogramsLogic.from_puzzle(NonogramsGenerator.generate(n, id)).serialize()
	data.merge({"random_seed": id, "elapsed_time": 28.0})
	NonogramsSaveAdapter.new().save(data)
	return data


func test_gallery_counts_distinct_wins_and_hides_unsolved_art_even_from_accessibility() -> void:
	GameStatsManager.set_counter("nonograms", NonogramsPicture.win_counter(5, 0), 3)
	GameStatsManager.set_counter("nonograms", NonogramsPicture.win_counter(10, 47), 1)
	GameStatsManager.set_counter("nonograms", "completed_s7", 9)
	var menu := _gallery_menu()
	var viewport := menu.get_viewport()
	var tabs := menu.get_node("%Gallery")._sizes as MenuChoices
	var levels := menu.get_node("%Levels") as GridContainer
	var scroll := menu.get_node("%LevelScroll") as ScrollContainer
	await wait_process_frames(4)
	assert_string_contains(menu.get_node("%GalleryButton").text, "2 / 144")
	assert_eq(Array(tabs.captions), ["1 / 48", "0 / 48", "1 / 48"])
	assert_string_contains(levels.get_child(0).accessibility_name, "ghost")
	assert_true(levels.get_child(0).get_child(0) is TextureRect)
	var unknown := levels.get_child(1) as Button
	assert_eq(unknown.text, "2")
	assert_eq(unknown.accessibility_name, "Play 5×5 · Level 2")
	assert_eq(unknown.tooltip_text, "")
	assert_eq(unknown.get_child_count(), 0)

	var motion := GutInputFactory.mouse_motion(levels.get_child(0).get_global_rect().get_center())
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(motion.position), true)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion = GutInputFactory.mouse_relative_motion(Vector2(0, -40), motion)
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_up(motion.position), true)
	await wait_process_frames(2)
	assert_gt(scroll.scroll_vertical, 0)
	assert_true(menu.find_children("*", "AcceptDialog", true, false).is_empty())
	var phone_columns := levels.columns
	viewport.size = Vector2i(1280, 800)
	await wait_process_frames(5)
	assert_gt(levels.columns, phone_columns)
	assert_false(scroll.get_v_scroll_bar().visible, "All levels fit after expanding to desktop width")
	for index in [1, 2]:
		tabs.get_child(index).pressed.emit()
		assert_eq(levels.get_child_count(), NonogramsPicture.count(NonogramsLogic.SIZES[index]))
		assert_eq(scroll.scroll_vertical, 0)
	assert_string_contains(levels.get_child(47).accessibility_name, "snow globe")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	viewport.push_input(esc, true)
	await wait_process_frames(2)
	assert_false(menu.get_node("%Gallery").visible)
	assert_true(menu.get_node("%MenuScroll").visible)
	assert_eq(menu._get_current_option_value(), 5)
	assert_false(SceneTransition.is_transitioning)


func test_gallery_resumes_only_the_matching_unfinished_picture() -> void:
	var saved := _save_picture(7, 3)
	var menu := _gallery_menu()
	var levels := menu.get_node("%Levels")
	assert_eq(levels.get_child(3).text, "4")
	menu.get_node("%Gallery")._sizes.get_child(1).pressed.emit()
	assert_string_contains(levels.get_child(3).text, "Resume")
	var screen := await _follow_launch(levels.get_child(3).pressed.emit)
	assert_eq(screen.puzzle_code().text(), "NONOGRAMS-7P-3")
	assert_gte(screen.elapsed_time, saved.elapsed_time)
	assert_eq(GameStatsManager.get_counter("nonograms", "games_started"), 0)
	assert_eq(GameStatsManager.get_counter("nonograms", "abandoned_s7"), 0)
	assert_eq(_solve_and_continue(screen).ok_button_text, "Next unsolved")


func test_gallery_wraps_skips_wins_and_finishes_the_size_without_starting_a_random_game() -> void:
	for id in range(1, 47):
		GameStatsManager.set_counter("nonograms", NonogramsPicture.win_counter(5, id), 2)
	GameStatsManager.set_counter("nonograms", NonogramsPicture.win_counter(7, 0), 1)
	MicroTutorial.mark_seen("nonograms")
	var menu := _gallery_menu()
	await wait_process_frames(4)
	var scroll := menu.get_node("%LevelScroll") as ScrollContainer
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
	var last := await _follow_launch(menu.get_node("%Levels").get_child(47).pressed.emit)
	var result := _solve_and_continue(last)
	assert_eq(result.ok_button_text, "Next unsolved")
	assert_string_contains(result.find_child("CopyPuzzleCode", true, false).text, "NONOGRAMS-5P-47")
	var first := await _follow_launch(result.confirmed.emit)
	assert_eq(first.puzzle_code().text(), "NONOGRAMS-5P-0")
	assert_ne(first.replay_id, last.replay_id)
	assert_false(first.is_timer_started())
	var final := _solve_and_continue(first)
	assert_eq(final.ok_button_text, "Back to gallery")
	assert_string_contains(final.dialog_text, "All 48 pictures")
	for button: Button in final.find_children("*", "Button", true, false):
		assert_ne(button.text, "Next unsolved")
	final.custom_action.emit(&"bookmark")
	assert_string_contains(final.dialog_text, "Replay bookmarked")
	var returned := await _follow_navigation(final.confirmed.emit) as GameMenu
	assert_eq(returned.get_node("%Gallery")._sizes.captions[0], "48 / 48")
	assert_eq(returned.get_node("%LevelScroll").scroll_vertical, 0)
	assert_true(returned.get_node("%Levels").get_child(0).has_focus())
	assert_false(NonogramsSaveAdapter.new().has_save())
	assert_eq(GameStatsManager.get_counter("nonograms", "games_started"), 2)


func test_gallery_resume_from_outside_the_menu_keeps_the_return_position_and_new_art() -> void:
	MicroTutorial.mark_seen("nonograms")
	var menu := _gallery_menu()
	menu.get_node("%Gallery")._sizes.get_child(1).pressed.emit()
	await wait_process_frames(4)
	var scroll := menu.get_node("%LevelScroll") as ScrollContainer
	scroll.scroll_vertical = 193
	var game := await _follow_launch(menu.get_node("%Levels").get_child(28).pressed.emit)
	var saved := NonogramsSaveAdapter.new().restore_if_resumable()
	assert_eq(saved.gallery_scroll, 193)
	game.queue_free()
	await wait_process_frames(1)
	var resumed := await _follow_launch(menu.config.resume_game.bind(saved))
	assert_eq(resumed.replay_id, saved.replay_id)
	var dialog := _solve_and_continue(resumed)
	var back: Button
	for button: Button in dialog.find_children("*", "Button", true, false):
		if button.text == "Back to gallery":
			back = button
	assert_not_null(back)
	var returned := await _follow_navigation(back.pressed.emit) as GameMenu
	assert_true(returned.get_node("%Gallery").visible)
	assert_eq(returned.get_node("%Gallery")._sizes.selected, 1)
	assert_eq(returned.get_node("%Gallery")._sizes.captions[1], "1 / 48")
	assert_eq(returned._get_current_option_value(), 5)
	var revealed := returned.get_node("%Levels").get_child(28) as Button
	assert_true(revealed.has_focus())
	assert_true(revealed.get_child(0) is TextureRect)
	var returned_scroll := returned.get_node("%LevelScroll") as ScrollContainer
	assert_true(returned_scroll.get_global_rect().encloses(revealed.get_global_rect()))


func test_gallery_reframes_return_tile_for_a_different_screen_size() -> void:
	var menu := _gallery_menu()
	var viewport := menu.get_viewport()
	var scroll := menu.get_node("%LevelScroll") as ScrollContainer
	menu.open_gallery(7, 28, 193)
	await wait_process_frames(5)
	assert_eq(scroll.scroll_vertical, 193)
	for size in [Vector2i(320, 568), Vector2i(1280, 800)]:
		viewport.size = size
		menu.open_gallery(10, 47, 0)
		await wait_process_frames(5)
		var tile := menu.get_node("%Levels").get_child(47) as Button
		assert_true(tile.has_focus())
		assert_true(scroll.get_global_rect().encloses(tile.get_global_rect()), str(size))
	viewport.size = Vector2i(320, 568)
	await wait_process_frames(5)
	assert_true(scroll.get_global_rect().encloses(menu.get_node("%Levels").get_child(47).get_global_rect()))


func test_gallery_replacement_keeps_the_chosen_level_through_the_first_play_guide() -> void:
	var saved := _save_picture(7, 4)
	var menu := _gallery_menu()
	var levels := menu.get_node("%Levels")
	levels.get_child(4).pressed.emit()
	var prompt := menu.find_children("*", "ConfirmationDialog", true, false)[0] as ConfirmationDialog
	prompt.canceled.emit()
	await wait_process_frames(2)
	assert_eq(NonogramsSaveAdapter.new().restore(), saved)
	assert_eq(GameStatsManager.get_counter("nonograms", "abandoned_s7"), 0)
	menu.get_node("%Gallery")._sizes.get_child(2).pressed.emit()
	levels.get_child(0).pressed.emit()
	prompt = menu.find_children("*", "ConfirmationDialog", true, false)[0]
	prompt.confirmed.emit()
	assert_eq(GameStatsManager.get_counter("nonograms", "abandoned_s7"), 1)
	var guide := menu.get_node(MicroTutorial.LAYER_NAME) as MicroTutorial
	assert_eq(guide.game_id, "nonograms")
	var screen := await _follow_launch(guide.skip_tutorial)
	assert_eq(screen.puzzle_code().text(), "NONOGRAMS-10P-0")
	assert_eq(NonogramsSaveAdapter.new().restore_if_resumable().picture_id, 0)
	for i in screen.logic.target_filled_count:
		screen._on_hint()
	assert_eq(GameStatsManager.get_counter("nonograms", NonogramsPicture.win_counter(10, 0)), 1)
	assert_false(NonogramsSaveAdapter.new().has_save())


func test_gallery_opens_picture_code_in_practice_without_replacing_the_current_level() -> void:
	var saved := _save_picture(5, 0)
	GameStatsManager.set_counter("nonograms", NonogramsPicture.win_counter(10, 47), 2)
	var menu := _gallery_menu()
	assert_string_contains(menu.get_node("%Levels").get_child(0).text, "Resume")
	menu.get_node("%Gallery")._sizes.get_child(2).pressed.emit()
	menu.get_node("%Levels").get_child(47).pressed.emit()
	var dialog := menu.find_children("*", "AcceptDialog", true, false)[0] as GameDialog
	assert_eq(dialog.title, "Snow Globe")
	assert_string_contains(dialog.find_child("CopyPuzzleCode", true, false).text, "NONOGRAMS-10P-47")
	assert_eq(NonogramsSaveAdapter.new().restore(), saved)
	var practice := await _follow_launch(dialog.confirmed.emit)
	assert_eq(practice.puzzle_code().text(), "NONOGRAMS-10P-47")
	for i in practice.logic.target_filled_count:
		practice._on_hint()
	assert_true(practice.logic.is_completed)
	practice.continue_button.pressed.emit()
	var result := practice.find_children("*", "AcceptDialog", true, false)[0] as GameDialog
	assert_eq(result.ok_button_text, "Play this puzzle again")
	assert_eq(GameStatsManager.get_counter("nonograms", NonogramsPicture.win_counter(10, 47)), 2)
	assert_eq(NonogramsSaveAdapter.new().restore(), saved)
	assert_true(GameStatsManager.get_history("nonograms").is_empty())


func test_nonograms_appears_once_on_upgrading_a_custom_hub_without_unlocking_carom() -> void:
	var old_order := GameRegistry.default_hub_order()
	assert_eq(old_order.count("nonograms"), 1)
	old_order.erase("nonograms")
	old_order.reverse()
	PlatformSettings.set_section_value("hub", "game_order", old_order)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	var was_setup := PlayerIdentity.is_setup_complete
	PlayerIdentity.is_setup_complete = true
	var hub := load(Scenes.GAME_PICKER).instantiate() as Control
	viewport.add_child(hub)
	PlayerIdentity.is_setup_complete = was_setup
	await wait_process_frames(4)

	var order := GameRegistry.hub_order()
	assert_eq(order.pop_front(), "nonograms")
	assert_eq(order, old_order)
	assert_true(hub._game_buttons.nonograms.is_visible_in_tree())
	assert_eq(hub._game_buttons.nonograms.get_index(), 0)
	assert_false(hub._game_buttons.carom.visible)
	assert_true(AchievementCatalog.is_available("nonograms_first_win"))


func test_menu_launch_is_unranked_and_supports_all_sizes() -> void:
	var menu := load(Scenes.NONOGRAMS_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	await wait_process_frames(2)

	var choices := menu.get_node("%SizeButton") as MenuChoices
	assert_eq(Array(choices.labels), ["5×5", "7×7", "10×10"])
	assert_eq(Array(menu.config.option_values), [5, 7, 10])
	assert_true(menu.config.leaderboard_modes.is_empty(), "Nonograms is unranked")
	assert_false(menu.get_node("%LeaderboardButton").visible, "Unranked game hides Leaderboard button")
	assert_true(menu.get_node("%StatsButton").visible)
	assert_true(menu.get_node("%HelpButton").visible)

	choices.selected = 2
	var params: LaunchParams = menu._build_launch_params(menu._get_current_option_value())
	assert_eq(params.option_value, 10)

	var screen = _screen()
	screen.launch(params)
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	assert_eq(screen.logic.size, 10)
	assert_string_contains(screen.get_node("%Title").text, "10×10")


func _drag_screen(n: int, viewport_size := Vector2i(390, 844)) -> GameScreen:
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	add_child_autofree(viewport)
	var screen := GAME.instantiate()
	screen._recorder = _replay
	screen._storage = _replay
	screen._suppress_auto_resume = true
	viewport.add_child(screen)

	screen.logic = NonogramsLogic.from_puzzle(NonogramsGenerator.fallback_puzzle(n))
	screen.begin_session({}, 42)
	await wait_process_frames(3)
	return screen


func test_stamps_and_completed_clue_sweep_cancel_on_one_stroke_undo() -> void:
	var old_motion := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	var screen := await _drag_screen(5)
	var board: NonogramsBoard = screen.board
	var first := board.logic.solution.find(1)
	var row := first / 5
	screen._on_stroke_started(first, false)
	for i in range(first + 1, (row + 1) * 5):
		if board.logic.solution[i]:
			screen._on_stroke_continued(i)
	screen._on_stroke_ended()
	assert_lt(board._motion.progress(first), 1.0)
	assert_lt(board._motion.progress(-1 - row), 1.0)
	screen._on_undo()
	assert_eq(board.logic.cells[first], NonogramsLogic.EMPTY)
	assert_eq(board._motion.progress(first), 1.0)
	assert_eq(board._motion.progress(-1 - row), 1.0)
	PlatformSettings.reduce_motion = old_motion


func test_drag_paint_mouse_touch_right_click_emulation_and_single_stroke_undo() -> void:
	var screen := await _drag_screen(5)
	var board: NonogramsBoard = screen.board
	var logic: NonogramsLogic = screen.logic
	assert_gt(board.grid_rect().size.x, 0.0)

	# 1. Mouse drag-paint across cells (0,1) -> (3,1) in Fill mode: fills 4 cells as ONE undo stroke
	var p0 := _cell_center(board, 0, 1)
	var p3 := _cell_center(board, 3, 1)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = p0
	board._gui_input(down)
	assert_true(DragEffect._suppressed, "DragEffect must be suppressed during board drag")

	var move := InputEventMouseMotion.new()
	move.position = p3
	board._gui_input(move)

	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = p3
	board._gui_input(up)
	assert_false(DragEffect._suppressed, "DragEffect must be unsuppressed after drag release")

	for c in [0, 1, 2, 3]:
		assert_eq(logic.cells[5 + c], NonogramsLogic.FILLED, "Cell (%d,1) should be filled" % c)
	assert_eq(logic.history.undo_size(), 1, "4-cell drag must commit as 1 undo stroke")

	# 2. Right-click toggles Mark X directly without switching tool
	var rc_pos := _cell_center(board, 0, 0)
	var rdown := InputEventMouseButton.new()
	rdown.button_index = MOUSE_BUTTON_RIGHT
	rdown.pressed = true
	rdown.position = rc_pos
	board._gui_input(rdown)
	var rup := InputEventMouseButton.new()
	rup.button_index = MOUSE_BUTTON_RIGHT
	rup.pressed = false
	rup.position = rc_pos
	board._gui_input(rup)
	assert_eq(logic.cells[0], NonogramsLogic.MARKED_X)

	# 3. Touch drag in Mark X mode across row 1 marks blank (4,1) while protecting filled (3,1)
	screen.mark_button.button_pressed = true
	var tdown := InputEventScreenTouch.new()
	tdown.index = 0
	tdown.pressed = true
	tdown.position = _cell_center(board, 4, 1)
	board._gui_input(tdown)
	var tdrag := InputEventScreenDrag.new()
	tdrag.index = 0
	tdrag.position = _cell_center(board, 2, 1)
	board._gui_input(tdrag)
	var tup := InputEventScreenTouch.new()
	tup.index = 0
	tup.pressed = false
	tup.position = _cell_center(board, 2, 1)
	board._gui_input(tup)
	assert_eq(logic.cells[9], NonogramsLogic.MARKED_X, "Blank cell (4,1) marked X")
	assert_eq(logic.cells[8], NonogramsLogic.FILLED, "Already-filled (3,1) protected during blank->X sweep")

	# 4. Emulated mouse from touch must be ignored
	screen.fill_button.button_pressed = true
	var emu := InputEventMouseButton.new()
	emu.device = InputEvent.DEVICE_ID_EMULATION
	emu.button_index = MOUSE_BUTTON_LEFT
	emu.pressed = true
	emu.position = _cell_center(board, 4, 1)
	board._gui_input(emu)
	assert_eq(logic.cells[9], NonogramsLogic.MARKED_X, "Emulated mouse event must be ignored")

	# 5. Drag from filled cell (0,1) -> (3,1) erases cleanly
	down.position = p0
	board._gui_input(down)
	move.position = p3
	board._gui_input(move)
	up.position = p3
	board._gui_input(up)
	for c in [0, 1, 2, 3]:
		assert_eq(logic.cells[5 + c], NonogramsLogic.EMPTY, "Drag from filled must erase")

	# Undo restores the erased 4-cell stroke in one step
	screen.undo_button.pressed.emit()
	for c in [0, 1, 2, 3]:
		assert_eq(logic.cells[5 + c], NonogramsLogic.FILLED)


func test_straight_drag_waits_out_corner_jitter_then_retracts_across_the_start() -> void:
	var screen := await _drag_screen(10, Vector2i(320, 568))
	var board: NonogramsBoard = screen.board
	var logic: NonogramsLogic = screen.logic
	var start := board.get_cell_rect(2, 4).end - Vector2.ONE
	board._gui_input(GutInputFactory.mouse_left_button_down(start))
	board._gui_input(GutInputFactory.mouse_motion(start + Vector2(0, 3)))
	board._gui_input(GutInputFactory.mouse_motion(_cell_center(board, 3, 5)))
	assert_eq(logic.filled_count, 1, "A corner crossing must not paint either neighbor")
	assert_eq(board.stroke_length(), 0)
	board._gui_input(GutInputFactory.mouse_motion(_cell_center(board, 7, 5)))
	assert_eq(board.stroke_length(), 6)
	assert_eq(logic.filled_count, 6)
	for i in range(42, 48):
		assert_eq(logic.cells[i], NonogramsLogic.FILLED)
	board._gui_input(GutInputFactory.mouse_motion(_cell_center(board, 2, 9)))
	assert_eq(board.stroke_length(), 1)
	assert_eq(logic.filled_count, 1)
	var end := _cell_center(board, 1, 9)
	board._gui_input(GutInputFactory.mouse_motion(end))
	assert_eq(board.stroke_length(), 2)
	assert_eq(_replay.active_frame_count(), 0)
	board._gui_input(GutInputFactory.mouse_left_button_up(end))
	assert_eq(board.stroke_length(), 0)
	assert_eq(logic.filled_count, 2)
	assert_eq(logic.cells[41], NonogramsLogic.FILLED)
	assert_eq(logic.cells[42], NonogramsLogic.FILLED)
	assert_eq(logic.history.undo_size(), 1)
	assert_eq(_replay.active_frame_count(), 1)
	var frame: Dictionary = _replay._active_replay.frames[0]
	assert_eq(frame.input_event.payload.edits, [
		{"index": 42, "value": NonogramsLogic.FILLED},
		{"index": 41, "value": NonogramsLogic.FILLED},
	])
	screen.undo_button.pressed.emit()
	assert_eq(logic.filled_count, 0)
	screen.redo_button.pressed.emit()
	assert_eq(logic.filled_count, 2)


func test_locked_column_counts_protected_cells_and_settles_on_cancel_and_pause() -> void:
	var screen := await _drag_screen(10, Vector2i(320, 568))
	var board: NonogramsBoard = screen.board
	var logic: NonogramsLogic = screen.logic
	var filled := _cell_center(board, 4, 5)
	board._gui_input(GutInputFactory.mouse_left_button_down(filled))
	board._gui_input(GutInputFactory.mouse_left_button_up(filled))
	screen.mark_button.button_pressed = true
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = _cell_center(board, 4, 0)
	board._gui_input(touch)
	var drag := InputEventScreenDrag.new()
	drag.position = _cell_center(board, 4, 4)
	board._gui_input(drag)
	var mirrored := PlatformSettings.mirror_controls
	PlatformSettings.mirror_controls = false
	assert_lt(board.stroke_badge_rect().get_center().x, drag.position.x)
	PlatformSettings.mirror_controls = true
	assert_gt(board.stroke_badge_rect().get_center().x, drag.position.x)
	drag.position = _cell_center(board, 9, 9)
	board._gui_input(drag)
	assert_true(Rect2(Vector2.ZERO, board.size).encloses(board.stroke_badge_rect()))
	PlatformSettings.mirror_controls = mirrored
	assert_eq(board.stroke_length(), 10)
	assert_eq(logic.cells[54], NonogramsLogic.FILLED)
	assert_eq(logic.cells[94], NonogramsLogic.MARKED_X)
	assert_eq(logic.cells[99], NonogramsLogic.EMPTY)
	touch.pressed = false
	touch.canceled = true
	board._gui_input(touch)
	assert_eq(board.stroke_length(), 0)
	assert_false(DragEffect._suppressed)
	assert_eq(logic.history.undo_size(), 2)
	assert_eq(_replay.active_frame_count(), 2)
	assert_eq(_replay._active_replay.frames.back().input_event.payload.edits.size(), 9)

	# Erase from the other end, then shorten the line before pausing.
	board._gui_input(GutInputFactory.mouse_right_button_down(_cell_center(board, 4, 9)))
	board._gui_input(GutInputFactory.mouse_motion(_cell_center(board, 4, 0)))
	board._gui_input(GutInputFactory.mouse_motion(_cell_center(board, 1, 7)))
	assert_eq(board.stroke_length(), 3)
	screen.pause_button.pressed.emit()
	assert_eq(board.stroke_length(), 0)
	assert_false(DragEffect._suppressed)
	assert_eq(logic.cells[64], NonogramsLogic.MARKED_X)
	assert_eq(logic.cells[54], NonogramsLogic.FILLED)
	assert_eq(logic.cells[74], NonogramsLogic.EMPTY)
	screen.pause_button.pressed.emit()
	board._gui_input(GutInputFactory.mouse_right_button_up(_cell_center(board, 4, 0)))
	assert_eq(_replay.active_frame_count(), 3)
	assert_eq(_replay._active_replay.frames.back().input_event.payload.edits.size(), 3)
	screen.undo_button.pressed.emit()
	assert_eq(logic.cells[74], NonogramsLogic.MARKED_X)
	assert_eq(logic.cells[94], NonogramsLogic.MARKED_X)


func test_focus_loss_finishes_once_and_next_stroke_can_be_freehand() -> void:
	var screen := await _drag_screen(5)
	var board: NonogramsBoard = screen.board
	var logic: NonogramsLogic = screen.logic
	board._gui_input(GutInputFactory.mouse_left_button_down(_cell_center(board, 0, 0)))
	board._gui_input(GutInputFactory.mouse_motion(_cell_center(board, 2, 0)))
	board.notification(NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	assert_eq(board.stroke_length(), 0)
	assert_eq(_replay.active_frame_count(), 1)
	assert_eq(logic.history.undo_size(), 1)
	var original: String = GameRulesRegistry.get_rule("nonograms", "drag_style")
	GameRulesRegistry.set_rule("nonograms", "drag_style", "freehand")
	board._gui_input(GutInputFactory.mouse_left_button_down(_cell_center(board, 0, 1)))
	board._gui_input(GutInputFactory.mouse_motion(_cell_center(board, 2, 3)))
	board._gui_input(GutInputFactory.mouse_motion(_cell_center(board, 2, 1)))
	assert_eq(board.stroke_length(), 0)
	board._gui_input(GutInputFactory.mouse_left_button_up(_cell_center(board, 2, 1)))
	GameRulesRegistry.set_rule("nonograms", "drag_style", original)
	assert_eq(logic.cells[11], NonogramsLogic.FILLED)
	assert_eq(logic.cells[17], NonogramsLogic.FILLED)
	assert_eq(logic.cells[7], NonogramsLogic.FILLED)
	assert_eq(_replay.active_frame_count(), 2)
	screen.undo_button.pressed.emit()
	assert_eq(logic.filled_count, 3)


func test_pause_blocks_input_and_preserves_state() -> void:
	var screen = _screen()
	var puzzle := NonogramsGenerator.fallback_puzzle(5)
	screen.logic = NonogramsLogic.new(5, puzzle["row_clues"], puzzle["col_clues"], puzzle["solution"])
	screen.begin_session({}, 12)
	await wait_process_frames(2)

	screen.pause_button.pressed.emit()
	assert_true(screen.is_paused)
	assert_false(screen.board.visible)
	assert_true(screen.hint_button.disabled)
	assert_true(screen.undo_button.disabled)
	screen._on_hint()
	assert_eq(screen.logic.hints_used, 0, "Hint must not fire while paused")

	screen.pause_button.pressed.emit()
	assert_false(screen.is_paused)
	assert_true(screen.board.visible)
	assert_false(screen.hint_button.disabled)


func test_custom_dark_and_light_palette_switch_mid_game_updates_colors_and_keeps_state() -> void:
	var palette := AppTheme.palette
	var original_mode := palette.get_mode()
	var original_index := palette.active_custom_palette_index
	AppTheme.set_theme_mode("light")

	var screen = _screen()
	screen.start_new_game(5, 1)
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	screen.mark_button.button_pressed = true
	# Force a conflict on row 0 ([1, 1]) by filling 3 squares
	screen.logic.apply_stroke([0, 1, 2], NonogramsLogic.FILLED)
	screen._refresh_controls()
	assert_true(screen.logic.has_conflict)
	assert_string_contains(screen.status.text, "conflict")

	# Simulate Settings push (screen leaves tree, palette changes, screen returns)
	remove_child(screen)
	var dark_accent := Color(1.4, 1.1, 0.2)
	var dark_sec := Color(0.2, 1.4, 0.6)
	var dark_err := Color(1.0, 0.2, 0.3)
	var dark_idx := palette.add_custom_palette("NonoDark", Color("0c0820"), dark_accent, dark_sec, dark_err)
	palette.active_custom_palette_index = dark_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_true(AppTheme.uses_glow(), "Dark custom palette uses glow")
	assert_eq(screen.status.get_theme_color("font_color"), dark_err)
	assert_eq(screen.hint_button.get_theme_color("font_color"), dark_sec)
	assert_true(screen.mark_button.button_pressed, "Tool selection must survive theme switch")

	# Switch to a light custom palette (must disable glow and update colors)
	remove_child(screen)
	var light_accent := Color(0.08, 0.16, 0.48)
	var light_sec := Color(0.45, 0.12, 0.58)
	var light_err := Color(0.75, 0.08, 0.18)
	var light_idx := palette.add_custom_palette("NonoLight", Color("f7f8fb"), light_accent, light_sec, light_err)
	palette.active_custom_palette_index = light_idx
	AppTheme.set_theme_mode("custom")
	add_child(screen)
	assert_false(AppTheme.uses_glow(), "Light custom palette must not enable bloom")
	assert_eq(screen.status.get_theme_color("font_color"), light_err)
	assert_eq(screen.hint_button.get_theme_color("font_color"), light_sec)
	assert_true(screen.mark_button.button_pressed)
	assert_true(screen.logic.has_conflict)
	assert_eq(screen.logic.picture.subject, "a heart")
	assert_eq(screen.board.accessibility_name, "", "Returning from Settings must not reveal the answer")

	palette.remove_custom_palette(light_idx)
	palette.remove_custom_palette(dark_idx)
	palette.active_custom_palette_index = original_index
	AppTheme.set_theme_mode(original_mode)


func test_resume_unranked_win_stats_and_replay_stroke_playback_and_seek() -> void:
	var screen = _screen()
	screen.start_new_game(5, 0)
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	assert_eq(screen.random_seed, 0)
	assert_eq(screen.logic.reveal_message(), "", "The subject stays hidden until solved")
	var sol: PackedByteArray = screen.logic.solution.duplicate()
	var sol_fills: Array[int] = []
	for i in sol.size():
		if sol[i] == 1:
			sol_fills.append(i)
	assert_gt(sol_fills.size(), 2)

	# Paint a 2-cell stroke, apply a hint, then undo the hint
	screen.elapsed_time = 24.5
	screen._on_stroke_started(sol_fills[0], false)
	screen._on_stroke_continued(sol_fills[1])
	screen._on_stroke_ended()
	screen._on_hint()
	screen.undo_button.pressed.emit()

	var adapter := NonogramsSaveAdapter.new()
	var saved := adapter.restore_if_resumable()
	assert_false(saved.is_empty())

	# Verify show_saved_board displays in-progress cells on passive preview board
	var replay_adapter := NonogramsReplayAdapter.new()
	var preview := replay_adapter.setup_playback(saved) as NonogramsBoard
	add_child_autofree(preview)
	replay_adapter.show_saved_board(saved, preview)
	assert_eq(preview.accessibility_name, "")
	assert_eq(preview.logic.cells[sol_fills[0]], NonogramsLogic.FILLED)
	assert_eq(preview.logic.cells[sol_fills[1]], NonogramsLogic.FILLED)

	# Destroy screen and resume from save
	screen.queue_free()
	await wait_process_frames(1)
	screen = _screen()
	screen.resume_game(saved)
	assert_eq(screen.elapsed_time, 24.5)
	assert_eq(screen.logic.hints_used, 1)
	assert_eq(screen.logic.cells[sol_fills[0]], NonogramsLogic.FILLED)
	assert_eq(GameStatsManager.get_counter("nonograms", "started_s5"), 1)

	# Complete the puzzle via strokes & verify UNRANKED (no leaderboard_score_ready)
	watch_signals(GameEvents)
	screen.redo_button.pressed.emit()
	for idx in sol_fills:
		if screen.logic.cells[idx] != NonogramsLogic.FILLED and not screen.logic.is_completed:
			screen._on_stroke_started(idx, false)
			screen._on_stroke_ended()

	assert_true(screen.logic.is_completed)
	assert_eq(screen.board.accessibility_name, "You revealed a ghost!")
	assert_true(screen.continue_button.visible)
	assert_false(screen.get_node("%Tools").visible)
	assert_false(adapter.has_save(), "Win must clear save")
	assert_signal_not_emitted(GameEvents, "leaderboard_score_ready",
		"Nonograms must not submit leaderboard scores")
	assert_eq(GameStatsManager.get_counter("nonograms", "completed_s5"), 1)
	assert_eq(GameStatsManager.get_counter("nonograms", NonogramsPicture.win_counter(5, 0)), 1)
	assert_eq(GameStatsManager.get_counter("nonograms", "best_s5"), 24500)
	assert_eq(GameStatsManager.get_counter("nonograms", "unassisted_wins"), 0)

	# Verify full replay playback AND backward seeking via reset_to_state
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	assert_false(replay.is_empty())
	var initial := replay_adapter.get_initial_state(replay)
	var visual := replay_adapter.setup_playback(initial) as NonogramsBoard
	add_child_autofree(visual)
	replay_adapter.reset_to_state(initial, visual)
	assert_eq(visual.logic.filled_count, 0)
	for frame in replay["frames"]:
		replay_adapter.apply_frame(frame, visual, true)
	assert_eq(visual.logic.cells, screen.logic.cells)
	assert_true(visual.logic.is_completed)
	assert_eq(visual.accessibility_name, "You revealed a ghost!")

	# Seek backward to frame 0 (first 2-cell stroke)
	replay_adapter.reset_to_state(initial, visual)
	assert_eq(visual.logic.filled_count, 0)
	assert_eq(visual.accessibility_name, "")
	replay_adapter.apply_frame(replay["frames"][0], visual, false)
	assert_eq(visual.logic.cells[sol_fills[0]], NonogramsLogic.FILLED)
	assert_eq(visual.logic.cells[sol_fills[1]], NonogramsLogic.FILLED)

	await wait_seconds(0.6)
	assert_true(screen.find_children("*", "AcceptDialog", true, false).is_empty(),
		"Keep the full picture visible until the player continues")
	screen.continue_button.pressed.emit()
	var dialogs := screen.find_children("*", "AcceptDialog", true, false)
	assert_eq(dialogs.size(), 1)
	if not dialogs.is_empty():
		assert_eq(dialogs[0].ok_button_text, "Play Again")
		assert_eq(dialogs[0].title, "You revealed a ghost!")
		var artwork := dialogs[0].find_child("RevealedArtwork", true, false)
		assert_not_null(artwork, "Win dialog must display the clean revealed mini-artwork")
		assert_eq(artwork.accessibility_name, "You revealed a ghost!")
		dialogs[0].canceled.emit()
		await wait_process_frames(2)
		assert_false(screen.continue_button.disabled)


func test_picture_reveal_fades_board_and_respects_reduce_motion() -> void:
	var orig_reduce := PlatformSettings.reduce_motion
	var puzzle := NonogramsGenerator.fallback_puzzle(5)
	var sol: PackedByteArray = puzzle["solution"]

	# 1. With reduce_motion enabled, win triggers an instant clean reveal (progress = 1.0, tray faded out).
	PlatformSettings.set_reduce_motion(true)
	var screen = _screen()
	screen.logic = NonogramsLogic.new(5, puzzle["row_clues"], puzzle["col_clues"], sol)
	screen.begin_session({}, 55)
	await wait_process_frames(2)
	assert_eq(screen.board.get_reveal_progress(), 0.0)
	assert_almost_eq(screen.board._tray.modulate.a, 1.0, 0.01)

	# Mark an empty cell with X and fill every solution cell via real strokes so replay records all moves.
	var first_empty := -1
	var sol_fills: Array[int] = []
	for i in sol.size():
		if sol[i] == 0 and first_empty < 0:
			first_empty = i
		elif sol[i] == 1:
			sol_fills.append(i)
	if first_empty >= 0:
		screen._on_stroke_started(first_empty, true)
		screen._on_stroke_ended()
	for idx in sol_fills:
		if not screen.logic.is_completed:
			screen._on_stroke_started(idx, false)
			screen._on_stroke_ended()

	assert_true(screen.logic.is_completed)
	assert_eq(screen.board.accessibility_name, "Picture complete!", "Legacy games have no guessed subject")
	assert_eq(screen.board.get_reveal_progress(), 1.0,
		"reduce_motion must snap picture reveal straight to 1.0")
	assert_true(screen.board.is_picture_revealed())
	assert_almost_eq(screen.board._tray.modulate.a, 0.0, 0.01,
		"Glass tile gridlines must fade out completely on reveal")

	# Reset restores gameplay board chrome cleanly.
	screen.board.reset_picture_reveal()
	assert_eq(screen.board.get_reveal_progress(), 0.0)
	assert_almost_eq(screen.board._tray.modulate.a, 1.0, 0.01)

	# 2. With reduce_motion disabled, reveal starts smoothly (< 1.0) and finishes to 1.0.
	PlatformSettings.set_reduce_motion(false)
	screen.board.start_picture_reveal(true)
	assert_lt(screen.board.get_reveal_progress(), 1.0,
		"Animated picture reveal should tween smoothly rather than snapping immediately")
	await wait_seconds(0.55)
	assert_true(screen.board.is_picture_revealed(),
		"Animated picture reveal must complete to 1.0")
	assert_almost_eq(screen.board._tray.modulate.a, 0.0, 0.01)

	# 3. Replay adapter reveals on final frame and resets on backward seek.
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	var replay_adapter := NonogramsReplayAdapter.new()
	var initial := replay_adapter.get_initial_state(replay)
	var visual := replay_adapter.setup_playback(initial) as NonogramsBoard
	add_child_autofree(visual)
	replay_adapter.reset_to_state(initial, visual)
	assert_eq(visual.get_reveal_progress(), 0.0)
	for frame in replay["frames"]:
		replay_adapter.apply_frame(frame, visual, true)
	assert_true(visual.is_picture_revealed(), "Replay reaching completion should showcase picture reveal")
	replay_adapter.reset_to_state(initial, visual)
	assert_eq(visual.get_reveal_progress(), 0.0, "Backward seek must restore gameplay gridlines & clues")

	PlatformSettings.set_reduce_motion(orig_reduce)


func test_nonograms_prefetch_warms_by_size_and_bypasses_explicit_seed() -> void:
	# Menu warms prefetch for selected size.
	var menu := load(Scenes.NONOGRAMS_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	await wait_process_frames(2)
	var key5 := PuzzlePrefetchCache.make_key("nonograms", 5)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key5), 4.0)
	assert_true(PuzzlePrefetchCache.has_ready(key5), "NonogramsMenu must warm prefetch cache for active size")
	menu.queue_free()
	await wait_process_frames(1)

	# Seed a deterministic cache entry and verify explicit seed bypasses it while normal launch consumes it.
	PuzzlePrefetchCache.clear()
	var fallback := NonogramsGenerator.fallback_puzzle(5)
	PuzzlePrefetchCache.prefetch(key5, 4242, func(_c: Callable) -> Dictionary: return fallback)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key5), 3.0)

	var seeded = _screen()
	seeded.start_new_game(5, 77)
	await wait_until(func() -> bool: return seeded._is_initialized(), 4.0)
	assert_eq(seeded.random_seed, 77, "Explicit seed must bypass prefetch cache")
	assert_true(PuzzlePrefetchCache.has_ready(key5), "Explicit seed must not consume cached puzzle")
	seeded.queue_free()
	await wait_process_frames(1)

	var params := LaunchParams.new()
	params.option_value = 5
	var screen = _screen()
	screen.launch(params)
	assert_true(screen._is_initialized(), "Launch without explicit seed must consume prefetched Nonograms puzzle")
	assert_eq(screen.random_seed, 4242)


func test_menu_and_play_again_use_persistent_picture_wins_after_history_expires() -> void:
	var n := 7
	var last_id := NonogramsPicture.count(n) - 1
	for id in last_id:
		GameStatsManager.increment_counter("nonograms", NonogramsPicture.win_counter(n, id))
	var menu := load(Scenes.NONOGRAMS_MENU).instantiate() as GameMenu
	add_child_autofree(menu)
	var choices := menu.get_node("%SizeButton") as MenuChoices
	choices.selected = 1
	menu._warm_prefetch()
	var key := PuzzlePrefetchCache.make_key("nonograms", n)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 4.0)
	var screen = _screen()
	screen.start_new_game(n)
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	assert_eq(screen.logic.picture.id, last_id)
	for i in n * n:
		if screen.logic.solution[i] == 1:
			screen._on_stroke_started(i, false)
			screen._on_stroke_ended()
	assert_true(screen.logic.is_completed)
	await wait_until(func() -> bool: return PuzzlePrefetchCache.has_ready(key), 4.0)
	var next := PuzzlePrefetchCache.take(key)
	assert_false(next.is_empty())
	if not next.is_empty():
		assert_ne(next.result.picture.id, last_id, "The new round should not open with the previous picture")


func test_solving_a_shared_picture_does_not_advance_the_regular_rotation() -> void:
	var screen = _screen()
	var code := PuzzleCode.parse("NONOGRAMS-10P-47")
	screen.launch_practice(code, Scenes.GAME_PICKER)
	await wait_until(func() -> bool: return screen._is_initialized(), 4.0)
	for i in screen.logic.target_filled_count:
		screen._on_hint()
	assert_eq(screen.logic.reveal_message(), "You revealed a snow globe!")
	assert_true(GameStatsManager.get_counters("nonograms").is_empty())
	assert_true(GameStatsManager.get_history("nonograms").is_empty())
