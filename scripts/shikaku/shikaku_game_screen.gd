extends GameScreen

## Shikaku game screen — board, timer, controls


const SIZE_NAMES := {5: "5×5", 7: "7×7", 8: "8×8", 10: "10×10", 12: "12×12", 15: "15×15"}

# Game state
var grid_width: int = 10
var grid_height: int = 10
var mode: int = ShikakuLogic.RULE_SET_STANDARD
var is_paused: bool = false
var logic: ShikakuLogic = ShikakuLogic.new()

# Cheat
var _cheat_active: bool = false
var _cheat_timer: float = 0.0
const CHEAT_INTERVAL := 0.3

# Background generation state
## Pre-generated puzzle data stored by the generation callback, consumed by _setup_game().
var _pending_shikaku_data: Dictionary = {}
var _pending_seed: int = -1
## Background puzzle generator for Shikaku puzzles.
var _async_gen: AsyncPuzzleGenerator = AsyncPuzzleGenerator.new()

# Node references
@onready var board: ShikakuBoard = %ShikakuBoard
@onready var undo_button: Button = %UndoButton
@onready var redo_button: Button = %RedoButton
@onready var hint_button: Button = %HintButton
@onready var pause_button: Button = %PauseButton
@onready var back_button: Button = %BackButton
@onready var settings_button: Button = %SettingsButton



# --- GameScreen overrides ---

func _get_game_id() -> String:
	return "shikaku"


func _get_help_topic() -> String:
	return ShikakuLogic.HELP_TOPICS[mode]


func _get_scene_path() -> String:
	return Scenes.SHIKAKU_GAME


func _is_initialized() -> bool:
	return not logic.anchors.is_empty()


func _is_completed() -> bool:
	return logic.is_completed


func _serialize_state() -> Dictionary:
	var data: Dictionary = logic.serialize()
	data["elapsed_time"] = elapsed_time
	data["replay_id"] = replay_id
	data["mode"] = mode
	return data


func _deserialize_state(data: Dictionary) -> void:
	resume_game(data)


func _get_crash_state() -> Dictionary:
	return {
		"game": "shikaku",
		"mode": mode,
		"width": grid_width,
		"height": grid_height,
		"elapsed_time": elapsed_time,
		"is_completed": logic.is_completed,
		"is_paused": is_paused,
		"hints_used": logic.hints_used,
		"placed_rects": logic.placed_rects.size(),
	}


func _apply_game_theme() -> void:
	%Layout.apply_theme()


func _on_game_screen_ready() -> void:
	board.rectangle_placed.connect(_on_rectangle_placed)
	board.rectangle_tapped.connect(_on_rectangle_tapped)
	board.preview_changed.connect(_show_dimensions)
	GameRulesRegistry.rule_changed.connect(_on_rule_changed)
	undo_button.pressed.connect(_on_undo)
	redo_button.pressed.connect(_on_redo)
	hint_button.pressed.connect(_on_hint)
	pause_button.pressed.connect(_on_pause)
	back_button.pressed.connect(_on_back)
	_update_button_states()


func start_new_game(
		w: int,
		h: int,
		p_mode: int = ShikakuLogic.RULE_SET_STANDARD,
		forced_seed: int = -1) -> void:
	_suppress_auto_resume = true
	_async_gen.cancel()
	grid_width = w
	grid_height = h
	mode = p_mode
	logic = ShikakuLogic.new()
	_pending_shikaku_data = {}
	_pending_seed = -1
	_update_button_states()

	if forced_seed < 0:
		if w == h:
			var cached := PuzzlePrefetchCache.take(PuzzlePrefetchCache.make_key(_get_game_id(), w, mode))
			if not cached.is_empty() and cached.get("result") is Dictionary:
				var data := cached["result"] as Dictionary
				if int(data.get("width", 0)) == w and int(data.get("height", 0)) == h and data.has("anchors"):
					_pending_shikaku_data = data
					_pending_seed = int(cached["seed"])
					begin_session({}, _pending_seed)
					return
		if PuzzlePrefetchCache.is_generating():
			PuzzlePrefetchCache.cancel()

	_async_gen.show_overlay(self, "Generating puzzle")
	var gen_seed := forced_seed if forced_seed >= 0 else PuzzlePrefetchCache.create_seed()
	var gen_w := grid_width
	var gen_h := grid_height
	var gen_mode := mode
	_async_gen.start(
		func(is_cancelled: Callable) -> Dictionary:
			return ShikakuGenerator.generate(gen_w, gen_h, gen_seed, gen_mode, is_cancelled),
		func(result: Variant) -> void:
			_on_generation_complete(result if result is Dictionary else {}, gen_seed)
	)
	# begin_session() is called by _on_generation_complete() after the thread finishes.


