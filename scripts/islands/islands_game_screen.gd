extends GameScreen

const WATER_ANIMATION_INTERVAL := 1.0 / 30.0

var logic: IslandsLogic
var is_paused: bool = false
var _generator := AsyncPuzzleGenerator.new()
var _generation_seed: int = 0
var _win_handled: bool = false
var _water_redraw_accum: float = 0.0

@onready var board: IslandsBoard = %IslandsBoard
@onready var pause_button: Button = %PauseButton
@onready var sea_button: Button = %FirstTool
@onready var land_button: Button = %SecondTool
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var hint_button: Button = %HintButton
@onready var status: Label = %Status


func _get_game_id() -> String:
	return "islands"


func _get_scene_path() -> String:
	return Scenes.ISLANDS_GAME


func _is_initialized() -> bool:
	return logic != null


func _is_completed() -> bool:
	return logic != null and logic.is_completed


func _should_tick_timer() -> bool:
	return logic != null and not is_paused and not logic.is_completed


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	var ocean := %Ocean.material as ShaderMaterial
	if ocean != null:
		ocean.set_shader_parameter("background", AppTheme.get_color("background"))
		ocean.set_shader_parameter("light_mode", not AppTheme.is_dark)
		ocean.set_shader_parameter("custom_palette", AppTheme.palette.is_custom())
		ocean.set_shader_parameter("animate_water", not PlatformSettings.reduce_motion)
	if not AppTheme.is_dark and not AppTheme.palette.is_custom():
		for label: Label in [%Title, timer_label]:
			label.add_theme_color_override("font_color", Color("082e47"))
			label.add_theme_constant_override("outline_size", 0)
	if board != null:
		board.queue_redraw()


func _process(delta: float) -> void:
	super._process(delta)
	if not OS.low_processor_usage_mode or is_paused or PlatformSettings.reduce_motion \
			or not is_visible_in_tree():
		_water_redraw_accum = 0.0
		return
	_water_redraw_accum += delta
	if _water_redraw_accum >= WATER_ANIMATION_INTERVAL:
		_water_redraw_accum = fmod(_water_redraw_accum, WATER_ANIMATION_INTERVAL)
		%Ocean.queue_redraw()


func _on_game_screen_ready() -> void:
	board.stroke_finished.connect(_on_stroke_finished)
	board.land_toggled.connect(_on_land_toggled)
	%BackButton.pressed.connect(_on_back)
	pause_button.pressed.connect(_on_pause)
	sea_button.pressed.connect(_on_tool_changed)
	land_button.pressed.connect(_on_tool_changed)
	undo_button.pressed.connect(_on_undo)
	redo_button.pressed.connect(_on_redo)
	hint_button.pressed.connect(_on_hint)
	PlatformSettings.settings_changed.connect(_apply_game_theme)
	_on_tool_changed()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value, _launch_seed)


func start_new_game(grid_size: int, forced_seed: int = -1) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	var n := grid_size if grid_size in IslandsPuzzle.SIZES else 5
	logic = null
	_refresh_controls()
	if forced_seed < 0:
		var cached := PuzzlePrefetchCache.take(PuzzlePrefetchCache.make_key(_get_game_id(), n))
		if not cached.is_empty() and cached.get("result") is IslandsPuzzle:
			_generation_seed = int(cached["seed"])
			_on_generated(cached["result"] as IslandsPuzzle)
			return
		if PuzzlePrefetchCache.is_generating():
			PuzzlePrefetchCache.cancel()
	_generation_seed = forced_seed if forced_seed >= 0 else PuzzlePrefetchCache.create_seed()
	var puzzle_seed := _generation_seed
	var fallback := _practice_code != null and _practice_code.fallback
	_generator.animate_label(self, status)
	_generator.start(
		func(cancelled: Callable) -> IslandsPuzzle:
			if fallback:
				return IslandsGenerator.fallback_puzzle(n, puzzle_seed)
			return IslandsGenerator.generate(n, puzzle_seed, cancelled),
		_on_generated
	)


