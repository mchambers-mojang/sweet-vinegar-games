extends GameScreen

const CONFIG := preload("res://assets/menu/parcel_post_menu.tres")

var logic: ParcelPostLogic
var is_paused := false
var _generation_seed := 0
var _generator := AsyncPuzzleGenerator.new()
var _generator_version := ParcelPostGenerator.GENERATOR_VERSION
var _notice := ""

@onready var board: ParcelPostBoard = %ParcelPostBoard


func _get_game_id() -> String:
	return "parcel_post"


func _get_scene_path() -> String:
	return Scenes.PARCEL_POST_GAME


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
	_refresh()


func _on_game_screen_ready() -> void:
	board.bind_bag(%ProgressDetail)
	board.drive_requested.connect(_on_drive)
	board.backtrack_requested.connect(_on_undo)
	%BackButton.pressed.connect(_on_back)
	%PauseButton.pressed.connect(_on_pause)
	%HintButton.pressed.connect(_on_hint)
	%UndoButton.pressed.connect(_on_undo)
	%RedoButton.pressed.connect(_on_redo)
	%RestartButton.pressed.connect(_on_restart)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and _has_no_modifiers(event) \
			and _should_tick_timer() and _can_handle_shortcuts():
		var code := _effective_keycode(event)
		if code in [KEY_BACKSPACE, KEY_Z]:
			_on_undo()
		elif code == KEY_Y:
			_on_redo()
		elif not board.drive_key(code):
			super(event)
			return
		_mark_input_handled()
		return
	super(event)


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value, _launch_seed)


func start_new_game(tier: int, preset_seed := -1) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	_generator_version = _practice_code.generator_version if _practice_code else ParcelPostGenerator.GENERATOR_VERSION
	if preset_seed == 0 or tier != ParcelPostGenerator.CHALLENGE or _generator_version == 1:
		_generator_version = 1
		var puzzle_seed := preset_seed if preset_seed >= 0 else PuzzlePrefetchCache.create_seed()
		_on_generated(ParcelPostGenerator.generate(tier, puzzle_seed, true), puzzle_seed)
		return
	logic = null
	board.setup(null)
	_refresh()
	_generator.animate_label(self, %Status, "Planning route")
	_generator.start_puzzle(PuzzlePrefetchCache.make_key(_get_game_id(), tier), preset_seed,
		func(cancelled: Callable, puzzle_seed: int) -> ParcelPostLogic:
			return ParcelPostGenerator.generate(tier, puzzle_seed, false, cancelled),
		_on_generated,
		func(model: Variant) -> bool: return model is ParcelPostLogic and model.tier == tier
	)


