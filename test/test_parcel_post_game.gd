extends GutTest

const GAME := preload("res://scenes/parcel_post_game.tscn")
const MENU := preload("res://scenes/parcel_post_menu.tscn")
const Doubles := preload("res://test/test_game_screen.gd")
const ROOT := "user://test_parcel_post/"

var _replay: Node
var _save_path: String
var _settings_path: String
var _stats_path: String
var _submission: bool


func before_each() -> void:
	_save_path = GameSaveManager.save_path
	_settings_path = PlatformSettings.save_path
	_stats_path = GameStatsManager.save_path
	_submission = PlayerIdentity.leaderboard_data_enabled
	PlayerIdentity.leaderboard_data_enabled = false
	GameSaveManager.save_path = ROOT + "saves.cfg"
	GameStatsManager.save_path = ROOT + "stats.cfg"
	PlatformSettings.save_path = ROOT + "settings.cfg"
	_open_replays()
	GameStatsManager.clear_all()


func _open_replays() -> void:
	_replay = preload("res://scripts/autoload/replay_system.gd").new()
	_replay.active_replay_path = ROOT + "active.json"
	_replay.replays_dir = ROOT
	_replay.index_path = ROOT + "index.json"
	_replay.legacy_replays_path = ROOT + "legacy.json"
	add_child_autofree(_replay)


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


func _screen():
	var viewport := SubViewport.new()
	viewport.size = Vector2i(390, 844)
	add_child_autofree(viewport)
	viewport.notify_mouse_entered()
	var screen := GAME.instantiate()
	screen._recorder = _replay
	screen._storage = _replay
	screen._achievements = Doubles.MockAchievements.new()
	screen._sound = Doubles.MockSound.new()
	screen._haptic = Doubles.MockHaptic.new()
	viewport.add_child(screen)
	screen.set_process(false)
	return screen


func _point(board: ParcelPostBoard, i: int) -> Vector2:
	return board.get_global_transform() * board.cell_rect(i).get_center()


