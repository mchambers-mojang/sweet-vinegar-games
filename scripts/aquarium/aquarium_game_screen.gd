extends GameScreen

const WATER_ANIMATION_INTERVAL := 1.0 / 30.0

var logic := AquariumLogic.new()
var is_paused := false
var _size := 5
var _water_redraw_accum: float = 0.0
var _async_gen := AsyncPuzzleGenerator.new()
var _pending_puzzle: Dictionary = {}

@onready var board: AquariumBoard = %AquariumBoard
@onready var status: Label = %Status
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var hint_button: Button = %HintButton
@onready var pause_button: Button = %PauseButton


func _get_game_id() -> String:
	return "aquarium"


func _get_scene_path() -> String:
	return Scenes.AQUARIUM_GAME


func _is_initialized() -> bool:
	return logic.size > 0


func _is_completed() -> bool:
	return logic.is_completed


func _should_tick_timer() -> bool:
	return _can_play()


func _can_play() -> bool:
	return _is_initialized() and not is_paused and not logic.is_completed


func _apply_game_theme() -> void:
	%Layout.apply_theme()
	var ocean := %Ocean.material as ShaderMaterial
	ocean.set_shader_parameter("background", AppTheme.get_color("background"))
	ocean.set_shader_parameter("light_mode", not AppTheme.is_dark)
	if not AppTheme.is_dark and not AppTheme.palette.is_custom():
		for label: Label in [%Title, timer_label]:
			label.add_theme_color_override("font_color", Color("082e47"))
			label.add_theme_constant_override("outline_size", 0)


func _on_game_screen_ready() -> void:
	board.cell_tapped.connect(_on_cell_tapped)
	undo_button.pressed.connect(_on_undo)
	redo_button.pressed.connect(_on_redo)
	hint_button.pressed.connect(_on_hint)
	pause_button.pressed.connect(_on_pause)
	%BackButton.pressed.connect(_on_back)
	_refresh()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value, _launch_seed if _practice_code else 0)


func start_new_game(n: int, preset_seed: int = 0) -> void:
	_suppress_auto_resume = true
	_async_gen.cancel()
	if n != 0 and not AquariumLogic.SIZE_NAMES.has(n):
		push_warning("Aquarium: unsupported size %d; starting Quick instead" % n)
	_size = n if AquariumLogic.SIZE_NAMES.has(n) else 5
	logic = AquariumLogic.new()
	_pending_puzzle = {}
	%Title.text = "Aquarium  ·  %d×%d" % [_size, _size]
	_refresh()

	if preset_seed == 0 and not _practice_code:
		var cached := PuzzlePrefetchCache.take(PuzzlePrefetchCache.make_key(_get_game_id(), _size))
		if not cached.is_empty() and cached.get("result") is Dictionary:
			var data := cached["result"] as Dictionary
			if not data.is_empty():
				%SettingsButton.disabled = false
				_pending_puzzle = data
				begin_session({}, int(cached["seed"]))
				return
		if PuzzlePrefetchCache.is_generating():
			PuzzlePrefetchCache.cancel()

	var sz := _size
	var gen_seed := preset_seed if preset_seed != 0 or _practice_code else PuzzlePrefetchCache.create_seed()
	%SettingsButton.disabled = true
	_async_gen.animate_label(self, status, "Generating")
	_async_gen.start(
		func(is_cancelled: Callable) -> Dictionary:
			return AquariumGenerator.generate(sz, gen_seed, is_cancelled),
		func(result: Variant) -> void:
			_on_generation_done(result, gen_seed)
	)