func _on_generated(model: ParcelPostLogic, puzzle_seed: int) -> void:
	logic = model
	if not logic:
		board.setup(null)
		_refresh()
		%Layout.set_status("Could not build this map. Return to the menu.", "text_error")
		return
	_generation_seed = puzzle_seed
	begin_session({}, _generation_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	_generator_version = data.get("generator_version", 1)
	logic = ParcelPostLogic.from_state(data)
	if not logic:
		board.setup(null)
		_refresh()
		%Layout.set_status("Could not load this route. Start a new puzzle.", "text_error")
		return
	begin_session(data)


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _serialize_state() -> Dictionary:
	var data := _get_initial_state()
	data.merge({"random_seed": random_seed, "elapsed_time": elapsed_time, "replay_id": replay_id})
	return data


func _setup_game(saved_data: Dictionary) -> void:
	if saved_data.is_empty():
		random_seed = _generation_seed # Zero is an authored map, not a request for a new seed.
	is_paused = false
	%Paused.hide()
	%PauseButton.text = "Pause"
	%Title.text = "Parcel Post  ·  " + DeductionPuzzle.mode_name(CONFIG.tier_modes, logic.tier)
	_notice = ""
	board.show()
	board.setup(logic)
	_refresh()


func _get_initial_state() -> Dictionary:
	var data := logic.serialize()
	data["generator_version"] = _generator_version
	return data


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _get_analytics_params() -> Dictionary:
	return {"game": "parcel_post", "tier": _get_difficulty()}


func _get_crash_state() -> Dictionary:
	var data := _get_analytics_params()
	if logic:
		data.merge({"elapsed_time": elapsed_time, "hints_used": logic.hints_used, "is_paused": is_paused,
				"streets": logic.path.size() - 1, "delivered": logic.delivered.length()})
	return data


func _increment_stats() -> void:
	_stats.increment_counter("parcel_post", "games_started")
	_stats.increment_counter("parcel_post", "started_t%d" % logic.tier)


func _on_drive(index: int) -> void:
	if not _should_tick_timer():
		return
	var previous := logic.bag.length()
	if not logic.drive(index):
		board.hint = -1
		board.blocked = index
		_notice = logic.obstacle(index)
		_refresh()
		_sound.play_error()
		_haptic.vibrate_error()
		return
	var item := logic.stops[index]
	_notice = ""
	if logic.bag.length() > previous:
		_notice = "Picked up %s. " % item + ("Bag full." if previous else "One space left.")
	elif logic.bag.length() < previous:
		_notice = "Delivered %s. You can revisit this house." % item.to_upper()
	elif item != "." and not logic.served(index):
		_notice = "House %s. Come back with its box." % item.to_upper()
	_after_move("parcel_drive", {"index": index}, logic.bag.length() - previous)


func _on_undo() -> void:
	if _should_tick_timer() and logic.undo():
		_notice = ""
		_after_move("undo_applied")


func _on_redo() -> void:
	if _should_tick_timer() and logic.redo():
		_notice = ""
		_after_move("redo_applied")


func _on_restart() -> void:
	if _should_tick_timer() and logic.restart():
		_notice = "Back at the start. Undo restores your previous route."
		_after_move("board_reset")


func _after_move(event: String, payload := {}, change := 0) -> void:
	payload.merge({"event_type": event, "elapsed_time": elapsed_time})
	_emit_move(payload)
	board.hint = -1
	board.blocked = -1
	_refresh()
	if logic.is_completed:
		_handle_win()
		return
	if event in ["undo_applied", "board_reset"]:
		_sound.play_erase()
	elif logic.stranded():
		_sound.play_error()
	elif change > 0:
		_sound.play_cue(&"pop")
	elif change < 0:
		_sound.play_unit_complete()
	else:
		_sound.play_cue(&"wood")
	_haptic.vibrate_light()
	_save_current_state()


func _on_hint() -> void:
	if not _should_tick_timer():
		return
	board.blocked = -1
	_notice = ""
	if board.hint >= 0:
		board.hint = -1
		_refresh()
		return
	var next := logic.hint()
	if next < 0:
		board.hint = logic.path[next - 1]
		_notice = "Undo %d %s to return to the rings. Try another fork." % [
				-next, "street" if next == -1 else "streets"]
	else:
		board.hint = next
		_notice = "Go %s to row %d, column %d." % [
				board.direction(next), next / logic.size + 1, next % logic.size + 1]
	logic.hints_used += 1
	_sound.play_cue(&"hint")
	_haptic.vibrate_medium()
	_refresh()
	_save_current_state()


func _refresh() -> void:
	var active := _should_tick_timer()
	%PauseButton.disabled = not logic or logic.is_completed
	%SettingsButton.disabled = not logic or logic.is_completed
	%HintButton.disabled = not active
	%Layout.set_hint_preview(board.hint >= 0)
	%UndoButton.disabled = not active or not logic.history.can_undo()
	%RedoButton.disabled = not active or not logic.history.can_redo()
	%RestartButton.disabled = not active or logic.path.size() == 1
	if not logic:
		return
	board.refresh()
	var done := logic.delivered.length()
	%Layout.set_progress("Delivered  %d / %d" % [done, logic.total], done, logic.total, "Bag")
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif logic.is_completed:
		%Layout.set_status("Every parcel delivered. The van is empty!")
	elif board.hint >= 0:
		%Layout.set_status(_notice, "text_secondary")
	elif board.blocked >= 0:
		%Layout.set_status(_notice, "text_error")
	elif logic.stranded():
		%Layout.set_status("No usable streets. Undo to try another route.", "text_error")
	elif not _notice.is_empty():
		%Layout.set_status(_notice)
	elif logic.path.size() == 1:
		var intro := "Match boxes to houses."
		if random_seed == 0:
			intro = ParcelPostGenerator.EXAMPLES[logic.tier].name + "."
		%Layout.set_status(intro + " Tap a stop or drag from the van.")
	elif logic.bag.length() == 2:
		%Layout.set_status("Bag full. Visit a matching house before picking up another box.")
	else:
		%Layout.set_status("You can revisit a junction, but each street is single-use.")


func _on_pause() -> void:
	if not logic or logic.is_completed:
		return
	is_paused = toggle_pause_ui(is_paused, %PauseButton, board, "parcel_post_pause_toggled")
	%Paused.visible = is_paused
	_refresh()
	if is_paused:
		_save_current_state()


func _on_back() -> void:
	_generator.cancel()
	if logic and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(Scenes.PARCEL_POST_MENU)


func _exit_tree() -> void:
	_generator.cancel()
	super._exit_tree()


func _handle_win() -> void:
	var tier := logic.tier
	var result := {"tier": tier, "streets": logic.path.size() - 1, "hints_used": logic.hints_used}
	complete_session("win", logic.total, result, CONFIG.tier_modes[tier], elapsed_time)
	var extra: Array[String] = []
	if logic.hints_used == 0:
		extra.append("unassisted_wins")
	var best := record_timed_win("best_t%d" % tier, "completed_t%d" % tier,
			result.merged({"type": "completion", "time": elapsed_time}), extra)
	_log_game_over(result.merged({"game": "parcel_post", "won": true, "elapsed_time": elapsed_time}))
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, ParcelPostBoard.GOLD, grid.size.x)
	if not _practice_code:
		var spec := ParcelPostGenerator.prefetch_spec()
		PuzzlePrefetchCache.prefetch(spec.key, spec.seed, spec.work)
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _show_win_dialog() -> void:
	var tier := logic.tier
	var body := "%s in %s\n%d streets, no repeats. Hints used: %d" % [
			DeductionPuzzle.mode_name(CONFIG.tier_modes, tier), TimeFormat.format_time(elapsed_time, true),
			logic.path.size() - 1, logic.hints_used]
	show_completion_dialog("All parcels delivered!", body, Scenes.PARCEL_POST_MENU, func() -> void:
		SceneTransition.navigate(Scenes.PARCEL_POST_GAME, func(scene: Node) -> void:
			scene.start_new_game(CONFIG.next_playable_tier(tier))
		)
	)