func launch(params: LaunchParams) -> void:
	start_new_game(params.option_value, params.option_value, params.rule_set, _launch_seed)


func resume_game(data: Dictionary) -> void:
	_suppress_auto_resume = true
	_async_gen.cancel()
	grid_width = data.get("width", 10)
	grid_height = data.get("height", 10)
	mode = int(data.get("mode", ShikakuLogic.RULE_SET_STANDARD))
	begin_session(data)


# --- Background generation ---

func _exit_tree() -> void:
	_async_gen.cancel()
	super._exit_tree()


## Called on the main thread after generation finishes.
func _on_generation_complete(result: Dictionary, gen_seed: int) -> void:
	if _async_gen.is_cancelled():
		return
	if result.is_empty():
		_suppress_auto_resume = true
		AsyncPuzzleGenerator.run_after_transition(_abort_generation_failure)
		return
	_pending_shikaku_data = result
	_pending_seed = gen_seed
	begin_session({}, gen_seed)


func _abort_generation_failure() -> void:
	navigate_to_menu(Scenes.SHIKAKU_MENU)


# --- Session ceremony hooks ---

func _should_tick_timer() -> bool:
	return not logic.is_completed and not is_paused


func _get_start_crash_params() -> Dictionary:
	return {"width": grid_width, "height": grid_height, "mode": mode}


func _get_resume_crash_params(saved_data: Dictionary) -> Dictionary:
	return {"width": saved_data.get("width", 10), "height": saved_data.get("height", 10), "mode": saved_data.get("mode", 0)}


func _get_initial_state() -> Dictionary:
	var serialized := logic.serialize()
	return {
		"width": grid_width,
		"height": grid_height,
		"mode": mode,
		"anchors": serialized.get("anchors", {}),
		"placed_rects": serialized.get("placed_rects", []),
	}


func _get_settings_snapshot() -> Dictionary:
	return {"show_timer": PlatformSettings.show_timer}


func _setup_game(saved_data: Dictionary) -> void:
	if saved_data.is_empty():
		if _pending_seed >= 0:
			random_seed = _pending_seed
			_pending_seed = -1
		# New game — use pre-generated puzzle data produced by background generation.
		logic.init_from_generated(_pending_shikaku_data, random_seed, mode)
		_pending_shikaku_data = {}
	else:
		logic.init_from_save(saved_data)
	grid_width = logic.grid_width
	grid_height = logic.grid_height
	mode = logic.mode
	random_seed = logic.random_seed
	board.setup(grid_width, grid_height, logic.anchors, mode)
	for rect in logic.placed_rects:
		board.add_rect(rect)
	_refresh_error_display()
	%Title.text = "Shikaku  ·  %d×%d" % [grid_width, grid_height]
	_update_button_states()


func _increment_stats() -> void:
	_stats.increment_counter("shikaku", "games_started")
	_stats.increment_counter("shikaku", "started_%ss%d" % [ShikakuLogic.MODE_PREFIXES[mode], grid_width])


func _get_analytics_params() -> Dictionary:
	return {"game": "shikaku", "width": grid_width, "height": grid_height, "mode": mode}


func _process(delta: float) -> void:
	super._process(delta)

	if _should_tick_timer() and _cheat_active:
		_cheat_timer += delta
		if _cheat_timer >= CHEAT_INTERVAL:
			_cheat_timer = 0.0
			_cheat_place_one()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if _effective_keycode(key) == KEY_Q and key.ctrl_pressed and key.shift_pressed:
			_cheat_active = not _cheat_active
			_cheat_timer = 0.0
			print("Shikaku cheat auto-solve: %s" % ("ON" if _cheat_active else "OFF"))
			_mark_input_handled()
			return
	super._unhandled_key_input(event)


