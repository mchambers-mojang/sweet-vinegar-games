extends GameScreen

var logic: HarborLogic
var is_paused := false
var _generator := AsyncPuzzleGenerator.new()
var _generation_seed := 0
var _notice := ""

@onready var board: HarborBoard = %HarborBoard
@onready var fleet: HarborFleet = %Fleet
@onready var ship_button: Button = %FirstTool
@onready var water_button: Button = %SecondTool


func _get_game_id() -> String:
	return "harbor"


func _get_scene_path() -> String:
	return Scenes.HARBOR_GAME


func _is_initialized() -> bool:
	return logic != null


func _is_completed() -> bool:
	return logic != null and logic.is_completed


func _get_difficulty() -> int:
	return logic.puzzle.size if logic else -1


func _should_tick_timer() -> bool:
	return logic != null and not is_paused and not logic.is_completed


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	_refresh()


func _on_game_screen_ready() -> void:
	board.cell_tapped.connect(_on_cell)
	board.line_tapped.connect(_on_line)
	fleet.changed.connect(save_progress)
	%Layout.resized.connect(_fit_header)
	%BackButton.pressed.connect(_on_back)
	%PauseButton.pressed.connect(_on_pause)
	%HintButton.pressed.connect(_on_hint)
	%UndoButton.pressed.connect(_on_undo)
	%RedoButton.pressed.connect(_on_redo)
	ship_button.pressed.connect(_on_tool)
	water_button.pressed.connect(_on_tool)
	GameRulesRegistry.rule_changed.connect(_on_rule_changed)


func _fit_header() -> void:
	var compact: bool = %Layout.size.y < 640
	%Title.visible = not compact
	%Header.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if compact else Control.SIZE_FILL
	%Header.add_theme_constant_override("separation", 4 if compact else 8)
	%ProgressPanel.custom_minimum_size.y = 26 if compact else 40
	for button: Button in fleet.get_children():
		button.custom_minimum_size.y = 32 if compact else 44


func _on_rule_changed(game_id: String, key: String) -> void:
	if game_id == "harbor" and key == "show_counts":
		_refresh()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value, _launch_seed)


func start_new_game(n: int, preset_seed := -1) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	logic = null
	board.setup(null)
	_refresh()
	if n not in HarborPuzzle.SIZES:
		%Layout.set_status("Unknown size. Choose Starter or Challenge.", "text_error")
		return
	if preset_seed < 0:
		var cached := PuzzlePrefetchCache.take(PuzzlePrefetchCache.make_key("harbor", n))
		if cached.get("result") is HarborPuzzle and cached.result.size == n:
			_generation_seed = cached.seed
			_on_generated(cached.result)
			return
		PuzzlePrefetchCache.cancel()
	_generation_seed = preset_seed if preset_seed >= 0 else PuzzlePrefetchCache.create_seed()
	var puzzle_seed := _generation_seed
	_generator.animate_label(self, %Status, "Charting the harbor")
	_generator.start(func(cancel: Callable) -> HarborPuzzle:
		return HarborGenerator.generate(n, puzzle_seed, cancel), _on_generated)


func _on_generated(puzzle: HarborPuzzle) -> void:
	if not puzzle:
		%Layout.set_status("Could not build this chart. Return to the menu.", "text_error")
		return
	logic = HarborLogic.new(puzzle)
	begin_session({}, _generation_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	logic = HarborLogic.from_state(data)
	if not logic:
		board.setup(null)
		_refresh()
		%Layout.set_status("Could not load this chart. Start a new puzzle.", "text_error")
		return
	begin_session(data)


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _serialize_state() -> Dictionary:
	var data := logic.serialize()
	data.merge({"elapsed_time": elapsed_time, "random_seed": random_seed, "replay_id": replay_id,
			"fleet_marks": fleet.marks(),
			"tool": HarborLogic.WATER if water_button.button_pressed else HarborLogic.SHIP})
	return data


func _setup_game(saved_data: Dictionary) -> void:
	if saved_data.is_empty():
		random_seed = _generation_seed
	is_paused = false
	%PauseButton.text = "Pause"
	%Paused.hide()
	_notice = ""
	var n := logic.puzzle.size
	%Title.text = "Harbor  ·  %d×%d" % [n, n]
	if saved_data.get("tool") == HarborLogic.WATER:
		water_button.button_pressed = true
	else:
		ship_button.button_pressed = true
	board.show()
	board.setup(logic)
	fleet.setup(logic.puzzle.fleet, saved_data.get("fleet_marks", 0))
	_fit_header()
	_refresh()


func _get_initial_state() -> Dictionary:
	return logic.serialize()


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer, "show_counts": board.show_counts}


