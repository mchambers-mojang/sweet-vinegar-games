extends GameScreen

var logic: NonogramsLogic
var is_paused: bool = false
var _generator := AsyncPuzzleGenerator.new()
var _generation_seed: int = 0
var _size: int = 5
# Only a gallery launch or Resume has a return position. Zero is the top row.
var _gallery_scroll := -1

# Active drag-paint stroke state
var _stroke_active: bool = false
var _stroke_target: int = NonogramsLogic.EMPTY
var _stroke_allowed: Array[int] = []

@onready var board: NonogramsBoard = %NonogramsBoard
@onready var pause_button: Button = %PauseButton
@onready var fill_button: Button = %FirstTool
@onready var mark_button: Button = %SecondTool
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var hint_button: Button = %HintButton
@onready var continue_button: Button = %ContinueButton
@onready var status: Label = %Status


func _get_game_id() -> String:
	return "nonograms"


func _get_scene_path() -> String:
	return Scenes.NONOGRAMS_GAME


func _is_initialized() -> bool:
	return logic != null and logic.size > 0


func _is_completed() -> bool:
	return logic != null and logic.is_completed


func _should_tick_timer() -> bool:
	return _is_initialized() and not is_paused and not logic.is_completed


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	MenuStyle.primary(continue_button, MenuStyle.accent())


func _on_game_screen_ready() -> void:
	board.stroke_started.connect(_on_stroke_started)
	board.stroke_continued.connect(_on_stroke_continued)
	board.stroke_retracted.connect(_on_stroke_retracted)
	board.stroke_ended.connect(_on_stroke_ended)
	%BackButton.pressed.connect(_on_back)
	pause_button.pressed.connect(_on_pause)
	fill_button.pressed.connect(_refresh_controls)
	mark_button.pressed.connect(_refresh_controls)
	undo_button.pressed.connect(_on_undo)
	redo_button.pressed.connect(_on_redo)
	hint_button.pressed.connect(_on_hint)
	continue_button.pressed.connect(_show_win_dialog)
	_refresh_controls()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value, _launch_seed)


func start_new_game(grid_size: int, forced_seed: int = -1, gallery_scroll := -1) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	_stroke_active = false
	_gallery_scroll = gallery_scroll
	var n := grid_size if grid_size in NonogramsLogic.SIZES else 5
	_size = n
	logic = null
	_refresh_controls()
	if forced_seed < 0:
		var cached := PuzzlePrefetchCache.take(PuzzlePrefetchCache.make_key(_get_game_id(), n))
		if not cached.is_empty() and cached.get("result") is Dictionary:
			var cached_puzzle: Dictionary = cached["result"]
			if not cached_puzzle.is_empty() and int(cached_puzzle.get("size", 0)) == n:
				_generation_seed = int(cached["seed"])
				_on_generated(cached_puzzle)
				return
		if PuzzlePrefetchCache.is_generating():
			PuzzlePrefetchCache.cancel()
	_generation_seed = forced_seed if forced_seed >= 0 else _next_seed(n)
	var puzzle_seed := _generation_seed
	var legacy := _practice_code != null and _practice_code.rules == 0
	_generator.animate_label(self, status)
	_generator.start(
		func(cancelled: Callable) -> Dictionary:
			if legacy:
				return NonogramsGenerator.generate_legacy(n, puzzle_seed, cancelled)
			return NonogramsGenerator.generate(n, puzzle_seed, cancelled),
		_on_generated
	)


