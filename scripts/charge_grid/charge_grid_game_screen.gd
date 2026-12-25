extends GameScreen

var logic: ChargeGridLogic
var is_paused := false
var _generation_seed := 0
var _async_gen := AsyncPuzzleGenerator.new()

@onready var board: ChargeGridBoard = %ChargeGridBoard
@onready var status: Label = %Status
@onready var reset_button: Button = %FirstTool
@onready var play_hint_button: Button = %SecondTool


func _get_game_id() -> String:
	return "charge_grid"


func _get_scene_path() -> String:
	return Scenes.CHARGE_GRID_GAME


func _is_initialized() -> bool:
	return logic != null


func _is_completed() -> bool:
	return logic != null and logic.is_completed


func _get_difficulty() -> int:
	return logic.tier if logic else -1


func _should_tick_timer() -> bool:
	return logic != null and not is_paused and not logic.is_completed


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	var a := ChargeGridBoard.battery_color(true)
	var b := ChargeGridBoard.battery_color(false)
	%Progress.add_theme_color_override("font_color", a)
	%ProgressDetail.add_theme_color_override("font_color", b)
	%ProgressMeter.add_theme_stylebox_override("fill", MenuStyle.panel(a, 3))
	%BatteryB.add_theme_stylebox_override("background", %ProgressMeter.get_theme_stylebox("background"))
	%BatteryB.add_theme_stylebox_override("fill", MenuStyle.panel(b, 3))
	_refresh()


func _on_game_screen_ready() -> void:
	board.move_requested.connect(_on_move)
	board.move_rejected.connect(_on_move_rejected)
	board.selection_changed.connect(_refresh)
	%BackButton.pressed.connect(_on_back)
	%PauseButton.pressed.connect(_on_pause)
	%UndoButton.pressed.connect(_on_undo)
	%RedoButton.pressed.connect(_on_redo)
	%HintButton.pressed.connect(_on_hint)
	reset_button.pressed.connect(_on_reset)
	play_hint_button.pressed.connect(_on_play_hint)


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value)


func start_new_game(tier: int, preset_seed := -1) -> void:
	_suppress_auto_resume = true
	_async_gen.cancel()
	if tier < 0 or tier >= ChargeGridLogic.SIZES.size():
		push_warning("Charge Grid: unknown tier %d, using Easy" % tier)
		tier = 0
	logic = null
	_refresh()

	if preset_seed < 0:
		var cached := PuzzlePrefetchCache.take(PuzzlePrefetchCache.make_key(_get_game_id(), tier))
		if not cached.is_empty() and cached.get("result") is ChargeGridLogic:
			_generation_seed = int(cached["seed"])
			logic = cached["result"] as ChargeGridLogic
			begin_session({}, _generation_seed)
			return
		if PuzzlePrefetchCache.is_generating():
			PuzzlePrefetchCache.cancel()

	_generation_seed = preset_seed if preset_seed >= 0 else PuzzlePrefetchCache.create_seed()
	var gen_seed := _generation_seed
	_async_gen.animate_label(self, status, "Generating")
	_async_gen.start(
		func(is_cancelled: Callable) -> ChargeGridLogic:
			return ChargeGridGenerator.generate(tier, gen_seed, is_cancelled),
		func(result: Variant) -> void:
			_on_generation_done(result, gen_seed)
	)