func _key(board: ParcelPostBoard, code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	board.get_viewport().push_input(event, true)
	event.pressed = false
	board.get_viewport().push_input(event, true)


func test_van_reverses_in_place_and_follows_streets_through_rapid_turns() -> void:
	var screen = _screen()
	screen.start_new_game(0, 0)
	await wait_process_frames(3)
	var board: ParcelPostBoard = screen.board
	var was_reduced := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	_key(board, KEY_RIGHT)
	board._motion._tweens[0].custom_step(0.015)
	var pickup := board._van_position()
	assert_between(pickup.x, 0.01, 0.99)
	assert_eq(board.logic.bag, "A")
	_key(board, KEY_Z)
	assert_eq(board.logic.at, 6)
	assert_true(board._van_position().is_equal_approx(pickup))
	board._motion._tweens[0].custom_step(0.01)
	assert_lt(board._van_position().x, pickup.x)
	_key(board, KEY_Y)
	_key(board, KEY_RIGHT)
	_key(board, KEY_UP)
	assert_eq(board.logic.at, 5)
	board._motion._tweens[0].custom_step(0.005)
	assert_eq(board._van_position().y, 2.0, "Finish the last horizontal street before turning")
	_key(board, KEY_LEFT)
	assert_eq(board.logic.at, 4)
	for step in 10:
		board._motion._tweens[0].custom_step(0.006)
		var p := board._van_position()
		assert_true(is_equal_approx(p.x, 2.0) or is_equal_approx(p.y, 1.0), "Stay on the street")
	screen._on_pause()
	assert_true(board._motion._tweens.is_empty())
	assert_eq(board._van_position(), Vector2.ONE)
	PlatformSettings.reduce_motion = was_reduced


func test_mouse_touch_backtracking_keyboard_pause_and_recoverable_restart() -> void:
	var screen = _screen()
	screen.start_new_game(0, 0)
	await wait_process_frames(3)
	var board: ParcelPostBoard = screen.board
	var vp := board.get_viewport()
	assert_eq(screen.puzzle_code().text(), "PARCELPOST-0C-0")
	assert_false(screen.is_timer_started())
	vp.push_input(GutInputFactory.mouse_left_button_down(_point(board, 6)), true)
	for i in [7, 8, 7]:
		var motion := GutInputFactory.mouse_motion(_point(board, i))
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		vp.push_input(motion, true)
	vp.push_input(GutInputFactory.mouse_left_button_up(_point(board, 7)), true)
	assert_true(screen.is_timer_started())
	assert_eq(board.logic.path, [6, 7])
	assert_eq(board.logic.bag, "A")
	assert_eq(screen._sound.calls.back(), "play_erase")
	var finger := InputEventScreenTouch.new()
	finger.position = _point(board, 7)
	finger.pressed = true
	vp.push_input(finger, true)
	for i in [6, 8, 5, 8]:
		var drag := InputEventScreenDrag.new()
		drag.position = _point(board, i)
		vp.push_input(drag, true)
		if i == 6:
			assert_eq(board.logic.at, 7)
			assert_eq(screen._sound.calls.back(), "play_error")
	finger.position = _point(board, 8)
	finger.pressed = false
	vp.push_input(finger, true)
	assert_eq(board.logic.path, [6, 7, 8])
	_key(board, KEY_UP)
	assert_eq(board.logic.at, 5)
	_key(board, KEY_BACKSPACE)
	assert_eq(board.logic.at, 8)
	_key(board, KEY_Y)
	assert_eq(board.logic.at, 5)
	_key(board, KEY_H)
	assert_eq(board.hint, 4)
	assert_string_contains(screen.get_node("%Status").text, "left")
	assert_eq(screen._sound.calls.back(), "play_cue:hint")
	_key(board, KEY_P)
	assert_false(board.visible)
	_key(board, KEY_LEFT)
	screen._on_restart()
	assert_eq(board.logic.at, 5)
	_key(board, KEY_P)
	screen.elapsed_time = 10.5
	screen.get_node("%RestartButton").pressed.emit()
	assert_eq(board.logic.at, 6)
	assert_eq(board.logic.bag, "")
	assert_eq(board.logic.hints_used, 1)
	assert_eq(screen.elapsed_time, 10.5)
	_key(board, KEY_Z)
	assert_eq(board.logic.path, [6, 7, 8, 5])
	assert_string_contains(board.accessibility_name, "left to junction")


func test_menu_defaults_retired_choices_to_challenge_and_old_practice_codes_still_work() -> void:
	PlatformSettings.set_section_value("last_mode", "parcel_post", 1)
	var menu := MENU.instantiate() as GameMenu
	add_child_autofree(menu)
	assert_true(menu.get_node("%Options").visible)
	assert_true(menu.get_node("%PuzzleCodeButton").visible)
	assert_eq(menu._get_current_option_value(), 2)
	assert_eq(Array(menu._get_leaderboard_entries().modes), ["challenge", "hard", "expert"])
	assert_eq(menu._get_leaderboard_entries().selected_index, 0)
	var regular = _screen()
	regular.launch(menu._build_launch_params(menu._get_current_option_value()))
	await wait_until(regular._is_initialized, 5.0)
	assert_true(regular._is_initialized())
	if not regular._is_initialized():
		return
	assert_eq(regular.logic.size, 5)
	var adapter := ParcelPostSaveAdapter.new()
	var saved := adapter.restore_if_resumable()
	assert_eq(regular.puzzle_code().text(), "PARCELPOST-2C2-%d" % saved.random_seed)
	regular.queue_free()
	await wait_process_frames(2)
	watch_signals(GameEvents)
	for tier in 3:
		var code := PuzzleCode.parse("PARCELPOST-%dC-0" % tier)
		var screen = _screen()
		screen.launch_practice(code, Scenes.GAME_PICKER)
		assert_eq(screen.logic.tier, tier)
		assert_eq(screen.logic.route, ParcelPostGenerator.EXAMPLES[tier].route)
		for i: int in screen.logic.route.slice(1):
			screen.board.drive_requested.emit(i)
		assert_true(screen.logic.is_completed)
		assert_eq(screen._achievements.calls, [])
		screen.queue_free()
	assert_null(PuzzleCode.parse("PARCELPOST-3C-0"))
	assert_null(PuzzleCode.parse("PARCELPOST-1C2-42"))
	assert_null(PuzzleCode.parse("PARCELPOST-1W-0"))
	assert_signal_not_emitted(GameEvents, "leaderboard_score_ready")
	assert_signal_not_emitted(GameEvents, "move_made")
	assert_eq(adapter.restore_if_resumable(), saved)
	assert_eq(PlatformSettings.get_section_value("last_mode", "parcel_post", -1), 1)
	assert_true(_replay.is_recording(saved.replay_id))
	assert_eq(_replay._active_replay.frames.size(), 0)
	assert_eq(GameStatsManager.get_counter("parcel_post", "games_won"), 0)


func test_larger_menu_choices_launch_and_restore_the_selected_map(tier = use_parameters([3, 4])) -> void:
	var menu := MENU.instantiate() as GameMenu
	add_child_autofree(menu)
	var choices := menu.get_node("%TierButton") as MenuChoices
	var index: int = tier - 2
	choices.get_child(index).pressed.emit()
	var entries := menu._get_leaderboard_entries()
	assert_eq(entries.selected_index, index)
	assert_eq(entries.labels[index], "Hard 6×6" if tier == 3 else "Expert 7×7")
	assert_eq(menu._prefetch_key, PuzzlePrefetchCache.make_key("parcel_post", tier))
	var screen = _screen()
	screen.launch(menu._build_launch_params(menu._get_current_option_value()))
	await wait_until(screen._is_initialized, 10.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	assert_eq(screen.logic.size, tier + 3)
	assert_eq(screen.logic.total, tier + 2)
	assert_eq(screen.puzzle_code().text(), "PARCELPOST-%dC2-%d" % [tier, screen.random_seed])
	var restored := MENU.instantiate() as GameMenu
	add_child_autofree(restored)
	assert_eq(restored._get_current_option_value(), tier)
	assert_eq(restored._prefetch_key, menu._prefetch_key)


func test_larger_seed_zero_resume_practice_and_replay(tier = use_parameters([3, 4])) -> void:
	var text := "PARCELPOST-%dC2-0" % tier
	var code := PuzzleCode.parse(text)
	assert_not_null(code)
	assert_null(PuzzleCode.parse("PARCELPOST-%dC-0" % tier))
	var screen = _screen()
	screen.start_new_game(tier, 0)
	await wait_until(screen._is_initialized, 5.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized() or not code:
		return
	assert_eq(screen.puzzle_code().text(), text)
	var route: Array[int] = screen.logic.route
	var viewport: SubViewport = screen.get_viewport()
	viewport.size = Vector2i(320, 568)
	await wait_process_frames(3)
	var touch := InputEventScreenTouch.new()
	touch.position = _point(screen.board, route[1])
	touch.pressed = true
	viewport.push_input(touch, true)
	touch.pressed = false
	viewport.push_input(touch, true)
	assert_eq(screen.logic.at, route[1])
	screen._on_drive(route[2])
	screen._on_undo()
	var adapter := ParcelPostSaveAdapter.new()
	var saved := adapter.restore_if_resumable()
	assert_eq(saved.generator_version, 2)
	assert_false(adapter._can_resume_from(saved.merged({"generator_version": 1}, true)))
	screen.queue_free()
	await wait_process_frames(2)
	var practice = _screen()
	practice.launch_practice(code, Scenes.GAME_PICKER)
	await wait_until(practice._is_initialized, 5.0)
	assert_eq(practice.logic.route, route)
	assert_eq(practice.logic.roads, saved.roads)
	assert_eq(practice.logic.stops, saved.stops)
	assert_eq(adapter.restore_if_resumable(), saved)
	practice.queue_free()
	await wait_process_frames(2)
	screen = _screen()
	screen.resume_game(saved)
	assert_eq(screen.puzzle_code().text(), text)
	screen._on_redo()
	assert_eq(screen.logic.at, route[2])
	watch_signals(GameEvents)
	screen.elapsed_time = 34.5
	for i: int in route.slice(3):
		screen._on_drive(i)
	var mode := "hard" if tier == 3 else "expert"
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["parcel_post", mode, 34.5, text])
	assert_eq(GameStatsManager.get_counter("parcel_post", "completed_t%d" % tier), 1)
	assert_eq(GameStatsManager.get_counter("parcel_post", "best_t%d" % tier), 34500)
	assert_false(adapter.has_save())
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	var player := ParcelPostReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	assert_eq(int(initial.generator_version), 2)
	var visual := player.setup_playback(initial) as ParcelPostBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_true(visual.logic.is_completed)
	assert_eq(visual.logic.path, route)
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.path, [route[0]])


func test_versioned_challenge_and_old_code_reopen_the_correct_routes() -> void:
	var original = _screen()
	original.start_new_game(2, 42)
	await wait_until(original._is_initialized, 5.0)
	assert_true(original._is_initialized())
	if not original._is_initialized():
		return
	original._on_drive(original.logic.route[1])
	var saved := ParcelPostSaveAdapter.new().restore_if_resumable()
	var resumed = _screen()
	resumed.resume_game(saved)
	assert_eq(resumed.puzzle_code().text(), "PARCELPOST-2C2-42")
	assert_eq(resumed.logic.path, original.logic.path)
	var practice = _screen()
	practice.launch_practice(PuzzleCode.parse(resumed.puzzle_code().text()), Scenes.GAME_PICKER)
	await wait_until(practice._is_initialized, 5.0)
	assert_eq(practice.logic.route, original.logic.route)
	assert_eq(practice.logic.roads, original.logic.roads)
	var legacy = _screen()
	legacy.launch_practice(PuzzleCode.parse("PARCELPOST-2C-42"), Scenes.GAME_PICKER)
	assert_eq(legacy.logic.route, ParcelPostGenerator.generate(2, 42, true).route)
	assert_ne(legacy.logic.route, original.logic.route)


func test_resume_preview_history_completion_rank_and_replay_seek() -> void:
	var screen = _screen()
	screen.start_new_game(1, 0)
	screen.elapsed_time = 22.125
	screen._on_drive(8)
	assert_eq(screen._sound.calls.back(), "play_cue:pop")
	screen._on_drive(9)
	screen._on_restart()
	screen._on_undo()
	screen._on_drive(10)
	screen._on_undo()
	var adapter := ParcelPostSaveAdapter.new()
	var saved := adapter.restore_if_resumable()
	assert_eq(GameSaveManager.get_last_played(), "parcel_post")
	var menu := MENU.instantiate()
	add_child_autofree(menu)
	var preview := menu.get_node("%Preview").get_child(0).get_child(0) as ParcelPostBoard
	assert_eq(preview.logic.path, [12, 8, 9])
	assert_eq(preview.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	screen.queue_free()
	await wait_process_frames(2)
	screen = _screen()
	screen.resume_game(saved)
	screen._on_redo()
	assert_eq(screen.logic.bag, "AB")
	assert_eq(screen.elapsed_time, 22.125)
	watch_signals(GameEvents)
	for i: int in screen.logic.route.slice(4):
		screen._on_drive(i)
	screen._on_undo()
	assert_true(screen.logic.is_completed)
	assert_eq(screen._sound.calls.back(), "play_win")
	assert_false(adapter.has_save())
	assert_eq(GameSaveManager.get_last_played(), "")
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["parcel_post", "tricky", 22.125, "PARCELPOST-1C-0"])
	assert_signal_emit_count(GameEvents, "game_ended", 1)
	assert_eq(GameStatsManager.get_counter("parcel_post", "started_t1"), 1)
	assert_eq(GameStatsManager.get_counter("parcel_post", "completed_t1"), 1)
	assert_eq(GameStatsManager.get_counter("parcel_post", "best_t1"), 22125)
	assert_eq(GameStatsManager.get_counter("parcel_post", "unassisted_wins"), 1)
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	var player := ParcelPostReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as ParcelPostBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_true(visual.logic.is_completed)
	assert_eq(visual.logic.path, screen.logic.route)
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.path, [12])
	player.apply_frame(replay.frames[0], visual)
	assert_eq(visual.logic.bag, "A")
	assert_false(player.should_include_frame({"input_event": {"type": "parcel_drive", "payload": {"index": -1}}}))


