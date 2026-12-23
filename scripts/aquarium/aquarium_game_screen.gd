extends GameScreen

var logic := AquariumLogic.new()
var is_paused := false
var _size := 5

@onready var board: AquariumBoard = %AquariumBoard
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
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
	var ocean := %Ocean.material as ShaderMaterial
	ocean.set_shader_parameter("background", AppTheme.get_color("background"))
	ocean.set_shader_parameter("light_mode", not AppTheme.is_dark)
	var ink := Color("e5f7ff") if AppTheme.is_dark else Color("082e47")
	var secondary := Color("99ccd9") if AppTheme.is_dark else Color("2d5365")
	if AppTheme.is_neon:
		ink = ink.darkened(0.12)
	for label: Label in [%Title, timer_label]:
		label.add_theme_color_override("font_color", ink)
	for label: Label in [%Guide, %SizeLabel, %StatusLabel]:
		label.add_theme_color_override("font_color", secondary)
	AppTheme.apply_icon(undo_button, "undo", true)
	AppTheme.apply_icon(redo_button, "redo", true)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("103e56") if AppTheme.is_dark else Color("eafaff")
	style.set_corner_radius_all(16)
	style.set_content_margin_all(10)
	style.set_border_width_all(1)
	style.border_color = Color(secondary, 0.27)
	var hover := style.duplicate() as StyleBoxFlat
	hover.bg_color = style.bg_color.lerp(secondary, 0.22)
	var disabled := style.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(style.bg_color, 0.4)
	disabled.border_color.a = 0.1
	for button in %TopBar.get_children() + [undo_button, redo_button]:
		if not button is Button:
			continue
		button.custom_minimum_size = button.custom_minimum_size.max(Vector2(44, 44))
		button.add_theme_stylebox_override("normal", style)
		button.add_theme_stylebox_override("hover", hover)
		button.add_theme_stylebox_override("pressed", hover)
		button.add_theme_stylebox_override("disabled", disabled)
		for state in ["normal", "hover", "pressed", "disabled", "focus"]:
			var color := Color(secondary, 0.55) if state == "disabled" else ink
			var text_key := "font_color" if state == "normal" else "font_%s_color" % state
			button.add_theme_color_override(text_key, color)
			button.add_theme_color_override("icon_%s_color" % state, color)


func _on_game_screen_ready() -> void:
	board.cell_tapped.connect(_on_cell_tapped)
	undo_button.pressed.connect(_on_undo)
	redo_button.pressed.connect(_on_redo)
	pause_button.pressed.connect(_on_pause)
	%BackButton.pressed.connect(_on_back)
	_refresh()


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value)


func start_new_game(n: int, preset_seed: int = 0) -> void:
	_suppress_auto_resume = true
	if n != 0 and not AquariumLogic.SIZE_NAMES.has(n):
		push_warning("Aquarium: unsupported size %d; starting Quick instead" % n)
	_size = n if AquariumLogic.SIZE_NAMES.has(n) else 5
	begin_session({}, preset_seed)


func resume_game(data: Dictionary) -> void:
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
			"is_paused": is_paused, "is_completed": logic.is_completed}


func _setup_game(saved_data: Dictionary) -> void:
	var puzzle := saved_data if not saved_data.is_empty() else AquariumGenerator.generate(_size, random_seed)
	if puzzle.is_empty():
		%StatusLabel.text = "Couldn't build a puzzle. Go back and try again."
		return
	logic.setup(puzzle)
	board.setup(logic)
	%SizeLabel.text = "%d×%d" % [_size, _size]
	_refresh()


func _increment_stats() -> void:
	_stats.increment_counter(_get_game_id(), "games_started")
	_stats.increment_counter(_get_game_id(), "started_s%d" % _size)


func _on_cell_tapped(index: int) -> void:
	if _can_play():
		_after_move(logic.tap(index))


func _on_undo() -> void:
	if _can_play():
		_after_move(logic.undo())


func _on_redo() -> void:
	if _can_play():
		_after_move(logic.redo())


func _after_move(tank: int) -> void:
	if tank < 0:
		return
	_recorder.record_input(elapsed_time, "level_changed", {"tank": tank, "level": logic.levels[tank]})
	board.update_level(tank)
	_refresh()
	if logic.is_completed:
		_handle_win()
	else:
		_haptic.vibrate_light()
		_sound.play_place()
		_save_current_state()


func _on_pause() -> void:
	is_paused = toggle_pause_ui(is_paused, pause_button, board, "aquarium_pause_toggled")
	pause_button.tooltip_text = pause_button.text
	pause_button.text = ""
	pause_button.icon = AppTheme.get_icon("play" if is_paused else "pause")
	_refresh()


func _on_back() -> void:
	if _is_initialized() and not logic.is_completed:
		_save_current_state()
	navigate_to_menu(Scenes.AQUARIUM_MENU)


func _refresh() -> void:
	undo_button.disabled = not _can_play() or not logic.history.can_undo()
	redo_button.disabled = not _can_play() or not logic.history.can_redo()
	pause_button.disabled = not _is_initialized() or logic.is_completed
	if not _is_initialized():
		return
	var matched := 0
	for i in _size:
		if logic.row_counts[i] == logic.row_targets[i]:
			matched += 1
		if logic.column_counts[i] == logic.column_targets[i]:
			matched += 1
	%StatusLabel.text = "Paused" if is_paused else "%d of %d lines matched" % [matched, 2 * _size]
	board.queue_redraw()


func _handle_win() -> void:
	var result := {"size": _size, "levels": logic.levels.duplicate()}
	complete_session("win", logic.history.undo_size(), result, str(_size), elapsed_time)
	var best := record_timed_win("best_s%d" % _size, "completed_s%d" % _size,
			{"type": "completion", "size": _size, "time": elapsed_time})
	_analytics.log_event("game_over", {"game": _get_game_id(), "won": true,
			"size": _size, "elapsed_time": elapsed_time})
	var grid := board.grid_rect()
	play_board_win_celebration(board, grid.get_center(), best, Color(0.0, 1.5, 2.0), grid.size.x)
	get_tree().create_timer(0.5).timeout.connect(_show_win_dialog)


func _show_win_dialog() -> void:
	var body := "%s solved in %s!" % [AquariumLogic.SIZE_NAMES[_size], TimeFormat.format_time(elapsed_time, true)]
	show_completion_dialog("Aquarium solved!", body, Scenes.AQUARIUM_MENU, _play_again)


func _play_again() -> void:
	var n := _size
	SceneTransition.navigate(Scenes.AQUARIUM_GAME, func(screen: Node) -> void:
		screen.start_new_game(n)
	)
