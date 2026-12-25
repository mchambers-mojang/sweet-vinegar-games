@abstract
class_name DeductionGameScreen
extends GameScreen

var config: MenuConfig
var progress_unit: String
var logic: DeductionPuzzle
var is_paused := false
var _generation_seed: int

@onready var board: DeductionBoard = %PuzzleBoard
@onready var status: Label = %Status


@abstract func _generate(tier: int, puzzle_seed: int) -> DeductionPuzzle


func _get_game_id() -> String:
	return config.game_id


func _get_scene_path() -> String:
	return config.game_scene_path


func _is_initialized() -> bool:
	return logic != null


func _is_completed() -> bool:
	return logic != null and logic.is_completed


func _get_difficulty() -> int:
	return logic.tier if logic else -1


func _should_tick_timer() -> bool:
	return logic != null and not is_paused and not logic.is_completed


func _on_game_screen_ready() -> void:
	board.move_requested.connect(_on_move)
	board.notice_changed.connect(_refresh)
	%BackButton.pressed.connect(_on_back)
	%PauseButton.pressed.connect(_on_pause)
	%UndoButton.pressed.connect(_act.bind("undo_applied"))
	%RedoButton.pressed.connect(_act.bind("redo_applied"))
	%FirstTool.pressed.connect(_act.bind("board_reset"))
	%HintButton.pressed.connect(_on_hint)


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	_refresh()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value)


func start_new_game(tier: int, preset_seed := -1) -> void:
	_suppress_auto_resume = true
	if tier < 0 or tier >= config.leaderboard_modes.size():
		push_warning("%s: unknown difficulty %d" % [config.display_name, tier])
		status.text = "Unknown difficulty. Choose a puzzle from the menu."
		return
	_generation_seed = preset_seed if preset_seed >= 0 else _create_session_seed()
	logic = _generate(tier, _generation_seed)
	if not logic:
		push_error("%s: could not generate puzzle" % config.display_name)
		status.text = "Could not generate a puzzle. Return to the menu to try again."
		return
	begin_session({}, _generation_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	logic = (_save_adapter as DeductionSaveAdapter).decode(data)
	if not logic:
		status.text = "Could not load this board. Start a new puzzle."
		return
	begin_session(data)


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _serialize_state() -> Dictionary:
	var data := logic.serialize()
	data.merge({"random_seed": random_seed, "elapsed_time": elapsed_time, "replay_id": replay_id})
	return data


func _get_initial_state() -> Dictionary:
	return logic.serialize()


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _setup_game(saved_data: Dictionary) -> void:
	if saved_data.is_empty():
		random_seed = _generation_seed
	is_paused = false
	%PauseButton.text = "Pause"
	%Paused.hide()
	board.show()
	board.setup(logic)


func _increment_stats() -> void:
	_stats.increment_counter(config.game_id, "games_started")
	_stats.increment_counter(config.game_id, "started_t%d" % logic.tier)


func _get_analytics_params() -> Dictionary:
	return {"game": config.game_id, "tier": _get_difficulty()}


func _get_crash_state() -> Dictionary:
	var data := _get_analytics_params()
	if logic:
		data.merge({"elapsed_time": elapsed_time, "hints_used": logic.hints_used, "is_paused": is_paused})
	return data


func _on_move(index: int, value: int) -> void:
	_act("puzzle_edit", {"index": index, "value": value})


func _unhandled_key_input(event: InputEvent) -> void:
	if not _should_tick_timer():
		return
	if event.is_action_pressed("ui_undo", false, true):
		_act("undo_applied")
	elif event.is_action_pressed("ui_redo", false, true):
		_act("redo_applied")
	else:
		return
	get_viewport().set_input_as_handled()


func _on_hint() -> void:
	if not _should_tick_timer():
		return
	var step := logic.hint()
	if step.x < 0:
		push_error("%s: no hint available for unfinished puzzle" % config.display_name)
		status.text = "No hint available. Undo your last move and try again."
		return
	_act("hint_applied", {"index": step.x, "value": step.y})


func _act(event: String, payload: Dictionary = {}) -> void:
	if not _should_tick_timer() or not logic.apply_action(event, payload):
		return
	payload.merge({"event_type": event, "elapsed_time": elapsed_time})
	GameEvents.move_made.emit(config.game_id, payload)
	board.refresh(payload.index if event == "hint_applied" else -1)
	if logic.is_completed:
		_handle_win()
		return
	if event in ["undo_applied", "board_reset"] or payload.get("value", 1) == 0:
		_sound.play_erase()
	else:
		_sound.play_place()
	if event == "hint_applied":
		_haptic.vibrate_medium()
	else:
		_haptic.vibrate_light()
	_save_current_state()


func _refresh() -> void:
	var active := _should_tick_timer()
	%SettingsButton.disabled = not logic or logic.is_completed
	%PauseButton.disabled = not logic or logic.is_completed
	%UndoButton.disabled = not active or not logic.history.can_undo()
	%RedoButton.disabled = not active or not logic.history.can_redo()
	%FirstTool.disabled = not active or logic.values == logic.initial
	%HintButton.disabled = not active
	if not logic:
		return
	var counts := logic.progress()
	%Layout.set_progress("%d / %d %s" % [counts.x, counts.y, progress_unit], counts.x, counts.y,
			DeductionPuzzle.mode_name(config.leaderboard_modes, logic.tier))
	if is_paused:
		status.text = "Tap Resume to continue."
	elif logic.is_completed:
		status.text = "Puzzle solved!"
	elif not board.notice.is_empty():
		status.text = board.notice
	else:
		status.text = logic.status_text()


func _on_pause() -> void:
	if not logic or logic.is_completed:
		return
	is_paused = toggle_pause_ui(is_paused, %PauseButton, board, config.game_id + "_pause_toggled")
	%Paused.visible = is_paused
	board.refresh()
	if is_paused:
		_save_current_state()


func _on_back() -> void:
	if logic and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(config.menu_scene_path)


func _handle_win() -> void:
	var tier := logic.tier
	var result := {"tier": tier, "hints_used": logic.hints_used}
	complete_session("win", logic.history.undo_size(), result, config.leaderboard_modes[tier], elapsed_time)
	var best := record_timed_win("best_t%d" % tier, "completed_t%d" % tier,
			{"type": "completion", "tier": tier, "time": elapsed_time, "hints_used": logic.hints_used})
	_analytics.log_event("game_over", {"game": config.game_id, "won": true, "tier": tier,
			"elapsed_time": elapsed_time, "hints_used": logic.hints_used})
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, %Layout.accent, grid.size.x)
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _show_win_dialog() -> void:
	var tier := logic.tier
	var body := "%s solved in %s\nHints used: %d" % [
			DeductionPuzzle.mode_name(config.leaderboard_modes, tier), TimeFormat.format_time(elapsed_time, true), logic.hints_used]
	show_completion_dialog("Puzzle solved!", body, config.menu_scene_path, func() -> void:
		SceneTransition.navigate(config.game_scene_path, func(scene: Node) -> void:
			scene.start_new_game(tier)
		)
	)
