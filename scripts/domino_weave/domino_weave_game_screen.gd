extends GameScreen

const Logic := preload("res://scripts/domino_weave/domino_weave_logic.gd")
const BASE_BUDGET_MS := 600

var logic: DominoWeaveLogic
var is_paused := false
var _generator := AsyncPuzzleGenerator.new()
var _generation_seed := 0

@onready var board: DominoWeaveBoard = %DominoWeaveBoard
@onready var status: Label = %Status
@onready var rotate_button: Button = %RotateButton
@onready var flip_button: Button = %FirstTool
@onready var return_button: Button = %SecondTool


func _get_game_id() -> String:
	return "domino_weave"


func _get_scene_path() -> String:
	return Scenes.DOMINO_WEAVE_GAME


func _is_initialized() -> bool:
	return logic != null


func _is_completed() -> bool:
	return logic != null and logic.is_completed


func _should_tick_timer() -> bool:
	return logic != null and not is_paused and not logic.is_completed


func _apply_game_theme() -> void:
	%Layout.apply_theme()


func _on_game_screen_ready() -> void:
	board.placement_requested.connect(_on_placement)
	board.selection_changed.connect(_refresh)
	%BackButton.pressed.connect(_on_back)
	%PauseButton.pressed.connect(_on_pause)
	rotate_button.pressed.connect(board.turn)
	flip_button.pressed.connect(board.flip)
	return_button.pressed.connect(func() -> void: _on_placement(board.selected, Logic.IN_TRAY))
	%UndoButton.pressed.connect(_on_undo)
	%RedoButton.pressed.connect(_on_redo)
	%HintButton.pressed.connect(_on_hint)
	_refresh()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value, _launch_seed)


func start_new_game(count: int, preset_seed := -1) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	if count != 0 and not Logic.in_range(count, Logic.MIN_SAVED_TILES, Logic.MAX_TILES):
		push_warning("Domino Weave: unknown tray size %d, using %d" % [count, Logic.MIN_TILES])
	if not Logic.in_range(count, Logic.MIN_TILES, Logic.MAX_TILES):
		count = Logic.MIN_TILES
	logic = null
	_refresh()

	if preset_seed < 0:
		var cached := PuzzlePrefetchCache.take(PuzzlePrefetchCache.make_key(_get_game_id(), count))
		if not cached.is_empty() and cached.get("result") is Dictionary:
			var data := cached["result"] as Dictionary
			if data.get("model") is DominoWeaveLogic:
				if not data.has("seed"):
					data = {"model": data["model"], "seed": int(cached["seed"])}
				_on_generated(data)
				return
		if PuzzlePrefetchCache.is_generating():
			PuzzlePrefetchCache.cancel()

	var first_seed := preset_seed if preset_seed >= 0 else PuzzlePrefetchCache.create_seed()
	_generator.animate_label(self, status, "Weaving tiles")
	_generator.start(_build.bind(count, first_seed, 1 if _practice_code else 3), _on_generated)


static func _build(cancelled: Callable, count: int, first_seed: int, attempts := 3) -> Dictionary:
	# Candidate placements grow with both the tray and the number of board edges.
	var budget := BASE_BUDGET_MS * count * count / (Logic.MIN_TILES * Logic.MIN_TILES)
	for retry in attempts:
		if cancelled.call():
			break
		var deadline := Time.get_ticks_msec() + budget
		var stop := func() -> bool: return cancelled.call() or Time.get_ticks_msec() >= deadline
		var result := DominoWeaveGenerator.new().generate(count, first_seed + retry, stop)
		if result != null:
			return {"model": result, "seed": first_seed + retry}
	return {}