func test_return_from_settings_preserves_route_and_hint_with_timer_off(tier = use_parameters([2, 3, 4])) -> void:
	var screen = _screen()
	screen.start_new_game(tier, 0)
	await wait_until(screen._is_initialized, 5.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	var viewport: SubViewport = screen.get_viewport()
	var board: ParcelPostBoard = screen.board
	var palette := AppTheme.palette
	var mode := palette.get_mode()
	var old_index := palette.active_custom_palette_index
	var timer := PlatformSettings.show_timer
	for target: int in screen.logic.route.slice(1):
		screen._on_drive(target)
		if not screen.logic.bag.is_empty():
			break
	var bag: String = screen.logic.bag
	var moves: int = screen.logic.path.size()
	screen._on_hint()
	for bg in [Color.WHITE, Color.BLACK]:
		viewport.remove_child(screen)
		PlatformSettings.show_timer = false
		var hint := Color.PURPLE if bg == Color.WHITE else Color.CYAN
		var index := palette.add_custom_palette("Post", bg, Color.BLUE, hint, Color.RED)
		palette.active_custom_palette_index = index
		AppTheme.set_theme_mode("custom")
		viewport.add_child(screen)
		await wait_process_frames(2)
		assert_eq(board.logic.bag, bag)
		assert_eq(board.hint, board.logic.route[moves])
		assert_false(screen.timer_label.visible)
		assert_eq(screen.get_node("%Status").get_theme_color("font_color"), hint)
		palette.remove_custom_palette(index)
	PlatformSettings.show_timer = timer
	palette.active_custom_palette_index = old_index
	AppTheme.set_theme_mode(mode)
	for size: Vector2i in [Vector2i(320, 568), Vector2i(390, 844), Vector2i(1280, 844)]:
		viewport.size = size
		await wait_process_frames(3)
		var bounds := Rect2(Vector2.ZERO, size)
		assert_true(bounds.encloses(board.get_global_rect()))
		assert_true(bounds.encloses(screen.get_node("%Deck").get_global_rect()))
		if size.x >= 390:
			assert_gt(board.cell_rect(0).size.x, 44.0)
	for i: int in screen.logic.route.slice(moves):
		screen._on_drive(i)
	assert_eq(GameStatsManager.get_counter("parcel_post", "completed_t%d" % tier), 1)
	assert_eq(GameStatsManager.get_counter("parcel_post", "unassisted_wins"), 0)


func test_recovered_board_resumes_only_committed_replay_moves(fault = use_parameters(["write", "truncation"])) -> void:
	var game = _screen()
	game.start_new_game(1, 0)
	game._on_drive(8)
	game._on_drive(9)
	var recording: String = game.replay_id
	var path := GameSaveManager.save_path
	if fault == "write":
		assert_eq(DirAccess.make_dir_absolute(path + ".tmp"), OK)
	# The detour and the last committed move have the same tick.
	game._on_drive(13)
	assert_eq(game.logic.at, 13)
	if fault == "write":
		assert_eq(DirAccess.remove_absolute(path + ".tmp"), OK)
	else:
		# Leave a syntactically valid config missing its final key.
		var text := FileAccess.get_file_as_string(path).strip_edges(false, true)
		var file := FileAccess.open(path, FileAccess.READ_WRITE)
		assert_eq(file.resize(text.left(text.rfind("\n") + 1).to_utf8_buffer().size()), OK)
		file.close()
	game.queue_free()
	_replay.queue_free()
	await wait_process_frames(2)

	_open_replays()
	var recovered := ParcelPostSaveAdapter.new().restore_if_resumable()
	assert_false(recovered.is_empty())
	if recovered.is_empty():
		return
	var resumed = _screen()
	resumed.resume_game(recovered)
	assert_eq(resumed.logic.path, [12, 8, 9])
	for i in resumed.logic.route.slice(3):
		resumed._on_drive(i)
	assert_true(resumed.logic.is_completed)
	assert_eq(resumed.replay_id, recording)
	var replay: Dictionary = _replay.get_replay_by_id(resumed.replay_id)
	var stops: Array[int] = []
	for frame in replay.get("frames", []):
		stops.append(int(frame.input_event.payload.index))
	assert_eq(stops, resumed.logic.route.slice(1), "No detour from the discarded save")
