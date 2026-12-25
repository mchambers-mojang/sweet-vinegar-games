extends GameScreen

## Eclipse Grid game screen.
##
## Runs a background Thread for puzzle generation (EclipseGridGenerator can be
## slow for size 10).  Cancellation is polled at each generation checkpoint so
## teardown always joins promptly.

const SIZE_LABELS: Dictionary = {4: "Easy 4×4", 6: "Medium 6×6", 8: "Hard 8×8", 10: "Expert 10×10"}

# Game state
var grid_size: int = 4
var logic: EclipseGridLogic = EclipseGridLogic.new()
var is_paused: bool = false

# Background generation
var _async_gen: AsyncPuzzleGenerator = AsyncPuzzleGenerator.new()
var _pending_data: Dictionary = {}
var _pending_seed: int = -1

# Node references
@onready var board: EclipseGridBoard = %EclipseGridBoard
@onready var status: Label = %Status
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var hint_button: Button = %HintButton
@onready var assist_button: Button = %AssistButton
@onready var pause_button: Button = %PauseButton
@onready var back_button: Button = %BackButton
@onready var settings_button: Button = %SettingsButton


# ---------------------------------------------------------------------------
# GameScreen virtual overrides
# ---------------------------------------------------------------------------

func _get_game_id() -> String:
	return "eclipse_grid"


func _get_scene_path() -> String:
	return Scenes.ECLIPSE_GRID_GAME


func _is_initialized() -> bool:
	return logic.size > 0


func _is_completed() -> bool:
	return logic.is_completed


func _serialize_state() -> Dictionary:
	var data: Dictionary = logic.serialize()
	data["elapsed_time"] = elapsed_time
	data["replay_id"] = replay_id
	return data


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _get_crash_state() -> Dictionary:
	return {
		"game": "eclipse_grid",
		"size": grid_size,
		"elapsed_time": elapsed_time,
		"is_completed": logic.is_completed,
		"is_paused": is_paused,
		"hints_used": logic.hints_used,
	}


func _apply_game_theme() -> void:
	%Layout.apply_theme()


func _on_game_screen_ready() -> void:
	board.cell_tapped.connect(_on_cell_tapped)
	undo_button.pressed.connect(_on_undo)
	redo_button.pressed.connect(_on_redo)
	hint_button.pressed.connect(_on_hint)
	assist_button.pressed.connect(_on_assist_toggle)
	pause_button.pressed.connect(_on_pause)
	back_button.pressed.connect(_on_back)
	_update_button_states()


func _should_tick_timer() -> bool:
	return not logic.is_completed and not is_paused


func _get_start_crash_params() -> Dictionary:
	return {"size": grid_size}


func _get_resume_crash_params(saved_data: Dictionary) -> Dictionary:
	return {"size": saved_data.get("size", 4)}


func _get_initial_state() -> Dictionary:
	return {
		"size": grid_size,
		"givens": logic.serialize().get("givens", []),
		"h_relations": logic.serialize().get("h_relations", {}),
		"v_relations": logic.serialize().get("v_relations", {}),
	}


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _setup_game(saved_data: Dictionary) -> void:
	if saved_data.is_empty():
		if _pending_seed >= 0:
			random_seed = _pending_seed
			_pending_seed = -1
		logic.init_new_game(grid_size, random_seed, _pending_data)
		_pending_data = {}
	else:
		logic.init_from_save(saved_data)
	grid_size = logic.size
	random_seed = logic.random_seed
	board.setup(logic.size, logic.givens, logic.cells, logic.h_relations, logic.v_relations)
	_refresh_board()
	%Title.text = "Eclipse Grid  ·  %d×%d" % [grid_size, grid_size]
	_update_button_states()


func _increment_stats() -> void:
	_stats.increment_counter("eclipse_grid", "games_started")
	_stats.increment_counter("eclipse_grid", "started_s%d" % grid_size)


func _get_analytics_params() -> Dictionary:
	return {"game": "eclipse_grid", "size": grid_size}


func _exit_tree() -> void:
	_cancel_generation()
	super._exit_tree()


# ---------------------------------------------------------------------------
# Launch / Resume
# ---------------------------------------------------------------------------

func launch(params: LaunchParams) -> void:
	launch_new_game(params.option_value)


