extends GameScreen

var logic: MinesweeperLogic
var is_paused := false
var _generator := AsyncPuzzleGenerator.new()
var _generation_seed := 0
var _last_hint_message := ""

@onready var board: MinesweeperBoard = %MinesweeperBoard
@onready var pause_button: Button = %PauseButton
@onready var reveal_button: Button = %FirstTool
@onready var flag_button: Button = %SecondTool
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var hint_button: Button = %HintButton
@onready var status: Label = %Status


func _get_game_id() -> String:
	return "minesweeper"


func _get_scene_path() -> String:
	return Scenes.MINESWEEPER_GAME


func _is_initialized() -> bool:
	return logic != null


func _is_completed() -> bool:
	return logic != null and logic.is_game_over()


func _should_tick_timer() -> bool:
	return logic != null and not is_paused and not logic.is_game_over()


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	%TouchMapping.add_theme_color_override("font_color", MenuStyle.ink())
	if board != null:
		board.queue_redraw()


func _enter_tree() -> void:
	super._enter_tree()
	GameRulesRegistry.rule_changed.connect(_on_rule_changed)
	# Settings pushes the game off-tree, so it misses rule_changed until pop.
	if is_node_ready():
		_sync_rules_from_registry()
		_refresh_controls()


func _on_game_screen_ready() -> void:
	board.cell_tapped.connect(_on_cell_tapped)
	board.reveal_held.connect(_on_cell_tapped.bind(false, true))
	%BackButton.pressed.connect(_on_back)
	pause_button.pressed.connect(_on_pause)
	reveal_button.pressed.connect(_on_tool_changed)
	flag_button.pressed.connect(_on_tool_changed)
	undo_button.pressed.connect(_on_undo)
	redo_button.pressed.connect(_on_redo)
	hint_button.pressed.connect(_on_hint)
	_sync_rules_from_registry()
	_refresh_controls()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value, _launch_seed)


func start_new_game(grid_size: int, forced_seed: int = -1) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	_last_hint_message = ""
	var n := grid_size if grid_size in MinesweeperPuzzle.SIZES else 6
	_generator.animate_label(self, status)
	_generator.start_puzzle(PuzzlePrefetchCache.make_key(_get_game_id(), n), forced_seed,
		func(cancelled: Callable, puzzle_seed: int) -> MinesweeperPuzzle:
			return MinesweeperGenerator.generate(n, puzzle_seed, cancelled),
		_on_generated,
		func(puzzle: Variant) -> bool: return puzzle is MinesweeperPuzzle and puzzle.size == n
	)