func _on_rectangle_placed(rect: Rect2i) -> void:
	if logic.is_completed:
		return
	var result: ShikakuLogic.PlaceRectResult = logic.place_rectangle(rect.position.x, rect.position.y, rect.size.x, rect.size.y)
	if not result.valid:
		_sound.play_error()
		if mode == ShikakuLogic.RULE_SET_PERIMETERS:
			var message := "%d edges. Include exactly one matching clue." % ShikakuLogic.perimeter(rect.size)
			for placed in logic.placed_rects:
				if placed.intersects(rect):
					message = "Rectangles cannot overlap. Tap one to erase it."
					break
			%Layout.set_status(message, "text_error")
		return
	_emit_move({
		"elapsed_time": elapsed_time,
		"event_type": "rectangle_placed",
		"x": rect.position.x,
		"y": rect.position.y,
		"w": rect.size.x,
		"h": rect.size.y,
	})
	board.add_rect(rect)
	_refresh_error_display()
	_sound.play_place()
	_haptic.vibrate_light()
	# Neon shockwave on rect placement
	if AppTheme.is_neon:
		var cell_size := board._get_cell_size()
		var origin := board._get_grid_origin()
		var center := origin + Vector2(
			(rect.position.x + rect.size.x / 2.0) * cell_size,
			(rect.position.y + rect.size.y / 2.0) * cell_size
		)
		EffectFactory.neon_ring(board, center, Color(0.0, 1.5, 1.5), cell_size * 2.5, 0.25, 0.3)
	_update_button_states()
	if result.game_won:
		_handle_win()
	_save_current_state()


func _on_rectangle_tapped(index: int) -> void:
	if logic.is_completed:
		return
	if index < 0 or index >= board.placed_rects.size() or index >= logic.placed_rects.size():
		return
	var rect: Rect2i = board.placed_rects[index]
	var result: ShikakuLogic.RemoveRectResult = logic.remove_rectangle(rect.position.x, rect.position.y, rect.size.x, rect.size.y)
	if not result.was_present:
		return
	_record_input("rectangle_removed", {"index": index})
	board.remove_rect(index)
	_sound.play_erase()
	_refresh_error_display()
	_haptic.vibrate_light()
	_update_button_states()
	_save_current_state()


func _on_undo() -> void:
	if logic.is_completed:
		return
	var result: ShikakuLogic.UndoRedoResult = logic.undo()
	if result.action_type.is_empty():
		return
	_sound.play_erase()
	if result.action_type == "place":
		# Undo a placement = remove the last rect
		var placed_rect: Rect2i = _rect_from_dict(result.rect)
		# Find and remove it
		for i in range(board.placed_rects.size() - 1, -1, -1):
			if board.placed_rects[i] == placed_rect:
				_record_input("rectangle_removed", {"index": i})
				board.remove_rect(i)
				break
	elif result.action_type == "remove":
		# Undo a removal = re-add the rect
		var removed_rect: Rect2i = _rect_from_dict(result.rect)
		_record_input("rectangle_placed", {
			"x": removed_rect.position.x,
			"y": removed_rect.position.y,
			"w": removed_rect.size.x,
			"h": removed_rect.size.y,
		})
		board.add_rect(removed_rect)
	_refresh_error_display()
	_update_button_states()
	_save_current_state()


func _on_redo() -> void:
	if logic.is_completed:
		return
	var result: ShikakuLogic.UndoRedoResult = logic.redo()
	if result.action_type.is_empty():
		return
	_sound.play_place()
	if result.action_type == "place":
		var redo_rect: Rect2i = _rect_from_dict(result.rect)
		_record_input("rectangle_placed", {
			"x": redo_rect.position.x,
			"y": redo_rect.position.y,
			"w": redo_rect.size.x,
			"h": redo_rect.size.y,
		})
		board.add_rect(redo_rect)
	elif result.action_type == "remove":
		var removed_rect: Rect2i = _rect_from_dict(result.rect)
		for i in range(board.placed_rects.size() - 1, -1, -1):
			if board.placed_rects[i] == removed_rect:
				_record_input("rectangle_removed", {"index": i})
				board.remove_rect(i)
				break
	_refresh_error_display()
	_update_button_states()
	_save_current_state()