func _get_analytics_params() -> Dictionary:
	return {"game": "harbor", "size": _get_difficulty()}


func _get_crash_state() -> Dictionary:
	var data := _get_analytics_params()
	if logic:
		data.merge({"elapsed_time": elapsed_time, "hints_used": logic.hints_used,
				"ship_count": logic.ship_count, "is_paused": is_paused})
	return data


func _increment_stats() -> void:
	_stats.increment_counter("harbor", "games_started")
	_stats.increment_counter("harbor", "started_s%d" % logic.puzzle.size)


func _on_tool() -> void:
	if _should_tick_timer():
		board.hint = -1
		_notice = ""
		_refresh()
		_sound.play_select()
		_save_current_state()


func _on_cell(i: int, water: bool) -> void:
	if not _should_tick_timer():
		return
	var tool := HarborLogic.WATER if water or water_button.button_pressed else HarborLogic.SHIP
	if logic.mark(i, tool):
		_after_move("harbor_mark", {"index": i, "tool": tool}, logic.cells[i])
	else:
		_reject("The bow counts as one square. Follow its arrow." if logic.puzzle.bows.has(i)
				else "A porthole marks fixed water. No ship goes here.")


func _on_line(line: int) -> void:
	if not _should_tick_timer():
		return
	if logic.fill_line(line):
		_after_move("harbor_fill", {"line": line}, HarborLogic.WATER)
	else:
		var count := logic.counts[line]
		var need := logic.puzzle.targets[line]
		_reject("This line is complete." if count == need else
				"%d of %d ship squares. Match the number before filling water." % [count, need])


func _reject(message: String) -> void:
	_notice = message
	board.hint = -1
	_refresh()
	_sound.play_error()
	_haptic.vibrate_error()


func _on_undo() -> void:
	if _should_tick_timer() and logic.undo():
		_after_move("undo_applied", {}, HarborLogic.EMPTY)


func _on_redo() -> void:
	if _should_tick_timer() and logic.redo():
		var action: Array = logic.history.get_undo_entries().back().action
		_after_move("redo_applied", {}, HarborLogic.WATER if action.size() == 1 else logic.cells[action[0]])


func _on_hint() -> void:
	if not _should_tick_timer():
		return
	_notice = ""
	if board.hint >= 0:
		board.hint = -1
		_refresh()
		return
	board.hint = logic.hint_cell()
	if board.hint < 0:
		_reject("No hint available. Try undoing your last move.")
		return
	if logic.cells[board.hint] == HarborLogic.WATER:
		water_button.button_pressed = true
	else:
		ship_button.button_pressed = true
	logic.hints_used += 1
	_sound.play_cue(&"hint")
	_haptic.vibrate_medium()
	_refresh()
	_save_current_state()


func _after_move(event: String, payload: Dictionary, mark: int) -> void:
	payload.merge({"event_type": event, "elapsed_time": elapsed_time})
	_emit_move(payload)
	board.hint = -1
	_notice = ""
	_refresh()
	if logic.is_completed:
		_handle_win()
		return
	if mark == HarborLogic.EMPTY:
		_sound.play_erase()
		_haptic.vibrate_light()
	elif not logic.problem.is_empty():
		_sound.play_error()
		_haptic.vibrate_error()
	else:
		if mark == HarborLogic.WATER:
			_sound.play_cue(&"water")
		else:
			_sound.play_cue(&"wood")
		_haptic.vibrate_light()
	_save_current_state()