func _on_generation_done(result: Variant, gen_seed: int) -> void:
	if _async_gen.is_cancelled():
		return
	var generated := result as ChargeGridLogic
	if generated == null:
		%Layout.set_status("Could not build this puzzle. Return to the menu to try again.", "text_error")
		return
	_generation_seed = gen_seed
	logic = generated
	begin_session({}, gen_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	_async_gen.cancel()
	logic = ChargeGridLogic.from_state(data)
	if not logic:
		%Layout.set_status("Could not load this board. Start a new puzzle.", "text_error")
		return
	begin_session(data)


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _serialize_state() -> Dictionary:
	var data := logic.serialize()
	data.merge({"random_seed": random_seed, "elapsed_time": elapsed_time, "replay_id": replay_id})
	return data


func _setup_game(saved_data: Dictionary) -> void:
	# The shared new-session helper treats zero as a request for a fresh seed.
	if saved_data.is_empty():
		random_seed = _generation_seed
	board.setup(logic)


func _get_initial_state() -> Dictionary:
	return logic.serialize()


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _get_analytics_params() -> Dictionary:
	return {"game": _get_game_id(), "tier": logic.tier, "width": logic.width, "height": logic.height}


func _get_crash_state() -> Dictionary:
	if not logic:
		return {"game": _get_game_id()}
	var state := _get_analytics_params()
	state.merge({"elapsed_time": elapsed_time, "hints_used": logic.hints_used,
			"is_paused": is_paused, "dead_end": logic.dead_end})
	return state


func _increment_stats() -> void:
	_stats.increment_counter(_get_game_id(), "games_started")
	_stats.increment_counter(_get_game_id(), "started_t%d" % logic.tier)


func _on_move(source: int, target: int, hinted := false) -> void:
	if _should_tick_timer() and logic.move(source, target):
		_after_action("hint_applied" if hinted else "charge_moved", {"source": source, "target": target})


func _on_undo() -> void:
	if _should_tick_timer() and logic.undo():
		_after_action("undo_applied")


func _on_redo() -> void:
	if _should_tick_timer() and logic.redo():
		_after_action("redo_applied")


func _on_reset() -> void:
	if not _should_tick_timer():
		return
	if logic.reset():
		_after_action("board_reset")
	else:
		board.clear_selection()


func _on_move_rejected() -> void:
	if _should_tick_timer():
		_sound.play_error()
		_haptic.vibrate_error()


func _on_hint() -> void:
	if not _should_tick_timer() or logic.dead_end:
		return
	if board.showing_hint:
		board.clear_selection()
		return
	logic.hints_used += 1
	board.show_hint()
	_sound.play_cue(&"hint")
	_haptic.vibrate_medium()
	_save_current_state()


func _on_play_hint() -> void:
	if board.showing_hint:
		_on_move(board.selected, board.target, true)


func _after_action(event_type: String, payload: Dictionary = {}) -> void:
	payload.merge({"elapsed_time": elapsed_time, "event_type": event_type})
	GameEvents.move_made.emit(_get_game_id(), payload)
	board.refresh(payload.get("target", -1))
	if logic.is_completed:
		_handle_win()
		return
	if event_type in ["undo_applied", "board_reset"]:
		_sound.play_erase()
		_haptic.vibrate_light()
	elif logic.dead_end:
		_sound.play_error()
		_haptic.vibrate_error()
	else:
		_sound.play_cue(&"electric")
		_haptic.vibrate_light()
	_save_current_state()


func _refresh() -> void:
	var active := _should_tick_timer()
	%SettingsButton.disabled = not logic or logic.is_completed
	%PauseButton.disabled = not logic or logic.is_completed
	%HintButton.disabled = not active or logic.dead_end
	%HintButton.text = "Hide hint" if board.showing_hint else "Hint"
	%UndoButton.disabled = not active or not logic.history.can_undo()
	%RedoButton.disabled = not active or not logic.history.can_redo()
	reset_button.disabled = not active or (logic.values == logic.initial and board.selected < 0)
	play_hint_button.disabled = not active or not board.showing_hint
	if not logic:
		return
	var goal_a := -logic.initial[0]
	var goal_b := -logic.initial[-1]
	var a := goal_a + logic.values[0]
	var b := goal_b + logic.values[-1]
	%Layout.set_progress("A  %d / %d" % [a, goal_a], a, goal_a, "B  %d / %d" % [b, goal_b])
	%BatteryB.max_value = goal_b
	%BatteryB.value = b
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif logic.is_completed:
		%Layout.set_status("Both batteries full. No charge wasted!")
	elif logic.dead_end:
		var high: int = logic.values.max()
		if high > maxi(-logic.values[0], -logic.values[-1]):
			%Layout.set_status("%d will not fit in either battery. Undo to recover." % high, "text_error")
		else:
			%Layout.set_status("No route fills both batteries exactly. Undo to recover.", "text_error")
	elif not board.notice.is_empty():
		%Layout.set_status(board.notice, "text_error")
	elif board.target >= 0:
		%Layout.set_status(board.move_text(), "text_secondary" if board.showing_hint else "")
	elif board.selected >= 0:
		%Layout.set_status("Move %d to a highlighted neighbor. Tap again to cancel." % logic.values[board.selected])
	else:
		%Layout.set_status("Drag along a wire, or tap a number and then its neighbor.")
	if active and (logic.dead_end or not board.notice.is_empty()) and not AppTheme.palette.is_custom():
		status.add_theme_color_override("font_color", AppTheme.get_color("text_error").lerp(MenuStyle.ink(), 0.28))


func _on_pause() -> void:
	if not logic or logic.is_completed:
		return
	is_paused = toggle_pause_ui(is_paused, %PauseButton, board, "charge_grid_pause_toggled")
	%Paused.visible = is_paused
	board.clear_selection()
	if is_paused:
		_save_current_state()


func _on_back() -> void:
	_async_gen.cancel()
	if logic and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(Scenes.CHARGE_GRID_MENU)


func _exit_tree() -> void:
	_async_gen.cancel()
	super._exit_tree()


func _handle_win() -> void:
	var tier := logic.tier
	var result := {"tier": tier, "width": logic.width, "height": logic.height, "hints_used": logic.hints_used}
	complete_session("win", logic.history.undo_size(), result, ChargeGridLogic.MODES[tier], elapsed_time)
	var best := record_timed_win("best_t%d" % tier, "completed_t%d" % tier,
			{"type": "completion", "tier": tier, "time": elapsed_time, "hints_used": logic.hints_used})
	_analytics.log_event("game_over", {"game": _get_game_id(), "won": true, "tier": tier,
			"elapsed_time": elapsed_time, "hints_used": logic.hints_used})
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, ChargeGridBoard.MINT, grid.size.x)
	_warm_next_puzzle(tier)
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _warm_next_puzzle(tier: int) -> void:
	var next_seed := PuzzlePrefetchCache.create_seed()
	PuzzlePrefetchCache.prefetch(
		PuzzlePrefetchCache.make_key(_get_game_id(), tier),
		next_seed,
		func(is_cancelled: Callable) -> ChargeGridLogic:
			return ChargeGridGenerator.generate(tier, next_seed, is_cancelled)
	)


func _show_win_dialog() -> void:
	var tier := logic.tier
	var body := "%s solved in %s\nHints used: %d" % [
			ChargeGridLogic.MODES[tier].capitalize(), TimeFormat.format_time(elapsed_time, true), logic.hints_used]
	show_completion_dialog("Puzzle solved!", body, Scenes.CHARGE_GRID_MENU, func() -> void:
		SceneTransition.navigate(Scenes.CHARGE_GRID_GAME, func(scene: Node) -> void:
			scene.start_new_game(tier)
		)
	)
