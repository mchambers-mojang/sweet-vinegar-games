extends GameScreen

var logic: TentsLogic
var is_paused: bool = false
var _generator := AsyncPuzzleGenerator.new()
var _generation_seed: int = 0

@onready var board: TentsBoard = %TentsBoard
@onready var pause_button: Button = %PauseButton
@onready var play_button: Button = %FirstTool
@onready var grass_button: Button = %SecondTool
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var hint_button: Button = %HintButton
@onready var status: Label = %Status


func _get_game_id() -> String:
	return "tents"


func _get_scene_path() -> String:
	return Scenes.TENTS_GAME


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
	board.cell_tapped.connect(_on_cell_tapped)
	board.tent_toggled.connect(_on_tent_toggled)
	board.grass_swiped.connect(_on_grass_swiped)
	%BackButton.pressed.connect(_on_back)
	pause_button.pressed.connect(_on_pause)
	play_button.pressed.connect(_on_tool_changed)
	grass_button.pressed.connect(_on_tool_changed)
	undo_button.pressed.connect(_on_undo)
	redo_button.pressed.connect(_on_redo)
	hint_button.pressed.connect(_on_hint)
	_on_tool_changed()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value)


func start_new_game(grid_size: int, forced_seed: int = -1) -> void:
	_suppress_auto_resume = true
	var n := grid_size if grid_size in TentsPuzzle.SIZES else 5
	_generation_seed = forced_seed if forced_seed >= 0 else _create_session_seed()
	var puzzle_seed := _generation_seed
	_generator.animate_label(self, status)
	_generator.start(
		func(cancelled: Callable) -> TentsPuzzle:
			return TentsGenerator.generate(n, puzzle_seed, cancelled),
		_on_generated
	)


