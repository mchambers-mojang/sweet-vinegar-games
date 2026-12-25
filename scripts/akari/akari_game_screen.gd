extends GameScreen

var logic: AkariLogic
var is_paused := false
var _generator := AsyncPuzzleGenerator.new()
var _generation_seed := 0

@onready var board: AkariBoard = %AkariBoard
@onready var pause_button: Button = %PauseButton
@onready var bulb_button: Button = %FirstTool
@onready var mark_button: Button = %SecondTool
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var hint_button: Button = %HintButton
@onready var status: Label = %Status


func _get_game_id() -> String:
	return "akari"


func _get_scene_path() -> String:
	return Scenes.AKARI_GAME


func _is_initialized() -> bool:
	return logic != null


func _is_completed() -> bool:
	return logic != null and logic.is_completed


func _should_tick_timer() -> bool:
	return logic != null and not is_paused and not logic.is_completed


func _apply_game_theme() -> void:
	%Layout.apply_theme()


func _on_game_screen_ready() -> void:
	board.cell_tapped.connect(_on_cell_tapped)
	%BackButton.pressed.connect(_on_back)
	pause_button.pressed.connect(_on_pause)
	mark_button.pressed.connect(_refresh_controls)
	bulb_button.pressed.connect(_refresh_controls)
	undo_button.pressed.connect(_on_undo)
	redo_button.pressed.connect(_on_redo)
	hint_button.pressed.connect(_on_hint)
	_refresh_controls()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value)


func start_new_game(grid_size: int, forced_seed: int = -1) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	var n := grid_size if grid_size in AkariPuzzle.SIZES else 5
	logic = null
	_refresh_controls()
	if forced_seed < 0:
		var cached := PuzzlePrefetchCache.take(PuzzlePrefetchCache.make_key(_get_game_id(), n))
		if not cached.is_empty() and cached.get("result") is AkariPuzzle:
			_generation_seed = int(cached["seed"])
			_on_generated(cached["result"] as AkariPuzzle)
			return
		if PuzzlePrefetchCache.is_generating():
			PuzzlePrefetchCache.cancel()
	_generation_seed = forced_seed if forced_seed >= 0 else PuzzlePrefetchCache.create_seed()
	var puzzle_seed := _generation_seed
	_generator.animate_label(self, status)
	_generator.start(
		func(cancelled: Callable) -> AkariPuzzle:
			return AkariGenerator.generate(n, puzzle_seed, cancelled),
		_on_generated
	)