func _on_generated(puzzle: Dictionary) -> void:
	if puzzle.is_empty():
		%Layout.set_status("Could not build this puzzle. Return to the menu to try again.", "text_error")
		return
	logic = NonogramsLogic.from_puzzle(puzzle)
	begin_session({}, _generation_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	_stroke_active = false
	logic = NonogramsLogic.from_save(data)
	if logic != null:
		_size = logic.size
		var scroll: Variant = data.get("gallery_scroll", -1)
		_gallery_scroll = scroll if logic.picture and scroll is int else -1
		begin_session(data)


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _serialize_state() -> Dictionary:
	var data := logic.serialize()
	data["random_seed"] = random_seed
	data["elapsed_time"] = elapsed_time
	data["replay_id"] = replay_id
	if _gallery_scroll >= 0:
		data["gallery_scroll"] = _gallery_scroll
	return data


func _setup_game(saved_data: Dictionary) -> void:
	# Zero is a valid puzzle seed but means "choose a seed" to GameScreen.
	if saved_data.is_empty():
		random_seed = _generation_seed
	var n := logic.size
	_size = n
	%Title.text = "Nonograms  ·  %d×%d" % [n, n]
	board.setup(logic)
	_refresh_controls()


func _get_initial_state() -> Dictionary:
	return logic.board_state(false)


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _get_analytics_params() -> Dictionary:
	return {"game": "nonograms", "size": _size}


func _get_crash_state() -> Dictionary:
	if not _is_initialized():
		return {"game": "nonograms"}
	return {
		"game": "nonograms",
		"size": logic.size,
		"elapsed_time": elapsed_time,
		"filled": logic.filled_count,
		"target": logic.target_filled_count,
		"hints_used": logic.hints_used,
		"is_paused": is_paused,
	}


func _increment_stats() -> void:
	_stats.increment_counter("nonograms", "games_started")
	_stats.increment_counter("nonograms", "started_s%d" % logic.size)


# ---------------------------------------------------------------------------
# Drag-paint strokes, undo/redo, hints
# ---------------------------------------------------------------------------

func _on_stroke_started(index: int, right_click: bool) -> void:
	if not _should_tick_timer() or not logic.can_edit(index):
		board.cancel_drag()
		return
	var use_mark := right_click or mark_button.button_pressed
	var cur := logic.cells[index]
	_stroke_allowed.clear()
	if use_mark:
		if cur == NonogramsLogic.MARKED_X:
			_stroke_target = NonogramsLogic.EMPTY
			_stroke_allowed = [NonogramsLogic.MARKED_X]
		elif cur == NonogramsLogic.EMPTY:
			_stroke_target = NonogramsLogic.MARKED_X
			_stroke_allowed = [NonogramsLogic.EMPTY]
		else:
			_stroke_target = NonogramsLogic.MARKED_X
			_stroke_allowed = [NonogramsLogic.FILLED, NonogramsLogic.EMPTY]
	else:
		if cur == NonogramsLogic.FILLED:
			_stroke_target = NonogramsLogic.EMPTY
			_stroke_allowed = [NonogramsLogic.FILLED]
		elif cur == NonogramsLogic.EMPTY:
			_stroke_target = NonogramsLogic.FILLED
			_stroke_allowed = [NonogramsLogic.EMPTY]
		else:
			_stroke_target = NonogramsLogic.FILLED
			_stroke_allowed = [NonogramsLogic.MARKED_X, NonogramsLogic.EMPTY]
	_stroke_active = true
	logic.begin_stroke()
	_paint_stroke_cell(index)


func _on_stroke_continued(index: int) -> void:
	if _stroke_active and _should_tick_timer():
		_paint_stroke_cell(index)


func _on_stroke_retracted(index: int) -> void:
	if _stroke_active and _should_tick_timer() and logic.retract_stroke_cell(index):
		board.refresh()
		_refresh_controls()


func _on_stroke_ended() -> void:
	_commit_stroke()


func _paint_stroke_cell(index: int) -> void:
	if not logic.can_edit(index):
		return
	if not (logic.cells[index] in _stroke_allowed):
		return
	if not logic.paint_cell_in_stroke(index, _stroke_target):
		return
	board.clear_hint()
	board.refresh(index)
	_refresh_controls()
	if logic.is_completed:
		_commit_stroke()
		board.cancel_drag()
		return
	if logic.is_cell_in_conflict(index):
		_sound.play_error()
		_haptic.vibrate_error()
	else:
		_haptic.vibrate_light()
		match _stroke_target:
			NonogramsLogic.FILLED:
				_sound.play_cue(&"pop")
			NonogramsLogic.MARKED_X:
				_sound.play_pencil()
			NonogramsLogic.EMPTY:
				_sound.play_erase()


func _commit_stroke() -> void:
	if not _stroke_active:
		return
	_stroke_active = false
	var committed := logic.end_stroke()
	if committed.is_empty():
		return
	var replay_edits: Array = []
	for edit: Dictionary in committed:
		replay_edits.append({"index": int(edit["index"]), "value": int(edit["next"])})
	_emit_move({
		"elapsed_time": elapsed_time,
		"event_type": "stroke_applied",
		"edits": replay_edits,
	})
	_refresh_controls()
	if logic.is_completed:
		_handle_win()
	else:
		_save_current_state()


func _on_undo() -> void:
	if not _should_tick_timer():
		return
	board.cancel_drag()
	var changes := logic.undo()
	if changes.is_empty():
		return
	board.clear_hint()
	_emit_move({
		"elapsed_time": elapsed_time,
		"event_type": "undo_applied",
		"edits": changes,
	})
	board.refresh(int(changes[-1]["index"]))
	_refresh_controls()
	_sound.play_erase()
	_haptic.vibrate_light()
	_save_current_state()


func _on_redo() -> void:
	if not _should_tick_timer():
		return
	board.cancel_drag()
	var changes := logic.redo()
	if changes.is_empty():
		return
	board.clear_hint()
	_emit_move({
		"elapsed_time": elapsed_time,
		"event_type": "redo_applied",
		"edits": changes,
	})
	board.refresh(int(changes[-1]["index"]))
	_refresh_controls()
	_sound.play_cue(&"pop")
	_haptic.vibrate_light()
	if logic.is_completed:
		_handle_win()
	else:
		_save_current_state()


func _on_hint() -> void:
	if not _should_tick_timer():
		return
	board.cancel_drag()
	var hint := logic.use_hint()
	if hint.is_empty():
		return
	var idx := int(hint["index"])
	var val := int(hint["value"])
	_emit_move({
		"elapsed_time": elapsed_time,
		"event_type": "hint_applied",
		"edits": [{"index": idx, "value": val}],
	})
	board.show_hint(idx)
	_refresh_controls()
	if logic.is_completed:
		_handle_win()
		return
	_sound.play_cue(&"hint")
	_haptic.vibrate_medium()
	%Layout.set_status(str(hint["reason"]), "text_secondary")
	_save_current_state()


# ---------------------------------------------------------------------------
# UI updates, Pause, Back, Win
# ---------------------------------------------------------------------------

func _refresh_controls() -> void:
	var active := _should_tick_timer()
	var finished := _is_completed()
	%Tools.visible = not finished
	%Actions.visible = not finished
	status.visible = not finished
	continue_button.visible = finished
	continue_button.accessibility_description = logic.reveal_message() if finished else ""
	%BackButton.accessibility_name = "Back to menu" if finished or _practice_code else "Save and return to menu"
	if _gallery_scroll >= 0:
		%BackButton.accessibility_name = "Back to gallery" if finished else "Save and return to gallery"
	%BackButton.tooltip_text = %BackButton.accessibility_name
	%SettingsButton.visible = not finished
	pause_button.visible = not finished
	%SettingsButton.disabled = not _is_initialized() or logic.is_completed
	pause_button.disabled = not _is_initialized() or logic.is_completed
	hint_button.disabled = not active
	undo_button.disabled = not active or not logic.history.can_undo()
	redo_button.disabled = not active or not logic.history.can_redo()
	fill_button.disabled = not active
	mark_button.disabled = not active
	if not _is_initialized():
		return
	var current_fill := mini(logic.filled_count, logic.target_filled_count)
	var total_fill := maxi(1, logic.target_filled_count)
	%Layout.set_progress(
		"Filled  %d / %d" % [logic.filled_count, logic.target_filled_count],
		current_fill,
		total_fill,
		"Lines  %d / %d" % [logic.satisfied_lines_count, logic.size * 2]
	)
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif logic.is_completed:
		%Layout.set_status(logic.reveal_message())
	elif logic.has_conflict:
		%Layout.set_status("Check the highlighted clue — a line has a conflict.", "text_error")
	elif mark_button.button_pressed:
		%Layout.set_status("Tap or drag to mark empty squares with an X.")
	elif logic.filled_count == 0:
		%Layout.set_status("Use the row and column clues to fill the picture.")
	else:
		%Layout.set_status("Tap or drag to fill squares. Right-click to mark X.")


func _finish_interaction() -> void:
	_commit_stroke()
	board.cancel_drag()


func _on_pause() -> void:
	if not _is_initialized() or logic.is_completed:
		return
	_finish_interaction()
	is_paused = toggle_pause_ui(is_paused, pause_button, board, "nonograms_pause_toggled")
	%Paused.visible = is_paused
	_refresh_controls()
	if is_paused:
		_save_current_state()


func _on_back() -> void:
	_generator.cancel()
	_finish_interaction()
	if _is_initialized() and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(Scenes.NONOGRAMS_MENU)


func navigate_to_menu(menu_scene: String) -> void:
	if _gallery_scroll < 0:
		super(menu_scene)
		return
	var id := logic.picture.id if logic else _generation_seed
	SceneTransition.navigate(menu_scene, func(menu: Node) -> void:
		menu.open_gallery(_size, id, _gallery_scroll)
	)


func _exit_tree() -> void:
	_generator.cancel()
	super._exit_tree()


func _handle_win() -> void:
	var n := logic.size
	var result := {"size": n, "hints_used": logic.hints_used}
	complete_session("win", logic.filled_count, result)
	var extra: Array[String] = []
	if logic.hints_used == 0:
		extra.append("unassisted_wins")
	var history := {"type": "completion", "size": n, "time": elapsed_time, "hints_used": logic.hints_used}
	if logic.picture:
		history["picture_id"] = logic.picture.id
		extra.append(NonogramsPicture.win_counter(n, logic.picture.id))
	var best := record_timed_win(
		"best_s%d" % n,
		"completed_s%d" % n,
		history,
		extra
	)
	_log_game_over({
		"game": "nonograms",
		"won": true,
		"size": n,
		"elapsed_time": elapsed_time,
		"hints_used": logic.hints_used,
	})
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, NonogramsBoard.FILL_NEON, grid.size.x * 0.65)
	board.start_picture_reveal(true)
	continue_button.grab_focus()
	if _gallery_scroll >= 0:
		MenuStyle.bind_back_shortcut(%BackButton)
	if not _practice_code:
		_warm_next_puzzle(n)