func _on_generation_done(result: Variant, gen_seed: int) -> void:
	if _async_gen.is_cancelled():
		return
	%SettingsButton.disabled = false
	var puzzle: Dictionary = result if result is Dictionary else {}
	if puzzle.is_empty():
		%Layout.set_status("Couldn't build a puzzle. Go back and try again.", "text_error")
		return
	_pending_puzzle = puzzle
	begin_session({}, gen_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	_async_gen.cancel()
	%SettingsButton.disabled = false
	_size = int(data["size"])
	begin_session(data)


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _serialize_state() -> Dictionary:
	var state := logic.serialize()
	state["random_seed"] = random_seed
	state["elapsed_time"] = elapsed_time
	state["replay_id"] = replay_id
	return state


func _get_initial_state() -> Dictionary:
	return logic.board_state()


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _get_analytics_params() -> Dictionary:
	return {"game": _get_game_id(), "size": _size}


func _get_crash_state() -> Dictionary:
	return {"game": _get_game_id(), "size": _size, "elapsed_time": elapsed_time,
			"hints_used": logic.hints_used, "is_paused": is_paused, "is_completed": logic.is_completed}


func _setup_game(saved_data: Dictionary) -> void:
	var puzzle: Dictionary
	if not saved_data.is_empty():
		puzzle = saved_data
	elif not _pending_puzzle.is_empty():
		puzzle = _pending_puzzle
		_pending_puzzle = {}
	else:
		puzzle = AquariumGenerator.generate(_size, random_seed)
	if puzzle.is_empty():
		%Layout.set_status("Couldn't build a puzzle. Go back and try again.", "text_error")
		return
	logic.setup(puzzle)
	board.setup(logic)
	%Title.text = "Aquarium  ·  %d×%d" % [_size, _size]
	_refresh()


func _increment_stats() -> void:
	_stats.increment_counter(_get_game_id(), "games_started")
	_stats.increment_counter(_get_game_id(), "started_s%d" % _size)


func _on_cell_tapped(index: int) -> void:
	if _can_play() and index >= 0 and index < logic.tanks.size():
		var prev_level := logic.levels[logic.tanks[index]]
		_after_move(logic.tap(index), prev_level)


func _on_undo() -> void:
	if _can_play():
		_after_move(logic.undo())


func _on_redo() -> void:
	if _can_play():
		_after_move(logic.redo())


func _on_hint() -> void:
	if not _can_play():
		return
	var tank := logic.use_hint()
	if tank < 0:
		return
	start_timer()
	_record_input("level_changed", {"tank": tank, "level": logic.levels[tank]})
	board.highlight_tank = -1 if logic.is_completed else tank
	board.update_level(tank)
	_refresh()
	if logic.is_completed:
		_handle_win()
	else:
		%Layout.set_status(logic.last_hint_reason, "text_secondary")
		_haptic.vibrate_medium()
		_sound.play_cue(&"hint")
		_save_current_state()


func _after_move(tank: int, prev_level := -1) -> void:
	if tank < 0:
		return
	start_timer()
	board.highlight_tank = -1
	_record_input("level_changed", {"tank": tank, "level": logic.levels[tank]})
	board.update_level(tank)
	_refresh()
	if logic.is_completed:
		_handle_win()
	elif prev_level >= 0 and logic.levels[tank] < prev_level and _tank_overflows(tank):
		_haptic.vibrate_error()
		_sound.play_error()
		_save_current_state()
	else:
		_haptic.vibrate_light()
		_sound.play_cue(&"water")
		_save_current_state()


func _tank_overflows(tank: int) -> bool:
	for i in logic.tanks.size():
		if logic.tanks[i] == tank and logic.is_wet(i):
			if logic.row_counts[i / _size] > logic.row_targets[i / _size] \
					or logic.column_counts[i % _size] > logic.column_targets[i % _size]:
				return true
	return false


func _process(delta: float) -> void:
	super._process(delta)
	# Aquarium uses TIME-based water and ocean shaders that stall on idle frames under low-processor mode.
	if OS.low_processor_usage_mode and not is_paused and is_visible_in_tree():
		_water_redraw_accum += delta
		if _water_redraw_accum >= WATER_ANIMATION_INTERVAL:
			_water_redraw_accum = fmod(_water_redraw_accum, WATER_ANIMATION_INTERVAL)
			var ocean := get_node_or_null("%Ocean") as CanvasItem
			if ocean != null:
				ocean.queue_redraw()


func _on_pause() -> void:
	is_paused = toggle_pause_ui(is_paused, pause_button, board, "aquarium_pause_toggled")
	if is_paused:
		_water_redraw_accum = 0.0
	%Paused.visible = is_paused
	_refresh()


func _on_back() -> void:
	_async_gen.cancel()
	%SettingsButton.disabled = false
	if _is_initialized() and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(Scenes.AQUARIUM_MENU)


func _exit_tree() -> void:
	_async_gen.cancel()
	super._exit_tree()


func _refresh() -> void:
	undo_button.disabled = not _can_play() or not logic.history.can_undo()
	redo_button.disabled = not _can_play() or not logic.history.can_redo()
	hint_button.disabled = not _can_play()
	pause_button.disabled = not _is_initialized() or logic.is_completed
	if not _is_initialized():
		return
	var matched := 0
	for i in _size:
		if logic.row_counts[i] == logic.row_targets[i]:
			matched += 1
		if logic.column_counts[i] == logic.column_targets[i]:
			matched += 1
	%Layout.set_progress("%d / %d lines matched" % [matched, 2 * _size], matched, 2 * _size)
	%Layout.set_status("Tap Resume to continue." if is_paused else "Tap dry cells to fill. Tap water to drain.")
	board.queue_redraw()


func _handle_win() -> void:
	var result := {"size": _size, "levels": logic.levels.duplicate()}
	complete_session("win", logic.history.undo_size(), result, str(_size), elapsed_time)
	var best := record_timed_win("best_s%d" % _size, "completed_s%d" % _size,
			{"type": "completion", "size": _size, "time": elapsed_time})
	_log_game_over({"game": _get_game_id(), "won": true,
			"size": _size, "elapsed_time": elapsed_time})
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, Color(0.0, 1.5, 2.0), grid.size.x)
	_warm_next_puzzle()
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _warm_next_puzzle() -> void:
	var sz := _size
	var next_seed := PuzzlePrefetchCache.create_seed()
	PuzzlePrefetchCache.prefetch(
		PuzzlePrefetchCache.make_key(_get_game_id(), sz),
		next_seed,
		func(is_cancelled: Callable) -> Dictionary:
			return AquariumGenerator.generate(sz, next_seed, is_cancelled)
	)


func _show_win_dialog() -> void:
	var body := "%s solved in %s!" % [AquariumLogic.SIZE_NAMES[_size], TimeFormat.format_time(elapsed_time, true)]
	if logic.hints_used > 0:
		body += "\nHints used: %d" % logic.hints_used
	show_completion_dialog("Puzzle solved!", body, Scenes.AQUARIUM_MENU, _play_again)


func _play_again() -> void:
	var n := _size
	SceneTransition.navigate(Scenes.AQUARIUM_GAME, func(screen: Node) -> void:
		screen.start_new_game(n)
	)
