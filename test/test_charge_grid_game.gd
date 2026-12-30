extends GutTest

const GAME := preload("res://scenes/charge_grid_game.tscn")
const ROOT := "user://test_charge_grid/"
const EASY: Array[int] = [-11, 5, 1, 0, 2, 4, 2, 5, 0, 1, 5, -14]

var _save_path: String
var _stats_path: String
var _submission_enabled: bool
var _replay: Node


func before_each() -> void:
	_save_path = GameSaveManager.save_path
	_stats_path = GameStatsManager.save_path
	_submission_enabled = PlayerIdentity.leaderboard_data_enabled
	PlayerIdentity.leaderboard_data_enabled = false
	GameSaveManager.save_path = ROOT + "saves.cfg"
	GameStatsManager.save_path = ROOT + "stats.cfg"
	GameStatsManager.clear_all()
	_replay = preload("res://scripts/autoload/replay_system.gd").new()
	_replay.active_replay_path = ROOT + "active.json"
	_replay.replays_dir = ROOT
	_replay.index_path = ROOT + "index.json"
	_replay.legacy_replays_path = ROOT + "legacy.json"
	add_child_autofree(_replay)


func after_each() -> void:
	PuzzlePrefetchCache.clear()
	PlayerIdentity.leaderboard_data_enabled = _submission_enabled
	GameStatsManager.clear_all()
	GameSaveManager.save_path = _save_path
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
	viewport.add_child(screen)
	return screen


func _click(control: Control, pos: Vector2) -> void:
	var point := control.get_global_transform() * pos
	control.get_viewport().push_input(GutInputFactory.mouse_left_button_down(point), true)
	control.get_viewport().push_input(GutInputFactory.mouse_left_button_up(point), true)


func test_tier_choices_drive_game_dimensions_and_time_modes_with_phone_and_wide_layouts() -> void:
	var menu := preload("res://scenes/charge_grid_menu.tscn").instantiate()
	add_child_autofree(menu)
	var screen = _screen()
	var board: ChargeGridBoard = screen.board
	var sizes := [Vector2i(4, 3), Vector2i(4, 4), Vector2i(5, 4)]
	for tier in 3:
		menu.get_node("%TierButton").selected = tier
		var entries: Dictionary = menu._get_leaderboard_entries()
		assert_eq(entries.modes[entries.selected_index], ["easy", "medium", "hard"][tier])
		screen.launch(menu._build_launch_params(menu._get_current_option_value()))
		await wait_until(func() -> bool: return screen._is_initialized(), 5.0)
		assert_true(screen._is_initialized())
		if not screen._is_initialized():
			return
		assert_eq(Vector2i(board.logic.width, board.logic.height), sizes[tier])
		for size: Vector2i in [Vector2i(390, 844), Vector2i(1280, 844)]:
			screen.get_viewport().size = size
			await wait_process_frames(2)
			var bounds := Rect2(Vector2.ZERO, size)
			assert_true(bounds.encloses(board.get_global_rect()))
			assert_true(bounds.encloses(screen.get_node("%Deck").get_global_rect()))
			assert_gt(board.cell_rect(0).size.x, 44.0)
			for cell in board.logic.values.size():
				assert_eq(board._cell_at(board.cell_rect(cell).get_center()), cell)
	var stats := preload("res://scenes/charge_grid_stats.tscn").instantiate()
	add_child_autofree(stats)
	assert_eq(stats.get_node("%PageTitle").text, "Charge Grid Statistics")


func test_taps_dead_end_reset_undo_pause_and_hint_preview() -> void:
	var screen = _screen()
	screen.resume_game(ChargeGridLogic.new(0, EASY).serialize())
	await wait_process_frames(2)
	var board: ChargeGridBoard = screen.board
	_click(board, board.cell_rect(1).get_center())
	assert_eq(board.selected, 1)
	_click(board, board.cell_rect(2).get_center())
	assert_true(board.logic.dead_end)
	assert_true(screen.status.text.contains("Undo"))
	assert_true(screen.get_node("%HintButton").disabled)
	_click(screen.reset_button, screen.reset_button.size * 0.5)
	assert_eq(board.logic.values, EASY)
	screen._on_undo()
	assert_true(board.logic.dead_end)
	screen._on_undo()
	assert_false(board.logic.dead_end)
	screen._on_hint()
	assert_eq(board.logic.values, EASY)
	assert_true(board.showing_hint)
	assert_false(screen.play_hint_button.disabled)
	screen._on_hint()
	assert_false(board.showing_hint)
	screen._on_pause()
	assert_false(board.visible)
	screen._on_hint()
	screen._on_redo()
	assert_eq(board.logic.hints_used, 1)
	assert_eq(board.logic.values, EASY)
	screen._on_pause()
	_click(board, board.cell_rect(1).get_center())
	_click(board, board.cell_rect(0).get_center())
	assert_eq(screen.get_node("%ProgressMeter").value, 5.0)
	assert_eq(screen.get_node("%BatteryB").value, 0.0)