func _next_seed(n: int) -> int:
	return NonogramsGenerator.next_seed(n, _stats.get_counters(_get_game_id()), _stats.get_history(_get_game_id()))


func _warm_next_puzzle(n: int) -> void:
	var next_seed := _next_seed(n)
	# Resuming can leave a menu prefetch from before this win.
	PuzzlePrefetchCache.cancel()
	PuzzlePrefetchCache.prefetch(
		PuzzlePrefetchCache.make_key(_get_game_id(), n),
		next_seed,
		func(cancelled: Callable) -> Dictionary:
			return NonogramsGenerator.generate(n, next_seed, cancelled)
	)


func _play_next(id: int) -> void:
	SceneTransition.navigate(Scenes.NONOGRAMS_GAME, func(scene: Node) -> void:
		scene.start_new_game(_size, id, _gallery_scroll)
	)


func _show_win_dialog() -> void:
	if not is_inside_tree() or not _is_completed() or continue_button.disabled:
		return
	var n := logic.size
	var body := "%s solved in %s\nHints used: %d" % [
		NonogramsLogic.SIZE_NAMES.get(n, "%d×%d" % [n, n]),
		TimeFormat.format_time(elapsed_time, true),
		logic.hints_used,
	]
	var primary := "Play Again"
	var secondary := "Menu"
	var action := _play_next.bind(-1)
	if _gallery_scroll >= 0:
		var next := NonogramsGenerator.next_unsolved(n, logic.picture.id, _stats.get_counters(_get_game_id()))
		if next >= 0:
			primary = "Next unsolved"
			secondary = "Back to gallery"
			action = _play_next.bind(next)
		else:
			body += "\nAll %d pictures revealed for this size!" % NonogramsPicture.count(n)
			primary = "Back to gallery"
			secondary = ""
			action = _on_back
	var dialog := show_completion_dialog(logic.reveal_message(), body, Scenes.NONOGRAMS_MENU,
			action, primary, secondary) as GameDialog
	if dialog != null and logic != null:
		continue_button.disabled = true
		dialog.canceled.connect(func() -> void:
			continue_button.disabled = false
			continue_button.grab_focus.call_deferred()
		)
		var artwork := NonogramsBoard.create_artwork_preview(logic, 136.0)
		artwork.name = "RevealedArtwork"
		dialog.add_custom_content(artwork, true)
		dialog._fit.call_deferred()