func _on_hint() -> void:
	if not logic.can_hint():
		return
	var result: ShikakuLogic.HintResult = logic.use_hint()
	if result.rect.is_empty():
		return
	start_timer()
	_crash.register_user_action("shikaku_hint_used")
	# Remove any wrong placements that were cleared to unblock the hint rect.
	# Each removal must be recorded so replay can reproduce the same board state.
	for removed in result.removed_rects:
		var removed_rect: Rect2i = _rect_from_dict(removed)
		for i in range(board.placed_rects.size() - 1, -1, -1):
			if board.placed_rects[i] == removed_rect:
				_record_input("rectangle_removed", {"index": i})
				board.remove_rect(i)
				break
	var hint_rect: Rect2i = _rect_from_dict(result.rect)
	_record_input("rectangle_placed", {
		"x": hint_rect.position.x,
		"y": hint_rect.position.y,
		"w": hint_rect.size.x,
		"h": hint_rect.size.y,
	})
	board.add_rect(hint_rect)
	_refresh_error_display()
	_sound.play_cue(&"hint")
	_haptic.vibrate_medium()
	_update_button_states()
	if result.game_won:
		_handle_win()
	_save_current_state()


func _on_rule_changed(game_id: String, key: String) -> void:
	if game_id == _get_game_id() and key == "highlight_mistakes" and _is_initialized():
		_refresh_error_display()
		_show_dimensions(Vector2i.ZERO)


func _refresh_error_display() -> void:
	if GameRulesRegistry.get_rule(_get_game_id(), "highlight_mistakes", false):
		board.refresh_error_state(logic.get_wrong_placed_rects())
	else:
		board.refresh_error_state([])


func _on_pause() -> void:
	is_paused = toggle_pause_ui(is_paused, pause_button, board, "shikaku_pause_toggled")
	%Paused.visible = is_paused
	_update_button_states()


func _on_back() -> void:
	_async_gen.cancel()
	if _practice_code:
		navigate_to_menu(Scenes.SHIKAKU_MENU)
		return
	var completed: Dictionary = _recorder.finish_session("abandoned", logic.placed_rects.size(), elapsed_time, {
		"width": grid_width,
		"height": grid_height,
		"mode": mode,
	})
	_storage.save_replay(completed)
	_crash.register_user_action("shikaku_back_to_menu")
	if not logic.is_completed:
		_stats.set_counter("general", "current_win_streak", 0)
		_achievements.check_stats()
	_save_current_state()
	SceneTransition.navigate(Scenes.SHIKAKU_MENU)


func _handle_win() -> void:
	var mode_prefix: String = ShikakuLogic.MODE_PREFIXES[mode]
	var lb_key := mode_prefix + str(grid_width)
	complete_session("win", logic.placed_rects.size(), {
		"width": grid_width,
		"height": grid_height,
		"mode": mode,
		"hints_used": logic.hints_used,
	}, lb_key, elapsed_time)
	var extra_counters: Array[String] = []
	if elapsed_time < 60.0:
		extra_counters.append("wins_under_60s")
	var is_new_best := record_timed_win(
		"best_%ss%d" % [mode_prefix, grid_width],
		"completed_%ss%d" % [mode_prefix, grid_width],
		{
			"type": "completion",
			"grid_size": grid_width,
			"time": elapsed_time,
			"mode": mode,
		},
		extra_counters
	)
	_log_game_over({
		"game": "shikaku",
		"won": true,
		"width": grid_width,
		"height": grid_height,
		"mode": mode,
		"elapsed_time": elapsed_time,
		"hints_used": logic.hints_used,
	})
	var cell_size := board._get_cell_size()
	var origin := board._get_grid_origin()
	var center := origin + Vector2(
		(board.grid_width / 2.0) * cell_size,
		(board.grid_height / 2.0) * cell_size
	)
	play_board_win_celebration(board, center, is_new_best, Color(0.0, 2.0, 1.5), cell_size * 6.0)
	_warm_next_puzzle()
	var timer := get_tree().create_timer(0.5)
	timer.timeout.connect(_show_win_dialog)