func test_delivery_animates_only_the_painted_meter_and_packet_and_undo_retargets_both() -> void:
	var screen = _screen()
	screen.resume_game(ChargeGridLogic.new(0, EASY).serialize())
	await wait_process_frames(2)
	var old_motion := PlatformSettings.reduce_motion
	PlatformSettings.reduce_motion = false
	var meter = screen.get_node("%ProgressMeter")
	var board: ChargeGridBoard = screen.board
	board.move_requested.emit(1, 0)
	assert_eq(meter.value, 5.0)
	assert_eq(board.logic.values[1], 0)
	board._tween.custom_step(0.05)
	meter._tween.custom_step(0.05)
	assert_between(board._transfer, 0.01, 0.99)
	var progress: float = meter._displayed
	assert_between(progress, 0.01, 5.0 / 11.0)
	screen._on_undo()
	assert_eq(meter.value, 0.0)
	assert_eq(meter._displayed, progress)
	assert_eq(board._transfer, 1.0)
	PlatformSettings.reduce_motion = true
	PlatformSettings.settings_changed.emit()
	assert_eq(meter._displayed, 0.0)
	assert_false(meter._ink.visible)
	PlatformSettings.reduce_motion = old_motion
	PlatformSettings.settings_changed.emit()


func test_show_hide_and_apply_hint_are_distinct_actions() -> void:
	var screen = _screen()
	screen.resume_game(ChargeGridLogic.new(0, EASY).serialize())
	var preview := screen.get_node("%HintButton") as Button
	var apply: Button = screen.play_hint_button
	assert_eq(preview.text, "Show hint")
	var show_tip := preview.tooltip_text
	assert_eq(apply.text, "Apply hint")
	assert_eq(apply.accessibility_name, apply.text)
	assert_false(apply.tooltip_text.is_empty())
	assert_true(apply.disabled)
	preview.pressed.emit()
	assert_eq(preview.text, "Hide hint")
	assert_eq(preview.accessibility_name, preview.text)
	assert_ne(preview.tooltip_text, show_tip)
	assert_false(apply.disabled)
	assert_eq(screen.logic.values, EASY)
	preview.pressed.emit()
	assert_eq(preview.text, "Show hint")
	assert_eq(preview.tooltip_text, show_tip)
	assert_true(apply.disabled)
	assert_eq(screen.logic.hints_used, 1)
	preview.pressed.emit()
	apply.pressed.emit()
	assert_ne(screen.logic.values, EASY)
	assert_eq(screen.logic.hints_used, 2)
	assert_eq(preview.accessibility_name, "Show hint")
	assert_true(apply.disabled)


func test_touch_previews_cancel_and_mouse_drag_commits_only_at_release() -> void:
	var screen = _screen()
	screen.resume_game(ChargeGridLogic.new(0, EASY).serialize())
	await wait_process_frames(2)
	var board: ChargeGridBoard = screen.board
	var first := board.global_position + board.cell_rect(5).get_center()
	var second := board.global_position + board.cell_rect(4).get_center()
	var viewport := board.get_viewport()
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = first
	viewport.push_input(touch, true)
	var drag := InputEventScreenDrag.new()
	drag.position = second
	viewport.push_input(drag, true)
	assert_eq(board.target, 4)
	assert_eq(board.logic.values, EASY)
	assert_true(screen.status.text.contains("make 6"))
	touch.position = second
	touch.canceled = true
	touch.pressed = false
	viewport.push_input(touch, true)
	assert_eq(board.selected, -1)
	assert_false(board.logic.history.can_undo())
	viewport.push_input(GutInputFactory.mouse_left_button_down(first), true)
	var motion := GutInputFactory.mouse_motion(second)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	viewport.push_input(motion, true)
	assert_eq(board.target, 4)
	assert_eq(board.logic.values, EASY)
	viewport.push_input(GutInputFactory.mouse_left_button_up(second), true)
	assert_eq(board.logic.values[4], 6)
	assert_eq(board.logic.values[5], 0)
	assert_eq(board.logic.history.undo_size(), 1)
	touch.canceled = false
	touch.pressed = true
	viewport.push_input(touch, true)
	drag.position = board.global_position + board.cell_rect(0).get_center()
	viewport.push_input(drag, true)
	touch.position = drag.position
	touch.pressed = false
	viewport.push_input(touch, true)
	assert_eq(board.logic.values[0], -5)
	assert_eq(board.logic.values[4], 0)
	assert_eq(board.logic.history.undo_size(), 2)