func launch_new_game(sz_param: int, forced_seed: int = -1) -> void:
	grid_size = sz_param
	if grid_size not in [4, 6, 8, 10]:
		grid_size = 4
	# Suppress the deferred _try_auto_resume() that fires after _ready().
	# Without this, an existing save can resume while generation runs in the
	# background and then be overwritten when begin_session() is called from
	# _on_generation_complete().
	_suppress_auto_resume = true
	_async_gen.cancel()
	logic = EclipseGridLogic.new()
	_pending_data = {}
	_update_button_states()

	if forced_seed < 0:
		var cached := PuzzlePrefetchCache.take(PuzzlePrefetchCache.make_key(_get_game_id(), grid_size))
		if not cached.is_empty() and cached.get("result") is Dictionary:
			var data := cached["result"] as Dictionary
			if data.has("givens"):
				if settings_button:
					settings_button.disabled = false
				var cached_seed := int(cached["seed"])
				_pending_data = data
				_pending_seed = cached_seed
				begin_session({}, cached_seed)
				return
		if PuzzlePrefetchCache.is_generating():
			PuzzlePrefetchCache.cancel()

	if settings_button:
		settings_button.disabled = true
	_async_gen.animate_label(self, status, "Generating")
	var sz := grid_size
	var gen_seed := forced_seed if forced_seed >= 0 else PuzzlePrefetchCache.create_seed()
	_async_gen.start(
		func(is_cancelled: Callable) -> Dictionary:
			return _generate_puzzle(sz, gen_seed, is_cancelled),
		func(result: Variant) -> void:
			_on_generation_complete(result if result is Dictionary else {}, gen_seed)
	)


func start_new_game(sz: int) -> void:
	grid_size = sz
	begin_session()


func resume_game(data: Dictionary) -> void:
	grid_size = int(data.get("size", 4))
	begin_session(data)


# ---------------------------------------------------------------------------
# Background generation
# ---------------------------------------------------------------------------

func _generate_puzzle(sz: int, gen_seed: int, is_cancelled: Callable) -> Dictionary:
	return EclipseGridGenerator.generate(sz, gen_seed, is_cancelled)


func _on_generation_complete(result: Dictionary, gen_seed: int) -> void:
	if _async_gen.is_cancelled():
		return
	if settings_button:
		settings_button.disabled = false
	if result.is_empty() or not result.has("givens"):
		push_error("EclipseGridGameScreen: generation failed")
		%Layout.set_status("Couldn't build a puzzle. Go back and try again.", "text_error")
		_suppress_auto_resume = true
		return
	_pending_data = result
	_pending_seed = gen_seed
	begin_session({}, gen_seed)


func _cancel_generation() -> void:
	_async_gen.cancel()
	if settings_button:
		settings_button.disabled = false


# ---------------------------------------------------------------------------
# Input handlers
# ---------------------------------------------------------------------------

func _on_cell_tapped(index: int) -> void:
	if logic.is_completed or is_paused:
		return
	var result: EclipseGridLogic.SetGlyphResult = logic.cycle_cell(index)
	if result.new_value == result.old_value and not result.rejected:
		return
	if result.rejected:
		# Strict mode feedback
		_sound.play_error()
		_haptic.vibrate_light()
		return
	start_timer()
	_recorder.record_input(elapsed_time, "glyph_changed", {
		"index": index,
		"old_value": result.old_value,
		"new_value": result.new_value,
	})
	_refresh_board()
	if result.new_value == EclipseGridLogic.EMPTY:
		_sound.play_erase()
		_haptic.vibrate_light()
	elif logic.assistance_mode == EclipseGridLogic.ASSIST_FREE and index in board.error_cells:
		_sound.play_error()
		_haptic.vibrate_error()
	else:
		_sound.play_place()
		_haptic.vibrate_light()
	_update_button_states()
	if result.game_won:
		_handle_win()
	_save_current_state()


func _on_undo() -> void:
	if logic.is_completed:
		return
	var result: EclipseGridLogic.UndoRedoResult = logic.undo()
	if result.index < 0:
		return
	_sound.play_erase()
	_recorder.record_input(elapsed_time, "glyph_changed", {
		"index": result.index,
		"old_value": result.old_value,
		"new_value": result.new_value,
	})
	_refresh_board()
	_update_button_states()
	_save_current_state()


func _on_redo() -> void:
	if logic.is_completed:
		return
	var result: EclipseGridLogic.UndoRedoResult = logic.redo()
	if result.index < 0:
		return
	_sound.play_place()
	_recorder.record_input(elapsed_time, "glyph_changed", {
		"index": result.index,
		"old_value": result.old_value,
		"new_value": result.new_value,
	})
	_refresh_board()
	_update_button_states()
	_save_current_state()


func _on_hint() -> void:
	if logic.is_completed:
		return
	var result: EclipseGridLogic.HintResult = logic.use_hint()
	if not result.had_step:
		return
	start_timer()
	_sound.play_cue(&"hint")
	_crash.register_user_action("eclipse_grid_hint_used")
	_recorder.record_input(elapsed_time, "hint_applied", {"index": result.index, "value": result.value})
	_refresh_board()
	_haptic.vibrate_medium()
	_update_button_states()
	if result.game_won:
		_handle_win()
	_save_current_state()