func _warm_next_puzzle() -> void:
	if grid_width != grid_height:
		return
	var sz := grid_width
	var m := mode
	var next_seed := PuzzlePrefetchCache.create_seed()
	PuzzlePrefetchCache.prefetch(
		PuzzlePrefetchCache.make_key(_get_game_id(), sz, m),
		next_seed,
		func(is_cancelled: Callable) -> Dictionary:
			return ShikakuGenerator.generate(sz, sz, next_seed, m, is_cancelled)
	)


func _show_win_dialog() -> void:
	var body_text := "You solved the %s puzzle\nin %s!" % [SIZE_NAMES.get(grid_width, ""), TimeFormat.format_time(elapsed_time, true)]
	if logic.hints_used > 0:
		body_text += "\nHints used: %d" % logic.hints_used
	show_completion_dialog("Congratulations!", body_text, Scenes.SHIKAKU_MENU, _restart_same_game)


func _restart_same_game() -> void:
	var w := grid_width
	var h := grid_height
	var m := mode
	SceneTransition.navigate(Scenes.SHIKAKU_GAME, func(game_scene: Node) -> void:
		game_scene.start_new_game(w, h, m)
	)


func _update_button_states() -> void:
	var active := _is_initialized() and _should_tick_timer()
	pause_button.disabled = not _is_initialized() or logic.is_completed
	undo_button.disabled = not active or not logic.can_undo()
	redo_button.disabled = not active or not logic.can_redo()
	hint_button.disabled = not active or not logic.can_hint()
	if not _is_initialized():
		return
	var covered := 0
	for rect in logic.placed_rects:
		covered += rect.get_area()
	var total := grid_width * grid_height
	var variant: String = "Classic" if mode == ShikakuLogic.RULE_SET_STANDARD else ShikakuLogic.MODE_NAMES[mode]
	%Layout.set_progress("%d / %d covered" % [covered, total], covered, total, variant)
	_show_dimensions(Vector2i.ZERO)


func _show_dimensions(span: Vector2i) -> void:
	if is_paused:
		%Layout.set_status("Tap Resume to continue.")
	elif span != Vector2i.ZERO:
		var dimensions := "%d × %d  =  %d" % [span.x, span.y, span.x * span.y]
		if mode == ShikakuLogic.RULE_SET_PERIMETERS:
			dimensions = "%d + %d + %d + %d = %d edges" % [span.x, span.y, span.x, span.y, ShikakuLogic.perimeter(span)]
		if %Status.text != dimensions:
			_sound.play_pencil()
		%Layout.set_status(dimensions, "text_secondary")
	elif board.has_corner():
		%Layout.set_status("Tap the opposite corner, or the first to cancel.", "text_secondary")
	elif board.rect_is_wrong.has(true):
		%Layout.set_status("Tap a striped rectangle to remove it.", "text_error")
	elif mode == ShikakuLogic.RULE_SET_PERIMETERS:
		%Layout.set_status("Count outside edges. Drag or tap opposite corners.\nTap a rectangle to erase it.")
	else:
		%Layout.set_status("Drag around one clue. Tap a rectangle to remove it.")


func _cheat_place_one() -> void:
	if logic.solution.is_empty():
		_cheat_active = false
		return
	# Find a solution rect not already placed
	for rect in logic.get_unplaced_solution_rects():
		var result: ShikakuLogic.PlaceRectResult = logic.place_rectangle(rect.position.x, rect.position.y, rect.size.x, rect.size.y)
		if not result.valid:
			continue
		board.add_rect(rect)
		_update_button_states()
		_sound.play_place()
		if result.game_won:
			_handle_win()
		_save_current_state()
		return
	_cheat_active = false


func _rect_from_dict(data: Dictionary) -> Rect2i:
	return Rect2i(int(data.get("x", 0)), int(data.get("y", 0)), int(data.get("w", 1)), int(data.get("h", 1)))