func _refresh() -> void:
	var active := _should_tick_timer()
	%PauseButton.disabled = not logic or logic.is_completed
	%SettingsButton.disabled = not logic or logic.is_completed
	%HintButton.disabled = not active
	%HintButton.text = "Hide hint" if board.hint >= 0 else "Hint"
	%UndoButton.disabled = not active or not logic.history.can_undo()
	%RedoButton.disabled = not active or not logic.history.can_redo()
	ship_button.disabled = not active
	water_button.disabled = not active
	fleet.visible = logic != null
	for button: Button in fleet.get_children():
		button.disabled = not active
	if not logic:
		return
	board.show_counts = bool(GameRulesRegistry.get_rule("harbor", "show_counts", false))
	board.refresh()
	var chart := logic.puzzle
	%Layout.set_progress("Ship squares  %d / %d" % [logic.ship_count, chart.total],
			logic.ship_count, chart.total, "Tap to cross off")
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif logic.is_completed:
		%Layout.set_status("Fleet found! Every line matches.")
	elif board.hint >= 0:
		var mark := logic.cells[board.hint]
		var row := board.hint / chart.size
		var message := "Add a ship at the rings. Row %d needs %d in all." % [row + 1, chart.targets[row]]
		if mark != HarborLogic.EMPTY:
			message = "Tap to clear the circled %s. It blocks the fleet." % ("water" if mark == HarborLogic.WATER else "ship")
		%Layout.set_status(message, "text_secondary")
	elif not _notice.is_empty():
		%Layout.set_status(_notice)
	elif not logic.problem.is_empty():
		%Layout.set_status(logic.problem, "text_error")
	elif water_button.button_pressed:
		%Layout.set_status("Water is optional. Tap again to erase it.")
	elif not logic.history.can_undo():
		%Layout.set_status("Follow each bow arrow to the next ship square.")
	else:
		%Layout.set_status("Ships cannot touch, even at corners. Tap a checked number to fill water.")


func _on_pause() -> void:
	if not logic or logic.is_completed:
		return
	is_paused = toggle_pause_ui(is_paused, %PauseButton, board, "harbor_pause_toggled")
	%Paused.visible = is_paused
	_refresh()
	if is_paused:
		_save_current_state()


func _on_back() -> void:
	_generator.cancel()
	if logic and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(Scenes.HARBOR_MENU)


func _exit_tree() -> void:
	_generator.cancel()
	super._exit_tree()


func _handle_win() -> void:
	var n := logic.puzzle.size
	complete_session("win", logic.ship_count, {"size": n, "hints_used": logic.hints_used}, str(n), elapsed_time)
	var extra: Array[String] = []
	if logic.hints_used == 0:
		extra.append("unassisted_wins")
	var best := record_timed_win("best_s%d" % n, "completed_s%d" % n,
			{"type": "completion", "size": n, "time": elapsed_time, "hints_used": logic.hints_used}, extra)
	_log_game_over({"game": "harbor", "won": true, "size": n,
			"elapsed_time": elapsed_time, "hints_used": logic.hints_used})
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, HarborBoard.SEA, grid.size.x)
	if not _practice_code:
		var puzzle_seed := PuzzlePrefetchCache.create_seed()
		PuzzlePrefetchCache.prefetch(PuzzlePrefetchCache.make_key("harbor", n), puzzle_seed,
				func(cancel: Callable) -> HarborPuzzle: return HarborGenerator.generate(n, puzzle_seed, cancel))
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _show_win_dialog() -> void:
	var n := logic.puzzle.size
	var body := "%d×%d solved in %s\nHints used: %d" % [
			n, n, TimeFormat.format_time(elapsed_time, true), logic.hints_used]
	show_completion_dialog("Fleet found!", body, Scenes.HARBOR_MENU, func() -> void:
		SceneTransition.navigate(Scenes.HARBOR_GAME, func(scene: Node) -> void:
			scene.start_new_game(n)
		)
	)