func _on_generated(puzzle: TentsPuzzle) -> void:
	if puzzle == null:
		%Layout.set_status("Could not build this puzzle. Return to the menu to try again.", "text_error")
		return
	logic = TentsLogic.new(puzzle)
	begin_session({}, _generation_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	logic = TentsLogic.from_save(data)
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
	%Title.text = "Tents & Trees  ·  %d×%d" % [n, n]
	board.active_tool = TentsBoard.TOOL_GRASS if grass_button.button_pressed else TentsBoard.TOOL_PLAY
	board.setup(logic)
	_refresh_controls()


func _get_initial_state() -> Dictionary:
	return logic.board_state()


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _get_analytics_params() -> Dictionary:
	return {"game": "tents", "size": logic.puzzle.size}


func _get_crash_state() -> Dictionary:
	if logic == null:
		return {"game": "tents"}
	return {
		"game": "tents",
		"size": logic.puzzle.size,
		"elapsed_time": elapsed_time,
		"tent_count": logic.tent_count,
		"tree_count": logic.tree_count,
		"hints_used": logic.hints_used,
		"is_paused": is_paused,
	}


func _increment_stats() -> void:
	_stats.increment_counter("tents", "games_started")
	_stats.increment_counter("tents", "started_s%d" % logic.puzzle.size)


func _on_tool_changed() -> void:
	if board != null:
		board.active_tool = TentsBoard.TOOL_GRASS if grass_button.button_pressed else TentsBoard.TOOL_PLAY
	_refresh_controls()


func _on_cell_tapped(index: int) -> void:
	if not _should_tick_timer():
		return
	var applied := logic.toggle_grass(index) if grass_button.button_pressed else logic.cycle_cell(index)
	_after_changes(applied, "stroke_applied")


func _on_tent_toggled(index: int) -> void:
	if not _should_tick_timer():
		return
	_after_changes(logic.toggle_tent(index), "stroke_applied")


func _on_grass_swiped(indices: PackedInt32Array, target_state: int) -> void:
	if not _should_tick_timer():
		return
	_after_changes(logic.apply_grass_swipe(indices, target_state), "stroke_applied")


func _on_undo() -> void:
	if _should_tick_timer():
		_after_changes(logic.undo(), "undo_applied")


func _on_redo() -> void:
	if _should_tick_timer():
		_after_changes(logic.redo(), "redo_applied")


func _on_hint() -> void:
	if not _should_tick_timer():
		return
	var res := logic.use_hint()
	if res.is_empty():
		return
	var applied: Array[Dictionary] = [{"index": int(res["index"]), "from": int(res["from"]), "to": int(res["to"])}]
	_after_changes(applied, "hint_applied", str(res["message"]), int(res["index"]))


func _after_changes(
		applied: Array[Dictionary],
		event_type: String,
		hint_message: String = "",
		highlight_index: int = -1) -> void:
	if applied.is_empty():
		return
	var compact: Array[Dictionary] = []
	for item in applied:
		compact.append({"index": int(item["index"]), "to": int(item["to"])})
	GameEvents.move_made.emit("tents", {
		"elapsed_time": elapsed_time,
		"event_type": event_type,
		"changes": compact,
	})
	board.refresh(highlight_index)
	_refresh_controls()
	if logic.is_completed:
		_handle_win()
		return
	if event_type == "hint_applied":
		_sound.play_cue(&"hint")
		%Layout.set_status(hint_message, "text_secondary")
		_haptic.vibrate_medium()
	elif logic.has_any_conflict:
		_sound.play_error()
		_haptic.vibrate_error()
	else:
		var last_to := int(applied[applied.size() - 1]["to"])
		match last_to:
			TentsLogic.TENT: _sound.play_cue(&"wood")
			TentsLogic.GRASS: _sound.play_pencil()
			TentsLogic.EMPTY: _sound.play_erase()
		_haptic.vibrate_light()
	_save_current_state()


func _refresh_controls() -> void:
	var active := _should_tick_timer()
	%SettingsButton.disabled = logic == null or logic.is_completed
	pause_button.disabled = logic == null or logic.is_completed
	hint_button.disabled = not active
	undo_button.disabled = not active or not logic.history.can_undo()
	redo_button.disabled = not active or not logic.history.can_redo()
	play_button.disabled = not active
	grass_button.disabled = not active
	if logic == null:
		return
	var met_lines := 0
	for k in logic.puzzle.size:
		if logic.row_met[k] != 0:
			met_lines += 1
		if logic.col_met[k] != 0:
			met_lines += 1
	%Layout.set_progress(
		"Tents  %d / %d" % [logic.tent_count, logic.tree_count],
		mini(logic.tent_count, logic.tree_count),
		maxi(1, logic.tree_count),
		"Clues  %d / %d" % [met_lines, logic.puzzle.size * 2]
	)
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif logic.is_completed:
		%Layout.set_status("Campground complete!")
	elif logic.has_touching_conflict:
		%Layout.set_status("Tents cannot touch, even diagonally.", "text_error")
	elif logic.has_over_count_conflict:
		%Layout.set_status("Too many tents in a row or column.", "text_error")
	elif logic.has_pairing_conflict or logic.has_unmatched_complete_conflict:
		%Layout.set_status("Every tent must pair with its own adjacent tree.", "text_error")
	elif grass_button.button_pressed:
		%Layout.set_status("Tap or drag to mark or clear Grass.")
	elif logic.tent_count == 0:
		%Layout.set_status("Tap to cycle Grass and Tent. Drag to paint Grass.")
	else:
		%Layout.set_status("Pair each tree with an adjacent tent. Right-click toggles Tent.")


func _on_pause() -> void:
	if logic == null or logic.is_completed:
		return
	is_paused = toggle_pause_ui(is_paused, pause_button, board, "tents_pause_toggled")
	%Paused.visible = is_paused
	_refresh_controls()
	if is_paused:
		_save_current_state()


func _on_back() -> void:
	_generator.cancel()
	if _is_initialized() and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(Scenes.TENTS_MENU)


func _exit_tree() -> void:
	_generator.cancel()
	super._exit_tree()


func _handle_win() -> void:
	var n := logic.puzzle.size
	var result := {"size": n, "hints_used": logic.hints_used}
	complete_session("win", logic.tent_count, result, str(n), elapsed_time)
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
		"game": "tents",
		"won": true,
		"size": n,
		"elapsed_time": elapsed_time,
		"hints_used": logic.hints_used,
	})
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, Color("f5b642"), grid.size.x * 0.65)
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _show_win_dialog() -> void:
	var n := logic.puzzle.size
	var body := "%d×%d solved in %s\nHints used: %d" % [
		n, n, TimeFormat.format_time(elapsed_time, true), logic.hints_used,
	]
	show_completion_dialog("Camp pitched!", body, Scenes.TENTS_MENU, func() -> void:
		SceneTransition.navigate(Scenes.TENTS_GAME, func(scene: Node) -> void:
			scene.start_new_game(n)
		)
	)
