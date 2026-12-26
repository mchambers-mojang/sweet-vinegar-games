extends GameScreen

var logic: CalcudokuLogic
var is_paused: bool = false
var _generator := AsyncPuzzleGenerator.new()
var _generation_seed: int = 0
var _fallback_seed := -1

@onready var board: CalcudokuBoard = %CalcudokuBoard
@onready var pause_button: Button = %PauseButton
@onready var value_button: Button = %FirstTool
@onready var notes_button: Button = %SecondTool
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var hint_button: Button = %HintButton
@onready var status: Label = %Status


func _get_game_id() -> String:
	return "calcudoku"


func _get_scene_path() -> String:
	return Scenes.CALCUDOKU_GAME


func _is_initialized() -> bool:
	return logic != null


func _is_completed() -> bool:
	return logic != null and logic.is_completed


func _should_tick_timer() -> bool:
	return logic != null and not is_paused and not logic.is_completed


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	if board:
		board.queue_redraw()


func _on_game_screen_ready() -> void:
	board.digit_entered.connect(_on_digit_entered)
	board.notes_toggled.connect(_on_notes_toggled_key)
	board.undo_requested.connect(_on_undo)
	board.redo_requested.connect(_on_redo)
	board.selection_changed.connect(_on_selection_changed)
	%BackButton.pressed.connect(_on_back)
	pause_button.pressed.connect(_on_pause)
	value_button.pressed.connect(_on_tool_changed)
	notes_button.pressed.connect(_on_tool_changed)
	undo_button.pressed.connect(_on_undo)
	redo_button.pressed.connect(_on_redo)
	hint_button.pressed.connect(_on_hint)
	_refresh_controls()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value, _launch_seed)


func start_new_game(grid_size: int, forced_seed: int = -1) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	var n := grid_size if grid_size in CalcudokuLogic.SIZES else 4
	logic = null
	_refresh_controls()
	if forced_seed < 0:
		var cached := PuzzlePrefetchCache.take(PuzzlePrefetchCache.make_key(_get_game_id(), n))
		if not cached.is_empty() and cached.get("result") is Dictionary:
			var data := cached["result"] as Dictionary
			if not data.is_empty():
				_generation_seed = int(cached["seed"])
				_on_generated(data)
				return
		if PuzzlePrefetchCache.is_generating():
			PuzzlePrefetchCache.cancel()
	_generation_seed = forced_seed if forced_seed >= 0 else PuzzlePrefetchCache.create_seed()
	var puzzle_seed := _generation_seed
	var fallback := _practice_code != null and _practice_code.fallback
	_generator.animate_label(self, status)
	_generator.start(
		func(cancelled: Callable) -> Dictionary:
			if fallback:
				return CalcudokuGenerator.fallback_puzzle(n, puzzle_seed)
			return CalcudokuGenerator.generate(n, puzzle_seed, cancelled),
		_on_generated
	)