func _on_generated(puzzle: MinesweeperPuzzle, puzzle_seed: int) -> void:
	if puzzle == null or (_practice_code and puzzle.fallback_seed >= 0):
		%Layout.set_status("Could not build this puzzle. Return to the menu to try again.", "text_error")
		return
	_generation_seed = puzzle.fallback_seed if puzzle.fallback_seed >= 0 else puzzle_seed
	logic = MinesweeperLogic.new(puzzle)
	begin_session({}, _generation_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	_last_hint_message = ""
	logic = MinesweeperLogic.from_save(data)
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
	_sync_rules_from_registry()
	var n := logic.puzzle.size
	%Title.text = "Minesweeper  ·  %d×%d" % [n, n]
	board.setup(logic)
	_refresh_controls()


func _sync_rules_from_registry() -> void:
	var auto_flag := bool(GameRulesRegistry.get_rule("minesweeper", "auto_flag_numbers", false))
	var no_flag := bool(GameRulesRegistry.get_rule("minesweeper", "no_flag_mode", false))
	if logic != null:
		logic.auto_flag_numbers = auto_flag
		logic.no_flag_mode = no_flag
	board.sync_touch_controls()
	reveal_button.text = "Mouse: Reveal" if board.tap_to_flag else "Reveal"
	flag_button.text = "Mouse: Flag" if board.tap_to_flag else "Flag"
	%Tools.visible = not no_flag and not (board.tap_to_flag and OS.has_feature("mobile"))
	if not %Tools.visible:
		reveal_button.set_pressed_no_signal(true)
		flag_button.set_pressed_no_signal(false)


func _on_rule_changed(game_id: String, _key: String) -> void:
	if game_id != _get_game_id():
		return
	_sync_rules_from_registry()
	_refresh_controls()


func _get_initial_state() -> Dictionary:
	return logic.board_state()


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _get_analytics_params() -> Dictionary:
	return {"game": "minesweeper", "size": logic.puzzle.size, "mines": logic.puzzle.mine_count}


func _get_crash_state() -> Dictionary:
	if logic == null:
		return {"game": "minesweeper"}
	return {
		"game": "minesweeper",
		"size": logic.puzzle.size,
		"elapsed_time": elapsed_time,
		"revealed": logic.revealed_count,
		"flags": logic.flag_count,
		"hints_used": logic.hints_used,
		"is_paused": is_paused,
	}


func _increment_stats() -> void:
	_stats.increment_counter("minesweeper", "games_started")
	_stats.increment_counter("minesweeper", "started_s%d" % logic.puzzle.size)


func _on_tool_changed() -> void:
	_last_hint_message = ""
	_refresh_controls()


func _on_cell_tapped(index: int, flag_action: bool, held := false) -> void:
	if not _should_tick_timer():
		return
	_last_hint_message = ""
	board.clear_hint_highlight()

	var cell_state := logic.cells[index]
	var res: Dictionary
	var event_type := "cell_changed"

	if cell_state == MinesweeperLogic.REVEALED:
		if flag_action:
			return
		res = logic.reveal(index)
		if res.get("action", "") == "auto_flag":
			event_type = "flag_toggled"
		else:
			event_type = "chord_applied"
		if not res.get("changed", false) and res.get("action", "") == "chord_incomplete":
			if logic.no_flag_mode:
				return
			var needed: int = int(res.get("needed", 0))
			if needed > 0:
				_sound.play_select()
				var word := "mine" if needed == 1 else "mines"
				%Layout.set_status("Flag %d more %s around %d to chord." % [needed, word, logic.puzzle.counts[index]])
			else:
				_sound.play_error()
				%Layout.set_status("Too many flags around %d." % logic.puzzle.counts[index], "text_error")
			return
	elif logic.no_flag_mode:
		if flag_action:
			return
		res = logic.reveal(index)
		event_type = "reveal_applied"
	elif flag_action or (flag_button.button_pressed and not held):
		res = logic.toggle_flag(index)
		event_type = "flag_toggled"
	else:
		res = logic.reveal(index)
		event_type = "reveal_applied"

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
	var hint: Dictionary = res.get("hint", {})
	_last_hint_message = str(hint.get("message", "Hint applied."))
	board.set_hint_highlight(int(hint.get("index", -1)), hint.get("clues", PackedInt32Array()))
	_after_move(res, "hint_applied")


func _after_move(res: Dictionary, event_type: String) -> void:
	if not res.get("changed", false):
		return
	var idx: int = int(res.get("index", -1))
	_emit_move({
		"elapsed_time": elapsed_time,
		"event_type": event_type,
		"index": idx,
		"action": str(res.get("action", "")),
		"changes": res.get("changes", []),
	})
	board.refresh(idx)
	_refresh_controls()

	if logic.is_completed:
		_handle_win()
		return
	if logic.is_failed:
		_handle_loss()
		return

	if event_type == "hint_applied":
		_sound.play_cue(&"hint")
		_haptic.vibrate_medium()
		%Layout.set_status(_last_hint_message, "text_secondary")
	elif logic.has_conflict:
		_sound.play_error()
		_haptic.vibrate_error()
	else:
		_haptic.vibrate_light()
		match str(res.get("action", "")):
			"flag", "auto_flag": _sound.play_pencil()
			"unflag", "undo": _sound.play_erase()
			_: _sound.play_cue(&"pop")
	_save_current_state()


func _refresh_controls() -> void:
	var active := _should_tick_timer()
	var no_flag := logic.no_flag_mode if logic != null else bool(GameRulesRegistry.get_rule("minesweeper", "no_flag_mode", false))
	%SettingsButton.disabled = logic == null or logic.is_game_over()
	pause_button.disabled = logic == null or logic.is_game_over()
	hint_button.disabled = not active
	undo_button.disabled = not active or not logic.history.can_undo()
	redo_button.disabled = not active or not logic.history.can_redo()
	reveal_button.disabled = not active
	flag_button.disabled = not active or no_flag
	flag_button.visible = not no_flag
	%TouchMapping.visible = board.tap_to_flag
	if logic == null:
		return
	%Layout.set_progress(
		"Safe  %d / %d" % [logic.revealed_count, logic.safe_total],
		logic.revealed_count,
		logic.safe_total,
		"Mines  %d" % logic.remaining_mines()
	)
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif logic.is_completed:
		%Layout.set_status("Field cleared!")
	elif logic.is_failed:
		%Layout.set_status("Mine hit!", "text_error")
	elif not _last_hint_message.is_empty():
		%Layout.set_status(_last_hint_message, "text_secondary")
	elif logic.has_conflict:
		var c := logic.puzzle.counts[logic.conflict_index]
		%Layout.set_status("Too many flags around %d." % c, "text_error")
	elif no_flag:
		if logic.revealed_count == 0:
			%Layout.set_status("No-Flag mode: tap ✦ to open safely.")
		else:
			%Layout.set_status("No-Flag mode: tap safe squares to clear the field.")
	elif board.tap_to_flag:
		if logic.revealed_count == 0 and logic.cells[logic.puzzle.start_index] == MinesweeperLogic.FLAGGED:
			%Layout.set_status("Unflag the starting square, then hold to open it.")
		elif logic.revealed_count == 0:
			%Layout.set_status("Hold the ✦ square to open safely.")
		elif logic.auto_flag_numbers:
			%Layout.set_status("Tap a number to chord or auto-flag.")
		else:
			%Layout.set_status("Tap a number once its mines are flagged.")
	elif flag_button.button_pressed:
		%Layout.set_status("Tap to place or remove a flag.")
	elif logic.revealed_count == 0:
		%Layout.set_status("Tap the ✦ square to open safely.")
	elif logic.auto_flag_numbers:
		%Layout.set_status("Tap to reveal, or tap a number to chord or auto-flag.")
	else:
		%Layout.set_status("Tap to reveal, or tap a satisfied number to chord.")


func _on_pause() -> void:
	if logic == null or logic.is_game_over():
		return
	is_paused = toggle_pause_ui(is_paused, pause_button, board, "minesweeper_pause_toggled")
	%Paused.visible = is_paused
	_refresh_controls()
	if is_paused:
		_save_current_state()


func _on_back() -> void:
	_generator.cancel()
	if _is_initialized() and not logic.is_game_over():
		_save_current_state()
	navigate_to_menu(Scenes.MINESWEEPER_MENU)


func _exit_tree() -> void:
	_generator.cancel()
	if is_instance_valid(GameRulesRegistry) and GameRulesRegistry.rule_changed.is_connected(_on_rule_changed):
		GameRulesRegistry.rule_changed.disconnect(_on_rule_changed)
	super._exit_tree()


func _handle_win() -> void:
	var n := logic.puzzle.size
	var result := {"size": n, "mines": logic.puzzle.mine_count, "hints_used": logic.hints_used}
	complete_session("win", logic.revealed_count, result, str(n), elapsed_time)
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
		"game": "minesweeper",
		"won": true,
		"size": n,
		"elapsed_time": elapsed_time,
		"hints_used": logic.hints_used,
	})
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, MinesweeperBoard.WIN_ACCENT, grid.size.x * 0.65)
	_warm_next_puzzle()
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _warm_next_puzzle() -> void:
	var n := logic.puzzle.size
	var next_seed := PuzzlePrefetchCache.create_seed()
	PuzzlePrefetchCache.prefetch(
		PuzzlePrefetchCache.make_key(_get_game_id(), n),
		next_seed,
		func(is_cancelled: Callable) -> MinesweeperPuzzle:
			return MinesweeperGenerator.generate(n, next_seed, is_cancelled)
	)


