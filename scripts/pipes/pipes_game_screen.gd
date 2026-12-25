extends GameScreen

var logic: PipesLogic
var is_paused := false
var _generator := AsyncPuzzleGenerator.new()
var _generation_seed := 0
var _last_hint_message := ""

@onready var board: PipesBoard = %PipesBoard
@onready var pause_button: Button = %PauseButton
@onready var rotate_button: Button = %FirstTool
@onready var lock_button: Button = %SecondTool
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var hint_button: Button = %HintButton
@onready var status: Label = %Status


func _get_game_id() -> String:
	return "pipes"


func _get_scene_path() -> String:
	return Scenes.PIPES_GAME


func _is_initialized() -> bool:
	return logic != null


func _is_completed() -> bool:
	return logic != null and logic.is_completed


func _should_tick_timer() -> bool:
	return logic != null and not is_paused and not logic.is_completed


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	if board != null:
		board.queue_redraw()


func _on_game_screen_ready() -> void:
	board.tile_tapped.connect(_on_tile_tapped)
	%BackButton.pressed.connect(_on_back)
	pause_button.pressed.connect(_on_pause)
	rotate_button.pressed.connect(_on_tool_changed)
	lock_button.pressed.connect(_on_tool_changed)
	undo_button.pressed.connect(_on_undo)
	redo_button.pressed.connect(_on_redo)
	hint_button.pressed.connect(_on_hint)
	_refresh_controls()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value)


func start_new_game(grid_size: int, forced_seed: int = -1) -> void:
	_suppress_auto_resume = true
	_last_hint_message = ""
	var n := grid_size if grid_size in PipesPuzzle.SIZES else 4
	_generation_seed = forced_seed if forced_seed >= 0 else _create_session_seed()
	var puzzle_seed := _generation_seed
	_generator.animate_label(self, status)
	_generator.start(
		func(cancelled: Callable) -> PipesPuzzle:
			return PipesGenerator.generate(n, puzzle_seed, cancelled),
		_on_generated
	)