func _on_generated(puzzle: Dictionary) -> void:
	_fallback_seed = int(puzzle.get("fallback_seed", -1))
	if puzzle.is_empty() or (_practice_code and not _practice_code.fallback and _fallback_seed >= 0):
		%Layout.set_status("Could not build this puzzle. Return to the menu to try again.", "text_error")
		return
	var model := CalcudokuLogic.new()
	if not model.setup(int(puzzle["size"]), puzzle["cages"], puzzle["solution"]):
		%Layout.set_status("Could not build this puzzle. Return to the menu to try again.", "text_error")
		return
	logic = model
	begin_session({}, _generation_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	_fallback_seed = int(data.get("fallback_seed", -1))
	var model := CalcudokuLogic.from_save(data)
	if model == null:
		return
	logic = model
	begin_session(data)


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _serialize_state() -> Dictionary:
	var data := logic.serialize()
	if _fallback_seed >= 0:
		data["fallback_seed"] = _fallback_seed
	data["random_seed"] = random_seed
	data["elapsed_time"] = elapsed_time
	data["replay_id"] = replay_id
	return data


func _setup_game(saved_data: Dictionary) -> void:
	if saved_data.is_empty():
		random_seed = _generation_seed
	var n := logic.grid_size
	%Title.text = "Calcudoku  ·  %d×%d" % [n, n]
	board.setup(logic)
	board.set_notes_mode(notes_button.button_pressed)
	_refresh_controls()


func _get_initial_state() -> Dictionary:
	return logic.board_state()


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _get_analytics_params() -> Dictionary:
	return {"game": "calcudoku", "size": logic.grid_size}


func _get_crash_state() -> Dictionary:
	if logic == null:
		return {"game": "calcudoku"}
	return {
		"game": "calcudoku",
		"size": logic.grid_size,
		"elapsed_time": elapsed_time,
		"filled": logic.filled_count,
		"hints_used": logic.hints_used,
		"is_paused": is_paused,
	}


func _increment_stats() -> void:
	_stats.increment_counter("calcudoku", "games_started")
	_stats.increment_counter("calcudoku", "started_s%d" % logic.grid_size)


func _on_tool_changed() -> void:
	if board:
		board.set_notes_mode(notes_button.button_pressed)
	_refresh_controls()


func _on_notes_toggled_key() -> void:
	if not _should_tick_timer():
		return
	if notes_button.button_pressed:
		value_button.button_pressed = true
	else:
		notes_button.button_pressed = true
	_on_tool_changed()


func _on_selection_changed(_index: int) -> void:
	if _should_tick_timer():
		_sound.play_select()


func _on_digit_entered(index: int, digit: int) -> void:
	if not _should_tick_timer() or index < 0 or index >= logic.total_cells():
		return
	var prev_satisfied := logic.satisfied_cages
	if digit == 0:
		var erase_res := logic.set_value(index, 0)
		_after_move(erase_res, "cell_changed", prev_satisfied, true)
		return
	if notes_button.button_pressed:
		if logic.values[index] != 0:
			_sound.play_error()
			_haptic.vibrate_error()
			%Layout.set_status("Erase this square before adding pencil notes.")
			return
		var note_res := logic.toggle_note(index, digit)
		_after_move(note_res, "note_changed", prev_satisfied, false)
		return
	var place_res := logic.set_value(index, digit, true)
	_after_move(place_res, "cell_changed", prev_satisfied, false)


func _on_undo() -> void:
	if _should_tick_timer():
		var prev_satisfied := logic.satisfied_cages
		_after_move(logic.undo(), "undo_applied", prev_satisfied, false)


func _on_redo() -> void:
	if _should_tick_timer():
		var prev_satisfied := logic.satisfied_cages
		_after_move(logic.redo(), "redo_applied", prev_satisfied, false)


func _on_hint() -> void:
	if _should_tick_timer():
		var prev_satisfied := logic.satisfied_cages
		_after_move(logic.use_hint(), "hint_applied", prev_satisfied, false)


func _after_move(result: Dictionary, event_type: String, prev_satisfied: int, was_erase: bool) -> void:
	if not bool(result.get("changed", false)):
		return
	var focus: int = int(result.get("focus", -1))
	var changes: Array = result.get("changes", [])
	_emit_move({
		"elapsed_time": elapsed_time,
		"event_type": event_type,
		"changes": changes,
		"focus": focus,
	})
	board.refresh(focus)
	_refresh_controls()

	if logic.is_completed:
		_handle_win()
		return

	if event_type == "hint_applied":
		_sound.play_cue(&"hint")
		var reason := str(result.get("reason", "Hint placed."))
		%Layout.set_status(reason, "text_secondary")
		_haptic.vibrate_medium()
	else:
		var focus_err := false
		if focus >= 0 and focus < logic.total_cells():
			var ci := logic.cell_to_cage[focus]
			focus_err = logic.cell_duplicate[focus] or logic.cage_state[ci] == CalcudokuLogic.CAGE_ERROR
		if focus_err and event_type == "cell_changed" and not was_erase:
			_sound.play_error()
			_haptic.vibrate_error()
		elif event_type == "note_changed":
			_sound.play_pencil()
			_haptic.vibrate_light()
		elif was_erase or event_type == "undo_applied":
			_sound.play_erase()
			_haptic.vibrate_light()
		elif logic.satisfied_cages > prev_satisfied and not logic.has_duplicate_conflict:
			_sound.play_cue(&"unit_complete")
			_haptic.vibrate_light()
		else:
			_sound.play_cue(&"stone")
			_haptic.vibrate_light()

	_save_current_state()


func _refresh_controls() -> void:
	var active := _should_tick_timer()
	%SettingsButton.disabled = logic == null or logic.is_completed
	pause_button.disabled = logic == null or logic.is_completed
	hint_button.disabled = not active
	undo_button.disabled = not active or not logic.history.can_undo()
	redo_button.disabled = not active or not logic.history.can_redo()
	value_button.disabled = not active
	notes_button.disabled = not active
	if logic == null:
		return
	%Layout.set_progress(
		"Filled  %d / %d" % [logic.filled_count, logic.total_cells()],
		logic.filled_count,
		logic.total_cells(),
		"Cages  %d / %d" % [logic.satisfied_cages, logic.cages.size()]
	)
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif logic.is_completed:
		%Layout.set_status("Every cage solved!")
	elif logic.has_duplicate_conflict:
		%Layout.set_status("Duplicate digit in a row or column.", "text_error")
	elif logic.has_cage_conflict:
		%Layout.set_status("A completed cage doesn't match its clue.", "text_error")
	elif notes_button.button_pressed:
		%Layout.set_status("Notes on: tap digits 1–%d to mark candidates." % logic.grid_size)
	elif logic.filled_count == 0:
		%Layout.set_status("Fill 1–%d once per row and column to match each cage." % logic.grid_size)
	else:
		%Layout.set_status("Select a square and enter 1–%d, or switch to Notes." % logic.grid_size)


func _on_pause() -> void:
	if logic == null or logic.is_completed:
		return
	is_paused = toggle_pause_ui(is_paused, pause_button, board, "calcudoku_pause_toggled")
	%Paused.visible = is_paused
	_refresh_controls()
	if is_paused:
		_save_current_state()


func _on_back() -> void:
	_generator.cancel()
	if _is_initialized() and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(Scenes.CALCUDOKU_MENU)


func _exit_tree() -> void:
	_generator.cancel()
	super._exit_tree()


func _handle_win() -> void:
	var n := logic.grid_size
	var result := {"size": n, "hints_used": logic.hints_used}
	complete_session("win", logic.total_cells(), result, str(n), elapsed_time)
	var extra: Array[String] = []
	if logic.hints_used == 0:
		extra.append("unassisted_wins")
	var best := record_timed_win(
		"best_s%d" % n,
		"completed_s%d" % n,
		{"type": "completion", "size": n, "time": elapsed_time, "hints_used": logic.hints_used},
		extra
	)
	_log_game_over({
		"game": "calcudoku",
		"won": true,
		"size": n,
		"elapsed_time": elapsed_time,
		"hints_used": logic.hints_used,
	})
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, CalcudokuBoard.ACCENT, grid.size.x * 0.65)
	_warm_next_puzzle(n)
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _warm_next_puzzle(n: int) -> void:
	var next_seed := PuzzlePrefetchCache.create_seed()
	PuzzlePrefetchCache.prefetch(
		PuzzlePrefetchCache.make_key(_get_game_id(), n),
		next_seed,
		func(cancelled: Callable) -> Dictionary:
			return CalcudokuGenerator.generate(n, next_seed, cancelled)
	)


func _show_win_dialog() -> void:
	var n := logic.grid_size
	var body := "%d×%d solved in %s\nHints used: %d" % [
		n, n, TimeFormat.format_time(elapsed_time, true), logic.hints_used,
	]
	show_completion_dialog("Puzzle solved!", body, Scenes.CALCUDOKU_MENU, func() -> void:
		SceneTransition.navigate(Scenes.CALCUDOKU_GAME, func(scene: Node) -> void:
			scene.start_new_game(n)
		)
	)