func _on_generated(result: Dictionary) -> void:
	if result.is_empty():
		%Layout.set_status("Could not build a puzzle. Go back and try again.", "text_error")
		return
	logic = result.model
	_generation_seed = result.seed
	begin_session({}, _generation_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	logic = Logic.from_save(data)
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
	# Zero is a valid generation seed but requests a fresh seed in GameScreen.
	if saved_data.is_empty():
		random_seed = _generation_seed
	board.setup(logic)


func _get_initial_state() -> Dictionary:
	return logic.board_state()


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _get_analytics_params() -> Dictionary:
	return {"game": _get_game_id(), "size": logic.pieces.size()}


func _get_crash_state() -> Dictionary:
	if not logic:
		return {"game": _get_game_id()}
	return {"game": _get_game_id(), "size": logic.pieces.size(), "placed": logic.placed_count,
			"elapsed_time": elapsed_time, "hints_used": logic.hints_used, "is_paused": is_paused}


func _increment_stats() -> void:
	_stats.increment_counter(_get_game_id(), "games_started")
	_stats.increment_counter(_get_game_id(), "started_s%d" % logic.pieces.size())


func _on_placement(slot: int, pair: Vector2i) -> void:
	if _should_tick_timer():
		_after_move(logic.move(slot, pair), "tile_moved")


func _on_undo() -> void:
	if _should_tick_timer():
		_after_move(logic.undo(), "undo_applied")


func _on_redo() -> void:
	if _should_tick_timer():
		_after_move(logic.redo(), "redo_applied")


func _on_hint() -> void:
	if _should_tick_timer():
		_after_move(logic.use_hint(), "hint_applied")


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if _has_no_modifiers(key) and _effective_keycode(key) == KEY_R:
			if _can_handle_shortcuts() and not _is_shortcut_paused() and _trigger_shortcut_button("%RotateButton"):
				_mark_input_handled()
				return
	super._unhandled_key_input(event)


func _after_move(slot: int, event_type: String) -> void:
	if slot < 0:
		return
	var pair := logic.placements[slot]
	_emit_move({"elapsed_time": elapsed_time,
			"event_type": event_type, "slot": slot, "first": pair.x, "second": pair.y})
	var hinted := event_type == "hint_applied"
	var selected := slot if not logic.is_completed and (pair != Logic.IN_TRAY or hinted) else -1
	board.select_tile(selected, logic.hint_cell if hinted else -1)
	if logic.is_completed:
		_handle_win()
		return
	if hinted:
		%Layout.set_status(logic.hint_text, "text_secondary")
		_sound.play_cue(&"hint")
		_haptic.vibrate_medium()
	elif logic.has_conflict:
		_sound.play_error()
		_haptic.vibrate_error()
	elif pair == Logic.IN_TRAY:
		_sound.play_erase()
		_haptic.vibrate_light()
	else:
		_sound.play_place()
		_haptic.vibrate_light()
	_save_current_state()


func _refresh() -> void:
	var active := _should_tick_timer()
	var slot := board.selected
	%SettingsButton.disabled = not logic or logic.is_completed
	%PauseButton.disabled = not logic or logic.is_completed
	%HintButton.disabled = not active
	%UndoButton.disabled = not active or not logic.history.can_undo()
	%RedoButton.disabled = not active or not logic.history.can_redo()
	var placed := active and slot >= 0 and logic.placements[slot] != Logic.IN_TRAY
	rotate_button.disabled = not active or not board.can_turn()
	flip_button.disabled = not active or slot < 0 or logic.pieces[slot].x == logic.pieces[slot].y
	return_button.disabled = not placed
	if not logic:
		return
	%Layout.set_progress("Tiles  %d / %d" % [logic.placed_count, logic.pieces.size()],
			logic.placed_count, logic.pieces.size(), "Clues  %d / %d" % [logic.matched_count, logic.clue_count])
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif logic.is_completed:
		%Layout.set_status("Every clue matched!")
	elif board.is_dragging_tile():
		var message := "Find two open squares." if board.preview_pair == Logic.IN_TRAY else "Release to place."
		if not DisplayServer.is_touchscreen_available():
			message += " Right-click or R to rotate."
		%Layout.set_status(message)
	elif board.blocked_cell >= 0:
		%Layout.set_status("No room here. Rotate or try another spot.", "text_error")
	elif slot >= 0 and not placed:
		var axis := "Vertical" if board.vertical else "Horizontal"
		%Layout.set_status("%s. Tap to place. Tap the tile to rotate." % axis)
	elif logic.has_conflict:
		%Layout.set_status("Check the clues marked !  Flip or move a tile.", "text_error")
	elif slot >= 0:
		%Layout.set_status("Drag to move. Flip swaps the ends.")
	else:
		%Layout.set_status("Drag a tile onto the board, or tap to select it.")


func _on_pause() -> void:
	if not logic or logic.is_completed:
		return
	is_paused = toggle_pause_ui(is_paused, %PauseButton, board, "domino_weave_pause_toggled")
	%Paused.visible = is_paused
	board.select_tile()
	if is_paused:
		_save_current_state()


func _on_back() -> void:
	_generator.cancel()
	if logic and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(Scenes.DOMINO_WEAVE_MENU)


func _exit_tree() -> void:
	_generator.cancel()
	super._exit_tree()


func _handle_win() -> void:
	var n := logic.pieces.size()
	var result := {"size": n, "hints_used": logic.hints_used}
	complete_session("win", logic.history.undo_size(), result, str(n), elapsed_time)
	var best := record_timed_win("best_s%d" % n, "completed_s%d" % n,
			{"type": "completion", "size": n, "time": elapsed_time, "hints_used": logic.hints_used})
	_log_game_over({"game": _get_game_id(), "won": true, "size": n,
			"elapsed_time": elapsed_time, "hints_used": logic.hints_used})
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, DominoWeaveBoard.MINT, grid.size.x)
	_warm_next_puzzle(n)
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _warm_next_puzzle(count: int) -> void:
	if not Logic.in_range(count, Logic.MIN_TILES, Logic.MAX_TILES):
		count = Logic.MIN_TILES
	var next_seed := PuzzlePrefetchCache.create_seed()
	PuzzlePrefetchCache.prefetch(
		PuzzlePrefetchCache.make_key(_get_game_id(), count),
		next_seed,
		_build.bind(count, next_seed)
	)


func _show_win_dialog() -> void:
	var n := logic.pieces.size()
	var body := "%d tiles solved in %s\nHints used: %d" % [
		n, TimeFormat.format_time(elapsed_time, true), logic.hints_used,
	]
	show_completion_dialog("Puzzle solved!", body, Scenes.DOMINO_WEAVE_MENU, func() -> void:
		SceneTransition.navigate(Scenes.DOMINO_WEAVE_GAME, func(scene: Node) -> void:
			scene.start_new_game(n)
		)
	)