func _on_generated(puzzle: AkariPuzzle) -> void:
	if puzzle == null:
		%Layout.set_status("Could not build this puzzle. Return to the menu to try again.", "text_error")
		return
	logic = AkariLogic.new(puzzle)
	begin_session({}, _generation_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	logic = AkariLogic.from_save(data)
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
	# Zero is a valid puzzle seed but means "choose a seed" to GameScreen.
	if saved_data.is_empty():
		random_seed = _generation_seed
	var n := logic.puzzle.size
	%Title.text = "Akari  ·  %d×%d" % [n, n]
	board.setup(logic)
	_refresh_controls()


func _get_initial_state() -> Dictionary:
	return logic.board_state()


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _get_analytics_params() -> Dictionary:
	return {"game": "akari", "size": logic.puzzle.size}


func _get_crash_state() -> Dictionary:
	if logic == null:
		return {"game": "akari"}
	return {"game": "akari", "size": logic.puzzle.size, "elapsed_time": elapsed_time,
			"lit": logic.lit_count, "hints_used": logic.hints_used, "is_paused": is_paused}


func _increment_stats() -> void:
	_stats.increment_counter("akari", "games_started")
	_stats.increment_counter("akari", "started_s%d" % logic.puzzle.size)


func _on_cell_tapped(index: int, mark: bool) -> void:
	if _should_tick_timer():
		_after_move(logic.toggle(index, mark or mark_button.button_pressed), "cell_changed")


func _on_undo() -> void:
	if _should_tick_timer():
		_after_move(logic.undo(), "undo_applied")


func _on_redo() -> void:
	if _should_tick_timer():
		_after_move(logic.redo(), "redo_applied")


func _on_hint() -> void:
	if _should_tick_timer():
		_after_move(logic.use_hint(), "hint_applied")


func _after_move(index: int, event_type: String) -> void:
	if index < 0:
		return
	var value := logic.cells[index]
	GameEvents.move_made.emit("akari", {
		"elapsed_time": elapsed_time, "event_type": event_type, "index": index, "value": value,
	})
	board.refresh(index)
	_refresh_controls()
	if logic.is_completed:
		_handle_win()
		return
	var has_conflict := logic.conflicts[index] != 0 \
			or ((logic.bulb_conflict or logic.clue_conflict) and event_type != "undo_applied" and value != AkariLogic.EMPTY)
	if event_type == "hint_applied":
		_sound.play_cue(&"hint")
		var message := logic.last_hint_reason
		if message.is_empty():
			message = "Hint: removed an incorrect bulb." if value == AkariLogic.EMPTY else "Hint: placed a bulb."
		%Layout.set_status(message, "text_secondary")
		_haptic.vibrate_medium()
	elif has_conflict:
		_sound.play_error()
		_haptic.vibrate_error()
	else:
		_haptic.vibrate_light()
		match value:
			AkariLogic.BULB: _sound.play_place()
			AkariLogic.MARK: _sound.play_pencil()
			AkariLogic.EMPTY: _sound.play_erase()
	_save_current_state()


func _refresh_controls() -> void:
	var active := _should_tick_timer()
	%SettingsButton.disabled = logic == null or logic.is_completed
	pause_button.disabled = logic == null or logic.is_completed
	hint_button.disabled = not active
	undo_button.disabled = not active or not logic.history.can_undo()
	redo_button.disabled = not active or not logic.history.can_redo()
	bulb_button.disabled = not active
	mark_button.disabled = not active
	if logic == null:
		return
	%Layout.set_progress("Lit  %d / %d" % [logic.lit_count, logic.open_count],
			logic.lit_count, logic.open_count, "Clues  %d / %d" % [logic.matched_count, logic.clue_count])
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif logic.is_completed:
		%Layout.set_status("All squares lit!")
	elif logic.bulb_conflict:
		%Layout.set_status("Two bulbs can see each other.", "text_error")
	elif logic.clue_conflict:
		%Layout.set_status("Check the outlined clue and nearby marks.", "text_error")
	elif mark_button.button_pressed:
		%Layout.set_status("Tap to mark or unmark a square with an X.")
	elif logic.lit_count == 0:
		%Layout.set_status("Light every open square. Tap to place a bulb.")
	else:
		%Layout.set_status("Tap to place or remove a bulb.")


func _on_pause() -> void:
	if logic == null or logic.is_completed:
		return
	is_paused = toggle_pause_ui(is_paused, pause_button, board, "akari_pause_toggled")
	%Paused.visible = is_paused
	_refresh_controls()
	if is_paused:
		_save_current_state()


func _on_back() -> void:
	_generator.cancel()
	if _is_initialized() and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(Scenes.AKARI_MENU)


func _exit_tree() -> void:
	_generator.cancel()
	super._exit_tree()


func _handle_win() -> void:
	var n := logic.puzzle.size
	var result := {"size": n, "hints_used": logic.hints_used}
	complete_session("win", logic.cells.count(AkariLogic.BULB), result, str(n), elapsed_time)
	var extra: Array[String] = []
	if logic.hints_used == 0:
		extra.append("unassisted_wins")
	var best := record_timed_win("best_s%d" % n, "completed_s%d" % n,
			{"type": "completion", "size": n, "time": elapsed_time, "hints_used": logic.hints_used}, extra)
	_analytics.log_event("game_over", {"game": "akari", "won": true, "size": n,
			"elapsed_time": elapsed_time, "hints_used": logic.hints_used})
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, AkariBoard.SUN, grid.size.x * 0.65)
	_warm_next_puzzle(n)
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _warm_next_puzzle(n: int) -> void:
	var next_seed := PuzzlePrefetchCache.create_seed()
	PuzzlePrefetchCache.prefetch(
		PuzzlePrefetchCache.make_key(_get_game_id(), n),
		next_seed,
		func(cancelled: Callable) -> AkariPuzzle:
			return AkariGenerator.generate(n, next_seed, cancelled)
	)


func _show_win_dialog() -> void:
	var n := logic.puzzle.size
	var body := "%d×%d solved in %s\nHints used: %d" % [
		n, n, TimeFormat.format_time(elapsed_time, true), logic.hints_used,
	]
	show_completion_dialog("All lit up!", body, Scenes.AKARI_MENU, func() -> void:
		SceneTransition.navigate(Scenes.AKARI_GAME, func(scene: Node) -> void:
			scene.start_new_game(n)
		)
	)