func test_resume_without_the_original_recording_preserves_undo_in_replay() -> void:
	var model := ChargeGridLogic.new(0, EASY)
	model.move(1, 2)
	var data := model.serialize()
	data.merge({"random_seed": 3, "elapsed_time": 15.0, "replay_id": "missing"})
	var adapter := ChargeGridSaveAdapter.new()
	adapter.save(data)
	var screen = _screen()
	await wait_process_frames(2)
	assert_true(screen.logic.dead_end)
	assert_eq(screen.logic.values, model.values)
	screen._on_undo()
	for step in screen.logic.route:
		screen._on_move(step.x, step.y)
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	var player := ChargeGridReplayAdapter.new()
	var initial := player.get_initial_state(replay)
	var visual := player.setup_playback(initial) as ChargeGridBoard
	add_child_autofree(visual)
	player.reset_to_state(initial, visual)
	assert_true(visual.logic.dead_end)
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_true(visual.logic.is_completed)


func test_saved_preview_resume_timed_win_and_replay_scrubbing() -> void:
	var screen = _screen()
	screen.start_new_game(2, 0)
	await wait_until(func() -> bool: return screen._is_initialized(), 5.0)
	assert_true(screen._is_initialized())
	if not screen._is_initialized():
		return
	screen.elapsed_time = 65.5
	screen._on_hint()
	screen._on_play_hint()
	screen._on_reset()
	screen._on_undo()
	var adapter := ChargeGridSaveAdapter.new()
	var saved := adapter.restore_if_resumable()
	assert_eq(saved.random_seed, 0)
	assert_eq(GameSaveManager.get_last_played(), "charge_grid")
	var player := ChargeGridReplayAdapter.new()
	var visual := player.setup_playback(saved) as ChargeGridBoard
	add_child_autofree(visual)
	player.show_saved_board(saved, visual)
	assert_eq(visual.logic.values, screen.logic.values)
	assert_ne(visual.logic.values, visual.logic.initial)
	screen.queue_free()
	await wait_process_frames(1)
	screen = _screen()
	screen.resume_game(saved)
	screen.set_process(false)
	assert_eq(screen.elapsed_time, 65.5)
	assert_eq(screen.logic.hints_used, 1)
	screen._on_redo()
	assert_eq(screen.logic.values, screen.logic.initial)
	await wait_process_frames(2)
	watch_signals(GameEvents)
	for step in screen.logic.route:
		screen._on_move(step.x, step.y)
	assert_true(screen.logic.is_completed)
	assert_false(adapter.has_save())
	assert_eq(GameSaveManager.get_last_played(), "")
	assert_signal_emitted_with_parameters(GameEvents, "leaderboard_score_ready", ["charge_grid", "hard", 65.5, "CHARGEGRID-2C-0"])
	assert_eq(GameStatsManager.get_counter("charge_grid", "started_t2"), 1)
	assert_eq(GameStatsManager.get_counter("charge_grid", "completed_t2"), 1)
	assert_eq(GameStatsManager.get_counter("charge_grid", "best_t2"), 65500)
	var replay: Dictionary = _replay.get_replay_by_id(screen.replay_id)
	var initial := player.get_initial_state(replay)
	assert_eq(Vector2i(initial.width, initial.height), Vector2i(5, 4))
	player.reset_to_state(initial, visual)
	assert_eq(replay.frames.size(), 19)
	for frame in replay.frames:
		player.apply_frame(frame, visual, true)
	assert_eq(visual.logic.values, screen.logic.values)
	assert_true(visual.logic.is_completed)
	player.reset_to_state(initial, visual)
	assert_eq(visual.logic.values, visual.logic.initial)
	player.apply_frame(replay.frames[0], visual)
	assert_ne(visual.logic.values, visual.logic.initial)
	assert_false(player.should_include_frame({"input_event": {"type": "charge_moved",
			"payload": {"source": 4.5, "target": 0}}}))