func _on_generated(puzzle: IslandsPuzzle) -> void:
	if puzzle == null or (_practice_code and not _practice_code.fallback and puzzle.fallback_seed >= 0):
		%Layout.set_status("Could not build this puzzle. Return to the menu to try again.", "text_error")
		return
	logic = IslandsLogic.new(puzzle)
	begin_session({}, _generation_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	_generator.cancel()
	logic = IslandsLogic.from_save(data)
	if logic != null:
		logic.puzzle.fallback_seed = int(data.get("fallback_seed", -1))
		begin_session(data)


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _serialize_state() -> Dictionary:
	var data := logic.serialize()
	if logic.puzzle.fallback_seed >= 0:
		data["fallback_seed"] = logic.puzzle.fallback_seed
	data["random_seed"] = random_seed
	data["elapsed_time"] = elapsed_time
	data["replay_id"] = replay_id
	return data


func _setup_game(saved_data: Dictionary) -> void:
	_win_handled = false
	if saved_data.is_empty():
		random_seed = _generation_seed
	var n := logic.puzzle.size
	%Title.text = "Islands  ·  %d×%d" % [n, n]
	board.active_tool = IslandsBoard.TOOL_LAND if land_button.button_pressed else IslandsBoard.TOOL_SEA
	board.setup(logic)
	_refresh_controls()


func _get_initial_state() -> Dictionary:
	return logic.board_state()


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _get_analytics_params() -> Dictionary:
	return {"game": "islands", "size": logic.puzzle.size}


func _get_crash_state() -> Dictionary:
	if logic == null:
		return {"game": "islands"}
	return {
		"game": "islands",
		"size": logic.puzzle.size,
		"elapsed_time": elapsed_time,
		"sea_count": logic.sea_count,
		"satisfied_count": logic.satisfied_count,
		"hints_used": logic.hints_used,
		"is_paused": is_paused,
	}


func _increment_stats() -> void:
	_stats.increment_counter("islands", "games_started")
	_stats.increment_counter("islands", "started_s%d" % logic.puzzle.size)


func _on_tool_changed() -> void:
	if board != null:
		board.active_tool = IslandsBoard.TOOL_LAND if land_button.button_pressed else IslandsBoard.TOOL_SEA
	_refresh_controls()


func _on_stroke_finished(recorded: Array[Dictionary]) -> void:
	# Note: live drag painting mutates logic.cells during pointer-down/drag, so
	# logic.is_completed may already be true by the time the stroke commits.
	if logic == null or is_paused or _win_handled:
		return
	var applied := logic.commit_live_stroke(recorded)
	_after_changes(applied, "stroke_applied")


func _on_land_toggled(index: int) -> void:
	if not _should_tick_timer():
		return
	var applied := logic.toggle_cell(index, IslandsLogic.LAND)
	_after_changes(applied, "stroke_applied")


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
	_emit_move({
		"elapsed_time": elapsed_time,
		"event_type": event_type,
		"changes": compact,
	})
	board.refresh(highlight_index)
	_refresh_controls()
	if logic.is_completed and not _win_handled:
		_win_handled = true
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
			IslandsLogic.SEA: _sound.play_cue(&"water")
			IslandsLogic.LAND: _sound.play_pencil()
			IslandsLogic.EMPTY: _sound.play_erase()
		_haptic.vibrate_light()
	_save_current_state()


func _refresh_controls() -> void:
	var active := _should_tick_timer()
	%SettingsButton.disabled = logic == null or logic.is_completed
	pause_button.disabled = logic == null or logic.is_completed
	hint_button.disabled = not active
	undo_button.disabled = not active or not logic.history.can_undo()
	redo_button.disabled = not active or not logic.history.can_redo()
	sea_button.disabled = not active
	land_button.disabled = not active
	if logic == null:
		return
	%Layout.set_progress(
		"Sea  %d / %d" % [logic.sea_count, logic.puzzle.target_sea],
		mini(logic.sea_count, logic.puzzle.target_sea),
		maxi(1, logic.puzzle.target_sea),
		"Islands  %d / %d" % [logic.satisfied_count, logic.clue_count]
	)
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif logic.is_completed:
		%Layout.set_status("Every island charted!")
	elif logic.has_pool_conflict:
		%Layout.set_status("No 2×2 Sea pools allowed.", "text_error")
	elif logic.has_boxed_clue_conflict:
		%Layout.set_status("An island is boxed in too small.", "text_error")
	elif logic.has_land_clue_conflict:
		%Layout.set_status("Check the outlined island clue.", "text_error")
	elif logic.has_sea_disconnect_conflict:
		%Layout.set_status("All Sea squares must connect into one body.", "text_error")
	elif land_button.button_pressed:
		%Layout.set_status("Tap or drag to mark Land dots.")
	elif logic.sea_count == 0:
		%Layout.set_status("Shade one connected Sea around every numbered island.")
	else:
		%Layout.set_status("Tap or drag to paint Sea. Right-click marks Land.")


func _on_pause() -> void:
	if logic == null or logic.is_completed:
		return
	is_paused = toggle_pause_ui(is_paused, pause_button, board, "islands_pause_toggled")
	%Paused.visible = is_paused
	_refresh_controls()
	if is_paused:
		_save_current_state()


func _on_back() -> void:
	_generator.cancel()
	if _is_initialized() and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(Scenes.ISLANDS_MENU)


func _exit_tree() -> void:
	_generator.cancel()
	super._exit_tree()


func _handle_win() -> void:
	var n := logic.puzzle.size
	var result := {"size": n, "hints_used": logic.hints_used}
	complete_session("win", logic.sea_count, result, str(n), elapsed_time)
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
		"game": "islands",
		"won": true,
		"size": n,
		"elapsed_time": elapsed_time,
		"hints_used": logic.hints_used,
	})
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, Color("49e2d6"), grid.size.x * 0.65)
	_warm_next_puzzle(n)
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _warm_next_puzzle(n: int) -> void:
	var next_seed := PuzzlePrefetchCache.create_seed()
	PuzzlePrefetchCache.prefetch(
		PuzzlePrefetchCache.make_key(_get_game_id(), n),
		next_seed,
		func(cancelled: Callable) -> IslandsPuzzle:
			return IslandsGenerator.generate(n, next_seed, cancelled)
	)


func _show_win_dialog() -> void:
	var n := logic.puzzle.size
	var body := "%d×%d solved in %s\nHints used: %d" % [
		n, n, TimeFormat.format_time(elapsed_time, true), logic.hints_used,
	]
	show_completion_dialog("Archipelago charted!", body, Scenes.ISLANDS_MENU, func() -> void:
		SceneTransition.navigate(Scenes.ISLANDS_GAME, func(scene: Node) -> void:
			scene.start_new_game(n)
		)
	)