func _show_win_dialog() -> void:
	if not is_inside_tree():
		return
	var n := logic.puzzle.size
	var body := "%d×%d cleared in %s\nHints used: %d" % [
		n, n, TimeFormat.format_time(elapsed_time, true), logic.hints_used,
	]
	show_completion_dialog("Field Cleared!", body, Scenes.MINESWEEPER_MENU, func() -> void:
		SceneTransition.navigate(Scenes.MINESWEEPER_GAME, func(scene: Node) -> void:
			scene.start_new_game(n)
		)
	)


func _handle_loss() -> void:
	var n := logic.puzzle.size
	var result := {
		"size": n,
		"mines": logic.puzzle.mine_count,
		"hints_used": logic.hints_used,
		"exploded_index": logic.exploded_index,
	}
	complete_session("failed", logic.revealed_count, result)
	if not _practice_code:
		_stats.set_counter("minesweeper", "current_streak", 0)
		_stats.set_counter("general", "current_win_streak", 0)
		_stats.increment_counter("minesweeper", "losses")
		_achievements.check_stats()
	_log_game_over({
		"game": "minesweeper",
		"won": false,
		"size": n,
		"elapsed_time": elapsed_time,
		"hints_used": logic.hints_used,
	})
	_sound.play_cue(&"loss")
	_haptic.vibrate_error()
	if AppTheme.uses_glow():
		var rect := board.cell_rect(logic.exploded_index)
		EffectFactory.neon_ring(board, rect.get_center(), AppTheme.get_color("text_error"), rect.size.x * 3.0, 0.35, 0.9)
		AppTheme.screen_shake(7.0, 0.22)
	get_tree().create_timer(0.45).timeout.connect(_show_loss_dialog)


func _show_loss_dialog() -> void:
	if not is_inside_tree():
		return
	var n := logic.puzzle.size
	var seed_to_retry := random_seed
	var dialog := GameDialog.new()
	dialog.setup(self, _get_game_id(), "Mine Hit!", "Retry Board" if _practice_code else "New Board")
	dialog.set_result("You hit a mine on %d×%d after %s.\nSafe squares revealed: %d / %d" % [
		n, n, TimeFormat.format_time(elapsed_time, true), logic.revealed_count, logic.safe_total,
	])
	PuzzleCodeDialog.add_copy_action(dialog, puzzle_code())
	if not _practice_code:
		dialog.add_action("Retry Board", &"retry")
	dialog.add_action("Menu", &"menu")
	dialog.present()
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		if _practice_code:
			_practice_code.play(_practice_origin)
			return
		SceneTransition.navigate(Scenes.MINESWEEPER_GAME, func(scene: Node) -> void:
			scene.start_new_game(n)
		)
	)
	dialog.custom_action.connect(func(action: StringName) -> void:
		dialog.queue_free()
		if action == &"retry":
			SceneTransition.navigate(Scenes.MINESWEEPER_GAME, func(scene: Node) -> void:
				scene.start_new_game(n, seed_to_retry)
			)
		elif action == &"menu":
			navigate_to_menu(Scenes.MINESWEEPER_MENU)
	)