func _on_assist_toggle() -> void:
	logic.assistance_mode = (logic.assistance_mode + 1) % 3
	_refresh_board()
	_update_button_states()
	_save_current_state()


func _on_pause() -> void:
	is_paused = toggle_pause_ui(is_paused, pause_button, board)
	%Paused.visible = is_paused
	_update_button_states()


func _on_back() -> void:
	_cancel_generation()
	if _is_initialized() and not logic.is_completed:
		_stats.set_counter("general", "current_win_streak", 0)
	if _is_initialized():
		_save_current_state()
	SceneTransition.navigate(Scenes.ECLIPSE_GRID_MENU)


# ---------------------------------------------------------------------------
# Win handling
# ---------------------------------------------------------------------------

func _handle_win() -> void:
	_recorder.record_input(elapsed_time, "game_completed", {"size": grid_size})
	var lb_mode := str(grid_size) if grid_size in [4, 6, 8, 10] else ""
	complete_session("win", logic.hints_used, {
		"size": grid_size,
		"hints_used": logic.hints_used,
	}, lb_mode, elapsed_time)
	var is_new_best := record_timed_win(
		"best_s%d" % grid_size,
		"completed_s%d" % grid_size,
		{"type": "completion", "size": grid_size, "time": elapsed_time}
	)
	_analytics.log_event("game_over", {
		"game": "eclipse_grid",
		"won": true,
		"size": grid_size,
		"elapsed_time": elapsed_time,
		"hints_used": logic.hints_used,
	})
	var cs := board._get_cell_size()
	var orig := board._get_grid_origin()
	var center := orig + Vector2(cs * grid_size * 0.5, cs * grid_size * 0.5)
	play_board_win_celebration(board, center, is_new_best, Color(0.0, 2.0, 1.5), cs * 6.0, false)
	_warm_next_puzzle()
	var t := get_tree().create_timer(0.5)
	t.timeout.connect(_show_win_dialog)


func _warm_next_puzzle() -> void:
	var sz := grid_size
	var next_seed := PuzzlePrefetchCache.create_seed()
	PuzzlePrefetchCache.prefetch(
		PuzzlePrefetchCache.make_key(_get_game_id(), sz),
		next_seed,
		func(is_cancelled: Callable) -> Dictionary:
			return EclipseGridGenerator.generate(sz, next_seed, is_cancelled)
	)


func _show_win_dialog() -> void:
	var body_text := "You solved the %s puzzle\nin %s!" % [
		SIZE_LABELS.get(grid_size, ""), TimeFormat.format_time(elapsed_time, true)]
	if logic.hints_used > 0:
		body_text += "\nHints used: %d" % logic.hints_used
	show_completion_dialog("Puzzle Solved!", body_text, Scenes.ECLIPSE_GRID_MENU, _restart_same_game)


func _restart_same_game() -> void:
	var sz := grid_size
	SceneTransition.navigate(Scenes.ECLIPSE_GRID_GAME, func(scene: Node) -> void:
		var p := LaunchParams.new()
		p.option_value = sz
		scene.launch(p)
	)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _refresh_board() -> void:
	if grid_size <= 0 or logic.size == 0:
		return
	board.update_cells(logic.cells)
	if logic.assistance_mode == EclipseGridLogic.ASSIST_FREE:
		board.update_errors(logic.get_error_cells())
		board.update_error_relations(logic.get_broken_relations())
	else:
		board.update_errors([])
		board.update_error_relations([])


func _update_button_states() -> void:
	if pause_button == null:
		return
	var active := _is_initialized() and _should_tick_timer()
	pause_button.disabled = not _is_initialized() or logic.is_completed
	undo_button.disabled = not active or not logic.can_undo()
	redo_button.disabled = not active or not logic.can_redo()
	hint_button.disabled = not active
	assist_button.disabled = not active
	var assist_labels := ["Assist: Off", "Assist: Free", "Assist: Strict"]
	assist_button.text = assist_labels[logic.assistance_mode]
	if not _is_initialized():
		return
	var total := logic.cells.size()
	var filled := total - logic.cells.count(EclipseGridLogic.EMPTY)
	%Layout.set_progress("%d / %d filled" % [filled, total], filled, total,
			SIZE_LABELS[grid_size].get_slice(" ", 0))
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif not board.error_cells.is_empty():
		%Layout.set_status("Check the outlined squares and their neighbors.", "text_error")
	else:
		%Layout.set_status("Tap for sun, moon, or blank. Rings mark fixed clues.")