func _on_generated(puzzle: PipesPuzzle) -> void:
	if puzzle == null:
		%Layout.set_status("Could not build this puzzle. Return to the menu to try again.", "text_error")
		return
	logic = PipesLogic.new(puzzle)
	begin_session({}, _generation_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	_last_hint_message = ""
	logic = PipesLogic.from_save(data)
	if logic != null:
		begin_session(data)


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _serialize_state() -> Dictionary:
	var data := logic.serialize()
	data["random_seed"] = random_seed
	data["elapsed_time"] = elapsed_time
	data["replay_id"] = replay_id
	return data


func _setup_game(saved_data: Dictionary) -> void:
	if saved_data.is_empty():
		random_seed = _generation_seed
	var n := logic.puzzle.size
	%Title.text = "Pipes  ·  %d×%d" % [n, n]
	board.setup(logic)
	_refresh_controls()


func _get_initial_state() -> Dictionary:
	return logic.board_state()


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _get_analytics_params() -> Dictionary:
	return {"game": "pipes", "size": logic.puzzle.size}


func _get_crash_state() -> Dictionary:
	if logic == null:
		return {"game": "pipes"}
	return {
		"game": "pipes",
		"size": logic.puzzle.size,
		"elapsed_time": elapsed_time,
		"powered": logic.powered_count,
		"locked": logic.locked_count,
		"hints_used": logic.hints_used,
		"is_paused": is_paused,
	}


func _increment_stats() -> void:
	_stats.increment_counter("pipes", "games_started")
	_stats.increment_counter("pipes", "started_s%d" % logic.puzzle.size)


func _on_tool_changed() -> void:
	_last_hint_message = ""
	_refresh_controls()


func _on_tile_tapped(index: int, lock_action: bool) -> void:
	if not _should_tick_timer():
		return
	_last_hint_message = ""
	board.clear_hint_highlight()

	var res: Dictionary
	var event_type: String
	if lock_action or lock_button.button_pressed:
		res = logic.toggle_lock(index)
		event_type = "lock_toggled"
	else:
		res = logic.rotate(index, 1)
		event_type = "tile_rotated"
		if not res.get("changed", false) and res.get("blocked", "") == "locked":
			_sound.play_select()
			_haptic.vibrate_light()
			%Layout.set_status("Tile is locked. Switch to Lock or right-click to unlock.")
			return
	_after_move(res, event_type)


func _on_undo() -> void:
	if not _should_tick_timer():
		return
	_last_hint_message = ""
	board.clear_hint_highlight()
	_after_move(logic.undo(), "undo_applied")


func _on_redo() -> void:
	if not _should_tick_timer():
		return
	_last_hint_message = ""
	board.clear_hint_highlight()
	_after_move(logic.redo(), "redo_applied")


func _on_hint() -> void:
	if not _should_tick_timer():
		return
	var res := logic.use_hint()
	if not res.get("changed", false):
		return
	_last_hint_message = str(res.get("message", "Hint applied."))
	board.set_hint_highlight(int(res.get("index", -1)))
	_after_move(res, "hint_applied")


func _after_move(res: Dictionary, event_type: String) -> void:
	if not res.get("changed", false):
		return
	var idx: int = int(res.get("index", -1))
	GameEvents.move_made.emit("pipes", {
		"elapsed_time": elapsed_time,
		"event_type": event_type,
		"index": idx,
		"mask": int(res.get("mask", 0)),
		"locked": int(res.get("locked", 0)),
		"steps": int(res.get("steps", 0)),
	})
	board.animate_tile(idx, int(res.get("steps", 0)), true)
	_refresh_controls()

	if logic.is_completed:
		_handle_win()
		return

	if event_type == "hint_applied":
		_sound.play_cue(&"hint")
		_haptic.vibrate_medium()
		%Layout.set_status(_last_hint_message, "text_secondary")
	elif logic.has_cycle:
		_sound.play_error()
		_haptic.vibrate_error()
	else:
		_haptic.vibrate_light()
		match str(res.get("action", "")):
			"lock": _sound.play_pencil()
			"unlock", "undo": _sound.play_erase()
			_: _sound.play_cue(&"electric")
	_save_current_state()


func _refresh_controls() -> void:
	var active := _should_tick_timer()
	%SettingsButton.disabled = logic == null or logic.is_completed
	pause_button.disabled = logic == null or logic.is_completed
	hint_button.disabled = not active
	undo_button.disabled = not active or not logic.history.can_undo()
	redo_button.disabled = not active or not logic.history.can_redo()
	rotate_button.disabled = not active
	lock_button.disabled = not active
	if logic == null:
		return
	var total := logic.puzzle.cell_count()
	var detail := "Loop!" if logic.has_cycle else "Locked  %d" % logic.locked_count
	%Layout.set_progress(
		"Powered  %d / %d" % [logic.powered_count, total],
		logic.powered_count,
		total,
		detail
	)
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif logic.is_completed:
		%Layout.set_status("Full power restored!")
	elif not _last_hint_message.is_empty():
		%Layout.set_status(_last_hint_message, "text_secondary")
	elif logic.has_cycle:
		%Layout.set_status("Closed loop detected — rotate a marked conduit to break it.", "text_error")
	elif lock_button.button_pressed:
		%Layout.set_status("Tap any tile to lock or unlock its orientation.")
	else:
		%Layout.set_status("Tap a conduit to rotate 90° clockwise. Connect all tiles without loops.")


func _on_pause() -> void:
	if logic == null or logic.is_completed:
		return
	is_paused = toggle_pause_ui(is_paused, pause_button, board, "pipes_pause_toggled")
	%Paused.visible = is_paused
	_refresh_controls()
	if is_paused:
		_save_current_state()


func _on_back() -> void:
	_generator.cancel()
	if _is_initialized() and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(Scenes.PIPES_MENU)


func _exit_tree() -> void:
	_generator.cancel()
	super._exit_tree()


func _handle_win() -> void:
	var n := logic.puzzle.size
	var result := {"size": n, "hints_used": logic.hints_used}
	complete_session("win", logic.powered_count, result, str(n), elapsed_time)
	var extra: Array[String] = []
	if logic.hints_used == 0:
		extra.append("unassisted_wins")
	var best := record_timed_win(
		"best_s%d" % n,
		"completed_s%d" % n,
		{"type": "completion", "size": n, "time": elapsed_time, "hints_used": logic.hints_used},
		extra
	)
	_analytics.log_event("game_over", {
		"game": "pipes",
		"won": true,
		"size": n,
		"elapsed_time": elapsed_time,
		"hints_used": logic.hints_used,
	})
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, PipesBoard.WIN_ACCENT, grid.size.x * 0.65)
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _show_win_dialog() -> void:
	if not is_inside_tree():
		return
	var n := logic.puzzle.size
	var body := "%d×%d powered in %s\nHints used: %d" % [
		n, n, TimeFormat.format_time(elapsed_time, true), logic.hints_used,
	]
	show_completion_dialog("Circuit Complete!", body, Scenes.PIPES_MENU, func() -> void:
		SceneTransition.navigate(Scenes.PIPES_GAME, func(scene: Node) -> void:
			scene.start_new_game(n)
		)
	)
